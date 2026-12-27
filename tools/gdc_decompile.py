#!/usr/bin/env python3
"""GDScript bytecode v13 (Godot 3.2 - 3.6) -> source text.

usage: gdc_decompile.py <in.gdc> [out.gd]
       gdc_decompile.py --tree <srcroot> <dstroot>     (all *.gdc, mirrored as *.gd)

The .gdc format is just the tokenizer output, so the result is the original
program minus comments and original spacing.
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gdvariant as gv  # noqa: E402

TOKENS = """EMPTY IDENTIFIER CONSTANT SELF BUILT_IN_TYPE BUILT_IN_FUNC OP_IN OP_EQUAL
OP_NOT_EQUAL OP_LESS OP_LESS_EQUAL OP_GREATER OP_GREATER_EQUAL OP_AND OP_OR OP_NOT OP_ADD
OP_SUB OP_MUL OP_DIV OP_MOD OP_SHIFT_LEFT OP_SHIFT_RIGHT OP_ASSIGN OP_ASSIGN_ADD
OP_ASSIGN_SUB OP_ASSIGN_MUL OP_ASSIGN_DIV OP_ASSIGN_MOD OP_ASSIGN_SHIFT_LEFT
OP_ASSIGN_SHIFT_RIGHT OP_ASSIGN_BIT_AND OP_ASSIGN_BIT_OR OP_ASSIGN_BIT_XOR OP_BIT_AND
OP_BIT_OR OP_BIT_XOR OP_BIT_INVERT CF_IF CF_ELIF CF_ELSE CF_FOR CF_WHILE CF_BREAK
CF_CONTINUE CF_PASS CF_RETURN CF_MATCH PR_FUNCTION PR_CLASS PR_CLASS_NAME PR_EXTENDS PR_IS
PR_ONREADY PR_TOOL PR_STATIC PR_EXPORT PR_SETGET PR_CONST PR_VAR PR_AS PR_VOID PR_ENUM
PR_PRELOAD PR_ASSERT PR_YIELD PR_SIGNAL PR_BREAKPOINT PR_REMOTE PR_SYNC PR_MASTER PR_SLAVE
PR_PUPPET PR_REMOTESYNC PR_MASTERSYNC PR_PUPPETSYNC BRACKET_OPEN BRACKET_CLOSE
CURLY_BRACKET_OPEN CURLY_BRACKET_CLOSE PARENTHESIS_OPEN PARENTHESIS_CLOSE COMMA SEMICOLON
PERIOD QUESTION_MARK COLON DOLLAR FORWARD_ARROW NEWLINE CONST_PI CONST_TAU WILDCARD
CONST_INF CONST_NAN ERROR EOF CURSOR""".split()
T = {name: i for i, name in enumerate(TOKENS)}

TEXT = {
    "SELF": "self", "OP_IN": "in", "OP_EQUAL": "==", "OP_NOT_EQUAL": "!=", "OP_LESS": "<",
    "OP_LESS_EQUAL": "<=", "OP_GREATER": ">", "OP_GREATER_EQUAL": ">=", "OP_AND": "and",
    "OP_OR": "or", "OP_NOT": "not", "OP_ADD": "+", "OP_SUB": "-", "OP_MUL": "*", "OP_DIV": "/",
    "OP_MOD": "%", "OP_SHIFT_LEFT": "<<", "OP_SHIFT_RIGHT": ">>", "OP_ASSIGN": "=",
    "OP_ASSIGN_ADD": "+=", "OP_ASSIGN_SUB": "-=", "OP_ASSIGN_MUL": "*=", "OP_ASSIGN_DIV": "/=",
    "OP_ASSIGN_MOD": "%=", "OP_ASSIGN_SHIFT_LEFT": "<<=", "OP_ASSIGN_SHIFT_RIGHT": ">>=",
    "OP_ASSIGN_BIT_AND": "&=", "OP_ASSIGN_BIT_OR": "|=", "OP_ASSIGN_BIT_XOR": "^=",
    "OP_BIT_AND": "&", "OP_BIT_OR": "|", "OP_BIT_XOR": "^", "OP_BIT_INVERT": "~",
    "CF_IF": "if", "CF_ELIF": "elif", "CF_ELSE": "else", "CF_FOR": "for", "CF_WHILE": "while",
    "CF_BREAK": "break", "CF_CONTINUE": "continue", "CF_PASS": "pass", "CF_RETURN": "return",
    "CF_MATCH": "match", "PR_FUNCTION": "func", "PR_CLASS": "class",
    "PR_CLASS_NAME": "class_name", "PR_EXTENDS": "extends", "PR_IS": "is",
    "PR_ONREADY": "onready", "PR_TOOL": "tool", "PR_STATIC": "static", "PR_EXPORT": "export",
    "PR_SETGET": "setget", "PR_CONST": "const", "PR_VAR": "var", "PR_AS": "as",
    "PR_VOID": "void", "PR_ENUM": "enum", "PR_PRELOAD": "preload", "PR_ASSERT": "assert",
    "PR_YIELD": "yield", "PR_SIGNAL": "signal", "PR_BREAKPOINT": "breakpoint",
    "PR_REMOTE": "remote", "PR_SYNC": "sync", "PR_MASTER": "master", "PR_SLAVE": "slave",
    "PR_PUPPET": "puppet", "PR_REMOTESYNC": "remotesync", "PR_MASTERSYNC": "mastersync",
    "PR_PUPPETSYNC": "puppetsync", "BRACKET_OPEN": "[", "BRACKET_CLOSE": "]",
    "CURLY_BRACKET_OPEN": "{", "CURLY_BRACKET_CLOSE": "}", "PARENTHESIS_OPEN": "(",
    "PARENTHESIS_CLOSE": ")", "COMMA": ",", "SEMICOLON": ";", "PERIOD": ".",
    "QUESTION_MARK": "?", "COLON": ":", "DOLLAR": "$", "FORWARD_ARROW": "->",
    "CONST_PI": "PI", "CONST_TAU": "TAU", "WILDCARD": "_", "CONST_INF": "INF",
    "CONST_NAN": "NAN",
}

BUILTIN_TYPES = ["null", "bool", "int", "float", "String", "Vector2", "Rect2", "Vector3",
                 "Transform2D", "Plane", "Quat", "AABB", "Basis", "Transform", "Color",
                 "NodePath", "RID", "Object", "Dictionary", "Array", "PoolByteArray",
                 "PoolIntArray", "PoolRealArray", "PoolStringArray", "PoolVector2Array",
                 "PoolVector3Array", "PoolColorArray"]

BUILTIN_FUNCS = """sin cos tan sinh cosh tanh asin acos atan atan2 sqrt fmod fposmod posmod
floor ceil round abs sign pow log exp is_nan is_inf is_equal_approx is_zero_approx ease
decimals step_decimals stepify lerp lerp_angle inverse_lerp range_lerp smoothstep
move_toward dectime randomize randi randf rand_range seed rand_seed deg2rad rad2deg
linear2db db2linear polar2cartesian cartesian2polar wrapi wrapf max min clamp nearest_po2
weakref funcref convert typeof type_exists char ord str print printt prints printerr
printraw print_debug push_error push_warning var2str str2var var2bytes bytes2var range load
inst2dict dict2inst validate_json parse_json to_json hash Color8 ColorN print_stack
get_stack instance_from_id len is_instance_valid deep_equal""".split()

BINARY = {T[n] for n in TOKENS if n.startswith("OP_")} - {T["OP_NOT"], T["OP_BIT_INVERT"]}
BINARY |= {T["PR_IS"], T["PR_AS"], T["FORWARD_ARROW"], T["CF_IF"], T["CF_ELSE"]}
KEYWORDS = {T[n] for n in TOKENS if n.startswith(("CF_", "PR_"))} | \
    {T["OP_IN"], T["OP_AND"], T["OP_OR"], T["OP_NOT"]}
OPENERS = {T["PARENTHESIS_OPEN"], T["BRACKET_OPEN"], T["CURLY_BRACKET_OPEN"]}
CLOSERS = {T["PARENTHESIS_CLOSE"], T["BRACKET_CLOSE"], T["CURLY_BRACKET_CLOSE"]}
VALUE_END = {T["IDENTIFIER"], T["CONSTANT"], T["SELF"], T["PARENTHESIS_CLOSE"],
             T["BRACKET_CLOSE"], T["CURLY_BRACKET_CLOSE"], T["CONST_PI"], T["CONST_TAU"],
             T["CONST_INF"], T["CONST_NAN"], T["BUILT_IN_TYPE"], T["BUILT_IN_FUNC"],
             T["WILDCARD"]}


def parse(data):
    if data[:4] != b"GDSC":
        raise ValueError("not a gdc file")
    ver, n_id, n_const, n_line, n_tok = struct.unpack_from("<5I", data, 4)
    if ver != 13:
        raise ValueError("bytecode version %d not supported" % ver)
    pos = 24
    idents = []
    for _ in range(n_id):
        (ln,) = struct.unpack_from("<I", data, pos)
        pos += 4
        raw = bytes(b ^ 0xB6 for b in data[pos:pos + ln])
        pos += ln
        idents.append(raw.split(b"\0", 1)[0].decode("utf-8"))
    consts = []
    for _ in range(n_const):
        v, pos = gv.decode(data, pos)
        consts.append(v)
    lines = {}
    for _ in range(n_line):
        tok, lc = struct.unpack_from("<II", data, pos)
        pos += 8
        lines[tok] = lc & 0xFFFFFF
    toks = []
    for _ in range(n_tok):
        if data[pos] & 0x80:
            toks.append(struct.unpack_from("<I", data, pos)[0] & ~0x80)
            pos += 4
        else:
            toks.append(data[pos])
            pos += 1
    return idents, consts, lines, toks


def tok_text(tok, idents, consts):
    t, d = tok & 0xFF, tok >> 8
    if t == T["IDENTIFIER"]:
        return idents[d]
    if t == T["CONSTANT"]:
        return gv.fmt(consts[d])
    if t == T["BUILT_IN_TYPE"]:
        return BUILTIN_TYPES[d]
    if t == T["BUILT_IN_FUNC"]:
        return BUILTIN_FUNCS[d]
    name = TOKENS[t]
    if name in TEXT:
        return TEXT[name]
    if name in ("EMPTY", "EOF", "CURSOR"):
        return ""
    raise ValueError("unexpected token %s" % name)


def decompile(data, keep_lines=True):
    idents, consts, lines, toks = parse(data)
    out = []          # finished lines
    cur = []          # pieces of current line
    indent_stack = [0]
    depth = 0         # bracket depth
    cur_indent = ""
    prev = None       # previous token type on this line
    prev_unary = False
    in_path = False   # inside a $Node/Path literal

    def flush():
        nonlocal cur
        out.append((cur_indent + "".join(cur)).rstrip() if cur else "")
        cur = []

    # line-number tracking so blank lines survive
    def line_of(i):
        return lines.get(i)

    n = len(toks)
    for i, tok in enumerate(toks):
        t, d = tok & 0xFF, tok >> 8
        if t == T["EOF"]:
            break
        if t == T["NEWLINE"]:
            flush()
            prev, prev_unary, in_path = None, False, False
            # Like the engine's parser: a NEWLINE directly followed by another
            # NEWLINE (blank/comment line) or EOF carries no indentation meaning.
            nxt_t = (toks[i + 1] & 0xFF) if i + 1 < n else T["EOF"]
            if nxt_t in (T["NEWLINE"], T["EOF"]):
                pass
            elif depth == 0:
                while d < indent_stack[-1]:
                    indent_stack.pop()
                if d > indent_stack[-1]:
                    indent_stack.append(d)
                cur_indent = "\t" * (len(indent_stack) - 1)
            else:
                cur_indent = "\t" * (len(indent_stack) + 1)
            if keep_lines:
                nxt = line_of(i + 1)
                if nxt is not None:
                    while len(out) < nxt - 1:
                        out.append("")
            continue

        text = tok_text(tok, idents, consts)
        space = True
        if prev is None:
            space = False
        elif in_path:
            # $A/B/C : glue identifiers and slashes
            if t == T["OP_DIV"] and prev == T["IDENTIFIER"]:
                space = False
            elif t == T["IDENTIFIER"] and prev == T["OP_DIV"]:
                space = False
            else:
                in_path = False
        if prev is not None and (not in_path or space):
            if prev == T["DOLLAR"]:
                space = False
            elif t in (T["COMMA"], T["SEMICOLON"], T["PERIOD"]) or prev == T["PERIOD"]:
                space = False
            elif t == T["COLON"]:
                space = False
            elif t in CLOSERS or prev in OPENERS:
                space = False
            elif t in (T["PARENTHESIS_OPEN"], T["BRACKET_OPEN"]):
                # call / index: glue to a value; otherwise keep the space
                space = not (prev in VALUE_END or prev in (T["PR_PRELOAD"], T["PR_ASSERT"],
                                                            T["PR_YIELD"], T["PR_EXPORT"]))
                if prev in KEYWORDS and prev not in (T["PR_PRELOAD"], T["PR_ASSERT"],
                                                     T["PR_YIELD"], T["PR_EXPORT"]):
                    space = True
            elif prev_unary:
                space = False
        if t == T["DOLLAR"]:
            in_path = True
        elif in_path and t not in (T["IDENTIFIER"], T["OP_DIV"]) and prev != T["DOLLAR"]:
            in_path = False

        # is this a unary operator? (decides spacing of the *next* token)
        is_unary = False
        if t in (T["OP_SUB"], T["OP_ADD"], T["OP_BIT_INVERT"]):
            if t == T["OP_BIT_INVERT"] or prev is None or prev not in VALUE_END:
                is_unary = True
        if t == T["OP_DIV"] and in_path:
            is_unary = False

        if space:
            cur.append(" ")
        cur.append(text)
        prev, prev_unary = t, is_unary
        if t in OPENERS:
            depth += 1
        elif t in CLOSERS:
            depth = max(0, depth - 1)
    if cur:
        flush()
    while out and out[-1] == "":
        out.pop()
    return "\n".join(out) + "\n"


def main():
    if sys.argv[1] == "--tree":
        src, dst = sys.argv[2], sys.argv[3]
        ok = bad = 0
        for root, _, files in os.walk(src):
            for fn in files:
                if not fn.endswith(".gdc"):
                    continue
                p = os.path.join(root, fn)
                rel = os.path.relpath(p, src)[:-1]  # .gdc -> .gd
                try:
                    text = decompile(open(p, "rb").read())
                except Exception as e:  # noqa: BLE001
                    bad += 1
                    print("FAIL %s: %s" % (rel, e))
                    continue
                o = os.path.join(dst, rel)
                os.makedirs(os.path.dirname(o), exist_ok=True)
                with open(o, "w", encoding="utf-8") as f:
                    f.write(text)
                ok += 1
        print("decompiled %d scripts, %d failed" % (ok, bad))
        return
    text = decompile(open(sys.argv[1], "rb").read())
    if len(sys.argv) > 2:
        with open(sys.argv[2], "w", encoding="utf-8") as f:
            f.write(text)
    else:
        sys.stdout.write(text)


if __name__ == "__main__":
    main()
