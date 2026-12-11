extends Node
## AI-only match with the rule checks (scripts/sim/sim_checks.gd) after every tick (the whole-map scan
## every 50). Reports the first tick each rule broke. TICKS=24000 covers the first winter (min 30-40).
func _ready() -> void:
	var ticks := int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 7200
	var n := int(OS.get_environment("AIS")) if OS.get_environment("AIS") != "" else 4
	var plist := []
	for i in n:
		plist.append({"peer": -(i + 1), "name": "AI%d" % i, "civ": "", "team": 0})
	var s := Sim.new(Mods.data, plist, 9191, {"map": "river", "size": "large", "resources": "normal", "pop_limit": "300"})
	var ais := []
	for i in n:
		ais.append(SimpleAI.new(i, -(i + 1), "hard"))
	var first := {}      # rule kind -> first message
	var check_us := 0
	var t0 := Time.get_ticks_msec()
	for k in ticks:
		var t := s.tick + 1
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					s.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					s.apply_cmd(ai.peer, c)
		s.step()
		var tc := Time.get_ticks_usec()
		var broken := SimChecks.run(s, s.tick % 50 == 0)
		check_us += Time.get_ticks_usec() - tc
		for v in broken:
			var kind: String = RegEx.create_from_string("[0-9]+").sub(v.split(":")[0], "#", true)
			if not first.has(kind):
				first[kind] = "tick %d: %s" % [s.tick, v]
				print("FAIL: rule broken at tick %d (%d:%02d): %s" % [s.tick, s.tick / 600, (s.tick / 10) % 60, v])
		if s.tick % 3000 == 0:
			var units := 0
			var elite := 0
			for id in s.active:
				if s.ents[id].k == "u":
					units += 1
					if s.ents[id].type.begins_with("elite_"):
						elite += 1
			print("  minute %d: %d units (%d elite), %d rules broken so far (%.0f s, checks %.2f ms/tick)" % [s.tick / 600, units, elite, first.size(), (Time.get_ticks_msec() - t0) / 1000.0, check_us / 1000.0 / s.tick])
	print("===== INVARIANTS QA: %d ticks, %d rules broken =====" % [ticks, first.size()])
	get_tree().quit(1 if first.size() > 0 else 0)
