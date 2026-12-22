#!/usr/bin/env bash
# One command to check the game after a change.
#   tools/check.sh            syntax check + quick suite (qa, determinism, bugfix, match recording)
#   tools/check.sh all        syntax + every QA/feature test + two-machine network sync
#   tools/check.sh wall_qa combat ...   syntax + just these tests
#   tools/check.sh syntax     syntax check only
#   tools/check.sh mc wall_qa ...   the same tests with the multi-core option on (the real game stepped on
#                             its own thread): BD_SET=multi_core=true,view_threads=true MC=1, logs in
#                             $LOGS/mc. `mc all`: every test (not the network checks); `mc`: the quick set.
#   tools/check.sh both wall_qa ...   the normal pass, then the mc pass, and one report of the two side by
#                             side (`both all`, `both`: as above for each pass). Logs: $LOGS and $LOGS/mc.
#   SYNTAX=0 tools/check.sh ...   skips the syntax check (when the scripts were just checked)
# Runs tests in parallel, prints one line per test, puts full logs in /tmp/bd_logs/<test>.log.
# Exit code 0 only if everything passed.
set -u
G=${G:-/home/claude/godot/Godot_v4.8-stable_linux.x86_64}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
LOGS=${LOGS:-/tmp/bd_logs}
if [ "${1:-}" = both ]; then
  # both modes, one after the other (never at once: they would share the cores), then one table
  shift
  "$0" "$@"; rc1=$?
  [ -f "$LOGS/_summary.txt" ] || exit $rc1        # (the syntax check failed: nothing was run)
  SYNTAX=0 "$0" mc "$@"; rc2=$?
  echo "== both modes (normal | multi_core on)"
  awk 'FNR == NR { if ($1 == "PASS" || $1 == "FAIL") a[$2] = $1; next }
       $1 == "PASS" || $1 == "FAIL" { printf "  %-16s %-5s | %-5s%s\n", $2, ($2 in a ? a[$2] : "-"), $1, (a[$2] == $1 ? "" : "   <- differs"); seen[$2] = 1 }
       END { for (t in a) if (!(t in seen)) printf "  %-16s %-5s | -\n", t, a[t] }' "$LOGS/_summary.txt" "$LOGS/mc/_summary.txt"
  echo "== normal: $( [ $rc1 -eq 0 ] && echo passed || echo FAILED ), multi_core: $( [ $rc2 -eq 0 ] && echo passed || echo FAILED )"
  [ $rc1 -eq 0 ] && [ $rc2 -eq 0 ]
  exit
fi
MCMODE=0
if [ "${1:-}" = mc ]; then
  # multi-core run: the settings are forced for every test started below (scripts/autoload/settings.gd
  # reads BD_SET), and MC=1 tells tests/kit.gd not to turn the option off
  MCMODE=1; shift
  LOGS="$LOGS/mc"
  export BD_SET="${BD_SET:+$BD_SET,}multi_core=true,view_threads=true"
  export MC=1
  # (multi-core takes over one step a frame at most: tests that fast-forward a match take about twice as long)
  export TEST_TIMEOUT=${TEST_TIMEOUT:-800}
fi
# (tests get settings folders of their own, emptied for each run, one per test (see run_one): they
# start from the game's defaults whatever was last saved on this machine or by a test running beside
# them, and never change the player's own settings)
# (multi-core is the default on PCs with 6+ processor threads: the normal pass runs as a small PC would,
# whatever machine the tests are on; the mc pass forces the option on)
[ $MCMODE -eq 1 ] || export BD_CORES=${BD_CORES:-2}
export BD_THIS_PC_ONLY=1          # games the tests host stay on this PC (scripts/autoload/net.gd)
export XDG_DATA_HOME="$LOGS/_userdata"
rm -rf "$XDG_DATA_HOME"
JOBS=${JOBS:-$(nproc)}
mkdir -p "$LOGS"
rm -f "$LOGS/_summary.txt"
cd "$ROOT"

