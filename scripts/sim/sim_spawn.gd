extends "res://scripts/sim/sim_space.gd"
## Creating and removing units and buildings, population, completion effects, the scoreboard.


func _add(e: Dictionary) -> Dictionary:
	if _n_spawn != null: return _n_spawn.add(self, e)
	e["id"] = next_id
	next_id += 1
	ents[e["id"]] = e
	order.append(e["id"])
	if e["k"] != "r":
		active.append(e["id"])
		_own_add(e)
		if e["k"] == "u":
			_moved.append(e["id"])
	return e


## Whose is what: each player's units and buildings in `active` (ids, ascending: the order of `active`),
## so the computer players needn't look through everyone on the map for their own each time they think.
## Kept up as things join and leave `active` (and change hands); made afresh whenever it doesn't hold
## as many ids as `active` does (the first time it's asked for, or if `active` was changed from outside).
var _owned_a: Dictionary = {}    # player slot (-1: nobody's) -> ids
var _owned_n := -1               # how many ids the lists hold together (-1: not made yet)


## The units and buildings in `active` that belong to this player, in the order of `active`. Not to be changed.
func owned_active(slot: int) -> Array:
	if _n_spawn != null: return _n_spawn.owned_active(self, slot)
	if _owned_n != active.size():
		_owned_a.clear()
		for id in active:
			var o: int = ents[id]["owner"]
			var l = _owned_a.get(o)
			if l == null:
				l = []
				_owned_a[o] = l
			l.append(id)
		_owned_n = active.size()
	return _owned_a.get(slot, [])


## e has just been put into `active`.
func _own_add(e: Dictionary) -> void:
	if _n_spawn != null: return _n_spawn.own_add(self, e)
	if _owned_n < 0:
		return
	var id: int = e["id"]
	var o: int = e["owner"]
	var l = _owned_a.get(o)
	if l == null:
		_owned_a[o] = [id]
	elif l.is_empty() or l[-1] < id:
		l.append(id)
	else:
		l.insert(l.bsearch(id), id)
	_owned_n += 1


## e has just been taken out of `active` (or is about to change hands). True if it was listed.
func _own_remove(e: Dictionary) -> bool:
	if _n_spawn != null: return _n_spawn.own_remove(self, e)
	if _owned_n < 0:
		return false
	var l = _owned_a.get(int(e["owner"]))
	if l == null:
		return false
	var id: int = e["id"]
	var i: int = l.bsearch(id)
	if i >= l.size() or l[i] != id:
		return false
	l.remove_at(i)
	_owned_n -= 1
	return true


func _cell_of(e: Dictionary) -> Vector2i:
	var c := center_milli(e)
	return Vector2i(c.x / (CELL * M), c.y / (CELL * M))


func _index_add(e: Dictionary) -> void:
	if _n_spawn != null: return _n_spawn.index_add(self, e)
	if e["k"] == "b":
		var key := _cell_of(e)
		if not _bgrid.has(key):
			_bgrid[key] = []
		_bgrid[key].append(e["id"])
		if not _owned_b.has(e["owner"]):
			_owned_b[e["owner"]] = []
		_owned_b[e["owner"]].append(e["id"])
		_bver += 1
	elif e["k"] == "r":
		_rver[e["rtype"]] = int(_rver.get(e["rtype"], 0)) + 1
		if not _rgrid.has(e["rtype"]):
			_rgrid[e["rtype"]] = {}
		var key := _cell_of(e)
		if not _rgrid[e["rtype"]].has(key):
			_rgrid[e["rtype"]][key] = []
		_rgrid[e["rtype"]][key].append(e["id"])


func _index_remove(e: Dictionary) -> void:
	if _n_spawn != null: return _n_spawn.index_remove(self, e)
	if e["k"] == "b":
		var key := _cell_of(e)
		if _bgrid.has(key):
			_bgrid[key].erase(e["id"])
		if _owned_b.has(e["owner"]):
			_owned_b[e["owner"]].erase(e["id"])
		_bver += 1
	elif e["k"] == "r" and _rgrid.has(e["rtype"]):
		var key := _cell_of(e)
		if _rgrid[e["rtype"]].has(key):
			_rgrid[e["rtype"]][key].erase(e["id"])


## Buildings owned by a player (in creation order).
func buildings_of(slot: int) -> Array:
	return _owned_b.get(slot, [])


