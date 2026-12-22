extends "res://scripts/sim/sim_spawn.gd"
## Paths and moving along them.


const DEAD_NEAR := 24      # tiles
const DEAD_KEEP := 100     # steps (10 seconds)
func set_path(e: Dictionary, goal: Vector2i) -> bool:
	if not profiling:
		return _set_path_in(e, goal)
	var t0 := Time.get_ticks_usec()
	var ok := _set_path_in(e, goal)
	_prof("  finding a way", t0)
	return ok


func _set_path_in(e: Dictionary, goal: Vector2i) -> bool:
	if _n_movement != null: return _n_movement.set_path_in(self, e, goal)
	var start := tile_of(e)
	var sl: int = e["owner"]
	if not walkable_for(sl, start):
		start = nearest_free(start, 4, sl)
	if not walkable_for(sl, goal):
		goal = nearest_free(goal, 8, sl)
	e["goal"] = goal
	if start == goal:
		e["path"] = [goal]
		e["pi"] = 0
		return true
	var grid := grid_for(sl)
	# Places found to be out of reach are remembered (with the nearest spot that could be reached), so
	# the next one to ask doesn't search the whole map for a way again: that search is the slowest
	# single thing a step can hold (16 ms on a huge map). A remembered dead end is dropped when a tile
	# opens up within DEAD_NEAR tiles of it (a tree felled, a wall down, a gate opened) or DEAD_KEEP
	# steps have passed, it is checked again, cheaply (below), and dropped if there is a way now.
	if not _opened.is_empty():
		for g in _dead_ends:
			var kn: Dictionary = _dead_ends[g]
			for dg in kn.keys():
				for o in _opened:
					if absi(o.x - dg.x) <= DEAD_NEAR and absi(o.y - dg.y) <= DEAD_NEAR:
						kn[dg][1] = -1000000          # (to be looked at again when next asked for)
						break
		_opened.clear()
	var known: Dictionary = _dead_ends.get(grid, {})
	var p: Array = []
	var near = null
	var rec = known.get(goal)
	if rec != null:
		near = rec[0]
		if tick - int(rec[1]) > DEAD_KEEP:
			# Still out of reach? Asked from the far end: a search from the walled-in place towards us
			# has only that place to look through before it gives up, where a search from here would
			# look through the whole map first.
			if grid.is_point_solid(goal) or grid.get_id_path(goal, start).is_empty():
				rec[1] = tick
			else:
				known.erase(goal)
				near = null
	if near != null:
		# this place couldn't be reached last time: go straight to the nearest spot that could
		if start == near:
			e["path"] = [start]
			e["pi"] = 0
			return true
		p = grid.get_id_path(start, near, true)
		if p.is_empty() or p[-1] != near:
			p = []          # (not from here either: this unit is somewhere else altogether; search afresh)
	if _routes_tick != tick:
		_routes.clear()
		_routes_tick = tick
	if p.is_empty() and maxi(absi(start.x - goal.x), absi(start.y - goal.y)) >= SHARE_MIN - SHARE_NEAR:
		p = _shared_route(grid, start, goal)
	if p.is_empty():
		# (a route worked out ahead on another core this step, if it still stands: see _pf_ahead)
		p = grid.get_id_path(start, goal, true) if _pf_cache.is_empty() else _pf_find(grid, start, goal)
		if not p.is_empty() and p[-1] != goal:
			if known.is_empty():
				_dead_ends[grid] = known
			known[goal] = [p[-1], tick]
		elif p.size() >= SHARE_MIN and _routes.size() < 12:
			_routes.append([grid, p])
	if p.is_empty():
		e["path"] = []
		return false
	e["path"] = p
	e["pi"] = 1
	return true