QUICK="qa test bugfix_qa recording_qa note_qa native_cmp"
<<<<<<< HEAD
ALL="settings_sweep slots_qa r3_rules_qa updater_qa benchmark_qa warm_qa thread_qa path_qa routes_qa draw_native_qa slice_qa slavery_qa stuck_qa roads_qa housing_qa scoreboard_qa demolish_qa camera_qa select_qa construction_qa jobs_qa auto_qa alerts_qa storehouse_qa combat_qa bugfix_qa test spawn_qa leader_qa settings_qa art_qa replay_qa invariants_qa tooltip_qa siege_qa gpu_switches_qa rotate_shot ui_qa mapgen gather_qa fog_qa seed_qa combat team_qa regen_qa rot_ground disaster_qa recording_qa note_qa food_qa view_qa kit_example elite_qa facing_qa wall_qa techcheck season_qa order_qa turn_all_shot ruin_qa research_qa qa bridge_qa animals_qa market_qa market_exploit_qa hunger_qa defeat_qa awol_qa arms_qa plunder_qa modcheck native_cmp"  # (longest first, so the parallel runs finish together)
=======
ALL="settings_sweep r3_rules_qa updater_qa benchmark_qa warm_qa thread_qa path_qa routes_qa draw_native_qa view_native_qa slice_qa slavery_qa stuck_qa roads_qa housing_qa scoreboard_qa demolish_qa camera_qa select_qa construction_qa jobs_qa auto_qa alerts_qa storehouse_qa combat_qa bugfix_qa test spawn_qa leader_qa settings_qa art_qa replay_qa invariants_qa tooltip_qa siege_qa gpu_switches_qa rotate_shot ui_qa mapgen gather_qa fog_qa seed_qa combat team_qa regen_qa rot_ground disaster_qa recording_qa note_qa food_qa view_qa kit_example elite_qa facing_qa wall_qa techcheck season_qa order_qa turn_all_shot ruin_qa research_qa qa bridge_qa animals_qa market_qa market_exploit_qa hunger_qa defeat_qa awol_qa arms_qa plunder_qa modcheck native_cmp"  # (longest first, so the parallel runs finish together)
>>>>>>> night/copy

mode=${1:-quick}
case "$mode" in
  quick) tests=$QUICK ;;
  all) tests=$ALL; [ $MCMODE -eq 1 ] && mode=mcall ;;     # (mc all: the tests only, no network checks)
  syntax) tests="" ;;
  *) tests="$*" ;;
esac

python3 tools/sim_stubs.py . >/dev/null || { python3 tools/sim_stubs.py .; exit 1; }   # stubs for the sim file chain
python3 tools/codemap.py . >/dev/null   # keep CODEMAP.md current

# --- 0. the native (Rust) sim library (native/README.md): built before anything runs (quick when nothing
# changed). NATIVE=0 skips it: the tests then run on whatever library is in native/bin, or with none on
# the GDScript sim alone (BD_NATIVE=off does that with the library there).
if [ "${NATIVE:-1}" != 0 ]; then
  mkdir -p "$LOGS"
  if ! tools/native_build.sh > "$LOGS/_native_build.log" 2>&1; then
    sed 's/^/  /' "$LOGS/_native_build.log" | tail -40
    echo "NATIVE BUILD FAILED - fix native/bd_sim (or install Rust: https://rustup.rs), or run with NATIVE=0 to test the GDScript sim only"
    exit 1
  fi
fi

# --- 1. syntax: a parse error makes Godot hang instead of exiting, so check every script with a timeout
# the buildings' turning pictures are made, not stored (git and the source zip leave them out)
if [ ! -f mods/core/sprites/buildings/tc_2_turn.png ]; then
  echo "== building angle sheets missing: making them (python3 tools/art/gen_buildings_all.py, ~7 min)"
  python3 tools/art/gen_buildings_all.py || exit 1
  timeout 600 "$G" --headless --path . --import >/dev/null 2>&1