## Nearest resource node of a type to a point (milli-tiles), within max_tiles. Ties go to the lower id.
func nearest_resource(from: Vector2i, rtype: String, max_tiles: int, pred := Callable()) -> Dictionary:
	if _n_spawn != null: return _n_spawn.nearest_resource(self, from, rtype, max_tiles, pred)
	var cells: Dictionary = _rgrid.get(rtype, {})
	if cells.is_empty():
		return {}
	var cx := from.x / (CELL * M)
	var cy := from.y / (CELL * M)
	var best := {}
	var best_d := (max_tiles * M) * (max_tiles * M) + 1
	var max_r := max_tiles / CELL + 1
	var has_pred := pred.is_valid()
	for r in range(0, max_r + 1):
		# once something is found, one more ring can still hold a closer node; stop after that
		if not best.is_empty() and (r - 1) * CELL * M > isqrt(best_d):
			break
		# just the cells on this ring (not the whole square again each time)
		for gy in range(cy - r, cy + r + 1):
			var edge := gy == cy - r or gy == cy + r
			var gx := cx - r
			while gx <= cx + r:
				var lst = cells.get(Vector2i(gx, gy))
				if lst != null:
					for id in lst:
						var t = ents.get(id)
						if t == null or (has_pred and not pred.call(t)):
							continue
						var dx: int = t["tx"] * M + M / 2 - from.x
						var dy: int = t["ty"] * M + M / 2 - from.y
						var d := dx * dx + dy * dy
						if d < best_d or (d == best_d and t["id"] < best["id"]):
							best_d = d
							best = t
				gx += 1 if edge or r == 0 else 2 * r
	return best


## The finished drop-offs (Village Centers, storehouses) of this player that take this material.
## (Kept until a building changes: see _bver. Don't change the list you get.)
func dropoffs_for(slot: int, rtype: String) -> Array:
	if _n_spawn != null: return _n_spawn.dropoffs_for(self, slot, rtype)
	if not _drop_cache.has(rtype):
		_drop_cache[rtype] = {}
	var by_slot: Dictionary = _drop_cache[rtype]
	var kept = by_slot.get(slot)
	if kept != null and kept[0] == _bver:
		return kept[1]
	var out := []
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		if b["done"] and rtype in bdef(b).get("dropoff", []):
			out.append(b)
	by_slot[slot] = [_bver, out]
	return out


## This player's buildings that can be gathered from (fields), in the order they were built.
## (Kept until a building changes. Don't change the list you get.)
func fields_of(slot: int) -> Array:
	if _n_spawn != null: return _n_spawn.fields_of(self, slot)
	var kept = _field_cache.get(slot)
	if kept != null and kept[0] == _bver:
		return kept[1]
	var out := []
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		if bdef(b).has("resource"):
			out.append(b)
	_field_cache[slot] = [_bver, out]
	return out


## The best place to gather a material: the one nearest any drop-off (Village Center or storehouse),
## so every load has the shortest walk home; how far the villager is from it counts only a little.
## Resources more than max_tiles from every drop-off aren't considered ({} if there's none).
func resource_near_dropoff(slot: int, rtype: String, from: Vector2i, max_tiles: int) -> Dictionary:
	if _n_spawn != null: return _n_spawn.resource_near_dropoff(self, slot, rtype, from, max_tiles)
	var best := {}
	var best_score := 1 << 62
	if not _near_cache.has(rtype):
		_near_cache[rtype] = {}
	var near: Dictionary = _near_cache[rtype]
	var rv := int(_rver.get(rtype, 0))
	var best_id := 1 << 30
	for d in dropoffs_for(slot, rtype):
		# the nearest one to this drop-off: the same as last time unless it's gone, or one has appeared
		# (kept with it: its distance from the drop-off and its centre, while it stays put)
		var kept = near.get(d["id"])
		if kept == null or kept[0] != rv or kept[1] != max_tiles or (kept[2] != 0 and not ents.has(kept[2])):
			var dc := center_milli(d)
			var nt := nearest_resource(dc, rtype, max_tiles)
			if nt.is_empty():
				kept = [rv, max_tiles, 0]
			else:
				var c := center_milli(nt)
				kept = [rv, max_tiles, int(nt["id"]), _dist_pt(dc, nt), c.x, c.y, nt.has("ax"), d["type"]]
			near[d["id"]] = kept
		var tid: int = kept[2]
		if tid == 0:
			continue
		var t: Dictionary = ents[tid]
		var home: int = kept[3]
		var cx: int = kept[4]
		var cy: int = kept[5]
		if kept[6] or t.has("ax") or d["type"] != kept[7]:
			# (a wild animal out of its spot, now or when it was kept, or the drop-off upgraded since:
			# measured afresh)
			home = _dist_pt(center_milli(d), t)
			var c2 := center_milli(t)
			cx = c2.x
			cy = c2.y
		var walk := isqrt((cx - from.x) * (cx - from.x) + (cy - from.y) * (cy - from.y))
		var score := home * 4 + walk
		if score < best_score or (score == best_score and tid < best_id):
			best_score = score
			best = t
			best_id = tid
	return best


