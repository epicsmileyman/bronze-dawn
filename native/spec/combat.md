# Port spec: scripts/sim/sim_combat.gd -> native/bd_sim/src/combat.rs

Checklist for a port that must give bit-identical games (step_ref 22/22, native on/off, PATH_THREADS 1/4).
GDScript `int` = i64, `float` = f64. Line numbers are v1.36 (cf7faa4).

## Shared primitives (from sim_base.gd / sim_space.gd / sim.gd; the port needs exact copies or calls)
- `M = 1000` milli-tiles per tile, `TPS = 10`, `CELL = 8` (wide grid cell, tiles), `REACH = 760`.
- Constants: `SPREAD = 1300`, `ARMS_RADIUS = 14`, `AGGRO_RADIUS = 40`, `GUARD_RADIUS = 8`, `GUARD_LEASH = 13`,
  `FINE_DRIFT = 350`.
- `isqrt(v) = int(sqrt(float(v)))`: f64 sqrt then truncation toward 0 (`(v as f64).sqrt() as i64`). NOT an integer
  sqrt: keep the f64 route (identical for v < 2^52, but do not "improve" it).
- Integer `/` truncates toward zero (GDScript and Rust agree); `%` likewise (sign of the dividend). `(tick + id) % N`
  is always >= 0 here. Negative coordinates divided by cell size (`gx * cs` etc.) only arise in loop bounds.
- `round()` on f64 = half away from zero = Rust `f64::round`. `int(x)` on f64 = truncation (`as i64`).
- `tile_of(e) = (x / M, y / M)`.
- `center_milli(e)`: unit -> (x, y); has "ax" (charging animal) -> (ax, ay); else n = size_of(e):
  (tx*M + n*M/2, ty*M + n*M/2) (integer: n*M/2 exact since M even).
- `size_of`: building -> bdef.size (default 1); resource -> D.resources[type].size (default 1); unit -> 1.
- `dist_to(e, t)`: t unit or has "ax": isqrt of squared distance from (e.x, e.y) to center_milli(t); else nearest
  point of t's square [tx*M, (tx+n)*M] (clamped, inclusive) to (e.x, e.y), isqrt.
- `stat(e, s, dflt)`: f64; owner < 0 -> dflt; else players[owner].cache[key_of(e)][s] (default dflt), where
  key_of = "unit:"+type / "building:"+type (cached in e["key"]; `_retype_unit` erases it, `upgrade_to` resets it).
- `max_hp(e) = int(round(stat(e, "hp", 1)))`. `tags_of`: unit -> udef.tags (default []), building -> ["building"],
  else []. `is_military(e)`: unit and "civilian" not in tags.