# ---- routes worked out ahead, on several cores
# Finding a way is most of a step with thousands of villagers, and a search only reads the map. So at
# the start of a step the villagers known to be about to ask for a route (_pf_want: they changed job or
# target last step) are shared out between the cores of the PC: each core works out, for its villagers,
# the very search set_path is about to ask for (the same start, the same goal) on a route grid of its
# own (a copy of the game's: a search writes its working notes into its grid, so two cores can't share
# one). The answers wait in _pf_cache; set_path, called in the usual order as each unit takes its turn,
# takes its answer from there instead of searching, when the search it would make is exactly the one
# made ahead. Nothing else is done ahead: every decision is still made in order, on one core, so the
# game is the same whatever the number of cores (tests/suite/path_qa). An answer is only used if the
# map hasn't changed since in a place that search could have looked at (_pf_still).
## How many cores search ahead: none, unless asked for. With routes found in Rust (native routes.rs) all of a
## step's take 0.4 ms at the population cap, less than sharing them out costs; and in GDScript the same script on
## several cores at once can crash the game the first time through (see _copy_ents in sim.gd).
## PATH_THREADS in the environment says otherwise (tests).
func _pf_k() -> int:
	if path_threads > 0:
		return path_threads
	if _pf_auto < 0:
		_pf_auto = 1
		if OS.get_environment("PATH_THREADS") != "":
			_pf_auto = maxi(1, int(OS.get_environment("PATH_THREADS")))
	return _pf_auto


## Everything worked out ahead is dropped, and the cores' own grids with it (the map changed wholesale).
func _pf_drop() -> void:
	_pf_cache.clear()
	_pf_changed.clear()
	_pf_log.clear()
	_pf_epoch += 1
	_pf_full = true
	if _n_movement != null:
		_n_movement.solid_drop()


## Start of a step: the routes about to be asked for, worked out on several cores (see above).
func _pf_ahead(ids: Array) -> void:
	if not _pf_cache.is_empty():
		_pf_cache.clear()
	if not _pf_changed.is_empty():
		_pf_changed.clear()
	var k := _pf_k()
	_pf_on = k > 1
	if k <= 1:
		if not _pf_want.is_empty():
			_pf_want.clear()
		return
	var cands := _pf_want
	_pf_want = []
	if _pf_full:
		_pf_full = false
		cands = []
		for id in ids:
			var e = ents.get(id)
			if e != null and e["k"] == "u" and e["st"] != "idle" and e["st"] != "move" and e["pi"] >= e["path"].size():
				cands.append(e)
	var n := cands.size()
	if n < 4:
		return
	if _pf_log.size() > PF_LOG_MAX:
		_pf_log.clear()
		_pf_epoch += 1
	while _pf_slots.size() < k:
		_pf_slots.append({"epoch": -1, "at": 0, "grids": {}})
	k = mini(k, (n + 3) / 4)
	_pf_cands = cands
	_pf_out = []
	_pf_out.resize(n)
	_pf_next = 0
	# (small lots of 4, taken by whichever core is free: fast and slow cores each do what they can)
	if _pf_first < 40:                # (the first times on this core alone: see _copy_ents in sim.gd)
		_pf_first += 1
		for w in k:
			_pf_work(w)
	else:
		var group := WorkerThreadPool.add_group_task(_pf_work, k, k, true, "routes ahead")
		WorkerThreadPool.wait_for_group_task_completion(group)
	for r in _pf_out:
		if r != null:
			_pf_cache[_pf_key(r[0], r[1], r[2])] = r
			pf_made += 1
	_pf_cands = []
	_pf_out = []


static var _pf_first := 0


## One core's share of the batch. Reads the game, writes only its own slot and its own places in _pf_out.
func _pf_work(wi: int) -> void:
	var slot: Dictionary = _pf_slots[wi]
	if slot["epoch"] != _pf_epoch:
		slot["epoch"] = _pf_epoch
		slot["grids"] = {}
	var grids: Dictionary = slot["grids"]
	# its own grids follow the tiles that changed since it last worked
	if not grids.is_empty():
		for i in range(int(slot["at"]), _pf_log.size()):
			var ch: Array = _pf_log[i]
			var own = grids.get(ch[0])
			if own != null:
				own.set_point_solid(ch[1], ch[2])
	slot["at"] = _pf_log.size()
	var cands := _pf_cands
	var out := _pf_out
	var n := cands.size()
	while true:
		_pf_mx.lock()
		var i := _pf_next
		_pf_next = i + 4
		_pf_mx.unlock()
		if i >= n:
			break
		for j in range(i, mini(i + 4, n)):
			var rq := _pf_predict(cands[j])
			if rq.is_empty():
				continue
			var grid := grid_for(rq[0])
			var start: Vector2i = rq[1]
			var goal: Vector2i = rq[2]
			var known = _dead_ends.get(grid)
			if known != null and known.has(goal):
				continue          # (a place known to be out of reach: set_path doesn't search for those)
			if _n_movement != null:
				# (native routes.rs: many cores can search one grid at once, no copies needed)
				out[j] = [grid, start, goal, _n_movement.find(grid, start, goal, true)]
				continue
			var own = grids.get(grid)
			if own == null:
				own = _pf_copy_grid(grid)
				grids[grid] = own
			out[j] = [grid, start, goal, own.get_id_path(start, goal, true)]


