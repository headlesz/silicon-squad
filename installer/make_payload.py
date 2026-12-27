#!/usr/bin/env python3
"""Makes installer/payload/ from an original pack and the pack rebuild.sh makes of it.

usage: make_payload.py <crueltysquad.pck> <finished "Cruelty Squad.pck"> <payload folder>

For every file of the game that the port changes, the payload holds the difference only: which
stretches to copy from the player's own file and the bytes that are new. The installer applies
them to the player's copy and checks the result, so no game file travels with it.
"""
import hashlib
import json
import os
import shutil
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from pck_extract import read_index  # noqa: E402

BLOCK = 8
MIN_COPY = 16


def load(path):
    f = open(path, "rb")
    _, entries = read_index(f)
    return f, {p: (off, size) for p, off, size, _ in entries}


def data(f, e):
    f.seek(e[0])
    return f.read(e[1])


def sha(b):
    return hashlib.sha256(b).hexdigest()


def sha_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 22), b""):
            h.update(chunk)
    return h.hexdigest()


def delta(old, new):
    where = {}
    for i in range(len(old) - BLOCK + 1):
        where.setdefault(old[i:i + BLOCK], []).append(i)
    out, literal, i = bytearray(), bytearray(), 0

    def flush():
        if literal:
            out.extend(struct.pack("<BI", 1, len(literal)) + literal)
            literal.clear()

    while i < len(new):
        best, at = 0, 0
        for p in where.get(new[i:i + BLOCK], ())[:400]:
            n = 0
            while p + n < len(old) and i + n < len(new) and old[p + n] == new[i + n]:
                n += 1
            if n > best:
                best, at = n, p
        if best >= MIN_COPY:
            flush()
            out.extend(struct.pack("<BII", 0, at, best))
            i += best
        else:
            literal.append(new[i])
            i += 1
    flush()
    return bytes(out)


def apply(old, d):
    out, i = bytearray(), 0
    while i < len(d):
        if d[i] == 0:
            a, n = struct.unpack_from("<II", d, i + 1)
            out += old[a:a + n]
            i += 9
        else:
            (n,) = struct.unpack_from("<I", d, i + 1)
            out += d[i + 5:i + 5 + n]
            i += 5 + n
    return bytes(out)


def main():
    src, dst, out = sys.argv[1:4]
    fa, a = load(src)
    fb, b = load(dst)
    if set(a) - set(b):
        raise SystemExit("the finished pack lacks files of the original")
    shutil.rmtree(os.path.join(out, "patches"), ignore_errors=True)
    os.makedirs(os.path.join(out, "patches"))
    patches = []
    for path in sorted(a):
        old, new = data(fa, a[path]), data(fb, b[path])
        if old == new:
            continue
        d = delta(old, new)
        assert apply(old, d) == new
        name = "%02d.delta" % len(patches)
        with open(os.path.join(out, "patches", name), "wb") as f:
            f.write(d)
        patches.append({"path": path, "before": sha(old), "after": sha(new), "delta": name})
    converted = [p for p in b if ".converted." in p]
    added = sorted(p for p in set(b) - set(a) if ".converted." not in p and not p.endswith(".remap"))
    manifest = {
        "gamePack": {"sha256": sha_file(src), "size": os.path.getsize(src)},
        "finishedPack": {"sha256": sha_file(dst), "size": os.path.getsize(dst)},
        "convertedCount": len(converted),
        "unconvertible": sum(1 for p in a if p.endswith((".tscn", ".tres")) and not p.startswith("res://.import/")) - len(converted) - 1,  # one is skipped on purpose
        "addOns": added,
        "patches": patches,
    }
    with open(os.path.join(out, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=1)
        f.write("\n")
    print("%d patches, %d converted, add-ons %s" % (len(patches), len(converted), added))


if __name__ == "__main__":
    main()
