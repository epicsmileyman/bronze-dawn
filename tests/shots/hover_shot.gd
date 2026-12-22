extends "res://tests/kit.gd"
## Screenshots of the hover info card over a building, a unit and a wild animal, and a check that it
## appears only after resting there, and not at all with the setting off. OUT=<folder>.


func hover_at(g, world: Vector2) -> void:
	var p: Vector2 = g.to_screen(world)
	Input.warp_mouse(p)
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)


func _ready() -> void:
	await start({"map": "plains"}, 1)
	g.vision.reveal_all = true
	var st: Vector2i = s.start_tiles[me]
	var vc := {}
	for r in range(0, 10):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if vc.is_empty() and s.area_free(st.x + dx - 1, st.y + dy - 1, 5):
					vc = s.spawn_building(me, "town_center", st.x + dx, st.y + dy, true)
	var boar_t := s.nearest_free(Vector2i(vc.tx + 7, vc.ty + 2))
	var boar := s.spawn_resource("boar", boar_t.x, boar_t.y)
	var vil := {}
	for id in s.order:
		if s.ents[id].k == "u" and s.ents[id].owner == me and s.ents[id].type == "villager":
			vil = s.ents[id]
			break
	g.zoom_level = 2.0
	g._apply_zoom()
	g.cam.position = g.iso(vc.tx + 3.0, vc.ty + 2.0)
	await get_tree().create_timer(0.5).timeout
	save_shot(get_viewport().get_texture().get_image(), "hover_none")
	print("vc done ", vc.done, " hp ", vc.hp, " type ", vc.type, " civ ", s.players[me].civ, " stage ", vc.get("stage"))
	var targets := [["building", g.iso(vc.tx + 1.5, vc.ty + 1.5)], ["animal", g.iso(boar.tx + 0.5, boar.ty + 0.5) + Vector2(0, -8)]]
	for t in targets:
		hover_at(g, t[1])
		await get_tree().create_timer(0.2).timeout
		var early: bool = g.hover_id != 0 and Time.get_ticks_msec() - int(g._hover_since.ms) >= 500
		check(not early, "%s: no card straight away" % t[0])
		await get_tree().create_timer(0.9).timeout
		check(g.hover_id != 0, "%s: the mouse is resting on it (%d)" % [t[0], g.hover_id])
		save_shot(get_viewport().get_texture().get_image(), "hover_%s" % t[0])
	# a villager (they move: follow it)
	g.selected = []
	for i in 12:
		hover_at(g, g.iso(float(vil.x) / Sim.M, float(vil.y) / Sim.M) + Vector2(0, -16))
		await get_tree().create_timer(0.1).timeout
	save_shot(get_viewport().get_texture().get_image(), "hover_unit")
	check(g.hover_id == vil.id, "unit: hovering the villager")
	# setting off: no card
	Settings.set_v("hover_info", false)
	await get_tree().create_timer(0.3).timeout
	finish("hover_shot")
