extends Node
## Prints the draw calls of a frame in a few situations (peace, winter, blizzard; effects on and off):
## for finding what breaks up the graphics card's batches. LEVEL=small by default.

func _calls(g, label: String) -> void:
	for i in 4:
		await get_tree().process_frame
	print("probe: %-46s draw calls %5d  primitives %6d" % [label, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))])


func _shot(name: String) -> void:
	if OS.get_environment("OUT") == "":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT") + name + ".png")


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	for kv in ["fx_quality=3", "shadow_quality=3", "detail_level=2", "post_quality=3"]:
		Settings.values[kv.split("=")[0]] = int(kv.split("=")[1])
	get_window().size = Vector2i(2558, 1598)
	Net.single_player("Probe")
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
	var s: Sim = g.sim
	var st: Vector2i = s.start_tiles[g.my_slot]
	g.cam.position = g.iso(st.x, st.y)
	for i in 30:
		await get_tree().process_frame
	await _calls(g, "peace")
	var order_s: Array = Mods.data.game.seasons.get("order", [])
	s.season_shift = posmod(order_s.find("winter") - (s.tick / s.season_ticks), order_s.size())
	for i in 25:
		await get_tree().process_frame
	await _calls(g, "winter")
	await _shot("winter")
	Settings.values["chimney_smoke"] = false
	await _calls(g, "winter, chimney smoke off")
	Settings.values["chimney_smoke"] = true
	for q in [2, 1, 0]:
		Settings.values["fx_quality"] = q
		await _calls(g, "winter, effects %d" % q)
	Settings.values["fx_quality"] = 3
	g.zoom_level = 2.0
	g._apply_zoom()
	await _calls(g, "winter, close up")
	g.zoom_level = 1.0
	g._apply_zoom()
	if OS.get_environment("STOP") != "":
		get_tree().quit()
		return
	s.force_disaster("winter")
	for i in 40:
		await get_tree().process_frame
	await _calls(g, "blizzard (%s)" % str(s.disaster.get("id", "-")))
	await _shot("blizzard")
	Settings.values["weather"] = false
	await _calls(g, "blizzard, weather off")
	Settings.values["fx_quality"] = 0
	await _calls(g, "blizzard, weather off, effects 0")
	Settings.values["shadow_quality"] = 0
	await _calls(g, "blizzard, weather off, effects 0, shadows 0")
	Settings.values["detail_level"] = 0
	await _calls(g, "...and detail 0")
	for kv in ["fx_quality=3", "shadow_quality=3", "detail_level=2"]:
		Settings.values[kv.split("=")[0]] = int(kv.split("=")[1])
	Settings.values["weather"] = true
	var b := Benchmark.new(main, "small")
	b._s = s
	b._start_battle()
	b.free()
	g.vision.reveal_all = true
	g.cam.position = g.iso(s.N / 2.0, s.N / 2.0)
	g.zoom_level = 2.0
	g._apply_zoom()
	for i in 60:
		g.cam.position = g.iso(s.N / 2.0, s.N / 2.0)
		await get_tree().process_frame
	await _calls(g, "battle in a blizzard, close up")
	await _shot("battle")
	get_tree().quit()
