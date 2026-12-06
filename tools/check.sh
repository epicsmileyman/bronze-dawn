#!/usr/bin/env bash
# One command to check the game after a change.
#   tools/check.sh            syntax check + quick suite (qa, determinism, bugfix, match recording)
#   tools/check.sh all        syntax + every QA/feature test + two-machine network sync
#   tools/check.sh wall_qa combat ...   syntax + just these tests
#   tools/check.sh syntax     syntax check only
# Runs tests in parallel, prints one line per test, puts full logs in /tmp/bd_logs/<test>.log.
# Exit code 0 only if everything passed.
set -u
G=${G:-/home/claude/godot/Godot_v4.3-stable_linux.x86_64}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
LOGS=/tmp/bd_logs
JOBS=${JOBS:-$(nproc)}
mkdir -p "$LOGS"
cd "$ROOT"

QUICK="qa test bugfix_qa recording_qa"
ALL="qa test bugfix_qa recording_qa replay_qa kit_example invariants_qa elite_qa regen_qa order_qa art_qa view_qa turn_all_shot wall_qa team_qa arms_qa gather_qa hunger_qa food_qa market_qa research_qa ruin_qa season_qa settings_qa ui_qa tooltip_qa spawn_qa fog_qa defeat_qa siege_qa animals_qa bridge_qa plunder_qa leader_qa awol_qa disaster_qa seed_qa rot_ground rotate_shot settings_sweep combat techcheck mapgen modcheck"

mode=${1:-quick}
case "$mode" in
  quick) tests=$QUICK ;;
  all) tests=$ALL ;;
  syntax) tests="" ;;
  *) tests="$*" ;;
esac

python3 tools/sim_stubs.py . >/dev/null || { python3 tools/sim_stubs.py .; exit 1; }   # stubs for the sim file chain
python3 tools/codemap.py . >/dev/null   # keep CODEMAP.md current

# --- 1. syntax: a parse error makes Godot hang instead of exiting, so check every script with a timeout
# the buildings' turning pictures are made, not stored (git and the source zip leave them out)
if [ ! -f mods/core/sprites/buildings/tc_2_turn.png ]; then
  echo "== building angle sheets missing: making them (python3 tools/gen_buildings_all.py, ~7 min)"
  python3 tools/gen_buildings_all.py || exit 1
  timeout 600 "$G" --headless --path . --import >/dev/null 2>&1
