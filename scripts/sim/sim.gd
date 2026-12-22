class_name Sim
extends "res://scripts/sim/sim_buildings.gd"
## THE SIMULATION. This file is the end of the chain in scripts/sim/ (see sim_base.gd for the order);
## it holds the constructor, the main step(), the per-unit update dispatch, teams, victory and the checksum.


func _init(data: Dictionary, plist: Array, seed_value: int, game_settings: Dictionary = {}) -> void:
	_nat_load()
	D = data
	settings = game_settings
	if seed_value == SHELL and plist.is_empty():
		return               # (a copy for drawing: everything else comes from the first snapshot)
	# (it was `| 1`: seeds 2 and 3, 4 and 5, ... made exactly the same map)
	rng_state = seed_value & 0x7fffffff
	map_seed = seed_value & 0x7fffffff
	N = int(MAP_SIZES.get(str(settings.get("size", "")), int(D["game"].get("map_size", 64))))
	map_type = str(settings.get("map", "river"))
	if map_type == "random" or not MAP_TYPES.has(map_type):
		var types := ["river", "desert", "plains", "lakes", "mountains"]
		# picked from the seed without drawing from the generator, so the same seed with the type that
		# came up chosen by name makes exactly the same map
		map_type = types[((seed_value & 0x7fffffff) / 7) % types.size()]
	max_pop = int(settings.get("pop_limit", D["game"].get("max_pop", 150)))
	var sl := str(settings.get("seasons", "10"))
	season_ticks = 0 if sl == "off" or not D["game"].has("seasons") else maxi(1, int(sl)) * 60 * TPS
	disasters_on = str(settings.get("disasters", "off")) == "on" and season_ticks > 0 and D["game"].has("disasters")
	slavery_on = str(settings.get("slavery", "off")) == "on"
	var start_mul: float = START_RES.get(str(settings.get("start_res", "standard")), 1.0)
	for i in plist.size():
		var p: Dictionary = plist[i]
		var civ: String = str(D["game"].get("start_civ", ""))
		if not D["civs"].has(civ):
			civ = p["civ"] if D["civs"].has(p["civ"]) else (D["civs"].keys()[0] if D["civs"].size() else "")
		players.append({"peer": p["peer"], "name": p["name"], "slot": i, "civ": civ, "alive": true,
			"team": int(p.get("team", 0)),     # 0 = no team (everyone else is an enemy)
			"res": _empty_res(), "techs": {}, "cache": {},
			"pop": 0, "pop_cap": 0, "tech_points": 0,
			# food bookkeeping: running totals, so the HUD can show rates per minute
			"food_in": 0, "food_eaten": 0, "food_spent": 0, "upkeep_acc": 0, "upkeep_rate": 0.0, "starving": false,
			"starve_since": -1, "despair_until": 0, "no_firewood": false, "fire_acc": 0,
			"founded": false,    # has had a Village Center (from then on, losing every one is defeat)
			"stats": new_stats()})
		peer_slot[p["peer"]] = i
	for p in players:
		for r in D["game"].get("start_resources", {}):
			p["res"][r] = int(round(int(D["game"]["start_resources"][r]) * start_mul))
		recompute(p["slot"])
	_generate_map()
	_update_pop()


## One step of the game. With thousands of units a step is tens of milliseconds, and doing it all in one
## frame is a pause ten times a second, so the game can also work through a step over several frames:
## step_begin(), step_units(deadline) until it returns true, step_finish(). The units are done in the
## same order either way, and nothing else may touch the game in between (commands wait for the next
## step), so the result is exactly the same.
func step() -> void:
	if not stepping:
		step_begin()
	step_units(0)
	step_finish()


var stepping := false          # between step_begin() and step_finish()
var _step_ids: Array = []
var _step_i := 0


func step_begin() -> void:
	if _slot_check:
		_slots_verify("before")
	tick += 1
	quiet_gone.clear()
	var ts0 := Time.get_ticks_usec() if profiling else 0
	if season_ticks > 0 and tick % season_ticks == 0:
		# a new season: everyone's numbers change, and everyone hears about it
		for p in players:
			recompute(p["slot"])
			var sd := season_def()
			emit_event(p["slot"], "%s has come. %s" % [sd.get("name", ""), str(sd.get("text", "")).split("\n")[0]])
		if disasters_on:
			_roll_disaster()
		_update_cold()
	elif season_ticks > 0 and tick % 10 == 0:
		_update_cold()
	if not disaster.is_empty():
		_update_disaster()
	# who-is-where grid (for finding enemies, farm workers): every 4th tick is plenty (0.4 s: units
	# move well under a tile in that time and the grid's cells are 8 tiles wide; fields also get their
	# workers recorded straight away by _claim)
	if profiling:
		_prof("step:seasons", ts0)
	if tick % 4 == 1 or _grid.is_empty():
		var t0 := Time.get_ticks_usec() if profiling else 0
		_build_grid()
		if profiling:
			_prof("grid", t0)
	var tb0 := Time.get_ticks_usec() if profiling else 0
	if not _beasts.is_empty():
		_update_beasts()
	if profiling:
		_prof("beasts", tb0)
	_step_ids = active.duplicate()
	_step_i = 0
	stepping = true


