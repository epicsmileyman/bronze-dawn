extends "res://scripts/sim/sim_commands.gd"
## Seasons, winter cold, eating, famine (hunting, cannibalism) and firewood.


## Spring, summer, autumn, winter, each season_ticks long, round and round. "" when seasons are off.
func season() -> String:
	if season_ticks <= 0:
		return ""
	var order_s: Array = D["game"]["seasons"].get("order", [])
	return str(order_s[(tick / season_ticks + season_shift) % order_s.size()]) if order_s.size() else ""


func season_def() -> Dictionary:
	var sn := season()
	return {} if sn == "" else D["game"]["seasons"]["list"].get(sn, {})


## Ticks until the next season.
func season_left() -> int:
	return 0 if season_ticks <= 0 else season_ticks - tick % season_ticks


## Winter: villagers far from a Village Center, house or Palace of their own get cold.
func _update_cold() -> void:
	if _n_seasons != null: return _n_seasons.update_cold(self)
	var winter: bool = season_def().get("cold", false)
	var reach := int(D["game"].get("seasons", {}).get("warm_radius", 7))
	if disaster.get("active", false) and disaster["id"] == "blizzard":
		reach = maxi(1, int(round(reach * float(disaster_def().get("warm_radius_mul", 1.0)))))
	if not winter:
		# nobody is cold: only worth saying once (not to every villager every second, all year)
		if _cold_set:
			_cold_set = false
			for id in active:
				var e: Dictionary = ents[id]
				if e["k"] == "u" and e.has("cold"):
					e["cold"] = false
		return
	_cold_set = true
	# where it's warm, for each player: every tile within reach of one of their lit homes, as a bit per
	# player on a map of the land. Made again only when a building changes, the reach does (a blizzard)
	# or someone's firewood runs out or comes back (each villager against each home would be 4,800 x 55
	# distance sums a second at the population cap).
	var key := "%d|%d" % [_bver, reach]
	for p in players:
		key += "1" if p.get("no_firewood", false) else "0"
	if key != _warm_key:
		_warm_key = key
		_warm.resize(N * N)
		_warm.fill(0)
		for p in players:
			if p.get("no_firewood", false):
				continue          # no firewood: the homes are cold, nobody gets warm
			var bit: int = 1 << int(p["slot"])
			for bid in buildings_of(p["slot"]):
				var b: Dictionary = ents[bid]
				if not b["done"] or not bdef(b).get("warm", false):
					continue
				var n := size_of(b)
				for y in range(maxi(0, b["ty"] - reach), mini(N, b["ty"] + n + reach)):
					var row := y * N
					for x in range(maxi(0, b["tx"] - reach), mini(N, b["tx"] + n + reach)):
						_warm[row + x] |= bit
	for id in active:
		var e: Dictionary = ents[id]
		if e["k"] != "u" or e["owner"] < 0:
			continue
		var civ = e.get("civ")
		if civ == null:
			civ = "civilian" in udef(e).get("tags", [])
			e["civ"] = civ
		if not civ:
			continue
		e["cold"] = (_warm[clampi(e["y"] / M, 0, N - 1) * N + clampi(e["x"] / M, 0, N - 1)] & (1 << e["owner"])) == 0


## How much a cold villager is slowed at something ("gather", "build", "speed"): 1.0 when warm.
func cold_mul(e: Dictionary, what: String) -> float:
	if not e.get("cold", false):
		return 1.0
	return float(D["game"].get("seasons", {}).get("cold", {}).get(what, 1.0))


func disaster_def() -> Dictionary:
	if disaster.is_empty():
		return {}
	return D["game"].get("disasters", {}).get("list", {}).get(str(disaster["season"]), {})


## Lobby option. At the start of every season (not the first spring) there's a 10% chance
## (game.json "disasters") of that season's disaster some time in the season:
## spring a flood, summer a wildfire, autumn locusts, winter a blizzard.
func _roll_disaster() -> void:
	if _n_seasons != null: return _n_seasons.roll_disaster(self)
	if not disaster.is_empty():
		return
	var sn := season()
	var dd: Dictionary = D["game"]["disasters"].get("list", {}).get(sn, {})
	if dd.is_empty():
		return
	if rand(100) >= int(D["game"]["disasters"].get("chance", 10)):
		return
	# with short seasons (1 or 5 minutes) a disaster is cut down to fit inside its season
	var dur := mini(int(dd.get("duration", 60)) * TPS, season_ticks * 7 / 10)
	var start := tick + season_ticks * (15 + rand(40)) / 100
	start = clampi(start, tick + 1, maxi(tick + 1, tick + season_ticks - dur - TPS))
	disaster = {"id": str(dd["id"]), "season": sn, "start": start, "end": start + dur, "active": false}


