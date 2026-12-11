#!/usr/bin/env python3
"""Rewrites table field reads and writes from  e.hp  to  e["hp"]  in the given scripts.

Why: with the multi-core option, every  e.hp  on one core bumps a counter shared with every other
core that names the same field, and the cores then wait on each other.  e["hp"]  does not.
(It is also a little faster on one core.)

Sim scripts (--sim): every lowercase variable that is used as a table somewhere in the function.
Other scripts: only the variable names given with --names.
Vector fields (x, y...) are only rewritten when the same variable has other, non-vector fields in
the same function (so it is a table there)."""
import re, sys

VEC = {"x", "y", "z", "w", "position", "size", "end", "r", "g", "b", "a", "origin", "basis"}
SKIP = {"self", "sim", "game", "astar", "f", "grid", "super", "th", "thread", "main", "net", "back", "front"}
ACC = re.compile(r"(?<![\w.\"'$%@])([a-z_][a-z0-9_]*)\.([a-z_][a-z0-9_]*)\b(?!\s*\()")
BR = re.compile(r"\]\.([a-z_][a-z0-9_]*)\b(?!\s*\()")
DTAB = re.compile(r"(?<![\w.])D\.([a-z_][a-z0-9_]*)\b(?!\s*\()")


def split_code(line):
    """Yields (is_code, text) pieces: string literals and comments are not code."""
    out, i, n, start = [], 0, len(line), 0
    while i < n:
        ch = line[i]
        if ch == "#":
            out.append((True, line[start:i])); out.append((False, line[i:])); return out
        if ch in "\"'":
            j = i + 1
            while j < n and line[j] != ch:
                j += 2 if line[j] == "\\" else 1
            out.append((True, line[start:i])); out.append((False, line[i:j + 1]))
            i = start = j + 1
            continue
        i += 1
    out.append((True, line[start:]))
    return out


def convert(src, sim, names):
    lines = src.split("\n")
    # function ranges
    starts = [i for i, l in enumerate(lines) if re.match(r"\s*(static\s+)?func\s", l)] + [len(lines)]
    count = 0
    for a, b in zip(starts, starts[1:]):
        body = lines[a:b]
        code = "\n".join("".join(t for c, t in split_code(l) if c) for l in body)
        vec_decl = set(re.findall(r"\b([a-z_][a-z0-9_]*)\s*(?::=\s*(?:Vector|Rect|Color)|:\s*(?:Vector|Rect|Color))", code))
        tables = set()
        for r, fld in ACC.findall(code):
            if fld not in VEC:
                tables.add(r)
        tables -= vec_decl

        def acc(m):
            nonlocal count
            r, fld = m.group(1), m.group(2)
            if r in SKIP or r.startswith("sim_") or r in vec_decl:
                return m.group(0)
            if not sim and r not in names:
                return m.group(0)
            if r not in tables:
                return m.group(0)
            count += 1
            return '%s["%s"]' % (r, fld)

        def br(m):
            nonlocal count
            if m.group(1) in VEC:
                return m.group(0)
            count += 1
            return ']["%s"]' % m.group(1)

        def dt(m):
            nonlocal count
            count += 1
            return 'D["%s"]' % m.group(1)

        for k in range(a, b):
            if '"""' in lines[k]:
                continue
            parts = []
            for is_code, text in split_code(lines[k]):
                if is_code:
                    for _ in range(3):                      # chains: a.b.c
                        text = DTAB.sub(dt, text)
                        text = ACC.sub(acc, text)
                        if sim:
                            text = BR.sub(br, text)
                parts.append(text)
            lines[k] = "".join(parts)
    return "\n".join(lines), count


if __name__ == "__main__":
    args = sys.argv[1:]
    sim = "--sim" in args
    names = set()
    files = []
    for a in args:
        if a.startswith("--names="):
            names = set(a[8:].split(","))
        elif not a.startswith("--"):
            files.append(a)
    total = 0
    for p in files:
        s = open(p).read()
        out, n = convert(s, sim, names)
        if n:
            open(p, "w").write(out)
        print("%5d  %s" % (n, p))
        total += n
    print("%5d  in all" % total)
