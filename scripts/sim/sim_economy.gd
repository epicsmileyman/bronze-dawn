extends "res://scripts/sim/sim_combat.gd"
## Gathering, carrying back, farms and their claims, building sites.


func _gather_ticks(e: Dictionary, rtype: String) -> int:
	if _n_economy != null: return _n_economy.gather_ticks(self, e, rtype)
	var rate := stat(e, "gather_rate", 1) * stat(e, "gather_" + rtype, 1) * cold_mul(e, "gather")
	return maxi(1, int(round(TPS / maxf(rate, 0.05))))


func _is_gatherable(e: Dictionary, t: Dictionary) -> bool:
	if _n_economy != null: return _n_economy.is_gatherable(self, e, t)
	if t.is_empty():
		return false
	if t["k"] == "r":
		return true
	return t["k"] == "b" and t["done"] and t["owner"] == e["owner"] and has_food_left(t) and has_room(t, e)


## A field with food in it. Farms marked "infinite" never run out.
func has_food_left(t: Dictionary) -> bool:
	if _n_economy != null: return _n_economy.has_food_left(self, t)
	if not bdef(t).has("resource"):
		return false
	return bdef(t).resource.get("infinite", false) or t["amount"] > 0


## Farms (anything with max_workers) only take that many villagers. Villagers already working
## there keep their place; newcomers get in only if there's a free spot.
func has_room(b: Dictionary, e: Dictionary) -> bool:
	if _n_economy != null: return _n_economy.has_room(self, b, e)
	var mw := int(bdef(b).get("max_workers", 0))
	if mw <= 0:
		return true
	var lst: Array = claims.get(b["id"], [])
	var i := lst.find(e["id"])
	return i < mw if i >= 0 else lst.size() < mw


func _claim(b: Dictionary, e: Dictionary) -> void:
	if _n_economy != null: return _n_economy.claim(self, b, e)
	if b["k"] != "b":
		return
	if not claims.has(b["id"]):
		claims[b["id"]] = []
	if not e["id"] in claims[b["id"]]:
		claims[b["id"]].append(e["id"])


## Villagers on their way to or working at a building, for the hover display.
func workers_at(b: Dictionary) -> Array:
	var out := []
	if b["done"]:
		out = claims.get(b["id"], []).duplicate()
	else:
		for id in active:
			var u: Dictionary = ents[id]
			if u["k"] == "u" and u["st"] == "build" and u["tgt"] == b["id"]:
				out.append(id)
	return out


func _rtype(t: Dictionary) -> String:
	if _n_economy is RefCounted: return _n_economy.rtype(self, t)      # (declared types only: see stat() in sim_base.gd)
	var k: String = t["k"]
	if k == "r":
		return t["rtype"]
	return str(bdef(t).resource.get("type", "food"))