func _pf_copy_grid(grid: AStarGrid2D) -> AStarGrid2D:
	var g := AStarGrid2D.new()
	g["region"] = grid.region
	g["cell_size"] = grid.cell_size
	g["diagonal_mode"] = grid.diagonal_mode
	g["default_compute_heuristic"] = grid.default_compute_heuristic
	g["default_estimate_heuristic"] = grid.default_estimate_heuristic
	g.update()
	for y in N:
		for x in N:
			if grid.is_point_solid(Vector2i(x, y)):
				g.set_point_solid(Vector2i(x, y), true)
	return g


## The search set_path will make for unit e when its turn comes this step, as far as can be told now:
## [owner, start, goal], or [] if it isn't about to ask for one. Only reads (it runs on several cores at
## once); follows _do_gather, _do_return, _do_build, _do_craft -> _move_near -> _set_path_in. A wrong
## guess costs a search nobody uses, never a different game: set_path only takes an answer made for
## exactly the grid, start and goal it has itself.
func _pf_predict(e: Dictionary) -> Array:
	if not ents.has(e["id"]) or e["k"] != "u":
		return []
	var path: Array = e["path"]
	if not (path.is_empty() or e["pi"] >= path.size()) or tick < int(e.get("repath_at", 0)):
		return []
	var t = null
	var reach := REACH
	match e["st"]:
		"gather":
			t = ents.get(e["tgt"])
			if t == null:
				return []
			if t["k"] == "r" and t.get("alive", false):
				reach = HUNT_RANGE
			elif e["timer"] > 0 and path.is_empty():
				return []          # (at work)
		"return":
			if e["carry_n"] <= 0 or (tick + e["id"]) % 20 == 0:
				return []
			t = ents.get(e.get("drop", 0))
			if t == null or not t["done"]:
				return []
		"build", "craft":
			t = ents.get(e["tgt"])
			if t == null or t["k"] != "b":
				return []
		_:
			return []
	if dist_to(e, t) <= reach:
		return []
	var sl: int = e["owner"]
	var start := tile_of(e)
	if not walkable_for(sl, start):
		start = nearest_free(start, 4, sl)
	var goal := approach_tile(e, t)
	if not walkable_for(sl, goal):
		goal = nearest_free(goal, 8, sl)
	if start == goal:
		return []
	return [sl, start, goal]


func _pf_key(grid: AStarGrid2D, a: Vector2i, b: Vector2i) -> int:
	var gi = _pf_gids.get(grid)
	if gi == null:
		gi = _pf_gids.size()
		_pf_gids[grid] = gi
	return (int(gi) << 50) | ((a.y * N + a.x) << 25) | (b.y * N + b.x)


## The way from start to goal on this grid: the one worked out ahead if there is one and it still
## stands, or searched for now. Either way exactly what grid.get_id_path(start, goal, true) gives.
func _pf_find(grid: AStarGrid2D, start: Vector2i, goal: Vector2i) -> Array:
	var key := _pf_key(grid, start, goal)
	var r = _pf_cache.get(key)
	if r != null:
		_pf_cache.erase(key)
		if _pf_changed.is_empty() or _pf_still(r[3], start, goal):
			pf_hits += 1
			return r[3]
	return grid.get_id_path(start, goal, true)


