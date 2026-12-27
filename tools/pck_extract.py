#!/usr/bin/env python3
"""Minimal Godot 3.x PCK (format v1) lister/extractor.

usage: pck_extract.py <pck> list
       pck_extract.py <pck> extract <outdir>
"""
import os
import struct
import sys


def read_index(f):
    magic = f.read(4)
    if magic != b"GDPC":
        raise SystemExit("not a PCK (bad magic %r)" % magic)
    fmt, major, minor, patch = struct.unpack("<4I", f.read(16))
    if fmt != 1:
        raise SystemExit("unsupported pck format %d" % fmt)
    f.read(16 * 4)  # reserved
    (count,) = struct.unpack("<I", f.read(4))
    entries = []
    for _ in range(count):
        (plen,) = struct.unpack("<I", f.read(4))
        path = f.read(plen).rstrip(b"\0").decode("utf-8")
        off, size = struct.unpack("<QQ", f.read(16))
        md5 = f.read(16)
        entries.append((path, off, size, md5))
    return (major, minor, patch), entries


def safe_join(root, respath):
    if not respath.startswith("res://"):
        raise ValueError("unexpected path %r" % respath)
    rel = respath[len("res://"):]
    parts = [p for p in rel.split("/") if p not in ("", ".")]
    if any(p == ".." for p in parts):
        raise ValueError("path traversal in %r" % respath)
    out = os.path.realpath(os.path.join(root, *parts))
    if not out.startswith(os.path.realpath(root) + os.sep):
        raise ValueError("escapes root: %r" % respath)
    return out


def main():
    pck, mode = sys.argv[1], sys.argv[2]
    with open(pck, "rb") as f:
        ver, entries = read_index(f)
        if mode == "list":
            print("# engine %d.%d.%d, %d files" % (ver + (len(entries),)))
            for path, off, size, _ in entries:
                print("%12d  %s" % (size, path))
            return
        root = sys.argv[3]
        os.makedirs(root, exist_ok=True)
        total = 0
        for path, off, size, _ in entries:
            out = safe_join(root, path)
            os.makedirs(os.path.dirname(out), exist_ok=True)
            f.seek(off)
            with open(out, "wb") as o:
                remaining = size
                while remaining:
                    chunk = f.read(min(remaining, 1 << 20))
                    if not chunk:
                        raise SystemExit("truncated pck at %s" % path)
                    o.write(chunk)
                    remaining -= len(chunk)
            total += size
        print("extracted %d files, %.1f MB -> %s" % (len(entries), total / 1e6, root))


if __name__ == "__main__":
    main()