func _do_gather(e: Dictionary) -> void:
	if _n_economy != null: return _n_economy.do_gather(self, e)
	# the tree being worked (or walked to) has caught fire: drop it and go for another (or just get away)
	if disaster.has("burning") and disaster["burning"].has(e["tgt"]) and ents.has(e["tgt"]):
		var ft: Dictionary = ents[e["tgt"]]
		e["timer"] = 0
		e["fire_at"] = [ft["tx"], ft["ty"], tick + FIRE_AVOID * TPS]     # (no trees near it for a while)
		_give_up_target(e, ft, _rtype(ft))
		if e["st"] == "idle":
			var away := tile_of(e) - Vector2i(ft["tx"], ft["ty"])
			if away == Vector2i.ZERO:
				away = Vector2i(1, 0)
			var n := maxi(absi(away.x), absi(away.y))
			e["st"] = "move"
			set_path(e, tile_of(e) + Vector2i(away.x * 6 / n, away.y * 6 / n))
		return
	# (read once: this runs for every gatherer every tick)
	var tgt = e["tgt"]
	var timer: int = e["timer"]
	var path: Array = e["path"]
	# on the way there along a planned route: just walk (arrival is checked when the route ends)
	var going_on := false
	if timer == 0:
		var pi: int = e["pi"]
		if pi > 0 and pi < path.size() and ents.has(tgt):
			step_move(e)
			return
		# mid-load at the same tree / bush / pit / field: just keep working, item after item, until the
		# load's full (everything about the job was checked when the load started: see e.cont below)
		# (e.cont: the item just finished on the previous tick at this very target)
		going_on = int(e.get("cont", 0)) == tgt and int(e.get("cont_t", -9)) == tick - 1
	if path.is_empty() and (timer > 0 or going_on):
		var w = ents.get(tgt)
		if w != null:
			if int(w.get("dz", 0)) > tick:
				e["act_tick"] = tick       # a flooded field, or locusts on it: nothing to pick
				return
			if not w.get("alive", false):
				var gt := int(e.get("gt", 10))
				if timer + 1 < gt or going_on or e.get("rt") != null:
					timer += 1
					e["timer"] = timer
					e["act_tick"] = tick
					if timer < gt:
						return
					_gathered_one(e, w)
					return
	var t := ent(e["tgt"])
	if not _is_gatherable(e, t):
		if not _retarget(e, _job_t(e, "food")):
			e["st"] = "return" if e["carry_n"] > 0 else "idle"
			e["path"] = []
		if _pf_on:
			_pf_want.append(e)
		return
	_claim(t, e)
	var rtype := _rtype(t)
	e["gather_t"] = rtype
	var cap := carry_cap(e, t, rtype)
	if t["k"] == "b" and bdef(t).get("resource", {}).has("carry"):
		cap = mini(cap, int(bdef(t).resource.carry))     # a farmer brings in a smaller load
	if e["carry_n"] > 0 and e["carry_t"] != rtype:
		e["st"] = "return"
		e["path"] = []
		if _pf_on:
			_pf_want.append(e)
		return
	if e["carry_n"] >= cap:
		e["st"] = "return"
		e["path"] = []
		if _pf_on:
			_pf_want.append(e)
		return
	# a live animal is hunted from a distance first, then butchered up close
	var hunting: bool = t["k"] == "r" and t.get("alive", false)
	# already standing at it and working: no need to measure the distance again
	var working: bool = e["timer"] > 0 and e["path"].is_empty() and not hunting
	if not working and dist_to(e, t) > (HUNT_RANGE if hunting else REACH):
		# not there yet: the ticks spent here with no route left to walk (standing at the end of a way
		# that doesn't reach it: walled in by buildings, trees or water) are counted; GATHER_GIVE_UP
		# seconds of that and the villager gives this one up and takes another
		if int(e.get("gw", 0)) != int(e["tgt"]):
			e["gw"] = e["tgt"]
			e["gw_n"] = 0
		if e["pi"] >= e["path"].size() or e["pi"] == 0:
			e["gw_n"] = int(e["gw_n"]) + 1
			if int(e["gw_n"]) >= GATHER_GIVE_UP * TPS:
				_give_up_target(e, t, rtype)
				return
		_move_near(e, t)
		return
	e["gw_n"] = 0
	e["path"] = []
	e["act_tick"] = tick
	var tc := center_milli(t)
	# where this villager works: after a trip to the drop-off they look for more around here,
	# not around the Village Center (a used-up bush, a field taken by someone else...)
	e["wx"] = tc.x
	e["wy"] = tc.y
	if t["k"] == "b":
		e["field"] = t["id"]
	if (tc.x - e["x"]) - (tc.y - e["y"]) != 0:
		e["face"] = 1 if (tc.x - e["x"]) - (tc.y - e["y"]) > 0 else -1
	if int(t.get("dz", 0)) > tick:
		return          # a flooded field, or locusts on it: the farmer waits for it to come back
	if e["timer"] == 0:
		e["gt"] = _gather_ticks(e, rtype)   # worked out once per load, not every tick
		if t["k"] == "b":
			var mul := stat(t, "farm_rate", 1.0) * (soil_mul(int(t["soil"])) if t.has("soil") else 1.0) \
				* float(bdef(t).resource.get("rate", 1.0))     # farms: how fast fields grow (buildings.json)
			e["gt"] = maxi(1, int(round(e["gt"] / maxf(mul, 0.05))))
	e["timer"] += 1
	if hunting:
		if e["timer"] >= TPS * 2:
			e["timer"] = 0
			shots.append([Vector2i(e["x"], e["y"]), center_milli(t), tick])
			_wound_beast(t, e)
		return
	# what this load is (so the next items can skip all the checks above)
	e["rt"] = rtype
	e["cap"] = cap
	if e["timer"] >= int(e.get("gt", 10)):
		_gathered_one(e, t)


