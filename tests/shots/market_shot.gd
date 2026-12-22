extends "res://tests/kit.gd"
## Screenshots: market window, kiln panel, markets in the world. OUT=<folder>.

func _ready() -> void:
	Settings.set_v("game_speed", 2.0)
	await start({}, 2)
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	Engine.time_scale = 6.0
	while g.sim.tick < 9000:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	Settings.set_v("game_speed", 1.0)
	g.ais.pop_back()
	var me: Dictionary = g.sim.players[g.my_slot]
	print("me techs bartering ", me.techs.has("bartering"), " res ", me.res)
	var mk := {}
	var kl := {}
	for id in g.sim.buildings_of(g.my_slot):
		var b: Dictionary = g.sim.ents[id]
		if b.type == "market" and b.done:
			mk = b
		if b.type == "kiln" and b.done:
			kl = b
	if mk.is_empty():
		me.techs["bartering"] = true
		var tc: Dictionary = {}
		for id in g.sim.buildings_of(g.my_slot):
			if g.sim.bdef(g.sim.ents[id]).get("is_capital", false) or g.sim.ents[id].type == "town_center":
				tc = g.sim.ents[id]
		for r in range(5, 16):
			if not mk.is_empty():
				break
			for dx in range(-r, r + 1):
				if not mk.is_empty():
					break
				for dy in [-r, r]:
					if g.sim.area_free(tc.tx + dx - 1, tc.ty + dy - 1, 5):
						mk = g.sim.spawn_building(g.my_slot, "market", tc.tx + dx, tc.ty + dy, true)
						break
	me.res.food += 400; me.res.wood += 300; me.res.leather += 60
	print("market ", not mk.is_empty(), " kiln ", not kl.is_empty())
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(5, 300)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
	if not mk.is_empty():
		g.selected = [mk.id]
		g.cam.position = g.iso(mk.tx + 1.5, mk.ty + 1.5)
		await get_tree().create_timer(1.0).timeout
		save_shot(get_viewport().get_texture().get_image(), "market_world")
		g.hud.market.open()
		await get_tree().create_timer(1.0).timeout
		save_shot(get_viewport().get_texture().get_image(), "market_window")
		g.hud.market.visible = false
	if not kl.is_empty():
		g.selected = [kl.id]
		g.cam.position = g.iso(kl.tx + 1.0, kl.ty + 1.0)
		await get_tree().create_timer(1.0).timeout
		save_shot(get_viewport().get_texture().get_image(), "kiln_panel")
	finish("market_shot")
