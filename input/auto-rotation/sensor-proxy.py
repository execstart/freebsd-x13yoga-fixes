#!/usr/local/bin/python3
"""Screen orientation for KDE (and GNOME) on the ThinkPad X13 Yoga Gen 2.

Provides the D-Bus service net.hadess.SensorProxy, which desktops use for
auto-rotation, from the accelerometer behind the Intel sensor hub (/dev/ish0).
KWin claims the accelerometer only in tablet mode; otherwise it is off.
"""
import math, sys, threading, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gi.repository import Gio, GLib
from ish import Hub, HID_CLIENT, Lost
from hidparse import parse, get, put

NAME, PATH = "net.hadess.SensorProxy", "/net/hadess/SensorProxy"
INTERVAL = 250                  # ms between values
XML = f"""<node><interface name="{NAME}">
<property name="HasAccelerometer" type="b" access="read"/>
<property name="AccelerometerOrientation" type="s" access="read"/>
<property name="AccelerometerTilt" type="s" access="read"/>
<property name="HasAmbientLight" type="b" access="read"/>
<property name="LightLevelUnit" type="s" access="read"/>
<property name="LightLevel" type="d" access="read"/>
<property name="HasProximity" type="b" access="read"/>
<property name="ProximityNear" type="b" access="read"/>
<method name="ClaimAccelerometer"/><method name="ReleaseAccelerometer"/>
<method name="ClaimLight"/><method name="ReleaseLight"/>
<method name="ClaimProximity"/><method name="ReleaseProximity"/>
</interface></node>"""


def say(*text):
    print(*text, flush=True)     # daemon(8) passes it to syslog


class Orientation:
    """Which edge of the screen is up. The values point the way gravity pulls:
    x to the right edge, y to the top edge, z out of the screen."""
    EDGES = {0: "normal", 90: "left-up", 180: "bottom-up", -90: "right-up"}

    def __init__(self):
        self.now, self.next, self.seen = "undefined", None, 0

    def feed(self, x, y, z):
        if math.hypot(x, y) < 0.35:     # lying flat: no edge is up
            self.seen = 0
            return self.now
        angle = math.degrees(math.atan2(x, -y))
        edge = min(self.EDGES, key=lambda e: abs((angle - e + 180) % 360 - 180))
        name, off = self.EDGES[edge], abs((angle - edge + 180) % 360 - 180)
        if name == self.now or (off > 35 and self.now != "undefined"):
            self.seen = 0               # not clearly turned yet
            return self.now
        self.seen = self.seen + 1 if name == self.next else 1
        self.next = name
        if self.seen >= 2 or self.now == "undefined":
            self.now, self.seen = name, 0
        return self.now


class Sensor(threading.Thread):
    """Reads the accelerometer while `wanted` is set."""

    def __init__(self, report):
        super().__init__(daemon=True)
        self.report, self.wanted = report, threading.Event()

    def run(self):
        while True:
            self.wanted.wait()
            try:
                self.session()
            except (Lost, OSError, TimeoutError, RuntimeError, StopIteration, IndexError) as e:
                say("sensor:", type(e).__name__, e)
                time.sleep(2)           # after a suspend, or the hub is busy
            # keep the last orientation meanwhile, or the screen would flip back

    def session(self):
        hub = Hub()
        try:
            hub.connect(next(a for a, c in hub.start().items() if c["guid"] == HID_CLIENT))
            dev, rid, r = next((d["id"] & 0xff, i, r) for d in hub.devices()
                               for i, r in parse(hub.hid(1, d["id"] & 0xff)).items() if r["usage"] == 0x200073)
            f = {x["usage"]: x for x in r["features"]}
            axes = [next(x for x in r["inputs"] if x["usage"] == u) for u in (0x200453, 0x200454, 0x200455)]
            data = hub.get_feature(dev, rid)
            for usage, choice in ((0x200316, 0x200841), (0x200319, 0x200851)):  # report everything, full power
                data = put(f[usage], data, f[usage]["base"] + f[usage]["choices"].index(choice))
            hub.set_feature(dev, rid, put(f[0x20030e], data, INTERVAL))
            turn, last, heard = Orientation(), None, time.monotonic()

            def value(v):
                nonlocal last, heard
                heard = time.monotonic()
                now = turn.feed(*(get(a, v) * 10 ** a["exp"] for a in axes))
                if now != last:
                    last = now
                    GLib.idle_add(self.report, now)

            while self.wanted.is_set():
                for who, rep, v in hub.reports(1):
                    if (who, rep) == (dev, rid):
                        value(v)
                    if not self.wanted.is_set():
                        break
                # Lying still it sends nothing, so ask; no answer is a TimeoutError.
                if self.wanted.is_set() and time.monotonic() - heard > 5:
                    value(hub.get_input(dev, rid))
        finally:
            hub.close()                 # also turns the sensor off


class Proxy:
    def __init__(self):
        self.orientation, self.claims, self.bus = "undefined", {}, None
        self.sensor = Sensor(self.update)
        self.sensor.start()

    def update(self, orientation):
        if not self.claims:
            orientation = "undefined"
        if orientation != self.orientation:
            self.orientation = orientation
            if self.bus:
                self.bus.emit_signal(None, PATH, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                                     GLib.Variant("(sa{sv}as)", (NAME, {"AccelerometerOrientation": GLib.Variant("s", orientation)}, [])))
        return False

    def release(self, who):
        watch = self.claims.pop(who, None)
        if watch is not None:
            Gio.bus_unwatch_name(watch)
        if not self.claims:
            self.sensor.wanted.clear()
            self.update("undefined")

    def call(self, bus, sender, path, interface, method, args, invocation):
        if method == "ClaimAccelerometer" and sender not in self.claims:
            self.claims[sender] = Gio.bus_watch_name_on_connection(
                bus, sender, Gio.BusNameWatcherFlags.NONE, None, lambda b, name: self.release(name))
            self.sensor.wanted.set()
        elif method == "ReleaseAccelerometer":
            self.release(sender)
        invocation.return_value(None)

    def read(self, bus, sender, path, interface, name):
        return {"HasAccelerometer": GLib.Variant("b", True),
                "AccelerometerOrientation": GLib.Variant("s", self.orientation),
                "AccelerometerTilt": GLib.Variant("s", "undefined"),
                "LightLevelUnit": GLib.Variant("s", "lux"),
                "LightLevel": GLib.Variant("d", 0.0)}.get(name, GLib.Variant("b", False))

    def acquired(self, bus, name):
        self.bus = bus
        bus.register_object(PATH, Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], self.call, self.read, None)


if __name__ == "__main__":
    if not Path("/dev/ish0").exists():
        say("waiting for /dev/ish0: the yogatablet driver is missing or too old")
        while not Path("/dev/ish0").exists():
            time.sleep(10)
    proxy, loop = Proxy(), GLib.MainLoop()
    Gio.bus_own_name(Gio.BusType.SYSTEM, NAME, Gio.BusNameOwnerFlags.NONE, proxy.acquired,
                     lambda *a: say("service ready"), lambda *a: (say("could not own the D-Bus name"), loop.quit()))
    loop.run()
