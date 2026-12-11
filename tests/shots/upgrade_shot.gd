extends Node
## Screenshots: one upgrade (The Wheel) selected in the Upgrades window before and after researching it.

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.player_name = "Matt"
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
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id()))
	for i in 2600:
		g._process(0.1)
	g.ais.pop_back()
	var me: Dictionary = g.sim.players[g.my_slot]
	me.civ = "wanderers"
	me.tech_points = 23
	me.techs["bronze_age"] = true
	me.techs.erase("wheel")
	me.res = {"food": 900, "wood": 700, "clay": 600, "metal": 400, "research": 5}
	g.sim.recompute(g.my_slot)
	g.hud.tree.open()
	g.hud.tree._select("tech:wheel")
	for i in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/upgrade_before.png")
	for b in g.hud.tree.details.get_children():
		if b is Button and b.text == "Research" and not b.disabled:
			b.pressed.emit()
	for i in 5:
		g._process(0.1)
		await get_tree().process_frame
	g.hud.tree._select("tech:wheel")
	for i in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/upgrade_after.png")
	print("wheel researched: ", me.techs.has("wheel"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
