extends Node
## AI audit: computer players play a whole match on their own while this watches for anything odd:
## units stuck in place, loaded villagers never getting home, building sites nobody works on,
## idle villagers or armies, a full town that never builds houses, research points piling up,
## resources hoarded, starving, no attacks... Prints a minute-by-minute table and a list of findings.
##   AIS=normal,hard,hard,easy MAP=river SIZE=medium MINUTES=30 SEED=7 DISASTERS=on
##   godot --headless --path . res://tests/manual/ai_audit.tscn

var s: Sim
var ais: Array = []
var findings: Dictionary = {}      # kind -> {count, first, example}
var last_pos: Dictionary = {}      # unit id -> [x, y, since tick]
var loaded_since: Dictionary = {}  # villager id -> tick it first had a full load
var site_since: Dictionary = {}    # building id -> tick it was first seen unfinished with nobody on it
var cmd_counts: Array = []


func env(k: String, d: String) -> String:
	var v := OS.get_environment(k)
	return v if v != "" else d


func note(kind: String, slot: int, tick: int, example: String) -> void:
	var key := "%s|%d" % [kind, slot]
	if not findings.has(key):
		findings[key] = {"kind": kind, "slot": slot, "count": 0, "first": tick, "example": example}
	findings[key].count += 1


func _ready() -> void:
	var diffs := env("AIS", "normal,normal,hard,hard").split(",")
	var plist := []
	var teams: Array = Array(env("TEAMS", "").split(",")) if env("TEAMS", "") != "" else []
	for i in diffs.size():
		plist.append({"peer": -(i + 1), "name": "%s%d" % [diffs[i], i], "civ": "", "team": int(teams[i]) if i < teams.size() else 0})
	s = Sim.new(Mods.data, plist, int(env("SEED", "7")), {"map": env("MAP", "river"), "size": env("SIZE", "medium"),
		"disasters": env("DISASTERS", "off"), "seasons": env("SEASONS", "10")})
	for i in diffs.size():
		ais.append(SimpleAI.new(i, -(i + 1), diffs[i]))
		cmd_counts.append({})
	var ticks := int(env("MINUTES", "30")) * 60 * Sim.TPS
	var t0 := Time.get_ticks_msec()
	print("AI AUDIT  %s  map %s %s  seed %s  disasters %s" % [diffs, s.map_type, env("SIZE", "medium"), env("SEED", "7"), env("DISASTERS", "off")])
	print("min | per player: pop/cap  vil  army  bld  techs  civ  idleV  food wood clay metal research")
	for k in ticks:
		var t := s.tick + 1
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					cmd_counts[ai.slot][c.t] = cmd_counts[ai.slot].get(c.t, 0) + 1
					s.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					cmd_counts[ai.slot]["defend"] = cmd_counts[ai.slot].get("defend", 0) + 1
					s.apply_cmd(ai.peer, c)
		s.step()
		if s.tick % 100 == 0:
			_check()
		if s.tick % 600 == 0:
			_row()
		if s.winner != -2:
			print("game over at %d:%02d, winner slot %d" % [s.tick / 600, (s.tick / 10) % 60, s.winner])
			break
	_report()
	print("(%.0f s real time)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	get_tree().quit()


func _check() -> void:
	var units_by: Array = []
	for p in s.players:
		units_by.append({"vil_idle": 0, "army_idle": 0, "army": 0})
	var working_on := {}
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.k != "u" or e.owner < 0:
			continue
		if e.st == "work" or e.st == "build":
			working_on[int(e.tgt)] = true
		var civilian: bool = s.udef(e).get("can_build", false)
		if e.st == "idle":
			if civilian:
				units_by[e.owner].vil_idle += 1
			else:
				units_by[e.owner].army_idle += 1
		if not civilian:
			units_by[e.owner].army += 1
		if e.st == "attack":
			var victim: Dictionary = s.ent(int(e.get("tgt", 0)))
			if not victim.is_empty() and int(victim.get("owner", -1)) >= 0 and not s.is_enemy(e.owner, int(victim.owner)):
				note("attacking an ally or own unit", e.owner, s.tick, "%s #%d -> %s of slot %d" % [e.type, id, victim.type, victim.owner])
		# stuck: busy (not idle) but hasn't moved or worked for 60 s
		var lp = last_pos.get(id)
		var busy: bool = e.st != "idle" and s.tick - int(e.get("act_tick", -100)) > 100
		if lp == null or lp[0] != e.x or lp[1] != e.y or not busy:
			last_pos[id] = [e.x, e.y, s.tick]
		elif s.tick - int(lp[2]) >= 600:
			var tg := s.ent(int(e.get("tgt", 0)))
			note("stuck unit", e.owner, s.tick, "%s #%d '%s' at %s, target %s, path %d/%d" % [e.type, id, e.st, s.tile_of(e),
				(tg.get("type", "?") + "@" + str(Vector2i(tg.get("tx", -1), tg.get("ty", -1)))) if not tg.is_empty() else "none", int(e.pi), e.path.size()])
			last_pos[id] = [e.x, e.y, s.tick]
		# a full load that never gets home
		if civilian and int(e.carry_n) > 0 and e.st == "return":
			if not loaded_since.has(id):
				loaded_since[id] = s.tick
			elif s.tick - int(loaded_since[id]) > 1200:
				note("load not delivered in 2 min", e.owner, s.tick, "%s #%d carrying %d %s at %s" % [e.type, id, e.carry_n, e.carry_t, s.tile_of(e)])
				loaded_since[id] = s.tick
		else:
			loaded_since.erase(id)
	for p in s.players:
		if not p.alive:
			continue
		var sl: int = p.slot
		var u: Dictionary = units_by[sl]
		var vils := 0
		for id in s.active:
			var e: Dictionary = s.ents[id]
			if e.owner == sl and e.k == "u" and s.udef(e).get("can_build", false):
				vils += 1
		if u.vil_idle >= 5 and u.vil_idle * 4 > vils:
			note("many idle villagers", sl, s.tick, "%d of %d idle" % [u.vil_idle, vils])
		if p.pop >= p.pop_cap and p.pop_cap > 0 and p.pop_cap < s.max_pop:
			note("housed out (pop = cap)", sl, s.tick, "pop %d/%d  wood %d clay %d" % [p.pop, p.pop_cap, p.res.wood, p.res.clay])
		if p.get("starving", false):
			note("starving", sl, s.tick, "food %d, eats %.0f/min" % [p.res.food, p.upkeep_rate])
		for r in ["food", "wood", "clay", "metal"]:
			if int(p.res.get(r, 0)) > 3000:
				note("hoarding " + r, sl, s.tick, "%d %s" % [p.res[r], r])
		if int(p.res.get("research", 0)) > 40:
			note("research points piling up", sl, s.tick, "%d research, %d techs" % [p.res.research, p.techs.size()])
		if s.tick > 3000 and s.buildings_of(sl).all(func(id): return not s.bdef(s.ents[id]).get("is_capital", false)):
			note("no Village Center after 5 min", sl, s.tick, "")
	# building sites with nobody working on them
	for id in s.active:
		var b: Dictionary = s.ents[id]
		if b.k != "b" or b.done or b.owner < 0:
			continue
		if working_on.has(id):
			site_since.erase(id)
		elif not site_since.has(id):
			site_since[id] = s.tick
		elif s.tick - int(site_since[id]) > 1800:
			note("building site abandoned 3 min", b.owner, s.tick, "%s at (%d,%d) %d%%" % [b.type, b.tx, b.ty, int(b.prog) * 100 / maxi(1, int(s.stat(b, "build_time", 20) * Sim.TPS * 1000))])
			site_since[id] = s.tick


func _row() -> void:
	var line := "%2d |" % (s.tick / 600)
	for p in s.players:
		if not p.alive:
			line += "  (out)                                         |"
			continue
		var vil := 0
		var army := 0
		var idle := 0
		for id in s.active:
			var e: Dictionary = s.ents[id]
			if e.owner == p.slot and e.k == "u":
				if s.udef(e).get("can_build", false):
					vil += 1
					if e.st == "idle":
						idle += 1
				else:
					army += 1
		var civ: String = "-" if s.is_wanderer(p.slot) else str(p.civ).substr(0, 4)
		line += " %3d/%-3d %2d %3d %3d %2d %4s i%-2d %4d %4d %4d %4d r%-3d|" % [p.pop, p.pop_cap, vil, army, s.buildings_of(p.slot).size(),
			p.techs.size(), civ, idle, p.res.food, p.res.wood, p.res.clay, p.res.metal, int(p.res.get("research", 0))]
	print(line)


func _report() -> void:
	print("\n---- per player")
	for p in s.players:
		var st: Dictionary = p.get("stats", {})
		var types := {}
		for id in s.buildings_of(p.slot):
			var b: Dictionary = s.ents[id]
			types[b.type] = types.get(b.type, 0) + 1
		print("%s (%s): alive %s, attacks launched %d, techs %s" % [p.name, ais[p.slot].difficulty, p.alive, ais[p.slot].attack_wave, p.techs.keys()])
		print("   buildings %s" % [types])
		print("   stats %s" % [st])
		print("   commands %s" % [cmd_counts[p.slot]])
	print("\n---- findings")
	if findings.is_empty():
		print("none")
	var keys := findings.keys()
	keys.sort()
	for k in keys:
		var f: Dictionary = findings[k]
		print("[%s] slot %d: %d times, first at %d:%02d  e.g. %s" % [f.kind, f.slot, f.count, int(f.first) / 600, (int(f.first) / 10) % 60, f.example])
