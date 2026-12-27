#!/usr/bin/env python3
"""Pack a directory into a Godot 3.x PCK (format v1).

usage: pck_pack.py <srcdir> <out.pck> [--engine 3.5.2] [--exclude NAME ...]

Layout matches what the Godot 3 exporter writes: 4-byte padded paths in the
index, 16-byte aligned file data, md5 per file.
"""
import hashlib
import os
import struct
import sys

ALIGN = 16


def collect(src, exclude):
    files = []
    for root, dirs, names in os.walk(src):
        dirs[:] = sorted(d for d in dirs if d not in exclude)
        for n in sorted(names):
            if n in exclude or n == ".DS_Store":
                continue
            full = os.path.join(root, n)
            rel = os.path.relpath(full, src).replace(os.sep, "/")
            files.append(("res://" + rel, full))
    return files


def main():
    args = sys.argv[1:]
    src, out = args[0], args[1]
    engine = (3, 5, 2)
    exclude = set()
    i = 2
    while i < len(args):
        if args[i] == "--engine":
            engine = tuple(int(x) for x in args[i + 1].split("."))
            i += 2
        elif args[i] == "--exclude":
            exclude.add(args[i + 1])
            i += 2
        else:
            raise SystemExit("unknown arg " + args[i])

    files = collect(src, exclude)
    entries = []
    for respath, full in files:
        p = respath.encode("utf-8")
        pad = (4 - len(p) % 4) % 4
        entries.append((p + b"\0" * pad, full, os.path.getsize(full)))

    header = 4 + 4 * 4 + 16 * 4 + 4
    index = sum(4 + len(p) + 8 + 8 + 16 for p, _, _ in entries)
    pos = header + index
    pos += (ALIGN - pos % ALIGN) % ALIGN
    offsets = []
    for _, _, size in entries:
        offsets.append(pos)
        pos += size
        pos += (ALIGN - pos % ALIGN) % ALIGN

    tmp = out + ".tmp"
    with open(tmp, "wb") as f:
        f.write(b"GDPC")
        f.write(struct.pack("<4I", 1, engine[0], engine[1], engine[2]))
        f.write(b"\0" * 64)
        f.write(struct.pack("<I", len(entries)))
        index_pos = f.tell()
        # placeholder index, md5 filled in afterwards
        for (p, _, size), off in zip(entries, offsets):
            f.write(struct.pack("<I", len(p)))
            f.write(p)
            f.write(struct.pack("<QQ", off, size))
            f.write(b"\0" * 16)
        md5s = []
        for (p, full, size), off in zip(entries, offsets):
            f.write(b"\0" * (off - f.tell()))
            h = hashlib.md5()
            n = 0
            with open(full, "rb") as src_f:
                while True:
                    chunk = src_f.read(1 << 20)
                    if not chunk:
                        break
                    h.update(chunk)
                    f.write(chunk)
                    n += len(chunk)
            if n != size:
                raise SystemExit("size changed while packing: " + full)
            md5s.append(h.digest())
        end = f.tell()
        f.write(b"\0" * ((ALIGN - end % ALIGN) % ALIGN))
        f.seek(index_pos)
        for (p, _, size), off, m in zip(entries, offsets, md5s):
            f.seek(4 + len(p) + 16, os.SEEK_CUR)
            f.write(m)
    os.replace(tmp, out)
    print("packed %d files, %.1f MB -> %s" % (len(entries), os.path.getsize(out) / 1e6, out))


if __name__ == "__main__":
    main()
