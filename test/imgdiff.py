#!/usr/bin/env python3
# Minimal PNG reader (8-bit RGB/RGBA, non-interlaced) and image comparison. No third-party modules.
import sys, zlib, struct

def read_png(path):
    d = open(path, 'rb').read()
    assert d[:8] == b'\x89PNG\r\n\x1a\n', path
    pos = 8; idat = b''; w = h = bd = ct = None
    while pos < len(d):
        ln, typ = struct.unpack('>I4s', d[pos:pos+8]); body = d[pos+8:pos+8+ln]; pos += 12 + ln
        if typ == b'IHDR':
            w, h, bd, ct, _, _, il = struct.unpack('>IIBBBBB', body); assert bd == 8 and il == 0 and ct in (2, 6), (bd, ct, il)
        elif typ == b'IDAT': idat += body
        elif typ == b'IEND': break
    bpp = 3 if ct == 2 else 4
    raw = zlib.decompress(idat); stride = w * bpp
    out = bytearray(h * stride); prev = bytearray(stride)
    p = 0
    for y in range(h):
        f = raw[p]; line = bytearray(raw[p+1:p+1+stride]); p += 1 + stride
        if f == 1:
            for i in range(bpp, stride): line[i] = (line[i] + line[i-bpp]) & 255
        elif f == 2:
            for i in range(stride): line[i] = (line[i] + prev[i]) & 255
        elif f == 3:
            for i in range(stride):
                a = line[i-bpp] if i >= bpp else 0
                line[i] = (line[i] + ((a + prev[i]) >> 1)) & 255
        elif f == 4:
            for i in range(stride):
                a = line[i-bpp] if i >= bpp else 0; b = prev[i]; c = prev[i-bpp] if i >= bpp else 0
                pa = abs(b - c); pb = abs(a - c); pc = abs(a + b - 2*c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 255
        out[y*stride:(y+1)*stride] = line; prev = line
    return w, h, bpp, bytes(out)

def compare(a, b):
    wa, ha, ba, da = read_png(a); wb, hb, bb, db = read_png(b)
    if (wa, ha) != (wb, hb): return {'same_size': False, 'a': (wa, ha), 'b': (wb, hb)}
    n = wa * ha; maxd = 0; sumd = 0; over2 = 0; over8 = 0; over32 = 0
    for i in range(n):
        m = 0
        for c in range(3):
            dd = abs(da[i*ba+c] - db[i*bb+c])
            if dd > m: m = dd
        if m:
            sumd += m
            if m > maxd: maxd = m
            if m > 2: over2 += 1
            if m > 8: over8 += 1
            if m > 32: over32 += 1
    return {'same_size': True, 'size': (wa, ha), 'max': maxd, 'mean': round(sumd / n, 4), 'pct_over2': round(100.0*over2/n, 3), 'pct_over8': round(100.0*over8/n, 3), 'pct_over32': round(100.0*over32/n, 3)}

if __name__ == '__main__':
    a, b = sys.argv[1], sys.argv[2]
    print(compare(a, b))
