extends "res://tests/kit.gd"
## Tab opens and closes the scoreboard during a match, even with a button focused; it keeps up to date;
## not while typing in the chat. OUT=<png> saves a picture.

func _press(k: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	var up := ev.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	await get_tree().process_frame
	await get_tree().process_frame


func _ready() -> void:
	await start({}, 1)
	run(30)
	check(not g.hud.score_panel.visible, "no scoreboard to begin with")
	await _press(KEY_TAB)
	check(g.hud.score_panel.visible, "Tab opens the scoreboard")
	var rows0: int = g.hud.score_box.get_child_count()
	check(rows0 > 2, "with a row per player (%d lines)" % rows0)
	if OS.get_environment("OUT") != "":
		get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT"))
	# kept up to date while open
	var ms0: int = g.hud._score_ms
	await get_tree().create_timer(1.3).timeout
	await get_tree().process_frame
	check(g.hud._score_ms > ms0, "it refreshes itself while open")
	await _press(KEY_TAB)
	check(not g.hud.score_panel.visible, "Tab again closes it")
	# a button with the focus (Tab would normally move between buttons): still the scoreboard
	var b: Button = g.hud.menu_btn if "menu_btn" in g.hud else null
	if b == null:
		for c in g.hud.find_children("*", "Button", true, false):
			if c.is_visible_in_tree():
				b = c
				break
	if b:
		b.grab_focus()
		await get_tree().process_frame
	await _press(KEY_TAB)
	check(g.hud.score_panel.visible, "Tab works with a button focused too")
	await _press(KEY_ESCAPE)
	check(not g.hud.score_panel.visible, "Esc closes it")
	finish("scoreboard_qa")
