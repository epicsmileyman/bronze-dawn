class_name Sim
extends "res://scripts/sim/sim_buildings.gd"
## THE SIMULATION. This file is the end of the chain in scripts/sim/ (see sim_base.gd for the order);
## it holds the constructor, the main step(), the per-unit update dispatch, teams, victory and the checksum.


func _init(data: Dictionary, plist: Array, seed_value: int, game_settings: Dictionary = {}) -> void:
	D = data
	settings = game_settings
	if seed_value == SHELL and plist.is_empty():
		return               # (a copy for drawing: everything else comes from the first snapshot)
	rng_state = (seed_value & 0x7fffffff) | 1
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


func _update_unit(e: Dictionary) -> void:
	if e["st"] == "drown":
		# fallen in the river: struggling, then under (see _drown_on)
		if tick - int(e.get("drown_at", tick)) >= DROWN_SECONDS * TPS:
			splash_fx.append({"x": int(e["x"]), "y": int(e["y"]), "tick": tick})
			_count_death(e)
			kill(e)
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
	if not players[a]["alive"] or not players[b]["alive"]:
		return true
	var ta: int = players[a]["team"]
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
		for u in b.get("garrison", []):
			if _is_villager(u):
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
		if not has_cap and not p.get("founded", false):
			for id in active:
				var e: Dictionary = ents[id]
				if e["owner"] == p["slot"] and e["k"] == "u" and "leader" in udef(e).get("tags", []):
					has_cap = true
					break
		if not has_cap:
			p["alive"] = false
			emit_event(-1, "%s has been defeated!" % p["name"])
			_go_awol(p["slot"])
		# a founded town with no villagers left and no way to make another is finished too
		elif p.get("founded", false) and not _has_or_can_make_villager(p):
			p["alive"] = false
			emit_event(-1, "%s has been defeated (no villagers left)!" % p["name"])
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
	h = (h * 31 + roads.size() * 7 + wear.size()) & 0x7fffffff
	return h


# ================================================================ a copy for drawing (the step on a second core)
# With "multi-core" on, the game steps on a second processor core while the first goes on drawing.
# The two must never touch the same data at the same moment, so there are two Sims: this one, the real
# game, stepped on the second core; and a copy for drawing (make_front), which everything on screen
# reads. After each step the real one makes a snapshot of itself (on the second core), and the copy
# takes it over between two frames (adopt). The copy is never stepped and never given orders.
const SHELL := -999
## What the copy keeps apart from the real game (bits): 1 the game's data tables, 2 units' words, 4 units' routes.
static var mc_own := 0
const SNAP_NONE: Array = []     # the empty list every copied unit with nothing queued shares (never changed)
## Not copied: tools of the step itself (the route grids are objects and are kept up from the log of
## changed tiles; the rest are things worked out along the way and worked out again when asked for).
const SNAP_SKIP := ["astar", "side_grids", "D", "settings", "prof", "profiling", "stepping", "_dead_ends", "_routes", "_near_cache",
	"_drop_cache", "_field_cache", "_fine", "_fine_tick", "_fine_at", "_moved", "_step_ids", "_solid_log", "_snap_names", "_last_es", "_opened", "_dead_ver", "_own_words", "snap_split_min", "ents", "events"]


