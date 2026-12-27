#!/usr/bin/env python3
"""Dump a Godot 3 project.binary (ECFG) as text.

usage: projcfg.py <project.binary>
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gdvariant as gv  # noqa: E402


def load(path):
    data = open(path, "rb").read()
    if data[:4] != b"ECFG":
        raise SystemExit("not ECFG")
    (count,) = struct.unpack_from("<I", data, 4)
    pos = 8
    out = []
    for _ in range(count):
        (sl,) = struct.unpack_from("<I", data, pos)
        pos += 4
        key = data[pos:pos + sl].decode("utf-8")
        pos += sl
        (vl,) = struct.unpack_from("<I", data, pos)
        pos += 4
        val, _ = gv.decode(data[pos:pos + vl], 0)
        pos += vl
        out.append((key, val))
    return out


if __name__ == "__main__":
    for key, val in load(sys.argv[1]):
        try:
            s = gv.fmt(val)
        except ValueError:
            s = repr(val)
        if len(s) > 400:
            s = s[:400] + " ...[%d chars]" % len(s)
        print("%s = %s" % (key, s))