## Start one right away (tests).
func force_disaster(sn: String) -> void:
	var dd: Dictionary = D["game"]["disasters"]["list"][sn]
	disaster = {"id": str(dd["id"]), "season": sn, "start": tick + 1, "end": tick + 1 + int(dd.get("duration", 60)) * TPS, "active": false}


func _update_disaster() -> void:
	if _n_seasons != null: return _n_seasons.update_disaster(self)
	if not disaster["active"]:
		if tick >= int(disaster["start"]):
			_start_disaster()
		return
	if tick >= int(disaster["end"]) or (disaster["id"] == "wildfire" and disaster["burning"].is_empty()):
		_end_disaster()
		return
	match disaster["id"]:
		"wildfire":
			if tick % TPS == 0:
				_fire_tick()
		"blizzard":
			if tick % TPS == 0:
				_freeze_slaves()
		"locusts":
			_locust_tick()


func _start_disaster() -> void:
	if _n_seasons != null: return _n_seasons.start_disaster(self)
	var dd := disaster_def()
	disaster["active"] = true
	disaster_n += 1
	disaster["n"] = disaster_n
	match disaster["id"]:
		"flood":
			_start_flood(dd)
		"wildfire":
			if not _start_fire():
				disaster = {}       # no trees left anywhere: nothing burns
				return
		"locusts":
			_start_locusts()
		"blizzard":
			disaster["x"] = N * M / 2
			disaster["y"] = N * M / 2
	for p in players:
		recompute(p["slot"])
		emit_event(p["slot"], "%s! %s" % [dd.get("name", ""), str(dd.get("text", "")).split("\n")[0]])
	_update_cold()


func _end_disaster() -> void:
	if _n_seasons != null: return _n_seasons.end_disaster(self)
	var dd := disaster_def()
	var id: String = disaster["id"]
	var msg := "The %s is over." % str(dd.get("name", "")).to_lower()
	match id:
		"flood":
			var silt := int(dd.get("silt", 0))
			for fid in disaster.get("fields", []):
				var f = ents.get(fid)
				if f != null and f.has("soil"):
					f.soil = mini(100, int(f.soil) + silt)
				if f != null:
					f.erase("dz")
			flood_mask = PackedByteArray()
			msg = "The flood waters drain away, leaving rich silt: the flooded fields' soil is better now."
		"wildfire":
			msg = "The wildfire has burned itself out."
		"locusts":
			msg = "The locusts have moved on."
		"blizzard":
			msg = "The blizzard blows over."
	disaster = {}
	for p in players:
		recompute(p["slot"])
		emit_event(p["slot"], msg)
	_update_cold()


# ---- spring: flood. Land within a few tiles of water goes under; fields there grow nothing.
func _start_flood(dd: Dictionary) -> void:
	if _n_seasons != null: return _n_seasons.start_flood(self, dd)
	var reach := int(dd.get("reach", 3))
	# distance from water (in steps of one tile, diagonals too), two passes over the map
	var big := 1 << 20
	var dist := PackedInt32Array()
	dist.resize(N * N)
	for i in N * N:
		dist[i] = 0 if terrain[i] == 3 else big
	for y in N:
		for x in N:
			var i := y * N + x
			var d := dist[i]
			if x > 0: d = mini(d, dist[i - 1] + 1)
			if y > 0:
				d = mini(d, dist[i - N] + 1)
				if x > 0: d = mini(d, dist[i - N - 1] + 1)
				if x < N - 1: d = mini(d, dist[i - N + 1] + 1)
			dist[i] = d
	for y in range(N - 1, -1, -1):
		for x in range(N - 1, -1, -1):
			var i := y * N + x
			var d := dist[i]
			if x < N - 1: d = mini(d, dist[i + 1] + 1)
			if y < N - 1:
				d = mini(d, dist[i + N] + 1)
				if x < N - 1: d = mini(d, dist[i + N + 1] + 1)
				if x > 0: d = mini(d, dist[i + N - 1] + 1)
			dist[i] = d
	flood_mask = PackedByteArray()
	flood_mask.resize(N * N)
	var any := -1
	for i in N * N:
		if dist[i] > 0 and dist[i] <= reach:
			flood_mask[i] = 1
			if any < 0 or (i * 7919) % 101 == 0:
				any = i
	if any >= 0:
		disaster["x"] = (any % N) * M + M / 2
		disaster["y"] = (any / N) * M + M / 2
	var fields := []
	var pct := int(dd.get("damage_pct", 0))
	for id in active:
		var b: Dictionary = ents[id]
		if b["k"] != "b" or b["owner"] < 0:
			continue
		var n := size_of(b)
		var wet := false
		for yy in range(b["ty"], b["ty"] + n):
			for xx in range(b["tx"], b["tx"] + n):
				if inb(xx, yy) and flood_mask[idx(xx, yy)] != 0:
					wet = true
		if not wet:
			continue
		if bdef(b).has("resource"):
			b["dz"] = int(disaster["end"])
			fields.append(id)
		elif b["done"] and pct > 0:
			b["hp"] = maxi(1, b["hp"] - max_hp(b) * pct / 100)
	disaster["fields"] = fields


