# Bronze Dawn - project guide for whoever works on it next

What the project is, how it is laid out, the rules that don't change, how to test, fix and build. The current state
(latest version, measured numbers, open points, pitfalls) is in `HANDOFF_NEXT_AGENT.md`. Then: `README.md` (the player and
modder guide, kept up to date with every feature), `CODEMAP.md` (every function with its line), `native/README.md` (the Rust
sim). The history is in git and `release-notes/`.

## Who and how
- **User:** Matt, usually on his phone. Replies short and outcome-first, numbers in tables, plain words. Plays long
  multiplayer matches with friends (big cities, 2,000+ units); T-Mobile Home Internet (CGNAT: can join, can't host without a
  tunnel).
- **For each change, deliver:** the change, tests passing, screenshots of anything visual (before and after), a short summary.
- **Builds:** the Windows zip only when Matt asks. Every build he gets has a new version: `application/config/version` in
  project.godot (window title, main menu, zip name, multiplayer check) and `release-notes/<ver>.md`.
- **GitHub:** ask before pushing. Never create releases or tags, never type passwords or tokens.
- **Agents:** he likes several at once; stop them when their job is merged. When he is away, ask for approvals by push
  notification. He likes routine work offloaded to his Gemini connector (only there when the Claude desktop app is open on his PC).
- **Commits:** small, one kind of change each, with the trailers `Co-Authored-By: <your model> <noreply@anthropic.com>` and
  `Claude-Session: <your session link>`.

## Hard rules (break these and multiplayer desyncs)
- **The simulation is deterministic:** identical on every PC, Intel and AMD, any thread count, Rust or GDScript. Integers only
  ("milli-tiles": `Sim.M` = 1000 per tile, `Sim.TPS` = 10 ticks a second): no floats that feed back into state, no `randf()`, no
  iteration over unordered things that changes outcomes. Ties broken by entity id.
