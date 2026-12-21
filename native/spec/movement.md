# Spec: movement (scripts/sim/sim_move.gd -> native/bd_sim/src/movement.rs)

What a Rust port of sim_move.gd must reproduce exactly. The game is lockstep: every rule below decides
positions, which feed checksum() (x, y) and entity_hashes(). "Same" means bit-for-bit the same integers
in the same Dictionary fields, the same path searches made in the same order (the dead-end memory and
the shared-route table depend on the ORDER of searches), and the same Dictionary insertion order where
something later iterates it.

Path search itself stays on Godot's AStarGrid2D (`get_id_path`); the port calls it (Object.call or
a typed binding) and must pass the same (from, to, allow_partial) arguments, in the same order.

Hot spots at the population cap (per step, 5700X3D): unit:move 11.9 ms, the `_move_near`/`step_move` part
of unit:gather / unit:return / unit:build (most of 22.8 + 5.9 + 2.3 ms is walking), finding a way 0.6 ms.
`step_move` is the one per-unit-per-tick function worth porting first; `set_path` is called rarely
(dominated by AStarGrid2D time already in C++).

## Constants (sim_base.gd)
TPS 10, M 1000 (milli-tiles per tile), REACH 760, HUNT_RANGE 3500, SLAVE_SPEED 80, STUCK_SECONDS 15,
SHARE_MIN 30, SHARE_NEAR 6, SHARE_JOIN 10, ROAD_AT 40, ROAD_KEEP 12, ROAD_DECAY 120, ROAD_MAX 100,
DEAD_NEAR 24, DEAD_KEEP 100, PF_LOG_MAX 20000. Terrain value 3 = water.

## Arithmetic rules (GDScript semantics to copy)
- `int / int`: truncates toward zero (Rust `/` on i64: same). `%` on ints: sign of the dividend (Rust `%`:
  same). `posmod` not used here. Values are 64-bit (`i64`).
- `isqrt(v)` = `int(sqrt(float(v)))`: f64 sqrt then truncate (`(v as f64).sqrt() as i64`). Not an integer sqrt.
- `round(x)` = round half away from zero (Rust `f64::round`: same).
- Float expressions are f64 and evaluated left to right: `stat * cold_mul * wade * M / TPS` is
  `(((stat * cold) * wade) * 1000.0) / 10.0`. Do not reassociate (no `* 100.0`).
- `absi`, `maxi`, `mini`, `clampi(v, lo, hi)` = `v.clamp(lo, hi)` (lo <= hi always here).
- `idx(x, y) = y * N + x`; `inb(x, y) = 0 <= x < N and 0 <= y < N`; `tile_of(e) = (e.x / M, e.y / M)`.

## Entity fields
Unit (`k == "u"`) fields read: id, owner, type, x, y, path (Array of Vector2i), pi, goal (Vector2i), st,
tgt, timer, carry_n, drop, repath_at, spd, slave, cold, key, sk_x, sk_y, sk_t, detours.
Written: x, y, pi, path, goal, face (1 / -1), spd, key (stat cache, see below), repath_at, sk_x, sk_y,
sk_t (and erased), detours. Building `t.spots` (Dictionary unit id -> Vector2i) written by approach_tile.
Player fields read: techs (Array of String), cache (Dictionary key -> {stat -> float}), res.bricks,
pave_n (written), team, alive.
Game-wide state read/written: occ (PackedInt32Array, entity id per tile, 0 = none), terrain (Packed..,
3 = water), roads {tile index -> true}, paved {tile index -> owner slot}, wear {tile index -> int},
roads_ver, flood_mask (PackedByteArray or empty), disaster, _any_paths, tick, N, the AStarGrid2D grids,
_dead_ends, _opened, _routes, _routes_tick, _pf_* (see "routes ahead").

## step_move(e) -> bool  (per unit per tick: the hot one)
1. `path = e.path; pi = e.pi`. If `pi >= path.size()`: return true (nothing written).
2. `nxt = path[pi]`, `ni = idx(nxt)`. If `(occ[ni] != 0 or terrain[ni] == 3)` AND
   `not walkable_for(owner, nxt)` AND `pi < path.size() - 1`: call `set_path(e, e.goal)` and return
   `e.path.is_empty()` (after set_path). The occ/terrain test comes first so the grid is only asked
   about occupied/water tiles; order of the three tests does not change results, only cost.
   Note: the LAST tile of a path is never re-planned here even when blocked.
