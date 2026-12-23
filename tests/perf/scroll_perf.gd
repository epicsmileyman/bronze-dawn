extends Node
## Script time of the ground's drawing while the camera moves over a large map, scenery cached (static_layer.gd) and not.
##   MAP=<type> godot --path . res://tests/perf/scroll_perf.tscn
func _ready() -> void:
	for kv in [["fx_quality", 0], ["multi_core", false], ["edge_scroll", false]]:
		Settings.values[kv[0]] = kv[1]
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	Net.single_player("Perf")
	Net.add_ai()
	Net.set_setting("map", OS.get_environment("MAP"))
	Net.set_setting("map_size", "large")
	Net.set_setting("seed", "17")
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	g.paused = true
	RenderingServer.render_loop_enabled = false      # (script time only: the software renderer takes a second a frame)
	g.vision.reveal_all = true
	g.hud.visible = false
	var t0 := Time.get_ticks_usec()
	g._build_decor()
	var line := "SCROLL %s N %d build %.0f ms" % [g.sim.map_type, g.sim.N, (Time.get_ticks_usec() - t0) / 1000.0]
	var n: int = g.sim.N
	for zoom in [1.0, 0.5]:
		g.zoom_level = zoom
		g._apply_zoom()
		for on in [false, true]:
			preload("res://scripts/game/static_layer.gd").plain = not on
			g.cam.position = g.iso(n * 0.3, n * 0.5)
			for i in 30:
				await get_tree().process_frame
			var all := []
			for i in 160:
				g.cam.position = g.iso(n * (0.3 + 0.4 * i / 160.0), n * 0.5)
				g.perf_us.clear()
				await get_tree().process_frame
				all.append(g.perf_us.get("ground", 0) / 1000.0)
			all.sort()
			line += " | zoom %.1f %s %.2f" % [zoom, "cached" if on else "plain", all[80]]
	print(line)
	get_tree().quit()
