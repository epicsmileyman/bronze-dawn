extends Node
## Renders screenshots of a running match: xvfb-run godot --path . res://tests/shots/shot.tscn

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Matt")
	Net.add_ai()
	Net.start_game()
	await get_tree().process_frame
	var g = main.game
	g.slice_steps = false        # (run by hand below: a step is always done in one go)
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id()))  # let the AI play our side for the picture
	for i in int(OS.get_environment("SHOT_TICKS") if OS.get_environment("SHOT_TICKS") != "" else "1800"):
		g._process(0.1)
	var st: Vector2i = g.sim.start_tiles[g.my_slot]
	g.cam.position = g.iso(st.x + 2, st.y + 1)
	g.cam.zoom = Vector2(1.6, 1.6)
	var vs := []
	for id in g.sim.order:
		var e: Dictionary = g.sim.ents[id]
		if e.k == "u" and e.owner == g.my_slot and vs.size() < 6:
			vs.append(id)
	g.selected = vs
	for i in 20:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/shot1.png")
	# the town center selected, zoomed out, ready to found a civilization
	g.ais.pop_back()
	var me: Dictionary = g.sim.players[g.my_slot]
	me.civ = "wanderers"
	me.tech_points = 560
	g.sim.recompute(g.my_slot)
	for id in g.sim.order:
		var e: Dictionary = g.sim.ents[id]
		if e.k == "b" and e.owner == g.my_slot and e.type == "town_center":
			g.selected = [id]
	g.cam.zoom = Vector2(1.0, 1.0)
	for i in 20:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/shot2.png")
	g.cam.zoom = Vector2(1.6, 1.6)
	g.selected = vs
	g.placing = "barracks"
	Input.warp_mouse(Vector2(900, 470))
	for i in 20:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/shot3.png")
	get_tree().quit()
