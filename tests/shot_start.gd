extends Node
func _snap(name: String) -> void:
	for i in 15:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/" + name + ".png")

func _ready() -> void:
	Settings.player_name = "Matt"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Matt")
	Net.add_ai(); Net.add_ai(); Net.add_ai()
	Net.set_ai_difficulty(-2, "hard"); Net.set_ai_difficulty(-3, "easy")
	Net.set_setting("map", "lakes"); Net.set_setting("size", "large"); Net.set_setting("resources", "rich")
	await _snap("lobby_mapmaker")
	Net.start_game()
	await get_tree().process_frame
	var g = main.game
	g.slice_steps = false        # (run by hand below: a step is always done in one go)
	for i in 3:
		g._process(0.1)
	var leader := {}
	for id in g.sim.order:
		var e: Dictionary = g.sim.ents[id]
		if e.k == "u" and e.owner == g.my_slot and e.type == "leader":
			leader = e
	g.selected = [leader.id]
	g.cam.position = g.unit_screen(leader)
	g.cam.zoom = Vector2(1.6, 1.6)
	await _snap("start_leader")
	# let the AI play our side for a bit: found the village and grow
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id()))
	for i in 700:
		g._process(0.1)
	g.selected = []
	await _snap("start_village")
	get_tree().quit()
