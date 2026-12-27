#!/usr/bin/env python3
"""Compare two GDScript bytecode files (.gdc) structurally.
usage: gdc_diff.py <a.gdc> <b.gdc> [-v]
Reports whether identifiers, constants and the token stream are the same; newline tokens are
compared by block depth (indent stack), not by raw column."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gdc_decompile as G

def norm_tokens(idents, consts, toks):
    """token stream with identifier/constant indices resolved; NEWLINE tokens turned into block depth"""
    T = G.T
    out = []
    stack = [0]; depth = 0
    n = len(toks)
    for i, tok in enumerate(toks):
        t, d = tok & 0xFF, tok >> 8
        if t == T["NEWLINE"]:
            nxt = (toks[i + 1] & 0xFF) if i + 1 < n else T["EOF"]
            if nxt in (T["NEWLINE"], T["EOF"]):
                continue  # blank line: no meaning
            if depth == 0:
                while d < stack[-1]:
                    stack.pop()
                if d > stack[-1]:
                    stack.append(d)
                out.append(("NL", len(stack) - 1))
            # inside brackets newlines are ignored by the parser
            continue
        if t in G.OPENERS: depth += 1
        if t in G.CLOSERS: depth -= 1
        if t == T["IDENTIFIER"]: out.append(("ID", idents[d]))
        elif t == T["CONSTANT"]: out.append(("C", repr(consts[d])))
        elif t in (T["BUILT_IN_TYPE"], T["BUILT_IN_FUNC"]): out.append((G.TOKENS[t], d))
        elif t == T["EOF"]: break
        else: out.append((G.TOKENS[t], None))
    return out

def load(p):
    return G.parse(open(p, "rb").read())

def compare(a, b, verbose=False):
    ia, ca, la, ta = load(a); ib, cb, lb, tb = load(b)
    na = norm_tokens(ia, ca, ta); nb = norm_tokens(ib, cb, tb)
    same = na == nb
    info = "tokens %d/%d idents %d/%d consts %d/%d lines %d/%d raw_tokens %d/%d" % (len(na), len(nb), len(ia), len(ib), len(ca), len(cb), len(la), len(lb), len(ta), len(tb))
    if not same and verbose:
        for i, (x, y) in enumerate(zip(na, nb)):
            if x != y:
                print("  first difference at normalised token", i, x, y, "context a:", na[max(0, i - 6):i + 4], "b:", nb[max(0, i - 6):i + 4])
                break
    return same, info

if __name__ == "__main__":
    s, info = compare(sys.argv[1], sys.argv[2], "-v" in sys.argv)
    print("SAME" if s else "DIFFERENT", info)
