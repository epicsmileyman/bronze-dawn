extends "res://tests/kit.gd"
## Screenshots: placing an Outpost beside a ruin, and a claimed ruin selected. OUT=<folder>.

func _mouse(p: Vector2) -> void:
	Input.warp_mouse(p)
	var mm := InputEventMouseMotion.new()
	mm.position = p
	Input.parse_input_event(mm)


func _ready() -> void:
	await start({}, 1)
	g.ais.clear()
	for r in s.resources():
		s.players[me].res[r] = 500
	# the two ruins nearest my start
	var st: Vector2i = s.start_tiles[me]
	var near := s.ruins.duplicate()
	near.sort_custom(func(a, b): return maxi(absi(s.ents[a].tx - st.x), absi(s.ents[a].ty - st.y)) < maxi(absi(s.ents[b].tx - st.x), absi(s.ents[b].ty - st.y)))
	var r: Dictionary = s.ents[near[0]]
	print("ruin ", r.type, " at ", r.tx, ",", r.ty)
	var v := s.spawn_unit(me, "villager", r.tx - 3, r.ty + 1)
	g.selected = [v.id]
	g.cam.position = g.iso(r.tx + 1, r.ty + 1)
	g.zoom_level = 3.0
	g._apply_zoom()
	g.start_placing("outpost")
	_mouse(g.to_screen(g.iso(r.tx - 0.5, r.ty + 1.5)))
	await get_tree().create_timer(1.0).timeout
	save_shot(get_viewport().get_texture().get_image(), "outpost_place")
	g.placing = ""
	var op := s.spawn_building(me, "outpost", r.tx - 1, r.ty + 1, true)
	print("claimed ", r.get("claim"))
	g.selected = [r.id]
	_mouse(Vector2(1000, 150))
	await get_tree().create_timer(1.0).timeout
	save_shot(get_viewport().get_texture().get_image(), "ruin_claimed")
	finish("ruin_shot")
