extends "res://tests/kit.gd"
## Screenshots: a famine - hunger meters over everyone, a villager mad with hunger chasing another, then eating.
## OUT=<folder>.

func _ready() -> void:
	await start({"seasons": "off"}, 1)
	g.ais.clear()
	var p: Dictionary = s.players[me]
	var st: Vector2i = s.start_tiles[me]
	var group := []
	for k in 7:
		var t := s.nearest_free(st + Vector2i(4 + k % 4 * 2, 4 + k / 4 * 2), 6)
		group.append(s.spawn_unit(me, "villager", t.x, t.y))
	g.cam.position = g.iso(st.x + 7, st.y + 5)
	g.zoom_level = 3.0
	g._apply_zoom()
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(1000, 120)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
	p.res.food = 0
	Engine.time_scale = 4.0
	while not p.starving:
		p.res.food = 0
		await get_tree().process_frame
	await get_tree().create_timer(2.0).timeout
	Engine.time_scale = 1.0
	await get_tree().create_timer(0.5).timeout
	save_shot(get_viewport().get_texture().get_image(), "famine_hunger")
	# skip ahead in the famine
	p.starve_since = s.tick - 92 * Sim.TPS
	p.next_hunt = 0
	group[3].hp = 9
	var shot_chase := false
	Engine.time_scale = 2.0
	for i in 600:
		p.res.food = 0
		await get_tree().process_frame
		var hunter = null
		for gu in group:
			if s.ents.has(gu.id) and gu.st in ["cannibal", "feast"]:
				hunter = gu
		if hunter == null:
			continue
		g.cam.position = g.unit_screen(hunter)
		# the moment a blow lands
		if hunter.st == "cannibal" and not shot_chase and hunter.path.is_empty() and s.tick - hunter.act_tick <= 1 and hunter.act_tick > 0:
			Engine.time_scale = 1.0
			await get_tree().create_timer(0.12).timeout
			save_shot(get_viewport().get_texture().get_image(), "famine_chase")
			print("attack shot")
			shot_chase = true
			Engine.time_scale = 2.0
		if hunter.st == "feast":
			Engine.time_scale = 1.0
			await get_tree().create_timer(0.15).timeout
			save_shot(get_viewport().get_texture().get_image(), "famine_kill")
			await get_tree().create_timer(1.6).timeout
			save_shot(get_viewport().get_texture().get_image(), "famine_feast")
			await get_tree().create_timer(4.5).timeout
			save_shot(get_viewport().get_texture().get_image(), "famine_feast_late")
			print("feast shots")
			# after the meal: the stain on the ground, blood on the villager
			p.res.food = 3000
			while hunter.st == "feast":
				await get_tree().process_frame
			await get_tree().create_timer(1.0).timeout
			g.cam.position = g.unit_screen(hunter)
			await get_tree().create_timer(0.4).timeout
			save_shot(get_viewport().get_texture().get_image(), "famine_after")
			print("after shot, stains ", s.stains.size())
			break
	finish("famine_shot")