## Works through the units and buildings of the step under way, until all are done (returns true) or
## the clock (Time.get_ticks_usec()) passes `deadline` (returns false: call again). 0 = no deadline.
func step_units(deadline: int) -> bool:
	var ids := _step_ids
	var n := ids.size()
	var i := _step_i
	var i0 := i
	if i == 0:
		var tp := Time.get_ticks_usec() if profiling else 0
		_pf_ahead(ids)
		if profiling:
			_prof("routes ahead", tp)
	if _nat_loop and not profiling:
		# (the same loop in Rust: native/bd_sim/src/step.rs)
		i = _n_core.step_units(self, ids, i, maxi(1, deadline - Time.get_ticks_usec()) if deadline > 0 else 0)
		_step_i = i
		return i >= n
	while i < n:
		# (the clock is looked at every 32, and never before some have been done: a call always gets on)
		if deadline > 0 and (i & 31) == 0 and i > i0 and Time.get_ticks_usec() >= deadline:
			_step_i = i
			return false
		var id: int = ids[i]
		i += 1
		var e = ents.get(id)
		if e == null:
			continue
		# a unit standing idle only looks around (and heals) once a second: skip it the other ticks
		if e["k"] == "u" and e["st"] == "idle" and e["cd"] == 0 and (tick + e["id"]) % TPS != 0:
			continue
		if profiling:
			var t1 := Time.get_ticks_usec()
			if e["k"] == "u":
				var st0: String = e["st"]
				_update_unit(e)
				_prof("unit:" + st0, t1)
			elif e["k"] == "b":
				_update_building(e)
				_prof("building", t1)
			continue
		if e["k"] == "u":
			_update_unit(e)
		elif e["k"] == "b":
			_update_building(e)
	_step_i = n
	return true


func step_finish() -> void:
	stepping = false
	if _slot_check:
		_slots_verify("after the units of")
	_step_ids = []
	for id in dying:
		var t: Dictionary = ents.get(id, {})
		if not t.is_empty():
			if t["k"] == "b":
				emit_event(t["owner"], "Your %s was destroyed!" % bdef(t).get("name", t["type"]))
				_plunder(t)
			_count_death(t)
			kill(t)
	dying.clear()
	var tp0 := Time.get_ticks_usec() if profiling else 0
	if tick % TPS == 0:
		_update_pop()
		_check_victory()
	if tick % (UPKEEP_SECONDS * TPS) == 0:
		_eat()
	if tick % (ROAD_DECAY * TPS) == 0 and not wear.is_empty():
		_decay_roads()
	if tick % (10 * TPS) == 0:
		_drift_prices()
		var keep := int(D["game"].get("hunger", {}).get("stain_seconds", 120)) * TPS
		stains = stains.filter(func(st): return tick - int(st["tick"]) < keep)
		scorch = scorch.filter(func(st): return tick - int(st["tick"]) < 300 * TPS)
	# forget old arrows
	while shots.size() > 0 and tick - shots[0][2] > 6:
		shots.pop_front()
	if profiling:
		_prof("step:end", tp0)


func _prof(key: String, t0: int) -> void:
	var d: int = Time.get_ticks_usec() - t0
	if not prof.has(key):
		prof[key] = [0, 0, 0]
	prof[key][0] += d
	prof[key][1] += 1
	prof[key][2] = maxi(prof[key][2], d)      # (the slowest single call: where hitches come from)


## The Village Center has fallen: the player is out, and everyone they had left goes AWOL. Villagers
## and soldiers alike drop what they're doing and attack whatever is closest (any other player's people
## or buildings), one after another, until they're killed. Buildings stop working; anyone sheltering
## in a tower comes out to join them.
func _go_awol(slot: int) -> void:
	_emask.clear()        # (who counts as an enemy has changed for everyone)
	# their buildings stand empty for DEFEAT_COLLAPSE_SECONDS, then fall in (so armies don't chase them)
	players[slot]["collapse_at"] = tick + DEFEAT_COLLAPSE_SECONDS * TPS
	var n := 0
	for id in active.duplicate():
		var b: Dictionary = ents.get(id, {})
		if b.is_empty() or b["owner"] != slot or b["k"] != "b":
			continue
		b["queue"] = []
		if not b.get("garrison", []).is_empty():
			eject(b)
	for id in active:
		var e: Dictionary = ents[id]
		if e["owner"] != slot or e["k"] != "u":
			continue
		e["awol"] = true
		e["st"] = "idle"
		e["path"] = []
		e["prev"] = {}
		e["bq"] = []
		e["tgt"] = 0
		n += 1
	if n > 0:
		emit_event(-1, "With their Village Center gone, %s's %d people have gone AWOL: they attack anything near them!" % [players[slot]["name"], n])


## A defeated player's buildings fall in, leaving burnt rubble (scorch marks) where they stood.
func _collapse(p: Dictionary) -> void:
	p.erase("collapse_at")
	var n := 0
	for id in buildings_of(p["slot"]).duplicate():
		var b = ents.get(id)
		if b == null:
			continue
		var sz := size_of(b)
		for dy in sz:
			for dx in sz:
				scorch.append({"x": int(b["tx"]) + dx, "y": int(b["ty"]) + dy, "tick": tick})
		kill(b)
		n += 1
	if n > 0:
		emit_event(-1, "%s's abandoned buildings have fallen into ruin." % p["name"])


