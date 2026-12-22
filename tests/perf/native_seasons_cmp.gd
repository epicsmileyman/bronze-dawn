extends Node
## The rare things of sim_seasons.gd / sim_spawn.gd, played twice in step, once on the native (Rust) code
## and once on the GDScript, and compared every step: the checksum, the random numbers, the disaster, the
## messages to the players, and every unit, building, resource and player field by field (in the order of
## their fields). The benchmark games of step_ref / native_cmp never have a disaster or a famine.
##
##   godot --headless --path . res://tests/perf/native_seasons_cmp.tscn
##   SCENES=year,blizzard,famine   (default: all three)
##       year      one-minute seasons, a disaster in every season (flood, wildfire, locusts, blizzard), 2,500 steps
##       blizzard  the game starts in winter, some villagers are slaves, a blizzard at once, 500 steps
##       famine    nobody has food: starving, eating the dead, hunting each other, the free villager, 1,400 steps
##   NATIVE=...    what the native side runs (default "spawn,seasons")
## Prints "NATIVE_SEASONS_CMP OK" or the first difference (exit code 1).

const SEED := 20261209


func _ready() -> void:
	var scenes := OS.get_environment("SCENES") if OS.get_environment("SCENES") != "" else "year,blizzard,famine"
	var bad := false
	for sc in scenes.split(",", false):
		if not _run(sc):
			bad = true
	print("NATIVE_SEASONS_CMP %s" % ("FAIL" if bad else "OK"))
	get_tree().quit(1 if bad else 0)


func _make(sc: String, native: String) -> Array:
	var lv := Benchmark.level_of("small")
	var civs: Array = Mods.data["civs"].keys()
	var plist := []
	for i in 3:
		plist.append({"peer": -(i + 1), "name": "AI %d" % (i + 1), "civ": civs[i % civs.size()]})
	Sim.nat_want = native
	var s := Sim.new(Mods.data, plist, SEED, {"size": lv["size"], "pop_limit": "300", "seasons": "1",
		"disasters": "on" if sc == "year" else "off", "slavery": "on"})
	Sim.nat_want = ""
	Benchmark.fill(s, lv["id"])
	match sc:
		"blizzard":
			s.season_shift = 3
			var k := 0
			for id in s.active:
				var e: Dictionary = s.ents[id]
				if e["k"] == "u" and s._is_villager(e):
					k += 1
					if k % 5 == 0:
						e["slave"] = true
			s._update_pop()
			s.force_disaster("winter")
		"famine":
			# player 0 has no villagers at all (the free villager); the others only go hungry
			for id in s.active.duplicate():
				var e: Dictionary = s.ents.get(id, {})
				if not e.is_empty() and e["k"] == "u" and e["owner"] == 0 and s._is_villager(e):
					s.kill(e)
			s._update_pop()
	var ais := []
	for p in plist:
		ais.append(SimpleAI.new(s.peer_slot[p["peer"]], p["peer"], "normal"))
	return [s, ais]


func _advance(sc: String, s: Sim, ais: Array) -> void:
	var t := s.tick + 1
	if sc == "famine":
		for p in s.players:
			p["res"]["food"] = 0
			if p["slot"] == 0:
				for r in p["res"]:
					p["res"][r] = 0
			if p["starving"] and int(p["starve_since"]) > t - 2000:
				p["starve_since"] = t - 2000      # (deep in the famine at once)
	for ai in ais:
		if (t + ai.slot) % ai.every == 5 % ai.every:
			for c in ai.think(s):
				s.apply_cmd(ai.peer, c)
		if (t + ai.slot) % 10 == 7:
			for c in ai.defend(s):
				s.apply_cmd(ai.peer, c)
	s.step()


