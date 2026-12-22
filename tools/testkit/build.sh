#!/usr/bin/env bash
# build.sh <source tree> <out name> : packs a tree's game and tests into one Windows test program
# Copy the out folder to a PC and start the .exe: every test runs there, results.txt says how it went.
# PATCH_ONLY=1: only patch.pck, what changed since the last full build.
# run.json beside the exe picks tests, patch.pck beside it replaces files without a new exe (see boot.gd).
set -euo pipefail
SRC=$1; NAME=$2; K=${KIT_DIR:-/tmp/testkit}/$NAME; G=${G:-/home/claude/godot/Godot_v4.8-stable_linux.x86_64}
mkdir -p $K/src $K/out/$NAME
(cd $SRC && tar cf - --exclude=./.git --exclude=./native/target --exclude=./dist --exclude=./build --exclude=./example_mods .) | tar xf - -C $K/src
cd $K/src; mkdir -p testkit
cp $SRC/tools/testkit/boot.gd $SRC/tools/testkit/patch_first.gd testkit/
printf '[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://testkit/boot.gd" id="1"]\n[node name="Boot" type="Control"]\nscript = ExtResource("1")\n' > testkit/boot.tscn
python3 - <<'PY'
import re,json,glob
s=open('tools/check.sh').read()
names=re.search(r'^ALL="([^"]*)"',s,re.M).group(1).split()
d={}
for n in names:
    g=[p for p in glob.glob('tests/*/%s.tscn'%n)]
    if g: d[n]='res://'+g[0]
json.dump(d,open('testkit/kit_tests.json','w'))
p=open('project.godot').read()
p=p.replace('run/main_scene="res://scenes/main.tscn"','run/main_scene="res://testkit/boot.tscn"\nrun/flush_stdout_on_print=true')
p=p.replace('[autoload]\n','[autoload]\n\nKitPatch="*res://testkit/patch_first.gd"',1)
open('project.godot','w').write(p)
e=open('export_presets.cfg').read()
e=e.replace('exclude_filter="tests/*, tools/*, example_mods/*','exclude_filter="tools/*, example_mods/*').replace('include_filter="*.json"','include_filter="*.json, *.txt, *.md, *.cfg, *.gd"')
open('export_presets.cfg','w').write(e)
print(len(d),'tests')
PY
[ -s native/bin/bd_sim.dll ] || { echo "no bd_sim.dll"; exit 1; }
nice timeout 900 $G --headless --path . --import >/dev/null 2>&1 || true
if [ "${PATCH_ONLY:-}" = 1 ]; then      # only what changed since base.pck (made with the exes): a small file
  nice timeout 900 $G --headless --path . --export-patch "Windows Desktop" $K/patch.pck --patches $K/base.pck > $K/patch.log 2>&1 || true
  ls -la $K/patch.pck; exit
fi
rm -f $K/out/$NAME/*.exe
nice timeout 900 $G --headless --path . --export-debug "Windows Desktop" $K/out/$NAME/BronzeDawnTests.exe > $K/export.log 2>&1 || true
nice timeout 900 $G --headless --path . --export-release "Windows Desktop" $K/out/$NAME/BronzeDawnBench.exe >> $K/export.log 2>&1 || true
nice timeout 900 $G --headless --path . --export-pack "Windows Desktop" $K/base.pck >> $K/export.log 2>&1 || true
cp -r mods $K/out/$NAME/; rm -rf $K/out/$NAME/mods/core/sprites
cp native/bin/bd_sim.dll $K/out/$NAME/
ls -la $K/out/$NAME; grep -iE "error" $K/export.log | head -5
