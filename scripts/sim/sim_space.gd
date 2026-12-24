extends "res://scripts/sim/sim_map.gd"
## Who is where: tile occupancy, building footprints, spatial grids and area searches.


func area_free(tx: int, ty: int, n: int) -> bool:
	if _n_space is RefCounted: return _n_space.area_free(self, tx, ty, n)
	for y in range(ty, ty + n):
		for x in range(tx, tx + n):
			if not inb(x, y) or terrain[idx(x, y)] == 3 or occ[idx(x, y)] != 0:
				return false
	return true


func _occupy(tx: int, ty: int, n: int, id: int) -> void:
	for y in range(ty, ty + n):
		for x in range(tx, tx + n):
			occ[idx(x, y)] = id
			if _solid_log != null:
				_solid_log.append(idx(x, y))
			var pt := Vector2i(x, y)
			_set_solid(astar, pt, _tile_solid(x, y, id))
			for side in side_grids:
				_set_solid(side_grids[side], pt, _tile_solid(x, y, id, side))


## A tile of one route grid closes or opens, and everyone who keeps track of that is told.
func _set_solid(g: AStarGrid2D, pt: Vector2i, solid: bool) -> void:
	if g.is_point_solid(pt) == solid:
		return
	# (a tile opening up can make a walled-in place reachable: the dead ends remembered near it
	# are dropped, see set_path. A tile closing can't; a dead end whose nearest spot got built
	# on is found out in set_path)
	if not solid:
		_opened.append(pt)
	if not _pf_slots.is_empty():
		_pf_changed.append(pt)          # (routes worked out ahead on other cores: sim_move._pf_ahead)
		_pf_log.append([g, pt, solid])
	if _n_movement != null:
		_n_movement.solid_set(g, pt, solid)          # (its own copy of the solid tiles: native routes.rs)
	g.set_point_solid(pt, solid)


## Every piece of the bridge this piece belongs to (joined pieces of the same kind and owner) is done?
func _span_done(b: Dictionary) -> bool:
	var seen := {b["id"]: true}
	var todo := [b]
	while not todo.is_empty():
		var g: Dictionary = todo.pop_back()
		if not g["done"]:
			return false
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var t: Vector2i = Vector2i(g["tx"], g["ty"]) + o
			if inb(t.x, t.y):
				var n := ent(occ[idx(t.x, t.y)])
				if not n.is_empty() and n["k"] == "b" and n["type"] == b["type"] and n["owner"] == b["owner"] and not seen.has(n["id"]):
					seen[n["id"]] = true
					todo.append(n)
	return true


## A fish shoal on this tile (a bridge can go over it: the fish move off)?
func _fish_at(tx: int, ty: int) -> bool:
	var o: int = occ[idx(tx, ty)]
	return o != 0 and ents.has(o) and ents[o]["k"] == "r" and D["resources"].get(ents[o]["type"], {}).get("water", false)


## Can't be walked through? Water and anything standing on a tile block it, except: a finished
## bridge (anyone crosses a plain one; a gated one only its own side, while its gates are open), and
## a gate of the side whose path grid this is (`side`; null = the shared grid), unless it's been closed.
func _tile_solid(x: int, y: int, id: int, side = null) -> bool:
	if id != 0:
		var e: Dictionary = ents.get(id, {})
		if not e.is_empty() and e["k"] == "b":
			var d: Dictionary = bdef(e)
			if d.get("bridge", false):
				if not e["done"]:
					return true          # (a bridge going up is still water underneath)
				if not d.get("gate", false):
					return false
				if e.get("locked", false) or side == null:
					return true
				return side_of(e["owner"]) != side
			if not e["done"] or d.get("walkable", false):
				# a site going up can be walked through and so can a field (farm), finished or not
				return terrain[idx(x, y)] == 3
			if d.get("gate", false) and side != null and e["owner"] >= 0 and side_of(e["owner"]) == side \
					and not e.get("locked", false) and terrain[idx(x, y)] != 3:
				return false
		return true
	return terrain[idx(x, y)] == 3


