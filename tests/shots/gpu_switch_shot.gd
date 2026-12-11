extends Node
## The three first-round GPU switches (gpu_static, gpu_minimap_fog, gpu_weather) off and on at the same
## game moment (the game held still with Engine.time_scale = 0): ground with roads, trodden ground,
## stains and scenery at normal zoom and zoomed out, the view turned, the minimap, winter snow and the
## blizzard. Saves PNG pairs to $OUT (default /tmp/vshot/) to be compared by eye.

var out := "/tmp/vshot/"
var g


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _pair(tag: String, keys: Array) -> void:
	for on in [false, true]:
		for k in keys:
			Settings.set_v(k, on)
		g.queue_redraw()
		await _frames(6)
		print("shot ", tag, " ", on)
		get_viewport().get_texture().get_image().save_png(out + "%s_%s.png" % [tag, "on" if on else "off"])
	for k in keys:
		Settings.set_v(k, false)


func _ready() -> void:
	if OS.get_environment("OUT") != "":
		out = OS.get_environment("OUT")
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("view_rotation", 2)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("seed", 7)
	Net.set_setting("disasters", "on")
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	g = main.game
	var s: Sim = g.sim
	g.vision.reveal_all = true
	var st: Vector2i = s.start_tiles[g.my_slot]
	var n: int = s.N
	# a road, trodden ground, a blood stain on the road and a burnt patch (drawing data only)
	for dx in range(-12, 13):
		var i: int = (st.y + 6) * n + st.x + dx
		if s.occ[i] == 0:
			s.roads[i] = true
		for dy in range(8, 11):
			s.wear[(st.y + dy) * n + st.x + dx] = Sim.ROAD_AT / 2 + absi(dx) * 3
	s.roads_ver += 1
	s.stains.append({"x": (st.x + 2) * Sim.M, "y": (st.y + 6) * Sim.M, "tick": s.tick, "seed": 3})
	s.scorch.append({"x": st.x - 3, "y": st.y + 9, "tick": s.tick})
	await _frames(3)
	Engine.time_scale = 0.0
	g.cam.position = g.iso(st.x + 0.5, st.y + 6.5)
	g.zoom_level = 1.5
	g._apply_zoom()
	await _frames(3)
	await _pair("ground_near", ["gpu_static"])
	g.zoom_level = 0.35
	g._apply_zoom()
	await _frames(3)
	await _pair("ground_far", ["gpu_static"])
	# (the minimap redraws on its own clock: let the game run for this pair, at the fastest map rate)
	Settings.set_v("minimap_rate", 2)
	Engine.time_scale = 1.0
	await _pair("minimap", ["gpu_minimap_fog"])
	Engine.time_scale = 0.0
	g.zoom_level = 1.5
	g._apply_zoom()
	g.set_view_angle(deg_to_rad(90.0))
	g.view_target = g.view_angle
	g._turned_ms = -100000
	g.cam.position = g.iso(st.x + 0.5, st.y + 6.5)
	await _frames(3)
	await _pair("ground_rot90", ["gpu_static"])
	g.set_view_angle(deg_to_rad(35.0))
	g.view_target = g.view_angle
	g._turned_ms = -100000
	g.cam.position = g.iso(st.x + 0.5, st.y + 6.5)
	await _frames(3)
	await _pair("ground_rot35", ["gpu_static"])
	g.set_view_angle(0.0)
	g.view_target = 0.0
	g._turned_ms = -100000
	g.cam.position = g.iso(st.x + 0.5, st.y + 6.5)
	# winter
	Engine.time_scale = 1.0
	s.season_ticks = s.tick + 50000
	var order_s: Array = s.D["game"]["seasons"].get("order", [])
	s.season_shift = posmod(order_s.find("winter") - (s.tick / s.season_ticks), maxi(1, order_s.size()))
	print("season now: ", s.season())
	await _frames(30)
	Engine.time_scale = 0.0
	await _pair("winter_ground", ["gpu_static"])
	await _pair("winter_snow", ["gpu_weather"])
	Engine.time_scale = 1.0
	s.force_disaster("winter")
	await _frames(120)
	Engine.time_scale = 0.0
	print("blizzard strength %.2f, disaster %s" % [g.disaster_strength(), str(s.disaster.get("id", "none"))])
	await _pair("blizzard", ["gpu_weather"])
	Engine.time_scale = 1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("gpu_switch_shot: done")
	get_tree().quit()
