extends "res://tests/kit.gd"
## Tab opens and closes the scoreboard during a match, even with a button focused; it keeps up to date;
## not while typing in the chat. OUT=<png> saves a picture.

func _press(k: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = true
	Input.parse_input_event(ev)
	await frame(g)
	var up := ev.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	await frame(g)
	await frame(g)


func _ready() -> void:
	await start({}, 1)
	run(30)
	# (the test presses Tab: say so plainly if this run's settings have the scoreboard on another key)
	check(Settings.key_for("scoreboard") == KEY_TAB, "the scoreboard key is Tab in this run's settings (it is %s)" % Settings.key_name("scoreboard"))
	check(not g.hud.score_panel.visible, "no scoreboard to begin with")
	await _press(KEY_TAB)
	real(g)     # (multi-core: the real game is safe to touch again)
	check(g.hud.score_panel.visible, "Tab opens the scoreboard")
	var rows0: int = g.hud.score_box.get_child_count()
	check(rows0 > 2, "with a row per player (%d lines)" % rows0)
	if OS.get_environment("OUT") != "":
		get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT"))
	# kept up to date while open
	var ms0: int = g.hud._score_ms
	await wait_for(g, func(): return g.hud._score_ms > ms0, 5.0)
	print("(the open scoreboard was made again after %.2f s)" % ((g.hud._score_ms - ms0) / 1000.0))
	check(g.hud._score_ms > ms0, "it refreshes itself while open")
	# and on a slow PC (0.4 s between the HUD's updates, one bigger job in each): its turn comes within four updates
	g.hud.set_process(false)
	await pause(g, 1.1)
	ms0 = g.hud._score_ms
	var ups := 0
	for i in 60:
		await frame(g)
		g.hud._hud_acc = 0.0
		g.hud._process(0.4)
		if g.hud._hud_acc < 0.1:     # (an update was made; else the frame had another job and it was put off)
			ups += 1
		if g.hud._score_ms > ms0 or ups >= 12:
			break
	g.hud.set_process(true)
	check(g.hud._score_ms > ms0 and ups <= 5, "on a slow PC the scoreboard still gets its turn (after %d updates)" % ups)
	await _press(KEY_TAB)
	real(g)     # (multi-core: the real game is safe to touch again)
	check(not g.hud.score_panel.visible, "Tab again closes it")
	# a button with the focus (Tab would normally move between buttons): still the scoreboard
	# (the top-bar buttons never take the keyboard's attention (focus_mode NONE): one that can is used,
	# or failing that a button of the test's own in the HUD)
	var b: Button = null
	for c in g.hud.find_children("*", "Button", true, false):
		if c.is_visible_in_tree() and c.focus_mode != Control.FOCUS_NONE:
			b = c
			break
	var own := b == null
	if own:
		b = Button.new()
		b.text = "test"
		b.position = Vector2(400, 300)
		g.hud.add_child(b)
		await frame(g)
	b.grab_focus()
	await frame(g)
	check(get_viewport().gui_get_focus_owner() == b, "(a button has the keyboard's attention)")
	await _press(KEY_TAB)
	real(g)     # (multi-core: the real game is safe to touch again)
	check(g.hud.score_panel.visible, "Tab works with a button focused too")
	check(get_viewport().gui_get_focus_owner() == b, "and Tab did not move on to another button")
	if own:
		b.queue_free()
	await _press(KEY_ESCAPE)
	real(g)     # (multi-core: the real game is safe to touch again)
	check(not g.hud.score_panel.visible, "Esc closes it")
	finish("scoreboard_qa")