## An AWOL unit with nothing to attack looks for the nearest victim: first close by, then anywhere.
func _awol_target(e: Dictionary) -> void:
	var foe := _find_enemy(e, 24 * M, true)
	if foe.is_empty() and (tick + e["id"]) % (3 * TPS) == 0:
		var bd := 1 << 62
		for id in active:
			var t: Dictionary = ents[id]
			if t["owner"] < 0 or t["owner"] == e["owner"] or t["hp"] <= 0 or t["k"] == "r":
				continue
			var d := dist_to(e, t)
			if d < bd or (d == bd and t["id"] < foe.get("id", 1 << 30)):
				bd = d
				foe = t
	if not foe.is_empty():
		e["st"] = "attack"
		e["tgt"] = foe["id"]
		e["path"] = []


## Medicine: a second's worth of healing.
func _heal(e: Dictionary) -> void:
	var heal := stat(e, "heal_per_second", 0)
	if heal > 0 and e["hp"] < max_hp(e):
		e["heal_acc"] += int(round(heal * 100)) * TPS
		while e["heal_acc"] >= 100 * TPS:
			e["heal_acc"] -= 100 * TPS
			e["hp"] = mini(e["hp"] + 1, max_hp(e))


## Fed units heal: while their player has food (not starving), every unit slowly gets its health back
## (game.json "regen": % of max HP per minute), except right after being hit. Called once a second.
func _regen(e: Dictionary) -> void:
	if not regen_active(e):
		e.erase("regen_acc")
		return
	var mx := max_hp(e)
	# per second: mx * pct / 60 HP, kept in 1/6000ths of an HP so small units heal smoothly
	var acc: int = int(e.get("regen_acc", 0)) + mx * int(D["game"].get("regen", {}).get("percent_per_minute", 0))
	var gain := acc / 6000
	e["regen_acc"] = acc - gain * 6000
	if gain > 0:
		e["hp"] = mini(int(e["hp"]) + gain, mx)


## Is this unit healing from being fed right now? (also used by the selection panel)
func regen_active(e: Dictionary) -> bool:
	var rg: Dictionary = D["game"].get("regen", {})
	if int(rg.get("percent_per_minute", 0)) <= 0 or e["owner"] < 0 or e["k"] != "u" or e.get("slave", false):
		return false          # (slaves are fed nothing)
	if int(e["hp"]) >= max_hp(e) or players[e["owner"]].get("starving", false):
		return false
	return tick - int(e.get("hurt", -100000)) >= int(rg.get("after_hit_seconds", 10)) * TPS


## A unit fallen in the river: struggling, then under (see _drown_on).
func _update_unit_drown(e: Dictionary) -> void:
	if tick - int(e.get("drown_at", tick)) >= DROWN_SECONDS * TPS:
		splash_fx.append({"x": int(e["x"]), "y": int(e["y"]), "tick": tick})
		_count_death(e)
		kill(e)


func _update_unit(e: Dictionary) -> void:
	if e["st"] == "drown":
		_update_unit_drown(e)
		return
	if e["cd"] > 0:
		e["cd"] -= 1
	if e.get("awol", false) and e["st"] != "attack" and (tick + e["id"]) % 5 == 0:
		_awol_target(e)
	# healing (Medicine): checked once a second rather than every tick
	if (tick + e["id"]) % TPS == 0:
		_heal(e)
		_regen(e)
		_unstick(e)
	match e["st"]:
		"idle":
			# soldiers standing about look around for enemies once a second
			if (tick + e["id"]) % TPS == 0 and is_military(e):
				var stn := str(e.get("stance", ""))
				var foe := _next_target(e) if stn != "" else _find_enemy(e, int(stat(e, "range", 1) * M) + 5 * M, true, true)
				if not foe.is_empty():
					e["st"] = "attack"
					e["tgt"] = foe["id"]
					e["path"] = []
				else:
					_back_to_post(e)
		"move":
			if step_move(e):
				e["st"] = "idle"
		"attack":
			_do_attack(e)
		"garrison":
			_do_garrison(e)
		"retire":
			_do_retire(e)
		"cannibal":
			_do_cannibal(e)
		"feast":
			_do_feast(e)
		"gather":
			_do_gather(e)
		"return":
			_do_return(e)
		"build":
			_do_build(e)
		"craft":
			_do_craft(e)


## Teams: players on the same (non-zero) team are allies; team 0 means "on your own".
func is_enemy(a: int, b: int) -> bool:
	if a < 0 or b < 0 or a == b or a >= players.size() or b >= players.size():
		return false
	# a beaten player's people have gone AWOL: they attack anyone, and everyone fights them
	var pa: Dictionary = players[a]      # (declared types only: see stat() in sim_base.gd)
	var pb: Dictionary = players[b]
	var la: bool = pa["alive"]
	var lb: bool = pb["alive"]
	if not la or not lb:
		return true
	var ta: int = pa["team"]
	return ta == 0 or ta != int(players[b]["team"])


func side_of(slot: int):
	var t: int = players[slot]["team"]
	return t if t > 0 else -1 - slot


## Did this player win (alone or with their team)?
func is_winner(slot: int) -> bool:
	return winner >= 0 and slot in winners


