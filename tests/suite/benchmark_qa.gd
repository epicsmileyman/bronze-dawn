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
	sp.benchmark_requested.connect(func(which, full): got.append(which); got.append(full))
	sp.bench_pick.select(1)
	# (a short run, started the way the button starts it but with less time in each view)
	main.settings_panel.benchmark_requested.disconnect(main.run_benchmark)
	sp.bench_go.pressed.emit()
	check(got == ["small", false], "the button asks for the picked level, Quick (%s)" % [got])
	check(sp.bench_kind != null and sp.bench_kind.item_count == 2, "there is a Quick / Full choice")
	sp.bench_kind.select(1)
	sp.bench_go.pressed.emit()
	check(got.slice(2) == ["small", true], "Full asks for the extra scenes")
	# (a frame cap that is there to be put back, and not the lower one of a window in the background: the window
	# may lose the focus to another at any time)
	Settings.values["bg_fps"] = false
	Settings.values["fps_cap"] = 1
	Settings.apply()
	var fps_cap := Engine.max_fps
	check(fps_cap > 0, "a frame cap before the run (%d)" % fps_cap)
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
	# (FULL=0: the quick run only)
	var full := OS.get_environment("FULL") != "0"
	var settings_before := Settings.values.duplicate(true)
	var had_last := FileAccess.file_exists("user://benchmarks/last.json")
	main.run_benchmark(lv, full, float(OS.get_environment("SECS")) if OS.get_environment("SECS") != "" else 0.7)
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
			# a stray key or click while it runs (P: pause; the game's menu, opened by hand) must not stop
			# the game for the rest of the level (v1.35: "game: 0 steps (0% of full speed)" for the views after)
			var g = main.game
			for pressed in [true, false]:
				var k := InputEventKey.new()
				k.keycode = KEY_P
				k.physical_keycode = KEY_P
				k.pressed = pressed
				Input.parse_input_event(k)
			await get_tree().process_frame
			await get_tree().process_frame
			check(is_instance_valid(g) and not g.paused, "the pause key does nothing while the benchmark runs")
			if is_instance_valid(g):
				g.hud.toggle_menu()
				check(g.is_paused() or not Settings.get_v("pause_in_menu"), "(the game's menu, opened anyway, pauses the game)")
	check(not result.is_empty(), "it finishes by itself")
	if not result.is_empty():
		var rep: String = result[0]
		for part in ["BRONZE DAWN BENCHMARK", "CPU:", "GPU:", "Settings:", "=== ", " players, ", "close up", "normal zoom", "zoomed out", "view turning",
				"fps ", "draw calls", "script ms per frame", "the game's own work", "unit:", "now-and-then jobs", "SUMMARY"]:
			check(part in rep, "the report has: %s" % part)
		if full:
			for part in ["Run:      Full", "Extra scenes", "moving across the map", "full map open", "graphics settings, one at a time",
					"shadow_quality", "fx_quality", "detail_level", "post_quality", "a battle:", "battle, zoomed out",
					"the game's own work in the battle", "winter storm", "storm blizzard", "the game's own work in winter",
					"Two-computer game", "the second copy joined", "waiting for the other computer's orders", "in sync with the second copy: yes (compared "]:
				# (run beside another test that is hosting a game, the port is taken: the benchmark says so and goes on)
				if "could not open the game's port" in rep and part in ["Two-computer game", "the second copy joined",
						"waiting for the other computer's orders", "in sync with the second copy: yes (compared "]:
					print("  (skipped, the port was in use: %s)" % part)
					continue
				check(part in rep, "the full report has: %s" % part)
			# the two compare every 50 steps, and neither gets far ahead of the other: past step 100 they must have,
			# at least once. (On a busy machine the 20 s the benchmark waits can end before that.)
			var sy := RegEx.create_from_string("in sync with the second copy: yes \\(compared (\\d+) times, up to step (\\d+)\\)").search(rep)
			if sy != null:
				if int(sy.get_string(1)) == 0 and int(sy.get_string(2)) < 100:
					print("  (not compared yet, the machine was busy: only step %s)" % sy.get_string(2))
				else:
					check(int(sy.get_string(1)) >= 1, "the two copies compared their games (%s times by step %s)" % [sy.get_string(1), sy.get_string(2)])
			var m := RegEx.create_from_string("(\\d+) fighting when watched").search(rep)
			check(m != null and int(m.get_string(1)) > 20, "the battle is a battle (%s)" % (m.get_string(0) if m else "?"))
		check(not "game: 0 steps" in rep, "the game stepped in every view (never left paused)")
		check("made to go on" in rep, "the menu opened mid-run was closed and noted in the report")
		for part in ["Storage:  ", "saved data ", "system: processor: ", "the game itself uses ", "threads' worth", "memory: the game ",
				"free on the system", "system while starting: ", "THE COMPUTER OVER THE WHOLE RUN", "  memory: the game "]:
			check(part in rep, "the report has the computer's load: %s" % part)
		check(main.bench == null or main.bench.sysmon.pid < 0, "the readings script is stopped")
		for part in ["a frame's ", "game code ", "drawing (processor) ", "graphics card busy ", "stutters (frames over "]:
			check(part in rep, "the report has: %s" % part)
		check(Settings.values == settings_before, "the settings are as they were")
		check(FileAccess.file_exists("user://benchmarks/last.json"), "the summary is kept for the next run to compare with")
		if had_last:
			check("COMPARED WITH THE LAST RUN" in rep and " -> " in rep, "and this run is compared with the last one")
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
