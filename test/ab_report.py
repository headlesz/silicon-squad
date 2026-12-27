#!/usr/bin/env python3
# usage: ab_report.py <shots_dir> [tolerance]
# For each view: A1 vs A2 are two consecutive frames of the same frozen scene on the same path; anything that
# differs there is animated content that ignores the freeze, so its bounding box (grown by a margin) is masked.
# Outside the mask A1 (path A) and B1 (path B) are compared.
import sys, os, glob
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from imgdiff import read_png
d = sys.argv[1]; tol = int(sys.argv[2]) if len(sys.argv) > 2 else 0
MARGIN = 40
def stats(a, b, mask=None):
    wa, ha, ba, da = a; wb, hb, bb, db = b
    n = 0; maxd = 0; sumd = 0; cnt = {1: 0, 2: 0, 8: 0, 32: 0}; x0 = y0 = 10**9; x1 = y1 = -1
    for y in range(ha):
        if mask and mask[1] <= y <= mask[3]:
            xs = list(range(0, max(0, mask[0]))) + list(range(min(wa, mask[2] + 1), wa))
        else:
            xs = range(wa)
        ra = da[y*wa*ba:(y+1)*wa*ba]; rb = db[y*wb*bb:(y+1)*wb*bb]
        if not mask and ba == bb and ra == rb:
            n += wa; continue
        for x in xs:
            n += 1
            m = max(abs(ra[x*ba] - rb[x*bb]), abs(ra[x*ba+1] - rb[x*bb+1]), abs(ra[x*ba+2] - rb[x*bb+2]))
            if m:
                sumd += m
                if m > maxd: maxd = m
                for k in cnt:
                    if m >= k: cnt[k] += 1
                if x < x0: x0 = x
                if x > x1: x1 = x
                if y < y0: y0 = y
                if y > y1: y1 = y
    return {'n': n, 'max': maxd, 'mean': sumd / max(n, 1), 'cnt': cnt, 'bbox': (x0, y0, x1, y1) if x1 >= 0 else None}
bad = 0; views = 0
for a1 in sorted(glob.glob(os.path.join(d, '*_A1.png'))):
    base = a1[:-7]; views += 1
    A1 = read_png(a1); A2 = read_png(base + '_A2.png'); B1 = read_png(base + '_B1.png')
    det = stats(A1, A2)
    mask = None; masked = 0.0
    if det['bbox']:
        x0, y0, x1, y1 = det['bbox']
        mask = (x0 - MARGIN, y0 - MARGIN, x1 + MARGIN, y1 + MARGIN)
    ab = stats(A1, B1, mask)
    masked = 100.0 * (1.0 - ab['n'] / float(A1[0] * A1[1]))
    flag = '' if ab['max'] <= tol else '  <-- DIFF'
    if flag: bad += 1
    print("%-20s masked %4.1f%% | A/B max %3d mean %.5f  >=1: %7d  >=2: %6d  >=8: %5d  >=32: %5d  bbox %s%s" % (
        os.path.basename(base), masked, ab['max'], ab['mean'], ab['cnt'][1], ab['cnt'][2], ab['cnt'][8], ab['cnt'][32], ab['bbox'], flag))
print("%d views, %d over tolerance %d" % (views, bad, tol))
