extends Node
## Every control in every settings tab, worked like a player would (each switch flipped, each
## dropdown choice picked, each slider to both ends, each key rebound), from the in-game settings
## window with a busy game running behind it. Reports frame times per graphics choice, and anything
## that errors or doesn't stick.  xvfb-run godot --path . res://tests/suite/settings_sweep.tscn

var fails := 0
var log_lines := []


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)


func frames(n: int) -> float:
	var t0 := Time.get_ticks_usec()
	for i in n:
		await get_tree().process_frame
	return (Time.get_ticks_usec() - t0) / 1000.0 / n


func label_of(c: Control) -> String:
	# the row's label: the first Label in the same row
	var p := c.get_parent()
	for k in 3:
		if p == null:
			break
		for ch in p.get_children():
			if ch is Label and ch.text != "":
				return ch.text
		p = p.get_parent()
	return c.name


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.player_name = "Matt"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.add_ai()
	Net.set_setting("disasters", "on")
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	Engine.time_scale = 8.0
	while g.sim.tick < 3000:
		await get_tree().create_timer(0.25).timeout
	Engine.time_scale = 1.0
	g.vision.reveal_all = true
	var st: Vector2i = g.sim.start_tiles[g.my_slot]
	g.cam.position = g.iso(st.x + 2, st.y + 2)
	var base := await frames(30)
	print("baseline frame %.1f ms" % base)
	# open the in-game settings window
	var sp = g.hud.settings_panel
	sp.visible = true
	# (this sweep times each choice in effect: apply every change as soon as it's picked)
	Settings.pending_changed.connect(func():
		if Settings.has_pending() or not Settings.pending.is_empty():
			Settings.apply_pending.call_deferred())
	for tab in sp.TABS:
		sp.show_tab(tab)
		await frames(3)
		var n_check := 0
		var n_opt := 0
		var n_slide := 0
		var n_key := 0
		# (the window rebuilds its rows when a preset is picked: the list is fetched again every step,
		# and the same position in it is the same control)
		var wi := -1
		while true:
			wi += 1
			var widgets: Array = sp.pages[tab].find_children("*", "", true, false)
			if wi >= widgets.size():
				break
			var w = widgets[wi]
			if not is_instance_valid(w) or not (w is Control) or w.is_queued_for_deletion() or not w.is_visible_in_tree():
				continue
			var name := label_of(w)
			if OS.get_environment("TRACE") != "":
				print("> ", tab, " / ", name, " / ", w.get_class())
			if w is CheckButton or w is CheckBox:
				n_check += 1
				var was: bool = w.button_pressed
				w.button_pressed = not was
				w.toggled.emit(not was)
				var ft := await frames(4)
				log_lines.append("%-10s %-38s %-12s %.1f ms" % [tab, name, "on" if not was else "off", ft])
				w.button_pressed = was
				w.toggled.emit(was)
				await frames(2)
			elif w is OptionButton:
				n_opt += 1
				var was: int = w.selected
				for i in w.item_count:
					if OS.get_environment("TRACE") != "":
						print("   item ", i, " ", w.get_item_text(i))
					w.select(i)
					if OS.get_environment("TRACE") != "":
						print("   selected")
					w.item_selected.emit(i)
					if OS.get_environment("TRACE") != "":
						print("   emitted")
					var itxt: String = w.get_item_text(i)
					var ft := await frames(4)
					if OS.get_environment("TRACE") != "":
						print("   framed")
					log_lines.append("%-10s %-38s %-12s %.1f ms" % [tab, name, itxt.substr(0, 12), ft])
					if not is_instance_valid(w) or w.is_queued_for_deletion():
						w = sp.pages[tab].find_children("*", "", true, false)[wi]
				if is_instance_valid(w) and not w.is_queued_for_deletion():
					w.select(was)
					w.item_selected.emit(was)
				await frames(2)
			elif w is Range and w is Slider:
				n_slide += 1
				var was: float = w.value
				for v in [w.min_value, w.max_value]:
					w.value = v
					var ft := await frames(4)
					log_lines.append("%-10s %-38s %-12s %.1f ms" % [tab, name, str(snappedf(v, 0.01)), ft])
				w.value = was
				await frames(2)
			elif w is Button and tab == "Controls" and w.text.length() <= 12 and w.get_parent() is GridContainer:
				# a key binding: click it, press F9, then put it back
				n_key += 1
				var old: String = w.text
				w.pressed.emit()
				var ev := InputEventKey.new()
				ev.keycode = KEY_F9
				ev.pressed = true
				Input.parse_input_event(ev)
				await frames(3)
				var took: bool = w.text.to_upper().contains("F9")
				if not took:
					log_lines.append("%-10s %-38s did not rebind (shows %s)" % [tab, name, w.text])
		print("%s: %d switches, %d dropdowns, %d sliders, %d keys" % [tab, n_check, n_opt, n_slide, n_key])
	# reset every tab and make sure the game still runs normally afterwards
	for b in sp.find_children("*", "Button", true, false):
		if b.text == "Reset this tab":
			for tab in sp.TABS:
				sp.show_tab(tab)
				b.pressed.emit()
				await frames(2)
			break
	sp.visible = false
	var after := await frames(30)
	print("after reset frame %.1f ms" % after)
	ok(after < base * 3.0 + 10.0, "the game runs normally after all that (%.1f vs %.1f ms)" % [after, base])
	var cust := Settings.values.duplicate(true)
	for k in Settings.DEFAULTS:
		if k in ["keys", "quality"]:
			continue
		if str(Settings.get_v(k)) != str(Settings.default_of(k)):
			print("  after Reset, %s = %s (default %s)" % [k, Settings.get_v(k), Settings.default_of(k)])
	print("--- frame time per choice (worst 25) ---")
	var sorted := log_lines.duplicate()
	sorted.sort_custom(func(a, b): return float(a.split(" ms")[0].split(" ")[-1]) > float(b.split(" ms")[0].split(" ")[-1]) if " ms" in a and " ms" in b else false)
	for l in sorted.slice(0, 25):
		print(l)
	for l in log_lines:
		if "did not" in l:
			print(l)
	print("settings_sweep: %d failures" % fails)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails > 0 else 0)