- **Every player action is a command** (`apply_cmd(peer, {"t": ...})`), sent through `game.send()`. Never change sim state from
  UI code (tests do it directly; that's fine).
- Anything purely visual (fog, animation timing, sounds, health bars, wildlife) lives in scripts/game and scripts/ui and only
  *reads* the sim. Presentation data never goes into sim dictionaries.
- `checksum()` (sim.gd) is compared between machines every 50 ticks. A new source of commands must be recorded in
  `_tick_once` (game_net.gd) too, or replays drift.
- A rule that exists in Rust and GDScript is changed in both.
- GDScript that can run on several threads uses operators only on values with declared types (`x is Dictionary`, not
  `x != null`), or does it in Rust: a Godot 4.8 bug crashes the game otherwise (HANDOFF_NEXT_AGENT.md, pitfalls).

## Layout
```
scripts/
  main.gd       main menu, lobby, starting a match, the benchmark's command line
  autoload/     settings.gd, mods.gd, net.gd, audio.gd, updater.gd: the autoload singletons
  sim/          THE SIMULATION (class Sim), a chain: sim_base -> sim_map -> sim_space -> sim_spawn ->
                sim_move -> sim_commands -> sim_seasons -> sim_combat -> sim_economy -> sim_buildings
                -> sim.gd. Each extends the one before: ONE class, any function callable from anywhere.
                Also here: ai.gd (computer opponent), sim_checks.gd (SimChecks.run: tests, replays, live games)
  game/         THE MATCH ON THIS COMPUTER, a chain like the sim's: game_base (all vars, consts, shaders,
                setup, static helpers) -> game_net (lockstep, multi-core, recording, F9, desyncs) ->
                game_view (coordinates, view turning, camera) -> game_input (mouse/keys, placing) ->
                game_draw (the drawing pass, walls, flags) -> game_static (buildings, trees, turned
                pictures, shadows) -> game_units (units one by one, and the gpu_units batches) ->
                game_fx (effects, weather, scenery) -> game_overlay (bars, hover cards, F10) -> game.gd.
                Also here: ground.gd (ground shader), land_look.gd (each map type's colours and features),
                wildlife.gd, fish_layer.gd, static_layer.gd (cached scenery and snow tint), fog_layer.gd, post_fx.gd,
                overlay.gd, vision.gd, warm_up.gd (the cover at game start), replay.gd
  ui/           THE INTERFACE, a chain: hud_base (state, widgets, helpers) -> hud_panels (scoreboard,
                menu, players, big map) -> hud_top (top bar) -> hud_selection (selection panel and
                buttons) -> hud.gd (per-frame refresh, hover tip).
                Also here: techtree.gd + upgrade_card.gd, settings_panel.gd, market.gd, minimap.gd, menu_bg.gd,
                ui_theme.gd, cursors.gd, scaled_frame.gd (one picture of a half-size sheet, drawn 2x)
  bench/        benchmark.gd, sysmon.gd (system load during a benchmark), core_probe.gd (--core-probe)
native/         the sim in Rust (native/bd_sim), built into native/bin
mods/core/      JSON data + sprites. Every *_turn.png (all 256 angles, 16 x 16 half-size frames) is GENERATED: not in
                git or the source zip; tools/check.sh remakes them (~12 min)
tools/          check.sh (tests), codemap.py, sim_stubs.py, native_build.sh, build_release.sh, testkit/ (all tests in one
                Windows program), fake_release_server.py (trying the updater by hand)
tools/art/      art and audio generators
tests/          suite/ (what check.sh runs), shots/ (screenshot scenes), perf/ (profiling, stress),
                manual/ (run by hand); tests/kit.gd is the base for new ones. check.sh finds a test by
                name in any of them: tools/check.sh wall_qa
```
A chain file can only use what it or an earlier file declares. Functions: `tools/sim_stubs.py` writes stubs at the end of
sim_base.gd, game_base.gd and hud_base.gd (check.sh runs it). Variables: declare them in the earlier file ("declared here" blocks).

## Fixing bugs fast
1. **Find the code:** `CODEMAP.md` (regenerated by `tools/check.sh`), then read only that range. Don't read whole big files.
2. **Reproduce:** a bug report folder (F9 in game: `replay.bdreplay`, `screenshot.png`, `info.txt` with tick, camera tile and the
   selected entities in full; F1 notes hold a recording too) plays back with
   `REPLAY=<folder> SHOT=<file.png> xvfb-run -a $G --rendering-driver opengl3 --path . res://tests/manual/replay.tscn`
   Options: `TICK=` (stop earlier; 600 = 1 min), `CAM=x,y`, `SLOT=`, `REVEAL=1`, `ENT=id,id` (print entities), `DEBUG=1`, `CHECKS=1`.
   `REPLAY MATCH`: playback is identical to his game; `DRIFT` from tick N: code or data changed since he recorded (or a
   determinism bug, which `test`/`nettest` should then also catch). Replays only play back on the same version + mods.
   No report? Ask him to press F9 right when it happens with the misbehaving thing selected, F10 (debug view) on.
3. **Pin it with a test:** copy `tests/suite/kit_example.gd` (base `tests/kit.gd`: `start()`, `unit()`, `building()`, `give()`, `cmd()`,
   `run(ticks)`, `check()`, `finish()`), make it fail, fix, make it pass, add it to `ALL` in `tools/check.sh`.
4. **Rules broken?** `scripts/sim/sim_checks.gd` lists what must always be true. It runs every tick in kit tests and
   `invariants_qa`, and every 30 s in real games (`RULE BROKEN` in the log, listed in F9's info.txt). When you fix a bug a rule could
   have caught, add the rule.
5. **Desyncs** save a report on their own (`bug_reports/desync_<peer>_<time>/`: replay, hashes, info, log) and swap per-entity
   fingerprints (`Sim.entity_hashes`), writing `diff_<peer>.txt` naming the units that differ. Matt's folder alone is usually
   enough; with both: `A=<folder> B=<folder> ... res://tests/manual/desync_compare.tscn` says whether the commands differed, the first
   differing checksum, which units, and which machine computed wrongly.

## Commands
```
G=/home/claude/godot/Godot_v4.8-stable_linux.x86_64
tools/check.sh                 syntax + quick set (~1-2 min); `syntax` alone; `all` (every test + real host and client + a
                               deliberate desync); names of tests; `mc ...` with multi-core on; `both ...`. Its first lines say more
timeout 60 $G --headless --path . --check-only --script scripts/sim/sim.gd      # one script. A parse error makes Godot HANG
                               # ("Identifier not found: Net/Mods/Settings..." is normal there: autoloads)
timeout 300 xvfb-run -a -s "-screen 0 1600x900x24" $G --rendering-driver opengl3 --path . res://tests/suite/qa.tscn
timeout 200 $G --headless --path . --import                                       # after adding art, sounds or a class_name
tools/build_release.sh $G      # dll, export, dist/BronzeDawn-Windows-v<version>.zip (only when Matt asks)
```
Commands longer than ~10 minutes go in the background. Harmless noise in logs: ObjectDB/RID leaks, ALSA, V-Sync warnings.

Fresh sandbox (Godot and the templates aren't kept between sessions):
```
mkdir -p /home/claude/godot && cd /home/claude/godot
B=https://github.com/godotengine/godot/releases/download/4.8-stable
curl -sSLO $B/Godot_v4.8-stable_linux.x86_64.zip && unzip -q Godot_v4.8-stable_linux.x86_64.zip
curl -sSL -o t.tpz $B/Godot_v4.8-stable_export_templates.tpz
D=~/.local/share/godot/export_templates/4.8.stable; mkdir -p $D; unzip -q t.tpz 'templates/windows_*' 'templates/version.txt'; mv templates/* $D/
pip install --break-system-packages numpy pillow     # the art tools need them. Rust: https://rustup.rs; mingw-w64 for the dll
cd /home/claude/bronze_dawn && tools/check.sh         # the first run makes the angle sheets (~12 min) and imports
```
A fresh clone or worktree lacks `.godot` and the *_turn.png files: copy both from another one (importing the sheets again can take
very long).

## How things work that aren't obvious
- **Settings window applies on Apply:** widgets call `Settings.stage()`/`peek()`; the game reads `get_v()` (in effect).
  `apply_pending()` / `discard_pending()`; Back with changes asks. Code outside the window can `set_v()` directly.
- **Updater** (updater.gd; Settings > Updates): reads the latest GitHub release of `application/config/update_repo`; the release tag
  is the version (`v1.1`) and the zip must be attached with "windows" in its name, exactly as the build makes it. Install =
  unzip beside the exe, rename each replaced file to `.old`, move the new one in, restart; `.old` files go on the next start, only
  among the game's own (`OWN_FILES`, `OWN_FOLDER`: keep them in step with build_release.sh). Online play needs the same version:
  the older game gets a red notice with an Update button (version_qa, in `check.sh all`).
- **View turning** (Q/E, display only): all map -> screen goes through `game.iso()`, back through `world_to_tile`; use `tile_top()`
  for a footprint's top corner, `depth_of()` for draw order, `rot_mask()` for wall joins, `screen_face()` for units' left/right,
  `iso_transform()` for textures laid over the map. `b.rot` is 0-3 (R cycles). Buildings show
  `view_art(path, rot * VIEW_ANGLES / 4 + _va)`; between two pictures `BLEND_ANGLES` mixes them as a dot pattern (a soft fade
  looked blurry; Matt likes the dots). The tiled water can't turn: ground.gd's shader draws it then (`draw_water`).
- **Team colour:** magenta pixels become the player's colour: units on load (`Mods.team_tex`), buildings in `TEAM_SHADER` (recolouring
  each new angle on the CPU stuttered). The mark in the draw colour is rgb + 2.0, so alpha stays free.
- **Walls and gates** are drawn from parts (a post + an arm toward each neighbour; a gate's centred `_c` picture), bridges by their
  span's axis. The joined pictures (`_2_<mask>`, `_wide_2_<axis>`) are for placing one; mods may have only those.
- **Farms** are two pictures: `_flat` turns with the ground, `_up` stays upright.
- **Civilization art:** `sprites/civs/<civ>/...` if there, else the standard picture (`Mods.civ_sprite`).

## Art and audio
Everything is generated by `tools/art/*.py` (no external assets; never draw copyrighted characters or logos). The first lines of
each script say what it makes.
- `gen_art.py` (ground, people, trees, icons through gen_icons.py) also writes plain drafts of the buildings: always run
  `gen_buildings_all.py` after it, then `gen_elite.py`, `gen_slaver.py`, `gen_trade_art.py`, `gen_marble_ui.py`.
- `gen_buildings_all.py [style ...]` makes EVERY building picture (base + 6 civilizations, 3 stages, walls, gates, bridges, ruins) and
  its sheet. It runs the drawing functions of gen_art, civ_buildings, gen_walls, gen_ruins and gen_bridges through
  `light3d.py` (lit, textured), `views3d.py` RECORDS them as 3D shapes and `views16.py` draws those from every angle
  (`angles.py`: the one place that says how many; the game's side is `VIEW_ANGLES` and `Mods.SHEET_COLS/ROWS`). It checks that every
  picture keeps its size. Then stone houses, the farms' parts, and `prune_civ_dupes.py` (copies identical to the standard art).
- gen_walls, gen_ruins, gen_bridges, gen_trade_art run alone make only icons; gen_civs only the people.
- Props need a named anchor (`gen_art.prop`) or they drift when the view turns.
- After a change: import, then `art_qa view_qa angles_qa turn_all_shot ruin_qa`.

## GDScript gotchas
- Type inference fails on Dictionary values: write `var x: int = d.foo` (not `:=`) or Godot hangs on load.
- Reusing a loop variable name in nested scopes can break parsing. `%` in format strings needs `%%`. `isqrt` is `Sim.isqrt`.
- Tests that reach into the UI by child index break when layouts change.
- Units and buildings are Dictionaries: write `e["hp"]`, not `e.hp`, in code that runs often. With multi-core on, every `e.hp` bumps a
  counter all cores share.
- Whoever takes a unit out of `ents`, or erases one of its hot fields, calls `_slot_drop` first (native/README.md, slots).
