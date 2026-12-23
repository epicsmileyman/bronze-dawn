extends "res://scripts/sim/sim_seasons.gd"
## Finding enemies, attacking, damage, call to arms, garrisons, walls in the way.


## The closest enemy (units before buildings if units_first). With spread, an enemy that other soldiers
## are already on counts as further off (SPREAD a soldier), so a group shares out its targets instead of
## all piling onto one.
func _find_enemy(e: Dictionary, radius: int, units_first: bool, spread := false) -> Dictionary:
	if not profiling:
		return _find_enemy_in(e, radius, units_first, spread)
	var t0 := Time.get_ticks_usec()
	var found := _find_enemy_in(e, radius, units_first, spread)
	_prof("  looking for enemies", t0)
	return found


func _find_enemy_in(e: Dictionary, radius: int, units_first: bool, spread: bool) -> Dictionary:
	if _n_combat != null: return _n_combat.find_enemy(self, e, radius, units_first, spread)
	# (in a battle this is most of the game's work, so it is written flat: no helper calls per enemy
	# looked at, and cells too far off to hold anyone in reach are passed over whole)
	var best := {}
	var best_d := radius + 1
	var best_id := 0
	var best_b := {}
	var best_bd := radius + 1
	var c := center_milli(e)
	var ex: int = c.x
	var ey: int = c.y
	# cells to look in: just enough to cover the radius (plus a building's size) from anywhere in our cell
	var cs := CELL * M
	var reach := ceili(float(radius + 2 * M) / cs)
	var cx := ex / cs
	var cy := ey / cs
	var em := enemy_mask(e["owner"]) if e["owner"] >= 0 else 0
	if em == 0:
		return best
	var far := radius + 2000            # (2 tiles to spare: a building's middle; how far a unit walks between two fillings of the cells)
	var blds: bool = e["k"] == "u"         # (towers shoot at units only)
	var my_tgt: int = int(e.get("tgt", 0)) if spread and e["st"] == "attack" else 0
	# ring by ring outward from our own cell: once a unit is found, a ring further out can't hold a closer one
	for r in reach + 1:
		if best_id != 0 and (r - 1) * cs > best_d:
			break
		for gy in range(cy - r, cy + r + 1):
			# (how far this row of cells is from us, at its nearest)
			var y0 := gy * cs
			if ey - (y0 + cs) > far or y0 - ey > far:
				continue
			var edge := absi(gy - cy) == r
			for gx in range(cx - r, cx + r + 1):
				if not edge and absi(gx - cx) != r:
					continue
				var x0 := gx * cs
				if ex - (x0 + cs) > far or x0 - ex > far:
					continue
				var key := Vector2i(gx, gy)
				# units (a cell with no enemy units in it, just our own crowd: nothing to look at)
				if (int(_gmask.get(key, 0)) & em) != 0:
					for id in _grid[key]:
						var t = ents.get(id)
						if t == null or (em >> (int(t["owner"]) + 1)) & 1 == 0 or t["hp"] <= 0 or t["st"] == "drown":
							continue
						var dx: int = int(t["x"]) - ex
						var dy: int = int(t["y"]) - ey
						if dx > radius or dx < -radius or dy > radius or dy < -radius:
							continue
						var d := isqrt(dx * dx + dy * dy)
						# (only ranks them: an enemy in reach is never passed over for being busy)
						if d > radius:
							continue
						if spread:
							var on := int(attackers.get(id, 0)) - (1 if my_tgt == id else 0)
							if on > 0:
								d += on * SPREAD
						# ties go to the lower id so every machine picks the same target
						if best_id == 0 or d < best_d or (d == best_d and id < best_id):
							best_d = d
							best = t
							best_id = id
				if blds:
					var bl = _bgrid.get(key)
					if bl != null:
						for id in bl:
							var t: Dictionary = ents.get(id, {})
							if t.is_empty() or not is_enemy(e["owner"], t["owner"]) or t["hp"] <= 0:
								continue
							var tc := center_milli(t)
							if absi(tc.x - ex) > far or absi(tc.y - ey) > far:
								continue
							var d := isqrt((tc.x - ex) * (tc.x - ex) + (tc.y - ey) * (tc.y - ey))
							if d < best_bd or (d == best_bd and not best_b.is_empty() and t["id"] < best_b["id"]):
								best_bd = d
								best_b = t
	if best_id != 0 or not units_first:
		return best
	return best_b