- `enemy_mask(slot)`: bit (p.slot + 1) set for every player p with is_enemy(slot, p.slot); cached in `_emask`
  (cache invalidation is the owner of sim_base's job). Bit 0 is never used (owner -1 = nature).
- `is_enemy(a, b)`: false if a<0, b<0, a==b, a>=players.size(), b>=players.size(); true if either player not
  alive; else ta = players[a].team: `ta == 0 or ta != players[b].team`.
- Wide grid (filled by sim_space._build_grid once per step, not part of this port): `_grid[Vector2i(x/(CELL*M),
  y/(CELL*M))]` = unit ids in `active` order; `_gmask[key]` = OR of (1 << (owner+1)); `attackers[tgt]` = count of
  military units with st == "attack" on tgt; `_grid_tick` = tick when filled. `_bgrid[cell]` = building ids (kept
  up to date by spawn/kill; order = insertion order, the port must read it as is).

## _find_enemy(e, radius, units_first, spread=false) -> entity or {}
Profiling wrapper only adds time to prof key "  looking for enemies" (keep the key if profiling is ported).
Algorithm (_find_enemy_in), all integers:
1. c = center_milli(e); cs = CELL*M = 8000; `reach = ceili(float(radius + 2*M) / cs)` (f64 division then ceil);
   cx = ex / cs, cy = ey / cs (truncating; ex, ey >= 0 on the map).
2. em = enemy_mask(owner) if owner >= 0 else 0; em == 0 -> return {}.
3. far = radius + 2000. blds = (e.k == "u") — buildings are searched only for units (towers hit units only).
4. my_tgt = e.tgt if spread and e.st == "attack" else 0.
5. Rings r = 0..reach inclusive. Before ring r: if a unit was found (best_id != 0) and (r-1)*cs > best_d: stop.
   Ring cells in order: gy from cy-r to cy+r ascending; skip the row if `ey - (gy*cs + cs) > far or gy*cs - ey > far`;
   gx from cx-r to cx+r ascending, only cells on the ring's edge (|gy-cy| == r or |gx-cx| == r); skip if
   `ex - (gx*cs + cs) > far or gx*cs - ex > far`.
6. Units in the cell: only if `_gmask.get(key, 0) & em != 0`. For id in _grid[key] (in order):
   skip if ent missing, or `(em >> (owner+1)) & 1 == 0`, or hp <= 0, or st == "drown".
   dx = t.x - ex, dy = t.y - ey; skip if |dx| > radius or |dy| > radius; d = isqrt(dx²+dy²); skip if d > radius.
   If spread: on = attackers.get(id, 0) - (1 if my_tgt == id else 0); if on > 0: d += on * SPREAD.
   Take if best_id == 0 or d < best_d or (d == best_d and id < best_id). (best_d starts radius+1 but the first
   unit is always taken via best_id == 0 even after the spread penalty.)
7. Buildings in the cell (only if blds): for id in _bgrid[key]: skip missing, not is_enemy(e.owner, t.owner),
   hp <= 0; tc = center_milli(t); skip if |tc.x-ex| > far or |tc.y-ey| > far; d = isqrt(...) (NOT capped at
   radius: a building up to `far` away can be returned); take if d < best_bd or (d == best_bd and best_b set and
   t.id < best_b.id). best_bd starts radius+1. A building can sit in the list of more than one cell? (no: one
   cell per building, by its tile; but the same building is never double-counted anyway as ties keep the first).
8. Return best unit if found or not units_first, else best building ({} if none). With units_first false and no
   unit, returns {} even if a building was found.
Note the ring early-out compares against best_d INCLUDING the spread penalty.

## _close_enemy_unit(e, radius) (only caller: _step_back with radius 1500)
- em as above; 0 -> {}.
- Fine cells rebuilt lazily when `_fine_tick != _grid_tick`: _fine_tick = _grid_tick; _fine_at = tick; clear;
  for key in _grid (Dictionary insertion order): around = OR of _gmask over the 3x3 cells around key; skip unless
  more than one bit set (`around & (around-1) != 0`); for id in _grid[key]: fk = (y/M)*4096 + x/M;
  _fine[fk].append(id). (Order inside a fine cell = grid-key order then grid-list order; ties use lower id anyway,
  so only membership matters for results.) _fine/_fine_tick/_fine_at are NOT in snapshots (SNAP_SKIP).
- If _fine empty -> {}.
- far = radius + (tick - _fine_at + 1) * FINE_DRIFT. gy from max(0, ey-far)/M to (ey+far)/M inclusive, gx likewise
  over x; cell = _fine[gy*4096 + gx]. For each id: skip missing; dx/dy box test against radius; skip not enemy bit,
  hp <= 0, st == "drown"; d = isqrt; skip d > radius; best by (d, id) as in _find_enemy (no spread).

## _deal_damage(a, t)
1. a.slave -> return.
2. atk = stat(a, "attack", 0) (f64). bonus = 0.0 f64; if a is a unit: bd = udef(a).bonus (default {}); for tag in
   tags_of(t) (array order): bonus += float(bd.get(tag, 0)). Summation order matters for f64: keep it.
3. dmg = max(1, int(round(atk + bonus - stat(t, "armor", 0)))) — evaluate as ((atk + bonus) - armor) in f64.
4. Slaver capture: if slavery_on and a unit and t unit and float(udef(a).captures (default 0.0)) > 0.0 and
   "villager" in tags_of(t) and t.owner >= 0 and a.owner != t.owner and players[a.owner].pop <
   players[a.owner].pop_cap and `t.hp - dmg <= int(max_hp(t) * float(udef(a).captures))` (int * f64 -> f64,
   truncated): t.hp = max(1, t.hp - dmg); _enslave(t, a.owner); a.st = "idle"; a.tgt = 0; a.path = []; return.
5. t.hp -= dmg; t.hurt = tick; t.killer = a.owner.
6. rng = stat(a, "range", 1); if rng > 2.0: shots.append([center_milli(a), center_milli(t), tick]) (drawing only,
   but it is sim state that gets snapshotted; keep it).
7. If t.hp <= 0: dying[t.id] = true if absent (Dictionary insertion order = death order: kill order at end of step);
   return.
8. Fight back: if t unit and is_military(t) and a unit: busy_on_building = t.st == "attack" and ent(t.tgt).k == "b";
   if t.st in [idle, gather, return, build] or busy_on_building: t.st = "attack"; t.tgt = a.id; t.path = [].
   (Applies to units only; e.g. a garrisoned archer `a` is a unit, so a soldier hit by it turns on the archer id.)

## _enslave(t, slot)
was = t.owner; listed = _own_remove(t) (sim_spawn owned lists); t.owner = slot; if listed: _own_add(t);
t.slave = true; st "idle"; path []; tgt 0; bq []; prev {}; carry_n 0; erase keys job, bjob, awol, kiting, gpt,
stance, sk_t. Events: emit_event(slot, "Your slaver captured a villager."), then emit_event(was, "A slaver carried
off one of your villagers!") — that order. (Note: does not touch "key"/"mil": cache keys are by type, unchanged.)

## _back_to_work(e)
p = e.prev; e.prev = {}; e.path = []; e.st = str(p.st or "idle"); e.tgt = int(p.tgt or 0); e.bq = p.bq or [];
if st in [attack, move, garrison] -> "idle"; if st == "gather" and not _is_gatherable(e, ent(tgt)) (economy):
if not _retarget(e, _job_t(e, "wood")) (economy) -> st = "idle".

## _do_attack(e) — called from _update_unit when st == "attack" (after cd decrement, awol, heal/regen/unstick)
1. t = ent(e.tgt). Target invalid if empty, not is_enemy(e.owner, t.owner), t.k == "r", or t.hp <= 0:
   e.path = [];
   a. if e.prev non-empty (called to arms): nxt = _find_enemy(e, ARMS_RADIUS*M, true); none -> _back_to_work(e);
      else e.tgt = nxt.id. return.
   b. after = ent(e.after or 0); e.after = 0 (always written); if after valid (non-empty, enemy, not "r", hp > 0):
      e.tgt = after.id; return.
   c. next = _next_target(e); none -> st "idle", _back_to_post(e); else e.tgt = next.id. return.
2. Guard leash: if e.stance == "guard" and has gpt and t is a unit: tt0 = tile_of(t); if Chebyshev(tt0, gpt) >
   GUARD_LEASH: other = _next_target(e); if none or other.id == t.id: st idle + _back_to_post; else tgt = other.id.
   return.
3. full = int(stat(e, "range", 1) * M) (f64 multiply then truncate); rng = full; if t unit: rng = max(rng, 900);
   elif full <= 2*M: rng = min(rng, REACH). d = dist_to(e, t).
4. If d > rng and t building and d <= full and path finished (path empty or pi >= path.size()) and tile_of(e) ==
   e.goal (default (-9,-9)) and e.repath_at (default 0) > tick: rng = full.
5. walking = t building and full <= 2*M and path not finished.
6. If e.kiting (default 0) > tick and path not finished: step_move(e) (movement); return.
7. If full > 2*M and t unit and e.cd > 0 and tick >= e.kite_at (default 0): if _step_back(e, t, full): return.
8. If d <= rng and not walking: e.path = []; tc = center_milli(t); side = (tc.x - e.x) - (tc.y - e.y); if |side| >
   200: e.face = sign. If e.cd <= 0: _deal_damage(e, t); e.cd = max(1, int(round(stat(e, "attack_cooldown", 1.5)
   * TPS))); e.act_tick = tick.
9. Else:
   - t unit: if full <= 2*M and tick - e.act_tick(default 0) > 4*TPS and (tick + id) % TPS == 0 and
     attackers.get(t.id, 0) > 2: alt = _find_enemy(e, 6*M, true, true); if alt non-empty and alt.id != t.id and
     alt is a unit: tgt = alt.id; path = []; act_tick = tick; return.
     tt = tile_of(t); every = 24 if d > 15*M else 8; if path finished or ((tick + id) % every == 0 and tt !=
     e.chase_t (default (-9,-9))): set_path(e, tt) (movement/path); e.chase_t = tt. Then step_move(e).
   - t building: _move_near(e, t) (movement).
   - Then: stuck = path finished and (tick + id) % 5 == 0; if stuck and not (t building with bdef.wall): w =
     _wall_in_way(e); if w non-empty and w.id != t.id: e.after = t.id; e.tgt = w.id; e.path = [].
   (Path state read here is AFTER step_move/_move_near ran.)

## _next_target(e)
stance "aggressive": f = _find_enemy(e, AGGRO_RADIUS*M, true, true); return f if f.k == "u" else {}.
stance "guard" with gpt: f = _find_enemy(e, (GUARD_RADIUS+4)*M, true, true); none -> {}; ft = tile_of(f) if unit
else (f.tx, f.ty); return f if Chebyshev(ft, gpt) <= GUARD_RADIUS else {}.
else: _find_enemy(e, max(int(stat(e, "range", 1) * M) + 5*M, 7*M), true, true) (buildings possible).

## _back_to_post(e)
Only stance "guard" with gpt: if Chebyshev(tile_of(e), gpt) > 1: st "move"; tgt 0; set_path(e, gpt).

## _step_back(e, t, full) -> bool
close = _close_enemy_unit(e, 1500); none or stat(close, "range", 1) > 2.0 -> false.
c = center_milli(close); ax = e.x - c.x; ay = e.y - c.y; sx = 0 if |ax|*2 < |ay| else signi(ax); sy = 0 if |ay|*2
< |ax| else signi(ay); both 0 -> sx = 1. here = tile_of(e); tc = center_milli(t).
dirs8 = [(1,0),(1,1),(0,1),(-1,1),(-1,0),(-1,-1),(0,-1),(1,-1)]; k0 = index of (sx,sy) (always found).
For turn in [0, 1, 7]: dv = dirs8[(k0+turn)%8]; to = here + 2*dv; need walkable_for(owner, to) and
walkable_for(owner, here+dv) (space); dx = to.x*M + M/2 - tc.x, dy likewise; skip if isqrt > full;
e.kite_at = tick + 3*TPS; e.kiting = tick + 2*TPS; set_path(e, to); step_move(e); return true. Else false.

## Garrisons
- can_garrison(slot, b): b non-empty, building, owner == slot, done, bdef.garrison (int, default 0) > 0 and
  b.garrison(size, default []) < it.
- unit_fits(b, u): u unit, u.owner == b.owner, tag = str(bdef.garrison_tag or "") == "" or tag in udef(u).tags.
  (Also used by game_input.gd on the drawing side: keep a GDScript version.)
- _do_garrison(e): t = ent(tgt); if not can_garrison or not unit_fits: st idle, path [], return. If dist_to(e, t) >
  REACH: _move_near(e, t); return. Else: ents.erase(id); order.erase(id); active.erase(id) (Array.erase = first
  match, O(n)); _own_remove(e); c = center_milli(t); e.x, e.y = c; st "inside"; quiet_gone[id] = true; path [];
  cd 0; t.garrison (created if missing) .append(e) — the unit's own Dictionary object lives on inside the tower.
  (Safe while stepping: step_units walks `_step_ids = active.duplicate()`; an id gone from ents is skipped there.
- _do_retire(e): t = ent(tgt or 0); invalid (empty, not building, owner differs, not done) -> idle, path [], return;
  dist_to > REACH -> _move_near; else erase from ents/order/active, _own_remove, quiet_gone[id] = true,
  _update_pop().
- _die_inside(u): first building (in `active` order) whose garrison has u (by reference/equality of Dictionary)
  -> garrison.erase(u). Called by sim_seasons.
- eject(b, who=0): out = garrison members with who == 0 or u.id == who (in order); for each: g.erase(u); n =
  size_of(b); spot = nearest_free((tx+n, ty+n), 8, u.owner) (space); u.x = spot.x*M + M/2, u.y likewise; st idle;
  tgt 0; path []; ents[id] = u (re-inserted at the END of ents' insertion order); order.insert(order.bsearch(id),
  id); active likewise; _own_add(u); _moved.append(id). Callers: sim.gd (VC with no food?), sim_seasons, commands,
  sim_spawn.kill (tower falls).

## _wall_in_way(e)
at = tile_of(e); best by strict d < bd (first found wins ties) over dy -2..2 (outer), dx -2..2 (inner): tile in
bounds and occ[idx] != 0; w = ent(occ); must be building, is_enemy(e.owner, w.owner), bdef.wall truthy; d =
dist_to(e, w).

## Fields read / written (unit/building Dictionaries)
Read: k, id, owner, x, y, tx, ty, ax, ay, type, hp, st, tgt, cd, path, pi, goal, repath_at, kiting, kite_at,
act_tick, chase_t, stance, gpt, prev, after, slave, garrison, done, key. Written: hp, hurt, killer, st, tgt, path,
face, cd, act_tick, after, chase_t, kite_at, kiting, prev, bq, carry_n, owner, slave (+ erased keys in _enslave),
x, y, garrison. Sim tables: dying, shots, attackers (read), _grid/_gmask/_bgrid (read), _fine*, ents, order, active,
quiet_gone, _moved, events, players[].pop/pop_cap (read).
Calls out to other systems: step_move, set_path, _move_near (movement); walkable_for, nearest_free, occ (space);
_is_gatherable, _retarget, _job_t (economy); _own_remove/_own_add, _update_pop (spawn); emit_event.