## How many pieces of this material a villager can carry home: their carrying capacity ("carry", a
## weight) divided by how heavy one piece is (game.json "carry_weights"; meat from a hunt brings its
## hide too). Weights are worked in tenths so it stays whole numbers on every computer.
func carry_cap(e: Dictionary, t: Dictionary, rtype: String) -> int:
	if _n_economy != null: return _n_economy.carry_cap(self, e, t, rtype)
	var w: Dictionary = D["game"].get("carry_weights", {})
	var cap10 := int(round(stat(e, "carry", 20) * 10))
	var piece := int(round(float(w.get(rtype, 1)) * 10))
	if t["k"] == "r" and D["resources"].get(t["type"], {}).get("huntable", false):
		piece += int(round(float(w.get("hide", 0)) * 10))
	return maxi(1, cap10 / maxi(1, piece))


## A spear hits a wild animal. Small game drops at once; big game takes a few (resources.json "hp").
## Animals with "aggressive" turn on whoever hurt them: they charge, gore, and calm down once left alone.
func _wound_beast(t: Dictionary, hunter: Dictionary) -> void:
	if _n_economy != null: return _n_economy.wound_beast(self, t, hunter)
	t["hp"] -= 1
	t["hurt"] = tick
	if t["hp"] > 0:
		var ag: Dictionary = D["resources"].get(t["type"], {}).get("aggressive", {})
		if ag.is_empty():
			return
		if not t.has("ax"):
			var c := center_milli(t)
			t["ax"] = c.x
			t["ay"] = c.y
		t["angry"] = hunter["id"]
		t["calm_at"] = tick + int(float(ag.get("calm", 6)) * TPS)
		if not _beasts.has(t["id"]):
			_beasts.append(t["id"])
		return
	t["alive"] = false
	_settle_beast(t)


## Angry animals: run at the one who hurt them and gore them; once that one is gone, dead, far from
## the animal's grazing spot, or has left it alone a while, it walks back and grazes again.
func _update_beasts() -> void:
	if _n_economy != null: return _n_economy.update_beasts(self)
	for id in _beasts.duplicate():
		var b = ents.get(id)
		if b == null or not b.get("alive", false) or not b.has("ax"):
			_beasts.erase(id)
			continue
		var ag: Dictionary = D["resources"][b["type"]].get("aggressive", {})
		var home := Vector2i(b["tx"] * M + M / 2, b["ty"] * M + M / 2)
		var foe = ents.get(int(b.get("angry", 0)))
		var leash := int(ag.get("leash", 8)) * M
		var chasing: bool = foe != null and foe["k"] == "u" and foe["hp"] > 0 and tick < int(b["calm_at"]) \
			and _dist_pt(home, foe) <= leash
		var goal: Vector2i = Vector2i(foe["x"], foe["y"]) if chasing else home
		var dx: int = goal.x - int(b["ax"])
		var dy: int = goal.y - int(b["ay"])
		var d := isqrt(dx * dx + dy * dy)
		var reach := 560 if chasing else 0
		if d > reach + (40 if chasing else 0):
			var spd := int(float(ag.get("speed", 1.6)) * M / TPS)
			if not chasing:
				spd = spd * 2 / 3          # trots back
			var s := mini(spd, d - reach)
			var nx: int = int(b["ax"]) + dx * s / d
			var ny: int = int(b["ay"]) + dy * s / d
			if not chasing or (inb(nx / M, ny / M) and terrain[idx(nx / M, ny / M)] != 3):
				b["ax"] = nx
				b["ay"] = ny
			if dx - dy != 0:
				b["face"] = 1 if dx - dy > 0 else -1
			if not chasing and d - s <= 2:
				b.erase("ax")
				b.erase("ay")
				b.erase("angry")
				b.erase("calm_at")
				_beasts.erase(id)
		elif not chasing:
			# already standing on its own spot (it was charged back to exactly here): settle down
			b.erase("ax")
			b.erase("ay")
			b.erase("angry")
			b.erase("calm_at")
			_beasts.erase(id)
		elif tick >= int(b.get("gore_at", 0)):
			b["gore_at"] = tick + int(float(ag.get("rate", 1.5)) * TPS)
			b["gored"] = tick
			foe["hp"] -= int(ag.get("damage", 3))
			foe["hurt"] = tick
			if foe["hp"] <= 0 and not dying.has(foe["id"]):
				dying[foe["id"]] = true