## A villager captured by a Slaver: now the captor's slave. It works like a villager but takes 1 house
## room and eats 1 food a minute (so it's slower), can't hurt anyone, and dies in a blizzard (sim_seasons).
## A player with no house room left can't take slaves: the Slaver's blows just hurt (and can kill).
func _enslave(t: Dictionary, slot: int) -> void:
	var was := int(t["owner"])
	var listed := _own_remove(t)      # (whose is what: sim_spawn.owned_active)
	t["owner"] = slot
	if listed:
		_own_add(t)
	t["slave"] = true
	t["st"] = "idle"
	t["path"] = []
	t["tgt"] = 0
	t["bq"] = []
	t["prev"] = {}
	t["carry_n"] = 0
	for k in ["job", "bjob", "awol", "kiting", "gpt", "stance", "sk_t", "was_st", "was_tgt"]:
		t.erase(k)
	emit_event(slot, "Your slaver captured a villager.")
	emit_event(was, "A slaver carried off one of your villagers!")


func _deal_damage(a: Dictionary, t: Dictionary) -> void:
	if _n_combat != null: return _n_combat.deal_damage(self, a, t)
	if a.get("slave", false):
		return          # slaves can't hurt anyone
	var atk := stat(a, "attack", 0)
	var bonus := 0.0
	if a["k"] == "u":
		var bd: Dictionary = udef(a).get("bonus", {})
		for tag in tags_of(t):
			bonus += float(bd.get(tag, 0))
	var dmg := maxi(1, int(round(atk + bonus - stat(t, "armor", 0))))
	# a Slaver beating a villager down past its capture point takes it alive instead
	if slavery_on and a["k"] == "u" and t["k"] == "u" and float(udef(a).get("captures", 0.0)) > 0.0 \
			and "villager" in tags_of(t) and int(t["owner"]) >= 0 and a["owner"] != t["owner"] \
			and int(players[a["owner"]]["pop"]) < int(players[a["owner"]]["pop_cap"]) \
			and t["hp"] - dmg <= int(max_hp(t) * float(udef(a).captures)):
		t["hp"] = maxi(1, t["hp"] - dmg)
		_enslave(t, int(a["owner"]))
		a["st"] = "idle"
		a["tgt"] = 0
		a["path"] = []
		return
	t["hp"] -= dmg
	t["hurt"] = tick       # for the health bar shown while it's under attack
	t["killer"] = a["owner"]
	var rng := stat(a, "range", 1)
	if rng > 2.0:
		shots.append([center_milli(a), center_milli(t), tick])
	if t["hp"] <= 0:
		# removed at the end of the tick, so both sides' blows in the same tick land
		if not dying.has(t["id"]):
			dying[t["id"]] = true
		return
	# fight back: idle/working soldiers, and soldiers busy hitting a building, turn on a unit that hurts them
	if t["k"] == "u" and is_military(t) and a["k"] == "u":
		var busy_on_building: bool = t["st"] == "attack" and ent(t["tgt"]).get("k", "") == "b"
		if t["st"] in ["idle", "gather", "return", "build"] or busy_on_building:
			t["st"] = "attack"
			t["tgt"] = a["id"]
			t["path"] = []


func _back_to_work(e: Dictionary) -> void:
	if _n_combat != null: return _n_combat.back_to_work(self, e)
	var p: Dictionary = e["prev"]
	e["prev"] = {}
	e["path"] = []
	e["st"] = str(p.get("st", "idle"))
	e["tgt"] = int(p.get("tgt", 0))
	e["bq"] = p.get("bq", [])
	if e["st"] in ["attack", "move", "garrison"]:
		e["st"] = "idle"
	if e["st"] == "gather" and not _is_gatherable(e, ent(e["tgt"])):
		# their tree/bush ran out meanwhile: the nearest of the same
		if not _retarget(e, _job_t(e, "wood")):
			e["st"] = "idle"


