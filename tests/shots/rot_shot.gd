extends Node
## Screenshots: placing a building, with the rotation preview card; turned (mid-swing and done).

func _snap(name: String) -> void:
	get_viewport().get_texture().get_image().save_png("/home/claude/art/rot_%s.png" % name)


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
	while s.tick < 1800:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	g.paused = true
	s.players[g.my_slot].res.wood = 2000
	s.players[g.my_slot].res.clay = 2000
	g.zoom_level = 1.4
	g._apply_zoom()
	var st: Vector2i = s.start_tiles[g.my_slot]
	g.cam.position = g.iso(st.x + 6, st.y + 6)
	g.selected = s.active.filter(func(id): return s.ents[id].owner == g.my_slot and s.ents[id].type == "villager").slice(0, 2)
	g.start_placing("barracks")
	var mp := Vector2(560, 380)
	Input.warp_mouse(mp)
	var mm := InputEventMouseMotion.new()
	mm.position = mp
	mm.global_position = mp
	Input.parse_input_event(mm)
	for i in 20:
		await get_tree().process_frame
	g.place_rot = 0
	for i in 10:
		await get_tree().process_frame
	_snap("facing_1")
	g._turn_placing()
	await get_tree().create_timer(0.08).timeout
	_snap("swinging")
	await get_tree().create_timer(0.5).timeout
	_snap("facing_2")
	print("rot shots, can rotate: ", g.can_rotate("barracks"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
