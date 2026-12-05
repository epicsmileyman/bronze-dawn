extends "res://scripts/sim/sim_seasons.gd"
## Finding enemies, attacking, damage, call to arms, garrisons, walls in the way.


func _find_enemy(e: Dictionary, radius: int, units_first: bool) -> Dictionary:
	var best := {}
	var best_d := radius + 1
	var best_b := {}
	var best_bd := radius + 1
	var c := center_milli(e)
	# cells to look in: just enough to cover the radius (plus a building's size) from anywhere in our cell
	var cs := CELL * M
	var reach := ceili(float(radius + 2 * M) / cs)
	var cx := c.x / cs
	var cy := c.y / cs
	var em := enemy_mask(e.owner) if e.owner >= 0 else 0
	# ring by ring outward from our own cell: once a unit is found, a ring further out can't hold a closer one
	for r in reach + 1:
		if not best.is_empty() and (r - 1) * cs > best_d:
			break
		for gy in range(cy - r, cy + r + 1):
			for gx in range(cx - r, cx + r + 1):
				if maxi(absi(gx - cx), absi(gy - cy)) != r:
					continue
				var key := Vector2i(gx, gy)
				for grid in [_grid, _bgrid]:
					# a cell with no enemy units in it (just our own crowd): nothing to look at
					if grid == _grid and (int(_gmask.get(key, 0)) & em) == 0:
						continue
					for id in grid.get(key, []):
						var t: Dictionary = ents.get(id, {})
						if t.is_empty() or not is_enemy(e.owner, t.owner) or t.hp <= 0:
							continue
						if t.k == "b" and e.k != "u":
							continue
						var tc := center_milli(t)
						if absi(tc.x - c.x) > radius + 2000 or absi(tc.y - c.y) > radius + 2000:
							continue
						var d := isqrt((tc.x - c.x) * (tc.x - c.x) + (tc.y - c.y) * (tc.y - c.y))
						# ties go to the lower id so every machine picks the same target
						if t.k == "u":
							if d < best_d or (d == best_d and not best.is_empty() and t.id < best.id):
								best_d = d
								best = t
						elif d < best_bd or (d == best_bd and not best_b.is_empty() and t.id < best_b.id):
							best_bd = d
							best_b = t
	if not best.is_empty() or not units_first:
		return best
	return best_b


func _deal_damage(a: Dictionary, t: Dictionary) -> void:
	var atk := stat(a, "attack", 0)
	var bonus := 0.0
	if a.k == "u":
		var bd: Dictionary = udef(a).get("bonus", {})
		for tag in tags_of(t):
			bonus += float(bd.get(tag, 0))
	var dmg := maxi(1, int(round(atk + bonus - stat(t, "armor", 0))))
	t.hp -= dmg
	t.hurt = tick       # for the health bar shown while it's under attack
	t.killer = a.owner
	var rng := stat(a, "range", 1)
	if rng > 2.0:
		shots.append([center_milli(a), center_milli(t), tick])
	if t.hp <= 0:
		# removed at the end of the tick, so both sides' blows in the same tick land
		if not dying.has(t.id):
			dying[t.id] = true
		return
	# fight back: idle/working soldiers, and soldiers busy hitting a building, turn on a unit that hurts them
	if t.k == "u" and is_military(t) and a.k == "u":
		var busy_on_building: bool = t.st == "attack" and ent(t.tgt).get("k", "") == "b"
		if t.st in ["idle", "gather", "return", "build"] or busy_on_building:
			t.st = "attack"
			t.tgt = a.id
			t.path = []


func _back_to_work(e: Dictionary) -> void:
	var p: Dictionary = e.prev
	e.prev = {}
	e.path = []
	e.st = str(p.get("st", "idle"))
	e.tgt = int(p.get("tgt", 0))
	e.bq = p.get("bq", [])
	if e.st in ["attack", "move", "garrison"]:
		e.st = "idle"
	if e.st == "gather" and not _is_gatherable(e, ent(e.tgt)):
		# their tree/bush ran out meanwhile: the nearest of the same
		if not _retarget(e, _job_t(e, "wood")):
			e.st = "idle"


