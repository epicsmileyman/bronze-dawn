extends Node
## Screenshots: wall preview following the cursor, the Defenses page, built walls, wall panel.

func _mouse(p: Vector2) -> void:
	Input.warp_mouse(p)
	var mm := InputEventMouseMotion.new()
	mm.position = p
	Input.parse_input_event(mm)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.set_civ("babylonians")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = g.sim
	g.ais.clear()     # no enemy raids during the photo shoot
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	Engine.time_scale = 6.0
	while s.tick < 3600:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	g.ais.pop_back()
	var me: Dictionary = s.players[g.my_slot]
	for r in s.resources():
		me.res[r] = maxi(me.res[r], 3000)
	var tc: Dictionary = {}
	var vils := []
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.owner == g.my_slot and e.k == "b" and s.bdef(e).get("is_capital", false):
			tc = e
		if e.owner == g.my_slot and e.k == "u" and s.udef(e).get("can_build", false) and not "leader" in s.udef(e).get("tags", []):
			vils.append(e.id)
	vils = vils.slice(0, 8)
	# find an open strip next to town
	var o := Vector2i(-1, -1)
	for r in range(6, 30):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if o.x < 0 and s.area_free(tc.tx + dx, tc.ty + dy, 9):
					o = Vector2i(tc.tx + dx, tc.ty + dy)
	print("yard at ", o)
	g.cam.position = g.iso(o.x + 4, o.y + 4)
	g.selected = vils
	await get_tree().create_timer(0.5).timeout
	# the Defenses page
	g.hud._set_page("defense")
	_mouse(Vector2(1260, 300))
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/wall_menu.png")
	# preview: first click at one corner, cursor somewhere along a diagonal-ish line
	g.start_placing("palisade")
	g.wall_anchor = o
	_mouse(g.to_screen(g.iso(o.x + 7.5, o.y + 2.5)))
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/wall_preview_game.png")
	# build a yard: palisade on three sides, brick on one, a gate and towers
	var GameS = load("res://scripts/game/game.gd")
	var sides := [[o, o + Vector2i(8, 0), "palisade"], [o + Vector2i(8, 0), o + Vector2i(8, 8), "palisade"],
		[o + Vector2i(8, 8), o + Vector2i(0, 8), "brick_wall"], [o + Vector2i(0, 8), o, "brick_wall"]]
	for sd in sides:
		var pts: Array = GameS.line_tiles(sd[0], sd[1]).map(func(t): return [t.x, t.y])
		s.apply_cmd(Net.my_id(), {"t": "wall", "ids": vils, "b": sd[2], "pts": pts, "q": true})
	g.placing = ""
	Engine.time_scale = 8.0
	while s.tick < 4400:
		await get_tree().create_timer(0.3).timeout
	s.apply_cmd(Net.my_id(), {"t": "build", "ids": vils, "b": "wood_gate", "x": o.x + 8, "y": o.y + 4, "q": true})
	s.apply_cmd(Net.my_id(), {"t": "build", "ids": vils, "b": "brick_gate", "x": o.x + 4, "y": o.y + 8, "q": true})
	s.apply_cmd(Net.my_id(), {"t": "build", "ids": vils, "b": "wood_tower", "x": o.x + 8, "y": o.y, "q": true})
	s.apply_cmd(Net.my_id(), {"t": "build", "ids": vils, "b": "watchtower", "x": o.x, "y": o.y + 8, "q": true})
	while s.tick < 6400:
		await get_tree().create_timer(0.3).timeout
	Engine.time_scale = 1.0
	g.selected = []
	g.cam.position = g.iso(o.x + 4, o.y + 4)
	_mouse(Vector2(5, 360))
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/walls_built.png")
	# double-click selection of the whole wall
	var piece := s.ent(s.occ[s.idx(o.x + 3, o.y)])
	if not piece.is_empty():
		g.selected = g.connected_wall(piece)
	g.cam.position = g.iso(o.x + 4, o.y + 4)
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/wall_selected.png")
	print("selected ", g.selected.size(), " pieces")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