## A wild animal falls where it stood: if it was out of its spot, the carcass moves to that tile (if
## free) so butchering happens where the body lies.
func _settle_beast(t: Dictionary) -> void:
	if _n_economy != null: return _n_economy.settle_beast(self, t)
	_beasts.erase(t["id"])
	if not t.has("ax"):
		return
	var nt := Vector2i(int(t["ax"]) / M, int(t["ay"]) / M)
	t.erase("ax")
	t.erase("ay")
	t.erase("angry")
	if nt == Vector2i(t["tx"], t["ty"]) or not inb(nt.x, nt.y) or terrain[idx(nt.x, nt.y)] == 3 or occ[idx(nt.x, nt.y)] != 0:
		return
	_index_remove(t)
	_occupy(t["tx"], t["ty"], 1, 0)
	t["tx"] = nt.x
	t["ty"] = nt.y
	_occupy(t["tx"], t["ty"], 1, t["id"])
	_index_add(t)
	_nudge_units(t["tx"], t["ty"], 1)


## The material a villager is working on: what they were last gathering (or sent to gather), else
## what they carry. (Their load alone could be from an older job, or empty.)
func _job_t(e: Dictionary, fallback: String) -> String:
	if _n_economy != null: return _n_economy.job_t(self, e, fallback)
	var g := str(e.get("gather_t", ""))
	if g != "":
		return g
	return e["carry_t"] if e["carry_t"] != "" else fallback


## One item gathered (a piece of fruit, a log, a lump of clay...). With room for more the villager
## carries straight on at the same spot (e.cont); with a full load they head for the drop-off.
func _gathered_one(e: Dictionary, t: Dictionary) -> void:
	if _n_economy != null: return _n_economy.gathered_one(self, e, t)
	e["timer"] = 0
	e["carry_t"] = str(e.get("rt", "food"))
	e["carry_n"] += 1
	if t["k"] == "r" and D["resources"].get(t["type"], {}).get("huntable", false):
		e["hides"] = int(e.get("hides", 0)) + 1     # meat from a hunt: its hide comes home too
	if e["carry_n"] >= int(e.get("cap", 10)):
		e["cont"] = 0
		e["st"] = "return"
		e["path"] = []
		if _pf_on:
			_pf_want.append(e)          # (asks for a way home next step: worked out ahead, sim_move._pf_ahead)
	else:
		e["cont"] = t["id"]
		e["cont_t"] = tick
	# permanent farms never run down
	if t["k"] == "b" and bdef(t).resource.get("infinite", false):
		return
	t["amount"] -= 1
	if t["amount"] <= 0:
		if t["k"] == "b":
			emit_event(t["owner"], "A farm ran out of food.")
		e["cont"] = 0
		kill(t)