## The first difference between the two games (a: native, b: GDScript), "" when they are the same.
static func diff(a: Sim, b: Sim) -> String:
	if a.checksum() != b.checksum():
		return "checksum %d / %d" % [a.checksum(), b.checksum()]
	if a.rng_state != b.rng_state:
		return "random numbers %d / %d" % [a.rng_state, b.rng_state]
	if str(a.disaster) != str(b.disaster):
		return "disaster\n  native: %s\n  script: %s" % [a.disaster, b.disaster]
	if str(a.events) != str(b.events):
		for i in maxi(a.events.size(), b.events.size()):
			if i >= a.events.size() or i >= b.events.size() or str(a.events[i]) != str(b.events[i]):
				return "message %d\n  native: %s\n  script: %s" % [i, a.events[i] if i < a.events.size() else "-", b.events[i] if i < b.events.size() else "-"]
	if a.order != b.order or a.active != b.active:
		return "the lists of what is in the game"
	for id in a.order:
		var ea: Dictionary = a.ents[id]
		var eb: Dictionary = b.ents[id]
		if str(ea) != str(eb):
			for k in ea:
				if not eb.has(k) or str(ea[k]) != str(eb[k]):
					return "entity %d (%s %s) field %s: native %s, script %s" % [id, ea["k"], ea["type"], k, ea[k], eb.get(k, "<none>")]
			return "entity %d (%s %s): fields or their order\n  native: %s\n  script: %s" % [id, ea["k"], ea["type"], ea.keys(), eb.keys()]
	for i in a.players.size():
		var pa: Dictionary = a.players[i]
		var pb: Dictionary = b.players[i]
		for k in pa:
			if k != "cache" and (not pb.has(k) or str(pa[k]) != str(pb[k])):
				return "player %d field %s: native %s, script %s" % [i, k, pa[k], pb.get(k, "<none>")]
		if str(pa.keys()) != str(pb.keys()) or str(pa["cache"]) != str(pb["cache"]):
			return "player %d: fields, their order, or the worked-out numbers" % i
	for v in ["flood_mask", "dying", "scorch", "stains", "splash_fx", "loot_fx", "_bgrid", "_rgrid", "_owned_b", "_rver", "_bver", "disaster_n", "_cold_set"]:
		if str(a.get(v)) != str(b.get(v)):
			return "the game's %s" % v
	return ""


func _run(sc: String) -> bool:
	var want := OS.get_environment("NATIVE") if OS.get_environment("NATIVE") != "" else "spawn,seasons"
	var chance = Mods.data["game"].get("disasters", {}).get("chance", 10)
	if sc == "year":
		Mods.data["game"]["disasters"]["chance"] = 100
	var a: Array = _make(sc, want)
	var b: Array = _make(sc, "off")
	var sa: Sim = a[0]
	var sb: Sim = b[0]
	var steps: int = {"year": 2500, "blizzard": 500, "famine": 1400}.get(sc, 300)
	if OS.get_environment("STEPS") != "":
		steps = int(OS.get_environment("STEPS"))
	print("native_seasons_cmp %s: %d active; native side runs %s, the other %s; %d steps" % [sc, sa.active.size(), sa.nat_on, sb.nat_on, steps])
	var seen := {}
	var why := diff(sa, sb)
	var i := 0
	while why == "" and i < steps:
		_advance(sc, sa, a[1])
		_advance(sc, sb, b[1])
		i += 1
		why = diff(sa, sb)
		for ev in sb.events:
			var m := str(ev["msg"]).substr(0, 28)
			seen[m] = int(seen.get(m, 0)) + 1
		if not sb.disaster.is_empty():
			seen["(disaster: %s)" % sb.disaster["id"]] = 1
		sa.events.clear()
		sb.events.clear()
	Mods.data["game"]["disasters"]["chance"] = chance
	var units := 0
	for id in sb.active:
		if sb.ents[id]["k"] == "u":
			units += 1
	print("  what happened: %s; %d units left" % [seen, units])
	if why != "":
		print("native_seasons_cmp %s: DIFFERENT at step %d: %s" % [sc, i, why])
		return false
	print("native_seasons_cmp %s: the same for %d steps" % [sc, steps])
	return true
