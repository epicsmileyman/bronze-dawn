extends Node
## Native (Rust) against GDScript, same state, same process, interleaved: movement and space.
##   godot --headless --path . res://tests/perf/nat_micro.tscn     (SCENE=extreme|large, ROUNDS=n)

func _ready() -> void:
	var lv := Benchmark.level_of(OS.get_environment("SCENE") if OS.get_environment("SCENE") != "" else "extreme")
	var civs: Array = Mods.data["civs"].keys()
	var plist := []
	for i in int(lv["players"]):
		plist.append({"peer": -(i + 1), "name": "AI %d" % (i + 1), "civ": civs[i % civs.size()]})
	var s := Sim.new(Mods.data, plist, 20261209, {"size": lv["size"], "pop_limit": "1000", "disasters": "off"})
	Benchmark.fill(s, lv["id"])
	s.path_threads = 1
	for i in 20:
		s.step()
	var nm = s._n_movement
	var ns = s._n_space
	print("native: ", s.nat_on)
	var rounds := int(OS.get_environment("ROUNDS")) if OS.get_environment("ROUNDS") != "" else 10
	var best := {}
	var probe: Array = []
	for id in s.active:
		if s.ents[id]["k"] == "u":
			probe.append(Vector2i(s.ents[id]["x"] / 1000, s.ents[id]["y"] / 1000))
	probe = probe.slice(0, 4000)
	if OS.get_environment("ONLY_GRID") == "1":
		for r in 40:
			for on in [true, false]:
				s._n_space = ns if on else null
				var t0 := Time.get_ticks_usec()
				s._build_grid()
				_best(best, ("rust" if on else "gd  ") + " _build_grid", Time.get_ticks_usec() - t0)
		rounds = 0
	for r in rounds:
		for on in [true, false]:
			s._n_space = ns if on else null
			s._n_movement = nm if on else null
			var tag := "rust" if on else "gd  "
			var t0 := Time.get_ticks_usec()
			s._build_grid()
			_best(best, tag + " _build_grid", Time.get_ticks_usec() - t0)
			t0 = Time.get_ticks_usec()
			for p in probe:
				s.walkable_for(0, p)
			_best(best, tag + " walkable_for x4000", Time.get_ticks_usec() - t0)
			t0 = Time.get_ticks_usec()
			for p in probe:
				s.nearest_free(p + Vector2i(1, 1), 3, 0)
				s.area_free(p.x, p.y, 2)
			_best(best, tag + " nearest_free+area_free x4000", Time.get_ticks_usec() - t0)
			t0 = Time.get_ticks_usec()
			for id in s.active.slice(0, 3000):
				s.units_near(Vector2i(s.ents[id].get("x", 0), s.ents[id].get("y", 0)), 3000)
			_best(best, tag + " units_near x3000", Time.get_ticks_usec() - t0)
			# a step (the game moves on: rounds alternate so both see similar states)
			s.profiling = true
			s.prof.clear()
			t0 = Time.get_ticks_usec()
			s.step()
			_best(best, tag + " whole step", Time.get_ticks_usec() - t0)
			for k in ["unit:move", "unit:gather", "unit:return", "  finding a way"]:
				if s.prof.has(k):
					_best(best, tag + " " + k.strip_edges(), int(s.prof[k][0]))
			s.profiling = false
	var keys := best.keys()
	keys.sort_custom(func(a, b): return a.substr(5) < b.substr(5) or (a.substr(5) == b.substr(5) and a < b))
	for k in keys:
		print("  %-34s best %8.2f ms" % [k, best[k] / 1000.0])
	get_tree().quit()


func _best(best: Dictionary, k: String, us: int) -> void:
	best[k] = mini(int(best.get(k, 1 << 60)), us)