func _villager_types() -> Array:
	if _vtypes.is_empty():
		for t in D["units"]:
			var d: Dictionary = D["units"][t]
			if "civilian" in d.get("tags", []) and int(d.get("carry", 0)) > 0:
				_vtypes.append(t)
	return _vtypes


## Has this player a villager (outside or inside a building), one in training, or a way to make one:
## a finished building that trains them and the price of one (or, with a Market, enough of something
## else to trade for the one material they're short of)?
func _has_or_can_make_villager(p: Dictionary) -> bool:
	var slot: int = p["slot"]
	var vt := _villager_types()
	for id in active:
		var e: Dictionary = ents[id]
		if e["owner"] == slot and _is_villager(e):
			return true
	var trainers := []
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		# (villagers sheltering inside count only while there is food: with none they would starve in there)
		for u in b.get("garrison", []):
			if _is_villager(u) and int(p["res"].get("food", 0)) > 0:
				return true
		if not b["done"]:
			continue
		for q in b["queue"]:
			if q["k"] == "u" and q["id"] in vt:
				return true
		for t in bdef(b).get("trains", []):
			if t in vt and not t in trainers:
				trainers.append(t)
	trainers.sort()
	for t in trainers:
		var cost := unit_cost(slot, t)
		if can_afford(slot, cost):
			return true
		if not has_market(slot):
			continue
		# short of exactly one material: could the market make it up?
		var short := []
		for r in cost:
			var miss := int(cost[r]) - int(p["res"].get(r, 0))
			if miss > 0:
				short.append([r, miss])
		if short.size() != 1 or not str(short[0][0]) in tradeable():
			continue
		var want_r: String = short[0][0]
		var want_n: int = short[0][1]
		for give_r in tradeable():
			if give_r == want_r:
				continue
			var spare := mini(10000, int(p["res"].get(give_r, 0)) - int(cost.get(give_r, 0)))
			if spare > 0 and trade_quote(give_r, want_r, spare) >= want_n:
				return true
	return false


func _check_victory() -> void:
	for p in players:
		if not p["alive"] and p.has("collapse_at") and tick >= int(p["collapse_at"]):
			_collapse(p)
	var lead_n: Array = []
	var sold_n: Array = []
	for p in players:
		if not p["alive"]:
			continue
		# once you've had a Village Center, losing every finished one is the end (a new foundation
		# doesn't save you); before that (still wandering) your leader keeps you in the game
		var has_cap := false
		for id in buildings_of(p["slot"]):
			var b: Dictionary = ents[id]
			if bdef(b).get("is_capital", false) and (b["done"] or not p.get("founded", false)):
				has_cap = true
				if b["done"]:
					p["founded"] = true
				break
			if b["done"] and b["type"] in EXTRA_CAPITALS:
				has_cap = true          # (a finished Palace holds the realm together too)
				break
		var leader := false
		var soldiers := 0
		if not has_cap:
			# (everyone's Leaders and soldiers are counted in one look through all units, the first time a
			# player needs them, rather than one look per player: what is done for one player below only
			# ever touches that player's own units)
			if lead_n.is_empty():
				_count_leaders(lead_n, sold_n)
			leader = lead_n[p["slot"]] > 0
			soldiers = sold_n[p["slot"]]
			if not p.get("founded", false):
				has_cap = leader
		if has_cap:
			p.erase("grace")
		elif leader and soldiers >= CAPITAL_GRACE_SOLDIERS:
			# the last capital has fallen, but a big army and the Leader (who founds a new Village Center
			# for free: first_free) are still about: CAPITAL_GRACE_SECONDS to found it again (once per fall)
			if not p.has("grace"):
				p["grace"] = tick + CAPITAL_GRACE_SECONDS * TPS
				emit_event(p["slot"], "Your capital has fallen! Your Leader has %d seconds to found a new Village Center." % CAPITAL_GRACE_SECONDS)
			has_cap = tick < int(p["grace"])
		elif p.has("grace") and tick < int(p["grace"]):
			has_cap = true          # (the grace, once given, runs its course)
		if not has_cap:
			p["alive"] = false
			emit_event(-1, "%s has been defeated!" % p["name"])
			_go_awol(p["slot"])
		# a founded town with no villagers left and no way to make another isn't out while its Village
		# Center stands: the Village Center calls in a free villager every so often (_free_villager),
		# up to FREE_VILLAGER_MAX a game; those used up, with no villagers or soldiers left, it is out
		elif p.get("founded", false) and not p.has("grace"):
			if not _free_villager(p):
				p["alive"] = false
				emit_event(-1, "%s has been defeated!" % p["name"])
				_go_awol(p["slot"])
	if players.size() > 1 and winner == -2:
		# the game is over when everyone still standing is on one side
		var sides := {}
		for p in players:
			if p["alive"]:
				sides[side_of(p["slot"])] = true
		if sides.size() == 1:
			var side = sides.keys()[0]
			winners = players.filter(func(p): return side_of(p["slot"]) == side).map(func(p): return p["slot"])
			winner = players.filter(func(p): return p["alive"])[0]["slot"]
		elif sides.is_empty():
			winner = -1