## Would a search from start to goal still find route p, tiles having changed (_pf_changed) since it was
## made? Yes if none of them is a tile that search could have looked at. A search that reached its goal
## only looks at tiles next to those it took up, and it only takes up tiles from which the straight-line
## (octile) way to the start plus that to the goal is no longer than the route found. So a changed tile
## whose own such sum is more than the route's length plus two diagonal steps (next to, both ways) was
## never looked at, and the search would run exactly as it did. (In thousandths of a tile, rounded to
## the careful side, with a tenth of a tile to spare for the search's own rounding.) A route that
## didn't reach its goal looked everywhere it could: any change and it is searched again.
func _pf_still(p: Array, start: Vector2i, goal: Vector2i) -> bool:
	if p.is_empty() or p[-1] != goal:
		return false
	var c := 2829 + 100
	var a: Vector2i = p[0]
	for i in range(1, p.size()):
		var b: Vector2i = p[i]
		c += 1415 if (a.x != b.x and a.y != b.y) else 1000
		a = b
	for t in _pf_changed:
		var dx := absi(t.x - start.x)
		var dy := absi(t.y - start.y)
		var ex := absi(t.x - goal.x)
		var ey := absi(t.y - goal.y)
		if 1000 * (maxi(dx, dy) + maxi(ex, ey)) + 414 * (mini(dx, dy) + mini(ex, ey)) <= c:
			return false
	return true


## A route for this unit made from one of this tick's long routes (see _routes): a short way onto it, its
## long middle, and a short way off it to the unit's own goal. [] if none fits.
func _shared_route(grid: AStarGrid2D, start: Vector2i, goal: Vector2i) -> Array:
	for rec in _routes:
		if rec[0] != grid:
			continue
		var q: Array = rec[1]
		var a: Vector2i = q[0]
		var z: Vector2i = q[-1]
		if maxi(absi(a.x - start.x), absi(a.y - start.y)) > SHARE_NEAR or maxi(absi(z.x - goal.x), absi(z.y - goal.y)) > SHARE_NEAR:
			continue
		var head: Array = grid.get_id_path(start, q[SHARE_JOIN], true)
		if head.is_empty() or head[-1] != q[SHARE_JOIN] or head.size() > 3 * SHARE_JOIN:
			continue          # (something in the way between this unit and the others: its own route)
		if z == goal:
			return head + q.slice(SHARE_JOIN + 1)
		var m := q.size() - 1 - SHARE_JOIN
		var tail: Array = grid.get_id_path(q[m], goal, true)
		if tail.is_empty() or tail[-1] != goal or tail.size() > 3 * SHARE_JOIN:
			continue
		return head + q.slice(SHARE_JOIN + 1, m) + tail
	return []


## Moves one tick along the path. Returns true when the path is finished.
func step_move(e: Dictionary) -> bool:
	var path: Array = e["path"]
	var pi: int = e["pi"]
	if pi >= path.size():
		return true
	var nxt: Vector2i = path[pi]
	# (nearly always the next tile is open ground: nothing on it and not water. Only otherwise is the
	# player's own pathing grid asked: gates, bridges, building sites)
	var ni := nxt.y * N + nxt.x
	if (occ[ni] != 0 or terrain[ni] == 3) and not walkable_for(e["owner"], nxt) and pi < path.size() - 1:
		set_path(e, e["goal"])
		return e["path"].is_empty()
	var ex: int = e["x"]
	var ey: int = e["y"]
	var tx: int = nxt.x * M + M / 2
	var ty: int = nxt.y * M + M / 2
	var dx: int = tx - ex
	var dy: int = ty - ey
	var dist := isqrt(dx * dx + dy * dy)
	# walking speed: refreshed once a second (upgrades, hunger, cold change it), not worked out every step
	var spd: int = e.get("spd", 0)
	if spd <= 0 or (tick + e["id"]) % TPS == 0:
		var wade := 1.0
		if not flood_mask.is_empty() and flood_mask[idx(clampi(ex / M, 0, N - 1), clampi(ey / M, 0, N - 1))] != 0:
			wade = float(disaster_def().get("wade_speed", 1.0))
		spd = maxi(1, int(round(stat(e, "speed", 1) * cold_mul(e, "speed") * wade * M / TPS)))
		if e.get("slave", false):
			spd = maxi(1, spd * SLAVE_SPEED / 100)
		e["spd"] = spd
	if dx - dy != 0:
		e["face"] = 1 if dx - dy > 0 else -1
	# on a road, with the upgrade: villagers 20% faster (50% on paving, with Paved Roads, on their own
	# side's paving only: an enemy's bricks are just a road to them)
	if not roads.is_empty():
		var ri := idx(clampi(ex / M, 0, N - 1), clampi(ey / M, 0, N - 1))
		if roads.has(ri) and _road_user(e):
			spd = spd * 3 / 2 if paved.has(ri) and _paver(e) and not is_enemy(e["owner"], int(paved[ri])) else spd * 6 / 5
	if dist <= spd:
		e["x"] = tx
		e["y"] = ty
		e["pi"] = pi + 1
		if _any_paths:
			_tread(e, nxt)
		return pi + 1 >= path.size()
	e["x"] = ex + dx * spd / dist
	e["y"] = ey + dy * spd / dist
	return false


