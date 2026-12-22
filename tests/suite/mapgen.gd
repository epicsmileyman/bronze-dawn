extends Node
## Generates every map type and size and checks every base can reach every other.
func _ready() -> void:
	var plist := []
	for i in 8:
		plist.append({"peer": -(i + 1), "name": "P%d" % i, "civ": ""})
	var all_ok := true
	for m in ["river", "desert", "plains", "lakes", "random"]:
		for sz in ["small", "medium", "large", "huge"]:
			for np in [2, 4, 8]:
				var t0 := Time.get_ticks_msec()
				var s := Sim.new(Mods.data, plist.slice(0, np), 1000 + np, {"map": m, "size": sz, "resources": "normal"})
				var ok := true
				for i in range(1, np):
					var a := s.nearest_free(s.start_tiles[0] + Vector2i(0, 2))
					var b := s.nearest_free(s.start_tiles[i] + Vector2i(0, 2))
					if s.astar.get_id_path(a, b).is_empty():
						ok = false
				var wet := 0
				for st in s.start_tiles:
					if s._water_near(st.x, st.y, 4):
						wet += 1
				if wet > 0:
					ok = false
					print("  spawn next to water: ", m, " ", sz, " ", np)
				var counts := {}
				for id in s.order:
					var e: Dictionary = s.ents[id]
					if e.k == "r":
						counts[e.rtype] = counts.get(e.rtype, 0) + e.amount
				if not ok: all_ok = false
				if np == 2 or not ok:
					print("%-7s %-6s %d players  N=%d  %s  connected=%s  %dms  res=%s" % [m, sz, np, s.N, s.map_type, ok, Time.get_ticks_msec() - t0, counts])
	for r in ["scarce", "normal", "rich", "very_rich"]:
		var s := Sim.new(Mods.data, plist.slice(0, 2), 7, {"map": "river", "size": "medium", "resources": r, "start_res": "high"})
		var tot := 0
		for id in s.order:
			if s.ents[id].k == "r": tot += s.ents[id].amount
		print("richness %-9s total map resources %d   start food %d" % [r, tot, s.players[0].res.food])
	print("ALL CONNECTED: ", all_ok)
	if not all_ok:
		print("FAIL: a base can't reach another, or starts beside water (lines above)")
	get_tree().quit()
