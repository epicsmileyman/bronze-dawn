# spawn.rs — port spec for scripts/sim/sim_spawn.gd (578 lines)

Creating/removing entities, the ownership and spatial indexes, cached drop-off/field/nearest-resource
answers, completion effects, population. Owner: r2_engine. Line numbers: v1.36 (cf7faa4).

## Rules that apply to all three specs (spawn, seasons, commands)
- **Integers:** GDScript `int` is i64. `/` and `%` truncate toward zero (= Rust `/`, `%`). Never use
  `div_euclid` except where the script uses `floori(float(a) / b)` (seasons: `_trees_near`, `_locust_tick`).
- **isqrt(v)** is `int(sqrt(float(v)))` (`(v as f64).sqrt() as i64`), NOT an integer square root.
- **Floats exist** (the "integers only" rule is about positions): `stat()`/`pstat()` return f64 from
  the player's stat cache; JSON numbers in `D` are f64. `round()` = half away from zero (`f64::round`),
  `int(x)` truncates, `ceil` = `f64::ceil`. Float sums must be added in the script's order
  (`_eat`: per_min accumulates in `active` order).
- **Vector2i is 32-bit** per component; `length_squared()` is i64. Values here stay far below 2^31.
- **Dictionary = insertion-ordered map.** Iteration is insertion order; `erase` keeps the others' order;
  re-adding an erased key puts it last. Use `IndexMap` + `shift_remove` wherever a dictionary is iterated.
- **Array.erase(v)** removes the FIRST equal element only. `has("k")` is not `get("k", false)`:
  a key present with value false still "has" (see `slave`, `cold`, `ax`, `pair`).
- **rand(n):** `rng_state = (rng_state * 1103515245 + 12345) & 0x7fffffff; (rng_state >> 8) % max(n, 1)`.
  Every call below is listed; the number and order of calls must be the same.
- **Checksum** (sim.gd:553) reads per entity: id, owner, slave, x|tx, y|ty, hp, amount, alive,
  garrison.size(), claim, cold; players' res (insertion order of keys!), tech_points, civ, techs; prices;
  disaster start/x/y/burning.size(); roads/wear/paved. Everything else only matters through these.
- **Events** (`emit_event(slot, text)`) are not in the checksum but are shown to players: same text,
  same order. Texts are listed in each spec.
- sort_custom comparators here are total orders (ties by id), so any correct sort gives the same list.

## State owned (read/written here)
`ents` (id -> entity), `order` (all ids, creation order), `active` (ids of units+buildings, creation order),
`next_id`, `_owned_a`/`_owned_n`, `_bgrid` (cell -> building ids), `_rgrid` (rtype -> cell -> ids),
`_owned_b` (slot -> building ids, creation order), `_bver`, `_rver`, `_drop_cache`, `_near_cache`,
`_field_cache`, `_grid`/`_gmask` (appended by spawn_unit), `_moved`, `splash_fx`, `loot_fx`, players'
`pop`/`pop_cap`/`res`/`stats`.

## Functions
### _add(e) (5)
id = next_id++; ents[id] = e; order.push(id). If k != "r": active.push(id); _own_add(e); if k == "u": _moved.push(id).

### owned_active / _own_add / _own_remove (27-70)
Lazy per-owner id lists (ascending id). `_owned_n == -1` = not built: add/remove do nothing. Rebuilt when
`_owned_n != active.len()`. `_own_add`: push if empty or last < id, else insert at bsearch(id) (lower bound).
`_own_remove`: lower bound; removes only on exact match; returns whether it was listed. Key = owner AT CALL TIME
(callers changing owner call remove before, add after). Pure cache: a Rust port may keep it or derive it, but
`owned_active(slot)` must return ids in `active` order.

### _cell_of(e) (73) — `center_milli(e) / (CELL*M)` per component (CELL = 8, M = 1000). Uses `ax/ay` if present.

