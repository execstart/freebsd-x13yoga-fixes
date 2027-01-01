"""Fields of a HID report descriptor: enough of HID to read sensors."""
import struct


def parse(d):
    """{report id: {"usage", "features": [field], "inputs": [field]}}"""
    g = dict(page=0, lmin=0, lmax=0, exp=0, size=0, count=0, rid=0); stack = []
    usages, umin, reports, bits, path = [], None, {}, {}, []
    i = 0
    while i < len(d):
        b = d[i]; n = (0, 1, 2, 4)[b & 3]; raw = d[i + 1:i + 1 + n]; tag = b & 0xfc; i += 1 + n
        u = int.from_bytes(raw, "little"); s = int.from_bytes(raw, "little", signed=True)
        full = lambda: u if n == 4 else g["page"] << 16 | u
        if tag == 0x04: g["page"] = u
        elif tag == 0x14: g["lmin"] = s
        elif tag == 0x24: g["lmax"] = s if g["lmin"] < 0 else u
        elif tag == 0x54: g["exp"] = (u & 15) - 16 if u & 8 else u & 15
        elif tag == 0x74: g["size"] = u
        elif tag == 0x94: g["count"] = u
        elif tag == 0x84: g["rid"] = u
        elif tag == 0xa4: stack.append(dict(g))
        elif tag == 0xb4: g = stack.pop()
        elif tag == 0x08: usages.append(full())
        elif tag == 0x18: umin = full()
        elif tag == 0x28 and umin is not None: usages += range(umin, full() + 1)
        elif tag == 0xa0:
            use = usages[0] if usages else 0
            path.append(use); r = reports.setdefault(g["rid"], dict(usage=0, features=[], inputs=[]))
            if u == 0 and use >> 16 == 0x20 and use & 0xffff < 0x200 and use != 0x200001: r["usage"] = use
            usages, umin = [], None
        elif tag == 0xc0: path.pop()
        elif tag in (0x80, 0xb0):
            r = reports.setdefault(g["rid"], dict(usage=0, features=[], inputs=[]))
            kind = "inputs" if tag == 0x80 else "features"; at = bits.get((g["rid"], kind), 0)
            total = g["size"] * g["count"]
            if not u & 1:
                array = not u & 2
                if array:   # one of several named values; the field's own name is the collection around it
                    r[kind].append(dict(usage=path[-1] if path else 0, bit=at, size=g["size"], signed=False,
                                        exp=0, choices=list(usages), base=g["lmin"]))
                else:
                    for k in range(g["count"]):
                        r[kind].append(dict(usage=usages[min(k, len(usages) - 1)] if usages else 0, bit=at + k * g["size"],
                                            size=g["size"], signed=g["lmin"] < 0, exp=g["exp"], choices=None, base=0))
            bits[g["rid"], kind] = at + total
            usages, umin = [], None
    for (rid, kind), b in bits.items():
        reports[rid][kind[:-1] + "_bytes"] = (b + 7) // 8
    return reports


def get(field, data):
    v = int.from_bytes(data, "little") >> field["bit"] & (1 << field["size"]) - 1
    return v - (1 << field["size"]) if field["signed"] and v >> field["size"] - 1 else v


def put(field, data, value):
    mask = (1 << field["size"]) - 1
    v = int.from_bytes(data, "little") & ~(mask << field["bit"]) | (value & mask) << field["bit"]
    return v.to_bytes(len(data), "little")