func spawn_unit(slot: int, type: String, tx: int, ty: int) -> Dictionary:
	if _n_spawn != null: return _n_spawn.spawn_unit(self, slot, type, tx, ty)
	var e := {"k": "u", "type": type, "owner": slot, "x": tx * M + M / 2, "y": ty * M + M / 2,
		"st": "idle", "tgt": 0, "path": [], "pi": 0, "goal": Vector2i(tx, ty), "cd": 0, "timer": 0,
		"carry_t": "", "carry_n": 0, "face": 1, "act_tick": -100, "heal_acc": 0, "waiting": false,
		"bq": []}   # building sites still to build after the current one (shift-placed)
	_add(e)
	e["hp"] = max_hp(e)
	# into the who-is-where grid straight away (it's only rebuilt every 4th tick): a fresh unit is
	# seen by everyone at once
	if not _grid.is_empty():
		var key := Vector2i(e["x"] / (CELL * M), e["y"] / (CELL * M))
		if not _grid.has(key):
			_grid[key] = []
		_grid[key].append(e["id"])
		_gmask[key] = _gmask.get(key, 0) | (1 << (slot + 1))
	return e


func spawn_building(slot: int, type: String, tx: int, ty: int, done: bool) -> Dictionary:
	if _n_spawn != null: return _n_spawn.spawn_building(self, slot, type, tx, ty, done)
	var d: Dictionary = D["buildings"][type]
	var n := int(d.get("size", 1))
	if d.get("bridge", false):
		if inb(tx, ty) and _fish_at(tx, ty):
			kill(ents[occ[idx(tx, ty)]])          # the fish scatter when a bridge goes over them
		if not (inb(tx, ty) and terrain[idx(tx, ty)] == 3 and occ[idx(tx, ty)] == 0):
			return {}
	elif not area_free(tx, ty, n):
		return {}
	var e := {"k": "b", "type": type, "owner": slot, "tx": tx, "ty": ty, "done": done, "prog": 0,
		"queue": [], "qprog": 0, "rally": Vector2i(-1, -1), "cd": 0, "amount": 0}
	if d.has("resource"):
		e["soil"] = soil_of_area(tx, ty, n)
	_add(e)
	_index_add(e)
	if d.get("gate", false) and slot >= 0 and not side_grids.has(side_of(slot)):
		_new_side_grid(side_of(slot))
	if d.get("needs_ruin", false):
		var rn := ruin_for_outpost(tx, ty)
		if not rn.is_empty():
			rn["site"] = e["id"]
			e["ruin"] = rn["id"]
	_occupy(tx, ty, n, e["id"])
	_nudge_units(tx, ty, n)
	if done:
		e["hp"] = max_hp(e)
		_on_complete(e, false)
	else:
		e["hp"] = 1
	return e


func spawn_resource(type: String, tx: int, ty: int) -> Dictionary:
	if _n_spawn != null: return _n_spawn.spawn_resource(self, type, tx, ty)
	var d: Dictionary = D["resources"][type]
	var e := {"k": "r", "type": type, "owner": -1, "tx": tx, "ty": ty, "rtype": d.get("type", "wood"),
		"amount": int(round(int(d.get("amount", 100)) * amount_mul)), "hp": int(d.get("hp", 1)), "var": rand(d.get("sprites", [""]).size()),
		"alive": d.get("huntable", false)}
	_add(e)
	_index_add(e)       # (mountains too, under "mountain": nobody gathers that, but it's how they're found to draw)
	_occupy(tx, ty, int(d.get("size", 1)), e["id"])
	return e