## For _check_victory: each player's Leaders and soldiers (not slaves) out on the map, by slot.
func _count_leaders(lead_n: Array, sold_n: Array) -> void:
	lead_n.resize(players.size())
	lead_n.fill(0)
	sold_n.resize(players.size())
	sold_n.fill(0)
	var kinds := {}          # unit type -> 1 Leader, 2 soldier, 0 neither
	for id in active:
		var e: Dictionary = ents[id]
		if e["k"] != "u":
			continue
		var o: int = e["owner"]
		if o < 0 or o >= lead_n.size():
			continue
		var kd = kinds.get(e["type"])
		if kd == null:
			kd = 1 if "leader" in udef(e).get("tags", []) else (2 if is_military(e) else 0)
			kinds[e["type"]] = kd
		if kd == 1:
			lead_n[o] += 1
		elif kd == 2 and not e.get("slave", false):
			sold_n[o] += 1


func remove_peer(peer: int) -> void:
	if peer_slot.has(peer):
		var s: int = peer_slot[peer]
		if players[s]["alive"]:
			emit_event(-1, "%s disconnected." % players[s]["name"])


## Desync diagnosis (never feeds back into the game): a fingerprint per unit and building and per
## player, as pairs [id, hash, id, hash...]; players use id -(slot + 1). Covers more than checksum()
## (state, target, cargo), so two machines' copies can be compared entity by entity. Trees, rocks etc.
## are left out to keep it cheap (checksum() still covers them).
func entity_hashes() -> PackedInt64Array:
	if _n_core != null: return _n_core.entity_hashes(self)
	var out := PackedInt64Array()
	out.resize(active.size() * 2 + players.size() * 2)
	var i := 0
	for id in active:
		var e: Dictionary = ents[id]
		var h := int(e.get("x", e.get("tx", 0))) + int(e.get("y", e.get("ty", 0))) * 3 + int(e["hp"]) * 11 + int(e.get("amount", 0)) * 5
		h = (h * 31 + int(e.get("owner", -1)) * 7 + str(e.get("st", "")).hash() + int(e.get("tgt", 0)) * 13 + int(e.get("carry_n", 0)) * 17) & 0x7fffffffffff
		h = (h * 31 + int(e.get("claim", -1)) * 3 + e.get("garrison", []).size() * 19 + e.get("queue", []).size() * 23 + (1 if e.get("alive", false) else 0) + (2 if e.get("cold", false) else 0)) & 0x7fffffffffff
		out[i] = id
		out[i + 1] = h
		i += 2
	for p in players:
		var h: int = int(p["tech_points"]) + p["techs"].size() * 7 + str(p["civ"]).hash()
		for r in p["res"]:
			h = (h * 31 + int(p["res"][r])) & 0x7fffffffffff
		out[i] = -(int(p["slot"]) + 1)
		out[i + 1] = h
		i += 2
	return out


func checksum() -> int:
	if _n_core != null: return _n_core.checksum(self)
	var h := tick
	for id in order:
		var e: Dictionary = ents[id]
		h = (h * 31 + id * 7 + int(e["owner"]) * 19 + (23 if e.get("slave", false) else 0) + int(e.get("x", e.get("tx", 0))) + int(e.get("y", e.get("ty", 0))) * 3 + int(e["hp"]) * 11 + int(e.get("amount", 0)) + (5 if e.get("alive", false) else 0) + e.get("garrison", []).size() * 13 + int(e.get("claim", -1)) * 17 + (3 if e.get("cold", false) else 0)) & 0x7fffffff
	for p in players:
		for r in p["res"]:
			h = (h * 31 + int(p["res"][r])) & 0x7fffffff
		h = (h * 31 + int(p["tech_points"]) + p["civ"].length() * 7 + p["techs"].size()) & 0x7fffffff
	var pk := prices.keys()
	pk.sort()
	for r in pk:
		h = (h * 31 + int(prices[r])) & 0x7fffffff
	h = (h * 31 + int(disaster.get("start", 0)) + int(disaster.get("x", 0)) + int(disaster.get("y", 0)) + disaster.get("burning", {}).size()) & 0x7fffffff
	var pv := 0
	for i in paved:
		pv += int(paved[i]) + 1     # (who paved what: a sum, so the order doesn't matter)
	h = (h * 31 + roads.size() * 7 + wear.size() + paved.size() * 13 + pv) & 0x7fffffff
	return h


# ================================================================ a copy for drawing (the step on a second core)
# With "multi-core" on, the game steps on a second processor core while the first goes on drawing.
# The two must never touch the same data at the same moment, so there are two Sims: this one, the real
# game, stepped on the second core; and a copy for drawing (make_front), which everything on screen
# reads. After each step the real one makes a snapshot of itself (on the second core), and the copy
# takes it over between two frames (adopt). The copy is never stepped and never given orders.
const SHELL := -999
const SNAP_NONE: Array = []     # the empty list every copied unit with nothing queued shares (never changed)
const SNAP_NO_ENT: Dictionary = {}     # (stands in for "no copy made before")
## Not copied: tools of the step itself (the route grids are objects and are kept up from the log of
## changed tiles; the rest are things worked out along the way and worked out again when asked for).
const SNAP_SKIP := ["astar", "side_grids", "D", "settings", "prof", "profiling", "stepping", "_dead_ends", "_routes", "_near_cache",
	"_drop_cache", "_field_cache", "_fine", "_fine_tick", "_fine_at", "_moved", "_step_ids", "_solid_log", "_snap_names", "_last_es", "_opened", "_dead_ver", "snap_split_min", "path_threads", "pf_hits", "pf_made", "_pf_auto", "_pf_on", "_pf_full", "_pf_want", "_pf_cache", "_pf_gids", "_pf_changed", "_pf_log", "_pf_epoch", "_pf_slots", "_pf_cands", "_pf_out", "_pf_next", "ents", "events", "_spare", "_prev_es", "_last_vars", "_nat_copy", "_snap_reuse", "_snap_n", "_snap_check", "snap_checked", "snap_diffs"]


