# Auto-rotation in tablet mode

Provides the D-Bus service `net.hadess.SensorProxy` from the accelerometer in the
lid, which sits behind the Intel sensor hub. KWin does the rest: it asks for the
sensor only in tablet mode and rotates the screen. Needs `../tablet-mode`, whose
driver passes the sensor hub's messages through `/dev/ish0` (root only), and
python3 with PyGObject.

Install with `./setup.sh install auto-rotation` in the top folder. The setting is
System Settings > Display & Monitor > Orientation > Automatic.

Check: `kscreen-doctor -o | grep 'Auto Rotate'` no longer says `incapable`.
Look at the sensors (stop the service first):

    doas service yoga_sensors stop
    doas python3 -B probe.py        # what the sensor hub offers
    doas python3 -B accel.py 10     # ten seconds of values
    doas service yoga_sensors start

Tested on FreeBSD 15.1 with Plasma 6.8.4: all four directions, lying flat, touch,
pen, and sleep in laptop and tablet mode.

`ish.py` speaks ISHTP and HID over it. Linux's intel-ish-hid (v6.12) was the
reference for the protocol; no code was taken from it.
