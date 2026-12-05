extends Node
func _ready() -> void:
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
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id()))
	for i in 2600:
		g._process(0.1)
	g.ais.pop_back()
	var me: Dictionary = g.sim.players[g.my_slot]
	me.civ = "wanderers"
	me.tech_points = 560
	me.res = {"food": 900, "wood": 700, "clay": 600, "metal": 400}
	g.sim.recompute(g.my_slot)
	g.hud.tree.open()
	g.hud.tree._select("tech:shaft_mining")
	for i in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/tree_tech.png")
	g.hud.tree._select("civ:egyptians")
	for i in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/tree_civ.png")
	# found Egypt from the tree and check it took
	for b in g.hud.tree.details.get_children():
		if b is Button:
			b.pressed.emit()
	for i in 5:
		g._process(0.1)
	g.hud.tree._select("tech:hanging_gardens")
	g.hud.tree.get_child(0).get_child(3).get_child(0).scroll_vertical = 300
	for i in 10:
		await get_tree().process_frame
	print("civ after Found button: ", me.civ)
	get_viewport().get_texture().get_image().save_png("/home/claude/art/tree_after.png")
	get_tree().quit()