### _index_add / _index_remove (78-110)
Building: append id to `_bgrid[cell]` and `_owned_b[owner]`; `_bver += 1`. Remove: `erase` from both
(cell computed from the CURRENT center), `_bver += 1` (even if absent).
Resource: `_rver[rtype] += 1` on add only (not on remove); append/erase in `_rgrid[rtype][cell]`.
Empty cell lists are kept (never deleted) — `_start_fire` filters them by size.
Units: nothing.

### nearest_resource(from, rtype, max_tiles, pred) (118-150)
cx,cy = from / 8000 (trunc). best_d starts at `(max_tiles*M)^2 + 1`. max_r = max_tiles / 8 + 1.
Rings r = 0..=max_r; before each ring: if found and `(r-1)*8000 > isqrt(best_d)` stop.
Ring cells: gy from cy-r to cy+r; on edge rows (or r == 0) every gx from cx-r to cx+r; other rows only
gx = cx-r and cx+r. Within a cell: list order. Skip missing entities and those failing `pred`.
Distance: dx = tx*M + 500 - from.x (tile centre of the node's FIRST tile, not center_milli; ignores ax),
d = dx²+dy². Take if `d < best_d` or (`d == best_d` and id < best.id). Returns the entity or none.
`pred` is a GDScript Callable (economy's gatherers pass one): the port needs a Rust closure equivalent
for each caller, evaluated in the same order (it can have no side effects, but must see the same state).

### dropoffs_for(slot, rtype) (155) / fields_of(slot) (173)
Cached per (rtype, slot) / slot with `_bver`. Fresh value: over `buildings_of(slot)` (creation order):
dropoffs = done and rtype in bdef.dropoff; fields = bdef has "resource" (done or not). Pure caches.

### resource_near_dropoff(slot, rtype, from, max_tiles) (189-230)
For each drop-off d in dropoffs_for order: cached entry `near[d.id] = [rv, max_tiles, tid, home, cx, cy, had_ax, d.type]`
valid while rv == _rver[rtype], same max_tiles, and (tid == 0 or ents has tid). Refresh: nt =
nearest_resource(center_milli(d), rtype, max_tiles) (no pred); home = `_dist_pt(dc, nt)` (economy), c = center_milli(nt).
tid == 0: skip. If `kept.had_ax or t has "ax" or d.type != kept.type`: home and c measured afresh (not stored).
walk = isqrt((cx-from.x)² + (cy-from.y)²); score = home*4 + walk; best if `score < best` or equal and tid < best_id.
NOTE the cache is observable only through its results being identical to a fresh search EXCEPT one case:
a resource that appeared/moved bumps `_rver`, but a node whose `amount` changed does not; the fresh search has
no amount test either, so results are equal. A port may drop the cache if it reproduces fresh results; simplest
is to port the cache as is.

### spawn_unit(slot, type, tx, ty) (233)
Fields set, in this order of meaning: k "u", type, owner, x = tx*M+500, y = ty*M+500, st "idle", tgt 0, path [],
pi 0, goal (tx,ty), cd 0, timer 0, carry_t "", carry_n 0, face 1, act_tick -100, heal_acc 0, waiting false, bq [].
`_add`, then hp = max_hp(e) (= round(stat(e,"hp",1)); stat caches `e.key`; owner < 0 -> 1).
If `_grid` is not empty: cell = (x/8000, y/8000); append id to `_grid[cell]`; `_gmask[cell] |= 1 << (slot+1)`.
No rand. No pop change (callers do it).

### spawn_building(slot, type, tx, ty, done) (251)
1. bridge: if inb and `_fish_at(tx,ty)`: kill(ents[occ[idx]]) first. Then requires inb, terrain == 3, occ == 0 else return none.
   not bridge: requires `area_free(tx,ty,size)` else none.
2. Fields: k "b", type, owner, tx, ty, done, prog 0, queue [], qprog 0, rally (-1,-1), cd 0, amount 0;
   if def has "resource": soil = soil_of_area(tx,ty,n).
3. `_add`, `_index_add`. If def.gate and slot >= 0 and no side grid for side_of(slot): `_new_side_grid`.
4. def.needs_ruin: rn = ruin_for_outpost(tx,ty); if found: rn.site = id; e.ruin = rn.id.
5. `_occupy(tx,ty,n,id)`, `_nudge_units(tx,ty,n)`.
6. done: hp = max_hp, `_on_complete(e, false)`; else hp = 1.

### spawn_resource(type, tx, ty) (284)
k "r", owner -1, rtype = def.type or "wood", amount = int(round(int(def.amount or 100) * amount_mul)) (f64 mul),
hp = int(def.hp or 1), var = **rand(sprites.len() or 1)** (one rand call, always), alive = def.huntable or false.
`_add`, `_index_add`, `_occupy(tx,ty,size,id)`.

### _nudge_units(tx,ty,n) (295)
Every unit in `active` order (garrisoned ones too — they keep x,y) whose tile is inside the square:
f = nearest_free(tile) (defaults max_r 20, slot -1); x,y = f centre; path = []; `_moved.push(id)` — even if f == tile.

### _drown_on(b) (311)
lost = units in `active` order, not garrisoned, tile == (b.tx,b.ty), st != "drown". For each: splash_fx push,
st "drown", drown_at tick, path [], tgt 0, bq [], prev {}; per[owner] += 1 for owner >= 0 (insertion order = first
drowned of each owner). Events in that order: n > 1 "%d of your people fell in the river when a bridge went down."
else "One of your people fell in the river when a bridge went down." Then trim splash_fx to 30 (pop_front).

### kill(e) (335) — exact order
1. return if id not in ents. 2. ents.erase. 3. mate = ents.get(e.pair or 0); if mate: erase "pair" on both.
4. order.erase(id). 5. if k != "r": active.erase(id); _own_remove(e). 6. _index_remove(e).
7. if k != "u": `_occupy(tx,ty,size_of(e),0)`; if building && def.bridge && done: `_drown_on(e)`.
8. building with non-empty garrison: `eject(e)` (combat).
9. rn = ent(e.ruin or 0); if found: rn.site = 0; if rn.claim == owner and owner >= 0: rn.claim = -1,
   recompute(owner), event "Your Outpost fell: you lost the %s (%s)." [ruin name, ruin.bonus].
10. building, done, owner >= 0: `_update_pop()`. 11. if mate: kill(mate) (recursion; mate has no pair now).
Note: `e` stays usable by the caller after kill (callers read fields of dead entities: `_die_inside`, `_count_death`).
A Rust port must keep the removed entity's data alive until the caller is done (return it / tombstone).

### _spawn_gate(slot, type, tiles, done) (372)
For each of the 2 tiles: w = wall_piece_at(slot,x,y); kill if found. g0 = spawn_building(tiles[0]), g1 = spawn_building(tiles[1]).
g0.pair = g1.id; g1.pair = g0.id; g1.gfront = true; gaxis = 0 if tiles differ in x else 1 (both). Returns g0.
Hazard kept from the script: if either spawn returns none the script errors (`g1["id"]` on {}); `gate_tiles` is
meant to guarantee both fit. Port: debug_assert, and mirror "no gate" behaviour only if the base design says how errors map.
Also with done = true the first half's `_on_complete` runs before `pair` is set (so the mate branch there is not taken).

### _plunder(b) (391)
by = b.killer or -1. Return unless by >= 0, owner >= 0, by != owner, done, is_enemy(by, owner). drop = def.dropoff ([] -> return).
share = f64 game.plunder.share (1.0). For r in drop (def order): stock = owner.res[r] or 0; n = dropoffs_for(owner, r).len()
(b is already removed from `_owned_b` or not depending on the caller: keep the call site's order — see combat spec);
skip if stock <= 0 or n <= 0; amt = int(stock as f64 * share / n as f64) (float math, trunc); skip if <= 0;
owner.res[r] = stock - amt; taker.res[r] += amt (creates the key if absent -> changes res key ORDER, which the
checksum walks); got[r] = amt. If got empty return. taker.stats.plundered[r] += got[r]. txt = "%d %s" joined ", "
in got order. Events: by: "You plundered their %s: %s!"; owner: "The enemy carried off %s from your %s."
loot_fx push {x,y = center_milli(b), tick, text "+txt", slot by, lost "-txt", from owner}; if len > 20 pop_front (once).

### _count_death(t) (430)
unit: stat_add(owner,"units_lost"); if killer >= 0 and != owner: stat_add(killer, is_military ? "troops_killed" : "villagers_killed").
building with owner >= 0: "buildings_lost"; killer: "buildings_destroyed". (stat_add with owner -1 for units: as space.gd does.)

### _on_complete(b, announce = true) (442)
1. done = true; _bver += 1. 2. `_occupy(tx,ty,n,id)`; if not bridge and not walkable: `_push_out(b)`.
3. mate = ents.get(pair); if mate and not mate.done: mate.prog = b.prog; `_on_complete(mate, false)`.
4. announce: stat_add(owner,"buildings_built"). 5. hp = max_hp(b).
6. rn = ent(b.ruin); if found and owner >= 0: rn.claim = owner; recompute(owner); event
   "Your Outpost claimed the %s: %s." 7. def has resource: amount = int(round(stat(b,"resource_amount",0))).
8. `_update_pop_cap(owner)`. 9. announce && bridge: if `_span_done(b)`: "%s finished: it can be crossed now.";
   else if announce: "%s finished." (name = def.name or type).
10. def.is_capital and owner >= 0: for units in `active` order with owner == b.owner, st "build", tgt == b.id,
   "leader" in tags, bq empty: st = "retire", path = [], event "Your Leader has settled into the %s."

### _push_out(b) (488)
Candidate set (ordered, deduplicated, first occurrence wins): for gy in range(A(ty), (ty+n+3)/8 + 1), gx likewise
with A(v) = (v-3)/8 - (1 if v < 3 else 0) [truncating division; this is the script's floor for v-3 >= -3],
ids of `_grid[(gx,gy)]` in list order; then every id of `_moved` in order.
For each: skip missing, non-unit, garrisoned; skip unless x in [tx*M, (tx+n)*M) and y likewise;
to = nearest_free(tile, 12, owner); if to != tile: x,y = centre of to; path = []; `_moved.push(id)`
(`_moved` grows while being iterated? No: iteration is over the `near` set built before; safe).

### _update_pop_cap(slot) (522)
slot >= 0: cap = sum over buildings_of(slot), existing and done, of int(stat(e,"pop_provided",0)); pop_cap = min(cap, max_pop).

### _update_pop() (533)
For `active` order, owner >= 0: unit: `has("slave")` -> +1 else + int(stat(e,"pop",1)) (memo per owner+type: same value
within one call). done building: cap += int(stat(e,"pop_provided",0)) (memo); for each garrisoned unit dict u:
pop += int(stat(u,"pop",1)). Write p.pop, p.pop_cap = min(cap, max_pop) for every player (indexed by p.slot).
Note stat() writes `e.key` on first use (a cache field; not in the checksum).

## Calls out (other owners)
space: area_free, _occupy, nearest_free, _fish_at, _new_side_grid, _span_done, wall_piece_at, stat_add;
base: stat, max_hp, size_of, center_milli, tile_of, bdef/udef, recompute, emit_event, is_military, rand, ent;
map: soil_of_area, ruin_for_outpost; economy: _dist_pt; combat: eject; sim.gd: is_enemy, side_of.

## Test checklist
step_ref 22/22 native on/off, PATH_THREADS 1 and 4; tests/suite: construction_qa, demolish_qa, bridge_qa,
gate tests, combat_qa (plunder), food_qa (pop); a unit test comparing nearest_resource/resource_near_dropoff
against the script on random maps (ring walk and tie-breaks).