func _nudge_units(tx: int, ty: int, n: int) -> void:
	if _n_spawn != null: return _n_spawn.nudge_units(self, tx, ty, n)
	for id in active:
		var e: Dictionary = ents[id]
		if e["k"] != "u":
			continue
		var t := tile_of(e)
		if t.x >= tx and t.x < tx + n and t.y >= ty and t.y < ty + n:
			var f := nearest_free(t)
			e["x"] = f.x * M + M / 2
			e["y"] = f.y * M + M / 2
			e["path"] = []
			_moved.append(id)


## A bridge piece has gone (pulled down or broken): everyone standing on it falls in. They struggle in
## the water for DROWN_SECONDS (nobody can order them or attack them), then go under and drown.
func _drown_on(b: Dictionary) -> void:
	if _n_spawn != null: return _n_spawn.drown_on(self, b)
	var lost := []
	for id in active:
		var u: Dictionary = ents[id]
		if u["k"] == "u" and not u.get("garrisoned", false) and tile_of(u) == Vector2i(b["tx"], b["ty"]) and u["st"] != "drown":
			lost.append(u)
	var per := {}
	for u in lost:
		splash_fx.append({"x": int(u["x"]), "y": int(u["y"]), "tick": tick})
		u["st"] = "drown"
		u["drown_at"] = tick
		u["path"] = []
		u["tgt"] = 0
		u["bq"] = []
		u["prev"] = {}
		if int(u["owner"]) >= 0:
			per[int(u["owner"])] = int(per.get(int(u["owner"]), 0)) + 1
	for o in per:
		emit_event(o, ("%d of your people fell in the river when a bridge went down." % per[o]) if per[o] > 1 \
			else "One of your people fell in the river when a bridge went down.")
	while splash_fx.size() > 30:
		splash_fx.pop_front()


func kill(e: Dictionary) -> void:
	if _n_spawn != null: return _n_spawn.kill(self, e)
	if not ents.has(e["id"]):
		return
	_slot_drop(e["id"])
	ents.erase(e["id"])
	# half a gate can't stand on its own: the other half goes too, once this one is fully removed
	# (killing it in the middle of this left a half-removed gate behind: in `active` but not `ents`)
	var mate = ents.get(int(e.get("pair", 0)))
	if mate != null:
		mate.erase("pair")
		e.erase("pair")
	order.erase(e["id"])
	if e["k"] != "r":
		active.erase(e["id"])
		_own_remove(e)
	_index_remove(e)
	if e["k"] != "u":
		var n := size_of(e)
		_occupy(e["tx"], e["ty"], n, 0)
		if e["k"] == "b" and bdef(e).get("bridge", false) and e["done"]:
			_drown_on(e)     # the piece gives way: whoever was on it falls in and drowns (CON-5)
	if e["k"] == "b" and e.get("garrison", []).size() > 0:
		eject(e)          # the tower falls: the archers climb out
	var rn := ent(int(e.get("ruin", 0)))
	if not rn.is_empty():
		rn["site"] = 0
		if int(rn.get("claim", -1)) == e["owner"] and e["owner"] >= 0:
			rn["claim"] = -1
			recompute(e["owner"])
			emit_event(e["owner"], "Your Outpost fell: you lost the %s (%s)." % [bdef(rn).get("name", ""), bdef(rn).ruin.get("bonus", "")])
	if e["k"] == "b" and e["done"] and e["owner"] >= 0:
		_update_pop()
	if mate != null:
		kill(mate)


## Both halves of a gate: g0 on the first tile, g1 on the second. They're built, upgraded and
## destroyed together; g1 (the one in front) draws the whole wide gate. Returns g0.
func _spawn_gate(slot: int, type: String, tiles: Array, done: bool) -> Dictionary:
	if _n_spawn != null: return _n_spawn.spawn_gate(self, slot, type, tiles, done)
	for t in tiles:
		var w := wall_piece_at(slot, t.x, t.y)
		if not w.is_empty():
			kill(w)
	var g0 := spawn_building(slot, type, tiles[0].x, tiles[0].y, done)
	var g1 := spawn_building(slot, type, tiles[1].x, tiles[1].y, done)
	g0["pair"] = g1["id"]
	g1["pair"] = g0["id"]
	g1["gfront"] = true
	g0["gaxis"] = 0 if tiles[1].x != tiles[0].x else 1
	g1["gaxis"] = g0["gaxis"]
	return g0


