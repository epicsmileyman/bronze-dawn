extends Node
## Screenshots of the town in each season (the clock is jumped ahead for the pictures).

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
	Engine.time_scale = 6.0
	while s.tick < 3000:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	g.ais.clear()
	g._go_capital()
	g.selected = []
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(1000, 150)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
	# send a few villagers far from home so they get cold in winter
	var vils := []
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == g.my_slot and e.type == "villager":
			vils.append(id)
	var names := ["spring", "summer", "autumn", "winter"]
	for k in 4:
		# jump the season clock (pictures only)
		s.season_ticks = 1000000
		s.season_ticks = maxi(1, s.tick / (k + 0.5)) if k > 0 else s.tick + 5000
		for p in s.players:
			s.recompute(p.slot)
		s.call("_update_cold")
		g._apply_brightness()
		await get_tree().create_timer(1.2).timeout
		print(names[k], " -> ", s.season(), "  cold villagers: ", vils.filter(func(id): return s.ents.has(id) and s.ents[id].get("cold", false)).size())
		get_viewport().get_texture().get_image().save_png("/home/claude/art/season_%s.png" % s.season())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