func flooded(tx: int, ty: int) -> bool:
	return not flood_mask.is_empty() and inb(tx, ty) and flood_mask[idx(tx, ty)] != 0


# ---- summer: wildfire. Starts in a wood and spreads from tree to tree.
func _trees_near(tx: int, ty: int, r: int) -> Array:
	if _n_seasons != null: return _n_seasons.trees_near(self, tx, ty, r)
	var out := []
	var cells: Dictionary = _rgrid.get("wood", {})
	for gy in range(floori(float(ty - r) / CELL), floori(float(ty + r) / CELL) + 1):
		for gx in range(floori(float(tx - r) / CELL), floori(float(tx + r) / CELL) + 1):
			for id in cells.get(Vector2i(gx, gy), []):
				var t = ents.get(id)
				if t != null and absi(t["tx"] - tx) <= r and absi(t["ty"] - ty) <= r:
					out.append(id)
	return out


func _start_fire() -> bool:
	if _n_seasons != null: return _n_seasons.start_fire(self)
	var cells: Dictionary = _rgrid.get("wood", {})
	var keys := cells.keys().filter(func(k): return cells[k].size() > 0)
	if keys.is_empty():
		return false
	# a proper wood: the largest clump of trees (trees within spread range of each other) that has a tree
	# at least FIRE_CLEAR tiles from every Village Center; it starts at that clump's densest such tree
	# (a fire that starts in a town's own woodlot is a lottery: one town loses a third of its villagers;
	# one on a forest's edge, a few lone trees, just fizzles out)
	var caps := []
	for id in active:
		var b: Dictionary = ents[id]
		if b["k"] == "b" and bdef(b).get("is_capital", false):
			caps.append(center_milli(b))
	var ids := []
	for k in keys:
		ids.append_array(cells[k])
	ids.sort()
	var at := {}        # tile -> tree id
	for id in ids:
		var t: Dictionary = ents[id]
		at[Vector2i(t["tx"], t["ty"])] = id
	var sr := int(disaster_def().get("spread_range", 2))
	var comp := {}      # tree id -> its clump's number
	var comp_n := []    # clump number -> trees in it
	for id in ids:
		if comp.has(id):
			continue
		var cn := comp_n.size()
		comp[id] = cn
		var todo := [id]
		var n := 0
		while not todo.is_empty():
			var t: Dictionary = ents[todo.pop_back()]
			n += 1
			for dy in range(-sr, sr + 1):
				for dx in range(-sr, sr + 1):
					var o = at.get(Vector2i(t["tx"] + dx, t["ty"] + dy))
					if o != null and not comp.has(o):
						comp[o] = cn
						todo.append(o)
		comp_n.append(n)
	var best := 0
	var best_n := -1
	var best_c := -1
	for id in ids:
		var t: Dictionary = ents[id]
		var tc := Vector2i(t["tx"] * M + M / 2, t["ty"] * M + M / 2)
		var near_town := false
		for c in caps:
			if (c.x - tc.x) * (c.x - tc.x) + (c.y - tc.y) * (c.y - tc.y) < FIRE_CLEAR * FIRE_CLEAR * M * M:
				near_town = true
				break
		if near_town:
			continue
		var cs: int = comp_n[comp[id]]
		if cs < best_c:
			continue
		var n := _trees_near(t["tx"], t["ty"], 2).size()
		if cs > best_c or n > best_n:
			best_c = cs
			best_n = n
			best = id
	if best_n < 0:
		return false        # (no wood far enough from every town this time: no fire)
	var first: Dictionary = ents[best]
	disaster["burning"] = {best: tick}
	disaster["lit"] = 1
	disaster["x"] = first["tx"] * M + M / 2
	disaster["y"] = first["ty"] * M + M / 2
	return true