fi
[ "${SYNTAX:-1}" = 0 ] || {
echo "== syntax"
# every script checked by its own Godot, several at once (they mostly wait on loading)
check_one() {
  local f=$1 out rc errs
  out=$(timeout 60 "$G" --headless --path . --check-only --script "$f" 2>&1)
  rc=$?
  # autoload names (Net, Mods, Settings, Sfx...) are unknown to --check-only: that's normal
  errs=$(echo "$out" | grep -E "Parse Error|SCRIPT ERROR" | grep -vE "Identifier not found: (Net|Mods|Settings|Sfx|Cursors|UITheme|Updater)$" | grep -vE "Compile Error: (Identifier not found|$)" | grep -vF "Compile Error: Failed to compile depended scripts.")   # (Godot 4.8: a script that preloads one using an autoload name says this too; the script itself is checked on its own)
  if [ $rc -eq 124 ]; then
    echo "  HANG  $f (check-only timed out: probably a parse error Godot choked on)"
  elif [ -n "$errs" ]; then
    echo "  ERROR $f"; echo "$errs" | head -5 | sed 's/^/        /'
  fi
}
export -f check_one
export G
syn=$(find scripts tests -name '*.gd' | sort | xargs -P $((JOBS * 3)) -I{} bash -c 'check_one {}')
bad=0
[ -n "$syn" ] && { echo "$syn"; bad=1; }
[ $bad -eq 0 ] && echo "  all scripts parse"
[ $bad -ne 0 ] && { echo "SYNTAX FAILED - fix before running tests"; exit 1; }
}
[ -z "$tests" ] && exit 0

