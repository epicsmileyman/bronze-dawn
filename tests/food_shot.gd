extends Node
## Screenshot of the food readout after a few minutes of play (an AI plays our side).

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("game_speed", 2.0)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	Engine.time_scale = 4.0
	while g.sim.tick < 4200:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	Settings.set_v("game_speed", 1.0)
	g.ais.pop_back()
	await get_tree().create_timer(1.5).timeout
	for pair in [["food", g.hud.food_panel], ["wood", g.hud.res_panels.wood], ["metal", g.hud.res_panels.metal], ["people", g.hud.pop_panel]]:
		var mp: Vector2 = (pair[1] as Control).get_global_rect().get_center()
		Input.warp_mouse(mp + Vector2(30, 0))
		var mm := InputEventMouseMotion.new()
		mm.position = mp + Vector2(30, 0)
		Input.parse_input_event(mm)
		await get_tree().create_timer(0.3).timeout
		Input.warp_mouse(mp)
		mm = InputEventMouseMotion.new()
		mm.position = mp
		Input.parse_input_event(mm)
		await get_tree().create_timer(1.6).timeout
		print("--- ", pair[0], "\n", (pair[1] as Control).tooltip_text)
		get_viewport().get_texture().get_image().save_png("/home/claude/art/tip_%s.png" % pair[0])
	# HUD with a busy selection: the Village Center, training a few villagers
	var mm2 := InputEventMouseMotion.new()
	mm2.position = Vector2(640, 300)
	Input.warp_mouse(mm2.position)
	Input.parse_input_event(mm2)
	g._go_capital()
	var tc: Dictionary = g.sim.ents[g.selected[0]]
	g.sim.players[g.my_slot].res.food = 2000
	for i in 3:
		g.sim.apply_cmd(Net.my_id(), {"t": "train", "b": tc.id, "u": "villager"})
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/hud_tc.png")
	g.selected = []
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/hud_none.png")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
