extends Node
## What multi-core costs and gives: the population-cap game (LEVEL=extreme) runs as it does for a player, and the
## second core's work is added up (game_base.gd thread_us) with the GDScript copy and the native one taking turns,
## with the helping cores a PC of 4, 8 or 16 processor threads would lend. TURNS=2 STEPS=20. Then multi-core off.
##   taskset -c 0 godot --headless --path . res://tests/perf/mc_cost.tscn      one core for everything
const HELP := {4: 0, 8: 2, 16: 5}         # (game_net.gd _set_multi_core)


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	Settings.values["multi_core"] = true
	Net.single_player("Cost")
	var lv := Benchmark.level_of(OS.get_environment("LEVEL") if OS.get_environment("LEVEL") != "" else "extreme")
	for i in int(lv.players) - 1:
		Net.add_ai()
	Net.set_setting("size", lv.size)
	Net.set_setting("pop_limit", "1000")
	Net.set_setting("seed", 20261209)
	Net.set_setting("bench", lv.id)
	Net.start_game()
	await get_tree().process_frame
	await get_tree().process_frame
	var g = main.game
	g.rec = null
	var steps := maxi(4, int(OS.get_environment("STEPS")) if OS.get_environment("STEPS") != "" else 20)
	var turns := maxi(1, int(OS.get_environment("TURNS")) if OS.get_environment("TURNS") != "" else 2)
	await _run_on(g, 20)
	var sums := {}
	for turn in turns:
		for threads in HELP:
			for native in [false, true]:
				var s: Sim = g.authority()
				s._nat_copy = native
				for w in ["_last_es", "_prev_es", "_spare", "_last_vars"]:
					s.set(w, {})
				g._helpers = HELP[threads]
				await _run_on(g, 5)
				var us0: Array = g.thread_us.duplicate()
				var t0 := Time.get_ticks_usec()
				var fr := Engine.get_process_frames()
				await _run_on(g, steps)
				var n: int = g.thread_us[4] - us0[4]
				var row: Array = [n, Time.get_ticks_usec() - t0, Engine.get_process_frames() - fr]
				for i in 4:
					row.append(g.thread_us[i] - us0[i])
				var k := "%2d threads (%d helping cores), copy in %s" % [threads, HELP[threads], "Rust    " if native else "GDScript"]
				if not sums.has(k):
					sums[k] = [0, 0, 0, 0, 0, 0, 0]
				for i in row.size():
					sums[k][i] += row[i]
	for k in sums:
		var r: Array = sums[k]
		var n: float = maxf(1.0, r[0])
		print("mc_cost: %s: orders %.1f, step %.1f, checks %.1f, copy %.1f = %.1f ms a step on the second core; %d frames a step" % [k,
			r[3] / n / 1000.0, r[4] / n / 1000.0, r[5] / n / 1000.0, r[6] / n / 1000.0, (r[3] + r[4] + r[5] + r[6]) / n / 1000.0, r[2] / n])
	Settings.values["multi_core"] = false
	await _run_on(g, 5)
	var t := Time.get_ticks_usec()
	var at: int = g.sim.tick
	for i in steps:
		g.sim.step()
	print("mc_cost: multi-core off: %.1f ms a step on the core that draws" % ((Time.get_ticks_usec() - t) / 1000.0 / (g.sim.tick - at)))
	get_tree().quit()


func _run_on(g, n: int) -> void:
	var to: int = g.sim.tick + n
	var t0 := Time.get_ticks_msec()
	while g.sim.tick < to and Time.get_ticks_msec() - t0 < 60000:
		g.acc = maxf(g.acc, 0.11)
		await get_tree().process_frame