func _fire_tick() -> void:
	if _n_seasons != null: return _n_seasons.fire_tick(self)
	var dd := disaster_def()
	var burn := int(dd.get("burn_seconds", 14)) * TPS
	var burning: Dictionary = disaster["burning"]
	var bdps := int(dd.get("building_dps", 5))
	var udps := int(dd.get("unit_dps", 3))
	var spread := tick % (2 * TPS) == 0
	var new_fire := []
	for id in burning.keys():
		var t = ents.get(id)
		if t == null:
			burning.erase(id)        # chopped down meanwhile
			continue
		if tick - int(burning[id]) >= burn:
			burning.erase(id)
			scorch.append({"x": t["tx"], "y": t["ty"], "tick": tick})
			kill(t)
			continue
		# heat: buildings right next to it, anyone standing in it
		var key := Vector2i(t["tx"] / CELL, t["ty"] / CELL)
		for gy in range(key.y - 1, key.y + 2):
			for gx in range(key.x - 1, key.x + 2):
				for bid in _bgrid.get(Vector2i(gx, gy), []):
					var b = ents.get(bid)
					if b == null or b["owner"] < 0 or dying.has(bid):
						continue
					var n := size_of(b)
					if t["tx"] >= b["tx"] - 1 and t["tx"] <= b["tx"] + n and t["ty"] >= b["ty"] - 1 and t["ty"] <= b["ty"] + n:
						b["hp"] -= bdps
						if b["hp"] <= 0:
							dying[bid] = true
				for uid in _grid.get(Vector2i(gx, gy), []):
					var u = ents.get(uid)
					if u == null or dying.has(uid):
						continue
					if absi(u["x"] - (t["tx"] * M + M / 2)) <= M and absi(u["y"] - (t["ty"] * M + M / 2)) <= M:
						u["hp"] -= udps
						if u["hp"] <= 0:
							dying[uid] = true
		if spread and int(disaster["lit"]) < int(dd.get("max_trees", 70)) and rand(100) < int(dd.get("spread_chance", 30)):
			var near := _trees_near(t["tx"], t["ty"], int(dd.get("spread_range", 2))).filter(func(n): return not burning.has(n) and not new_fire.has(n))
			if near.size() > 0:
				new_fire.append(near[rand(near.size())])
	for id in new_fire:
		burning[id] = tick
		disaster["lit"] = int(disaster["lit"]) + 1


# ---- autumn: locusts. A swarm flies from field to field and strips them.
func _start_locusts() -> void:
	if _n_seasons != null: return _n_seasons.start_locusts(self)
	# comes in from a random edge of the map
	var side := rand(4)
	var along := rand(N) * M
	var edge: Vector2i = [Vector2i(along, 0), Vector2i(N * M - 1, along), Vector2i(along, N * M - 1), Vector2i(0, along)][side]
	disaster["x"] = edge.x
	disaster["y"] = edge.y
	disaster["hover"] = 0
	disaster["visited"] = []
	_locust_target()


func _locust_target() -> void:
	if _n_seasons != null: return _n_seasons.locust_target(self)
	var fields := []
	for p in players:
		if not p["alive"]:
			continue
		for id in buildings_of(p["slot"]):
			var b: Dictionary = ents[id]
			if b["done"] and bdef(b).has("resource") and not disaster["visited"].has(id):
				fields.append(id)
	if fields.is_empty():
		disaster["tx"] = rand(N) * M
		disaster["ty"] = rand(N) * M
		return
	# spread over the players: once it has eaten at one player's fields it moves on to the fields of the
	# player it has visited least (not the one it just left, while anyone else has fields), the nearest such
	var per: Dictionary = disaster.get("per", {})     # slot -> times it has gone for that player's fields
	var last := int(disaster.get("last", -1))
	var least := 1 << 30
	var owners := {}
	for id in fields:
		owners[int(ents[id]["owner"])] = true
	for o in owners:
		if o != last or owners.size() == 1:
			least = mini(least, int(per.get(o, 0)))
	var go := -1
	var gd := 1 << 62
	var gid := 0
	for id in fields:
		var o := int(ents[id]["owner"])
		if (o == last and owners.size() > 1) or int(per.get(o, 0)) != least:
			continue
		var c := center_milli(ents[id])
		var d: int = (c.x - int(disaster["x"])) / 100 * ((c.x - int(disaster["x"])) / 100) + (c.y - int(disaster["y"])) / 100 * ((c.y - int(disaster["y"])) / 100)
		if d < gd or (d == gd and id < gid):
			gd = d
			gid = id
			go = o
	fields = fields.filter(func(id): return int(ents[id]["owner"]) == go)
	per[go] = int(per.get(go, 0)) + 1
	disaster["per"] = per
	disaster["last"] = go
	# the closest few of that player's fields, one of them at random
	var here := Vector2i(int(disaster["x"]), int(disaster["y"]))
	fields.sort_custom(func(a, b):
		var ca := center_milli(ents[a])
		var cb := center_milli(ents[b])
		var da: int = (ca.x - here.x) * (ca.x - here.x) / M + (ca.y - here.y) * (ca.y - here.y) / M
		var db: int = (cb.x - here.x) * (cb.x - here.x) / M + (cb.y - here.y) * (cb.y - here.y) / M
		return da < db or (da == db and a < b))
	var pick: int = fields[rand(mini(3, fields.size()))]
	disaster["visited"].append(pick)
	var c := center_milli(ents[pick])
	disaster["tx"] = c.x
	disaster["ty"] = c.y