## Once a second: a unit that has somewhere to go but hasn't got more than a tile from the same spot in
## STUCK_SECONDS (blocked, or going back and forth) tries another way: a path out to one side first,
## then on to where it was going. Each unit keeps its own anchor (sk_x/sk_y where it was, sk_t when).
## (Called for each unit on its own once-a-second tick, from _update_unit: checking all of them in one
## go was a 20 ms pause every second with 8,000 units.)
func _unstick(e: Dictionary) -> void:
	if _n_movement != null: return _n_movement.unstick(self, e)
	var path: Array = e["path"]
	if path.is_empty() or e["pi"] >= path.size():
		if e.has("sk_t"):
			e.erase("sk_t")
		return
	var x: int = e["x"]
	var y: int = e["y"]
	if not e.has("sk_t") or absi(x - int(e["sk_x"])) > M or absi(y - int(e["sk_y"])) > M:
		e["sk_x"] = x
		e["sk_y"] = y
		e["sk_t"] = tick
		return
	if tick - int(e["sk_t"]) < STUCK_SECONDS * TPS:
		return
	e["sk_t"] = tick
	_detour(e)


## Another way to e's goal: out to a free tile 3-6 tiles to one side of the way it was heading, then on.
func _detour(e: Dictionary) -> void:
	if _n_movement != null: return _n_movement.detour(self, e)
	var from := tile_of(e)
	var goal: Vector2i = e.get("goal", from)
	var d := goal - from
	var side := Vector2i(-d.y, d.x)
	if side == Vector2i.ZERO:
		side = Vector2i(1, 0)
	var n := maxi(absi(side.x), absi(side.y))
	var tries := []
	for r in [4, 6, 3]:
		for sgn in ([1, -1] if (int(e["id"]) + tick / TPS) % 2 == 0 else [-1, 1]):
			tries.append(from + Vector2i(side.x * r * sgn / n, side.y * r * sgn / n))
	var grid := grid_for(e["owner"])
	for w in tries:
		if not inb(w.x, w.y) or not walkable_for(e["owner"], w):
			continue
		var a: Array = grid.get_id_path(from if walkable_for(e["owner"], from) else nearest_free(from, 4, e["owner"]), w, false)
		var b: Array = grid.get_id_path(w, goal, true)
		if a.size() < 2 or b.is_empty():
			continue
		e["path"] = a + b.slice(1)
		e["pi"] = 1
		e["detours"] = int(e.get("detours", 0)) + 1
		return
	set_path(e, goal)


## A villager of a player with the road upgrade (they wear paths in, and go faster on roads).
func _road_user(e: Dictionary) -> bool:
	if e["k"] != "u" or int(e["owner"]) < 0:
		return false
	var tech := str(D["game"].get("road_tech", "beaten_paths"))
	return players[e["owner"]]["techs"].has(tech) and "villager" in udef(e).get("tags", [])


## A villager whose player has Paved Roads (they pave the roads they walk, and go faster on paving).
func _paver(e: Dictionary) -> bool:
	return players[e["owner"]]["techs"].has(str(D["game"].get("paved_tech", "paved_roads")))


