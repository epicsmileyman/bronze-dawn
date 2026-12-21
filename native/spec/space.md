# Spec: space (scripts/sim/sim_space.gd -> native/bd_sim/src/space.rs)

Who is where: tile occupancy and the path grids kept in step with it, the who-is-where grid of units
(`_grid`, rebuilt every 4th tick), area queries, and a few rule helpers that live in this file.
Arithmetic rules as in movement.md (i64, truncating `/`, `%` sign of dividend, isqrt = f64 sqrt truncated).

Hot spot at the population cap: `grid` (_build_grid) 2.7 ms a step on average = 9.9 ms a call (every 4th
tick, 8,000 units). Everything else here is cheap or rare; port _build_grid and units_near first.

## Constants
M 1000, CELL 8 (cell = 8 tiles = 8000 milli-tiles), terrain 3 = water.

## State
occ: PackedInt32Array (N*N) entity id per tile (0 none). terrain: per tile. astar: AStarGrid2D (the shared
grid), side_grids: {side -> AStarGrid2D} (one per team/side, insertion order = creation order),
_solid_log: Array of tile indices or null (multi-core: tiles the copy for drawing must re-solidify),
_opened: Array[Vector2i] (tiles that became walkable; set_path drops dead ends near them), _grid_ver,
_pf_slots/_pf_changed/_pf_log (routes ahead, movement.md), _grid {Vector2i cell -> Array[id]},
_gmask {Vector2i cell -> int bitmask of (1 << (owner+1))}, _moved (Array, cleared here), _grid_tick,
claims {building id -> Array[unit id]}, mil_count {owner -> int}, attackers {target id -> int}, _emask.

## _occupy(tx, ty, n, id)   (place/remove a footprint; id 0 = clear)
For y in [ty, ty+n) outer, x in [tx, tx+n) inner:
1. `occ[idx] = id`; if _solid_log != null append idx.
2. `pt = (x, y)`; `solid = _tile_solid(x, y, id)` (side null). If `not solid and astar.is_point_solid(pt)`:
   `_grid_ver += 1; _opened.append(pt)`. If `_pf_slots` not empty and `astar.is_point_solid(pt) != solid`:
   `_pf_changed.append(pt); _pf_log.append([astar, pt, solid])`. Then `astar.set_point_solid(pt, solid)`.
3. For each side in side_grids (insertion order): `solid = _tile_solid(x, y, id, side)`; same three steps on
   that grid (append to _opened/_pf_* in this order: shared grid first, then sides in order).
Order of _opened / _pf_log entries matters only for speed (logs replayed in order), but keep it.

## _tile_solid(x, y, id, side = null) -> bool
If id == 0: `terrain[idx] == 3`. If id != 0: `e = ents.get(id, {})`; e non-empty and e.k == "b": the
building rules below; otherwise (a resource, a unit, or an id no longer in ents) -> true.
Building rules, `d = D.buildings[e.type]`:
- d.bridge: not done -> true; not d.gate -> false; `e.locked or side == null` -> true; else `side_of(owner) != side`.
- `not e.done or d.walkable`: `terrain[idx] == 3` (sites and fields are walkable on land).
- d.gate and side != null and owner >= 0 and side_of(owner) == side and not e.locked and terrain != 3: false.
- else true.
`side_of(slot)`: team > 0 ? team : -1 - slot.

## _span_done(b)   (bridge: are all joined pieces of the same type and owner done?)
DFS with an explicit stack (`pop_back`), neighbours in order (1,0), (-1,0), (0,1), (0,-1); seen set by id.
Any piece not done -> false. Returns a bool only, so traversal order does not matter for results.

## _fish_at(tx, ty): occ id != 0, exists, k == "r", D.resources[type].water.

## _new_side_grid(side)
New AStarGrid2D with astar's region, cell_size, diagonal_mode, both heuristics; update(); for y, x (y outer):
if `astar.is_point_solid` then `set_point_solid(pt, _tile_solid(x, y, occ, side))` (tiles open on the
shared grid stay open on the side grid). `side_grids[side] = g`. Called from sim_spawn when a player is set up.

## grid_for(slot): slot < 0 or no side grids -> astar; else side_grids.get(side_of(slot), astar).
## walkable_for(slot, t) = inb and not grid_for(slot).is_point_solid(t); walkable(t) uses astar.

