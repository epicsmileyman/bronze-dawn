extends Node
## The idle-villager box in the top bar: counts, click cycles, shift-click selects all.

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)


func _click(ctrl: Control, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.shift_pressed = shift
	ctrl.gui_input.emit(e)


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
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	Engine.time_scale = 6.0
	while s.tick < 1800:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	g.ais.clear()
	var vils := []
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == g.my_slot and e.type == "villager":
			vils.append(id)
	for id in vils.slice(0, 3):
		s.ents[id].st = "idle"
		s.ents[id].path = []
	g.selected = []
	await get_tree().create_timer(0.6).timeout
	ok(g.hud.idle_label.text == "3", "box shows 3 idle (%s)" % g.hud.idle_label.text)
	get_viewport().get_texture().get_image().save_png("/home/claude/art/idle_box.png")
	_click(g.hud.idle_panel)
	ok(g.selected.size() == 3 and vils.slice(0, 3).all(func(id): return id in g.selected), "click selects every idle villager (%d)" % g.selected.size())
	_click(g.hud.idle_panel)
	ok(g.selected.size() == 3, "click again: still all of them")
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/idle_all.png")
	_click(g.hud.idle_panel, true)
	ok(g.selected.size() == 1 and g.selected[0] in vils.slice(0, 3), "shift-click: one at a time")
	var first: int = g.selected[0]
	_click(g.hud.idle_panel, true)
	ok(g.selected.size() == 1 and g.selected[0] != first, "shift-click again: the next one")
	var far: Vector2i = s.start_tiles[g.my_slot] + Vector2i(20, 20)
	s.apply_cmd(Net.my_id(), {"t": "move", "ids": vils.slice(0, 3), "x": far.x, "y": far.y})
	await get_tree().create_timer(0.6).timeout
	var really := 0
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == g.my_slot and e.type == "villager" and e.st == "idle":
			really += 1
	ok(g.hud.idle_label.text == str(really) and vils.slice(0, 3).all(func(id): return s.ents[id].st != "idle"), "box keeps count as they get going (%s vs %d)" % [g.hud.idle_label.text, really])
	print("idle_shot: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails else 0)
