#!/usr/bin/env python3
"""Draws the pictures of README.md into assets/readme/.

Everything is drawn by this script: low resolution pixel art, enlarged four times without
smoothing. Nothing in it is taken from the game. Needs only Python 3 (no packages).

    python3 tools/make_readme_art.py            # all pictures
    python3 tools/make_readme_art.py banner     # one of: banner stats chart settings divider
"""
import math
import os
import struct
import sys
import zlib

SCALE = 4
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "readme")


# ----------------------------------------------------------------------------- basics

def rgb(h):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def mix(a, b, t):
    t = 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)
    return (int(a[0] + (b[0] - a[0]) * t + 0.5), int(a[1] + (b[1] - a[1]) * t + 0.5), int(a[2] + (b[2] - a[2]) * t + 0.5))


def scale_c(c, k):
    return (max(0, min(255, int(c[0] * k))), max(0, min(255, int(c[1] * k))), max(0, min(255, int(c[2] * k))))


BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def bayer(x, y):
    return (BAYER[y & 3][x & 3] + 0.5) / 16.0


def ramp(colors, t, x, y, sharp=1.0):
    """A colour of the list for t in 0..1, dithered between neighbours (sharp > 1: narrower dithered zones)."""
    t = 0.0 if t < 0.0 else (0.9999 if t > 0.9999 else t)
    f = t * (len(colors) - 1)
    i = int(f)
    frac = (f - i - 0.5) * sharp + 0.5
    return colors[i + 1] if frac > bayer(x, y) else colors[i]


def bands(colors, stops, f):
    """Hard bands: colors[k] while f < stops[k]."""
    for c, st in zip(colors, stops):
        if f < st:
            return c
    return colors[-1]


def h2(x, y, seed=0):
    n = (x * 374761393 + y * 668265263 + seed * 1442695041 + 0x9E3779B9) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    n ^= n >> 16
    return (n & 0xFFFFFF) / float(0x1000000)


def vnoise(x, y, seed=0, period=0):
    xi, yi = math.floor(x), math.floor(y)
    xf, yf = x - xi, y - yi
    u = xf * xf * (3 - 2 * xf)
    v = yf * yf * (3 - 2 * yf)
    x0, x1, y0, y1 = xi, xi + 1, yi, yi + 1
    if period:
        x0, x1, y0, y1 = x0 % period, x1 % period, y0 % period, y1 % period
    a, b, c, d = h2(x0, y0, seed), h2(x1, y0, seed), h2(x0, y1, seed), h2(x1, y1, seed)
    return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v


def fbm(x, y, seed=0, octaves=4, period=0):
    s, a, f, total = 0.0, 0.5, 1.0, 0.0
    for i in range(octaves):
        s += a * vnoise(x * f, y * f, seed + i * 17, int(period * f) if period else 0)
        total += a
        a *= 0.5
        f *= 2.0
    return s / total