## Everything the copy needs, as of now. Called on the core that steps, between steps.
## `helpers`: how many more cores share the copying of the units, buildings and resources (0: none;
## that is most of the work, and nothing changes the game while it is copied, so it splits cleanly).
func snapshot(helpers := 0) -> Dictionary:
	if _snap_names.is_empty():
		for p in get_property_list():
			if (p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and p["type"] != TYPE_OBJECT and not SNAP_SKIP.has(p["name"]):
				_snap_names.append(p["name"])
	var out := {}
	for n in _snap_names:
		var v = get(n)
		var ty := typeof(v)
		out[n] = v.duplicate(true) if ty == TYPE_DICTIONARY or ty == TYPE_ARRAY else v
	# every unit, building and resource: a copy of its own (buildings through and through: they hold
	# lists; a unit's or resource's lists are never changed in place, only replaced, so they can be shared)
	var ids: Array = ents.keys()
	var es := {}
	var moved := {}        # unit id -> where it stood at the last snapshot, for those that have moved since
	if helpers <= 0 or ids.size() < snap_split_min:
		var missed1: Array = []
		_copy_ents(ids, 0, ids.size(), es, moved, _own_words, missed1, mc_own)
		_learn_words(missed1)
	else:
		var parts: Array = []
		var moves: Array = []
		for i in helpers + 1:
			parts.append({})
			moves.append({})
		var n := ids.size()
		var k := helpers + 1
		var words: Dictionary = _own_words
		var flags := mc_own
		var missed: Array = []
		for i in k:
			missed.append([])
		var group := WorkerThreadPool.add_group_task(func(i: int): _copy_ents(ids, n * i / k, n * (i + 1) / k, parts[i], moves[i], words, missed[i], flags), k, k, true)
		WorkerThreadPool.wait_for_group_task_completion(group)
		for p in parts:
			es.merge(p)
		for mv in moves:
			moved.merge(mv)
		for ms in missed:
			_learn_words(ms)
	out["ents"] = es
	out["moved"] = moved
	_last_es = es
	# (what happened, for the messages on screen: handed over, not kept)
	out["events"] = events
	events = []
	out["_solid_log"] = _solid_log if _solid_log != null else []
	if _solid_log != null:
		_solid_log = []
	return out


## Copies ids[from..to) into `into`. (Reads the game only: several cores may each do a stretch at once.)
## `moved`: filled with where each unit that has moved stood at the last snapshot (what's drawn eases on
## from there).
## `own`: this copier's own copies of the words the game uses ("u", "move", "villager"...). The two
## cores must not share them: every time a word is read its use-count is bumped, and two cores bumping
## the same count all day slow each other down (measured: everything on the second core 1.45 times slower).
## `missed`: words met that `own` has no copy of yet (it is only read here; they are added afterwards,
## by the one core that steps, and used from the next snapshot on).
func _copy_ents(ids: Array, from: int, to: int, into: Dictionary, moved: Dictionary, own: Dictionary, missed: Array, flags: int) -> void:
	var own_words := (flags & 2) != 0
	var own_paths := (flags & 4) != 0
	# (a list of this call's own: several cores going through one shared list at once crashed the engine)
	var word_keys := ["k", "type", "st", "carry_t", "key", "gather_t", "rt"]
	var last: Dictionary = _last_es
	for i in range(from, to):
		var id = ids[i]
		var e: Dictionary = ents[id]
		# (what hasn't changed since the last snapshot, most buildings, trees and anyone standing
		# idle, keeps the copy made then: comparing is quicker than copying, and leaves nothing to clear away)
		var was = last.get(id)
		if was != null and was == e:
			into[id] = was
			continue
		if e["k"] == "b":
			into[id] = e.duplicate(true)
			continue
		var c := e.duplicate()
		if e["k"] == "u":
			if was != null and (was["x"] != e["x"] or was["y"] != e["y"]):
				moved[id] = Vector2(was["x"], was["y"])
			if own_paths:
				c["path"] = SNAP_NONE if e["path"].is_empty() else e["path"].duplicate()
			if own_words:
				for sk in word_keys:
					var w = c.get(sk)
					if typeof(w) == TYPE_STRING:
						var mine = own.get(w)
						if mine == null:
							if missed.size() < 64:
								missed.append(w)
						else:
							c[sk] = mine
			# (a villager's list of sites still to build is added to in place, and an order set aside
			# holds one too: those two are the unit's own in the copy)
			var q = e.get("bq")
			if q != null:
				c["bq"] = SNAP_NONE if q.is_empty() else q.duplicate()
			var pv = e.get("prev")
			if pv != null and not pv.is_empty():
				c["prev"] = pv.duplicate(true)
		into[id] = c


## Words the copiers met and had no copy of: a copy of each is made for the copies to hold.
func _learn_words(words: Array) -> void:
	for w in words:
		if not _own_words.has(w):
			_own_words[w] = (w as String).to_utf8_buffer().get_string_from_utf8()


## The copy takes over a snapshot. Called between two frames, on the core that draws.
## Returns what it held before: thousands of small things whose clearing away takes time, so the game
## hands them to the second core to drop (game_net.gd), instead of dropping them here between frames.
func adopt(snap: Dictionary) -> Dictionary:
	var pending := events
	var old := {}
	for n in snap:
		if n != "_solid_log" and n != "events" and n != "moved":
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
	if (mc_own & 1) != 0:
		# (the copy keeps the tables everyone had; the real game, on its own core, gets tables of its own)
		D = D.duplicate(true)
		settings = settings.duplicate(true)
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
