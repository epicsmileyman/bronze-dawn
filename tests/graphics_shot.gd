extends Node
## Screenshots of the graphics options: shadows, smoothed pixels, fog edges, season colours,
## contrast / saturation / vignette.

func _snap(name: String) -> void:
	for i in 8:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/gfx_%s.png" % name)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = g.sim
	g.ais.clear()
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	Engine.time_scale = 8.0
	while s.tick < 2400:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	g.paused = true
	g.selected = []
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(1270, 300)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
	# summer, for the season colour pictures
	s.season_ticks = maxi(1, int(s.tick / 1.5))
	g._apply_brightness()
	g._go_capital()
	g.zoom_level = 1.0
	g._apply_zoom()
	g.cam.position += Vector2(0, -60)
	await _snap("default")
	g.zoom_level = 1.6
	g._apply_zoom()
	for q in 4:
		Settings.set_v("shadow_quality", q)
		await get_tree().create_timer(0.6).timeout      # (building shadows are made a few a frame)
		await _snap("shadows_%d" % q)
	Settings.set_v("shadow_quality", 2)
	for q in 4:
		Settings.set_v("post_quality", q)
		await _snap("post_%d" % q)
	Settings.set_v("post_quality", 1)
	g.paused = false
	for q in [0, 3]:
		Settings.set_v("fx_quality", q)
		await get_tree().create_timer(0.3).timeout
		await _snap("fx_%d" % q)
	g.paused = true
	Settings.set_v("fx_quality", 2)
	Settings.set_v("pixel_filter", 1)
	await _snap("pixels_smoothed")
	Settings.set_v("pixel_filter", 0)
	# the edge of the fog
	g.zoom_level = 0.8
	g._apply_zoom()
	var st: Vector2i = s.start_tiles[g.my_slot]
	g.cam.position = g.iso(st.x + 14, st.y + 14)
	Settings.set_v("smooth_fog", false)
	await _snap("fog_stepped")
	Settings.set_v("smooth_fog", true)
	await _snap("fog_smooth")
	g._go_capital()
	g.zoom_level = 1.0
	g._apply_zoom()
	Settings.set_v("season_colors", false)
	await _snap("season_colors_off")
	Settings.set_v("season_colors", true)
	Settings.set_v("contrast", 1.25)
	Settings.set_v("saturation", 1.35)
	Settings.set_v("vignette", true)
	await _snap("vivid_vignette")
	Settings.set_v("contrast", 1.0)
	Settings.set_v("saturation", 0.0)
	Settings.set_v("vignette", false)
	await _snap("black_and_white")
	# a skirmish, for the hit sparks and flashes (High effects)
	Settings.set_v("saturation", 1.0)
	Settings.set_v("fx_quality", 3)
	g._go_capital()
	g.zoom_level = 2.2
	g._apply_zoom()
	var c: Vector2 = g.world_to_tile(g.cam.position)
	var mine := []
	for i in 6:
		var t := s.nearest_free(Vector2i(int(c.x) - 2 + i % 3, int(c.y) + 2 + i / 3), 4)
		mine.append(s.spawn_unit(g.my_slot, "spearman", t.x, t.y).id)
	var foes := []
	for i in 6:
		var t := s.nearest_free(Vector2i(int(c.x) + 2 + i % 3, int(c.y) + 3 + i / 3), 4)
		foes.append(s.spawn_unit(1 - g.my_slot, "spearman", t.x, t.y).id)
	s.apply_cmd(-1, {"t": "attack", "ids": mine, "tgt": foes[0]})
	g.cam.position = g.iso(c.x + 0.5, c.y + 3.0)
	g.paused = false
	for k in 3:
		await get_tree().create_timer(1.2).timeout
		await _snap("fx_combat_%d" % k)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
