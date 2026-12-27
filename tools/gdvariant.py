"""Godot 3.x binary Variant (marshalls) decoder/encoder + text formatter.

Only what is needed for project.binary and .gdc constant tables.
"""
import math
import struct

NIL, BOOL, INT, REAL, STRING, VECTOR2, RECT2, VECTOR3, TRANSFORM2D, PLANE, QUAT, \
    AABB, BASIS, TRANSFORM, COLOR, NODE_PATH, RID, OBJECT, DICTIONARY, ARRAY, \
    POOL_BYTE, POOL_INT, POOL_REAL, POOL_STRING, POOL_VEC2, POOL_VEC3, POOL_COLOR = range(27)

FLAG_64 = 1 << 16

_FLOATS = {VECTOR2: 2, RECT2: 4, VECTOR3: 3, TRANSFORM2D: 6, PLANE: 4, QUAT: 4,
           AABB: 6, BASIS: 9, TRANSFORM: 12, COLOR: 4}
_NAMES = {VECTOR2: "Vector2", RECT2: "Rect2", VECTOR3: "Vector3", TRANSFORM2D: "Transform2D",
          PLANE: "Plane", QUAT: "Quat", AABB: "AABB", BASIS: "Basis", TRANSFORM: "Transform",
          COLOR: "Color", POOL_BYTE: "PoolByteArray", POOL_INT: "PoolIntArray",
          POOL_REAL: "PoolRealArray", POOL_STRING: "PoolStringArray",
          POOL_VEC2: "PoolVector2Array", POOL_VEC3: "PoolVector3Array",
          POOL_COLOR: "PoolColorArray"}


class V:
    """A typed non-primitive variant value."""
    __slots__ = ("t", "v")

    def __init__(self, t, v):
        self.t, self.v = t, v

    def __repr__(self):
        return "V(%s, %r)" % (_NAMES.get(self.t, self.t), self.v)

    def __eq__(self, o):
        return isinstance(o, V) and o.t == self.t and o.v == self.v

    def __hash__(self):
        return hash((self.t, repr(self.v)))


class Real(float):
    """float that remembers it was a REAL (so 1.0 prints as 1.0, not 1)."""
    is64 = False


def _pad4(n):
    return (4 - n % 4) % 4


