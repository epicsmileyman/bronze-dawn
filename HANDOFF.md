# Bronze Dawn - handoff for the next agent (Dec 5, 2026: the two branches merged)

Read this first, then `README.md` (the player and modder guide, kept up to date with every feature).

## Who and how
- **User:** Matt, usually on his phone. Replies short and outcome-first. Plays long multiplayer matches with
  friends (big cities, 2,000+ units); T-Mobile Home Internet (CGNAT: can't host without a tunnel, can join).
- **For each change, deliver:** the change, tests passing, screenshots of anything visual, a short
  plain-language summary, and the source zip.
- **Version number:** every build Matt gets has a new version (project.godot `application/config/version`,
  plus `export_presets.cfg` file/product_version): shown in the window title and on the main menu, and in
  the zip name (`BronzeDawn-Windows-v<version>.zip`). Raise the minor number per build (1.0, 1.1, ...).
- **Settings window applies on Apply:** widgets call `Settings.stage()`/`peek()`; the game reads `get_v()` (in
  effect). `Settings.apply_pending()` / `discard_pending()`; Back with changes asks. Code outside the window
  (tests, game) can still `set_v()` directly.
- **Updater (scripts/autoload/updater.gd, autoload `Updater`; Settings > Updates):** reads the latest GitHub release
  of `application/config/update_repo` (project.godot: epicsmileyman/bronze-dawn; players can override it
  in Settings). The release tag is the version (`v1.1`), and the Windows zip must be attached as an
  asset with "windows" in its name: exactly the `BronzeDawn-Windows-v<version>.zip` the build makes. The
  repo must be public. Install = unzip next to the exe, rename each replaced file to `.old`, move the new
  one in, restart; `.old` files are deleted on the next start. Online play needs the same version
  (Net.VERSION is the project version). A mismatch shows the older game a red "doesn't match, please
  update" notice with an Update button (main.gd `_on_version_mismatch`); the rejection text carries both versions
  so even pre-1.1 games show something sensible. Tested both ways round by version_qa (in `check.sh all`). Test: `tools/check.sh updater_qa` (uses tools/fake_release_server.py).
- **Windows zip:** one branch's notes say Matt asked to stop rebuilding `BronzeDawn-Windows.zip` after every
  change ("build it" = build). The merge (a big milestone) got one. Default: build only when asked.
- **Gemini:** Matt likes routine work offloaded to his Gemini connector (only when the Claude desktop app is
  open on his PC). It wasn't reachable in these sessions.

## History: two branches, merged
Both grew from the same handoff. Matt sent them in separate sessions and merged them on Dec 5:
- **Branch A (Dec 4, "BronzeDawn_1.zip")**: natural ground shader (`ground.gd`) with mountains, decor, rounded
  water; free/quarter view turning with an eased angle (`view_angle`, `_vq`); animals and fishing; natural
  disasters; plunder; bridges and gated bridges; AWOL after losing the Village Center; Romans; fog-of-war lobby
  option; no-villagers defeat rule; adaptive command delay; big bug audit and performance pass.
- **Dec 5, after the merge:** Matt didn't like buildings sliding off their tiles and snapping every 90
  degrees while the view spins, so every building is now drawn from 128 angles (first 16, then 64; Matt found those still jerky) (`tools/art/views16.py`: a real
  3D draw of views3d's recording: textured walls in their own coordinates, features as rectangles on their
  walls, 3D shapes shaded by facing). Files `<name>_a1.._a127.png` (`views16.ANGLES`, game.gd `VIEW_ANGLES`); the game picks
  `view_art(path, rot * 32 + _va)` (`_va` = nearest 128th of the view angle). The old `_v1-_v3` files
  are gone (mods may still use them; view_art falls back). Buildings with these pictures are drawn
  untinted with the team colour in the draw colour (alpha `TEAM_ALPHA`), and `TEAM_SHADER` on the game
  node paints the magenta: the CPU recolour (`Mods.team_tex`) per new picture made turning stutter.
  Shadows not baked yet borrow the building's last one (`_cast_like`). Then walls, gates, bridges
  and ruins too: walls are drawn from a post + an arm toward each neighbour (`_draw_wall_turned`,
  gen_walls.wall_part, no cast shadow), gates from a centred picture (gen_walls.gate_centred, `_c`),
  bridges and their gatehouses by the span's axis on the map (gen_bridges.deck3d / gate_end3d), ruins
  through views16 (transparent "bites" cut the walls; ground patches drawn first).
  `tests/turn_all_shot` shows them all.
  Dec 6: angles packed into one half-size sheet per picture (42,717 files -> 1,767; 413 MB -> 103 MB;
  import 3 min -> 1 min; ~4x less texture memory); sheets left out of git (history rewritten with
  git filter-repo to drop the old loose angle files: .git 287 MB -> 14 MB); game.gd split into
  scripts/game/; drag-spinning no longer re-bakes the ground details on every mouse move (is_turning);
  check.sh: syntax checks in parallel, network tests alongside, longest tests first.
  `BIG=1 PERF=1 res://tests/shots/village_spin.tscn` times a 208-building, 1,000-person town still,
  panning and turning (entity drawing ~17 ms still, ~21 ms turning on this sandbox's CPU).
  Blending the two nearest angles: a soft fade looked blurry; now `BLEND_ANGLES` (on) mixes them as a
  dot pattern on the art's pixels (TEAM_SHADER discards by a Bayer threshold when the draw colour's
  alpha < 1) for the middle half of each 128th; Matt liked that. Sprites are ~330 MB now; regenerating takes ~7 min, importing ~3 min. The team-colour mark in the draw
  colour is now rgb + 2.0 (so alpha is free for the fade).
- **Branch B (Dec 5, this session's base)**: dev tooling (match recording + F9 bug reports, F10 debug view,
  replay viewer, rule checks, desync reports with entity fingerprints, `tools/check.sh`, `CODEMAP.md`, test kit,
  sim split into `scripts/sim/`); Elite tier-2 troops; fed units heal; every building redrawn in a lit 3D
  style with all four sides (`_v1/_v2/_v3.png`); 4-way building turns.
- **How it was merged** (git history shows it): A was committed on the shared baseline, B's commits
  cherry-picked on top. The sim split was redone on A's bigger `sim.gd` (same file layout; A's new functions
  sit next to their neighbours), so B's later commits applied. B's own view rotation was dropped for A's
  (eased, free mode, ground shader); B's four-sided art is plugged into it: `view_art(path, rot + _vq)` in
  game.gd picks the side, `_draw_vflip` carries the mirror flag for art without sides (the ruins).
  B's art pipeline now leaves out the ground pad (A's natural ground draws dirt round buildings and casts
  shadows itself) and draws the Romans too. Elite upgrades follow A's instant research (no "time"), but keep
  their metal cost (Matt asked for metal); `research_qa` allows that. `replay_qa` is A's play-again test;
  B's recording test is now `recording_qa`.

