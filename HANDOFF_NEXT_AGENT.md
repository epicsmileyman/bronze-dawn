# Bronze Dawn — handoff to the next agent (2026-12-21)

Owner: Matt. Reads on his phone: short, outcome-first replies; numbers in tables; plain words.
Bronze Dawn = Godot GDScript multiplayer Bronze Age RTS with deterministic lockstep networking (integer sim,
checksums compared between PCs every 50 ticks, 10 ticks/s). Read HANDOFF.md (project guide), CODEMAP.md,
README.md and native/README.md (Rust sim design) before changing anything.

## Standing rules from Matt
- For each change: tests pass, screenshots for visual changes, a short summary.
- Build the Windows zip only when asked; every build bumps the version (project.godot config/version,
  release-notes/<ver>.md, zip name).
- Gameplay changes must be multiplayer-safe (identical results on every PC, Intel and AMD, any thread count).
- GitHub: `main` holds v1.44 (pushed 2026-12-22 with Matt's OK). No releases or tags are made there by agents. Ask before pushing new work.
  Never create releases/tags, never type passwords or tokens.
- Commit trailers: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` and
  `Claude-Session: https://claude.ai/code/session_01FE2f4y11SJCDDqrdDJJM6J` (or your own session link).
- Ask for approval prompts by push notification when Matt is away. Agents: he likes multiple agents; Opus for
  routine work, Fable for hard design; stop agents once their job is merged.

## Where things are
- Latest build: v1.44 (see the end). Before it: v1.42 (stutters SOLVED: see 'v1.41/v1.42' below). Earlier: v1.37 (first Rust build), v1.36 (Godot 4.8 + GPU batching).
- Engine: Godot 4.8-stable (`/home/claude/godot/Godot_v4.8-stable_linux.x86_64` in the old workspace; templates
  4.8.stable). Godot 4.3 is no longer used.
- Rust sim: `native/bd_sim` (godot-rust gdext 0.5.6, `api-4-7` feature — loads in 4.8). Build:
  `tools/native_build.sh` (Linux .so) / `tools/native_build.sh windows` (bd_sim.dll via x86_64-pc-windows-gnu,
  mingw-w64). Each clone builds in its own `native/target` (a shared CARGO_TARGET_DIR silently swaps libraries
  between clones). `tools/build_release.sh <godot>` builds the dll and packs it beside the exe; fails if missing.
- Fallback: if the library is missing/wrong version, `_nat_load()` (scripts/sim/sim_base.gd) leaves the GDScript sim
  running — identical game. `BD_NATIVE=off` forces it; tests use strict mode (`all!`) so a missing system fails loudly.
- Native ON by default: core, space, spawn, movement, commands, seasons, combat, economy, the Rust step loop
  (`BD_NATIVE_LOOP=0` turns the loop off). OFF: buildings (ported in buildings.rs, measured slower per call).
- multi_core / view_threads: ON by default with 6+ processor threads, native sim or not (settings.gd _load_file
  explains the "mc_default" marker in saved files). Step thread at normal priority.
- Warm-up at game start behind a cover (scripts/game/warm_up.gd; off in tests, BD_WARM=1/0; tests/perf/first_frames
  measures first against second use). Not yet measured on Matt's PC.

## Proof every sim change needs (all integers; identical game)
- `tests/perf/step_ref` with `SCENES=battle,large,extreme REF=<reference>` → "REF MATCH 22 of 22" with the default
  native set at PATH_THREADS=1 and 4, and with BD_NATIVE=off. The reference is made from an untouched tree with
  `SAVE=<file>` (tests/perf/step_ref_saved.txt in the repo is STALE — make a fresh one first).
- `tests/perf/native_cmp` (LOOP=1, NATIVE=all!): every field of every entity identical native vs GDScript.
- `tools/check.sh syntax`, the quick set, and `tools/check.sh mc test thread_qa note_qa path_qa`.
- Only one Godot/cargo process at a time on a small box (`flock /tmp/godot_a.lock ...`).

## Measured on Matt's desktop (Ryzen 7 5700X3D 8c/16t, RX 7900 XTX), 8-player population cap (8,041 units)
| | v1.35 | v1.36 | v1.37 | v1.38 |
|---|---|---|---|---|
| step, multi-core off | 60-80 ms (53% speed) | 42-45 ms | 26-28 ms | — |
| step, multi-core on | 62-80 ms | 50-53 ms | 31-37 ms | 26-31 ms |
| fps normal zoom (mc off / mc on) | — | 96 / 328 | 175 / 319 | — / 397 |
| slowest 1% frames, mc on | — | 15 | 15 | 144 (pass 2) |
Benchmark: the game has `--bench=all|extreme --bench-secs=N --set=k=v,... --bench-out=<file>` (scripts/main.gd).
On the desktop: `Downloads\BronzeDawn-<ver>\RUN-BENCHMARKS.bat` runs 3 passes into `results\`. Started via
File Explorer with computer use (click tier; Explorer may open on the Dell monitor; access expires after 2 idle hours).
Leave the game window alone while it runs (input is ignored during a benchmark since v1.36).

v1.38 desktop findings (results in Downloads\BronzeDawn-138\results on Matt's PC):
- The report's Native line confirms Rust loaded on Windows: core, space, spawn, movement, commands, seasons,
  combat, economy + native loop.
- With multi-core ON the stutters are gone in the 2nd pass (slowest 1% 127-148 fps at Extreme, 397 fps average at
  normal zoom). The 1st pass still showed stutter frames with the second core IDLE — almost certainly first-run
  warm-up (shader compilation on a fresh install), not the step. => the normal-priority fix worked.
- BUG: the "multi_core off with the native sim" default did NOT apply on Matt's PC (pass 1 ran with Multi-core: ON):
  the one-time migration in settings.gd didn't catch his saved settings. Given the results, multi-core ON is now the
  better default anyway: switch the default back to ON for 6+ threads (remove the native-sim exception), and
  consider a shader warm-up at game start to remove the first-run stutters.

## v1.39 / v1.40 desktop findings (results in Downloads\BronzeDawn-139 and -140\results on Matt's PC)
- v1.39: route search in Rust with connectivity (native/bd_sim/src/routes.rs): hopeless searches end at once.
  Extreme step, multi-core OFF: 17-20 ms (v1.38: 26-28). Multi-core ON: ~30 ms (the second thread runs the step
  slower than the main thread does — unexplained). Warm-up cover at game start; cheaper view turning; multi_core
  default ON again with 6+ threads.
- v1.40: view_threads default OFF (migration MC_REV 4).
- (Solved in v1.42, kept for the record) multi-core stutters, facts gathered:
  * Matt's settings.cfg (AppData\Roaming\Godot\app_userdata\Bronze Dawn) was last saved by v1.35 on Dec 20 with
    multi_core=true, view_threads=false: every "default" benchmark pass since v1.36 ran multi-core ON (so v1.38's
    "default off" was never a migration bug: his saved "on" was kept).
  * Stutter frames are always ~65-85 ms or ~125-140 ms (slowest 1% = 14-16 fps), whatever the step costs (59 ms in
    v1.36, 30 ms in v1.40) and whether the second core is stepping, copying or idle. => a fixed ~68 ms stall, not
    the sim. Script time in those frames is ~1 ms.
  * Smooth multi-core runs exist: v1.38 pass 2 (--set multi_core=true,view_threads=true: slowest 1% 127-148 fps),
    v1.39 RUN-STUTTER-TEST pass 1 (mc on, view_threads off: no frame over 25 ms close/normal) and pass 3 (gpu_units
    and gpu_statics off: none at all, but 86-120 fps). The same settings as v1.39's smooth pass 1 stuttered in v1.40's
    default passes. So view_threads is not (the whole) cause; the trigger varies run to run.
  * Multi-core OFF: few/no stutters up close (slowest 1% 35-57 fps at Extreme), more when zoomed out / turning.
  * Suspects to test next (cheap, on the desktop): window focus/occlusion (the benchmark window is started from
    Explorer and may be unfocused or behind other windows — Windows/driver throttles presentation of such windows),
    the 240 Hz + second monitor compositor, AMD driver features (Chill, Anti-Lag, frame limiter), gl_compatibility
    on AMD's OpenGL driver vs the Vulkan/D3D12 renderers, exclusive fullscreen. Make the benchmark report window
    focus state and record present/swap time per frame; try --rendering-driver / --rendering-method variants.
  * The benchmark report should list view_threads and the gpu_* switches in its Settings line (it doesn't).
- Until that is understood, multi-core OFF is the smoother setting on Matt's PC and steps faster (17-20 ms);
  multi-core ON gives higher average fps (213-456) with the stutters.

## v1.41 / v1.42: the stutters are SOLVED (results in Downloads\BronzeDawn-141 and -142\results)
Two causes, both outside the sim, found with BronzeDawn-141\RUN-STUTTER-TEST.bat (6 variants at Extreme):
1. The benchmark window was not focused (started from Explorer): Windows shows an unfocused window late ->
   ~40 stutter frames a view; focused/on top -> ~3. The benchmark now keeps its window on top and focused
   (Benchmark.front, default true; --bench-back turns it off) and reports "window: focused in N% of the frames".
2. AMD's OpenGL driver stalled ~70 ms a few times a view even when focused (ANGLE/D3D11 was worse). With the
   Vulkan Mobile renderer: none. project.godot now has renderer/rendering_method.windows="mobile",
   rendering_device/driver.windows="vulkan", rendering_device/fallback_to_opengl3=true (Linux/tests stay on
   gl_compatibility). Pictures compared on the desktop (shots_gl vs shots_vk): same.
v1.42 default run at Extreme (multi-core on): 399/332/277 fps, slowest 1% 70/62/49 fps, view turning 128 fps avg /
45 slowest 1%, 0-4 frames over 25 ms a view, worst frame ~30 ms; step 24-30 ms (multi-core off: 15.6-17.8 ms).
Loose ends: the report's "Renderer:" line still says gl_compatibility under Vulkan (shows the API version 1.4.x);
the Mobile renderer is untested on Intel/NVIDIA and on PCs without Vulkan (fallback to OpenGL is the engine's);
picture tests here only cover gl_compatibility (no GPU in the workspace); `--rendering-driver opengl3` forces the
old renderer. The step still costs more on the second thread (24-30 ms) than on the main thread (16-18 ms).

## What's left, in order (biggest win first)
1. DONE (r4_routes, native/bd_sim/src/routes.rs: ~0.55 ms a step now, see native/README.md). Was: Route finding: ~13.5 of the Rust units loop's ~29 ms is `set_path` from `_move_near` for gatherers
   (Godot AStarGrid2D). Ideas: more routes worked out ahead (opt_path's batch only predicts some requests), route
   reuse for villagers shuttling between the same resource and drop-off, cheaper re-targeting.
2. Phase 3 of the Rust port (native/README.md): hot unit fields (x, y, path index, timer, carry, state) in
   Rust-owned arrays, written back to the Dictionaries at the end of each step; needs detection of GDScript writes
   (commands, AI, unported code) so Rust's copies never go stale. Then units can be stepped on several cores.
3. Multi-core stutters: confirm whether normal priority fixed them (v1.38 benchmark pass 2 forces multi_core on).
   If fixed, consider multi_core back on. The 21-57 ms "copy for drawing" (units are 42 of 57 ms) is the next cost.
4. Turning the view in huge games (36-51 fps): mostly the gpu_statics rebuild (gs:*) — tests/perf/render_stress TURN=1.
5. Separate render thread (`--render-thread separate`) halved frame time in one software-GL test; experimental,
   test on Windows drivers before offering it as an option.
6. Port ai.gd (computer players, ~4 ms/step) and buildings (switch on once called from the Rust loop).

## Pitfalls hit (don't repeat)
- Shared cargo target dir between clones → wrong library loaded → false "REF MATCH". Every proof must print the
  native list (`native [...]`).
- Calls from GDScript into Rust cost ~200 ns + ~150 ns for the sim + ~45 ns per Dictionary arg: porting small
  per-unit functions one by one is SLOWER; port whole loops.
- `Ent::arr` on typed arrays (e["path"] is Array[Vector2i]) — use AnyArray.
- Fresh clones lack the .godot import cache and the generated *_turn.png sprites; copy them (check.sh otherwise
  spends ~12 min generating sprites).
- Godot 4.8 wants .uid files tracked; check.sh syntax ignores 4.8's "Failed to compile depended scripts" follow-on line.
- The benchmark's 10 fps background cap and window-focus cap are disabled during benchmarks (fixed v1.36); a stray
  key/click can't pause it (v1.36).

## Branches (all in the repo bundle)
master (v1.38) has everything merged. Topic branches kept for history: opt_* (round 1: step end, threads, GPU
batching, gather, Godot 4.8, parallel routes), r2_* (Rust ports), r3_units (direct calls + St enum),
r3_mc (multi-core priority/default, benchmark native line).

## After v1.42
- **Windows crash fixed:** v1.42 died in long matches with "out of TLS indexes" (exit code 0xC0000409): `key!`/`sn!` made a
  `thread_local!` at ~2000 places and Windows gives a program 1088 slots. They are shared statics now (`Once` in store.rs);
  tools/native_build.sh refuses the old pattern. Linux never showed it: run the tests on Windows before a release.
- **Tests on Windows:** `tools/testkit/build.sh <tree> <name>` packs game + tests into one exe that runs them all, several at
  once, each with its own settings folder. Known there: camera_qa (real mouse), art_qa (lists files an export doesn't have),
  benchmark_qa's multiplayer lines. With 7 Vulkan games at once, AMD's
  driver refused 4 of 36 a window as they started (VkResult -4, then a crash); 0 of 24 with 1 or 3, 0 of 36 on OpenGL. So the
  kit runs 3 at once; a player running one game is not affected.
- **Models from every angle:** props have named anchors (`gen_art.prop`), roofs and tents whole, fish_layer.gd, fields in two
  parts (`_flat`/`_up`), units face their target in a turned view (facing_qa). `*_turn.png` are git-ignored: regenerate.
- Tests that point with the mouse: use the stage in tests/kit.gd (own_pointer / make_stage, point(), click()), never
  warp_mouse: there is one real mouse. No test in tests/suite moves the real one any more.
  `wait_for(g, cond, secs)` and `show_panel(g, ids)` wait in real time, never a number of frames (500 a second there);
  `save_shot` writes a picture only with OUT=<folder>.

## v1.43 (built, not pushed or released on GitHub)
- Checked on the owner's PC (Ryzen 7 5700X3D, RX 7900 XTX): 202 of 213 test runs passed, no crash; the 11 failures were test faults
  (frames instead of real time, the real mouse, the kit's second copy), most fixed after the build in tests/ and tools/testkit only.
  Real two-copy game with the exe: in sync, slots on and off.
- Extreme benchmark, 1.42 -> 1.43: turning 125 -> 204 fps (benchmark.gd drew the world twice a frame when turning, so part of that
  is the measurement), slowest 1% of frames 13.7-20.9 -> 7.1-12.6 ms, stutters 9 -> 1.
- native draw.rs fills the units' meshes (switch: BD_NATIVE name `draw`).
- Slots (native slots.rs, BD_NATIVE_SLOTS=1, OFF by default): Rust keeps the addresses of 20 hot fields inside units' Dictionaries.
  Owner's PC: step 25-28 -> 19-21 ms, fps unchanged. Whoever erases one of those fields or takes a unit out of `ents` must call
  _slot_drop first, or it reads freed memory. Before turning it on by default: long real matches, and the cost when off (~8%, unproven).
- Windows Firewall popup during tests: seed_qa/version_qa hosted a real online game (port open to all networks, UPnP on the router).
  BD_THIS_PC_ONLY=1 (set by tools/check.sh and the test kit) keeps every hosted game on 127.0.0.1. Always put the kit in the same folder
  on the owner's PC (Downloads\\BronzeDawn-TestKit): a new folder is a new program to Windows. Players still get the question once when they host.

## v1.44 (2026-12-22)
- **Rare crash, solved: a Godot 4.8 bug.** `modules/gdscript/gdscript_vm.cpp` OPCODE_OPERATOR caches an UNTYPED operator on
  its first run and writes the type signature before the function pointer: two threads running the same line for the
  first time at once jump to garbage (0xC0000005; release builds too). RULE: GDScript that can run on several threads
  uses operators only on values with declared types (`x is Dictionary`, not `x != null`), or does it in Rust.
  Matt's PC: 18 crashes in 5,600 starts of the GDScript path threads before, 0 in 5,600 after. The shipped v1.43 copy
  (`_copy_ents`) never crashed in 3,000 starts.
- **Speed on Matt's PC** (8 players, ~8,000 units, multi-core on, v1.43 -> v1.44): close 480 -> 530, normal 358 -> 414, far
  283 -> 336, turning 208 -> 271 fps; 99% of the frames under 3.5 ms at normal zoom (was 8.3).
- Copy for drawing in Rust (copy.rs), fog, minimap, head count and bars in Rust on a helper core (view.rs), one heavy job a
  frame (game_base.gd `may_run`), roads' picture made a little each frame. What a click shows skips that queue (hud.gd).
- **256 building angles** (tools/art/angles.py is the one constant; sheets 16 x 16). Mods' 128-angle sheets still work.
  A cold `--import` of the 249 sheets can take very long: copy `.godot/imported/*_turn.png-*` between worktrees.
- **Slots (`BD_NATIVE_SLOTS=1`) are still OFF by default.** Six 20-minute soaks and all tests passed with them on, a step
  is 25-33% cheaper, but with multi-core on fps doesn't change, and an `erase` in future code without `_slot_drop` could
  read freed memory (the audit covers 128 rows a step). Matt allowed turning them on if they pass: a later decision.
- **The 10-37 s frame in the test program: found (2026-12-22), after v1.44; confirmed on the PC.** updater.gd `cleanup()` ran 3 s after the start
  and went through every folder below the .exe, 6 deep, for *.old files: on Matt's PC that is Downloads\BronzeDawn-TestKit with
  the logs of thousands of tests. The kit's own window did it too, and meanwhile read nobody's output: a debug build's
  print() on Windows waits until its pipe is read (FlushFileBuffers), so the tests stood still as well. In the shipped
  v1.44 the same walk goes through a player's folder if the .exe lies in Downloads, and DELETES any *.old file there.
  Now only the game's own files are looked at (OWN_FILES, OWN_FOLDER: keep them in step with tools/build_release.sh).
- Test kit on the PC: tools/testkit (START-HELPER.bat, run.json, go_tests.txt / go_bench.txt). updater_qa has its own
  stand-in server (tests/fake_releases.gd), no Python; soak.gd: SELF=1 tries its verdicts on made-up numbers, BREAK=menu a
  leak from match to match.
- **HUD jobs** (hud.gd `_job_now`): one bigger job an update, the longest waiting first. In a fixed order the selection
  panel and the open scoreboard never got their turn under ~10 fps (housing_qa and scoreboard_qa check it).

## After v1.44 (branch day/life, 2026-12-22; not pushed, not built)
- day/all: the updater's clean-up fix, hud.gd's fair queue, new still things without delay, tests that hold on a fast PC.
- **Each map type has its own land** (scripts/game/land_look.gd: colours and features in one table; `_decor_own` in game_fx.gd: its
  plants) and **its own small wildlife** (scripts/game/wildlife.gd, tools/art/gen_wildlife.py). Looks only: same checksums as before on
  all five maps. tests/shots/env_film films the same places for before-and-after pictures.
- To measure on Matt's PC: perf_us["wildlife"] and the bigger ground shader's cost on the graphics card (a benchmark run).
- Open: updater_qa stops without a word on Windows (which step is unknown); still_qa's last fix has not run there.
