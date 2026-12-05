# Bronze Dawn - handoff for the next agent

Read this first, then `README.md` (the player and modder guide, kept up to date with every feature).

## The project and the person

- **Bronze Dawn** is an original Bronze Age base-building RTS (think early Age of Empires) made in
  **Godot 4.3, GDScript**, Windows build for playing with friends over the internet. Moddable through JSON.
- It started because modding the game *TFC2 (The Fertile Crescent 2)* was blocked; this is its own game now.
- The user is **Matt**. He plays long multiplayer matches with friends (big cities, 2,000+ units, hundreds of
  buildings) and asks for features and fixes in plain language, often several at once. He plays on
  **T-Mobile Home Internet (CGNAT: he can't host without a tunnel; he can join others)**.
- What he expects back each time: the change done, tests passing, a fresh **Windows build zip** and **source
  zip**, screenshots of anything visual, and a short plain-language summary (what changed, what to know).
  He reads on a phone: keep replies short, lead with the outcome.

## Layout

```
project.godot          autoloads: Mods (mods.gd), Net (net.gd), Settings (settings.gd), Sfx (audio.gd)
scenes/main.tscn       menu + lobby (scripts/main.gd); the game is created from there
scripts/
  sim.gd        THE SIMULATION (class Sim). Deterministic lockstep, everything gameplay lives here
  ai.gd         computer players (SimpleAI): read the sim, emit the same commands a player would
  game.gd       the match on this computer: camera, input, drawing the world, sending commands
  hud.gd        top bar, selection panel, buttons, menu, scoreboard
  techtree.gd   Upgrades window (T)
  vision.gd     fog of war (client side only)
  minimap.gd    minimap + full map (M)
  net.gd        ENet lobby, invite codes, UPnP, tunnels, command relay, checksums
  mods.gd       loads mods/*/ JSON, team-colour recolouring, per-civ sprite lookup
  settings.gd / settings_panel.gd   options + keybinds (KEY_ACTIONS)
  audio.gd      Sfx: sounds, music playlist (music_1..3.ogg, quiet gaps between)
  market.gd, overlay.gd, ui_theme.gd, cursors.gd, menu_bg.gd
mods/core/      buildings.json units.json techs.json civs.json resources.json game.json + sprites/
example_mods/   sample mods
sounds/         generated .wav effects + .ogg music
tools/          Python generators for ALL art and audio (PIL / numpy / scipy, ffmpeg for ogg)
tests/          ~50 test scenes (*.tscn + *.gd), see below
build/          Windows export output (not in source zip)
```

## Hard rules (break these and multiplayer desyncs)

- **The simulation must be deterministic.** All gameplay math in `sim.gd` uses integers ("milli-tiles":
  `Sim.M` = 1000 per tile, `Sim.TPS` = 10 ticks/s). No floats that feed back into state, no `randf()`, no
  iteration over unordered things that changes outcomes. Ties broken by entity id.
- **Every player action is a command** (`apply_cmd(peer, {"t": ...})`), sent through `game.send()`. Never
  change sim state from UI code (tests do it directly; that's fine).
- `checksum()` (sim.gd, end of file) is compared between machines every so often.
- Anything purely visual (fog, animation timing, sounds, health bars) lives in game.gd/vision.gd/hud.gd and
  must only *read* the sim.

## Simulation essentials (sim.gd)

- Entities are Dictionaries in `ents` (id -> dict); `k` is `"u"` unit, `"b"` building, `"r"` resource.
  `order` = all ids in creation order (used by checksum); `active` = units + buildings only (use this for loops).
- Spatial grid: `_grid` (cells of `CELL`=8 tiles) of unit ids, rebuilt every other tick in `_build_grid`,
  plus `_gmask` (which players have units per cell), `mil_count`, and `claims` (who works which field;
  incumbents keep their place - see the comment there). `_bgrid` for buildings, `_rgrid` for resources.
  `occ` = per-tile occupant id. `units_near()`, `_find_enemy()` (ring search, nearest first),
  `nearest_resource()`.
- Per-entity caches: `e.key` (stat key), `e.spd`, `e.mil`. Idle units are only updated once a second.
- Unit states: idle, move, attack, gather, return, build, garrison, cannibal, feast.
- Players: `players[slot]` with `res`, `techs`, `alive`, `founded`, `stats` (scoreboard totals),
  `food_eaten`, `team`, `civ`...
- Victory (`_check_victory`): before founding, the Leader keeps you alive; once you've had a finished
  Village Center (`is_capital`), losing every *finished* one is defeat. Last side standing wins.
- Gates are 2 tiles: `_spawn_gate` makes two pieces linked by `pair`; `gfront` piece draws the wide sprite;
  they build/upgrade/die together. `gate_tiles()` picks the two tiles.
- Seasons (10 min default), hunger/firewood/cannibalism, research (VC 1/min, Palace 2 + 1/scholar),
  ruins + outposts, walls/towers/garrisons, market, teams: all in sim.gd, data in game.json/buildings.json.

## Commands you will use

```
G=/home/claude/godot/Godot_v4.3-stable_linux.x86_64      # Godot binary in this sandbox
cd /home/claude/bronze_dawn

# syntax check one script (a parse error makes Godot HANG instead of exiting - always check first)
timeout 60 $G --headless --path . --check-only --script scripts/sim.gd
#   ("Identifier not found: Net/Mods" from --check-only on game.gd etc. is normal: autoloads)

# run a test scene (most need a window -> xvfb)
timeout 300 xvfb-run -a -s "-screen 0 1600x900x24" $G --rendering-driver opengl3 --path . res://tests/qa.tscn

# two-machine sync test (run together)
(ROLE=host timeout 400 xvfb-run -a $G --rendering-driver opengl3 --path . res://tests/nettest.tscn > /tmp/nh.log 2>&1 &)
sleep 4; ROLE=client timeout 400 xvfb-run -a $G --rendering-driver opengl3 --path . res://tests/nettest.tscn > /tmp/nc.log 2>&1
grep -h checksum /tmp/nh.log /tmp/nc.log      # both lines must show the same checksum, desync false

# after changing or adding art/sounds: re-import
timeout 200 $G --headless --path . --import

# Windows build + the two zips Matt gets
timeout 300 $G --headless --path . --export-release "Windows Desktop" build/BronzeDawn.exe
rm -rf /home/claude/release/BronzeDawn && mkdir -p /home/claude/release/BronzeDawn
cp build/BronzeDawn.exe README.md /home/claude/release/BronzeDawn/ && cp -r mods /home/claude/release/BronzeDawn/
cd /home/claude/release && zip -qr /home/claude/BronzeDawn-Windows.zip BronzeDawn
cd /home/claude && zip -qr BronzeDawn.zip bronze_dawn -x 'bronze_dawn/.godot/*' 'bronze_dawn/build/*'
```

Commands longer than ~10 minutes (e.g. `long_match`) must be run in the background and polled.

## Tests (tests/*.tscn) - run the relevant ones after every change

| Test | Checks |
|---|---|
| `qa` | 628 data + mechanic checks (the big one) |
| `test` | two identical AI matches stay in sync: must print `DETERMINISM OK` |
| `nettest` (host+client) | real network lockstep sync |
| `net_qa` (host+client) | lobby sync, disconnects, mod mismatch |
| `bugfix_qa` | VC victory, scoreboard, idle "?", farmers keep field, rotation, fog, building HP bars |
| `wall_qa` | walls, 2-wide gates, towers, upgrades, breaking through |
| `team_qa`, `arms_qa`, `gather_qa`, `hunger_qa`, `market_qa`, `research_qa`, `ruin_qa`, `season_qa`, `settings_qa`, `ui_qa`, `combat`, `techcheck`, `mapgen`, `modcheck` | their feature |
| `stress`, `long_match`, `render_stress`, `perf` | performance (see below) |
| `*_shot` | screenshots to `/home/claude/art/` for checking visuals and sending to Matt |

Known harmless noise in test output: "ObjectDB instances leaked", "RID allocations leaked", ALSA/audio
driver errors, V-Sync warnings.

## Performance (Matt's requirement: 2,000+ NPCs, hundreds of buildings)

`long_match` (8 Hard AIs, Huge map, pop 500): ~2,500 units / 775 buildings at minute 40, ~29 ms per sim
tick (budget 100 ms). Keep it that way: no whole-map loops per unit per tick; use the grids; throttle
idle work to once a second; cache per type. Lobby "Population limit" 150/300/500/1000.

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
- `tools/gen_walls.py` (walls, gates incl. `gate_wide`, wooden tower), `gen_civs.py` (civ variants; it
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
research slowed (VC 1/min, Palace 2 + 1/scholar), costs 1-10 by rarity, "civilization points" renamed.

## Open ideas / loose ends

- No relay server exists: a host on CGNAT needs playit.gg or Tailscale (lobby explains it).
- Rotation mirrors the building picture (two facings), since each building has one drawn view.
- Farm bug was reproduced only for "another villager sent to the farm while the farmer is away";
  if Matt still sees farmers wander, ask for the exact situation.
- README "Ideas for next versions" section has more.
