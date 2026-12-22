extends "res://tests/kit.gd"
## Screenshot: your axemen bring down an enemy storehouse and carry off its share of their stockpile.
## OUT=<folder>.

func _ready() -> void:
	await start({"map": "plains"}, 1)
	g.vision.reveal_all = true
	var foe: int = 1 - me
	var c: Vector2i = s.start_tiles[me] + Vector2i(8, 6)
	var sp := s.nearest_free(c)
	var st := {}
	for r in range(0, 12):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if st.is_empty() and s.area_free(c.x + dx - 1, c.y + dy - 1, 4):
					st = s.spawn_building(foe, "storehouse", c.x + dx, c.y + dy, true)
	s.players[foe].res.wood = 640
	s.players[foe].res.food = 480
	s.players[foe].res.clay = 220
	s.players[foe].res.metal = 160
	var ids := []
	for k in 7:
		var u := s.spawn_unit(me, "axeman", st.tx - 2 - k % 2, st.ty + k / 2 - 1)
		ids.append(u.id)
	s.apply_cmd(Net.my_id(), {"t": "attack", "ids": ids, "tgt": st.id})
	g.zoom_level = 2.0
	g._apply_zoom()
	g.cam.position = g.iso(st.tx + 1.0, st.ty + 0.5)
	var w := 0
	while s.ents.has(st.id) and w < 3000:
		await get_tree().process_frame
		w += 1
	await get_tree().create_timer(0.7).timeout
	save_shot(get_viewport().get_texture().get_image(), "plunder")
	print("plunder: ", s.players[me].res)
	finish("plunder_shot")