## The work a villager is at when an order of yours takes them off it (from both versions of apply_cmd).
const WORK := ["gather", "return", "build", "craft"]
func _remember_job(u: Dictionary) -> void:
	var from: Dictionary = u
	var p: Dictionary = u.get("prev", {})
	if not p.is_empty():
		from = p            # (called to arms: the job set aside)
	var st := str(from.get("st", ""))
	if WORK.has(st):
		u["was_st"] = st
		u["was_tgt"] = int(from.get("tgt", 0))


## Whether _resume_job has something to send this unit back to.
func has_job_to_resume(u: Dictionary) -> bool:
	if u["k"] != "u" or WORK.has(str(u["st"])) or int(udef(u).get("carry", 0)) <= 0:
		return false
	var p: Dictionary = u.get("prev", {})
	return not p.is_empty() or str(u.get("was_st", "")) != "" or str(u.get("gather_t", "")) != "" or str(u.get("carry_t", "")) != ""


## Back to the last job ("back_to_work" for villagers you sent to fight or walk): what they gathered, the building
## they were at, the workshop; if that is finished or gone, the nearest of the resource they last gathered.
func _resume_job(u: Dictionary) -> void:
	if not has_job_to_resume(u):
		return
	var st := str(u.get("was_st", ""))
	var tgt := int(u.get("was_tgt", 0))
	if st == "build" and not _is_site(u, ent(tgt)):
		if _next_in_job(u):
			tgt = int(u["tgt"])       # (the rest of the wall)
		else:
			st = ""
	if st == "craft":
		var shop := ent(tgt)
		if shop.is_empty() or shop["k"] != "b" or int(shop["owner"]) != int(u["owner"]):
			st = ""
	if st == "":
		if _job_t(u, "") == "":
			return
		st = "gather"
		tgt = 0
	u["timer"] = 0
	u["prev"] = {"st": st, "tgt": tgt}
	_back_to_work(u)


