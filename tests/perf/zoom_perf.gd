extends Node
## Frame cost at each zoom level in an ordinary game (4 players, medium map, ~10 minutes in), camera on
## your town:  xvfb-run godot --path . res://tests/perf/zoom_perf.tscn
## Prints script time per frame for each part of drawing. (The test machine renders in software, so only
## the script times and counts mean anything, not the FPS.)   TICKS=<n> game length, PLACE=forest|town
func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Perf")
	for i in 3:
		Net.add_ai()
	Net.set_setting("seed", 77)
	Net.start_game()
	await get_tree().process_frame
	var g = main.game
	g.slice_steps = false        # (run by hand below: a step is always done in one go)
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	var ticks := int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 6000
	while g.sim.tick < ticks:
		g._process(0.1)
	var st: Vector2i = g.sim.start_tiles[g.my_slot]
	g.cam.position = g.iso(st.x, st.y)
	if g.vision != null and OS.get_environment("FOG") != "1":
		g.vision.reveal_all = true
	for kv in OS.get_environment("SET").split(",", false):
		var k: String = kv.split("=")[0]
		Settings.values[k] = str_to_var(kv.split("=")[1])
	Settings.apply()
	if OS.get_environment("HIDE") != "":
		for nm in OS.get_environment("HIDE").split(","):
			var nd = g.get(nm)
			if nd is CanvasItem:
				nd.visible = false
			elif nm == "world":
				g.visible = false
	for zoom in ([0.6] if OS.get_environment("ONLY") == "1" else [2.0, 1.0, 0.6]):
		g.zoom_level = zoom
		g._apply_zoom()
		for i in 5:
			await get_tree().process_frame
		var frames := 40
		g.perf_us.clear()
		var t0 := Time.get_ticks_usec()
		for i in frames:
			await get_tree().process_frame
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames
		var parts := []
		var total := 0.0
		for k in g.perf_us:
			parts.append("%s %.2f" % [k, g.perf_us[k] / 1000.0 / frames])
		for k in ["ground", "entities", "rest", "overlay", "process(sim)", "vision", "camera"]:
			total += g.perf_us.get(k, 0) / 1000.0 / frames
		print("zoom %.1f: script %.2f ms (frame %.1f ms), draws %d | %s" % [zoom, total, ms, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), ", ".join(parts)])
	if OS.get_environment("SHOT") != "":
		g.paused = true
		for zoom in [2.0, 1.0, 0.6]:
			g.zoom_level = zoom
			g._apply_zoom()
			for i in 6:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("%s_%.1f.png" % [OS.get_environment("SHOT"), zoom])
	if OS.get_environment("PROBE") == "1":
		var dc := func():
			for i in 4:
				await get_tree().process_frame
			return int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var base: int = await dc.call()
		print("probe at zoom 0.6: all ", base)
		for c in g.get_children():
			if c is CanvasItem and c.visible:
				c.visible = false
				print("   without ", c.name, " (", c.get_class(), "): ", base - int(await dc.call()))
				c.visible = true
			elif c is CanvasLayer and c.visible:
				c.visible = false
				print("   without layer ", c.name, ": ", base - int(await dc.call()))
				c.visible = true
		for nm in ["_draw_decor", "_draw_roads", "_draw_stains"]:
			pass
		Settings.values["scenery"] = false
		print("   without scenery: ", base - int(await dc.call()))
		Settings.values["scenery"] = true
	get_tree().quit()