## With `reuse`, a unit that changed since the last snapshot is not given a new table each time: it has
## two, taken in turn. The one written is never the one in the last snapshot (which the screen may be
## reading right now) but the one that snapshot replaced: no memory asked for, none to clear away.
## So `reuse` may only be asked for when nothing but the LAST snapshot of this game can be read while
## the next is made: no other core still at work on an older one (game_net.gd: _copy_read_elsewhere).
var _spare := {}          # unit id -> its table that is not in the last snapshot
var _snap_reuse := false
var _snap_n := 0
## In Rust (native/bd_sim/src/copy.rs) the same is done with whole tables: `_last_es` (on screen) and
## `_prev_es` (the one it replaced) take turns, and each unit's table in the one is walked side by side with
## the game's. The same rule: `reuse` false = somebody may still read `_prev_es`, so it is left alone.
var _prev_es := {}
var _nat_copy := OS.get_environment("BD_NATIVE_COPY") != "0"     # (BD_NATIVE_COPY=0: the GDScript below, to compare)
## These are large and mostly the same from step to step: parts that haven't changed are not copied again but
## shared with the last copy (native only; the screen never changes any of them).
const SNAP_SHARED := ["players", "_rgrid", "_grid", "_bgrid", "_gmask", "_owned_a", "_owned_b", "active", "order", "claims",
	"roads", "wear", "paved", "stains", "scorch", "attackers"]
var _last_vars := {}      # name -> the last copy of it
## The self-check (the environment's SNAP_CHECK=N): every Nth snapshot is compared, field by field,
## with the game itself, which is what a copy made in full would hold.
var _snap_check := -1     # -1: not asked yet; 0: off
var snap_checked := 0     # snapshots compared so far
var snap_diffs := 0       # ...and the things in them that differed (must stay 0)


## Everything the copy needs, as of now. Called on the core that steps, between steps.
## `helpers`: how many more cores share the copying of the units, buildings and resources (0: none;
## that is most of the work, and nothing changes the game while it is copied, so it splits cleanly).
func snapshot(helpers := 0, reuse := false) -> Dictionary:
	if _snap_names.is_empty():
		for p in get_property_list():
			if (p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and p["type"] != TYPE_OBJECT and not SNAP_SKIP.has(p["name"]):
				_snap_names.append(p["name"])
	var out := {}
	# (declared types and `is` only, here and below: see _copy_ents)
	var nat: bool = _nat_copy and _n_core is Object and _n_core.has_method("copy_begin")
	for n in _snap_names:
		var v = get(n)
		var ty := typeof(v)
		if ty != TYPE_DICTIONARY and ty != TYPE_ARRAY:
			out[n] = v
		elif nat and n in SNAP_SHARED:
			var c = _n_core.shared_copy(v, _last_vars.get(n))
			out[n] = v.duplicate(true) if typeof(c) == TYPE_NIL else c
			_last_vars[n] = out[n]
		else:
			out[n] = v.duplicate(true)
	if _snap_check < 0:
		_snap_check = int(OS.get_environment("SNAP_CHECK"))
	_snap_n += 1
	if not (nat and _snapshot_native(out, helpers, reuse)):
		_snapshot_script(out, helpers, reuse)
	# (what happened, for the messages on screen: handed over, not kept)
	out["events"] = events
	events = []
	out["_solid_log"] = _solid_log if _solid_log != null else []
	if _solid_log != null:
		_solid_log = []
	return out


## The units, buildings and resources and what is worked out from them (see _snapshot_script), in Rust.
## False: this library or engine can't.
func _snapshot_native(out: Dictionary, helpers: int, reuse: bool) -> bool:
	var k := 1
	if helpers > 0 and ents.size() >= snap_split_min:
		k = mini((helpers + 1) * 4, maxi(1, ents.size() / 256))
	var check := _snap_check > 0 and _snap_n % _snap_check == 0
	var shown := _last_es.hash() if check else 0
	var es = _n_core.copy_begin(ents, _last_es, _prev_es if reuse else {}, k)
	if not es is Dictionary:
		return false
	if k == 1:
		_n_core.copy_part(0, 1)
	else:
		var core: Object = _n_core      # (several cores run this line: a call and nothing else, no operators)
		WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(func(i: int): core.copy_part(i, k), k, helpers + 1, true))
	out.merge(_n_core.copy_end(active))
	out["ents"] = es
	if check:
		if _last_es.hash() != shown:
			snap_diffs += 1
			print("SNAP_CHECK tick %d: the copy on screen was changed while the next was made" % tick)
		_check_copy(es, true)          # (the native copy keeps the order of everything too)
		_check_worked_out(out)
		for n in SNAP_SHARED:
			if out[n] != get(n) or str(out[n]) != str(get(n)):
				snap_diffs += 1
				print("SNAP_CHECK tick %d: %s differs" % [tick, n])
	_prev_es = _last_es
	_last_es = es
	return true