# --- 2. tests, in parallel
run_one() {
  local t=$1 start rc verdict summary
  start=$(date +%s)
  # (the settings sweep times frames, so it runs long when the machine is busy with the other tests)
  local lim=${TEST_TIMEOUT:-400}
  [ "$t" = settings_sweep ] && lim=${TEST_TIMEOUT:-800}
  [ "$t" = thread_qa ] && lim=${TEST_TIMEOUT:-800}      # (it plays the same game twice, and uses several cores itself)
  # (a settings folder per test: settings_sweep, settings_qa and ui_qa save settings and rebind keys
  # as they go, and a test started beside them in the same folder began with those: Tab unbound...)
  mkdir -p "$XDG_DATA_HOME/$t"
  XDG_DATA_HOME="$XDG_DATA_HOME/$t" timeout $lim xvfb-run -a -s "-screen 0 1600x900x24" "$G" --rendering-driver opengl3 --path . "res://$(ls tests/*/"$t".tscn 2>/dev/null | head -1)" > "$LOGS/$t.log" 2>&1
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
export G LOGS XDG_DATA_HOME

# the host stays a few seconds after the client leaves: wait for its last line (at most 40 s)
wait_host() {
  for _ in $(seq 1 40); do grep -q "^host: checksum@" "$1" 2>/dev/null && return; sleep 1; done
}
# --- 3. real network sync (host + client) for "all": started first and run alongside the tests (it
# mostly waits on the network clock), its report printed at the end
net_checks() {
  echo "== network sync (host + client)"
  (ROLE=host timeout 400 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > "$LOGS/nettest_host.log" 2>&1 &)
  sleep 4
  ROLE=client timeout 400 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > "$LOGS/nettest_client.log" 2>&1
  wait_host "$LOGS/nettest_host.log"
  h=$(grep -h checksum "$LOGS/nettest_host.log" | tail -1); c=$(grep -h checksum "$LOGS/nettest_client.log" | tail -1)
  echo "  host:   $h"; echo "  client: $c"
  hs=$(echo "$h" | grep -oE "checksum[^0-9]*[0-9]+" | grep -oE "[0-9]+$"); cs=$(echo "$c" | grep -oE "checksum[^0-9]*[0-9]+" | grep -oE "[0-9]+$")
  if [ -n "$hs" ] && [ "$hs" = "$cs" ] && ! echo "$h$c" | grep -qi "desync true"; then echo "  PASS  nettest"; else echo "  FAIL  nettest"; echo NETFAIL; fi
  echo "== deliberate desync (client hurts one unit): both must report it and name the unit"
  (BREAK=1 ROLE=host timeout 400 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > "$LOGS/desync_host.log" 2>&1 &)
  sleep 4
  BREAK=1 ROLE=client timeout 400 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > "$LOGS/desync_client.log" 2>&1
  wait_host "$LOGS/desync_host.log"
  bid=$(grep -oE "client: broke #[0-9]+" "$LOGS/desync_client.log" | grep -oE "[0-9]+$")
  ok=1
  for r in host client; do
    l=$(grep -h "^$r: DIFF" "$LOGS/desync_$r.log")
    echo "  $r: $(echo "$l" | cut -c1-110)"
    echo "$l" | grep -q "1 entities/players differ | *#$bid: different" || ok=0
    grep -q "^$r: desync report .* has replay true hashes true" "$LOGS/desync_$r.log" || ok=0
  done
  if [ -n "$bid" ] && [ $ok -eq 1 ]; then echo "  PASS  desync report"; else echo "  FAIL  desync report (logs: $LOGS/desync_*.log)"; echo NETFAIL; fi
  echo "== host and client both use the new features (houses row, wall job, auto-train, kiln, stances, demolish, Beaten Paths, a Slaver capturing)"
  (FEATURES=1 BD_TEST_START_BUILDINGS=barracks,kiln,house ROLE=host timeout 480 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > "$LOGS/features_host.log" 2>&1 &)
  sleep 2
  FEATURES=1 BD_TEST_START_BUILDINGS=barracks,kiln,house ROLE=client timeout 480 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > "$LOGS/features_client.log" 2>&1
  for _ in $(seq 1 30); do grep -q "checksum@2000" "$LOGS/features_host.log" 2>/dev/null && break; sleep 1; done
  fh=$(grep -o "checksum@2000 [0-9]*" "$LOGS/features_host.log"); fc=$(grep -o "checksum@2000 [0-9]*" "$LOGS/features_client.log")
  if [ -n "$fh" ] && [ "$fh" = "$fc" ] && [ "$(grep -c 'feature ' "$LOGS/features_client.log")" -ge 7 ] && ! grep -q "desync true" "$LOGS/features_host.log" "$LOGS/features_client.log"; then
    echo "  PASS  new features stay in sync"
    grep -q " slaves [1-9]" "$LOGS/features_client.log" && echo "        (a Slaver captured someone, still in sync)" || echo "        (note: the Slaver didn't reach anyone this run)"
  else echo "  FAIL  new features in multiplayer (logs: $LOGS/features_*.log)"; echo NETFAIL; fi
  echo "== market sends both ways, one side watching prices (MP-1)"
  (MARKET=1 BD_TEST_START_BUILDINGS=market ROLE=host timeout 200 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > "$LOGS/market_host.log" 2>&1 &)
  sleep 2
  MARKET=1 BD_TEST_START_BUILDINGS=market ROLE=client timeout 200 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > "$LOGS/market_client.log" 2>&1
  for _ in $(seq 1 30); do grep -q "checksum@1000" "$LOGS/market_host.log" 2>/dev/null && break; sleep 1; done
  mh=$(grep -o "materials at tick 1000:.*" "$LOGS/market_host.log"); mc=$(grep -o "materials at tick 1000:.*" "$LOGS/market_client.log")
  if [ -n "$mh" ] && [ "$mh" = "$mc" ] && grep -q "MARKET sends 12" "$LOGS/market_client.log" && ! grep -q "desync true" "$LOGS/market_host.log" "$LOGS/market_client.log"; then
    echo "  PASS  market sends stay in sync"
  else echo "  FAIL  market sends (logs: $LOGS/market_*.log)"; echo NETFAIL; fi
  # --- with the multi-core option (the real game stepped on its own thread, up to two steps handed over
  # at once): on one side, on both, and on both with one side at only 5 frames a second in real time (it needs two steps in every
  # frame to keep up; under 7.5 frames a second Godot hands the game less time than went by, so the game's clock goes by
  # the system's clock then: game_net.gd _clock_delta)
  # net_mc <name> <host's settings> <client's settings> <what both get> <checksum tick> <host's extra> <client's extra>
  net_mc() {
    local name=$1 hset=$2 cset=$3 both=$4 at=$5 hx=$6 cx=$7
    # (NET_HEADLESS=1 among "what both get": nothing drawn, so the frame rates are what the check sets, whatever the machine)
    local run="xvfb-run -a $G --rendering-driver opengl3"
    case "$both" in *NET_HEADLESS=1*) run="$G --headless" ;; esac
    (env $both $hx BD_SET="$hset" ROLE=host timeout 200 $run --path . res://tests/suite/nettest.tscn > "$LOGS/${name}_host.log" 2>&1 &)
    sleep 4
    env $both $cx BD_SET="$cset" ROLE=client timeout 200 $run --path . res://tests/suite/nettest.tscn > "$LOGS/${name}_client.log" 2>&1
    wait_host "$LOGS/${name}_host.log"
    # (the host of this pair has to be gone before the next pair hosts on the same port)
    for _ in $(seq 1 20); do pgrep -f "tests/suite/nettest.tscn" >/dev/null || break; sleep 1; done
    local ok=1 r l sum_h="" sum_c=""
    for r in host client; do
      l=$(grep -h "^$r: multi_core in use" "$LOGS/${name}_$r.log"); echo "  $l"
      [ -n "$l" ] || ok=0
      grep -qE "desync true|SCRIPT ERROR|DESYNC" "$LOGS/${name}_$r.log" && ok=0
    done
    sum_h=$(grep -ohE "checksum@$at [0-9]+" "$LOGS/${name}_host.log" | tail -1); sum_c=$(grep -ohE "checksum@$at [0-9]+" "$LOGS/${name}_client.log" | tail -1)
    echo "  host $sum_h, client $sum_c"
    [ -n "$sum_h" ] && [ "$sum_h" = "$sum_c" ] || ok=0
    # each side really played the way it was told to
    case "$hset" in *multi_core=true*) grep -q "^host: multi_core in use true" "$LOGS/${name}_host.log" || ok=0 ;; esac
    case "$cset" in *multi_core=true*) grep -q "^client: multi_core in use true" "$LOGS/${name}_client.log" || ok=0 ;; esac
    NET_MC_OK=$ok
  }
  echo "== network sync with multi-core: on the host only"
  net_mc mc_host multi_core=true multi_core=false "END_TICK=600" 500 "" ""
  if [ $NET_MC_OK -eq 1 ]; then echo "  PASS  nettest, multi-core host"; else echo "  FAIL  nettest, multi-core host (logs: $LOGS/mc_host_*.log)"; echo NETFAIL; fi
  echo "== network sync with multi-core: on both"
  net_mc mc_both multi_core=true multi_core=true "END_TICK=600" 500 "" ""
  if [ $NET_MC_OK -eq 1 ]; then echo "  PASS  nettest, multi-core both"; else echo "  FAIL  nettest, multi-core both (logs: $LOGS/mc_both_*.log)"; echo NETFAIL; fi
  echo "== network sync with multi-core on both, in real time (nothing drawn), the host at 60 frames a second, the client at 5"
  net_mc mc_slow multi_core=true multi_core=true "NET_TEST_REAL=1 NET_HEADLESS=1 END_TICK=600" 500 "NET_FPS=60" "NET_FPS=5"
  # the ticks both had reached at the same moments of the system's clock (every 10 s): the slow side
  # may be a few steps behind (the orders' delay), never more and more; and it took two steps at once
  gap=$(awk '/^(host|client): wall /{ if ($1=="host:") h[$3]=$5; else c[$3]=$5 }
    END { n=0; worst=0; for (k in h) if (k in c) { d=h[k]-c[k]; if (d<0) d=-d; if (d>worst) worst=d; n++; printf "    at %s: host tick %d, client tick %d\n", k, h[k], c[k] | "sort" }
      close("sort"); printf "GAP %d %d\n", n, worst }' "$LOGS/mc_slow_host.log" "$LOGS/mc_slow_client.log")
  echo "$gap" | grep -v "^GAP"
  marks=$(echo "$gap" | awk '/^GAP/{print $2}'); worst=$(echo "$gap" | awk '/^GAP/{print $3}')
  rate=$(grep -oE "[0-9.]+ steps a second" "$LOGS/mc_slow_client.log" | grep -oE "^[0-9]+"); twos=$(grep -oE "two steps at once [0-9]+" "$LOGS/mc_slow_client.log" | grep -oE "[0-9]+$")
  echo "  compared at ${marks:-0} moments: furthest apart ${worst:-?} steps; slow side ${rate:-?} steps a second (10 is full speed), two steps at once ${twos:-0} times"
  if [ $NET_MC_OK -eq 1 ] && [ "${marks:-0}" -ge 3 ] && [ "${worst:-99}" -le 12 ] && [ "${rate:-0}" -ge 9 ] && [ "${twos:-0}" -ge 50 ]; then
    echo "  PASS  nettest, multi-core with a slow side"
  else echo "  FAIL  nettest, multi-core with a slow side (logs: $LOGS/mc_slow_*.log)"; echo NETFAIL; fi
  echo "== different game versions: the older game is told to update (both ways round)"
  for way in client host; do
    hv=""; cv=""; [ $way = client ] && hv=9.9; [ $way = host ] && cv=9.9
    (BD_FAKE_VERSION=$hv ROLE=host timeout 60 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/version_qa.tscn > "$LOGS/version_${way}_old_host.log" 2>&1 &)
    sleep 2
    BD_FAKE_VERSION=$cv ROLE=client timeout 60 xvfb-run -a "$G" --rendering-driver opengl3 --path . res://tests/suite/version_qa.tscn > "$LOGS/version_${way}_old_client.log" 2>&1
    for _ in $(seq 1 20); do grep -q "===== version_qa host" "$LOGS/version_${way}_old_host.log" 2>/dev/null && break; sleep 1; done
    # (the host of this pair has to be gone before the next pair hosts on the same port)
    for _ in $(seq 1 20); do pgrep -f "tests/suite/version_qa.tscn" >/dev/null || break; sleep 1; done
    if grep -q "version_qa host: all passed" "$LOGS/version_${way}_old_host.log" && grep -q "version_qa client: all passed" "$LOGS/version_${way}_old_client.log"; then
      echo "  PASS  version check ($way out of date)"
    else echo "  FAIL  version check ($way out of date; logs: $LOGS/version_${way}_old_*.log)"; echo NETFAIL; fi
  done
}

