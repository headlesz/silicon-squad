#!/usr/bin/env python3
"""battery.py BINARY [--ref nat_ref] [--only REGEX] : runs the native harness over a list of world kinds; for each, the
stock hash must equal the one of the binary built from unmodified Bullet, and there must be no mismatch."""
import re, subprocess, sys, os, concurrent.futures
HERE = os.path.dirname(os.path.abspath(__file__))
binary = sys.argv[1] if len(sys.argv) > 1 else "nat_patched"
ref = "nat_ref"
only = None
a = sys.argv[2:]
while a:
    if a[0] == "--ref": ref = a[1]; a = a[2:]
    elif a[0] == "--only": only = a[1]; a = a[2:]
    else: raise SystemExit("bad option " + a[0])
CONFIGS = [
    ("mixed", "worlds=1200 rays=4000 seed=101"),
    ("boxes", "worlds=1200 rays=4000 seed=102 kinds=b"),
    ("boxes_single", "worlds=1200 rays=4000 seed=103 kinds=b compound=0 bodies=120"),
    ("boxes_compound", "worlds=1000 rays=4000 seed=104 kinds=b compound=1 children=6"),
    ("convex_all", "worlds=1000 rays=4000 seed=105 kinds=bscyhr"),
    ("margin0", "worlds=800 rays=4000 seed=106 kinds=bscyh margin=0"),
    ("shear_body", "worlds=1000 rays=4000 seed=107 shear=0.6"),
    ("shear_child", "worlds=1000 rays=4000 seed=108 shearchild=0.5 compound=1"),
    ("shear_both_tri", "worlds=1000 rays=4000 seed=109 shear=0.7 shearchild=0.3 kinds=bt"),
    ("concave", "worlds=800 rays=4000 seed=110 kinds=tf"),
    ("concave_single", "worlds=800 rays=4000 seed=111 kinds=t compound=0 bodies=100"),
    ("big_triangles", "worlds=600 rays=4000 seed=112 kinds=t trisize=1500 extent=2500 bodies=12 compound=0.3"),
    ("big_triangles_shear", "worlds=400 rays=4000 seed=113 kinds=t trisize=1500 extent=2500 bodies=12 shear=0.5"),
    ("offset_1e4", "worlds=600 rays=4000 seed=114 offset=10000"),
    ("offset_1e5_compound", "worlds=800 rays=4000 seed=115 offset=100000 kinds=scyht compound=1"),
    ("offset_1e6_compound", "worlds=800 rays=4000 seed=116 offset=1000000 kinds=scyht compound=1"),
    ("offset_1e6_boxes", "worlds=600 rays=4000 seed=117 offset=1000000 kinds=b"),
    ("stale", "worlds=800 rays=4000 seed=118 stale=0.5"),
    ("long_rays", "worlds=600 rays=4000 seed=119 long=0.2,1000000"),
    ("many_children", "worlds=300 rays=4000 seed=120 children=60 bodies=6 compound=1 childspread=12"),
    ("tiny", "worlds=600 rays=4000 seed=121 sizelo=0.001 sizehi=0.1 extent=2"),
    ("huge", "worlds=400 rays=4000 seed=122 sizelo=10 sizehi=2000 extent=3000 bodies=20"),
]
if only:
    CONFIGS = [c for c in CONFIGS if re.search(only, c[0])]

def run(b, args):
    p = subprocess.run([os.path.join(HERE, b)] + args.split(), capture_output=True, text=True)
    m = re.search(r"RESULT.*rays (\d+) hits (\d+) \| natural mismatches (\d+) \| preset casts (\d+) mismatches (\d+) \(sanity failures (\d+)\) \| stock hash (\w+)", p.stdout)
    if not m:
        return None, p.stdout[-400:] + p.stderr[-400:]
    return m.groups(), p.stdout

def one(c):
    name, args = c
    r, _ = run(ref, args)
    f, out = run(binary, args)
    return name, args, r, f, out

bad = 0
tot_rays = tot_preset = 0
with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
    for name, args, r, f, out in ex.map(one, CONFIGS):
        if r is None or f is None:
            print("%-22s FAILED TO RUN: %s" % (name, out)); bad += 1; continue
        ok = r[6] == f[6] and f[2] == "0" and f[4] == "0"
        tot_rays += int(f[0]); tot_preset += int(f[3])
        print("%-22s %s  rays %s hits %s | natural %s | preset casts %s mismatches %s (sanity %s) | hash %s %s unmodified Bullet" % (name, "ok  " if ok else "FAIL", f[0], f[1], f[2], f[3], f[4], f[5], f[6], "==" if r[6] == f[6] else "!= %s of" % r[6]))
        if not ok:
            bad += 1
            for l in out.splitlines():
                if "mismatches where" in l or l.startswith("  natural") or l.startswith("  preset"):
                    print("      " + l.strip()[:300])
print("TOTAL rays %d preset casts %d: %s" % (tot_rays, tot_preset, "ALL OK" if not bad else "%d configuration(s) FAILED" % bad))
sys.exit(1 if bad else 0)
