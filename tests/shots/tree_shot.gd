extends "res://tests/kit.gd"
## The Upgrades window: the start of a match, a match under way, a founded civilization, a card pointed at, one clicked
## on. Its size: --resolution (and the xvfb screen), e.g. 1280x720, 1920x1080, 2560x1440. OUT=<folder>.
## Also checks that every upgrade can be reached and that a click researches and founds.


func _snap(name: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	save_shot(stage.get_texture().get_image(), "tree_%d_%s" % [get_window().size.x, name])


func _mid(key: String) -> Vector2:
	return g.hud.tree.nodes[key].button.get_global_rect().get_center() - Vector2(0, 8)


func _ready() -> void:
	own_pointer = true
	await start({}, 1)
	g.ais.clear()
	var tree = g.hud.tree
	var t0 := Time.get_ticks_usec()
	tree.open()
	print("opening took %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	point(Vector2(3, 3))
	await _snap("1_start")
	print("window %s, content %s, room %s" % [tree.size, tree.canvas.size, tree.scroll.size])
	check(tree.canvas.custom_minimum_size.y <= tree.scroll.size.y + 0.5, "everything fits without scrolling")
	for t in Mods.data.techs:
		tree._select("tech:" + t)
		var card: Control = tree.nodes["tech:" + t].button
		check(card.is_visible_in_tree() and tree.scroll.get_global_rect().encloses(card.get_global_rect()), "%s is in sight" % t)
	tree._select("")

	# under way: some upgrades done, some affordable, others not
	var p: Dictionary = s.players[me]
	for t in ["irrigation", "beaten_paths", "pottery", "tools", "town_watch", "military_drill"]:
		p.techs[t] = true
	p.res.research = 4
	p.tech_points = 9
	s.recompute(me)
	tree.refresh()
	await _snap("2_midgame")
	point(_mid("tech:paved_roads"))
	await _snap("3_hover")
	check(tree.box.visible, "pointing at a card opens its description")
	check(tree.nodes["tech:bronze_age"].button.mark == "need" and tree.nodes["tech:beaten_paths"].button.mark == "have", "the cards it needs are marked")
	await click(_mid("tech:elite_axemen"))
	await _snap("4_clicked")
	await click(_mid("tech:masonry"))
	await pause(g, 0.4)
	check(not s.players[me].techs.has("masonry"), "one click only opens the description")
	var btns: Array = tree.details.get_children().filter(func(c): return c is Button)
	check(btns.size() == 1 and btns[0].text == "Research", "... with its Research button")
	if btns.size() == 1:
		await click(btns[0].get_global_rect().get_center())
	await wait_for(g, func(): return g.sim.players[me].techs.has("masonry"))
	check(g.sim.players[me].techs.has("masonry") and int(g.sim.players[me].res.research) == 1, "the button researches it")

	# founding: the card, then the button
	p = s.players[me]
	p.techs["bronze_age"] = true
	p.tech_points = s.civ_points_needed() + 2
	p.res.research = 14
	await click(_mid("civ:romans"))
	await _snap("5_found")
	check(s.is_wanderer(me), "a click on a civilization doesn't found it yet")
	btns = tree.details.get_children().filter(func(c): return c is Button)
	if btns.size() == 1:
		await click(btns[0].get_global_rect().get_center())
	await wait_for(g, func(): return g.sim.players[me].civ == "romans")
	check(g.sim.players[me].civ == "romans", "its button does")
	await click(_mid("tech:legionary_drill"))
	await click(_mid("tech:legionary_drill"))
	await wait_for(g, func(): return g.sim.players[me].techs.has("legionary_drill"))
	check(g.sim.players[me].techs.has("legionary_drill"), "a second click on a card researches too")
	tree._select("")
	point(Vector2(3, 3))
	await pause(g, 0.4)
	await _snap("6_founded")
	point(_mid("tech:testudo"))
	await _snap("7_hover_own")
	finish("tree_shot")
