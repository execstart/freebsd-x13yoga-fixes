#!/usr/local/bin/python3
"""List what the sensor hub offers. Changes nothing. Run as root: probe.py [OUTDIR]"""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from ish import Hub, HID_CLIENT

USAGES = {0x200041: "ambient light", 0x200073: "3D accelerometer", 0x200076: "3D gyrometer", 0x200083: "3D compass",
          0x20008a: "device orientation", 0x200079: "motion", 0x200042: "proximity", 0x200011: "human presence",
          0x2000e1: "custom sensor", 0x2000e2: "generic sensor", 0x20007b: "gravity vector", 0x20007c: "linear acceleration",
          0x200001: "sensor collection", 0x20020b: "hinge angle", 0x200081: "compass/orientation"}

def usages(d):
    """(report id, usage) of each collection, and how many reports there are."""
    page = use = rid = 0; i = 0; found = []
    while i < len(d):
        b = d[i]; n = (0, 1, 2, 4)[b & 3]; v = int.from_bytes(d[i + 1:i + 1 + n], "little"); tag = b & 0xfc; i += 1 + n
        if tag == 0x04: page = v
        elif tag == 0x08: use = v if n == 4 else page << 16 | v
        elif tag == 0x84: rid = v
        elif tag == 0xa0: found.append((rid, use))
    return found

h = Hub(log=lambda *a: print("  ", *a))
try:
    clients = h.start()
    for a, c in clients.items():
        print(f"client {a}: {c['guid']} max {c['max_message']}" + ("  <- sensors" if c["guid"] == HID_CLIENT else ""))
    hid = [a for a, c in clients.items() if c["guid"] == HID_CLIENT]
    if not hid:
        sys.exit("no sensor client")
    h.connect(hid[0]); print("connected")
    for n, d in enumerate(h.devices()):
        print(f"device {n}: id {d['id']:#x} class {d['cls']} {d['vid']:04x}:{d['pid']:04x}")
        desc = h.hid(0, d["id"] & 0xff); rep = h.hid(1, d["id"] & 0xff)
        print(f"   HID descriptor {len(desc)} bytes, report descriptor {len(rep)} bytes")
        for rid, u in usages(rep):
            print(f"   report {rid}: usage {u:#x} {USAGES.get(u, '')}")
        if len(sys.argv) > 1:
            Path(sys.argv[1], f"report-descriptor-{n}.bin").write_bytes(rep)
finally:
    h.close()
