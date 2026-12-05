extends Node
## Screenshots of each natural disaster: the pop-up when it starts, then the disaster itself.

func _snap(name: String) -> void:
	for i in 6:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/disaster_%s.png" % name)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("disasters", "on")
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = g.sim
	g.ais.clear()
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	Engine.time_scale = 8.0
	while s.tick < 3500:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	g.vision.reveal_all = true
	g.selected = []
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(1270, 710)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
	var names := ["spring", "summer", "autumn", "winter"]
	for k in 4:
		var sn: String = names[k]
		# the season to match (pictures only)
		s.season_ticks = maxi(1, int(s.tick / (k + 0.5))) if k > 0 else s.tick + 50000
		for p in s.players:
			s.recompute(p.slot)
		g._apply_brightness()
		s.force_disaster(sn)
		while not s.disaster.get("active", false):
			await get_tree().process_frame
		g.zoom_level = 1.0
		g._apply_zoom()
		g.hud._disaster_show_me()
		if sn == "locusts" or sn == "autumn":
			# head for the swarm's first field and let it get there
			Engine.time_scale = 4.0
			await get_tree().create_timer(5.0).timeout
			Engine.time_scale = 1.0
		await get_tree().create_timer(2.5).timeout
		g.hud.disaster_box.visible = true
		g.hud._dis_left = 20.0
		await _snap("%s_popup" % s.disaster.id)
		g.hud.disaster_box.visible = false
		if sn == "summer":
			Engine.time_scale = 4.0
			await get_tree().create_timer(5.0).timeout
			Engine.time_scale = 1.0
			g.hud._disaster_show_me()
		if sn == "autumn":
			g.cam.position = g.iso(float(s.disaster.x) / Sim.M, float(s.disaster.y) / Sim.M)
		g.zoom_level = 1.6 if sn != "spring" else 1.2
		g._apply_zoom()
		await get_tree().create_timer(1.0).timeout
		print(sn, ": ", s.disaster.id, " lit ", s.disaster.get("lit", 0), " fields ", s.disaster.get("fields", []).size())
		await _snap(str(s.disaster.id))
		s.disaster = {}
		s.flood_mask = PackedByteArray()
		for p in s.players:
			s.recompute(p.slot)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