func _do_attack(e: Dictionary) -> void:
	if _n_combat != null: return _n_combat.do_attack(self, e)
	var t := ent(e["tgt"])
	if t.is_empty() or not is_enemy(e["owner"], t["owner"]) or t["k"] == "r" or t["hp"] <= 0:
		e["path"] = []
		# called to arms: keep defending while there are enemies around, then back to work
		if not e.get("prev", {}).is_empty():
			var nxt := _find_enemy(e, ARMS_RADIUS * M, true)
			if nxt.is_empty():
				_back_to_work(e)
			else:
				e["tgt"] = nxt["id"]
			return
		# broke through a wall on the way: go back to what they were after
		var after := ent(int(e.get("after", 0)))
		e["after"] = 0
		if not after.is_empty() and is_enemy(e["owner"], after["owner"]) and after["k"] != "r" and after["hp"] > 0:
			e["tgt"] = after["id"]
			return
		var next := _next_target(e)
		if next.is_empty():
			e["st"] = "idle"
			_back_to_post(e)
		else:
			e["tgt"] = next["id"]
		return
	# Guard Area: don't chase off too far from the spot
	if str(e.get("stance", "")) == "guard" and e.has("gpt") and t["k"] == "u":
		var gp: Vector2i = e["gpt"]
		var tt0 := tile_of(t)
		if maxi(absi(tt0.x - gp.x), absi(tt0.y - gp.y)) > GUARD_LEASH:
			var other := _next_target(e)
			if other.is_empty() or other["id"] == t["id"]:
				e["st"] = "idle"
				_back_to_post(e)
			else:
				e["tgt"] = other["id"]
			return
	var full := int(stat(e, "range", 1) * M)
	var rng := full
	if t["k"] == "u":
		rng = maxi(rng, 900)
	elif full <= 2 * M:
		rng = mini(rng, REACH)      # hand-to-hand troops walk right up against a building
	var d := dist_to(e, t)
	# (if no spot against it can be reached, they hit it from where they ended up)
	if d > rng and t["k"] == "b" and d <= full and (e["path"].is_empty() or e["pi"] >= e["path"].size()) \
			and tile_of(e) == e.get("goal", Vector2i(-9, -9)) and int(e.get("repath_at", 0)) > tick:
		rng = full
	# ...and they finish walking to their own spot first, so a crowd spreads out around it
	var walking: bool = t["k"] == "b" and full <= 2 * M and not (e["path"].is_empty() or e["pi"] >= e["path"].size())
	# stepping back: carry on to the new spot before shooting again
	if int(e.get("kiting", 0)) > tick and not (e["path"].is_empty() or e["pi"] >= e["path"].size()):
		step_move(e)
		return
	# archers (and other shooters) step back from a soldier who comes at them hand to hand while
	# they reload, as long as they can still reach their target from there
	if full > 2 * M and t["k"] == "u" and e["cd"] > 0 and tick >= int(e.get("kite_at", 0)):
		if _step_back(e, t, full):
			return
	if d <= rng and not walking:
		e["path"] = []
		var tc := center_milli(t)
		# (only turn when clearly on the other side: no flicking back and forth when straight above)
		var side: int = (tc.x - e["x"]) - (tc.y - e["y"])
		if absi(side) > 200:
			e["face"] = 1 if side > 0 else -1
		if e["cd"] <= 0:
			_deal_damage(e, t)
			e["cd"] = maxi(1, int(round(stat(e, "attack_cooldown", 1.5) * TPS)))
			e["act_tick"] = tick
	else:
		if t["k"] == "u":
			# a hand-to-hand soldier that hasn't landed a blow for a while (crowded out by its own side):
			# take on another enemy nearby instead of shuffling about
			if full <= 2 * M and tick - int(e.get("act_tick", 0)) > 4 * TPS and (tick + e["id"]) % TPS == 0 \
					and int(attackers.get(t["id"], 0)) > 2:
				var alt := _find_enemy(e, 6 * M, true, true)
				if not alt.is_empty() and alt["id"] != t["id"] and alt["k"] == "u":
					e["tgt"] = alt["id"]
					e["path"] = []
					e["act_tick"] = tick
					return
			# chasing: plan a new route when the old one ran out, or now and then if the target has
			# moved to another tile since (less often while it's still far off)
			var tt := tile_of(t)
			var every := 24 if d > 15 * M else 8
			if e["path"].is_empty() or e["pi"] >= e["path"].size() \
					or ((tick + e["id"]) % every == 0 and tt != e.get("chase_t", Vector2i(-9, -9))):
				set_path(e, tt)
				e["chase_t"] = tt
			step_move(e)
		else:
			_move_near(e, t)
		# can't get any closer: a wall is in the way, so knock a hole in it
		var stuck: bool = (e["path"].is_empty() or e["pi"] >= e["path"].size()) and (tick + e["id"]) % 5 == 0
		if stuck and not (t["k"] == "b" and bdef(t).get("wall", false)):
			var w := _wall_in_way(e)
			if not w.is_empty() and w["id"] != t["id"]:
				e["after"] = t["id"]
				e["tgt"] = w["id"]
				e["path"] = []


## Who to take on next, by stance: Aggressive looks far for the closest enemy unit; Guard Area only
## takes on enemies near its spot; normal soldiers look a little way round. Targets are shared out.
func _next_target(e: Dictionary) -> Dictionary:
	if _n_combat != null: return _n_combat.next_target(self, e)
	var stn := str(e.get("stance", ""))
	if stn == "aggressive":
		var f := _find_enemy(e, AGGRO_RADIUS * M, true, true)
		return f if f.get("k", "") == "u" else {}
	if stn == "guard" and e.has("gpt"):
		var gp: Vector2i = e["gpt"]
		var f := _find_enemy(e, (GUARD_RADIUS + 4) * M, true, true)
		if f.is_empty():
			return {}
		var ft := tile_of(f) if f["k"] == "u" else Vector2i(f["tx"], f["ty"])
		return f if maxi(absi(ft.x - gp.x), absi(ft.y - gp.y)) <= GUARD_RADIUS else {}
	return _find_enemy(e, maxi(int(stat(e, "range", 1) * M) + 5 * M, 7 * M), true, true)


## Guard Area: back to the spot once there's nothing left to fight near it.
func _back_to_post(e: Dictionary) -> void:
	if _n_combat != null: return _n_combat.back_to_post(self, e)
	if str(e.get("stance", "")) != "guard" or not e.has("gpt"):
		return
	var gp: Vector2i = e["gpt"]
	var here := tile_of(e)
	if maxi(absi(here.x - gp.x), absi(here.y - gp.y)) > 1:
		e["st"] = "move"
		e["tgt"] = 0
		set_path(e, gp)