## The self-check of what comes with a copy: who moved, was hurt, went idle and whose is what, against the
## same worked out here from the last copy.
func _check_worked_out(out: Dictionary) -> void:
	var want := {"moved": {}, "hurt": [], "idled": [], "owned": {}}
	for id in ents:
		var e: Dictionary = ents[id]
		var was = _last_es.get(id)
		if was == null or e["k"] == "r":
			continue
		if e["hp"] < was["hp"]:
			want["hurt"].append(id)
		if e["k"] == "u":
			if e["st"] == "idle" and was["st"] in ["gather", "build", "return"]:
				want["idled"].append(id)
			if was["x"] != e["x"] or was["y"] != e["y"]:
				want["moved"][id] = Vector2(was["x"], was["y"])
	for id in active:
		var o: int = ents[id]["owner"]
		if not want["owned"].has(o):
			want["owned"][o] = []
		want["owned"][o].append(id)
	for w in want:
		if str(want[w]) != str(out[w]):
			snap_diffs += 1
			print("SNAP_CHECK tick %d: '%s' differs" % [tick, w])


func _snapshot_script(out: Dictionary, helpers: int, reuse: bool) -> void:
	# every unit, building and resource: a copy of its own (buildings through and through: they hold
	# lists; a unit's or resource's lists are never changed in place, only replaced, so they can be shared)
	var ids: Array = ents.keys()
	var es := {}
	var moved := {}        # unit id -> where it stood at the last snapshot, for those that have moved since
	var news := [[], [], []]   # [ids hurt since the last snapshot, ids that went idle from work since then, [id, table set aside, ...]]
	if _last_es.is_empty():
		_spare = {}
	_snap_reuse = reuse
	if _snap_n % 64 == 0:
		for id in _spare.keys():
			if not ents.has(id):
				_spare.erase(id)
	if helpers <= 0 or ids.size() < snap_split_min:
		_copy_ents(ids, 0, ids.size(), es, moved, news)
	else:
		# (many small stretches, 4 for each core, taken by whichever core is free: on a PC with fast and
		# slow cores (Intel's P and E cores) or cores busy with other work, no core waits for a slow one
		# with a big fixed share. Put back together in order, so the copy is the same whatever the count)
		var parts: Array = []
		var moves: Array = []
		var newss: Array = []
		var n := ids.size()
		var k := mini((helpers + 1) * 4, maxi(1, n / 256))
		for i in k:
			parts.append({})
			moves.append({})
			newss.append([[], [], []])
		var group := WorkerThreadPool.add_group_task(func(i: int): _copy_ents(ids, n * i / k, n * (i + 1) / k, parts[i], moves[i], newss[i]), k, helpers + 1, true)
		WorkerThreadPool.wait_for_group_task_completion(group)
		for p in parts:
			es.merge(p)
		for mv in moves:
			moved.merge(mv)
		for nw in newss:
			news[0].append_array(nw[0])
			news[1].append_array(nw[1])
			news[2].append_array(nw[2])
	var aside: Array = news[2]
	for i in range(0, aside.size(), 2):
		_spare[aside[i]] = aside[i + 1]
	if _snap_check > 0 and _snap_n % _snap_check == 0:
		_check_copy(es)
	# what the screen asks of the new state after every step, worked out here (on the core that steps)
	# rather than between two frames: whose is what (ids in the order of `active`), and who was hurt or
	# went idle since the last snapshot (for the alerts)
	var owned := {}
	for id in active:
		var o: int = ents[id]["owner"]
		var l = owned.get(o)
		if l == null:
			l = []
			owned[o] = l
		l.append(id)
	out["owned"] = owned
	out["hurt"] = news[0]
	out["idled"] = news[1]
	out["ents"] = es
	out["moved"] = moved
	_last_es = es