func _locust_tick() -> void:
	if _n_seasons != null: return _n_seasons.locust_tick(self)
	var dd := disaster_def()
	var dx: int = int(disaster["tx"]) - int(disaster["x"])
	var dy: int = int(disaster["ty"]) - int(disaster["y"])
	var dist := isqrt(dx * dx + dy * dy)
	var spd := int(float(dd.get("speed", 2.0)) * M / TPS)
	if dist > int(dd.get("radius", 7)) * M:
		spd *= 2        # (flying over open country to the next fields, twice as fast: it reaches more players)
	if dist > spd:
		disaster["x"] = int(disaster["x"]) + dx * spd / dist
		disaster["y"] = int(disaster["y"]) + dy * spd / dist
	else:
		disaster["x"] = int(disaster["tx"])
		disaster["y"] = int(disaster["ty"])
		disaster["hover"] = int(disaster["hover"]) + 1
		if int(disaster["hover"]) >= int(dd.get("hover_seconds", 12)) * TPS:
			disaster["hover"] = 0
			_locust_target()
	if tick % TPS != 0:
		return
	# eating: fields under the swarm grow nothing, bushes get stripped
	var r := int(dd.get("radius", 7))
	var cx := int(disaster["x"]) / M
	var cy := int(disaster["y"]) / M
	for gy in range(floori(float(cy - r) / CELL), floori(float(cy + r) / CELL) + 1):
		for gx in range(floori(float(cx - r) / CELL), floori(float(cx + r) / CELL) + 1):
			for bid in _bgrid.get(Vector2i(gx, gy), []):
				var b = ents.get(bid)
				if b != null and bdef(b).has("resource") and absi(b["tx"] - cx) <= r and absi(b["ty"] - cy) <= r:
					b["dz"] = tick + 2 * TPS
			for rid in _rgrid.get("food", {}).get(Vector2i(gx, gy), []).duplicate():
				var f = ents.get(rid)
				if f == null or D["resources"].get(f.type, {}).get("huntable", false) or D["resources"].get(f.type, {}).get("water", false) or absi(f.tx - cx) > r or absi(f.ty - cy) > r:
					continue
				f.amount -= int(dd.get("bush_eat", 2))
				if f.amount <= 0:
					kill(f)


## The season's upkeep multiplier for a slave, in thousandths: the same "unit:*" and "tag:villager"
## upkeep effects a villager gets (winter: 1.2 x 1.25 = 1500).
func _slave_upkeep_milli() -> int:
	if _n_seasons != null: return _n_seasons.slave_upkeep_milli(self)
	var m := 1000
	for ef in season_def().get("effects", []):
		if str(ef.get("stat", "")) == "upkeep" and str(ef.get("target", "")) in ["unit:*", "tag:villager"] and ef.has("mul"):
			m = m * int(round(float(ef["mul"]) * 1000.0)) / 1000
	return m


## Everyone eats. Every few seconds each player pays for what their units ate since last time.
## Kept in whole hundredths of food so every computer gets exactly the same numbers.
## Can't pay: food hits 0 and the people starve (slower, weaker, slower to work) until fed again.
func _eat() -> void:
	if _n_seasons != null: return _n_seasons.eat(self)
	var per_min: Array = []
	per_min.resize(players.size())
	per_min.fill(0.0)
	var memo := []
	var slaves: Array = []
	slaves.resize(players.size())
	slaves.fill(0)
	for p in players:
		memo.append({})
	for id in active:
		var e: Dictionary = ents[id]
		if e["k"] == "u" and e["owner"] >= 0 and e.has("slave"):
			slaves[e["owner"]] += 1          # (slaves are fed scraps: a third of a villager's ration)
		elif e["k"] == "u" and e["owner"] >= 0:
			var m: Dictionary = memo[e["owner"]]
			var v = m.get(e["type"])
			if v == null:
				v = stat(e, "upkeep", 0)
				m[e["type"]] = v
			per_min[e["owner"]] += v
		elif e["k"] == "b" and e["owner"] >= 0:
			for u in e.get("garrison", []):
				per_min[e["owner"]] += stat(u, "upkeep", 0)
	# slaves eat the season's extra like villagers do (winter: x1.2 x1.25), worked out in whole thousandths
	var smul := _slave_upkeep_milli()
	for o in players.size():
		if slaves[o] > 0:
			per_min[o] += float(slaves[o] * int(round(SLAVE_UPKEEP * 1000.0)) * smul / 1000) / 1000.0
	for p in players:
		if not p["alive"]:
			continue
		var rate: float = per_min[p["slot"]]
		p["upkeep_rate"] = rate
		p["upkeep_acc"] += int(round(rate * 100.0 * UPKEEP_SECONDS / 60.0))
		var due: int = p["upkeep_acc"] / 100
		p["upkeep_acc"] -= due * 100
		var have: int = p["res"].get("food", 0)
		# out of food (even in a cycle where the bill rounds down to nothing) = starving
		var starving: bool = have < due or (have <= 0 and rate > 0.0)
		var eaten := mini(have, due)
		p["res"]["food"] = have - eaten
		p["food_eaten"] += eaten
		if starving != p["starving"]:
			p["starving"] = starving
			p["starve_since"] = tick if starving else -1
			recompute(p["slot"])
			if starving:
				emit_event(p["slot"], "Your people are starving! Gather more food or build farms - or they will die.")
			else:
				emit_event(p["slot"], "Your people have food again.")
		if starving:
			# how much of the bill went unpaid decides how many go hungry
			var short := 1.0 if due <= 0 else float(due - eaten) / float(due)
			var food0 := int(p["res"].get("food", 0))
			_starve(p, clampf(short, 0.1, 1.0))
			# (if the dead were just eaten there's food: no one goes hunting the living this time)
			if int(p["res"].get("food", 0)) <= food0:
				_maybe_hunt(p)
		if int(p.get("despair_until", 0)) > 0 and tick >= int(p["despair_until"]):
			p["despair_until"] = 0
			recompute(p["slot"])
		_burn_firewood(p)


