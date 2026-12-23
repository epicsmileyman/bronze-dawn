extends "res://tests/kit.gd"
## Mixed army selected: one button per unit type with counts; clicking one keeps only that type.
## OUT=<folder>.


func _ready() -> void:
	await start({}, 1)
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
	save_shot(get_viewport().get_texture().get_image(), "select_types")
	var btns: Array = (g.hud.buttons.get_children() + g.hud.queue_box.get_children()).filter(func(b): return b is Button and not b.is_queued_for_deletion())
	check(btns.filter(func(b): return _tip(b).contains("select only these")).size() == 5, "five type buttons")
	check(btns.any(func(b): return _tip(b).begins_with("To arms")), "a call-to-arms button for the villagers")
	check(btns.any(func(b): return _tip(b).begins_with("8 Archers")) and btns.any(func(b): return _tip(b).begins_with("10 Spearmen")), "counts listed")
	# click the archer button
	var arch: Button = null
	for b in btns:
		if _tip(b).begins_with("8 Archers"):
			arch = b
	check(arch != null, "archer button")
	if arch:
		arch.pressed.emit()
	await get_tree().create_timer(0.5).timeout
	check(g.selected.size() == 8 and g.selected.all(func(id): return s.ents[id].type == "archer"), "only archers selected")
	save_shot(get_viewport().get_texture().get_image(), "select_archers")
	# move them
	g.send({"t": "move", "ids": g.selected, "x": st.x + 14, "y": st.y + 2})
	await get_tree().create_timer(0.5).timeout
	check(ids.filter(func(id): return s.ents[id].st == "move").size() == 8, "only the archers walk off")
	# shift-click drops a type
	g.selected = ids
	await get_tree().create_timer(0.5).timeout
	btns = (g.hud.buttons.get_children() + g.hud.queue_box.get_children()).filter(func(b): return b is Button and not b.is_queued_for_deletion())
	Input.parse_input_event(_shift(true))
	await get_tree().process_frame
	await get_tree().process_frame
	for b in btns:
		if _tip(b).contains("Villager"):
			b.pressed.emit()
	Input.parse_input_event(_shift(false))
	check(g.selected.size() == 28 and g.selected.all(func(id): return s.ents[id].type != "villager"), "shift-click leaves the villagers out (%d)" % g.selected.size())
	finish("select_shot")


func _shift(down: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = KEY_SHIFT
	e.physical_keycode = KEY_SHIFT
	e.pressed = down
	return e


## What a panel button says (the HUD keeps its own hover text, not tooltip_text).
func _tip(b: Node) -> String:
	return str(b.get_meta("tip", ""))