fi
echo "== syntax"
bad=0
for f in scripts/*.gd scripts/sim/*.gd tests/*.gd; do
  out=$(timeout 60 "$G" --headless --path . --check-only --script "$f" 2>&1)
  rc=$?
  # autoload names (Net, Mods, Settings, Sfx...) are unknown to --check-only: that's normal
  errs=$(echo "$out" | grep -E "Parse Error|SCRIPT ERROR" | grep -vE "Identifier not found: (Net|Mods|Settings|Sfx|Cursors|UITheme)$" | grep -vE "Compile Error: (Identifier not found|$)")
  if [ $rc -eq 124 ]; then
    echo "  HANG  $f (check-only timed out: probably a parse error Godot choked on)"; bad=1
  elif [ -n "$errs" ]; then
    echo "  ERROR $f"; echo "$errs" | head -5 | sed 's/^/        /'; bad=1
  fi
done
[ $bad -eq 0 ] && echo "  all scripts parse"
[ $bad -ne 0 ] && { echo "SYNTAX FAILED - fix before running tests"; exit 1; }
[ -z "$tests" ] && exit 0

# --- 2. tests, in parallel
run_one() {
  local t=$1 start rc verdict summary
  start=$(date +%s)
  timeout ${TEST_TIMEOUT:-400} xvfb-run -a -s "-screen 0 1600x900x24" "$G" --rendering-driver opengl3 --path . "res://tests/$t.tscn" > "$LOGS/$t.log" 2>&1
  rc=$?
  verdict=PASS
  if [ $rc -eq 124 ]; then verdict="FAIL(timeout)"
  elif [ $rc -ne 0 ]; then verdict="FAIL(exit $rc)"
  elif grep -qE "FAIL|SCRIPT ERROR|Parse Error|DESYNC|[1-9][0-9]* failed" "$LOGS/$t.log"; then verdict=FAIL
  elif [ "$t" = test ] && ! grep -q "DETERMINISM OK" "$LOGS/$t.log"; then verdict="FAIL(no DETERMINISM OK)"
  fi
  summary=$(grep -E "passed|DETERMINISM|OK|checksum|====="  "$LOGS/$t.log" | tail -1 | tr -s ' =' ' ' | cut -c1-70)
  printf "  %-5s %-12s %4ss  %s\n" "${verdict%%(*}" "$t" "$(( $(date +%s) - start ))" "$summary"
  if [ "$verdict" != PASS ]; then
    [ "$verdict" != FAIL ] && echo "        $verdict"
    grep -E -A1 "FAIL|SCRIPT ERROR|Parse Error|DESYNC" "$LOGS/$t.log" | head -10 | sed 's/^/        /'
    echo "        log: $LOGS/$t.log"
    return 1
  fi
}
export -f run_one
export G LOGS

echo "== tests ($JOBS at a time, logs in $LOGS)"
t0=$(date +%s)
printf "%s\n" $tests | xargs -P "$JOBS" -I{} bash -c 'run_one {}' > "$LOGS/_summary.txt"
cat "$LOGS/_summary.txt"
fail=$(grep -c "^  FAIL" "$LOGS/_summary.txt")

# --- 3. real network sync (host + client) for "all"
# the host stays a few seconds after the client leaves: wait for its last line (at most 40 s)
wait_host() {
  for _ in $(seq 1 40); do grep -q "^host: checksum@" "$1" 2>/dev/null && return; sleep 1; done
}

if [ "$mode" = all ]; then
  echo "== network sync (host + client)"
  (ROLE=host timeout 400 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/nettest.tscn > "$LOGS/nettest_host.log" 2>&1 &)
  sleep 4
  ROLE=client timeout 400 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/nettest.tscn > "$LOGS/nettest_client.log" 2>&1
  wait_host "$LOGS/nettest_host.log"
  h=$(grep -h checksum "$LOGS/nettest_host.log" | tail -1); c=$(grep -h checksum "$LOGS/nettest_client.log" | tail -1)
  echo "  host:   $h"; echo "  client: $c"
  hs=$(echo "$h" | grep -oE "checksum[^0-9]*[0-9]+" | grep -oE "[0-9]+$"); cs=$(echo "$c" | grep -oE "checksum[^0-9]*[0-9]+" | grep -oE "[0-9]+$")
  if [ -n "$hs" ] && [ "$hs" = "$cs" ] && ! echo "$h$c" | grep -qi "desync true"; then echo "  PASS  nettest"; else echo "  FAIL  nettest"; fail=$((fail+1)); fi
  echo "== deliberate desync (client hurts one unit): both must report it and name the unit"
  (BREAK=1 ROLE=host timeout 400 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/nettest.tscn > "$LOGS/desync_host.log" 2>&1 &)
  sleep 4
  BREAK=1 ROLE=client timeout 400 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/nettest.tscn > "$LOGS/desync_client.log" 2>&1
  wait_host "$LOGS/desync_host.log"
  bid=$(grep -oE "client: broke #[0-9]+" "$LOGS/desync_client.log" | grep -oE "[0-9]+$")
  ok=1
  for r in host client; do
    l=$(grep -h "^$r: DIFF" "$LOGS/desync_$r.log")
    echo "  $r: $(echo "$l" | cut -c1-110)"
    echo "$l" | grep -q "1 entities/players differ | *#$bid: different" || ok=0
    grep -q "^$r: desync report .* has replay true hashes true" "$LOGS/desync_$r.log" || ok=0
  done
  if [ -n "$bid" ] && [ $ok -eq 1 ]; then echo "  PASS  desync report"; else echo "  FAIL  desync report (logs: $LOGS/desync_*.log)"; fail=$((fail+1)); fi
fi

echo "== $( [ $fail -eq 0 ] && echo ALL PASSED || echo "$fail FAILED" ) in $(( $(date +%s) - t0 ))s"
[ $fail -eq 0 ]