## Copies ids[from..to) into `into`. (Reads the game only: several cores may each do a stretch at once.)
## `moved`: filled with where each unit that has moved stood at the last snapshot (what's drawn eases on
## from there).
## `news`: [ids whose hp went down, ids that went from gathering, building or carrying to idle], since then.
## EVERY comparison and sum in here is between values with a declared type, and must stay so: Godot 4.8 runs an
## untyped one (`e["k"] == "u"`, `x != null`) through a note it writes into the script the first time, the kind of
## values before what to do with them; another core on the same line at that moment jumps to nowhere and the game is
## gone (gdscript_vm.cpp OPCODE_OPERATOR; seen about once in 200 starts of _pf_work). `x is Dictionary` is safe.
func _copy_ents(ids: Array, from: int, to: int, into: Dictionary, moved: Dictionary, news: Array) -> void:
	var last: Dictionary = _last_es
	var reuse: bool = _snap_reuse
	for i in range(from, to):
		var id: int = ids[i]
		var e: Dictionary = ents[id]
		# (what hasn't changed since the last snapshot, most buildings, trees and anyone standing
		# idle, keeps the copy made then: comparing is quicker than copying, and leaves nothing to clear away)
		var was_v = last.get(id)
		var had: bool = was_v is Dictionary
		var was: Dictionary = SNAP_NO_ENT
		if had:
			was = was_v
			if was == e:
				into[id] = was
				continue
		var k: String = e["k"]
		if had and (k == "u" or k == "b"):
			var hp: int = e["hp"]
			var hp0: int = was["hp"]
			if hp < hp0:
				news[0].append(id)
			if k == "u":
				var st: String = e["st"]
				var st0: String = was["st"]
				if st == "idle" and (st0 == "gather" or st0 == "build" or st0 == "return"):
					news[1].append(id)
		if k == "b":
			into[id] = e.duplicate(true)
			continue
		if k != "u":
			into[id] = e.duplicate()
			continue
		var c: Dictionary
		var sp = _spare.get(id) if had and reuse else null
		if sp is Dictionary:
			# (its other table, the one the last snapshot replaced: filled in again)
			c = sp
			c.merge(e, true)
			if c.size() != e.size():
				c.clear()
				c.merge(e)
		else:
			c = e.duplicate()
		if had:
			news[2].append(id)
			news[2].append(was)
			var x: int = e["x"]
			var y: int = e["y"]
			var x0: int = was["x"]
			var y0: int = was["y"]
			if x0 != x or y0 != y:
				moved[id] = Vector2(x0, y0)
		# (a villager's list of sites still to build is added to in place, and an order set aside
		# holds one too: those two are the unit's own in the copy)
		var q = e.get("bq")
		if q is Array:
			var ql: Array = q
			c["bq"] = SNAP_NONE if ql.is_empty() else ql.duplicate()
		var pv = e.get("prev")
		if pv is Dictionary:
			var pd: Dictionary = pv
			if not pd.is_empty():
				c["prev"] = pd.duplicate(true)
		into[id] = c


## The self-check: `es`, the copy just made, against the game itself (a copy made in full is equal to
## the game, field by field, lists and all). Counts and prints what differs.
func _check_copy(es: Dictionary, ordered := false) -> void:
	snap_checked += 1
	var bad := 0
	if es.size() != ents.size():
		bad += 1
		print("SNAP_CHECK tick %d: %d things copied, %d in the game" % [tick, es.size(), ents.size()])
	if ordered and es.keys() != ents.keys():
		bad += 1
		print("SNAP_CHECK tick %d: the things copied are in another order" % tick)
	for id in ents:
		var e: Dictionary = ents[id]
		var c = es.get(id)
		if c == null or c != e or c.size() != e.size() or c != e.duplicate(true) or is_same(c, e) or (ordered and c.keys() != e.keys()):
			bad += 1
			if bad < 6:
				var which := []
				if c != null:
					for f in e:
						if not c.has(f) or c[f] != e[f]:
							which.append(f)
					for f in c:
						if not e.has(f):
							which.append("-" + str(f))
				print("SNAP_CHECK tick %d: %s %s differs: %s" % [tick, str(e.get("t", e["k"])), str(id), "missing" if c == null else ", ".join(which)])
			continue
		# (and a unit's own lists are its own: not the game's)
		if e["k"] == "b":
			continue
		var q = e.get("bq")
		if q != null and not q.is_empty() and is_same(q, c["bq"]):
			bad += 1
			print("SNAP_CHECK tick %d: %s shares its list of sites with the game" % [tick, str(id)])
	snap_diffs += bad
	if snap_checked % 50 == 0:
		print("SNAP_CHECK: %d copies compared so far (last at tick %d, %d things), %d differences" % [snap_checked, tick, ents.size(), snap_diffs])


## The copy takes over a snapshot. Called between two frames, on the core that draws.
## Returns what it held before: thousands of small things whose clearing away takes time, so the game
## hands them to the second core to drop (game_net.gd), instead of dropping them here between frames.
func adopt(snap: Dictionary) -> Dictionary:
	var pending := events
	var old := {}
	for n in snap:
		if n != "_solid_log" and n != "events" and n != "moved" and n != "owned" and n != "hurt" and n != "idled":
			old[n] = get(n)
			set(n, snap[n])
	events = pending + snap["events"]
	# its own route grids follow the tiles that changed
	for i in snap["_solid_log"]:
		var x: int = i % N
		var y: int = i / N
		var pt := Vector2i(x, y)
		astar.set_point_solid(pt, _tile_solid(x, y, occ[i]))
		for side in side_grids:
			side_grids[side].set_point_solid(pt, _solid_for(side, x, y, occ[i]))
	# and what it had worked out from the old state is dropped
	_pf_drop()
	_near_cache.clear()
	_drop_cache.clear()
	_field_cache.clear()
	_dead_ends.clear()
	_routes.clear()
	_fine.clear()
	_fine_tick = -1
	return old


## The copy for drawing, as this game stands now. From then on this game keeps the log of changed tiles.
func make_front() -> Sim:
	var f := Sim.new(D, [], SHELL, settings)
	_solid_log = []
	f.adopt(snapshot())
	f.astar.region = astar.region
	f.astar.cell_size = astar.cell_size
	f.astar.diagonal_mode = astar.diagonal_mode
	f.astar.default_compute_heuristic = astar.default_compute_heuristic
	f.astar.default_estimate_heuristic = astar.default_estimate_heuristic
	f.astar.update()
	for y in N:
		for x in N:
			if astar.is_point_solid(Vector2i(x, y)):
				f.astar.set_point_solid(Vector2i(x, y), true)
	return f