## No food: people go hungry, grow weaker and die. The hunger is as heavy as the food falls short
## (`short`: the unpaid share of the bill, worth `damage` per person), and it falls on soldiers first,
## then the weakest villagers: a famine thins the town down to what its food can feed (the army
## deserts first) instead of every villager dying in the same minute. After a long famine the survivors,
## desperate, eat the dead: a little food, but it shakes them (they work slower for a while).
func _starve(p: Dictionary, short := 1.0) -> void:
	if _n_seasons != null: return _n_seasons.starve(self, p, short)
	var hg: Dictionary = D["game"].get("hunger", {})
	var dmg := int(hg.get("damage", 2))
	var dead := 0
	var mine := []
	for id in active:
		var e: Dictionary = ents.get(id, {})
		# (one driven to hunt the others, or eating its kill, is getting its food another way)
		if not e.is_empty() and e["k"] == "u" and e["owner"] == p["slot"] and not (e["st"] in ["cannibal", "feast"]):
			mine.append(e)
		# (those inside a tower or palace go hungry too)
		elif not e.is_empty() and e["k"] == "b" and e["owner"] == p["slot"]:
			mine.append_array(e.get("garrison", []))
	if mine.is_empty():
		return
	# who goes hungry first: soldiers (they grow nothing), then the weakest; ties by id
	mine.sort_custom(func(a, b):
		var va: int = 1 if udef(a).get("can_build", false) else 0
		var vb: int = 1 if udef(b).get("can_build", false) else 0
		if va != vb:
			return va < vb
		if int(a["hp"]) != int(b["hp"]):
			return int(a["hp"]) < int(b["hp"])
		return int(a["id"]) < int(b["id"]))
	# the hunger falls on as few as it can: soldiers first (an unpaid army deserts), then villagers,
	# so those still working the fields keep their strength as long as possible
	var budget := maxi(dmg, int(ceil(mine.size() * short)) * dmg)
	for e in mine:
		if budget <= 0:
			break
		var hit := mini(mini(budget, int(e["hp"])), dmg * 3)     # (no one wastes away in a single meal-time)
		budget -= hit
		e["hp"] -= hit
		if e["hp"] <= 0:
			stat_add(p["slot"], "units_lost")
			stat_add(p["slot"], "starved")
			if ents.has(e["id"]):
				kill(e)
			else:
				_die_inside(e)
			dead += 1
	if dead == 0:
		return
	_update_pop()
	emit_event(p["slot"], "%d of your people starved to death." % dead if dead > 1 else "One of your people starved to death.")
	if tick - int(p.get("starve_since", tick)) >= int(hg.get("desperate_after", 90)) * TPS:
		var food := dead * int(hg.get("flesh_food", 20))
		p["res"]["food"] = p["res"].get("food", 0) + food
		var was := int(p.get("despair_until", 0)) > tick
		p["despair_until"] = tick + int(hg.get("despair_seconds", 180)) * TPS
		if not was:
			recompute(p["slot"])
		emit_event(p["slot"], "Starving for so long, your people ate the dead to survive (+%d food). They are shaken: working 15%% slower for a while." % food)


## Deep in a famine (past "desperate_after")?
func is_desperate(slot: int) -> bool:
	var p: Dictionary = players[slot]
	return p.get("starving", false) and tick - int(p.get("starve_since", tick)) >= int(D["game"].get("hunger", {}).get("desperate_after", 90)) * TPS