class Canvas:
    def __init__(self, w, h, fill=(0, 0, 0)):
        self.w, self.h = w, h
        self.px = [[fill] * w for _ in range(h)]

    def put(self, x, y, c):
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[y][x] = c

    def get(self, x, y):
        x = 0 if x < 0 else (self.w - 1 if x >= self.w else x)
        y = 0 if y < 0 else (self.h - 1 if y >= self.h else y)
        return self.px[y][x]

    def rect(self, x0, y0, w, h, c):
        for y in range(max(0, y0), min(self.h, y0 + h)):
            row = self.px[y]
            for x in range(max(0, x0), min(self.w, x0 + w)):
                row[x] = c

    def frame(self, x0, y0, w, h, c):
        self.rect(x0, y0, w, 1, c)
        self.rect(x0, y0 + h - 1, w, 1, c)
        self.rect(x0, y0, 1, h, c)
        self.rect(x0 + w - 1, y0, 1, h, c)

    def save(self, name, scale=SCALE):
        os.makedirs(OUT, exist_ok=True)
        w, h = self.w * scale, self.h * scale
        raw = bytearray()
        for row in self.px:
            line = bytearray()
            for c in row:
                line += bytes(c) * scale
            raw += b"\x00" + line
            zero = b"\x02" + bytes(len(line))  # "up" filter: same as the row above
            for _ in range(scale - 1):
                raw += zero

        def chunk(tag, data):
            body = tag + data
            return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

        png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        png += chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
        path = os.path.join(OUT, name)
        with open(path, "wb") as f:
            f.write(png)
        print("%s  %dx%d  %d KB" % (name, w, h, (len(png) + 512) // 1024))


# ----------------------------------------------------------------------------- lettering

FONT = {
    "A": ".###.#...##...#######...##...##...#", "B": "####.#...##...#####.#...##...#####.",
    "C": ".###.#...##....#....#....#...#.###.", "D": "####.#...##...##...##...##...#####.",
    "E": "######....#....####.#....#....#####", "F": "######....#....####.#....#....#....",
    "G": ".###.#...##....#.####...##...#.####", "H": "#...##...##...#######...##...##...#",
    "I": ".###...#....#....#....#....#...###.", "J": "..###...#....#....#....#.#..#..##..",
    "K": "#...##..#.#.#..##...#.#..#..#.#...#", "L": "#....#....#....#....#....#....#####",
    "M": "#...###.###.#.##.#.##...##...##...#", "N": "#...###..##.#.##..###...##...##...#",
    "O": ".###.#...##...##...##...##...#.###.", "P": "####.#...##...#####.#....#....#....",
    "Q": ".###.#...##...##...##.#.##..#..##.#", "R": "####.#...##...#####.#.#..#..#.#...#",
    "S": ".#####....#.....###.....#....#####.", "T": "#####..#....#....#....#....#....#..",
    "U": "#...##...##...##...##...##...#.###.", "V": "#...##...##...##...##...#.#.#...#..",
    "W": "#...##...##...##.#.##.#.###.###...#", "X": "#...##...#.#.#...#...#.#.#...##...#",
    "Y": "#...##...#.#.#...#....#....#....#..", "Z": "#####....#...#...#...#...#....#####",
    "0": ".###.#...##..###.#.###..##...#.###.", "1": "..#...##....#....#....#....#...###.",
    "2": ".###.#...#....#...#...#...#...#####", "3": "####.....#....#.###.....#....#####.",
    "4": "...#...##..#.#.#..#.#####...#....#.", "5": "######....####.....#....##...#.###.",
    "6": "..##..#...#....####.#...##...#.###.", "7": "#####....#...#...#...#....#....#...",
    "8": ".###.#...##...#.###.#...##...#.###.", "9": ".###.#...##...#.####....#...#..##..",
    " ": "." * 35, ".": "." * 30 + "..#..", ",": "." * 25 + "..#..." + "#...",
    "+": "......#....#..#####..#....#........", "-": "." * 15 + "#####" + "." * 15,
    "/": "....#....#...#...#...#...#....#....", ":": ".......#.................#.........",
    "%": "##..###..#...#...#...#...#..###..##", "*": ".....#.#.#.###.#####.###.#.#.#.....",
    "x": "..........#...#.#.#...#...#.#.#...#", "(": "...#...#...#....#....#.....#.....#.",
    ")": ".#.....#.....#....#....#...#...#...", "!": "..#....#....#....#....#.........#..",
    ">": "#.....#.....#.....#...#...#...#....", "=": "..........#####.....#####..........",
    "'": "..#....#....#......................", "?": ".###.#...#....#...#....#.........#.",
    "}": "#.....##.....##.##..#.........#####",  # at least
    "^": "..#...###.#.#.#..#....#....#....#..",  # arrow up
    "~": ".......#.....#.#####...#...#.......",  # arrow right
    "|": "." * 15 + "..#.." + "." * 15,  # middle dot
    "[": ".###..#....#....#....#....#....###.", "]": ".###....#....#....#....#....#..###.",
}


def text_mask(text, sx=1, sy=1, gap=1, wobble=0.0, phase=0.0):
    """The letters as rows of 0/1, each font pixel sx by sy, with gap font pixels between letters.
    wobble moves whole letters up and down by that many pixels."""
    amp = int(math.ceil(abs(wobble)))
    cols = []
    for n, ch in enumerate(text):
        g = FONT.get(ch, FONT["?"])
        off = amp + (int(round(wobble * math.sin(n * 1.9 + phase))) if wobble else 0)
        for cx in range(5):
            col = [1 if g[r * 5 + cx] == "#" else 0 for r in range(7)]
            for _ in range(sx):
                cols.append((col, off))
        for _ in range(gap * sx):
            cols.append(([0] * 7, off))
    if cols:
        cols = cols[: len(cols) - gap * sx]
    h = 7 * sy + 2 * amp
    w = len(cols)
    mask = [[0] * w for _ in range(h)]
    for x, (col, off) in enumerate(cols):
        for r in range(7):
            if col[r]:
                for k in range(sy):
                    mask[off + r * sy + k][x] = 1
    return mask


def text_width(text, sx=1, gap=1):
    return len(text) * (5 + gap) * sx - gap * sx


def draw_text(cv, x, y, text, fill, sx=1, sy=1, gap=1, outline=None, shadow=None, shadow_off=(1, 1),
              wobble=0.0, phase=0.0, align="left"):
    """fill: a colour or a function (x, y, row fraction) -> colour."""
    mask = text_mask(text, sx, sy, gap, wobble, phase)
    h, w = len(mask), (len(mask[0]) if mask else 0)
    if align == "center":
        x -= w // 2
    elif align == "right":
        x -= w
    if shadow is not None:
        for j in range(h):
            for i in range(w):
                if mask[j][i]:
                    cv.put(x + i + shadow_off[0], y + j + shadow_off[1], shadow)
    if outline is not None:
        for j in range(h):
            for i in range(w):
                if mask[j][i]:
                    for dy in (-1, 0, 1):
                        for dx in (-1, 0, 1):
                            if dx or dy:
                                cv.put(x + i + dx, y + j + dy, outline)
    for j in range(h):
        for i in range(w):
            if mask[j][i]:
                c = fill(x + i, y + j, j / float(max(1, h - 1))) if callable(fill) else fill
                cv.put(x + i, y + j, c)
    return w


# ----------------------------------------------------------------------------- shared look

INK = rgb("#0a0312")
PAPER = rgb("#f6f0ff")
DIM = rgb("#a99bc4")
SURFACE = rgb("#160a22")
ACID = rgb("#b6ff3c")
GREEN = rgb("#35e04a")
MAGENTA = rgb("#ff2fb4")
CYAN = rgb("#21e6ff")
YELLOW = rgb("#ffff33")
ORANGE = rgb("#ff8a2a")

FLESH = [rgb("#1e040e"), rgb("#4d0f1f"), rgb("#8a2334"), rgb("#c2475a"), rgb("#ee8b8b"), rgb("#ffd0bc")]
VEIN = rgb("#4b1f9a")


def flesh_frame(cv, thick=8, seed=3, wob=3.0, corner=True):
    """An uneven, fleshy border around the whole picture."""
    w, h = cv.w, cv.h
    for y in range(h):
        for x in range(w):
            d = min(x, y, w - 1 - x, h - 1 - y)
            if d > thick + wob + 1:
                continue
            # where along the border this pixel sits
            s = (x if (y < h / 2.0) == (min(y, h - 1 - y) <= min(x, w - 1 - x)) else w + x) if min(y, h - 1 - y) <= min(x, w - 1 - x) else (2 * w + y if x < w / 2.0 else 2 * w + h + y)
            t = thick + wob * (2.0 * fbm(s * 0.09, 0.5, seed, 3) - 1.0) + 1.2 * math.sin(s * 0.23)
            if d >= t:
                continue
            if d >= t - 1.0:
                cv.put(x, y, INK)
                continue
            n = fbm(x * 0.11, y * 0.11, seed + 5, 2)
            ridge = 1.0 - abs(2.0 * n - 1.0)
            round_ = math.sin(math.pi * min(1.0, (d + 0.5) / t))
            shade = 0.10 + 0.66 * round_ + 0.16 * (fbm(x * 0.3, y * 0.3, seed + 9, 2) - 0.5)
            c = ramp(FLESH, shade, x, y, 1.8)
            if ridge > 0.955 and 1 <= d <= t - 2.0:
                c = VEIN
            if d == 0:
                c = FLESH[0]
            cv.put(x, y, c)
    if corner:
        r = thick - 1
        for (cx, cy) in ((r + 1, r + 1), (w - 2 - r, r + 1), (r + 1, h - 2 - r), (w - 2 - r, h - 2 - r)):
            for y in range(cy - r - 1, cy + r + 2):
                for x in range(cx - r - 1, cx + r + 2):
                    dd = math.hypot(x - cx, y - cy)
                    if dd <= r + 0.6:
                        if dd > r - 0.6:
                            c = INK
                        elif dd > r * 0.62:
                            c = ramp(FLESH[2:], 0.25 + 0.6 * (1.0 - (y - cy + r) / (2.0 * r)), x, y)
                        elif dd > r * 0.3:
                            c = ACID if (x + y) & 1 else GREEN
                        else:
                            c = INK
                        cv.put(x, y, c)
            cv.put(cx - 1, cy - 1, PAPER)


def panel(cv, x0, y0, w, h, accent, seed=0):
    """A dark plate with a two pixel dithered rim in an accent colour."""
    dark = scale_c(accent, 0.35)
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            d = min(x - x0, y - y0, x0 + w - 1 - x, y0 + h - 1 - y)
            if d == 0:
                c = INK
            elif d == 1:
                c = accent
            elif d == 2:
                c = dark if (x + y) & 1 else accent
            elif d == 3:
                c = INK
            else:
                n = fbm(x * 0.33, y * 0.33, seed + 40, 2)
                c = ramp([rgb("#0d0516"), SURFACE, rgb("#21102f")], 0.2 + 0.7 * n, x, y)
            cv.put(x, y, c)


# ----------------------------------------------------------------------------- banner

def banner():
    W, H = 320, 128
    cv = Canvas(W, H)
    HZ = 80  # horizon
    sky_ramp = [rgb("#070214"), rgb("#150840"), rgb("#33107a"), rgb("#7a14a4"), rgb("#d6229c"), rgb("#ff6a5c"), rgb("#ffd23c")]

    # sky: a small cloud texture, tiled and bent
    for y in range(0, HZ + 1):
        for x in range(W):
            u = (x + 26.0 * math.sin(y * 0.07 + 0.6)) / 11.0
            v = y / 6.0 + 2.5 * math.sin(x * 0.021)
            cl = fbm(u, v, 11, 2, period=8)
            hy = y / float(HZ)
            t = 0.03 + 0.46 * cl * (0.35 + 0.65 * hy) + 0.50 * hy ** 2.4
            cv.put(x, y, ramp(sky_ramp, t, x, y, 1.7))

    # something large watches from the horizon
    ex, ey, er = 236, 74, 20
    for y in range(ey - er, HZ + 1):
        for x in range(ex - er, ex + er + 1):
            d = math.hypot(x - ex, y - ey)
            if d > er:
                continue
            di = math.hypot(x - (ex - 3), y - (ey - 2))  # the iris looks a little to the left
            if di <= 3.2:
                c = INK
            elif di <= 8.6:
                c = bands([ACID, GREEN, rgb("#157a3a")], [0.45, 0.8, 9], (di - 3.2) / 5.4)
                if int(math.atan2(y - ey + 2, x - ex + 3) * 5.1) % 2 == 0 and di > 5:
                    c = scale_c(c, 0.72)
            elif di <= 9.6:
                c = INK
            else:
                c = ramp([rgb("#fff6dc"), rgb("#ffd9c8"), rgb("#ff9aa8"), MAGENTA], (d / er) ** 2.2, x, y, 1.6)
                ang = math.atan2(y - ey, x - ex)
                if d > 11 and abs(math.sin(ang * 3.5 + 0.6 * math.sin(d * 0.7))) < 0.09:
                    c = rgb("#d81e3c")
            if d > er - 1.0:
                c = INK
            cv.put(x, y, c)
    cv.put(ex - 5, ey - 5, PAPER)
    cv.put(ex - 4, ey - 5, PAPER)
    cv.put(ex - 5, ey - 4, PAPER)

    # blocks on the horizon
    blocks = [(13, 19, 15, 5), (34, 13, 22, 2), (49, 22, 11, 7), (76, 16, 18, 3), (176, 15, 12, 9), (266, 18, 21, 4), (286, 21, 14, 6)]
    for (bx, bw, bh, sd) in blocks:
        body = [rgb("#0b0220"), rgb("#14063a")]
        lit = [CYAN, YELLOW, MAGENTA, ACID][sd % 4]
        for y in range(HZ - bh, HZ + 1):
            for x in range(bx, bx + bw):
                c = body[1] if (x - bx) * 2 > bw else body[0]
                wx, wy = (x - bx) % 4, (y - (HZ - bh)) % 4
                if 1 <= wx <= 2 and 1 <= wy <= 2 and h2((x - bx) // 4, (y - (HZ - bh)) // 4, sd) > 0.45 and y < HZ - 1 and x < bx + bw - 1:
                    c = lit
                cv.put(x, y, c)
        cv.rect(bx, HZ - bh, bw, 1, rgb("#4a22a0"))
    # a pyramid
    px_, pw, ph = 126, 44, 21
    for y in range(HZ - ph, HZ + 1):
        half = (y - (HZ - ph)) * pw / (2.0 * ph)
        for x in range(int(px_ - half), int(px_ + half) + 1):
            c = rgb("#1c0848") if x < px_ else (rgb("#9a18b0") if (y & 1) else rgb("#7412a0"))
            cv.put(x, y, c)

    # the floor: a chequered plane that mirrors what is above it
    fa, fb = rgb("#12042e"), rgb("#8fe62e")
    for y in range(HZ + 1, H):
        dy = y - HZ
        z = 30.0 / dy
        for x in range(W):
            u = (x - W / 2.0) * z * 0.105
            v = z * 3.0 + 0.3
            chk = (int(math.floor(u)) + int(math.floor(v))) & 1
            tex = h2(int(math.floor(u * 4.0)), int(math.floor(v * 4.0)), 21)
            c = scale_c(fb if chk else fa, 1.0 + 0.30 * (tex - 0.5) * min(1.0, dy / 22.0))
            cell = 1.0 / (z * 0.105)  # width of a square here, in pixels
            c = mix(c, rgb("#4a6a2c"), max(0.0, min(1.0, (2.6 - cell) / 1.4)))
            # mirror
            my = HZ - int(dy * 0.9)
            refl = cv.get(x, max(0, my))
            c = mix(c, refl, 0.45 * math.exp(-dy / 14.0) + 0.08)
            # haze at the horizon
            c = mix(c, rgb("#c23aa0"), 0.85 * math.exp(-dy / 4.5))
            cv.put(x, y, c)

    # lettering
    def title_fill(x, y, f):
        return bands([rgb("#ffffff"), YELLOW, ACID, GREEN], [0.13, 0.50, 0.78, 9], f)

    draw_text(cv, W // 2, 22, "SILICON SQUAD", title_fill, sx=3, sy=4, gap=1, outline=INK, shadow=MAGENTA,
              shadow_off=(3, 3), wobble=1.0, phase=0.4, align="center")
    draw_text(cv, W // 2, 89, "CRUELTY SQUAD FOR MAC", lambda x, y, f: bands([PAPER, rgb("#ffb8ea"), MAGENTA], [0.3, 0.65, 9], f),
              sx=2, sy=2, gap=1, outline=INK, shadow=rgb("#2a0a5a"), shadow_off=(2, 2), align="center")
    tag = "NATIVE ON APPLE SILICON  |  V2.1  |  1000+ FPS"
    tw = text_width(tag)
    for y in range(107, 118):
        for x in range(W // 2 - tw // 2 - 6, W // 2 + tw // 2 + 7):
            cv.put(x, y, mix(cv.get(x, y), INK, 0.78))
    draw_text(cv, W // 2, 109, tag, PAPER, align="center")

    # the port's frame rate counter
    draw_text(cv, 15, 13, "1135 FPS", YELLOW, outline=INK)

    flesh_frame(cv, thick=8, seed=3)
    cv.save("banner.png")


# ----------------------------------------------------------------------------- stat tiles

def stats():
    tiles = [
        ("19/19", ["LEVELS OVER", "1000 FPS"], ACID),
        ("x6.5", ["AS FAST AS", "VERSION 1"], MAGENTA),
        ("x1.8", ["AS FAST AS", "VERSION 2"], CYAN),
        ("RT", ["RAY TRACED", "REFLECTIONS"], YELLOW),
    ]
    TW, TH, GAP = 77, 60, 4
    W, H = 4 * TW + 3 * GAP, TH
    cv = Canvas(W, H, rgb("#0d0516"))
    for i, (big, lines, accent) in enumerate(tiles):
        x0 = i * (TW + GAP)
        panel(cv, x0, 0, TW, TH, accent, seed=i)
        draw_text(cv, x0 + TW // 2, 8, big, lambda x, y, f, a=accent: bands([PAPER, a, scale_c(a, 0.7)], [0.2, 0.72, 9], f),
                  sx=2, sy=3, gap=1, outline=INK, shadow=scale_c(accent, 0.32), shadow_off=(2, 2), align="center")
        for j, line in enumerate(lines):
            draw_text(cv, x0 + TW // 2, 36 + j * 10, line, PAPER if j == 0 else DIM, align="center")
    cv.save("stats.png")


# ----------------------------------------------------------------------------- chart

V1 = [318, 304, 214, 231, 244, 211, 322, 203, 306, 371, 326, 357, 319, 328, 281, 227, 257, 283, 318]
V2 = [1262, 861, 527, 670, 700, 494, 1556, 427, 1765, 2739, 1236, 3023, 1194, 1131, 752, 938, 898, 967, 1049]
V21 = [1734, 1612, 1149, 1546, 1527, 1135, 1993, 1475, 2841, 2996, 2347, 3138, 1693, 2362, 1523, 1890, 1668, 1749, 1967]
SERIES = [rgb("#3a7d44"), rgb("#6cc04a"), rgb("#d2ff52")]  # one hue, darker to lighter: version 1, 2, 2.1


def marker(cv, x, y, kind):
    c = SERIES[kind]
    if kind == 0:  # ring
        for (dx, dy) in ((-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)):
            cv.put(x + dx, y + dy, c)
    elif kind == 1:  # block
        cv.rect(x - 1, y - 1, 3, 3, c)
    else:  # larger diamond
        for dy in range(-2, 3):
            for dx in range(-2, 3):
                if abs(dx) + abs(dy) <= 2:
                    cv.put(x + dx, y + dy, c)


def chart():
    W, H = 320, 236
    cv = Canvas(W, H, SURFACE)
    grid = rgb("#2b1a3e")
    X0, X1, Y0, ROW = 26, 288, 50, 9
    fmax = 3300.0

    def fx(v):
        return X0 + int(round(v / fmax * (X1 - X0)))

    draw_text(cv, 8, 8, "FRAMES PER SECOND AT THE START OF EACH LEVEL", PAPER)
    draw_text(cv, 8, 19, "1280x720, VSYNC OFF, M5 MAX, BEST OF 3 RUNS", DIM)

    # legend
    lx = 10
    for k, name in enumerate(["VERSION 1", "VERSION 2", "VERSION 2.1"]):
        marker(cv, lx, 34, k)
        lx += 6
        lx += draw_text(cv, lx, 31, name, PAPER) + 12

    bottom = Y0 + 19 * ROW
    for t in (0, 1000, 2000, 3000):
        x = fx(t)
        if t == 1000:
            for y in range(Y0 - 2, bottom + 1):
                if (y // 2) % 2 == 0:
                    cv.put(x, y, DIM)
        else:
            cv.rect(x, Y0 - 2, 1, bottom - Y0 + 3, grid)
        draw_text(cv, x, bottom + 5, str(t), DIM, align="center")
    draw_text(cv, fx(3000) + 16, bottom + 5, "FPS", DIM)

    for i in range(19):
        y = Y0 + i * ROW + 4
        draw_text(cv, 20, y - 3, str(i), DIM, align="right")
        a, b, c = fx(V1[i]), fx(V2[i]), fx(V21[i])
        cv.rect(a, y, c - a, 1, rgb("#4a3a63"))
        marker(cv, a, y, 0)
        marker(cv, b, y, 1)
        marker(cv, c, y, 2)
    # the two ends of version 2.1, in words
    lo, hi = V21.index(min(V21)), V21.index(max(V21))
    for i in (lo, hi):
        y = Y0 + i * ROW + 1
        draw_text(cv, fx(V21[i]) + 6, y, str(V21[i]), PAPER)
    cv.frame(0, 0, W, H, INK)
    cv.frame(1, 1, W - 2, H - 2, SERIES[0])
    cv.save("fps.png")


# ----------------------------------------------------------------------------- settings

def settings():
    W, H = 320, 88
    cv = Canvas(W, H, rgb("#0d0516"))
    panel(cv, 0, 0, W, H, MAGENTA, seed=7)
    draw_text(cv, 12, 9, "ADDED TO THE GAME'S SETTINGS SCREEN", DIM)

    def box(x, y, on, label, accent):
        cv.rect(x, y, 9, 9, INK)
        cv.frame(x, y, 9, 9, PAPER)
        if on:
            for k in range(5):
                cv.put(x + 2 + k, y + 2 + k, accent)
                cv.put(x + 6 - k, y + 2 + k, accent)
        draw_text(cv, x + 14, y + 1, label, PAPER)

    box(12, 23, False, "VSYNC", ACID)
    box(12, 37, True, "SHOW FPS", YELLOW)
    box(12, 51, True, "RAY TRACING", CYAN)
    box(12, 65, True, "RENDER THREAD", ACID)

    # the cap slider
    sx0, sx1, sy = 150, 300, 36
    draw_text(cv, sx0, 24, "FPS CAP: 300", PAPER)
    cv.rect(sx0, sy + 3, sx1 - sx0, 3, INK)
    cv.frame(sx0 - 1, sy + 2, sx1 - sx0 + 2, 5, DIM)
    knob = sx0 + int((300 - 60) / float(1000 - 60) * (sx1 - sx0))
    for x in range(sx0, knob):
        cv.put(x, sy + 4, ACID)
    cv.rect(knob - 2, sy - 1, 5, 11, PAPER)
    cv.frame(knob - 2, sy - 1, 5, 11, INK)
    draw_text(cv, sx0, 51, "60", DIM)
    draw_text(cv, sx1, 51, "OFF", DIM, align="right")
    draw_text(cv, sx0, 66, "USED WHILE VSYNC IS OFF", DIM)
    cv.save("settings.png")


# ----------------------------------------------------------------------------- divider

def divider():
    """A length of the banner's border, with a stud every so often."""
    W, H = 320, 9
    cv = Canvas(W, H, INK)
    for y in range(H):
        for x in range(W):
            d = min(y, H - 1 - y)
            if d == 0:
                continue
            t = (y - 0.5) / float(H - 1)
            shade = 0.12 + 0.70 * math.sin(math.pi * t) + 0.14 * (fbm(x * 0.3, y * 0.3, 31, 2) - 0.5)
            c = ramp(FLESH, shade, x, y, 1.8)
            n = fbm(x * 0.11, y * 0.25, 33, 2)
            if 1.0 - abs(2.0 * n - 1.0) > 0.955 and 2 <= y <= H - 3:
                c = VEIN
            cv.put(x, y, c)
    for cx in range(20, W, 40):
        cy = H // 2
        for y in range(H):
            for x in range(cx - 4, cx + 5):
                dd = math.hypot(x - cx, y - cy)
                if dd <= 4.3:
                    cv.put(x, y, INK if dd > 3.3 else ((ACID if (x + y) & 1 else GREEN) if dd > 1.2 else INK))
    cv.save("divider.png")


if __name__ == "__main__":
    todo = sys.argv[1:] or ["banner", "stats", "chart", "settings", "divider"]
    for name in todo:
        {"banner": banner, "stats": stats, "chart": chart, "settings": settings, "divider": divider}[name]()
