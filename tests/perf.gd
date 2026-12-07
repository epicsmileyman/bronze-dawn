extends Node
## Big-game profile: 8 Hard computer players on the huge map.
func _ready() -> void:
	var n := int(OS.get_environment("PLAYERS") if OS.get_environment("PLAYERS") != "" else "8")
	var ticks := int(OS.get_environment("TICKS") if OS.get_environment("TICKS") != "" else "6000")
	var plist := []
	for i in n:
		plist.append({"peer": -(i + 1), "name": "AI%d" % i, "civ": ""})
	var s := Sim.new(Mods.data, plist, 2024, {"map": "river", "size": "huge", "resources": "rich"})
	s.profiling = true
	var ais := []
	for i in n:
		ais.append(SimpleAI.new(i, -(i + 1), "hard"))
	var t_ai := 0
	var t_def := 0
	var t_all := Time.get_ticks_usec()
	var worst := 0
	var last_report := 0
	for k in ticks:
		var t := s.tick + 1
		var ta := Time.get_ticks_usec()
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					s.apply_cmd(ai.peer, c)
		var tb := Time.get_ticks_usec()
		for ai in ais:
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					s.apply_cmd(ai.peer, c)
		var tc := Time.get_ticks_usec()
		var before := {}
		for key in s.prof:
			before[key] = [s.prof[key][0], s.prof[key][1]]
		s.step()
		var td := Time.get_ticks_usec()
		if td - tc > 25000:
			var parts := []
			for key in s.prof:
				var d: int = s.prof[key][0] - int(before.get(key, [0, 0])[0])
				if d > 1500:
					parts.append("%s %.1f ms in %d calls" % [key, d / 1000.0, s.prof[key][1] - int(before.get(key, [0, 0])[1])])
			print("    in tick %d: %s" % [s.tick, ", ".join(parts)])
		t_ai += tb - ta
		t_def += tc - tb
		if td - ta > 25000:
			print("  slow tick %d: %.1f ms (AI think %.1f, AI defend %.1f, step %.1f)" % [s.tick, (td - ta) / 1000.0, (tb - ta) / 1000.0, (tc - tb) / 1000.0, (td - tc) / 1000.0])
		worst = maxi(worst, td - ta)
		if s.tick - last_report >= 1500:
			last_report = s.tick
			var units := 0
			for id in s.order:
				if s.ents[id].k == "u":
					units += 1
			print("t=%d  entities %d  units %d  avg %.2f ms/tick so far" % [s.tick, s.order.size(), units, (Time.get_ticks_usec() - t_all) / 1000.0 / s.tick])
	var total := (Time.get_ticks_usec() - t_all) / 1000.0
	print("\nTOTAL %.0f ms for %d ticks = %.2f ms/tick (worst tick %.1f ms)" % [total, ticks, total / ticks, worst / 1000.0])
	print("  AI think   %.0f ms (%.1f%%)" % [t_ai / 1000.0, t_ai / 10.0 / total])
	print("  AI defend  %.0f ms (%.1f%%)" % [t_def / 1000.0, t_def / 10.0 / total])
	var keys: Array = s.prof.keys()
	keys.sort_custom(func(a, b): return s.prof[a][0] > s.prof[b][0])
	for key in keys:
		var v: Array = s.prof[key]
		print("  %-14s %7.0f ms (%4.1f%%)  calls %8d  avg %.1f us  slowest %.1f ms" % [key, v[0] / 1000.0, v[0] / 10.0 / total, v[1], float(v[0]) / maxi(1, v[1]), v[2] / 1000.0])
	get_tree().quit()