## nearest_free(from, max_r = 20, slot = -1) -> Vector2i
Walkable `from` -> from. Rings r = 1..max_r; within a ring dy in [-r, r] outer, dx in [-r, r] inner, only
cells with max(|dx|,|dy|) == r; first walkable wins (slot >= 0: walkable_for(slot); else walkable).
Nothing found -> from. (Scan order IS the tie-break: keep it.)

## area_free(tx, ty, n): every tile of the n*n square in bounds, not water, occ == 0 (y outer, x inner).

## _build_grid()   (step_begin: when tick % 4 == 1 or _grid is empty)
1. If tick % 300 == 0: `_grid.clear()` (keys dropped); else clear each cell's Array in place (keys and
   their order kept — this preserves _grid's key order across rebuilds, which the drawing and
   _find_enemy-style scans may iterate; cell lookups are by key so order matters only to iterators).
2. `_gmask.clear(); _moved.clear(); _grid_tick = tick; old_claims = claims; claims = {}; mil_count.clear(); attackers.clear()`.
3. For id in `active` (order!), e = ents[id], only k == "u":
   - `m = e.mil` cached; if absent `m = is_military(e)` (k == "u" and "civilian" not in udef.tags) and WRITE e.mil.
   - if m: `mil_count[owner] += 1` (dict, default 0); if st == "attack": `attackers[e.tgt] += 1`.
   - if st in ("gather", "return", "craft"): `tg = ents.get(e.tgt)`; if tg and tg.k == "b": append id to
     `claims[tgt]` (created as [id]).
   - `key = (e.x / 8000, e.y / 8000)` (truncating; x, y >= 0 in practice); append id to `_grid[key]`
     (new key: [id]); `_gmask[key] |= 1 << (owner + 1)` (owner -1 for gaia -> bit 0).
4. Claims order: for each tgt in claims (insertion order): now = claims[tgt]; before = old_claims.get(tgt, []);
   skip if now.size() < 2 or before empty. `keep = [i in before if i in now]` (before's order);
   if keep == now (same size and elementwise) skip; else append the ids of `now` not in keep, in now's order;
   `claims[tgt] = keep`. (A villager who claimed earlier keeps its place in the line.)
Outputs read elsewhere: _grid (sim_spawn, sim_seasons, game drawing/input/vision on the copy for drawing),
_gmask (enemy searches, with enemy_mask), claims (sim_economy, hud, input, checks), mil_count, attackers.
sim_spawn also appends a new unit to _grid/_gmask between rebuilds, and to _moved.

## units_near(c, r) -> Array[id]   (c in milli-tiles, r in milli-tiles; used by ai.gd)
Cells gy in [(c.y - r) / 8000, (c.y + r) / 8000] outer, gx likewise inner (truncating division — for
c - r < 0 this truncates toward zero, e.g. -500/8000 = 0, NOT floor; keep that). For each id in the cell's
list (order), `u = ents.get(id)`; include if u and `|u.x - c.x| < r and |u.y - c.y| < r` (strict).

## enemy_mask(slot): cached in _emask; OR of `1 << (p.slot + 1)` over players p with is_enemy(slot, p.slot).
(_emask cleared by sim.gd when teams/alive change.)

## Rule helpers in this file (cheap; port only if the system needing them moves)
can_unit_build, stat_add, stat_res, has_capital, build_cost, unit_cost, _scaled (float `round(int * mul)`,
skipped when is_equal_approx(mul, 1.0) — returns the SAME dict, not a copy), can_place, research_rate,
research_per_min (float sums: order of buildings_of matters for float rounding), count_of, gate_tiles,
wall_at_any, wall_piece_at. These read the game data (D) and players heavily; they belong with
buildings/commands and are not hot.

## Porting notes
- AStarGrid2D stays in Godot (movement.md). _occupy's cost is the engine calls; porting it gains little.
- _build_grid is a pure function of (active order, units' x, y, owner, st, tgt, mil, type tags, target kinds,
  old claims, tick % 300). With entity storage in Rust it becomes one pass over packed arrays; the result
  dictionaries (_grid, _gmask, claims...) must still be visible to GDScript readers (drawing reads `_grid`
  of the copy for drawing; Sim.snapshot copies them) or those readers must move to an accessor.
- Test as in movement.md; plus tests/suite path_qa, thread_qa (mc), and any farm/claims test (farm_qa).