func _do_attack(e: Dictionary) -> void:
	var t := ent(e.tgt)
	if t.is_empty() or not is_enemy(e.owner, t.owner) or t.k == "r" or t.hp <= 0:
		e.path = []
		# called to arms: keep defending while there are enemies around, then back to work
		if not e.get("prev", {}).is_empty():
			var nxt := _find_enemy(e, ARMS_RADIUS * M, true)
			if nxt.is_empty():
				_back_to_work(e)
			else:
				e.tgt = nxt.id
			return
		# broke through a wall on the way: go back to what they were after
		var after := ent(int(e.get("after", 0)))
		e.after = 0
		if not after.is_empty() and is_enemy(e.owner, after.owner) and after.k != "r" and after.hp > 0:
			e.tgt = after.id
			return
		var next := _find_enemy(e, int(stat(e, "range", 1) * M) + 5 * M, true)
		if next.is_empty():
			e.st = "idle"
		else:
			e.tgt = next.id
		return
	var full := int(stat(e, "range", 1) * M)
	var rng := full
	if t.k == "u":
		rng = maxi(rng, 900)
	elif full <= 2 * M:
		rng = mini(rng, REACH)      # hand-to-hand troops walk right up against a building
	var d := dist_to(e, t)
	# (if no spot against it can be reached, they hit it from where they ended up, as before)
	if d > rng and t.k == "b" and d <= full and (e.path.is_empty() or e.pi >= e.path.size()) \
			and tile_of(e) == e.get("goal", Vector2i(-9, -9)) and int(e.get("repath_at", 0)) > tick:
		rng = full
	# ...and they finish walking to their own spot first, so a crowd spreads out around it
	var walking: bool = t.k == "b" and full <= 2 * M and not (e.path.is_empty() or e.pi >= e.path.size())
	if d <= rng and not walking:
		e.path = []
		var tc := center_milli(t)
		if (tc.x - e.x) - (tc.y - e.y) != 0:
			e.face = 1 if (tc.x - e.x) - (tc.y - e.y) > 0 else -1
		if e.cd <= 0:
			_deal_damage(e, t)
			e.cd = maxi(1, int(round(stat(e, "attack_cooldown", 1.5) * TPS)))
			e.act_tick = tick
	else:
		if t.k == "u":
			# chasing: plan a new route when the old one ran out, or now and then if the target has
			# moved to another tile since (less often while it's still far off)
			var tt := tile_of(t)
			var every := 24 if d > 15 * M else 8
			if e.path.is_empty() or e.pi >= e.path.size() \
					or ((tick + e.id) % every == 0 and tt != e.get("chase_t", Vector2i(-9, -9))):
				set_path(e, tt)
				e.chase_t = tt
			step_move(e)
		else:
			_move_near(e, t)
		# can't get any closer: a wall is in the way, so knock a hole in it
		var stuck: bool = (e.path.is_empty() or e.pi >= e.path.size()) and (tick + e.id) % 5 == 0
		if stuck and not (t.k == "b" and bdef(t).get("wall", false)):
			var w := _wall_in_way(e)
			if not w.is_empty() and w.id != t.id:
				e.after = t.id
				e.tgt = w.id
				e.path = []


# ---- towers with archers inside
## Can this player put units in this building (their own finished tower with room)?
func can_garrison(slot: int, b: Dictionary) -> bool:
	return not b.is_empty() and b.k == "b" and b.owner == slot and b.done and int(bdef(b).get("garrison", 0)) > 0 \
		and b.get("garrison", []).size() < int(bdef(b).get("garrison", 0))


func unit_fits(b: Dictionary, u: Dictionary) -> bool:
	var tag := str(bdef(b).get("garrison_tag", ""))
	return u.k == "u" and u.owner == b.owner and (tag == "" or tag in udef(u).get("tags", []))


func _do_garrison(e: Dictionary) -> void:
	var t := ent(e.tgt)
	if not can_garrison(e.owner, t) or not unit_fits(t, e):
		e.st = "idle"
		e.path = []
		return
	if dist_to(e, t) > REACH:
		_move_near(e, t)
		return
	# in they go: off the map, into the tower's list
	ents.erase(e.id)
	order.erase(e.id)
	active.erase(e.id)
	var c := center_milli(t)
	e.x = c.x
	e.y = c.y
	e.st = "inside"
	quiet_gone[e.id] = true
	e.path = []
	e.cd = 0
	if not t.has("garrison"):
		t.garrison = []
	t.garrison.append(e)


## A Leader walking into the Village Center he founded: once at the door he's gone for good
## (not a death: it doesn't count on the scoreboard).
func _do_retire(e: Dictionary) -> void:
	var t := ent(int(e.get("tgt", 0)))
	if t.is_empty() or t.k != "b" or t.owner != e.owner or not t.done:
		e.st = "idle"
		e.path = []
		return
	if dist_to(e, t) > REACH:
		_move_near(e, t)
		return
	ents.erase(e.id)
	order.erase(e.id)
	active.erase(e.id)
	quiet_gone[e.id] = true
	_update_pop()


## A unit dying inside a building (of hunger): just gone from the list of those inside.
func _die_inside(u: Dictionary) -> void:
	for id in active:
		var b: Dictionary = ents[id]
		if b.k == "b" and b.get("garrison", []).has(u):
			b.garrison.erase(u)
			return


## Put units back outside next to the tower. who = a unit id, or 0 for everyone.
func eject(b: Dictionary, who := 0) -> void:
	var g: Array = b.get("garrison", [])
	var out := []
	for u in g:
		if who == 0 or u.id == who:
			out.append(u)
	for u in out:
		g.erase(u)
		var n := size_of(b)
		var spot := nearest_free(Vector2i(b.tx + n, b.ty + n), 8, u.owner)
		u.x = spot.x * M + M / 2
		u.y = spot.y * M + M / 2
		u.st = "idle"
		u.tgt = 0
		u.path = []
		ents[u.id] = u
		# back in creation order (everything that loops over units relies on it, ties go by id)
		order.insert(order.bsearch(u.id), u.id)
		active.insert(active.bsearch(u.id), u.id)


## The nearest enemy wall, gate or tower right next to this unit.
func _wall_in_way(e: Dictionary) -> Dictionary:
	var at := tile_of(e)
	var best := {}
	var bd := 1 << 60
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var x := at.x + dx
			var y := at.y + dy
			if not inb(x, y) or occ[idx(x, y)] == 0:
				continue
			var w := ent(occ[idx(x, y)])
			if w.is_empty() or w.k != "b" or not is_enemy(e.owner, w.owner) or not bdef(w).get("wall", false):
				continue
			var d := dist_to(e, w)
			if d < bd:
				bd = d
				best = w
	return best