## The closest enemy unit within a short way (ties to the lower id), for shooters asking "is someone
## right on me?" while they reload. In a battle that is asked hundreds of times a step, and the wide
## cells _find_enemy looks through then hold the whole battle. So these questions get cells of their
## own, one tile wide, holding only the units where two sides are near each other. They are filled
## the first time one is asked after the wide cells were (_build_grid); until they are filled again
## a unit can have walked on a little, so the search looks that much further than it needs.
const FINE_DRIFT := 350       # the furthest a unit walks in a step (thousandths of a tile), with room to spare
func _close_enemy_unit(e: Dictionary, radius: int) -> Dictionary:
	var t0 := Time.get_ticks_usec() if profiling else 0
	if _n_combat != null:
		var nf: Dictionary = _n_combat.close_enemy_unit(self, e, radius)
		if profiling:
			_prof("  looking for enemies", t0)
		return nf
	var em := enemy_mask(e["owner"]) if e["owner"] >= 0 else 0
	var best := {}
	if em == 0:
		return best
	if _fine_tick != _grid_tick:
		_fine_tick = _grid_tick
		_fine_at = tick
		_fine.clear()
		for key in _grid:
			# (only where this wide cell and the ones round it hold more than one player's units)
			var around := 0
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					around |= int(_gmask.get(Vector2i(key.x + ox, key.y + oy), 0))
			if around & (around - 1) == 0:
				continue
			for id in _grid[key]:
				var u = ents.get(id)
				if u == null:
					continue
				var fk: int = (int(u["y"]) / M) * 4096 + int(u["x"]) / M
				var cell = _fine.get(fk)
				if cell == null:
					_fine[fk] = [id]
				else:
					cell.append(id)
	if _fine.is_empty():
		if profiling:
			_prof("  looking for enemies", t0)
		return best
	var ex: int = e["x"]
	var ey: int = e["y"]
	var far := radius + (tick - _fine_at + 1) * FINE_DRIFT
	var best_d := radius + 1
	var best_id := 0
	for gy in range(maxi(0, ey - far) / M, (ey + far) / M + 1):
		var row := gy * 4096
		for gx in range(maxi(0, ex - far) / M, (ex + far) / M + 1):
			var cell = _fine.get(row + gx)
			if cell == null:
				continue
			for id in cell:
				var t = ents.get(id)
				if t == null:
					continue
				# (most of those looked at are a tile too far: that is the first thing asked)
				var dx: int = int(t["x"]) - ex
				if dx > radius or dx < -radius:
					continue
				var dy: int = int(t["y"]) - ey
				if dy > radius or dy < -radius:
					continue
				if (em >> (int(t["owner"]) + 1)) & 1 == 0 or t["hp"] <= 0 or t["st"] == "drown":
					continue
				var d := isqrt(dx * dx + dy * dy)
				if d > radius:
					continue
				if best_id == 0 or d < best_d or (d == best_d and id < best_id):
					best_d = d
					best = t
					best_id = id
	if profiling:
		_prof("  looking for enemies", t0)
	return best


## A shooter with a hand-to-hand enemy right on it steps two tiles away (once in a while), if the spot
## is walkable and its target is still in range from there. True if it stepped.
func _step_back(e: Dictionary, t: Dictionary, full: int) -> bool:
	var close := _close_enemy_unit(e, 1500)
	if close.is_empty() or stat(close, "range", 1) > 2.0:
		return false
	# (whole numbers only: every machine must work out the same step)
	var c := center_milli(close)
	var ax: int = int(e["x"]) - c.x
	var ay: int = int(e["y"]) - c.y
	var sx := 0 if absi(ax) * 2 < absi(ay) else signi(ax)
	var sy := 0 if absi(ay) * 2 < absi(ax) else signi(ay)
	if sx == 0 and sy == 0:
		sx = 1
	var here := tile_of(e)
	var tc := center_milli(t)
	# straight away, else turned 45 degrees either way (a wall or the water behind them)
	var dirs8 := [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]
	var k0 := dirs8.find(Vector2i(sx, sy))
	for turn in [0, 1, 7]:
		var dv: Vector2i = dirs8[(k0 + turn) % 8]
		var to := here + dv * 2
		if not walkable_for(e["owner"], to) or not walkable_for(e["owner"], here + dv):
			continue
		var dx := to.x * M + M / 2 - tc.x
		var dy := to.y * M + M / 2 - tc.y
		if isqrt(dx * dx + dy * dy) > full:
			continue
		e["kite_at"] = tick + 3 * TPS
		e["kiting"] = tick + 2 * TPS
		set_path(e, to)
		step_move(e)
		return true
	return false


