#!/usr/bin/env bash
# Builds the native (Rust) simulation library into native/bin/ (see native/README.md).
#   tools/native_build.sh            the Linux .so (what the tests here load); quick when nothing changed
#   tools/native_build.sh windows    the Windows .dll too (for the release; needs mingw-w64 and
#                                    `rustup target add x86_64-pc-windows-gnu`)
#   tools/native_build.sh debug      the .so unoptimised with gdext's checks on (hunting a crash)
# Builds in native/target (this clone's own; see below). Exit code 0 only if everything asked for was built
# from THIS clone's sources.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:$PATH"
command -v cargo >/dev/null || { echo "native_build: cargo (Rust) is not installed: https://rustup.rs  (the game still runs, on the GDScript sim)"; exit 1; }
# Where cargo builds: native/target, this clone's own (BD_CARGO_TARGET_DIR says otherwise). CARGO_TARGET_DIR is
# NOT used: two clones building this crate into one folder take each other's libbd_sim.so (cargo calls it
# "Fresh"), and the game then quietly runs on a library made from other sources.
TD="${BD_CARGO_TARGET_DIR:-$PWD/native/target}"
export CARGO_TARGET_DIR="$TD"
mkdir -p native/bin
prof=release; flag=--release
[ "${1:-}" = debug ] && { prof=debug; flag=; }
# The sources' fingerprint goes into the library (lib.rs SRC_STAMP) and is looked for in the built file.
# Nothing changed since the library in native/bin was built: nothing to do (cargo isn't even started).
stamp="bdsrc:$(cat native/bd_sim/Cargo.toml native/bd_sim/Cargo.lock $(find native/bd_sim/src -name '*.rs' | sort) | sha1sum | cut -d' ' -f1)"
export BD_SRC_STAMP="$stamp"
build_one() {      # build_one <cargo's extra arguments> <built file> <where it goes>
  local extra=$1 from=$2 to=$3
  [ -s "$to" ] && [ "$(cat "$to.stamp" 2>/dev/null)" = "$prof $stamp" ] && grep -qaF "$stamp" "$to" && return 0
  mkdir -p "$TD"
  (
    flock 9          # (one build at a time in a target folder)
    (cd native/bd_sim && cargo build $flag $extra --locked) || exit 1
    grep -qaF "$stamp" "$from" || { echo "native_build: $from was NOT built from this clone's sources (is another clone using $TD?)"; exit 1; }
    cp -f "$from" "$to.new" && mv -f "$to.new" "$to"      # (Godot may have the old file open: replaced, not rewritten)
  ) 9>"$TD/.bd_sim_build.lock" || { echo "native_build: FAILED ($to not updated)"; return 1; }
  echo "$prof $stamp" > "$to.stamp"
}
# In the Windows build every thread_local! takes one of the 1088 TLS slots a program gets; when key!/sn! were
# made that way (~2000 places) long matches died with "out of TLS indexes". A handful is fine, not one per call site.
tl=$(grep -rhE '^\s*thread_local!' native/bd_sim/src | wc -l)
if [ "$tl" -gt 8 ] || sed -n '/macro_rules!/,/^}/p' native/bd_sim/src/*.rs | grep -q 'thread_local!'; then
  echo "native_build: thread_local! in a macro or in $tl places: Windows has too few TLS slots (see Once in store.rs)"; exit 1
fi
build_one "" "$TD/$prof/libbd_sim.so" native/bin/libbd_sim.so
if [ "${1:-}" = windows ]; then
  command -v x86_64-w64-mingw32-gcc >/dev/null || { echo "native_build: mingw-w64 is not installed (apt install mingw-w64)"; exit 1; }
  build_one "--target x86_64-pc-windows-gnu" "$TD/x86_64-pc-windows-gnu/release/bd_sim.dll" native/bin/bd_sim.dll
fi
# Godot loads the extensions listed here (the editor writes this file; a fresh clone or a test box has none)
mkdir -p .godot
grep -qsF "res://native/bd_sim.gdextension" .godot/extension_list.cfg || echo "res://native/bd_sim.gdextension" >> .godot/extension_list.cfg
for f in native/bin/libbd_sim.so native/bin/bd_sim.dll; do [ -s "$f" ] && echo "native_build: $f $(stat -c %s "$f") bytes, $(cut -d" " -f2 "$f.stamp" 2>/dev/null)"; done; true