## A villager has stepped onto tile t: it gets a little more worn, and may become road (or, with Paved
## Roads, a road is paved: 1 brick from the paver's player every 2 tiles; with no bricks it stays dirt).
func _tread(e: Dictionary, t: Vector2i) -> void:
	if not _road_user(e):
		return
	var i := idx(t.x, t.y)
	if terrain[i] == 3 or occ[i] != 0:
		return          # (water, bridges, farms and other buildings don't become road)
	var w := mini(ROAD_MAX, int(wear.get(i, 0)) + 1)
	wear[i] = w
	if w >= ROAD_AT and not roads.has(i):
		roads[i] = true
		roads_ver += 1
	var pl: Dictionary = players[e["owner"]]
	if roads.has(i) and not paved.has(i) and _paver(e) and (int(pl.get("pave_n", 0)) % 2 == 1 or int(pl["res"].get("bricks", 0)) > 0):
		if int(pl.get("pave_n", 0)) % 2 == 0:
			pl["res"]["bricks"] -= 1      # (a brick paves two tiles: paid on the first of each pair)
		pl["pave_n"] = int(pl.get("pave_n", 0)) + 1
		paved[i] = int(e["owner"])     # (whose paving it is: only they and their teammates go faster on it)
		roads_ver += 1


## Every ROAD_DECAY seconds: all wear drops by an eighth (at least 1); roads worn below ROAD_KEEP go.
## Paving stays, unless a building now stands on it.
func _decay_roads() -> void:
	if _n_movement != null: return _n_movement.decay_roads(self)
	var gone := []
	for i in wear:
		if paved.has(i):
			if occ[i] == 0:
				continue
			paved.erase(i)
			roads_ver += 1
		var w: int = wear[i]
		w -= maxi(1, w / 8)
		if w <= 0:
			gone.append(i)
		else:
			wear[i] = w
		if roads.has(i) and w < ROAD_KEEP:
			roads.erase(i)
			roads_ver += 1
	for i in gone:
		wear.erase(i)


## The walkable tile next to t that is closest to unit e.
func approach_tile(e: Dictionary, t: Dictionary) -> Vector2i:
	if _n_movement != null: return _n_movement.approach_tile(self, e, t)
	if t["k"] == "u":
		return tile_of(t)
	var n := size_of(t)
	var best := Vector2i(-1, -1)
	var best_d := 1 << 60
	# troops attacking a building spread out around it: the building remembers which spot each
	# attacker picked (t.spots: unit id -> tile), and a taken spot counts as two tiles further away
	var crowd := {}
	var sieging: bool = e["st"] == "attack" and t["k"] == "b"
	if sieging:
		if not t.has("spots"):
			t["spots"] = {}
		var spots: Dictionary = t["spots"]
		for uid in spots.keys():
			var o = ents.get(uid)
			if o == null or uid == e["id"] or o["st"] != "attack" or int(o.get("tgt", 0)) != t["id"]:
				spots.erase(uid)
			else:
				crowd[spots[uid]] = int(crowd.get(spots[uid], 0)) + 1
	for y in range(t["ty"] - 1, t["ty"] + n + 1):
		for x in range(t["tx"] - 1, t["tx"] + n + 1):
			if x >= t["tx"] and x < t["tx"] + n and y >= t["ty"] and y < t["ty"] + n:
				continue
			var c := Vector2i(x, y)
			if not walkable_for(e["owner"], c):
				continue
			var dx: int = x * M + M / 2 - e["x"]
			var dy: int = y * M + M / 2 - e["y"]
			var dd := dx * dx + dy * dy
			if sieging:
				dd = isqrt(dd) + int(crowd.get(c, 0)) * 2 * M     # straight distance + 2 tiles per attacker there
			if dd < best_d:
				best_d = dd
				best = c
	if best.x < 0:
		return nearest_free(Vector2i(t["tx"], t["ty"]), 6)
	if sieging:
		t["spots"][e["id"]] = best
	return best


func _move_near(e: Dictionary, t: Dictionary) -> void:
	# the target stands still: plan the route once. Only plan again if the route ran out or failed,
	# and then no more than once a second (a blocked route is re-planned by step_move as it walks).
	if (e["path"].is_empty() or e["pi"] >= e["path"].size()) and tick >= int(e.get("repath_at", 0)):
		set_path(e, approach_tile(e, t))
		e["repath_at"] = tick + TPS
	step_move(e)
