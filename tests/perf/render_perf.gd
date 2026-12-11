extends Node
## Frame-time check with a big late game on screen:  xvfb-run godot --path . res://tests/perf/render_perf.tscn
func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Perf")
	for i in 7:
		Net.add_ai()
	Net.set_setting("size", "huge")
	Net.set_setting("resources", "rich")
	Net.start_game()
	await get_tree().process_frame
	var g = main.game
	g.slice_steps = false        # (run by hand below: a step is always done in one go)
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	for i in 3000:
		g._process(0.1)
	g.cam.zoom = Vector2(1.0, 1.0)
	var st: Vector2i = g.sim.start_tiles[g.my_slot]
	g.cam.position = g.iso(st.x, st.y)
	var times := []
	for zoom in [2.0, 1.0, 0.6]:
		g.cam.zoom = Vector2(zoom, zoom)
		await get_tree().process_frame
		var t_draw := 0
		var frames := 60
		var t0 := Time.get_ticks_usec()
		g.perf_us.clear()
		for i in frames:
			var a := Time.get_ticks_usec()
			g.queue_redraw()
			await get_tree().process_frame
			t_draw += Time.get_ticks_usec() - a
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames
		var parts := []
		for k in g.perf_us:
			parts.append("%s %.1f" % [k, g.perf_us[k] / 1000.0 / frames])
		print("   per-frame ms: ", ", ".join(parts))
		print("zoom %.1f: %.1f ms per frame (%.0f fps), entities %d, units on map %d" % [zoom, ms, 1000.0 / ms, g.sim.order.size(),
			g.sim.order.filter(func(id): return g.sim.ents[id].k == "u").size()])
	get_tree().quit()