## A storehouse or Village Center destroyed by an enemy: the enemy carries off its share of the
## owner's stockpile. Each drop-off building holds an equal share of every material it takes in (the
## stock divided by how many finished drop-offs for it the owner has, this one included), times
## game.json "plunder" "share" (1.0 = all of it). The owner loses it, the destroyer gains it.
func _plunder(b: Dictionary) -> void:
	if _n_spawn != null: return _n_spawn.plunder(self, b)
	var by := int(b.get("killer", -1))
	if by < 0 or b["owner"] < 0 or by == b["owner"] or not b["done"] or not is_enemy(by, b["owner"]):
		return
	var drop: Array = bdef(b).get("dropoff", [])
	if drop.is_empty():
		return
	var share := float(D["game"].get("plunder", {}).get("share", 1.0))
	var owner: Dictionary = players[b["owner"]]
	var taker: Dictionary = players[by]
	var got := {}
	for r in drop:
		var stock := int(owner["res"].get(r, 0))
		var n := dropoffs_for(b["owner"], r).size()
		if stock <= 0 or n <= 0:
			continue
		var amt := int(stock * share / n)
		if amt <= 0:
			continue
		owner["res"][r] = stock - amt
		taker["res"][r] = int(taker["res"].get(r, 0)) + amt
		got[r] = amt
	if got.is_empty():
		return
	var pl: Dictionary = taker["stats"].get("plundered", {})
	for r in got:
		pl[r] = int(pl.get(r, 0)) + int(got[r])
	taker["stats"]["plundered"] = pl
	var txt := ", ".join(got.keys().map(func(r): return "%d %s" % [got[r], r]))
	var nm: String = bdef(b).get("name", b["type"])
	emit_event(by, "You plundered their %s: %s!" % [nm, txt])
	emit_event(b["owner"], "The enemy carried off %s from your %s." % [txt, nm])
	var c := center_milli(b)
	loot_fx.append({"x": c.x, "y": c.y, "tick": tick, "text": "+" + txt, "slot": by, "lost": "-" + txt, "from": b["owner"]})
	if loot_fx.size() > 20:
		loot_fx.pop_front()


## The scoreboard: who killed what, who lost what.
func _count_death(t: Dictionary) -> void:
	if _n_spawn != null: return _n_spawn.count_death(self, t)
	var by := int(t.get("killer", -1))
	if t["k"] == "u":
		stat_add(t["owner"], "units_lost")
		if by >= 0 and by != t["owner"]:
			stat_add(by, "troops_killed" if is_military(t) else "villagers_killed")
	elif t["k"] == "b" and t["owner"] >= 0:
		stat_add(t["owner"], "buildings_lost")
		if by >= 0 and by != t["owner"]:
			stat_add(by, "buildings_destroyed")


func _on_complete(b: Dictionary, announce := true) -> void:
	if _n_spawn != null: return _n_spawn.on_complete(self, b, announce)
	b["done"] = true
	_bver += 1
	# finished: now it blocks the way (a bridge piece: now it can be walked on). Anyone standing where
	# it now stands is moved to the nearest free ground (CON-2).
	var n := size_of(b)
	_occupy(b["tx"], b["ty"], n, b["id"])
	if not bdef(b).get("bridge", false) and not bdef(b).get("walkable", false):
		_push_out(b)
	var mate = ents.get(int(b.get("pair", 0)))
	if mate != null and not mate["done"]:
		mate["prog"] = b["prog"]
		_on_complete(mate, false)
	if announce:
		stat_add(b["owner"], "buildings_built")
	b["hp"] = max_hp(b)
	var d: Dictionary = bdef(b)
	# an Outpost finished beside a ruin: its bonus is yours while the outpost stands
	var rn := ent(int(b.get("ruin", 0)))
	if not rn.is_empty() and b["owner"] >= 0:
		rn["claim"] = b["owner"]
		recompute(b["owner"])
		emit_event(b["owner"], "Your Outpost claimed the %s: %s." % [bdef(rn).get("name", ""), bdef(rn).ruin.get("bonus", "")])
	if d.has("resource"):
		b["amount"] = int(round(stat(b, "resource_amount", 0)))
	_update_pop_cap(b["owner"])
	if announce and d.get("bridge", false):
		# a bridge is announced once, when its last piece is done
		if _span_done(b):
			emit_event(b["owner"], "%s finished: it can be crossed now." % d.get("name", b["type"]))
	elif announce:
		emit_event(b["owner"], "%s finished." % d.get("name", b["type"]))
	# the Leader who founded a Village Center moves into it and leaves the map: he isn't needed any more
	# (unless more Village Centers are queued for him). A new Leader can still be trained there.
	if d.get("is_capital", false) and b["owner"] >= 0:
		for id in active:
			var u: Dictionary = ents[id]
			if u["k"] == "u" and u["owner"] == b["owner"] and u["st"] == "build" and int(u.get("tgt", 0)) == b["id"] \
					and "leader" in udef(u).get("tags", []) and u.get("bq", []).is_empty():
				u["st"] = "retire"
				u["path"] = []
				emit_event(b["owner"], "Your Leader has settled into the %s." % d.get("name", b["type"]))