## An open route grid with this one's size and rules. (Reads only, as _copy_grid: several cores may call it at once.)
func _open_grid(grid: AStarGrid2D) -> AStarGrid2D:
	var g := AStarGrid2D.new()
	g.region = grid.region
	g.cell_size = grid.cell_size
	g.diagonal_mode = grid.diagonal_mode
	g.default_compute_heuristic = grid.default_compute_heuristic
	g.default_estimate_heuristic = grid.default_estimate_heuristic
	g.update()
	return g


## A route grid like this one, solid tiles and all.
func _copy_grid(grid: AStarGrid2D) -> AStarGrid2D:
	var g := _open_grid(grid)
	for y in N:
		for x in N:
			if grid.is_point_solid(Vector2i(x, y)):
				g.set_point_solid(Vector2i(x, y), true)
	return g


func _new_side_grid(side) -> void:
	var g := _open_grid(astar)
	for y in N:
		for x in N:
			if astar.is_point_solid(Vector2i(x, y)):
				g.set_point_solid(Vector2i(x, y), _tile_solid(x, y, occ[idx(x, y)], side))
	side_grids[side] = g


func grid_for(slot: int) -> AStarGrid2D:
	if slot < 0 or side_grids.is_empty():
		return astar
	return side_grids.get(side_of(slot), astar)


## Can a unit of this player stand on / walk through this tile? (their own side's gates are open)
func walkable_for(slot: int, t: Vector2i) -> bool:
	return inb(t.x, t.y) and not grid_for(slot).is_point_solid(t)


func walkable(t: Vector2i) -> bool:
	return inb(t.x, t.y) and not astar.is_point_solid(t)