def decode(buf, pos=0):
    """Return (value, new_pos)."""
    (hdr,) = struct.unpack_from("<I", buf, pos)
    pos += 4
    t = hdr & 0xFFFF
    f64 = bool(hdr & FLAG_64)
    if t == NIL:
        return None, pos
    if t == BOOL:
        return bool(struct.unpack_from("<I", buf, pos)[0]), pos + 4
    if t == INT:
        if f64:
            return struct.unpack_from("<q", buf, pos)[0], pos + 8
        return struct.unpack_from("<i", buf, pos)[0], pos + 4
    if t == REAL:
        if f64:
            r = Real(struct.unpack_from("<d", buf, pos)[0])
            r.is64 = True
            return r, pos + 8
        return Real(struct.unpack_from("<f", buf, pos)[0]), pos + 4
    if t == STRING:
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        s = bytes(buf[pos:pos + n]).decode("utf-8", "replace")
        return s, pos + n + _pad4(n)
    if t in _FLOATS:
        n = _FLOATS[t]
        return V(t, struct.unpack_from("<%df" % n, buf, pos)), pos + 4 * n
    if t == NODE_PATH:
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        if n & 0x80000000:
            names = n & 0x7FFFFFFF
            subnames, flags = struct.unpack_from("<II", buf, pos)
            pos += 8
            if flags & 2:
                subnames += 1
            parts = []
            for _ in range(names + subnames):
                (ln,) = struct.unpack_from("<I", buf, pos)
                pos += 4
                parts.append(bytes(buf[pos:pos + ln]).decode("utf-8", "replace"))
                pos += ln + _pad4(ln)
            path = ("/" if flags & 1 else "") + "/".join(parts[:names])
            if subnames:
                path += ":" + ":".join(parts[names:])
            return V(NODE_PATH, path), pos
        s = bytes(buf[pos:pos + n]).decode("utf-8", "replace")
        return V(NODE_PATH, s), pos + n + _pad4(n)
    if t == RID:
        return V(RID, None), pos
    if t == OBJECT:
        if hdr & FLAG_64:  # ENCODE_FLAG_OBJECT_AS_ID shares the bit
            return V(OBJECT, ("id", struct.unpack_from("<Q", buf, pos)[0])), pos + 8
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        cls = bytes(buf[pos:pos + n]).decode("utf-8", "replace")
        pos += n + _pad4(n)
        if not cls:
            return V(OBJECT, None), pos
        (cnt,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        props = []
        for _ in range(cnt):
            (ln,) = struct.unpack_from("<I", buf, pos)
            pos += 4
            name = bytes(buf[pos:pos + ln]).decode("utf-8", "replace")
            pos += ln + _pad4(ln)
            val, pos = decode(buf, pos)
            props.append((name, val))
        return V(OBJECT, (cls, props)), pos
    if t == DICTIONARY:
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        n &= 0x7FFFFFFF
        items = []
        for _ in range(n):
            k, pos = decode(buf, pos)
            v, pos = decode(buf, pos)
            items.append((k, v))
        return V(DICTIONARY, items), pos
    if t == ARRAY:
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        n &= 0x7FFFFFFF
        items = []
        for _ in range(n):
            v, pos = decode(buf, pos)
            items.append(v)
        return V(ARRAY, items), pos
    if t == POOL_BYTE:
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        return V(t, bytes(buf[pos:pos + n])), pos + n + _pad4(n)
    if t == POOL_INT:
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        return V(t, struct.unpack_from("<%di" % n, buf, pos)), pos + 4 * n
    if t == POOL_REAL:
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        return V(t, struct.unpack_from("<%df" % n, buf, pos)), pos + 4 * n
    if t == POOL_STRING:
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        out = []
        for _ in range(n):
            (ln,) = struct.unpack_from("<I", buf, pos)
            pos += 4
            out.append(bytes(buf[pos:pos + ln]).rstrip(b"\0").decode("utf-8", "replace"))
            pos += ln + _pad4(ln)
        return V(t, out), pos
    if t in (POOL_VEC2, POOL_VEC3, POOL_COLOR):
        k = {POOL_VEC2: 2, POOL_VEC3: 3, POOL_COLOR: 4}[t]
        (n,) = struct.unpack_from("<I", buf, pos)
        pos += 4
        flat = struct.unpack_from("<%df" % (n * k), buf, pos)
        return V(t, [flat[i * k:(i + 1) * k] for i in range(n)]), pos + 4 * n * k
    raise ValueError("unsupported variant type %d at %d" % (t, pos - 4))


def fmt_real(x, is64=False):
    """Format a float the way it will round-trip through Godot's parser."""
    if math.isinf(x):
        return "inf" if x > 0 else "-inf"
    if math.isnan(x):
        return "nan"
    if x == int(x) and abs(x) < 1e15:
        return "%d.0" % int(x)
    if is64:
        return repr(float(x))
    # shortest repr that round-trips as float32
    for prec in range(1, 10):
        s = "%.*g" % (prec, x)
        if struct.unpack("<f", struct.pack("<f", float(s)))[0] == x:
            break
    else:
        s = "%.9g" % x
    if "e" in s or "E" in s:
        return s
    if "." not in s:
        s += ".0"
    return s


def fmt_string(s):
    out = ['"']
    for ch in s:
        o = ord(ch)
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\t":
            out.append("\\t")
        elif ch == "\r":
            out.append("\\r")
        elif o == 7:
            out.append("\\a")
        elif o == 8:
            out.append("\\b")
        elif o == 12:
            out.append("\\f")
        elif o == 11:
            out.append("\\v")
        elif o < 32:
            out.append("\\u%04x" % o)
        else:
            out.append(ch)
    out.append('"')
    return "".join(out)


def fmt(v):
    """GDScript source text for a decoded variant."""
    if v is None:
        return "null"
    if v is True:
        return "true"
    if v is False:
        return "false"
    if isinstance(v, Real):
        return fmt_real(float(v), v.is64)
    if isinstance(v, float):
        return fmt_real(v, True)
    if isinstance(v, int):
        return str(v)
    if isinstance(v, str):
        return fmt_string(v)
    if isinstance(v, V):
        t = v.t
        if t in _FLOATS:
            return "%s(%s)" % (_NAMES[t], ", ".join(fmt_real(x) for x in v.v))
        if t == NODE_PATH:
            return "NodePath(%s)" % fmt_string(v.v)
        if t == ARRAY:
            return "[" + ", ".join(fmt(x) for x in v.v) + "]"
        if t == DICTIONARY:
            return "{" + ", ".join("%s: %s" % (fmt(k), fmt(x)) for k, x in v.v) + "}"
        if t == POOL_STRING:
            return "PoolStringArray([" + ", ".join(fmt_string(x) for x in v.v) + "])"
        if t == POOL_BYTE:
            return "PoolByteArray([" + ", ".join(str(b) for b in v.v) + "])"
        if t == POOL_INT:
            return "PoolIntArray([" + ", ".join(str(b) for b in v.v) + "])"
        if t == POOL_REAL:
            return "PoolRealArray([" + ", ".join(fmt_real(b) for b in v.v) + "])"
        if t in (POOL_VEC2, POOL_VEC3, POOL_COLOR):
            inner = {POOL_VEC2: "Vector2", POOL_VEC3: "Vector3", POOL_COLOR: "Color"}[t]
            return "%s([%s])" % (_NAMES[t], ", ".join(
                "%s(%s)" % (inner, ", ".join(fmt_real(x) for x in e)) for e in v.v))
        if t == OBJECT:
            if v.v is None:
                return "null"
            return "<Object %r>" % (v.v,)
        if t == RID:
            return "RID()"
    raise ValueError("cannot format %r" % (v,))