func _is_villager(e: Dictionary) -> bool:
	return e["k"] == "u" and "civilian" in udef(e).get("tags", []) and int(udef(e).get("carry", 0)) > 0


## Checked once a second for a founded player (_check_victory): with no villagers and no way to make
## one, the standing Village Center gives one free villager every FREE_VILLAGER_SECONDS (whole ticks
## from the moment it ran out), up to FREE_VILLAGER_MAX a game (none more once one is deleted).
## Returns false when the player is finished: free villagers used up, no villager and no soldier.
func _free_villager(p: Dictionary) -> bool:
	if _n_seasons != null: return _n_seasons.free_villager(self, p)
	var slot: int = p["slot"]
	# out of food: villagers sheltering inside are let out (to find food) rather than starve in there
	if int(p["res"].get("food", 0)) <= 0:
		for id in buildings_of(slot):
			var gb: Dictionary = ents[id]
			for u in gb.get("garrison", []).duplicate():
				if _is_villager(u):
					eject(gb, u["id"])
	if _has_or_can_make_villager(p):
		p["free_vil"] = 0
		return true
	if int(p.get("free_n", 0)) >= FREE_VILLAGER_MAX:
		for id in active:
			var e: Dictionary = ents[id]
			if e["owner"] == slot and e["k"] == "u" and not e.get("slave", false):
				return true         # (soldiers, a Leader, a scout: still in the game)
		return false
	var due := int(p.get("free_vil", 0))
	if due <= 0:
		p["free_vil"] = tick + FREE_VILLAGER_SECONDS * TPS
		return true
	if tick < due:
		return true
	var vt := _villager_types()
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		if not b["done"] or not bdef(b).get("is_capital", false):
			continue
		var what := ""
		for t in bdef(b).get("trains", []):
			if t in vt:
				what = t
				break
		if what == "":
			what = "villager"
		var spot := _spawn_spot(b)
		var nu := spawn_unit(slot, what, spot.x, spot.y)
		nu["freev"] = true
		players[slot]["pop"] += int(pstat(slot, "unit:" + what, "pop", 1))
		p["free_vil"] = tick + FREE_VILLAGER_SECONDS * TPS
		p["free_n"] = int(p.get("free_n", 0)) + 1
		emit_event(slot, "With no villagers left, your Village Center has called in a new one (%d of %d)." % [int(p["free_n"]), FREE_VILLAGER_MAX])
		return true
	return true


## Deep in a famine (past "desperate_after"), every so often the weakest starving villager turns on
## the nearest other villager: chases them down, kills them and eats.
func _maybe_hunt(p: Dictionary) -> void:
	if _n_seasons != null: return _n_seasons.maybe_hunt(self, p)
	if not is_desperate(p["slot"]) or tick < int(p.get("next_hunt", 0)):
		return
	var hg: Dictionary = D["game"].get("hunger", {})
	# the hunter: the hungriest (weakest) villager not already hunting or feasting
	var hunter := {}
	for id in active:
		var e: Dictionary = ents[id]
		if e["owner"] != p["slot"] or not _is_villager(e) or e["st"] in ["cannibal", "feast"] or e.get("slave", false):
			continue
		if hunter.is_empty() or e["hp"] < hunter["hp"]:
			hunter = e
	if hunter.is_empty():
		return
	# the prey: the nearest other villager
	var prey := {}
	var bd := 1 << 60
	for id in active:
		var e: Dictionary = ents[id]
		if e["owner"] != p["slot"] or e["id"] == hunter["id"] or not _is_villager(e) or e["st"] in ["cannibal", "feast"]:
			continue
		var d := dist_to(hunter, e)
		if d < bd:
			bd = d
			prey = e
	if prey.is_empty():
		return
	hunter["st"] = "cannibal"
	hunter["tgt"] = prey["id"]
	hunter["path"] = []
	hunter["prev"] = {}
	hunter["bq"] = []
	p["next_hunt"] = tick + int(hg.get("hunt_every", 25)) * TPS
	emit_event(p["slot"], "Mad with hunger, one of your villagers has turned on another!")