## Layout
```
scripts/
  main.gd       main menu, lobby, starting a match (the only script left loose)
  autoload/     settings.gd, mods.gd, net.gd, audio.gd, updater.gd: the autoload singletons
  sim/          THE SIMULATION (class Sim), a chain: sim_base -> sim_map -> sim_space -> sim_spawn ->
                sim_move -> sim_commands -> sim_seasons -> sim_combat -> sim_economy -> sim_buildings
                -> sim.gd. Each extends the one before: ONE class, any function callable from anywhere.
                tools/sim_stubs.py writes stubs at the end of sim_base.gd for functions used earlier
                in the chain than they're defined (check.sh runs it).
                Also here: ai.gd (computer opponent), sim_checks.gd (SimChecks.run: tests, replays, live games)
  game/         THE MATCH ON THIS COMPUTER, a chain like the sim's: game_base (all vars, consts, shaders,
                setup, static helpers) -> game_net (lockstep, multi-core, recording, F9, desyncs) ->
                game_view (coordinates, view turning, camera) -> game_input (mouse/keys, placing) ->
                game_draw (the drawing pass, walls, flags) -> game_static (buildings, trees, turned
                pictures, shadows) -> game_units (units one by one, and the gpu_units batches) ->
                game_fx (effects, weather, scenery) -> game_overlay (bars, hover cards, F10) -> game.gd.
                Same stub tool (stubs in game_base.gd).
                Also here: ground.gd (ground shader), static_layer.gd (gpu_static cached layers),
                fog_layer.gd, post_fx.gd, overlay.gd, vision.gd, replay.gd
  ui/           THE INTERFACE, a chain: hud_base (state, widgets, helpers) -> hud_panels (scoreboard,
                menu, players, big map) -> hud_top (top bar) -> hud_selection (selection panel and
                buttons) -> hud.gd (per-frame refresh, hover tip). Same stub tool (stubs in hud_base.gd).
                Also here: techtree.gd, settings_panel.gd, market.gd, minimap.gd, menu_bg.gd,
                ui_theme.gd, cursors.gd, scaled_frame.gd (one picture of a half-size sheet, drawn 2x)
  bench/        benchmark.gd, sysmon.gd (system load during a benchmark), core_probe.gd (--core-probe)
mods/core/      JSON data + sprites (buildings: <name>.png, plus <name>_turn.png: all 128 angles, 16x8
                half-size frames; GENERATED, not in git or the source zip: tools/check.sh remakes them)
tools/          check.sh, codemap.py, sim_stubs.py, build_release.sh, dot_to_index.py, fake_release_server.py
tools/art/      art/audio generators; gen_buildings_all.py (+ light3d.py, views3d.py, views16.py) redraws
                all buildings
tests/          suite/ (what check.sh runs), shots/ (screenshot scenes), perf/ (profiling, stress),
                manual/ (run by hand); tests/kit.gd is the base for new ones. check.sh finds a test by
                name in any of them: tools/check.sh wall_qa
```
When a chain file needs a variable that a LATER chain file declares, the declaration has to sit in the
earlier file (GDScript reads a chain top-down): see the "declared here" blocks at the top of game_draw.gd
and hud_selection.gd.

