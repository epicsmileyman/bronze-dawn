#!/usr/bin/env bash
# Builds the native (Rust) simulation library into native/bin/ (see native/README.md).
#   tools/native_build.sh            the Linux .so (what the tests here load); quick when nothing changed
#   tools/native_build.sh windows    the Windows .dll too (for the release; needs mingw-w64 and
#                                    `rustup target add x86_64-pc-windows-gnu`)
#   tools/native_build.sh debug      the .so unoptimised with gdext's checks on (hunting a crash)
# CARGO_TARGET_DIR is honoured (default native/target). Exit code 0 only if everything asked for was built.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:$PATH"
command -v cargo >/dev/null || { echo "native_build: cargo (Rust) is not installed: https://rustup.rs  (the game still runs, on the GDScript sim)"; exit 1; }
TD="${CARGO_TARGET_DIR:-$PWD/native/target}"
export CARGO_TARGET_DIR="$TD"
mkdir -p native/bin
prof=release; flag=--release
[ "${1:-}" = debug ] && { prof=debug; flag=; }
(cd native/bd_sim && cargo build $flag --locked 2>&1 | grep -vE "^\s*(Compiling|Finished|Fresh)" || true; exit "${PIPESTATUS[0]}")
# (copied only when it changed: Godot keeps the file open while a test runs)
cmp -s "$TD/$prof/libbd_sim.so" native/bin/libbd_sim.so || cp -f "$TD/$prof/libbd_sim.so" native/bin/libbd_sim.so.new && mv -f native/bin/libbd_sim.so.new native/bin/libbd_sim.so 2>/dev/null || true
if [ "${1:-}" = windows ]; then
  command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "native_build: mingw-w64 is not installed (apt install mingw-w64)"; exit 1; }
  (cd native/bd_sim && cargo build --release --locked --target x86_64-pc-windows-gnu 2>&1 | grep -vE "^\s*(Compiling|Finished|Fresh)" || true; exit "${PIPESTATUS[0]}")
  cp -f "$TD/x86_64-pc-windows-gnu/release/bd_sim.dll" native/bin/bd_sim.dll
fi
# Godot loads the extensions listed here (the editor writes this file; a fresh clone or a test box has none)
mkdir -p .godot
grep -qsF "res://native/bd_sim.gdextension" .godot/extension_list.cfg || echo "res://native/bd_sim.gdextension" >> .godot/extension_list.cfg
ls -la native/bin/ | tail -n +2 | awk '{print "native_build: " $NF, $5 " bytes"}' | grep -v " \.\.\? "
