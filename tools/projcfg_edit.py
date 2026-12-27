#!/usr/bin/env python3
"""Edit a Godot 3 project.binary (ECFG): set / add simple-typed settings.

usage: projcfg_edit.py <in project.binary> <out project.binary> key=value ...
value syntax: true/false, integers, floats (with a dot), or "quoted strings".
Existing entries keep their exact original bytes unless overwritten.
"""
import struct
import sys


def encode(v):
    if isinstance(v, bool):
        return struct.pack("<II", 1, 1 if v else 0)
    if isinstance(v, int):
        if -(1 << 31) <= v < (1 << 31):
            return struct.pack("<Ii", 2, v)
        return struct.pack("<Iq", 2 | (1 << 16), v)
    if isinstance(v, float):
        if struct.unpack("<f", struct.pack("<f", v))[0] == v:
            return struct.pack("<If", 3, v)
        return struct.pack("<Id", 3 | (1 << 16), v)
    if isinstance(v, str):
        b = v.encode("utf-8")
        pad = (4 - len(b) % 4) % 4
        return struct.pack("<II", 4, len(b)) + b + b"\0" * pad
    raise ValueError("unsupported type %r" % (v,))


def parse_value(s):
    if s == "true":
        return True
    if s == "false":
        return False
    if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
        return s[1:-1]
    try:
        return int(s)
    except ValueError:
        return float(s)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    data = open(src, "rb").read()
    if data[:4] != b"ECFG":
        raise SystemExit("not ECFG")
    (count,) = struct.unpack_from("<I", data, 4)
    pos = 8
    entries = []
    for _ in range(count):
        (sl,) = struct.unpack_from("<I", data, pos)
        pos += 4
        key = data[pos:pos + sl].decode("utf-8")
        pos += sl
        (vl,) = struct.unpack_from("<I", data, pos)
        pos += 4
        entries.append([key, data[pos:pos + vl]])
        pos += vl
    index = {k: i for i, (k, _) in enumerate(entries)}
    for arg in sys.argv[3:]:
        key, val = arg.split("=", 1)
        raw = encode(parse_value(val))
        if key in index:
            entries[index[key]][1] = raw
            print("set   %s = %s" % (key, val))
        else:
            index[key] = len(entries)
            entries.append([key, raw])
            print("added %s = %s" % (key, val))
    out = bytearray(b"ECFG")
    out += struct.pack("<I", len(entries))
    for key, raw in entries:
        kb = key.encode("utf-8")
        out += struct.pack("<I", len(kb)) + kb + struct.pack("<I", len(raw)) + raw
    with open(dst, "wb") as f:
        f.write(out)


if __name__ == "__main__":
    main()