## Hard rules (break these and multiplayer desyncs)

- **The simulation must be deterministic.** All gameplay math in `sim.gd` uses integers ("milli-tiles":
  `Sim.M` = 1000 per tile, `Sim.TPS` = 10 ticks/s). No floats that feed back into state, no `randf()`, no
  iteration over unordered things that changes outcomes. Ties broken by entity id.
- **Every player action is a command** (`apply_cmd(peer, {"t": ...})`), sent through `game.send()`. Never
  change sim state from UI code (tests do it directly; that's fine).
- `checksum()` (sim.gd, end of file) is compared between machines every so often.
- Anything purely visual (fog, animation timing, sounds, health bars) lives in game.gd/vision.gd/hud.gd and
  must only *read* the sim.

## Fixing bugs fast (read this)

1. **Find the code:** open `CODEMAP.md` (every section/function of every script with line numbers and its
   doc line, regenerated by `tools/check.sh`), then Read only that range. Don't read whole big files.
2. **Reproduce:** if Matt sends a bug report folder (F9 in game: `replay.bdreplay`, `screenshot.png`,
   `info.txt` with tick, camera tile and the selected entities in full), unzip it into its own folder and:
   `REPLAY=<folder> SHOT=/home/claude/art/bug.png xvfb-run -a $G --rendering-driver opengl3 --path . res://tests/manual/replay.tscn`
   Options: `TICK=` (stop earlier; 600 = 1 min), `CAM=x,y`, `SLOT=`, `REVEAL=1`, `ENT=id,id` (print entities).
   It says `REPLAY MATCH` if playback is identical to his game; `DRIFT` from tick N means code/data changed
   since he recorded (or a determinism bug - which `test`/`nettest` should then also catch).
   Replays only play back on the same game version + mods (check the warnings it prints).
   No report? Ask him to press F9 right when it happens, with the misbehaving thing selected.
3. **Pin it with a test:** copy `tests/suite/kit_example.gd` (base `tests/kit.gd`: `start()`, `unit()`,
   `building()`, `give()`, `cmd()`, `run(ticks)`, `check()`, `finish()`), make it fail, fix, make it pass,
   add it to `ALL` in `tools/check.sh`.
4. **Check:** `tools/check.sh` (~1-2 min: syntax of every script + qa, determinism, bugfix, replay) while
   iterating; `tools/check.sh all` (~4 min, includes real host+client sync and a deliberate desync) before shipping.
   Logs: `/tmp/bd_logs/<test>.log`. Exit code 0 = all passed.
5. **Git:** the project is a git repo (it travels inside the source zip). Commit after each finished
   change (`git add -A && git commit -m ...`), so `git diff` shows exactly what changed and bad edits revert.

6. **Rules broken?** `scripts/sim/sim_checks.gd` lists what must always be true (no negative resources,
   hp within max, lists in order, footprints marked, no unit inside a building, fields not over-worked...).
   It runs every tick in kit tests and `invariants_qa`, with `CHECKS=1` in the replay viewer, and every
   30 s in real games (first break of each rule goes to the log as `RULE BROKEN`, which F9's info.txt
   lists). When you fix a bug a rule could have caught, add the rule.
7. **Desyncs** save a report on their own (`bug_reports/desync_<peer>_<time>/`: replay, hashes.var, info,
   log) and swap per-entity fingerprints (`Sim.entity_hashes`) with the other player, writing
   `diff_<peer>.txt` naming the units that differ. Matt's folder alone is usually enough. With both
   players' folders: `A=<folder> B=<folder> ... res://tests/manual/desync_compare.tscn` says whether the
   commands differed, the first differing checksum, which units, and which machine computed wrongly.
8. **F10** in game = debug view (ids + states over everything, full data of the selected thing). Ask
   Matt for an F9 report with F10 on when a unit "does something weird".

Recording lives in `game.gd` (`rec`, `_tick_once`, `fast_forward`, `save_bug_report`, `bug_info`) and
`scripts/game/replay.gd`. Every applied command (players' and AIs') is stored per tick in apply order, plus the
checksum every 50 ticks; saved every 5 game minutes, at game end, on leaving, and on F9. If you add a new
source of commands, record it in `_tick_once` too or replays will drift.

## Fresh sandbox setup
Godot and the Windows export templates aren't kept between sessions:
```
mkdir -p /home/claude/godot && cd /home/claude/godot
curl -sSLO https://github.com/godotengine/godot/releases/download/4.3-stable/Godot_v4.3-stable_linux.x86_64.zip && unzip -q Godot_v4.3-stable_linux.x86_64.zip
curl -sSL -o t.tpz https://github.com/godotengine/godot/releases/download/4.3-stable/Godot_v4.3-stable_export_templates.tpz
D=~/.local/share/godot/export_templates/4.3.stable; mkdir -p $D; unzip -q t.tpz 'templates/windows_*' 'templates/version.txt'; mv templates/* $D/
cd /home/claude/bronze_dawn && mkdir -p build && timeout 300 $G --headless --path . --import
pip install --break-system-packages numpy pillow   # if missing (the art tools need them)
tools/check.sh      # first run makes the buildings' angle sheets (~7 min), imports them, then tests
```
(`build/` must exist before exporting.) A new `class_name` script also needs `--import` before it's found.

## Commands you will use

```
G=/home/claude/godot/Godot_v4.3-stable_linux.x86_64      # Godot binary in this sandbox
cd /home/claude/bronze_dawn

# syntax check one script (a parse error makes Godot HANG instead of exiting - always check first)
timeout 60 $G --headless --path . --check-only --script scripts/sim/sim.gd
#   ("Identifier not found: Net/Mods" from --check-only on game.gd etc. is normal: autoloads)

# run a test scene (most need a window -> xvfb)
timeout 300 xvfb-run -a -s "-screen 0 1600x900x24" $G --rendering-driver opengl3 --path . res://tests/suite/qa.tscn

# two-machine sync test (run together)
(ROLE=host timeout 400 xvfb-run -a $G --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > /tmp/nh.log 2>&1 &)
sleep 4; ROLE=client timeout 400 xvfb-run -a $G --rendering-driver opengl3 --path . res://tests/suite/nettest.tscn > /tmp/nc.log 2>&1
grep -h checksum /tmp/nh.log /tmp/nc.log      # both lines must show the same checksum, desync false

# after changing or adding art/sounds: re-import
timeout 200 $G --headless --path . --import

# Windows build (only when Matt asks, or for a big milestone) + the source zip
timeout 300 $G --headless --path . --export-release "Windows Desktop" build/BronzeDawn.exe
rm -rf /home/claude/release/BronzeDawn && mkdir -p /home/claude/release/BronzeDawn
cp build/BronzeDawn.exe README.md /home/claude/release/BronzeDawn/ && cp -r mods /home/claude/release/BronzeDawn/
cd /home/claude/release && rm -rf BronzeDawn/mods/core/sprites && zip -qr /home/claude/BronzeDawn-Windows-v$(grep -oP 'config/version="\K[^"]+' /home/claude/bronze_dawn/project.godot).zip BronzeDawn   # (sprites are inside the exe)
cd /home/claude && zip -qr BronzeDawn.zip bronze_dawn -x 'bronze_dawn/.godot/*' 'bronze_dawn/build/*' '*_turn.png' '*_turn.png.import' '*/__pycache__/*'   # includes .git; ~40 MB
```

Commands longer than ~10 minutes (e.g. `long_match`) must be run in the background and polled.

## Tests
`tools/check.sh all` runs the whole list in `ALL` (both branches' tests) plus host+client sync and a
deliberate desync; ~15 min on 2 cores. Known: `combat` prints "PROBLEMS FOUND" (the same 8 on branch A
before the merge: its training/ranged checks predate A's changes); `fit_qa` needs `tests/manual/fit_all.sh`;
`bugfix_qa` and `settings_sweep` are slow under load (run with JOBS=2). Harmless noise: ObjectDB/RID leaks,
ALSA, V-Sync warnings.

## GDScript gotchas seen here

- Type inference fails on Dictionary values: write `var x: int = d.foo` (not `:=`) or Godot hangs on load.
- Reusing a loop variable name in nested scopes can break parsing.
- `%` in format strings needs `%%`.
- `isqrt` is `Sim.isqrt` (not global).
- Tests that reach into UI by child index break when layouts change (shot_tree did).

## Art and audio

- Everything is generated by `tools/*.py` (no external assets). Magenta pixels are recoloured to the
  team colour at load. Per-civilization variants live under `mods/core/sprites/civs/<civ>/...` and are
  picked automatically (`Mods.civ_sprite`, falls back to the base sprite).
- **Four sides + turning view (2026-12-05):** Q/E turn the view (`game.view_rot`, display only). All
  map->screen goes through `game.iso()` (turned by `rot_xy`), back through `world_to_tile` (`unrot_xy`);
  use `tile_top()` for a footprint's top corner, `depth_of()` for draw order, `rot_mask()` for wall joins,
  `gate_axis/gate_pos` for gates, `screen_face()` for units' left/right, `iso_transform()` for textures
  laid over the map (fog), minimap `_view_xf()`. Ground layers are cached per view (`_ground_cache`).
  Buildings: `view_art(path, rot + view_rot)` -> `<sprite>_v1/_v2/_v3.png`. `b.rot` is 0-3 (R cycles).
  The art: `tools/art/views3d.py` RECORDS each generator's drawing (3D points via a recording Iso.p,
  ImageDraw calls via a Recorder) and RENDERS it from 4 sides: boxes turned (light3d), features put on the
  wall they belong to or hidden, front-only things completed (features mirrored onto back walls, edge
  battlements to back edges, each connected free shape given its missing half), painter's sort with
  "standing on a box" rule, faces culled by outward normal. `civ_buildings.battered` is recorded as a box.
  tools/gen_buildings3d.py (the hand-drawn sample) is no longer used. tests/view_qa, art_qa.
- **Buildings (3D style, 2026-12-05):** `tools/art/gen_buildings_all.py` redraws EVERY building sprite (base +
  5 civs, stages 0-2, plus `<name>_turned.png` for each, walls/gates, wood tower, outposts) by running the
  old generators (gen_art.building, civ_buildings.build, gen_walls, gen_ruins) through `tools/art/light3d.py`,
  which swaps in lit/textured versions of their drawing pieces (box, poly, door, windows, banner, crenels,
  pad + a shadow pass). Then it applies the hand-drawn `tools/gen_buildings3d.py` versions (base and
  Babylonian Village Center, House, Barracks). Running gen_art.py / gen_civs.py / gen_walls.py /
  gen_ruins.py / gen_trade_art.py alone brings back the OLD flat buildings: always run
  gen_buildings_all.py after them. It checks every image keeps its size. tests/art_qa checks every picture
  has its three other sides.
- `tools/art/gen_walls.py` (walls, gates incl. `gate_wide`, wooden tower), `gen_civs.py` (civ variants; it
  regenerates a lot - prefer small targeted scripts), `gen_audio.py` (UI sounds, effects, 3 music tracks
  as ogg via ffmpeg).
- Never draw copyrighted characters/logos.

## Recent session history (latest last)

Market + leather/bricks; lobby colour button; walls/gates/towers with point-to-point placement; tower
garrisons; selection type buttons; idle-villager box; call to arms; abandoned ruins + outposts; Palace and
Research; seasons; 5x bigger maps, scouts, fogged minimap, full map; winter hunger, firewood, cannibalism
with blood toggle; 2,000+ unit performance work + population limit; building HP bars under attack;
rotate buildings (R); "?" over idle villagers; farmers keep their field (claims fix); fog of war on the
world view (grey); last-Village-Center victory + scoreboard; softer UI sounds + new music; seasons 10 min;
clearer upgrade tree (family rows, lit lines only when requirement met, research badges); 2-wide gates;
CGNAT detection + lobby help (playit.gg / Tailscale / friend hosts); animal animations desynced;
research slowed (VC 1/min, Palace 2 + 1/scholar), costs 1-10 by rarity, "civilization points" renamed;
dev tooling: match recording + F9 bug reports + replay viewer, tools/check.sh, CODEMAP.md, tests/kit.gd, git;
sim.gd split into scripts/sim/ chain, rule checks (sim_checks.gd), automatic desync reports + compare tool,
F10 debug view, game log in F9 reports.
Tier 2 troops: elite_spearman/axeman/archer/slinger (units.json "upgraded_from"), techs elite_* with
"upgrades_unit" at Barracks/Archery Range (metal); Sim.unit_for() maps base->elite for training/cost/HUD;
_apply_unit_upgrade converts units (incl. garrisons, queues); _matches lets unit:<base> effects hit elites;
AI researches them after Bronze Age; art from tools/art/gen_elite.py; tests/elite_qa, elite_shot.
Healing when fed: Sim._regen / regen_active (sim.gd, once a second per unit), game.json "regen"; not while
starving or within after_hit_seconds of `e.hurt`; tests/regen_qa. Fixed two old bugs the rule checks /
check.sh exposed: kill() of a gate half left the other half half-removed (crashed _update_pop), and
eject() appended units out of id order (tests/order_qa). check.sh per-test timeout is 240 s.
Dec 6 (after v1.4, local only, NOT pushed - Matt said wait): Ctrl-click adds to selection; Wanderer tents
lighter (civ_buildings TENT palette); Beaten Paths (sim wear/roads dicts, _tread in step_move, _decay_roads,
+10% on roads via _road_user, drawn by game_fx _draw_roads; roads_qa); Stone Housing (house "upgrade" with
"requires" tech + "one_at_a_time", hidden stone_house def, gen_stone_houses.py; housing_qa); stuck watchdog
(_unstick/_detour, STUCK_SECONDS; stuck_qa); drowning struggle (st "drown", DROWN_SECONDS, _draw_drowning);
hidden Slavery rule (Net setting "slavery", lobby Ctrl+Shift+H, units.json "rule"/"captures", _enslave in
sim_combat, e.slave: no pop/upkeep/regen, 80% speed, no damage, _freeze_slaves in a blizzard; slavery_qa).
FEATURES net scenario now runs to tick 2100 (Slaver walks ~90 tiles) and compares checksum@2000.
Dec 7 (local only, not pushed, not in the v1.5 exe): dead code removed; zoom-out draw calls (tile sheet
_pack_tiles, resource sheet _ratlas/_rc); kiln worker inside + fire/smoke (in_kiln, b.ctick, _draw_kiln_fire);
storage (prune_civ_dupes.py, WebP method 6: pck 82 -> 40 MB; a fresh import takes ~20 min); sim hitches
(_dead_ends/_grid_ver, _routes/_shared_route in set_path). food_qa's upgrade count allows for an early win.
Dec 9: v1.6 built and sent (not pushed). After it (local only): ground speckle anchored while turning;
population-cap work: sim caches (_bver/_rver, dropoffs_for, fields_of, _near_cache, _warm map), per-unit
_unstick, resumable step + frame slicing (g.slice_steps, _slice_step, _at_begin/_disp_acc/tick_f()), HUD
_census, vision marking; tests/slice_qa; render_stress CAP=1 / SIMTICKS / UITIME / WINTER modes.
bugfix_qa sometimes hits its 400 s limit in a full run on a loaded machine (120-145 s alone).

## Open ideas / loose ends

- No relay server exists: a host on CGNAT needs playit.gg or Tailscale (lobby explains it).
- Rotation mirrors the building picture (two facings), since each building has one drawn view.
- Farm bug was reproduced only for "another villager sent to the farm while the farmer is away";
  if Matt still sees farmers wander, ask for the exact situation.
- README "Ideas for next versions" section has more.
- **Found 2026-12-05, not fixed yet (told Matt):** in `long_match` (8 Hard AIs, Huge, pop 500) the AIs go
  from ~2,000 units at minute 30 to ~37 by minute 35, i.e. the first winter (seasons 10 min, winter =
  minutes 30-40) wipes them out. Same on the code before the tooling changes. Likely AIs don't stock
  food/firewood for winter at that scale. Long-match numbers above (2,500 units at min 40) predate it.

---
# Branch A's notes (Dec 4), kept as they were
## Done this session (all tested)
1. **River rotation fix.** The tiled water layer can't rotate, so when the view is turned it's hidden and `ground.gd`'s shader draws the water (`draw_water` uniform, rounded shores, foam). Test: `rot_ground`.
2. **Fog of war lobby option** (`Net.settings.fog`):
   - `"explored"` (default): enemy troops stay visible anywhere explored.
   - `"sight"`: the old behaviour.
   - Buildings count as found if any part of their footprint was seen (`vision.building_known`).
   - The lobby settings grid is now 4 columns so the menu still fits at 1280x720.
   - Test: `fog_qa`.
3. **Bug-audit fixes:**
   - Command-button tooltips: a custom `hud.hover_tip`, so they survive panel rebuilds and show at once.
   - Settings lambdas are disconnected on exit.
   - Allies are no longer treated as enemies: cursor, right-click, rings and HP bars.
   - Right-clicking a full farm no longer pulls villagers off their jobs.
   - Hunger, fire and floods no longer sound the "under attack" alarm (it needs `e.hurt`).
   - Garrisoned units are now included in starvation, healing, HP upgrades, unit `max` counts, and the HUD People/Food breakdowns.
   - Two-tile gates share build progress and HP.
   - Villagers remember what they were sent to gather (`gather_t`).
   - Market prices are integer thousandths and are in the checksum.
   - Soil falloff uses an integer table instead of `exp()`.
   - UPnP/join race: attempt tokens added, and a tunnel address is kept.
   - The wall panel counts a 2-tile gate once, with no double upgrade cost.
   - Civ sprites from mod folders next to the exe now load.
   - Palace/building names in "full" messages; no winter breath on mad villagers in summer; lobby preview updates on colour change; AI wood-fallback count fixed; no cannibal hunt right after the dead were eaten.
   - Already fixed before this session: the leather count per hide, and the idle-button guard.
4. **New rule: no villagers means defeat** (`sim._has_or_can_make_villager`, called in `_check_victory`).
   - Only applies after a Village Center has been founded.
   - The player is defeated when they have no villager outside, inside a building or in training, and can't afford one.
   - With a Market, one material they're short of can be covered by trading.
   - Test: `defeat_qa`.
5. **Performance:**
   - Changes:
     - The draw sort is now a packed int64 native sort.
     - Tower battlements are baked into one texture per tower sprite.
     - Seasonal ground details are baked into culled chunks (`DetailChunk`) and drawn live only while the view turns.
     - Wall masks are cached.
     - Blood pools are baked.
     - Team recolour works on the raw bytes.
     - `_after_tick` loops over `sim.active`.
     - Chasers re-path only when their target has moved, and less often when it's far away.
     - `_grid` cell arrays are reused.
     - The AI enemy-target lookup uses per-player building lists.
     - The minimap base is refreshed only when the resource count changes.
     - The fog view update is skipped when nothing has changed.
     - HUD rebuilds are capped at 4 a second when only numbers change.
   - **Measured** on the 8-player huge late game (`render_perf`):
     - Script time per frame dropped about 25%.
     - The sim went from 1.72 to about 1.66 ms/tick.
     - The test machine uses software rendering, so absolute FPS there isn't meaningful.
6. **Tests passing:**
   - qa, bugfix_qa, market_qa, hunger_qa, wall_qa, team_qa, food_qa, gather_qa, net_qa, tooltip_qa, ui_qa, settings_qa, spawn_qa;
   - fog_qa, defeat_qa, replay_qa, siege_qa, research_qa, animals_qa, bridge_qa, plunder_qa, season_qa, leader_qa, awol_qa;
   - disaster_qa, ruin_qa, seed_qa, arms_qa, rot_ground, rotate_shot, settings_sweep, fit_qa (lobby);
   - soak (3 minutes; memory grew 4.9 MB).
   - tooltip_qa, spawn_qa and settings_qa were updated for the new tooltip and alarm behaviour.

## Unfinished: start here
1. **Check the new defeat rule against the AI audit.**
   - In `tests/manual/ai_audit.tscn` (4 AIs, medium map, seed 7), 2 of the 4 AIs show "(out)" by about minute 23.
   - It isn't confirmed whether that's normal conquest or the new no-villagers rule knocking AIs out after a famine. The audit shows starving episodes, slot 2 from 15:20.
   - **To check:** temporarily disable the `elif p.get("founded"...)` branch in `_check_victory` and compare which slots are out and when. Also grep the event log for "no villagers left".
   - **If AIs die from famine too easily:** keep the rule, but strengthen AI famine recovery (keep a food reserve for one villager, build farms earlier), or ask Matt.
2. **Items left from the performance list:**
   - Store per-unit prev positions instead of rebuilding the `prev_pos` dictionary each tick. This needs care: don't put presentation data into sim dictionaries.
   - Per-player unit lists `_owned_u[slot]`, kept up to date on spawn, death, garrison and eject.
   - Compact `active`/`order` lazily instead of `.erase()`.
   - A typed `Unit` class instead of dictionaries. This is a big refactor; only do it if aiming for 3,000+ units.
   - A GPU shader for team colours. It needs a separate canvas item per sprite, so it's a large drawing rewrite.
   - Update HUD buttons in place instead of rebuilding them (they're currently throttled to 4 a second).
   - A cheap straight-line check before running A* on short chases.
3. **Build:** the merged game was built once (Dec 5). Build again only when Matt asks.

## Loose ends from branch B
- Computer players lose almost everyone in the first winter of a long AI match (minutes 30-40,
  `long_match`). Not looked at yet (branch A's AI audit item above may be related).
