# Bronze Dawn - where it stands (2026-12-24)

Read `HANDOFF.md` first (rules, layout, commands). This file: the current state, numbers, proofs, pitfalls, open points.

## State
- Latest build: **v1.47** (2026-12-24). GitHub `main` holds v1.47 (pushed with Matt's OK); no releases or tags there by agents.
- New in it: all music and sounds are recordings (sounds/CREDITS.md: CC0 and MIT sources only; tools/audio/; player and mix in
  scripts/autoload/audio.gd: variants, distance, battle music, nature); settings in two columns (settings_panel.gd); `Settings.apply`
  touches the window only when its mode or size changed; big "Out of housing" notice (hud_top.gd, `tell_housing`); no building on or
  beside a live animal (`animal_near` in sim_space.gd); the turn card only after R; Village Center 1 research a minute (computer
  players reach the Bronze Age about minute 14 instead of 7: Matt was told and built it so). Matt wants NO further sounds
  (unit voices, footsteps, building or animal sounds): don't add them.
- New in v1.46: the whole interface (docs/UI_STYLE.md: layout close to TFC2's, all artwork our own): resource bar with the food dial
  (hud_top.gd, hud_dial.gd), leader and control groups (hud_strip.gd, new: Ctrl+1-9 / 1-9), the map's corner at the bottom RIGHT
  (map_corner.gd, sized by the setting `minimap_scale`), selection and command panels (hud_selection.gd, command_grid.gd, stat_card.gd),
  Upgrades window with a picture card each (techtree.gd, upgrade_card.gd, tools/art/gen_cards.py), menus (main.gd, menu_kit.gd), one
  window frame (stone_window.gd) and theme (ui_theme.gd, tools/art/gen_stone_ui.py), icons (ui_icons.gd, gen_ui_icons.py).
  Order "back_to_work" (N, "gather last resource"): villagers remember the job an order took them from (`was_st`, `was_tgt`).
  A new upgrade or civilization needs its scene in gen_cards.py (art_qa checks).
- New in v1.45: each map type has its own land (land_look.gd, `_decor_own` in game_fx.gd) and small wildlife (wildlife.gd), looks only;
  solid fog over unexplored land; the updater cleans up only the game's own files; hud.gd's fair queue; new still things show
  without delay; a clean-up of the whole code. The hidden settings fog_spread, gpu_minimap_fog, gpu_weather and view_threads are
  gone (no gain measured); gpu_static is no setting any more but how the game draws (static_layer.gd; tests: its `plain`).
- Open: updater_qa hangs on Windows (step unknown), so Matt gets new versions as zips by hand. The lobby has no chat and no
  "ready" state (both need network code).
- Engine: Godot 4.8-stable, templates 4.8.stable. Rust: godot-rust gdext 0.5.6 with `api-4-7` (loads in 4.8).
- Windows draws with Vulkan (Mobile renderer; falls back to OpenGL), Linux and the tests with gl_compatibility.
- Native ON by default: core, space, spawn, movement, commands, seasons, combat, economy, the step loop, draw, copy, view.
  OFF: slots. Without the library the GDScript sim plays the identical game.
- multi_core: on by default with 6+ processor threads.

## Switches
`BD_NATIVE` (unset, `off`, a list, `all!` = fail if one is missing), `BD_NATIVE_LOOP=0`, `BD_NATIVE_SLOTS=1`, `BD_SLOT_CHECK=1`, `BD_ROUTE_CHECK=1`,
`BD_SET=key=value,...` (settings), `BD_CORES`, `BD_WARM=0/1` (the cover at game start; off in tests), `BD_THIS_PC_ONLY=1`,
`BD_FAKE_VERSION`. Players' side: `--rendering-driver opengl3`,
`--bench=all|extreme --bench-secs=N --set=k=v,... --bench-out=<file>`, `--bench-back` (don't keep the window in front).

## Proof every sim change needs
- `tests/perf/step_ref` with `SCENES=battle,large,extreme REF=<reference>`: "REF MATCH 22 of 22" with PATH_THREADS=1 and 4, and with
  BD_NATIVE=off. Make the reference from an untouched tree with `SAVE=<file>`.
- `tests/perf/native_cmp` (`LOOP=1`, `BD_NATIVE=all!`): every field of every entity identical, native against GDScript.
- `tools/check.sh`, and `tools/check.sh mc test thread_qa note_qa path_qa`; `all` before a build.
- Every proof must print the native list (`native [...]`), or it may have run on the fallback.
- One Godot or cargo at a time on a small box (`flock -o <file> ...`).
- Linux never shows Windows' limits: run the test kit on the PC before a release.

## Measured on Matt's desktop (Ryzen 7 5700X3D 8c/16t, RX 7900 XTX), 8 players, ~8,000 units, multi-core on
| frames a second | v1.43 | v1.44 | v1.45 |
|---|---|---|---|
| close up | 480 | 532 | 575 |
| normal zoom | 358 | 415 | 489 |
| zoomed out | 283 | 336 | 442 |
| view turning | 208 | 271 | 280 |

99% of the frames at normal zoom under 3.5 ms (was 8.3). A step: 25-28 ms (v1.43; 19-21 with slots, fps unchanged). A step costs more on the second
core than on the main one (v1.42: 24-30 against 16-18 ms; unexplained).

## Testing on Matt's PC
- `tools/testkit/build.sh <tree> <name>` packs game + tests into one exe that runs them all, each with its own settings folder
  (run.json picks tests, `PATCH_ONLY=1` makes a small patch.pck). On the PC: START-HELPER.bat, go_tests.txt / go_bench.txt.
- Always the same folder there (Downloads\BronzeDawn-TestKit): a new folder is a new program to Windows and its firewall asks
  again. BD_THIS_PC_ONLY=1 (set by check.sh and the kit) keeps hosted games on 127.0.0.1.
- Known failures there: camera_qa (real mouse), art_qa (lists files an export doesn't have), benchmark_qa's multiplayer lines.
- The kit runs 3 at once: with 7 Vulkan games starting together AMD's driver refused some a window (VkResult -4). One game
  alone is not affected.
- A benchmark counts only with its window in front (Windows shows an unfocused one late: ~40 stutter frames a view). It
  keeps itself in front and reports "window: focused in N% of the frames". Leave the PC alone meanwhile.
- Started by hand through File Explorer (computer use: click tier; access expires after 2 idle hours).

## Pitfalls
- **Godot 4.8 crash with threads:** `gdscript_vm.cpp` OPCODE_OPERATOR caches an UNTYPED operator on its first run and writes the type
  signature before the function pointer: two threads running the line for the first time at once jump to garbage (0xC0000005).
  Hence the rule on declared types. 18 crashes in 5,600 starts before, 0 in 5,600 after.
- **Windows TLS:** a program gets 1088 slots; a `thread_local!` per call site (~2000) killed long matches ("out of TLS indexes",
  0xC0000409). Shared statics now (`Once` in store.rs); native_build.sh refuses the old pattern.
- **AMD's OpenGL driver** stalled ~70 ms a few times a view (ANGLE/D3D11 worse); Vulkan doesn't. Don't go back.
- **A debug build's print() on Windows** waits until its pipe is read: a test starter that doesn't read its tests' output stops them.
- **Never walk the folders below the .exe:** it may lie in Downloads. (v1.44's updater did: 10-37 s frames, and it deletes any
  `*.old` there. Fixed in v1.45.)
- **Shared cargo target folders** between clones load each other's library and give a false "REF MATCH". Each clone builds in its own
  `native/target`.
- **GDScript -> Rust** costs ~200 ns + ~150 ns for the sim + ~45 ns a Dictionary: port whole loops, never small per-unit functions.
- `Ent::arr` fails on typed arrays (`e["path"]`): use AnyArray.
- **Slots:** whoever erases a hot field or takes a unit out of `ents` without `_slot_drop` first makes Rust read freed memory. They also rely
  on how Godot's Dictionary stores its elements: look again at every Godot upgrade.
- **One heavy job a frame** (`may_run` in game_base.gd; hud.gd `_job_now`, the longest waiting first): in a fixed order the panel and
  the scoreboard never got their turn under ~10 fps. What a click shows skips the queue.
- **Tests:** use the kit's own mouse (tests/kit.gd own_pointer / make_stage, point(), click()), never warp_mouse. Wait in
  real time (`wait_for`, `show_panel`), never a number of frames (500 a second on the PC). `save_shot` writes only with OUT=<folder>.
- Godot wants .uid files tracked. Tests that step the game by hand set `g.slice_steps = false`.

## Open points
1. **Slots on by default?** All tests and six 20-minute soaks passed with them on; a step is 25-33% cheaper, fps the same with
   multi-core on. Matt allowed it if they pass. First: long real matches, and the cost when off (~8%, unproven).
2. To measure on the PC: `perf_us["wildlife"]` and the bigger ground shader (a benchmark run); the warm-up cover's effect
   (tests/perf/first_frames).
3. updater_qa stops without a word on Windows (which step is unknown); still_qa's last fix has not run there.
4. The Mobile renderer is untested on Intel and NVIDIA and on PCs without Vulkan; picture tests here only cover gl_compatibility.
   The benchmark's "Renderer:" line still says gl_compatibility under Vulkan.
5. Rust, next: hot unit fields in Rust-owned arrays, so units can be stepped on several cores (native/README.md, phase 3); ai.gd
   (~4 ms a step); buildings called from the Rust loop.
6. `--render-thread separate` halved the frame time in one software-GL test: try on Windows drivers before offering it.
7. In-game texts behind the data: the lobby says disasters come "10% a season" (game.json: 25), leather "1 for every food" (1 for
   every 2).
8. No relay server: a host on CGNAT needs playit.gg or Tailscale (the lobby explains it).
