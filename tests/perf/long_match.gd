extends Node
## A long match left to the computer players: 8 Hard AIs, huge map, a high population limit.
## Prints how big things get and what a game tick costs as the match grows.
func _ready() -> void:
	var n := 8
	var ticks := int(OS.get_environment("TICKS") if OS.get_environment("TICKS") != "" else "18000")
	var pop := OS.get_environment("POP") if OS.get_environment("POP") != "" else "500"
	var plist := []
	for i in n:
		plist.append({"peer": -(i + 1), "name": "AI%d" % i, "civ": ""})
	var s := Sim.new(Mods.data, plist, 4242, {"map": "river", "size": "huge", "resources": "normal", "pop_limit": pop})
	var rec: Replay = Replay.start(4242, plist, [], {}, {}, 0) if OS.get_environment("REC") == "1" else null   # REC=1: measure recording cost
	var ais := []
	for i in n:
		ais.append(SimpleAI.new(i, -(i + 1), "hard"))
	var t_block := Time.get_ticks_usec()
	var prof_from := int(OS.get_environment("PROF_FROM") if OS.get_environment("PROF_FROM") != "" else "-1")
	var t_think := 0
	var t_def := 0
	var worst := 0
	for k in ticks:
		var t := s.tick + 1
		var ta := Time.get_ticks_usec()
		if prof_from > 0 and s.tick == prof_from:
			s.profiling = true
		for ai in ais:
			var a0 := Time.get_ticks_usec()
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					if rec: rec.add(t, ai.peer, c)
					s.apply_cmd(ai.peer, c)
			var a1 := Time.get_ticks_usec()
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					if rec: rec.add(t, ai.peer, c)
					s.apply_cmd(ai.peer, c)
			if s.profiling:
				t_think += a1 - a0
				t_def += Time.get_ticks_usec() - a1
		s.step()
		worst = maxi(worst, Time.get_ticks_usec() - ta)
		if rec and s.tick % 50 == 0:
			rec.sum(s.tick, s.checksum())
		if s.tick % 3000 == 0:
			var h0 := Time.get_ticks_usec()
			s.entity_hashes()
			var h1 := Time.get_ticks_usec()
			SimChecks.run(s, false, 3, 10)
			var h2 := Time.get_ticks_usec()
			SimChecks.run(s, true, 0, 10)
			print("   online fingerprints %.1f ms (every 5 s) | rule checks %.1f ms (every 5 s), part 0 + map scan %.1f ms (every 5 min)" % [(h1 - h0) / 1000.0, (h2 - h1) / 1000.0, (Time.get_ticks_usec() - h2) / 1000.0])
			if rec:
				var r0 := Time.get_ticks_usec()
				rec.save()
				var save_ms := (Time.get_ticks_usec() - r0) / 1000   # game-thread cost
				rec.flush()
				var n_cmds := 0
				var allc: Dictionary = rec.all_cmds()
				for tk in allc:
					n_cmds += allc[tk].size()
				print("   recording: %d commands, file %d KB, save took %d ms" % [n_cmds, FileAccess.get_file_as_bytes(rec.path).size() / 1024, save_ms])
			var units := 0
			var blds := 0
			for id in s.active:
				if s.ents[id].k == "u":
					units += 1
				elif s.ents[id].owner >= 0:
					blds += 1
			print("minute %2d: %4d units, %4d buildings | %.1f ms/tick (worst %.0f ms)" % [s.tick / 600, units, blds,
				(Time.get_ticks_usec() - t_block) / 1000.0 / 3000.0, worst / 1000.0])
			t_block = Time.get_ticks_usec()
			worst = 0
			if s.profiling:
				print("   AI think %.1f ms/tick, defend %.1f ms/tick" % [t_think / 1000.0 / (s.tick - prof_from), t_def / 1000.0 / (s.tick - prof_from)])
				var keys: Array = s.prof.keys()
				keys.sort_custom(func(a, b): return s.prof[a][0] > s.prof[b][0])
				for key in keys:
					var v: Array = s.prof[key]
					print("   %-14s %.1f ms/tick  calls %d  avg %.1f us" % [key, v[0] / 1000.0 / (s.tick - prof_from), v[1], float(v[0]) / maxi(1, v[1])])
				var ap := {}
				for ai in ais:
					for pk in ai.get("prof") if ai.get("prof") != null else {}:
						ap[pk] = ap.get(pk, 0) + ai.prof[pk]
				for pk in ap:
					print("   ai %-10s %.2f ms/tick (whole game)" % [pk, ap[pk] / 1000.0 / s.tick])
				get_tree().quit()
	get_tree().quit()