func _retarget(e: Dictionary, rtype: String) -> bool:
	if _n_economy != null: return _n_economy.retarget(self, e, rtype)
	# a farmer goes back to their own field whenever there's room on it
	var field := ent(int(e.get("field", 0)))
	var skips: bool = not e.get("gskip", []).is_empty()
	if not field.is_empty() and _rtype(field) == rtype and _is_gatherable(e, field) and not (skips and _skipped(e, field)):
		e["tgt"] = field["id"]
		e["path"] = []
		_claim(field, e)
		return true
	# otherwise: what's nearest a drop-off (shortest trips home), then the nearest of the kind around
	# where they were working (then around where they are)
	var best := {}
	if int(e.get("field", 0)) == 0:
		var nd := resource_near_dropoff(e["owner"], rtype, Vector2i(e["x"], e["y"]), RETARGET_RADIUS)
		if not nd.is_empty() and _dist_pt(Vector2i(e["x"], e["y"]), nd) <= RETARGET_RADIUS * M and not (skips and _skipped(e, nd)):
			e["tgt"] = nd["id"]
			e["path"] = []
			_claim(nd, e)
			return true
	var origins := [Vector2i(e["x"], e["y"])]
	if e.has("wx"):
		origins.push_front(Vector2i(int(e["wx"]), int(e["wy"])))
	for from in origins:
		best = nearest_resource(from, rtype, RETARGET_RADIUS, func(r): return not _skipped(e, r)) if skips \
			else nearest_resource(from, rtype, RETARGET_RADIUS)
		var best_d := _dist_pt(from, best) if not best.is_empty() else RETARGET_RADIUS * M
		# (the cheap tests first: the kind, then the distance; all of them have to hold either way)
		for t in fields_of(e["owner"]):
			if _rtype(t) != rtype:
				continue
			var d := _dist_pt(from, t)
			if d < best_d and _is_gatherable(e, t) and not (skips and _skipped(e, t)):
				best_d = d
				best = t
		if not best.is_empty():
			break
	if best.is_empty():
		return false
	e["tgt"] = best["id"]
	e["path"] = []
	_claim(best, e)
	return true


## A gatherer gives up a target it couldn't get to (see _do_gather): it is kept out of this villager's
## choices for GATHER_SKIP seconds (e.gskip: [id, until tick, ...], a list replaced, never changed in
## place) and another of the kind is taken; none: it goes home with what it carries, or stands idle.
func _give_up_target(e: Dictionary, t: Dictionary, rtype: String) -> void:
	if _n_economy != null: return _n_economy.give_up_target(self, e, t, rtype)
	var keep := []
	var old: Array = e.get("gskip", [])
	for i in range(0, old.size() - 1, 2):
		if int(old[i + 1]) > tick and keep.size() < 14:
			keep.append(int(old[i]))
			keep.append(int(old[i + 1]))
	keep.append(int(t["id"]))
	keep.append(tick + GATHER_SKIP * TPS)
	e["gskip"] = keep
	e["gw_n"] = 0
	if t["k"] == "b" and claims.has(t["id"]):
		claims[t["id"]].erase(e["id"])
	if int(e.get("field", 0)) == int(t["id"]):
		e["field"] = 0
	if not _retarget(e, rtype):
		e["st"] = "return" if e["carry_n"] > 0 else "idle"
		e["path"] = []


## nearest_resource(from, rtype, r) leaving out what e has given up on lately (for the native _retarget).
func _nearest_unskipped(from: Vector2i, rtype: String, r: int, e: Dictionary) -> Dictionary:
	return nearest_resource(from, rtype, r, func(t): return not _skipped(e, t))


## Whether e has given up on t lately (see _give_up_target).
func _skipped(e: Dictionary, t: Dictionary) -> bool:
	if _n_economy != null: return _n_economy.skipped(self, e, t)
	if disaster.has("burning") and disaster["burning"].has(t["id"]):
		return true         # (a tree on fire)
	var fa: Array = e.get("fire_at", [])
	if fa.size() == 3 and int(fa[2]) > tick and t["k"] == "r" and absi(int(t["tx"]) - int(fa[0])) <= FIRE_AVOID_TILES \
			and absi(int(t["ty"]) - int(fa[1])) <= FIRE_AVOID_TILES:
		return true         # (a tree next to one that caught fire: it is likely to burn next)
	var sk: Array = e.get("gskip", [])
	for i in range(0, sk.size() - 1, 2):
		if int(sk[i]) == int(t["id"]) and int(sk[i + 1]) > tick:
			return true
	return false


func _dist_pt(from: Vector2i, t: Dictionary) -> int:
	if _n_economy != null: return _n_economy.dist_pt(self, from, t)
	var c := center_milli(t)
	return isqrt((c.x - from.x) * (c.x - from.x) + (c.y - from.y) * (c.y - from.y))