# (on a machine with only two cores the network checks get their turn after the tests: run alongside
# them there, both sides fall behind the clock and the checks time out; NET_ALONGSIDE=1 or 0 overrides)
NET_ALONGSIDE=${NET_ALONGSIDE:-$([ "$JOBS" -gt 2 ] && echo 1 || echo 0)}
netpid=""
[ "$mode" = all ] && [ "$NET_ALONGSIDE" = 1 ] && { net_checks > "$LOGS/_net.txt" 2>&1 & netpid=$!; }

echo "== tests$( [ $MCMODE -eq 1 ] && echo " with multi_core on" ) ($JOBS at a time, logs in $LOGS)"
t0=$(date +%s)
printf "%s\n" $tests | xargs -P "$JOBS" -I{} bash -c 'run_one {}' > "$LOGS/_summary.txt"
cat "$LOGS/_summary.txt"
fail=$(grep -c "^  FAIL" "$LOGS/_summary.txt")

if [ "$mode" = all ]; then
  if [ -n "$netpid" ]; then wait $netpid; else net_checks > "$LOGS/_net.txt" 2>&1; fi
  grep -v NETFAIL "$LOGS/_net.txt"
  fail=$((fail + $(grep -c NETFAIL "$LOGS/_net.txt")))
fi

echo "== $( [ $fail -eq 0 ] && echo ALL PASSED || echo "$fail FAILED" ) in $(( $(date +%s) - t0 ))s"
[ $fail -eq 0 ]
