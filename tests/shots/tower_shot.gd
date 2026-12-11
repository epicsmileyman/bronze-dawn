extends Node
## Screenshot: a brick watchtower with 4 archers inside, selected (range ring + panel).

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
	await get_tree().create_timer(0.5).timeout
	var st: Vector2i = s.start_tiles[g.my_slot]
	var spot := Vector2i(-1, -1)
	for r in range(5, 30):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if spot.x < 0 and s.area_free(st.x + dx - 3, st.y + dy - 3, 7):
					spot = Vector2i(st.x + dx, st.y + dy)
	# a short brick wall with the tower in the middle
	var GameS = load("res://scripts/game/game.gd")
	for t in GameS.line_tiles(spot - Vector2i(3, 0), spot + Vector2i(3, 0)):
		if t != spot:
			s.spawn_building(g.my_slot, "brick_wall", t.x, t.y, true)
	var tw := s.spawn_building(g.my_slot, "watchtower", spot.x, spot.y, true)
	var tw2 := s.spawn_building(g.my_slot, "wood_tower", spot.x - 3, spot.y + 3, true)
	var more := []
	for k in 3:
		more.append(s.spawn_unit(g.my_slot, "archer", spot.x - 4 + k, spot.y + 5).id)
	s.apply_cmd(Net.my_id(), {"t": "garrison", "ids": more, "tgt": tw2.id})
	var ids := []
	for k in 4:
		ids.append(s.spawn_unit(g.my_slot, "archer", spot.x - 1 + k, spot.y + 2).id)
	s.apply_cmd(Net.my_id(), {"t": "garrison", "ids": ids, "tgt": tw.id})
	var enemy: int = 1 - g.my_slot
	for k in 3:
		s.spawn_unit(enemy, "champion", spot.x + 5 + k, spot.y - 3)
	for i in 40:
		await get_tree().process_frame
	g.selected = [tw.id]
	g.cam.position = g.iso(spot.x - 1.0, spot.y + 1.5) + Vector2(0, -40)
	g.zoom_level = 3.2
	g._apply_zoom()
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(1000, 150)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
	await get_tree().create_timer(3.0).timeout
	print("inside ", tw.get("garrison", []).size())
	get_viewport().get_texture().get_image().save_png("/home/claude/art/tower_archers.png")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