func _do_return(e: Dictionary) -> void:
	if _n_economy != null: return _n_economy.do_return(self, e)
	# carrying it home along a planned route: just walk (the drop-off is checked when the route ends)
	if e["carry_n"] > 0 and e["pi"] < e["path"].size() and e["pi"] > 0 and ents.has(int(e.get("drop", 0))):
		step_move(e)
		return
	if e["carry_n"] <= 0:
		e["st"] = "gather" if _is_gatherable(e, ent(e["tgt"])) else "idle"
		return
	# re-pick the nearest drop-off only now and then (or when the old one is gone)
	var drop := ent(e.get("drop", 0))
	if drop.is_empty() or not drop["done"] or (tick + e["id"]) % 20 == 0 or not e["carry_t"] in bdef(drop).get("dropoff", []):
		# nowhere to go yet: only look again every second
		if e.get("waiting", false) and (tick + e["id"]) % TPS != 0:
			return
		drop = {}
		var bd := 1 << 60
		for b in dropoffs_for(e["owner"], e["carry_t"]):
			var d := dist_to(e, b)
			if d < bd:
				bd = d
				drop = b
		e["drop"] = drop.get("id", 0)
	var best_d := dist_to(e, drop) if not drop.is_empty() else 0
	if drop.is_empty():
		# keep the load and wait: as soon as a Village Center (or other drop-off) is finished,
		# they carry it there and go back to work
		e["path"] = []
		if not e.get("waiting", false):
			e["waiting"] = true
			var p: Dictionary = players[e["owner"]]
			if tick - int(p.get("warned_drop", -1000)) > 30 * TPS:
				p["warned_drop"] = tick
				emit_event(e["owner"], "Villagers have nowhere to drop off %s. Build a Village Center!" % e["carry_t"])
		return
	e["waiting"] = false
	if best_d > REACH:
		_move_near(e, drop)
		return
	players[e["owner"]]["res"][e["carry_t"]] = players[e["owner"]]["res"].get(e["carry_t"], 0) + e["carry_n"]
	stat_res(e["owner"], "gathered", e["carry_t"], e["carry_n"])
	if e["carry_t"] == "food":
		players[e["owner"]]["food_in"] += e["carry_n"]
		# hides from hunted animals come back as leather (counted per piece of meat in the load,
		# so a load topped up with berries still brings its hides)
		var hides := int(e.get("hides", 0))
		if hides > 0:
			var per := int(D["game"].get("leather_per_food", 3))
			players[e["owner"]]["res"]["leather"] = players[e["owner"]]["res"].get("leather", 0) + (hides + per - 1) / per
			stat_res(e["owner"], "made", "leather", (hides + per - 1) / per)
	var rt: String = e["carry_t"]
	e["carry_n"] = 0
	e["hides"] = 0
	e["path"] = []
	if _is_gatherable(e, ent(e["tgt"])) or _retarget(e, rt):
		e["st"] = "gather"
		if _pf_on:
			_pf_want.append(e)
	else:
		e["st"] = "idle"
		e.erase("wx")


## An unfinished building of this unit's owner.
func _is_site(e: Dictionary, t: Dictionary) -> bool:
	if _n_economy != null: return _n_economy.is_site(self, e, t)
	return not t.is_empty() and t["k"] == "b" and t["owner"] == e["owner"] and not t["done"]


## Move on to the next site in the build list. False when the list is empty.
func _next_site(e: Dictionary) -> bool:
	if _n_economy != null: return _n_economy.next_site(self, e)
	var q: Array = e.get("bq", [])
	while q.size() > 0:
		var nxt := ent(int(q.pop_front()))
		if _is_site(e, nxt):
			e["tgt"] = nxt["id"]
			e["path"] = []
			return true
	return false