3. `ex, ey = e.x, e.y`; `tx = nxt.x * M + M/2` (=+500), `ty` likewise; `dx = tx - ex`, `dy = ty - ey`;
   `dist = isqrt(dx*dx + dy*dy)`.
4. Speed: `spd = e.get("spd", 0)`. Recomputed when `spd <= 0 or (tick + e.id) % TPS == 0`:
   - `wade = 1.0`; if flood_mask not empty and `flood_mask[idx(clampi(ex / M, 0, N-1), clampi(ey / M, 0, N-1))] != 0`:
     `wade = float(disaster_def().get("wade_speed", 1.0))`.
   - `spd = max(1, round(stat(e, "speed", 1) * cold_mul(e, "speed") * wade * M / TPS) as int)`.
   - if `e.get("slave", false)`: `spd = max(1, spd * SLAVE_SPEED / 100)` (int).
   - `e.spd = spd` (stored BEFORE the road bonus below).
   `stat(e, s, d)`: owner < 0 -> d; else key = e.key (cached; built as "unit:" + type and WRITTEN to
   e.key the first time — a new field, so a fresh unit gains "key" here if nothing earlier set it);
   `float(players[owner].cache.get(key, {}).get(s, d))`.
   `cold_mul(e, "speed")`: 1.0 unless e.cold; else `float(D.game.seasons.cold.speed or 1.0)` (each .get with {} default).
   `disaster_def()`: {} if disaster empty, else `D.game.disasters.list[str(disaster.season)]` (with {} defaults).
5. Facing: if `dx - dy != 0`: `e.face = 1 if dx - dy > 0 else -1` (written every tick it moves; unchanged when 0).
6. Roads (only if `roads` not empty): `ri = idx(clampi(ex / M, 0, N-1), clampi(ey / M, 0, N-1))` (the tile
   it stands on BEFORE moving). If `roads.has(ri) and _road_user(e)`:
   `spd = spd * 3 / 2` if `paved.has(ri) and _paver(e) and not is_enemy(owner, paved[ri])`, else `spd * 6 / 5`.
   (local only, not stored)
7. If `dist <= spd`: `e.x = tx; e.y = ty; e.pi = pi + 1`; if `_any_paths`: `_tread(e, nxt)`;
   return `pi + 1 >= path.size()`.
8. Else `e.x = ex + dx * spd / dist; e.y = ey + dy * spd / dist` (int, truncating; `dx*spd` first then `/dist`);
   return false.

`_road_user(e)`: k == "u" and owner >= 0 and players[owner].techs has `str(D.game.get("road_tech", "beaten_paths"))`
and "villager" in udef(e).tags. `_paver(e)`: players[owner].techs has `str(D.game.get("paved_tech", "paved_roads"))`.
`is_enemy(a, b)`: false if a<0 or b<0 or a==b or either >= players.size(); true if either player not alive;
else `team_a == 0 or team_a != team_b`.

### _tread(e, t)   (only when _any_paths)
Not a road user -> nothing. `i = idx(t)`. If terrain[i] == 3 or occ[i] != 0 -> nothing.
`w = min(ROAD_MAX, wear.get(i, 0) + 1); wear[i] = w` (new keys appended to `wear` in this order: _decay_roads
iterates `wear`). If `w >= ROAD_AT and not roads.has(i)`: `roads[i] = true; roads_ver += 1`.
`pl = players[owner]`; if `roads.has(i) and not paved.has(i) and _paver(e) and (pl.pave_n % 2 == 1 or pl.res.bricks > 0)`
(pave_n, bricks default 0): if `pave_n % 2 == 0`: `pl.res.bricks -= 1`; `pl.pave_n = pave_n + 1`;
`paved[i] = owner`; `roads_ver += 1`.

## _decay_roads()   (step_finish, when tick % (ROAD_DECAY*TPS) == 0 and wear not empty)
For each `i` in `wear` (insertion order): if `paved.has(i)`: if `occ[i] == 0` -> skip to next i (paved,
unbuilt: untouched); else `paved.erase(i); roads_ver += 1`. Then `w = wear[i]; w -= max(1, w / 8)`;
if `w <= 0` add i to `gone` else `wear[i] = w` (existing key: order kept). If `roads.has(i) and w < ROAD_KEEP`:
`roads.erase(i); roads_ver += 1`. After the loop erase every `gone` key from wear.
(Note a paved tile on built ground falls through to normal decay in the same iteration.)

