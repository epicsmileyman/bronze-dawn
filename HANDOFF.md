# Bronze Dawn — handoff for the next agent (Dec 4, 2026)

## Who and how
- **User:** Matt, usually on his phone. Replies should be short and outcome-first.
- **For each change, deliver:**
  - tests passing;
  - screenshots of anything visual;
  - a short plain-language summary.
- **Don't build Windows zips unless asked.** Matt asked to stop rebuilding the Windows game (`BronzeDawn-Windows.zip`) after every change. Only build it when he says "build it".
- **Gemini:** Matt likes routine work offloaded to his Gemini connector, which is only available when the Claude desktop app is open on his PC. It wasn't reachable this session.

## Project
- **What it is:** a Godot 4.3 GDScript isometric RTS, in a Bronze Age setting.
  - Deterministic lockstep multiplayer, so all sim math must stay integer/deterministic. Commands go through `sim.apply_cmd`, and `sim.checksum()` is compared across machines.
  - Moddable JSON data lives in `mods/core/` (units, buildings, resources, techs, civs, game.json).
- **Main scripts:**
  - `scripts/sim.gd`: the simulation, integer milli-tiles, M=1000, TPS=10.
  - `game.gd`: drawing and input.
  - `hud.gd`: panels.
  - `ai.gd`: computer players.
  - `vision.gd`: fog of war.
  - `main.gd`: menus and lobby.
  - `net.gd`: networking.
  - `ground.gd`: the ground shader.
  - `mods.gd`: data and textures.
  - `settings*.gd`: settings.
- **Godot binary:** `/home/claude/godot/Godot_v4.3-stable_linux.x86_64` (in the old workspace; reinstall Godot 4.3 if missing).
- **Running tests:**
  - Command: `xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . tests/<name>.tscn`
  - Tests print `ok:` / `FAIL:` lines.
  - Check syntax first, because a parse error can hang Godot.
  - Run `--import` after adding PNGs.
- **Build, only when asked:**
  - Export: `godot --headless --path . --export-release "Windows Desktop" build/BronzeDawn.exe`.
  - Zip the exe, README.md and `mods/` as `BronzeDawn-Windows.zip`.
  - Source zip: everything except `build/` and `.godot/`.
- **GDScript gotchas:**
  - Give explicit types where `:=` would infer Variant.
  - Never change sim state from drawing code.
  - Spawned resources must be indexed in `_rgrid` or they won't be drawn.
- **README.md** documents every feature and lists every test. Keep it updated.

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
   - In `tests/ai_audit.tscn` (4 AIs, medium map, seed 7), 2 of the 4 AIs show "(out)" by about minute 23.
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
3. **No build:** the Windows build hasn't been made since these changes. Build only when Matt asks.
