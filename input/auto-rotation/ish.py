"""Talk to the Intel sensor hub through /dev/ish0 (see yogatablet.c).

Layers: ISHTP packets -> bus messages (client list, connect, flow control)
-> HID over ISHTP (devices, descriptors, reports).
"""
import errno, os, struct, time, uuid

HID_CLIENT = uuid.UUID("33aecd58-b679-4e54-9bd9-a04d34f0c226")
FRAGMENT = 124          # 128-byte registers minus the packet header
HOST_ID = 3             # our address; 0-2 are reserved
SYSTEM_STATE = 13       # fixed client that asks whether the host sleeps


class Lost(Exception):
    """The conversation ended (suspend, unload); open a new one."""


class Hub:
    def __init__(self, path="/dev/ish0", log=lambda *a: None):
        self.log = log
        self.fd = os.open(path, os.O_RDWR)
        self.credits = 0        # messages the firmware lets us send
        self.fw = None          # firmware address of the HID client
        self.partial = b""
        self.bus = []           # bus messages not yet looked at
        self.inbox = []         # complete HID messages

    def close(self):
        os.close(self.fd)

    # ---- packets
    def send_packet(self, fw, host, data, last=True):
        os.write(self.fd, struct.pack("<I", fw | host << 8 | len(data) << 16 | last << 31) + data)

    def pump(self):
        """Read one packet and file it. False if a second went by without one."""
        try:
            raw = os.read(self.fd, 128)
        except OSError as e:
            if e.errno == errno.EAGAIN:
                return False
            raise Lost(str(e))
        head, = struct.unpack_from("<I", raw)
        fw, host, size, last = head & 0xff, head >> 8 & 0xff, head >> 16 & 0x1ff, head >> 31
        data = raw[4:4 + size]
        if fw == 0 and host == 0:
            if data and data[0] == 0x08 and self.fw is not None and data[1] == self.fw:
                self.credits += 1
            elif data:
                self.bus.append(data)
        elif host == 0:
            self.log(f"fixed client {fw}: {data.hex()}")
            if fw == SYSTEM_STATE and len(data) >= 4 and struct.unpack_from("<I", data)[0] == 1:
                # status: we know connected standby and suspend, and are in neither
                self.send_packet(fw, 0, struct.pack("<IIII", 2, 0, 3, 0))
        elif host == HOST_ID and fw == self.fw:
            self.partial += data
            if last:
                # the firmware may pack several HID messages into one
                at, whole = 0, self.partial
                while at + 6 <= len(whole):
                    end = at + 6 + struct.unpack_from("<H", whole, at + 4)[0]
                    if end > len(whole):
                        self.log(f"cut off message: {whole[at:at + 12].hex()}")
                        break
                    self.inbox.append(whole[at:end])
                    at = end
                self.partial = b""
                self.allow_next()
        else:
            self.log(f"unexpected packet fw={fw} host={host}: {data.hex()}")
        return True

    def wait(self, queue, want, seconds, what):
        end = time.monotonic() + seconds
        while True:
            for i, m in enumerate(queue):
                if want(m):
                    return queue.pop(i)
            if time.monotonic() > end:
                raise TimeoutError(what)
            self.pump()

    # ---- bus
    def request(self, data, answer, seconds=5):
        self.send_packet(0, 0, data)
        return self.wait(self.bus, lambda m: m[0] == answer, seconds, f"no answer {answer:#x}")

    def start(self):
        """Agree on a version and return {address: properties}."""
        for attempt in range(5):        # the firmware may still be resetting
            time.sleep(0.5)
            try:
                r = self.request(bytes([0x01, 0, 0, 1]), 0x81, 2)
                break
            except TimeoutError:
                self.log("no start answer yet")
        else:
            raise TimeoutError("the sensor hub does not answer")
        self.log(f"version answer {r.hex()}")
        if not r[1]:
            raise RuntimeError(f"protocol version refused, firmware has {r[3]}.{r[2]}")
        bitmap = self.request(bytes([0x04, 0, 0, 0]), 0x84)[4:36]
        clients = {}
        for a in range(256):
            if bitmap[a // 8] >> a % 8 & 1:
                r = self.request(bytes([0x05, a, 0, 0]), 0x85)
                if r[2] == 0:
                    guid = uuid.UUID(bytes_le=bytes(r[4:20]))
                    clients[a] = dict(guid=guid, version=r[20], connections=r[21], fixed=r[22],
                                      max_message=struct.unpack_from("<I", r, 24)[0])
        return clients

    def connect(self, address):
        r = self.request(bytes([0x06, address, HOST_ID, 0]), 0x86, 15)
        if r[3]:
            raise RuntimeError(f"connection refused, status {r[3]}")
        self.fw = address
        self.allow_next()

    def allow_next(self):
        self.send_packet(0, 0, bytes([0x08, self.fw, HOST_ID]) + bytes(5))

    # ---- HID messages: command, device, status, flags, size
    def send(self, data):
        end = time.monotonic() + 5
        while self.credits == 0:
            # the grant can arrive before we knew the client was connected
            for m in [m for m in self.bus if m[0] == 0x08 and m[1] == self.fw]:
                self.bus.remove(m)
                self.credits += 1
            if self.credits:
                break
            if time.monotonic() > end:
                raise TimeoutError("the sensor hub accepts no message")
            self.pump()
        self.credits -= 1
        parts = [data[i:i + FRAGMENT] for i in range(0, len(data), FRAGMENT)]
        for i, p in enumerate(parts):
            self.send_packet(self.fw, HOST_ID, p, i == len(parts) - 1)

    def hid(self, command, device=0, payload=b"", seconds=5):
        """Send a HID request and return the payload of its answer."""
        self.send(struct.pack("<BBBBH", command, device, 0, 0, len(payload)) + payload)
        m = self.wait(self.inbox, lambda m: m[0] == command | 0x80 and (command == 33 or m[1] == device),
                      seconds, f"no answer to HID command {command}")
        size, = struct.unpack_from("<H", m, 4)
        return m[6:6 + size]

    def devices(self):
        r = self.hid(33)
        return [dict(zip(("id", "cls", "pid", "vid"), struct.unpack_from("<IBHH", r, 1 + 9 * i))) for i in range(r[0])]

    # ---- reports. Linux leaves the size field of these requests 0, so do the same.
    def _plain(self, command, device, payload, seconds=5):
        self.send(struct.pack("<BBBBH", command, device, 0, 0, 0) + payload)
        return self.wait(self.inbox, lambda m: m[0] == command | 0x80 and m[1] == device,
                         seconds, f"no answer to HID command {command}")

    def get_feature(self, device, report):
        """Feature data without the report id."""
        m = self._plain(2, device, bytes([report]))
        return m[7:6 + struct.unpack_from("<H", m, 4)[0]]

    def get_input(self, device, report):
        """The current value, without the report id."""
        m = self._plain(4, device, bytes([report]))
        return m[7:6 + struct.unpack_from("<H", m, 4)[0]]

    def set_feature(self, device, report, data):
        return self._plain(3, device, bytes([report]) + data)

    def reports(self, seconds):
        """Yield (device, report id, data) of sensor reports for a while."""
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            while self.inbox:
                m = self.inbox.pop(0); command, size = m[0] & 0x7f, struct.unpack_from("<H", m, 4)[0]
                if command in (4, 5):
                    yield m[1], m[6], m[7:6 + size]
                elif command == 6:      # a list of them
                    body = m[6:6 + size]; at = 4
                    for _ in range(body[2]):
                        n, = struct.unpack_from("<H", body, at); one = body[at + 2:at + 2 + n]
                        yield one[1], one[6], one[7:]
                        at += 2 + n
            self.pump()
