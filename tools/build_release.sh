#!/usr/bin/env bash
# Builds the Windows release zip from a clean checkout:  tools/build_release.sh [godot-binary]
# Makes the building angle sheets if they're missing or old (~12 min), imports, exports the .exe, and packs
# dist/BronzeDawn-Windows-v<version>.zip (the version from project.godot), ready to attach to a GitHub
# release (tag v<version>, description from release-notes/<version>.md).
set -euo pipefail
cd "$(dirname "$0")/.."
G="${1:-${G:-godot}}"   # Godot 4.8 (export templates 4.8.stable installed)
VER=$(grep -oP 'config/version="\K[^"]+' project.godot)
echo "== Bronze Dawn v$VER"
if ! python3 tools/art/angles.py; then      # (missing, or made with another number of angles)
  echo "== making the building angle sheets (~12 min)"
  python3 tools/art/gen_buildings_all.py
fi
# the native (Rust) sim library for Windows (native/README.md). NATIVE=0: a release without it, on the
# GDScript sim (the same game, slower)
rm -f native/bin/bd_sim.dll
if [ "${NATIVE:-1}" != 0 ]; then
  echo "== building the native library (bd_sim.dll)"
  tools/native_build.sh windows
fi
echo "== importing"
timeout 900 "$G" --headless --path . --import >/dev/null 2>&1 || true
timeout 900 "$G" --headless --path . --import >/dev/null 2>&1 || true     # (a second pass picks up class names)
echo "== exporting"
mkdir -p build dist
rm -f build/BronzeDawn.exe build/bd_sim.dll
timeout 900 "$G" --headless --path . --export-release "Windows Desktop" build/BronzeDawn.exe >build/export.log 2>&1 || true
[ -s build/BronzeDawn.exe ] || { tail -30 build/export.log; echo "export failed"; exit 1; }
echo "== packing"
rm -rf build/pkg && mkdir -p build/pkg/BronzeDawn
cp build/BronzeDawn.exe README.md build/pkg/BronzeDawn/
cp sounds/CREDITS.md build/pkg/BronzeDawn/SOUND_CREDITS.md
if [ "${NATIVE:-1}" != 0 ]; then
  # (Godot's export puts the libraries a .gdextension names beside the exe; without it the game still
  # runs, on the GDScript sim, so a release missing it would go unnoticed: stop here instead)
  [ -s build/bd_sim.dll ] || { echo "export failed: bd_sim.dll is not beside the exe (see build/export.log)"; exit 1; }
  cp build/bd_sim.dll build/pkg/BronzeDawn/
fi
cp -r mods build/pkg/BronzeDawn/
rm -rf build/pkg/BronzeDawn/mods/core/sprites         # (inside the exe)
OUT="dist/BronzeDawn-Windows-v$VER.zip"
rm -f "$OUT"
(cd build/pkg && zip -qr "../../$OUT" BronzeDawn)
ls -la "$OUT"
