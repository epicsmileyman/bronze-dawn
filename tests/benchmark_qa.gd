extends Node
## The benchmark (Settings > Benchmark on the title screen): the tab and its Run button are there, a
## short run of the Small level plays by itself, writes its report (every section in it) to
## user://benchmarks, comes back to the title screen and shows the report. OUT=<prefix> saves pictures.
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("  ok: " if ok else "  FAIL: ") + what)
	if not ok:
		fails += 1


func _shot(name: String) -> void:
	if OS.get_environment("OUT") != "":
		for i in 3:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [OS.get_environment("OUT"), name])


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	main.show_settings(true)
	main.settings_panel.show_tab("Benchmark")
	await get_tree().process_frame
	var sp = main.settings_panel
	check(sp.pages.has("Benchmark") and sp.pages["Benchmark"].visible, "Settings has a Benchmark tab")
	check(sp.bench_go != null and sp.bench_pick.item_count == 1 + Benchmark.LEVELS.size(), "with a Run button and a level picker (all + %d levels)" % Benchmark.LEVELS.size())
	await _shot("tab")
	var got := []
	sp.benchmark_requested.connect(func(which): got.append(which))
	sp.bench_pick.select(1)
	# (a short run, started the way the button starts it but with less time in each view)
	main.settings_panel.benchmark_requested.disconnect(main.run_benchmark)
	sp.bench_go.pressed.emit()
	check(got == ["small"], "the button asks for the picked level (%s)" % [got])
	var fps_cap := Engine.max_fps
	# (SET=quality=3,detail_level=2,... and SIZE=2558x1598: someone's settings and window, to see what they see)
	for kv in OS.get_environment("SET").split(",", false):
		Settings.values[kv.split("=")[0]] = str_to_var(kv.split("=")[1])
	if OS.get_environment("SET") != "":
		Settings.apply()
	if OS.get_environment("SIZE") != "":
		get_window().size = Vector2i(int(OS.get_environment("SIZE").split("x")[0]), int(OS.get_environment("SIZE").split("x")[1]))
		await get_tree().process_frame
	# (LEVEL=extreme SECS=2 ...: try another level by hand)
	var lv := OS.get_environment("LEVEL") if OS.get_environment("LEVEL") != "" else "small"
	main.run_benchmark(lv, float(OS.get_environment("SECS")) if OS.get_environment("SECS") != "" else 0.7)
	check(main.bench != null, "the benchmark starts")
	var bench: Benchmark = main.bench
	var shot_done := false
	var result := []
	bench.finished.connect(func(report, path): result.append(report); result.append(path))
	var t0 := Time.get_ticks_msec()
	while result.is_empty() and Time.get_ticks_msec() - t0 < 900000:
		await get_tree().process_frame
		if not shot_done and main.game != null and main.game.sim != null and main.game.sim.tick > 15:
			shot_done = true
			check(main.game.sim.active.size() > 400, "a mock game is running, filled with units and buildings (%d things)" % main.game.sim.active.size())
			await _shot("running")
	check(not result.is_empty(), "it finishes by itself")
	if not result.is_empty():
		var rep: String = result[0]
		for part in ["BRONZE DAWN BENCHMARK", "CPU:", "GPU:", "Settings:", "=== ", " players, ", "close up", "normal zoom", "zoomed out", "view turning",
				"fps ", "draw calls", "script ms per frame", "the game's own work", "unit:", "now-and-then jobs", "SUMMARY"]:
			check(part in rep, "the report has: %s" % part)
		check(FileAccess.file_exists(result[1]), "and is saved (%s)" % result[1])
		check(FileAccess.get_file_as_string(result[1]) == rep, "the file holds the same text")
		print(rep)
	await get_tree().process_frame
	await get_tree().process_frame
	check(main.game == null and main.menu != null, "back on the title screen")
	check(main.bench_report != null and is_instance_valid(main.bench_report), "with the report on screen")
	check(Engine.max_fps == fps_cap, "the frame cap is back as it was (%d)" % Engine.max_fps)
	await _shot("report")
	print("benchmark_qa: %s" % ("all passed" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails > 0 else 0)