func nearest_free(from: Vector2i, max_r := 20, slot := -1) -> Vector2i:
	if _n_space != null: return _n_space.nearest_free(self, from, max_r, slot)
	if walkable_for(slot, from):
		return from
	for r in range(1, max_r + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t := Vector2i(from.x + dx, from.y + dy)
				if walkable_for(slot, t):
					return t
	return from


## Can this unit construct this building type? (unit "builds" list, building "built_by" tags)
func can_unit_build(u: Dictionary, type: String) -> bool:
	var ud: Dictionary = udef(u)
	if not ud.get("can_build", false):
		return false
	if ud.has("builds") and not type in ud["builds"]:
		return false
	var bd: Dictionary = D["buildings"].get(type, {})
	if bd.has("built_by"):
		for tag in bd["built_by"]:
			if tag in ud.get("tags", []):
				return true
		return false
	return true


func stat_add(slot: int, key: String, n := 1) -> void:
	if slot < 0 or slot >= players.size():
		return
	var st: Dictionary = players[slot]["stats"]
	st[key] = int(st.get(key, 0)) + n


func stat_res(slot: int, key: String, r: String, n: int) -> void:
	if slot < 0 or slot >= players.size() or n <= 0:
		return
	var d: Dictionary = players[slot]["stats"][key]
	d[r] = int(d.get(r, 0)) + n


func has_capital(slot: int) -> bool:
	for id in buildings_of(slot):
		if bdef(ents[id]).get("is_capital", false):
			return true
	return false


## Cost to place a building now (a building marked first_free costs nothing until you own one).
func build_cost(slot: int, type: String) -> Dictionary:
	var bd: Dictionary = D["buildings"].get(type, {})
	if bd.get("first_free", false) and bd.get("is_capital", false) and not has_capital(slot):
		return {}
	return _scaled(bd.get("cost", {}), pstat(slot, "building:" + type, "cost_mul", 1.0))


## What training `type` costs this player (for the Elite version once upgraded), after upgrades that make
## units cheaper.
func unit_cost(slot: int, type: String) -> Dictionary:
	type = unit_for(slot, type)
	return _scaled(D["units"].get(type, {}).get("cost", {}), pstat(slot, "unit:" + type, "cost_mul", 1.0))


func _scaled(cost: Dictionary, mul: float) -> Dictionary:
	if is_equal_approx(mul, 1.0):
		return cost
	var out := {}
	for r in cost:
		out[r] = int(round(int(cost[r]) * mul))
	return out


func can_place(slot: int, type: String, tx: int, ty: int) -> bool:
	if not D["buildings"].has(type):
		return false
	var d: Dictionary = D["buildings"][type]
	if not has_reqs(slot, d.get("requires", [])):
		return false
	if d.has("limit") and slot >= 0 and count_of(slot, type) >= int(d["limit"]):
		return false
	# bridges: on open water, one piece at a time
	if d.get("bridge", false):
		return inb(tx, ty) and tx > 0 and ty > 0 and tx < N - 1 and ty < N - 1 \
			and terrain[idx(tx, ty)] == 3 and (occ[idx(tx, ty)] == 0 or _fish_at(tx, ty))
	# gates are two tiles wide: both have to be free ground or your own wall
	if int(d.get("span", 1)) > 1:
		return gate_tiles(slot, type, tx, ty).size() == 2 or gate_tiles(slot, type, tx, ty, 1).size() == 2
	# gates and towers can go onto a piece of your own wall (it's replaced)
	if d.get("on_wall", false) and int(d.get("size", 1)) == 1 and not wall_piece_at(slot, tx, ty).is_empty():
		return true
	var n := int(d.get("size", 1))
	if not area_free(tx, ty, n) or (d.get("needs_ruin", false) and ruin_for_outpost(tx, ty).is_empty()):
		return false
	# (walls may run right past animals: a gap in one would be no wall)
	return d.get("wall", false) or d.get("line", false) or not animal_near(tx, ty, n)


## A live animal on these n x n tiles or right beside them? It would stand half on whatever is built there.
func animal_near(tx: int, ty: int, n: int) -> bool:
	for y in range(ty - 1, ty + n + 1):
		for x in range(tx - 1, tx + n + 1):
			if not inb(x, y):
				continue
			var id: int = occ[idx(x, y)]
			if id == 0:
				continue
			var e: Dictionary = ent(id)
			if e.is_empty():
				continue
			var k: String = e["k"]
			if k == "r" and e.get("alive", false):
				return true
	return false


## Research this building writes per minute (finished buildings only).
func research_rate(b: Dictionary) -> float:
	var k: String = b["k"]      # (declared types only: see stat() in sim_base.gd)
	if k != "b":
		return 0.0
	var done: bool = b["done"]
	if not done:
		return 0.0
	var d: Dictionary = bdef(b)
	var inside: Array = b.get("garrison", [])
	return float(d.get("research_per_min", 0.0)) + float(d.get("research_per_worker", 0.0)) * inside.size()


## Research a player writes per minute, all buildings together.
func research_per_min(slot: int) -> float:
	var t := 0.0
	for id in buildings_of(slot):
		t += research_rate(ents[id])
	return t


## How many of this building a player has (finished or going up).
func count_of(slot: int, type: String) -> int:
	return buildings_of(slot).filter(func(id): return ents[id]["type"] == type).size()


## The two tiles a gate placed at (tx, ty) would take, in order (or [] if it doesn't fit). On a wall it
## runs along the wall (into the next piece, or the one before); on open ground across x, or along y
## when turned (rot 1).
func gate_tiles(slot: int, type: String, tx: int, ty: int, rot := 0) -> Array:
	var on_wall := not wall_piece_at(slot, tx, ty).is_empty()
	var free_here := area_free(tx, ty, 1)
	if not on_wall and not free_here:
		return []
	var ax := Vector2i(1, 0)
	if on_wall:
		# the way the wall runs here
		var along_y: bool = not wall_at_any(slot, tx + 1, ty) and not wall_at_any(slot, tx - 1, ty) \
			and (wall_at_any(slot, tx, ty + 1) or wall_at_any(slot, tx, ty - 1))
		if along_y:
			ax = Vector2i(0, 1)
	elif rot == 1:
		ax = Vector2i(0, 1)
	for dir in [1, -1]:
		var o: Vector2i = Vector2i(tx, ty) + ax * dir
		var fits := (not wall_piece_at(slot, o.x, o.y).is_empty()) if on_wall else area_free(o.x, o.y, 1)
		if fits:
			return [Vector2i(tx, ty), o] if dir == 1 else [o, Vector2i(tx, ty)]
	return []


## Any wall-type building of this player's (wall, gate or tower) on this tile?
func wall_at_any(slot: int, tx: int, ty: int) -> bool:
	if not inb(tx, ty):
		return false
	var w := ent(occ[idx(tx, ty)])
	if w.is_empty():
		return false
	var k: String = w["k"]
	var o: int = w["owner"]
	return k == "b" and o == slot and bdef(w).get("wall", false)


## A plain wall piece (not a gate or tower) of this player's on this tile, or {}.
func wall_piece_at(slot: int, tx: int, ty: int) -> Dictionary:
	if not inb(tx, ty):
		return {}
	var w := ent(occ[idx(tx, ty)])
	if w.is_empty():
		return {}
	var k: String = w["k"]
	var o: int = w["owner"]
	if k == "b" and o == slot and bdef(w).get("line", false):
		return w
	return {}


func enemy_mask(slot: int) -> int:
	var m = _emask.get(slot)
	if m == null:
		m = 0
		for p in players:
			if is_enemy(slot, p["slot"]):
				m |= 1 << (p["slot"] + 1)
		_emask[slot] = m
	return m


func _build_grid() -> void:
	if _n_space != null: return _n_space.build_grid(self)
	# the cell lists are emptied and refilled rather than thrown away and made again
	# (cells nobody has stood in for a while are dropped now and then, so the table doesn't grow)
	if tick % 300 == 0:
		_grid.clear()
	else:
		for k in _grid:
			(_grid[k] as Array).clear()
	_gmask.clear()
	_moved.clear()
	_grid_tick = tick
	var old_claims := claims
	claims = {}
	mil_count.clear()
	attackers.clear()
	var cm := CELL * M
	for id in active:
		var e: Dictionary = ents[id]
		if e["k"] != "u":
			continue
		var m = e.get("mil")
		if m == null:
			m = is_military(e)
			e["mil"] = m
		var o: int = e["owner"]
		var st: String = e["st"]
		if m:
			mil_count[o] = mil_count.get(o, 0) + 1
			if st == "attack":
				var at = e["tgt"]
				attackers[at] = int(attackers.get(at, 0)) + 1
		# who is working which farm (in the order they got there: see below). Only buildings (fields)
		# are ever asked about, so trees, bushes and mines aren't recorded (that was most of the cost).
		if st == "gather" or st == "return" or st == "craft":
			var tid = e["tgt"]
			var tg = ents.get(tid)
			if tg != null and tg["k"] == "b":
				var cl = claims.get(tid)
				if cl == null:
					claims[tid] = [id]
				else:
					cl.append(id)
		var key := Vector2i(e["x"] / cm, e["y"] / cm)
		var cell = _grid.get(key)
		if cell == null:
			_grid[key] = [id]
		else:
			cell.append(id)
		_gmask[key] = _gmask.get(key, 0) | (1 << (o + 1))
	# whoever already had a place at a field keeps it (a farmer off at the drop-off isn't bumped
	# by a villager sent there meanwhile): earlier claimants first, newcomers after them
	for tgt in claims:
		var now: Array = claims[tgt]
		var before: Array = old_claims.get(tgt, [])
		if now.size() < 2 or before.is_empty():
			continue
		var keep := before.filter(func(i): return i in now)
		if keep.size() == now.size() and keep == now:
			continue
		for i in now:
			if not i in keep:
				keep.append(i)
		claims[tgt] = keep


## Units (by id) within r milli-tiles (square) of a point, from the grid.
func units_near(c: Vector2i, r: int) -> Array:
	if _n_space != null: return _n_space.units_near(self, c, r)
	var out := []
	var cell := CELL * M
	for gy in range((c.y - r) / cell, (c.y + r) / cell + 1):
		for gx in range((c.x - r) / cell, (c.x + r) / cell + 1):
			for id in _grid.get(Vector2i(gx, gy), []):
				var u = ents.get(id)
				if u != null and absi(u["x"] - c.x) < r and absi(u["y"] - c.y) < r:
					out.append(id)
	return out
