extends Node
## Times a battle: the Small benchmark game, armies put in the middle (as the benchmark's battle scene
## does), the game stepped by hand. Prints where each step's time goes. STEPS=200 by default.

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	Net.single_player("Prof")
	var lv := Benchmark.level_of(OS.get_environment("LEVEL") if OS.get_environment("LEVEL") != "" else "small")
	for i in int(lv.players) - 1:
		Net.add_ai()
	Net.set_setting("size", lv.size)
	Net.set_setting("pop_limit", "1000")
	Net.set_setting("seed", 20261209)
	Net.set_setting("disasters", "off")
	Net.set_setting("bench", lv.id)
	Net.start_game()
	await get_tree().process_frame
	await get_tree().process_frame
	var g = main.game
	g.set_process(false)
	var s: Sim = g.sim
	var b := Benchmark.new(main, "small")
	b._s = s
	var n := b._start_battle()
	b.free()
	var steps := int(OS.get_environment("STEPS")) if OS.get_environment("STEPS") != "" else 200
	for i in 20:
		s.step()
	s.profiling = true
	var t0 := Time.get_ticks_usec()
	for i in steps:
		s.step()
	var total := Time.get_ticks_usec() - t0
	var alive := 0
	for id in s.active:
		if s.ents[id].k == "u":
			alive += 1
	print("battle_prof: %d put in, %d units alive after, %.2f ms a step, checksum %d" % [n, alive, total / 1000.0 / steps, s.checksum()])
	var keys: Array = s.prof.keys()
	keys.sort_custom(func(a, c): return s.prof[a][0] > s.prof[c][0])
	for k in keys:
		var v: Array = s.prof[k]
		print("  %-24s %7.2f ms a step  %8.1f calls  %6.1f us each  slowest %5.1f ms" % [k, v[0] / 1000.0 / steps, float(v[1]) / steps, float(v[0]) / maxi(1, v[1]), v[2] / 1000.0])
	get_tree().quit()
