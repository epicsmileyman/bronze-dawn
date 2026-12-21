extends Node
## Engine-settings probe: a benchmark game on screen (LEVEL=small|large|extreme, default large), FRAMES frames
## (default 200); prints ms a frame, this (main) thread's own CPU ms a frame (Linux: /proc), the engine's
## process / physics times, draw calls, and the thread model + physics engine in use. For comparing
## project settings:  xvfb-run godot [--render-thread separate] --path . res://tests/perf/engine_probe.tscn
## OUT=<file.png> saves the last frame (to compare pictures between settings).

func _cpu_ticks() -> int:
	var f := FileAccess.open("/proc/thread-self/stat", FileAccess.READ)
	if f == null:
		return 0
	var parts := f.get_line().rsplit(") ", true, 1)[-1].split(" ")
	return int(parts[11]) + int(parts[12])      # utime + stime, 100ths of a second


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	Settings.values["fps_cap"] = 5
	Settings.values["vsync"] = false
	Settings.apply()
	Net.single_player("Probe")
	var lv := Benchmark.level_of(OS.get_environment("LEVEL") if OS.get_environment("LEVEL") != "" else "large")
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
	var st: Vector2i = g.sim.start_tiles[g.my_slot]
	g.cam.position = g.iso(st.x, st.y)
	for i in 40:
		await get_tree().process_frame
	var frames := int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 200
	var c0 := _cpu_ticks()
	var t0 := Time.get_ticks_usec()
	var proc := 0.0
	var phys := 0.0
	var calls := 0
	var worst := 0
	var last := t0
	for i in frames:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
		proc += Performance.get_monitor(Performance.TIME_PROCESS)
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		calls += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames
	var cpu := (_cpu_ticks() - c0) * 10.0 / frames
	print("engine_probe: %s  thread_model %s  physics2d %s  renderer %s" % [lv.id,
		str(ProjectSettings.get_setting("rendering/driver/threads/thread_model")),
		str(ProjectSettings.get_setting("physics/2d/physics_engine")), RenderingServer.get_current_rendering_method()])
	print("engine_probe: %.2f ms a frame (worst %.1f), main thread CPU %.2f ms a frame, process %.2f ms, physics step %.3f ms, draw calls %d, units %d, tick %d" % [
		ms, worst / 1000.0, cpu, proc * 1000.0 / frames, phys * 1000.0 / frames, calls / frames, g.sim.order.size(), g.sim.tick])
	if OS.get_environment("OUT") != "":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT"))
	get_tree().quit()