## set_path(e, goal) -> bool   (`_set_path_in`; the profiler wrapper only adds timing)
1. `start = tile_of(e)`; `sl = e.owner`. If not walkable_for(sl, start): `start = nearest_free(start, 4, sl)`.
   If not walkable_for(sl, goal): `goal = nearest_free(goal, 8, sl)`. `e.goal = goal`.
2. `start == goal` -> `e.path = [goal]` (plain Array), `e.pi = 0`, return true.
3. `grid = grid_for(sl)`.
4. Dead-end memory refresh: if `_opened` not empty: for each grid g in `_dead_ends` (insertion order), for each
   goal dg in a COPY of its keys, if any o in `_opened` has `|o.x-dg.x| <= 24 and |o.y-dg.y| <= 24`: set
   `kn[dg][1] = -1000000`. Then `_opened.clear()`. (Order does not affect results; only values.)
5. `known = _dead_ends.get(grid, {})` (a NEW empty dict if missing — not stored yet). `p = []`; `near = null`.
   `rec = known.get(goal)`; if rec: `near = rec[0]`; if `tick - rec[1] > DEAD_KEEP`:
   if `grid.is_point_solid(goal) or grid.get_id_path(goal, start).is_empty()` (allow_partial FALSE, reversed
   direction): `rec[1] = tick`; else `known.erase(goal); near = null`.
6. If near != null: if `start == near`: `e.path = [start]; e.pi = 0`; return true.
   `p = grid.get_id_path(start, near, true)`; if empty or `p[-1] != near`: `p = []`.
7. If `_routes_tick != tick`: `_routes.clear(); _routes_tick = tick`.
8. If p empty and Chebyshev(start, goal) >= SHARE_MIN - SHARE_NEAR (24): `p = _shared_route(grid, start, goal)`.
9. If p empty: `p = grid.get_id_path(start, goal, true)` — or `_pf_find(grid, start, goal)` when `_pf_cache`
   is not empty (returns exactly the same route; see below). Then if p not empty and `p[-1] != goal`:
   store `_dead_ends[grid] = known` if known was empty (insert), `known[goal] = [p[-1], tick]`;
   elif `p.size() >= SHARE_MIN and _routes.size() < 12`: `_routes.append([grid, p])`.
   (Routes taken from step 6 or 8 are never added to _routes / dead ends.)
10. p empty -> `e.path = []`, return false. Else `e.path = p; e.pi = 1`; return true.

Every get_id_path call above, with its argument order and allow_partial flag, is part of the spec:
AStarGrid2D's partial-path result depends on the direction searched.

### _shared_route(grid, start, goal)
For each [g, q] in `_routes` in order, with g == grid: `a = q[0]`, `z = q[-1]`; skip unless
Chebyshev(a, start) <= 6 and Chebyshev(z, goal) <= 6. `head = grid.get_id_path(start, q[10], true)`;
skip if head empty, `head[-1] != q[10]`, or `head.size() > 30`. If `z == goal`: return `head + q[11..]`.
`m = q.size() - 11`; `tail = grid.get_id_path(q[m], goal, true)`; skip if empty, `tail[-1] != goal`,
or `tail.size() > 30`; return `head + q[11..m) + tail` (slice(11, m) excludes index m; tail starts with q[m]).
None -> [].

### Routes worked out ahead (_pf_ahead, _pf_work, _pf_predict, _pf_find, _pf_still)
A pure speed-up: `_pf_find` returns exactly `grid.get_id_path(start, goal, true)`. A port may keep this
whole block in GDScript (it is engine-bound: AStarGrid2D copies, WorkerThreadPool) or replace it with
anything that gives identical routes; it must keep `_pf_changed`/`_pf_log` fed from `_occupy` (space.md)
and keep `_pf_still`'s bound exactly (integers: c = 2929 + 1415 per diagonal step + 1000 per straight step;
a changed tile invalidates when `1000*(max(dx,dy)+max(ex,ey)) + 414*(min(dx,dy)+min(ex,ey)) <= c`).
`_pf_predict` must stay a read-only mirror of the callers' decision (a wrong guess costs time, not sync).
Cache keys: `(grid number << 50) | (start index << 25) | goal index`; grid numbers handed out in first-use order.