## Working a workshop (JOB-1: the kiln): while a villager is there, it turns stored materials into goods,
## a batch at a time (bricks: 20 clay + 5 wood -> 10 bricks every 6 s), for as long as there are
## materials. With nobody working it, it makes nothing. The batch in hand stays with the building.
func _do_craft(e: Dictionary) -> void:
	if _n_economy != null: return _n_economy.do_craft(self, e)
	var t := ent(e["tgt"])
	if t.is_empty() or t["k"] != "b" or t["owner"] != e["owner"] or not t["done"] or not bdef(t).has("crafts"):
		e["st"] = "idle"
		return
	if not has_room(t, e):
		e["st"] = "idle"
		return
	if dist_to(e, t) > REACH:
		_move_near(e, t)
		return
	e["path"] = []
	var crafts: Dictionary = bdef(t).crafts
	var what: String = str(crafts.keys()[0])
	var cd: Dictionary = crafts[what]
	if not t.get("cbatch", false):
		var cost: Dictionary = cd.get("cost", {})
		if not can_afford(e["owner"], cost):
			t["cwait"] = true          # (shown on the panel: waiting for materials)
			return
		pay(e["owner"], cost)
		t["cbatch"] = true
		t["cprog"] = 0
		t["cwait"] = false
	e["act_tick"] = tick          # (working: the animation and sounds go)
	t["ctick"] = tick             # (the kiln is firing: its worker is inside, fire and smoke show)
	t["cprog"] = int(t.get("cprog", 0)) + 1
	if t["cprog"] >= int(round(float(cd.get("time", 6)) * TPS)):
		players[e["owner"]]["res"][what] = int(players[e["owner"]]["res"].get(what, 0)) + int(cd.get("amount", 10))
		stat_res(e["owner"], "made", what, int(cd.get("amount", 10)))
		t["cbatch"] = false
		t["cprog"] = 0


## A wall (or bridge) dragged out in one go is one job (CON-3): when a builder's own list runs out, it
## goes on to the nearest piece of the same job still to be built, until the whole job is done.
func _next_in_job(e: Dictionary) -> bool:
	if _n_economy != null: return _n_economy.next_in_job(self, e)
	var job := int(e.get("bjob", 0))
	if job == 0:
		return false
	var best := {}
	var bd := 1 << 62
	for id in buildings_of(e["owner"]):
		var b: Dictionary = ents[id]
		if int(b.get("job", 0)) != job or not _is_site(e, b):
			continue
		var c := center_milli(b)
		var d: int = (c.x - int(e["x"])) ** 2 + (c.y - int(e["y"])) ** 2
		if d < bd:
			bd = d
			best = b
	if best.is_empty():
		e["bjob"] = 0
		return false
	e["tgt"] = best["id"]
	e["path"] = []
	return true


func _do_build(e: Dictionary) -> void:
	if _n_economy != null: return _n_economy.do_build(self, e)
	var t := ent(e["tgt"])
	if not _is_site(e, t) and (_next_site(e) or _next_in_job(e)):
		return
	if _is_site(e, t):
		e["bjob"] = int(t.get("job", 0))
	if t.is_empty() or t["k"] != "b" or t["owner"] != e["owner"]:
		e["st"] = "idle"
		return
	if t["done"]:
		if bdef(t).has("resource") and _is_gatherable(e, t):
			e["st"] = "gather"
			e["timer"] = 0
		elif bdef(t).has("dropoff"):
			e["st"] = "idle"
			if _retarget(e, "wood"):
				e["st"] = "gather"
		else:
			e["st"] = "idle"
		e["path"] = []
		return
	if dist_to(e, t) > REACH:
		_move_near(e, t)
		return
	e["path"] = []
	e["act_tick"] = tick
	# how much this builder adds each tick, and the site's total and full HP: worked out when they
	# start on a site and refreshed every 2 s (upgrades, the cold), not looked up every tick
	if int(e.get("bsite", 0)) != t["id"] or tick >= int(e.get("brefresh", 0)):
		e["bsite"] = t["id"]
		e["brefresh"] = tick + 20
		e["badd"] = maxi(1, int(round(1000 * stat(e, "build_rate", 1) * cold_mul(e, "build"))))
		e["btotal"] = maxi(1, int(round(stat(t, "build_time", 20) * TPS * 1000)))
		e["bmhp"] = max_hp(t)
	var add: int = e["badd"]
	var total: int = e["btotal"]
	var mhp: int = e["bmhp"]
	t["prog"] += add
	t["hp"] = mini(mhp, t["hp"] + maxi(1, mhp * add / total))
	# a two-piece gate goes up as one: both halves share the work done and the health it has so far
	# (else builders on opposite halves each built their own, and the untouched half sat at 1 HP)
	if t.has("pair"):
		var mate = ents.get(int(t["pair"]))
		if mate != null and not mate["done"]:
			mate["prog"] = t["prog"]
			mate["hp"] = t["hp"]
	if t["prog"] >= total:
		_on_complete(t)
