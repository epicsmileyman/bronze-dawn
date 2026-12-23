extends "res://tests/kit.gd"
## The Upgrades window: the start of a match, a match under way, a founded civilization, a card pointed at, one clicked
## on. Its size: --resolution (and the xvfb screen), e.g. 1280x720, 1920x1080 (150%), 2560x1440 (200%). OUT=<folder>.
## Also checks that every upgrade can be reached and that a click researches and founds.


func _snap(name: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	save_shot(get_viewport().get_texture().get_image(), "tree_%d_%s" % [get_window().size.x, name])


## (in the real window, not on the kit's stage: only there the interface is scaled as a player has it)
func _send(ev: InputEventMouse, p: Vector2) -> void:
	ev.position = p
	ev.global_position = p
	get_tree().root.push_input(ev, true)


func _point(p: Vector2) -> void:
	_send(InputEventMouseMotion.new(), p)


func _click(p: Vector2) -> void:
	_point(p)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		_send(ev, p)
		await get_tree().process_frame


func _mid(key: String) -> Vector2:
	return g.hud.tree.nodes[key].button.get_global_rect().get_center() - Vector2(0, 8)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	DisplayServer.window_set_size(DisplayServer.screen_get_size())      # (the whole of xvfb's screen)
	await get_tree().create_timer(0.5).timeout
	Settings.apply_ui_scale()
	await start({}, 1)
	g.ais.clear()
	var tree = g.hud.tree
	var t0 := Time.get_ticks_usec()
	tree.open()
	print("opening took %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	_point(Vector2(3, 3))
	await _snap("1_start")
	print("scale %s, zoom %s, window %s, content %s, room %s" % [get_tree().root.content_scale_factor, tree.nodes["tech:wheel"].button.zoom, tree.size, tree.canvas.size, tree.scroll.size])
	check(tree.canvas.custom_minimum_size.y <= tree.scroll.size.y + 0.5, "everything fits without scrolling")
	var own: Array = Mods.data.civs.values().reduce(func(all, c): return all + c.get("techs", []), [])
	for t in Mods.data.techs:
		if t in own:
			continue       # (in sight once its civilization is founded, see below)
		var card: Control = tree.nodes["tech:" + t].button
		check(card.is_visible_in_tree() and tree.scroll.get_global_rect().encloses(card.get_global_rect()), "%s is in sight" % t)
	# under way: some buildings, some upgrades done, some affordable, others not
	for b in ["town_center", "smithy", "barracks"]:
		building(b)
	var p: Dictionary = s.players[me]
	for t in ["irrigation", "beaten_paths", "pottery", "tools", "town_watch", "military_drill"]:
		p.techs[t] = true
	p.res.research = 4
	p.tech_points = 9
	s.recompute(me)
	tree.refresh()
	await _snap("2_midgame")
	_point(_mid("tech:paved_roads"))
	await _snap("3_hover")
	check(tree.box.visible, "pointing at a card opens its description")
	check(tree.nodes["tech:bronze_age"].button.mark == "need" and tree.nodes["tech:beaten_paths"].button.mark == "have", "the cards it needs are marked")
	await _click(_mid("tech:elite_axemen"))
	await _snap("4_clicked")
	await _click(tree.canvas.global_position + tree._split.position + Vector2(0, 4))
	check(not tree.box.visible, "a click beside the cards closes it")
	await _click(_mid("tech:masonry"))
	await pause(g, 0.4)
	check(not s.players[me].techs.has("masonry"), "one click only opens the description")
	var btns: Array = tree.details.get_children().filter(func(c): return c is Button)
	check(btns.size() == 1 and btns[0].text == "Research", "... with its Research button")
	if btns.size() == 1:
		await _click(btns[0].get_global_rect().get_center())
	await wait_for(g, func(): return g.sim.players[me].techs.has("masonry"))
	check(g.sim.players[me].techs.has("masonry") and int(g.sim.players[me].res.research) <= 2, "the button researches it")

	# founding: the card, then the button
	p = s.players[me]
	p.techs["bronze_age"] = true
	p.tech_points = s.civ_points_needed() + 2
	p.res.research = 14
	await _click(_mid("civ:romans"))
	await _snap("5_found")
	check(s.is_wanderer(me), "a click on a civilization doesn't found it yet")
	btns = tree.details.get_children().filter(func(c): return c is Button)
	if btns.size() == 1:
		await _click(btns[0].get_global_rect().get_center())
	await wait_for(g, func(): return g.sim.players[me].civ == "romans")
	check(g.sim.players[me].civ == "romans", "its button does")
	var at: String = tree._where("legionary_drill")[0] if not tree._where("legionary_drill").is_empty() else ""
	check(at in ["", "Barracks", "Smithy", "Village Center"], "the match has the building it needs (%s)" % at)
	tree._select("")
	s.players[me].res.research = 14
	await pause(g, 0.4)
	await _click(_mid("tech:legionary_drill"))
	await _click(_mid("tech:legionary_drill"))
	await wait_for(g, func(): return g.sim.players[me].techs.has("legionary_drill"))
	check(g.sim.players[me].techs.has("legionary_drill"), "a second click on a card researches too")
	tree._select("")
	_point(Vector2(3, 3))
	await pause(g, 0.4)
	await _snap("6_founded")
	for t in Mods.data.civs.romans.techs:
		var card: Control = tree.nodes["tech:" + t].button
		check(card.is_visible_in_tree() and tree.scroll.get_global_rect().encloses(card.get_global_rect()), "%s is in sight" % t)
	_point(_mid("tech:testudo"))
	await _snap("7_hover_own")
	finish("tree_shot")