func _do_cannibal(e: Dictionary) -> void:
	if _n_seasons != null: return _n_seasons.do_cannibal(self, e)
	var t := ent(e["tgt"])
	# fed again, or the prey is gone: they come to their senses
	if not players[e["owner"]].get("starving", false) or t.is_empty() or t["k"] != "u":
		e["st"] = "idle"
		e["path"] = []
		return
	if dist_to(e, t) > REACH:
		if e["path"].is_empty() or e["pi"] >= e["path"].size() or (tick + e["id"]) % 8 == 0:
			set_path(e, tile_of(t))
		step_move(e)
		return
	e["path"] = []
	var tc := center_milli(t)
	if (tc.x - e["x"]) - (tc.y - e["y"]) != 0:
		e["face"] = 1 if (tc.x - e["x"]) - (tc.y - e["y"]) > 0 else -1
	if e["cd"] > 0:
		return
	e["cd"] = maxi(1, int(round(stat(e, "attack_cooldown", 1.5) * TPS)))
	e["act_tick"] = tick
	t["hp"] -= int(D["game"].get("hunger", {}).get("hunt_damage", 4))
	t["hurt"] = tick
	if t["hp"] <= 0:
		# where the body lies (drawn under the feast), then crouch right over it to eat
		e["body"] = {"x": t["x"], "y": t["y"], "type": t["type"], "face": t.get("face", 1)}
		var dx: int = e["x"] - t["x"]
		var dy: int = e["y"] - t["y"]
		var ln := maxi(1, isqrt(dx * dx + dy * dy))
		e["x"] = t["x"] + dx * (M * 50 / 100) / ln
		e["y"] = t["y"] + dy * (M * 50 / 100) / ln
		if (t["x"] - e["x"]) - (t["y"] - e["y"]) != 0:
			e["face"] = 1 if (t["x"] - e["x"]) - (t["y"] - e["y"]) > 0 else -1
		stat_add(t["owner"], "units_lost")
		stat_add(t["owner"], "eaten")
		kill(t)
		_update_pop()
		e["st"] = "feast"
		e["tgt"] = 0
		e["feast_from"] = tick
		e["feast_until"] = tick + int(D["game"].get("hunger", {}).get("feast_seconds", 8)) * TPS
		e["bloody_until"] = e["feast_until"] + int(D["game"].get("hunger", {}).get("bloody_seconds", 120)) * TPS


func _do_feast(e: Dictionary) -> void:
	if _n_seasons != null: return _n_seasons.do_feast(self, e)
	e["act_tick"] = tick
	if tick < int(e.get("feast_until", 0)):
		return
	var hg: Dictionary = D["game"].get("hunger", {})
	var p: Dictionary = players[e["owner"]]
	var food := int(hg.get("feast_food", 25))
	p["res"]["food"] = p["res"].get("food", 0) + food
	e["hp"] = mini(max_hp(e), e["hp"] + 10)
	var bd: Dictionary = e.get("body", {})
	if not bd.is_empty():
		stains.append({"x": int(bd.x), "y": int(bd.y), "tick": tick, "seed": e["id"]})
	e["body"] = {}
	e["bloody_until"] = tick + int(hg.get("bloody_seconds", 120)) * TPS
	e["st"] = "idle"
	var was := int(p.get("despair_until", 0)) > tick
	p["despair_until"] = tick + int(hg.get("despair_seconds", 180)) * TPS
	if not was:
		recompute(e["owner"])
	emit_event(e["owner"], "A villager ate one of their own (+%d food). Your people are shaken." % food)


## Winter: homes burn firewood. Paid from wood like food is from food; when it runs out, the homes go cold.
func _burn_firewood(p: Dictionary) -> void:
	if _n_seasons != null: return _n_seasons.burn_firewood(self, p)
	if not season_def().get("cold", false):
		if p.get("no_firewood", false):
			p["no_firewood"] = false
		return
	var rate := firewood_per_min(p["slot"])
	p["fire_acc"] = int(p.get("fire_acc", 0)) + int(round(rate * 100.0 * UPKEEP_SECONDS / 60.0))
	var due: int = p["fire_acc"] / 100
	p["fire_acc"] -= due * 100
	var have: int = p["res"].get("wood", 0)
	var out := rate > 0.0 and (have < due or have <= 0)
	p["res"]["wood"] = have - mini(have, due)
	if out != p.get("no_firewood", false):
		p["no_firewood"] = out
		emit_event(p["slot"], "Out of firewood! Your homes are cold - gather wood." if out else "The fires are lit again: your homes are warm.")


## Wood a minute this player's homes burn in winter.
func firewood_per_min(slot: int) -> float:
	if _n_seasons is RefCounted: return _n_seasons.firewood_per_min(self, slot)
	var t := 0.0
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		if b["done"]:
			t += float(bdef(b).get("firewood_per_min", 0))
	return t


## Each second of a blizzard: slaves, with no home to shelter in, freeze (dead in SLAVE_BLIZZARD_SECONDS).
func _freeze_slaves() -> void:
	if _n_seasons != null: return _n_seasons.freeze_slaves(self)
	for id in active:
		var e: Dictionary = ents[id]
		if e["k"] != "u" or not e.get("slave", false) or dying.has(id):
			continue
		e["hp"] -= maxi(1, int(ceil(float(max_hp(e)) / SLAVE_BLIZZARD_SECONDS)))
		e["cold"] = true
		_cold_set = true
		if e["hp"] <= 0:
			dying[id] = true
