#!/usr/bin/env bash
# Builds the Windows release zip from a clean checkout:  tools/build_release.sh [godot-binary]
# Makes the building angle sheets if they're missing (~7 min), imports, exports the .exe, and packs
# dist/BronzeDawn-Windows-v<version>.zip (the version from project.godot), ready to attach to a GitHub
# release (tag v<version>, description from release-notes/<version>.md).
set -euo pipefail
cd "$(dirname "$0")/.."
G="${1:-${G:-godot}}"   # Godot 4.8 (export templates 4.8.stable installed)
VER=$(grep -oP 'config/version="\K[^"]+' project.godot)
echo "== Bronze Dawn v$VER"
if [ ! -f mods/core/sprites/buildings/tc_2_turn.png ]; then
  echo "== making the building angle sheets (~7 min)"
  python3 tools/art/gen_buildings_all.py
fi
echo "== importing"
timeout 900 "$G" --headless --path . --import >/dev/null 2>&1 || true
timeout 900 "$G" --headless --path . --import >/dev/null 2>&1 || true     # (a second pass picks up class names)
echo "== exporting"
mkdir -p build dist
rm -f build/BronzeDawn.exe
timeout 900 "$G" --headless --path . --export-release "Windows Desktop" build/BronzeDawn.exe >build/export.log 2>&1 || true
[ -s build/BronzeDawn.exe ] || { tail -30 build/export.log; echo "export failed"; exit 1; }
echo "== packing"
rm -rf build/pkg && mkdir -p build/pkg/BronzeDawn
cp build/BronzeDawn.exe README.md build/pkg/BronzeDawn/
cp -r mods build/pkg/BronzeDawn/
rm -rf build/pkg/BronzeDawn/mods/core/sprites         # (inside the exe)
OUT="dist/BronzeDawn-Windows-v$VER.zip"
rm -f "$OUT"
(cd build/pkg && zip -qr "../../$OUT" BronzeDawn)
ls -la "$OUT"