## Units standing inside a building that has just been finished (it was walkable while going up)
## step out to the nearest free tile.
func _push_out(b: Dictionary) -> void:
	if _n_spawn != null: return _n_spawn.push_out(self, b)
	# (who might be standing there: the units in the 8x8-tile cells around it, and those that have
	# appeared or been put somewhere since the cells were last filled. Not every unit on the map: with
	# thousands of them that was a pause each time a building was finished.)
	var n := size_of(b)
	var near := {}
	for gy in range((b["ty"] - 3) / CELL - (1 if b["ty"] < 3 else 0), (b["ty"] + n + 3) / CELL + 1):
		for gx in range((b["tx"] - 3) / CELL - (1 if b["tx"] < 3 else 0), (b["tx"] + n + 3) / CELL + 1):
			for id in _grid.get(Vector2i(gx, gy), []):
				near[id] = true
	for id in _moved:
		near[id] = true
	var x0: int = b["tx"] * M
	var y0: int = b["ty"] * M
	var x1: int = (b["tx"] + n) * M
	var y1: int = (b["ty"] + n) * M
	for id in near:
		var u = ents.get(id)
		if u == null or u["k"] != "u" or u.get("garrisoned", false):
			continue
		if u["x"] < x0 or u["y"] < y0 or u["x"] >= x1 or u["y"] >= y1:
			continue
		var t := tile_of(u)
		var to := nearest_free(t, 12, u["owner"])
		if to == t:
			continue
		u["x"] = to.x * M + M / 2
		u["y"] = to.y * M + M / 2
		u["path"] = []
		_moved.append(id)


## A building finished: its owner's house room, counted again from their buildings alone (who lives
## where hasn't changed; the full count below, of everyone on the map, comes round every second).
func _update_pop_cap(slot: int) -> void:
	if _n_spawn != null: return _n_spawn.update_pop_cap(self, slot)
	if slot < 0:
		return
	var cap := 0
	for id in buildings_of(slot):
		var e = ents.get(id)
		if e != null and e["done"]:
			cap += int(stat(e, "pop_provided", 0))
	players[slot]["pop_cap"] = mini(cap, max_pop)


func _update_pop() -> void:
	if _n_spawn != null: return _n_spawn.update_pop(self)
	# (counted into plain arrays, one entry per player, and written to the players at the end; what one
	# of a kind counts for, or a building provides, is looked up once per player and kind)
	var np := players.size()
	var pop: Array = []
	pop.resize(np)
	pop.fill(0)
	var cap: Array = []
	cap.resize(np)
	cap.fill(0)
	var memo := []
	var bmemo := []
	for p in players:
		memo.append({})
		bmemo.append({})
	for id in active:
		var e: Dictionary = ents[id]
		var o: int = e["owner"]
		if o < 0:
			continue
		var k: String = e["k"]
		if k == "u":
			if e.has("slave"):              # a slave takes 1 house room
				pop[o] += 1
			else:
				var m: Dictionary = memo[o]
				var v = m.get(e["type"])
				if v == null:
					v = int(stat(e, "pop", 1))
					m[e["type"]] = v
				pop[o] += v
		elif k == "b" and e["done"]:
			var bm: Dictionary = bmemo[o]
			var c = bm.get(e["type"])
			if c == null:
				c = int(stat(e, "pop_provided", 0))
				bm[e["type"]] = c
			cap[o] += c
			for u in e.get("garrison", []):
				pop[o] += int(stat(u, "pop", 1))
	for p in players:
		p["pop"] = pop[p["slot"]]
		p["pop_cap"] = cap[p["slot"]]
	var mx := max_pop
	for p in players:
		p["pop_cap"] = mini(p["pop_cap"], mx)