# ---- towers with archers inside
## Can this player put units in this building (their own finished tower with room)?
func can_garrison(slot: int, b: Dictionary) -> bool:
	return not b.is_empty() and b["k"] == "b" and b["owner"] == slot and b["done"] and int(bdef(b).get("garrison", 0)) > 0 \
		and b.get("garrison", []).size() < int(bdef(b).get("garrison", 0))


func unit_fits(b: Dictionary, u: Dictionary) -> bool:
	var tag := str(bdef(b).get("garrison_tag", ""))
	var k: String = u["k"]      # (declared types only: see stat() in sim_base.gd)
	var uo: int = u["owner"]
	var bo: int = b["owner"]
	return k == "u" and uo == bo and (tag == "" or tags_of(u).has(tag))


func _do_garrison(e: Dictionary) -> void:
	var t := ent(e["tgt"])
	if not can_garrison(e["owner"], t) or not unit_fits(t, e):
		e["st"] = "idle"
		e["path"] = []
		return
	if dist_to(e, t) > REACH:
		_move_near(e, t)
		return
	# in they go: off the map, into the tower's list
	_leave_map(e)
	var c := center_milli(t)
	e["x"] = c.x
	e["y"] = c.y
	e["st"] = "inside"
	e["path"] = []
	e["cd"] = 0
	if not t.has("garrison"):
		t["garrison"] = []
	t["garrison"].append(e)


## A unit leaves the map without dying.
func _leave_map(e: Dictionary) -> void:
	_slot_drop(e["id"])
	ents.erase(e["id"])
	order.erase(e["id"])
	active.erase(e["id"])
	_own_remove(e)
	quiet_gone[e["id"]] = true


## A Leader walking into the Village Center he founded: once at the door he's gone for good
## (not a death: it doesn't count on the scoreboard).
func _do_retire(e: Dictionary) -> void:
	var t := ent(int(e.get("tgt", 0)))
	if t.is_empty() or t["k"] != "b" or t["owner"] != e["owner"] or not t["done"]:
		e["st"] = "idle"
		e["path"] = []
		return
	if dist_to(e, t) > REACH:
		_move_near(e, t)
		return
	_leave_map(e)
	_update_pop()


## A unit dying inside a building (of hunger): just gone from the list of those inside.
func _die_inside(u: Dictionary) -> void:
	for id in active:
		var b: Dictionary = ents[id]
		if b["k"] == "b" and b.get("garrison", []).has(u):
			b["garrison"].erase(u)
			return


## Put units back outside next to the tower. who = a unit id, or 0 for everyone.
func eject(b: Dictionary, who := 0) -> void:
	var g: Array = b.get("garrison", [])
	var out := []
	for u in g:
		if who == 0 or u["id"] == who:
			out.append(u)
	for u in out:
		g.erase(u)
		var n := size_of(b)
		var spot := nearest_free(Vector2i(b["tx"] + n, b["ty"] + n), 8, u["owner"])
		u["x"] = spot.x * M + M / 2
		u["y"] = spot.y * M + M / 2
		u["st"] = "idle"
		u["tgt"] = 0
		u["path"] = []
		ents[u["id"]] = u
		# back in creation order (everything that loops over units relies on it, ties go by id)
		order.insert(order.bsearch(u["id"]), u["id"])
		active.insert(active.bsearch(u["id"]), u["id"])
		_own_add(u)
		_moved.append(u["id"])


## The nearest enemy wall, gate or tower right next to this unit.
func _wall_in_way(e: Dictionary) -> Dictionary:
	if _n_combat != null: return _n_combat.wall_in_way(self, e)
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
			if w.is_empty() or w["k"] != "b" or not is_enemy(e["owner"], w["owner"]) or not bdef(w).get("wall", false):
				continue
			var d := dist_to(e, w)
			if d < bd:
				bd = d
				best = w
	return best
