extends Node
## Mixed army selected: one button per unit type with counts; clicking one keeps only that type.

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = g.sim
	g.ais.clear()
	var st: Vector2i = s.start_tiles[g.my_slot]
	var ids := []
	var plan := {"archer": 8, "slinger": 6, "spearman": 10, "axeman": 4, "villager": 3}
	var k := 0
	for ut in plan:
		for i in plan[ut]:
			var t := s.nearest_free(Vector2i(st.x + 3 + k % 8, st.y + 3 + k / 8), 6)
			ids.append(s.spawn_unit(g.my_slot, ut, t.x, t.y).id)
			k += 1
	g.cam.position = g.iso(st.x + 7, st.y + 5)
	g.selected = ids
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(1000, 150)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/select_types.png")
	var btns: Array = g.hud.buttons.get_children().filter(func(b): return b is Button and not b.is_queued_for_deletion())
	ok(btns.filter(func(b): return b.tooltip_text.contains("select only these")).size() == 5, "five type buttons")
	ok(btns.any(func(b): return b.tooltip_text.begins_with("To arms")), "a call-to-arms button for the villagers")
	ok(g.hud.info_detail.text.contains("8 Archers") and g.hud.info_detail.text.contains("10 Spearmen"), "counts listed: " + g.hud.info_detail.text)
	# click the archer button
	var arch: Button = null
	for b in btns:
		if b.tooltip_text.begins_with("8 Archers"):
			arch = b
	ok(arch != null, "archer button")
	if arch:
		arch.pressed.emit()
	await get_tree().create_timer(0.5).timeout
	ok(g.selected.size() == 8 and g.selected.all(func(id): return s.ents[id].type == "archer"), "only archers selected")
	get_viewport().get_texture().get_image().save_png("/home/claude/art/select_archers.png")
	# move them
	g.send({"t": "move", "ids": g.selected, "x": st.x + 14, "y": st.y + 2})
	await get_tree().create_timer(0.5).timeout
	ok(ids.filter(func(id): return s.ents[id].st == "move").size() == 8, "only the archers walk off")
	# shift-click drops a type
	g.selected = ids
	await get_tree().create_timer(0.5).timeout
	btns = g.hud.buttons.get_children().filter(func(b): return b is Button and not b.is_queued_for_deletion())
	Input.parse_input_event(_shift(true))
	await get_tree().process_frame
	await get_tree().process_frame
	for b in btns:
		if b.tooltip_text.contains("Villager"):
			b.pressed.emit()
	Input.parse_input_event(_shift(false))
	ok(g.selected.size() == 28 and g.selected.all(func(id): return s.ents[id].type != "villager"), "shift-click leaves the villagers out (%d)" % g.selected.size())
	print("select_shot: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails else 0)


func _shift(down: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = KEY_SHIFT
	e.physical_keycode = KEY_SHIFT
	e.pressed = down
	return e
