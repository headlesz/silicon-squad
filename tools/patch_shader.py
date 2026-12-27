#!/usr/bin/env python3
"""Patches the game's full-screen palette shader so that it reads the screen at mipmap level 0.

usage: patch_shader.py <project dir>

The shader only ever reads the screen where it draws, so the level 0 read gives the same
pixels; said explicitly, the engine does not have to build a blurred mipmap chain of the
whole screen for it on every frame.
"""
import sys

path = sys.argv[1].rstrip("/") + "/Shaders/PaletteLimiter.shader"
s = open(path, encoding="utf-8").read()
edits = [
    ("texture(SCREEN_TEXTURE, SCREEN_UV + uv)", "textureLod(SCREEN_TEXTURE, SCREEN_UV + uv, 0.0)", 2),
    ("texture(SCREEN_TEXTURE, SCREEN_UV)", "textureLod(SCREEN_TEXTURE, SCREEN_UV, 0.0)", 1),
]
for old, new, count in edits:
    if s.count(old) != count:
        raise SystemExit("%s: expected %d x %r, found %d" % (path, count, old, s.count(old)))
    s = s.replace(old, new)
open(path, "w", encoding="utf-8").write(s)
print("patched " + path)
