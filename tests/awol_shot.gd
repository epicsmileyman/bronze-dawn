extends Node
## Screenshot: an opponent's Village Center falls and their people go AWOL at your town.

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
	var foe: int = 1 - g.my_slot
	var fst: Vector2i = s.start_tiles[foe]
	var fvc := {}
	for r in range(0, 20):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if fvc.is_empty() and s.area_free(fst.x + dx, fst.y + dy, 3):
					fvc = s.spawn_building(foe, "town_center", fst.x + dx, fst.y + dy, true)
	await get_tree().create_timer(2.5).timeout
	# their people, near my town
	var c: Vector2i = s.start_tiles[g.my_slot]
	for i in 7:
		var t := s.nearest_free(Vector2i(c.x + 5 + i % 4, c.y + 4 + i / 4), 5)
		s.spawn_unit(foe, "villager" if i < 4 else "spearman", t.x, t.y)
	for id in s.buildings_of(foe):
		if s.bdef(s.ents[id]).get("is_capital", false):
			s.ents[id].hp = 0
			s.dying[id] = true
	g.vision.reveal_all = true
	g.zoom_level = 1.8
	g._apply_zoom()
	g.cam.position = g.iso(c.x + 5.5, c.y + 4.0)
	await get_tree().create_timer(3.0).timeout
	for b in g.hud.find_children("*", "Button", true, false):
		if b.text == "Keep watching" and b.is_visible_in_tree():
			b.pressed.emit()
	g.cam.position = g.iso(c.x + 4.0, c.y + 3.0)
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/awol.png")
	print("awol shot, foe alive: ", s.players[foe].alive, " founded ", s.players[foe].get("founded"), " vc ", fvc.get("type"), " still there ", s.ents.has(fvc.get("id", -1)), " caps ", s.buildings_of(foe).filter(func(id): return s.bdef(s.ents[id]).get("is_capital", false)).map(func(id): return [s.ents[id].type, s.ents[id].done]))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
