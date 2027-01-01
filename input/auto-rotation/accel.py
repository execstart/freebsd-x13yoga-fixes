#!/usr/local/bin/python3
"""Print accelerometer values. Run as root: accel.py SECONDS [MS between values]"""
import sys, time
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from ish import Hub, HID_CLIENT
from hidparse import parse, get, put

h = Hub(log=lambda *a: print("  ", *a))
try:
    h.connect(next(a for a, c in h.start().items() if c["guid"] == HID_CLIENT))
    for d in h.devices():
        dev = d["id"] & 0xff
        rid, r = next(((i, r) for i, r in parse(h.hid(1, dev)).items() if r["usage"] == 0x200073), (0, None))
        if r: break
    F = {f["usage"]: f for f in r["features"]}; I = {f["usage"]: f for f in r["inputs"]}
    choose = lambda f, u: f["base"] + f["choices"].index(u)
    data = h.get_feature(dev, rid)
    show = lambda: print("reporting", get(F[0x200316], data), "power", get(F[0x200319], data), "interval", get(F[0x20030e], data), "ms, minimum", get(F[0x200304], data), "length", len(data))
    show()
    data = put(F[0x200316], data, choose(F[0x200316], 0x200841))            # all events
    data = put(F[0x200319], data, choose(F[0x200319], 0x200851))            # full power
    data = put(F[0x20030e], data, int(sys.argv[2]) if len(sys.argv) > 2 else 250)
    print("set:", h.set_feature(dev, rid, data)[:6].hex())
    data = h.get_feature(dev, rid); show()
    t0 = time.monotonic(); n = 0
    for who, rep, v in h.reports(float(sys.argv[1])):
        if (who, rep) != (dev, rid): continue
        x, y, z = (get(I[u], v) / 1e6 for u in (0x200453, 0x200454, 0x200455)); n += 1
        print(f"{time.monotonic() - t0:6.2f}s  x {x:+.3f}  y {y:+.3f}  z {z:+.3f}  total {(x*x+y*y+z*z)**.5:.3f}", flush=True)
    print(n, "values")
finally:
    h.close()
