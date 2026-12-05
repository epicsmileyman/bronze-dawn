#!/usr/bin/env python3
"""Keeps the generated stub section at the end of scripts/sim/sim_base.gd up to date.

The rules (class Sim) are a chain of files: sim_base -> sim_map -> ... -> sim.gd, each extending the one
before. GDScript only lets a file call functions it can see in itself or the files before it, so when
a function is used in a file EARLIER in the chain than the one that defines it, the base needs a stub with
the same signature (the real one overrides it). This script finds those and writes the stubs.
Run after adding/renaming functions in scripts/sim/ (tools/check.sh runs it automatically).
Usage: python3 tools/sim_stubs.py [project_root]    -> prints how many stubs; exit 1 on a problem."""
import os
import re
import sys

root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..")
BEGIN = "# ---- generated stubs (tools/sim_stubs.py) - real versions are further down the chain ----"
END = "# ---- end of generated stubs ----"
FUNC = re.compile(r"^(static )?func (\w+)\((.*)$")


def chain():
    """Files from sim_base to sim.gd, following the extends lines back from sim.gd."""
    files = []
    p = os.path.join(root, "scripts", "sim.gd")
    while True:
        files.append(p)
        ext = None
        for ln in open(p, encoding="utf-8"):
            m = re.match(r'^extends "res://(.+)"', ln)
            if m:
                ext = os.path.join(root, m.group(1))
                break
        if ext is None:
            break
        p = ext
    return list(reversed(files))


def strip_stubs(text):
    if BEGIN in text:
        a = text.index(BEGIN)
        b = text.index(END) + len(END)
        text = text[:a].rstrip("\n") + "\n" + text[b:].lstrip("\n")
    return text


def code_only(line):
    """The line without comments and string contents (rough, but enough to find calls)."""
    out, q = [], None
    for ch in line:
        if q:
            if ch == q:
                q = None
            continue
        if ch in "\"'":
            q = ch
            continue
        if ch == "#":
            break
        out.append(ch)
    return "".join(out)


files = chain()
texts = [strip_stubs(open(f, encoding="utf-8").read()) for f in files]
defined = {}      # name -> (file index, signature line, is_static)
for k, t in enumerate(texts):
    for ln in t.split("\n"):
        m = FUNC.match(ln)
        if m:
            name = m.group(2)
            if name in defined and name != "_init":
                print("DUPLICATE function %s in %s and %s" % (name, files[defined[name][0]], files[k]))
                sys.exit(1)
            defined[name] = (k, ln.rstrip(":").rstrip(), bool(m.group(1)))

need = {}
word = re.compile(r"(?<![\w.])(\w+)\b")
for k, t in enumerate(texts):
    for ln in t.split("\n"):
        if FUNC.match(ln):
            continue
        for w in word.findall(code_only(ln)):
            if w in defined and defined[w][0] > k and w != "_init":
                need[w] = defined[w]

DEFAULTS = {"int": "0", "float": "0.0", "bool": "false", "String": '""', "Dictionary": "{}", "Array": "[]",
            "Vector2i": "Vector2i()", "Vector2": "Vector2()", "PackedInt32Array": "PackedInt32Array()",
            "PackedByteArray": "PackedByteArray()", "Rect2i": "Rect2i()"}
stubs = []
for name in sorted(need, key=lambda n: (need[n][0], n)):
    k, sig, static = need[name]
    if static:
        print("STATIC function %s is used before %s: move it to sim_base.gd" % (name, os.path.basename(files[k])))
        sys.exit(1)
    m = re.search(r"->\s*([\w\[\]]+)\s*$", sig)
    ret = m.group(1) if m else ""
    if ret in ("", "void"):
        body = "\tpass"
    elif ret in DEFAULTS:
        body = "\treturn " + DEFAULTS[ret]
    elif ret.startswith("Array["):
        body = "\treturn []"
    else:
        body = "\treturn null"
    stubs.append("%s:   # -> %s\n%s" % (sig, os.path.basename(files[k]), body))

base = texts[0].rstrip("\n") + "\n\n\n" + BEGIN + "\n" + "\n".join(stubs) + "\n" + END + "\n"
old = open(files[0], encoding="utf-8").read()
if base != old:
    open(files[0], "w", encoding="utf-8").write(base)
print("sim stubs: %d (chain of %d files)" % (len(stubs), len(files)))