## _unstick(e)   (once a second per unit: (tick + id) % TPS == 0, from _update_unit)
path empty or pi >= size: erase "sk_t" if present; return.
If no sk_t or |x - sk_x| > M or |y - sk_y| > M: set sk_x = x, sk_y = y, sk_t = tick; return.
If `tick - sk_t < STUCK_SECONDS * TPS` return. Else `sk_t = tick`; `_detour(e)`.

## _detour(e)
`from = tile_of(e)`; `goal = e.get("goal", from)`; `d = goal - from`; `side = (-d.y, d.x)`, (1,0) if zero;
`n = max(|side.x|, |side.y|)`. tries, in order: for r in [4, 6, 3]: for sgn in ([1,-1] if `(id + tick / TPS) % 2 == 0`
else [-1,1]): `from + (side.x * r * sgn / n, side.y * r * sgn / n)` (left to right: `side.x*r*sgn` then `/n`, truncating).
`grid = grid_for(owner)`. For w in tries: skip if not inb or not walkable_for(owner, w).
`a = grid.get_id_path(from if walkable_for(owner, from) else nearest_free(from, 4, owner), w, false)`;
`b = grid.get_id_path(w, goal, true)`; skip if `a.size() < 2 or b.is_empty()`.
Else `e.path = a + b[1..]; e.pi = 1; e.detours = detours + 1`; return. None worked: `set_path(e, goal)`.

## approach_tile(e, t) -> Vector2i
t a unit: tile_of(t). Else `n = size_of(t)`; best = (-1,-1), best_d = 1 << 60.
`sieging = e.st == "attack" and t.k == "b"`. If sieging: create `t.spots = {}` if missing (a write to a
BUILDING); for uid in a COPY of spots' keys: `o = ents.get(uid)`; if o null or uid == e.id or o.st != "attack"
or `o.get("tgt", 0) != t.id`: erase; else `crowd[spots[uid]] += 1`.
Scan y in [ty-1, ty+n], x in [tx-1, tx+n] (y outer, x inner), skipping the footprint; skip tiles not
walkable_for(e.owner, c). `dd = (x*M+500-e.x)^2 + (y*M+500-e.y)^2`; if sieging `dd = isqrt(dd) + crowd[c] * 2 * M`.
Strictly `dd < best_d` wins (first found keeps ties). None: `nearest_free((t.tx, t.ty), 6)` (slot -1: the
shared grid!). If sieging: `t.spots[e.id] = best` (insertion order of spots matters for later crowd scans
only through counts — order-insensitive — but keep it anyway).

## _move_near(e, t)
If `(path empty or pi >= path.size()) and tick >= e.get("repath_at", 0)`: `set_path(e, approach_tile(e, t))`;
`e.repath_at = tick + TPS`. Then `step_move(e)` (result ignored).

## Callers (stay in their systems; they call these entry points)
step_move: sim.gd _update_unit "move" (result true -> st = idle), sim_combat (x3), sim_economy (x2), sim_seasons.
set_path: sim_buildings, sim_combat (x3), sim_commands, sim_economy, sim_seasons, and internally.
_move_near: sim_combat (x3), sim_economy (x4). _unstick: sim.gd. _decay_roads: sim.gd step_finish.
_pf_ahead: sim.gd step_units at i == 0.

## Porting notes
- The gain depends on the entity boundary: step_move on a GDScript Dictionary through FFI per unit is
  unlikely to beat GDScript (each field read is a Variant lookup either way). Port when entities live in
  Rust storage (r2_rust's design), or move whole loops (all "move" units of a step) across in one call.
- Paths are Array[Vector2i] from AStarGrid2D; `[goal]` / `head + ...` are plain Arrays. Nothing compares
  array types, but the copy for drawing (Sim.snapshot) and the drawing code read `path`/`pi`.
- Test: tests/perf/step_ref (22/22 vs /tmp/bd_lead/ref_master.txt) with native on and off, PATH_THREADS=1 and 4;
  tests/suite/path_qa; thread_qa in mc mode.
