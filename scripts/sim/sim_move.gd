extends "res://scripts/sim/sim_spawn.gd"
## Paths and moving along them.


func set_path(e: Dictionary, goal: Vector2i) -> bool:
	var start := tile_of(e)
	var sl: int = e.owner
	if not walkable_for(sl, start):
		start = nearest_free(start, 4, sl)
	if not walkable_for(sl, goal):
		goal = nearest_free(goal, 8, sl)
	e.goal = goal
	if start == goal:
		e.path = [goal]
		e.pi = 0
		return true
	var p: Array = grid_for(sl).get_id_path(start, goal, true)
	if p.is_empty():
		e.path = []
		return false
	e.path = p
	e.pi = 1
	return true


## Moves one tick along the path. Returns true when the path is finished.
func step_move(e: Dictionary) -> bool:
	if e.pi >= e.path.size():
		return true
	var nxt: Vector2i = e.path[e.pi]
	if not walkable_for(e.owner, nxt) and e.pi < e.path.size() - 1:
		set_path(e, e.goal)
		return e.path.is_empty()
	var tx: int = nxt.x * M + M / 2
	var ty: int = nxt.y * M + M / 2
	var dx: int = tx - e.x
	var dy: int = ty - e.y
	var dist := isqrt(dx * dx + dy * dy)
	# walking speed: refreshed once a second (upgrades, hunger, cold change it), not worked out every step
	var spd: int = e.get("spd", 0)
	if spd <= 0 or (tick + e.id) % TPS == 0:
		var wade := 1.0
		if not flood_mask.is_empty() and flood_mask[idx(clampi(e.x / M, 0, N - 1), clampi(e.y / M, 0, N - 1))] != 0:
			wade = float(disaster_def().get("wade_speed", 1.0))
		spd = maxi(1, int(round(stat(e, "speed", 1) * cold_mul(e, "speed") * wade * M / TPS)))
		e.spd = spd
	if dx - dy != 0:
		e.face = 1 if dx - dy > 0 else -1
	if dist <= spd:
		e.x = tx
		e.y = ty
		e.pi += 1
		return e.pi >= e.path.size()
	e.x += dx * spd / dist
	e.y += dy * spd / dist
	return false


## The walkable tile next to t that is closest to unit e.
func approach_tile(e: Dictionary, t: Dictionary) -> Vector2i:
	if t.k == "u":
		return tile_of(t)
	var n := size_of(t)
	var best := Vector2i(-1, -1)
	var best_d := 1 << 60
	# troops attacking a building spread out around it: the building remembers which spot each
	# attacker picked (t.spots: unit id -> tile), and a taken spot counts as two tiles further away
	var crowd := {}
	var sieging: bool = e.st == "attack" and t.k == "b"
	if sieging:
		if not t.has("spots"):
			t.spots = {}
		var spots: Dictionary = t.spots
		for uid in spots.keys():
			var o = ents.get(uid)
			if o == null or uid == e.id or o.st != "attack" or int(o.get("tgt", 0)) != t.id:
				spots.erase(uid)
			else:
				crowd[spots[uid]] = int(crowd.get(spots[uid], 0)) + 1
	for y in range(t.ty - 1, t.ty + n + 1):
		for x in range(t.tx - 1, t.tx + n + 1):
			if x >= t.tx and x < t.tx + n and y >= t.ty and y < t.ty + n:
				continue
			var c := Vector2i(x, y)
			if not walkable_for(e.owner, c):
				continue
			var dx: int = x * M + M / 2 - e.x
			var dy: int = y * M + M / 2 - e.y
			var dd := dx * dx + dy * dy
			if sieging:
				dd = isqrt(dd) + int(crowd.get(c, 0)) * 2 * M     # straight distance + 2 tiles per attacker there
			if dd < best_d:
				best_d = dd
				best = c
	if best.x < 0:
		return nearest_free(Vector2i(t.tx, t.ty), 6)
	if sieging:
		t.spots[e.id] = best
	return best


func _move_near(e: Dictionary, t: Dictionary) -> void:
	# the target stands still: plan the route once. Only plan again if the route ran out or failed,
	# and then no more than once a second (a blocked route is re-planned by step_move as it walks).
	if (e.path.is_empty() or e.pi >= e.path.size()) and tick >= int(e.get("repath_at", 0)):
		set_path(e, approach_tile(e, t))
		e.repath_at = tick + TPS
	step_move(e)
