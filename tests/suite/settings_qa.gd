extends "res://tests/kit.gd"
## Checks every settings tab and that the options really change the game.
## xvfb-run godot --path . res://tests/suite/settings_qa.tscn


func _snap(name: String) -> void:
	for i in 8:
		await get_tree().process_frame
	save_shot(get_viewport().get_texture().get_image(), name)


## Multi-core's default (on with 6+ processor threads, native sim or not) and what becomes of the value
## in files saved by earlier versions (rev: their "mc_default", 0 = none). Reads and writes the test's own
## settings file; _load_file leaves BD_SET (the mc pass) out of it.
func _mc_default_checks() -> void:
	var cores := OS.get_environment("BD_CORES")
	var was := FileAccess.get_file_as_string(Settings.PATH)
	for n in [8, 6, 4]:
		OS.set_environment("BD_CORES", str(n))
		var big: bool = n >= 6
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
		Settings._load_file()
		check(Settings.values["multi_core"] == big, "%d threads, no file: multi_core is %s" % [n, big])
		for rev in [0, 1, 2, 3, 4]:
			for saved in [false, true]:
				var c := ConfigFile.new()
				if rev > 0:
					c.set_value("player", "mc_default", rev)
				c.set_value("options", "multi_core", saved)
				c.save(Settings.PATH)
				Settings._load_file()
				var want: bool = saved or (big and rev in [0, 2])
				check(Settings.values["multi_core"] == want, "%d threads, file of kind %d with multi_core %s: now %s" % [n, rev, saved, want])
				# chosen by hand after that, and the game started again (twice): kept
				for pick in [false, true]:
					Settings._forced.clear()
					Settings.values["multi_core"] = pick
					for twice in 2:
						Settings.save_settings()
						Settings._load_file()
					check(Settings.values["multi_core"] == pick, "... and %s chosen after that stays" % pick)
	# a file of an older version, with options there are no more: they are passed over, and not written again
	var old := ConfigFile.new()
	old.set_value("player", "mc_default", 4)
	old.set_value("options", "zoom_speed", 1.5)
	for k in ["view_threads", "fog_spread", "gpu_weather", "gpu_minimap_fog", "gpu_static"]:
		old.set_value("options", k, true)
	old.save(Settings.PATH)
	Settings._load_file()
	check(Settings.values["zoom_speed"] == 1.5 and Settings.values.size() == Settings.DEFAULTS.size(), "an older file: its options are read, those gone are not")
	Settings.save_settings()
	var again := ConfigFile.new()
	check(again.load(Settings.PATH) == OK and again.get_value("options", "zoom_speed") == 1.5, "... and it is saved")
	for k in ["view_threads", "fog_spread", "gpu_weather", "gpu_minimap_fog", "gpu_static"]:
		check(not again.has_section_key("options", k), "... without " + k)
	OS.set_environment("BD_CORES", cores)
	var f := FileAccess.open(Settings.PATH, FileAccess.WRITE)
	f.store_string(was)
	f.close()
	Settings.load_settings()


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.apply_keys()
	Settings.player_name = "Matt"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.5).timeout
	main.show_settings(true)
	var sp: SettingsPanel = main.settings_panel
	for t in SettingsPanel.TABS:
		sp.show_tab(t)
		await _snap("settings_" + t.to_lower())
		check(sp.pages[t].visible, "tab %s visible" % t)
		check(sp.size.x <= 1280 and sp.size.y <= 720, "panel fits the screen on %s (%s)" % [t, sp.size])

	# audio buses and sounds
	check(AudioServer.get_bus_index("Music") > 0 and AudioServer.get_bus_index("Effects") > 0, "audio buses exist")
	check(Sfx.streams.size() >= 21, "sounds loaded (%d)" % Sfx.streams.size())
	Settings.set_v("vol_music", 0.25)
	check(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")) - linear_to_db(0.25)) < 0.01, "music volume applies")
	Settings.set_v("vol_effects", 0.0)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Effects")), "effects mute at 0")
	Settings.set_v("vol_effects", 0.8)
	check(Sfx.music.playing, "music plays on the menu")

	# graphics
	Settings.set_v("fps_cap", 5)
	check(Engine.max_fps == 0, "fps unlimited")
	Settings.set_v("fps_cap", 1)
	check(Engine.max_fps == 60, "fps 60")
	await get_tree().process_frame
	check(absf(get_tree().root.content_scale_factor - 1.0) < 0.01, "auto ui scale is 100% at 720p")
	Settings.set_v("ui_auto", false)
	Settings.set_v("ui_scale", 1.15)
	await get_tree().process_frame
	check(absf(get_tree().root.content_scale_factor - 1.15) < 0.01, "manual ui scale applies")
	Settings.set_v("ui_scale", 2.0)
	await get_tree().process_frame
	check(absf(get_tree().root.content_scale_factor - 1.2) < 0.01, "ui scale is capped so menus fit (%s)" % get_tree().root.content_scale_factor)
	Settings.set_v("ui_scale", 1.0)
	Settings.set_v("ui_auto", true)

	# graphics quality presets
	Settings.set_quality(0)
	check(Engine.max_fps == 30 and not Settings.get_v("weather") and not Settings.get_v("ground_details") and int(Settings.get_v("detail_level")) == 0, "Low preset turns effects off, 30 FPS")
	Settings.set_v("weather", true)
	check(int(Settings.get_v("quality")) == 3, "changing an option by hand makes it Custom")
	Settings.set_v("weather", false)
	check(int(Settings.get_v("quality")) == 0, "changing it back is Low again")
	Settings._focused = false
	Settings._apply_fps()
	check(Engine.max_fps == 10, "10 FPS in the background")
	Settings._focused = true
	Settings._apply_fps()
	Settings.set_quality(2)
	check(int(Settings.get_v("detail_level")) == 2 and Settings.get_v("weather") and Engine.max_fps == 60, "High preset")
	Settings.set_quality(1)
	check(Settings.get_v("chimney_smoke") and int(Settings.get_v("minimap_rate")) == 1, "Medium preset")
	sp._build_pages()
	sp.show_tab("Graphics")
	await _snap("settings_graphics_top")
	var gsc: ScrollContainer = sp.pages["Graphics"]
	gsc.scroll_vertical = 10000
	await _snap("settings_graphics_bottom")
	# Apply keeps the page where it was, in every frame drawn on the way
	gsc.scroll_vertical = 150
	var was: int = gsc.scroll_vertical
	Settings.stage("contrast", 1.2)
	sp.apply_changes()
	var seen := []
	for i in 6:
		await RenderingServer.frame_post_draw
		seen.append(sp.pages["Graphics"].scroll_vertical)
	check(was > 0 and seen.all(func(y): return y == was), "Apply leaves the page where it was (%d, then %s)" % [was, seen])
	Settings.set_v("contrast", 1.0)
	gsc = sp.pages["Graphics"]
	gsc.scroll_vertical = 0

	# key rebinding, including swapping a key that's already used
	Settings.bind_key("open_upgrades", KEY_U)
	check(Settings.key_for("open_upgrades") == KEY_U, "rebind upgrades to U")
	var ev := InputEventKey.new()
	ev.keycode = KEY_U
	check(ev.is_action("open_upgrades"), "U triggers the upgrades action")
	Settings.bind_key("open_upgrades", KEY_H)
	check(Settings.key_for("select_capital") == KEY_U, "the key that was taken swaps over")
	Settings.reset_section(SettingsPanel.TAB_KEYS["Controls"])
	check(Settings.key_for("open_upgrades") == KEY_T and Settings.key_for("select_capital") == KEY_H, "reset restores keys")
	ev.keycode = KEY_W
	check(ev.is_action("cam_up"), "W scrolls up")
	ev.keycode = KEY_UP
	check(ev.is_action("cam_up"), "arrow up still scrolls")

	# settings survive a restart
	Settings.set_v("brightness", 1.2)
	Settings.set_v("game_speed", 2.0)
	Settings.values = {}
	Settings.load_settings()
	check(absf(float(Settings.get_v("brightness")) - 1.2) < 0.001 and float(Settings.get_v("game_speed")) == 2.0, "saved and loaded")

	_mc_default_checks()

	# capture a key through the actual panel
	sp.show_tab("Controls")
	sp._start_capture("jump_alert")
	var kev := InputEventKey.new()
	kev.keycode = KEY_J
	kev.pressed = true
	Input.parse_input_event(kev)
	await get_tree().process_frame
	await get_tree().process_frame
	check(Settings.staged_key_for("jump_alert") == KEY_J and Settings.key_for("jump_alert") != KEY_J, "panel captures a new key (waiting for Apply)")
	check(sp.apply_btn.text == "Apply (1)" and not sp.apply_btn.disabled, "the Apply button counts the change (%s)" % sp.apply_btn.text)
	sp.apply_btn.pressed.emit()
	check(Settings.key_for("jump_alert") == KEY_J, "Apply puts the new key in effect")
	check(sp.apply_btn.disabled, "nothing left to apply")

	# changes wait for Apply; leaving asks; Discard throws them away; Apply keeps them
	sp.show_tab("Gameplay")
	var rot_opt: OptionButton = null
	for o in sp.pages["Gameplay"].find_children("*", "OptionButton", true, false):
		if o.item_count == 3 and o.get_item_text(2) == "Free":
			rot_opt = o
	check(rot_opt != null, "the View rotation option is there")
	var before_rot = Settings.get_v("view_rotation")
	rot_opt.select(2)
	rot_opt.item_selected.emit(2)
	check(Settings.get_v("view_rotation") == before_rot, "picking Free doesn't change anything yet")
	check(Settings.peek("view_rotation") == 2 and sp._pending_label.text.begins_with("1 change"), "... it waits (%s)" % sp._pending_label.text)
	sp.close()
	check(sp.visible and sp._leave_row.visible, "Back with a change not applied asks first")
	await _snap("settings_apply_ask")
	for b in sp._leave_row.get_children():
		if b is Button and b.text == "Discard":
			b.pressed.emit()
	check(not sp.visible and Settings.get_v("view_rotation") == before_rot and not Settings.has_pending(), "Discard leaves everything as it was")
	main.show_settings(true)
	sp.show_tab("Gameplay")
	for o in sp.pages["Gameplay"].find_children("*", "OptionButton", true, false):
		if o.item_count == 3 and o.get_item_text(2) == "Free":
			rot_opt = o
	check(rot_opt.selected == int(before_rot), "the window shows the old choice again")
	rot_opt.select(2)
	rot_opt.item_selected.emit(2)
	await _snap("settings_apply_pending")
	sp.apply_btn.pressed.emit()
	check(Settings.get_v("view_rotation") == 2, "Apply puts Free rotation in effect")
	sp.close()
	check(not sp.visible, "Back closes straight away when everything is applied")
	main.show_settings(true)
	# a preset and a reset wait for Apply too
	sp.show_tab("Graphics")
	var fx0 = Settings.get_v("fx_quality")
	var pi_ := 0
	for i in Settings.QUALITY_PRESETS.size():
		if Settings.QUALITY_PRESETS[i].get("fx_quality", fx0) != fx0:
			pi_ = i
	var want_fx = Settings.QUALITY_PRESETS[pi_].get("fx_quality", fx0)
	Settings.stage_quality(pi_)
	check(Settings.get_v("fx_quality") == fx0 and Settings.peek("fx_quality") == want_fx and want_fx != fx0, "a graphics preset waits for Apply (%s now, %s after)" % [fx0, want_fx])
	sp.discard_changes()
	check(Settings.peek("fx_quality") == fx0, "... and is thrown away by Discard")
	Settings.reset_section(SettingsPanel.TAB_KEYS["Controls"])
	main.show_settings(false)

	# in a single-player game
	Net.single_player("Matt")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	check(g != null, "game started")
	# free rotation: holding the turn key turns the view smoothly, to angles between the quarters
	Settings.set_v("view_rotation", 2)
	var a0: float = g.view_angle
	Input.action_press("view_right")
	for i in 3:
		await frame(g)
	Input.action_release("view_right")
	var turned: float = fposmod(g.view_angle - a0, TAU)      # (turning right only ever adds)
	var off_quarter: float = absf(fmod(g.view_angle, PI / 2.0))
	check(turned > 0.005 and off_quarter > 0.01 and absf(off_quarter - PI / 2.0) > 0.01, "free rotation: holding the key turns the view smoothly (%.2f rad, now %.2f)" % [turned, g.view_angle])
	var held: float = g.view_angle
	for i in 10:
		await frame(g)
	check(absf(g.view_angle - held) < 0.0001, "and it stays where it was let go")
	Settings.set_v("view_rotation", 1)
	g.set_view_angle(0.0)
	g.view_target = 0.0
	check(absf(g.brightness.color.r - 1.2) < 0.001, "brightness applied in game")
	var t0: int = g.sim.tick
	var f0 := Engine.get_process_frames()
	await pause(g, 2.0)
	var fast: int = g.sim.tick - t0
	var frames := Engine.get_process_frames() - f0
	# (multi-core takes over one step a frame at most: on a machine drawing under 20 frames a second
	# 2x cannot be reached, so there it must have made a step in every frame, give or take the ends)
	check(fast >= 30 or (mc_on(g) and fast >= frames - 3), "game speed 2x runs ~20 ticks/s (%d in 2s, %d frames)" % [fast, frames])
	Settings.set_v("game_speed", 1.0)
	g.hud.toggle_menu()
	t0 = g.sim.tick
	await pause(g, 1.0)
	check(g.sim.tick == t0, "paused while menu open")
	await _snap("ingame_menu_sp")
	real(g)     # (multi-core: the real game is safe to touch again)
	g.hud.menu_panel.visible = false
	g.hud.settings_panel.visible = true
	g.hud.settings_panel.show_tab("Gameplay")
	await _snap("ingame_settings")
	real(g)     # (multi-core: the real game is safe to touch again)
	check(g.is_paused(), "paused while settings open")
	g.hud.settings_panel.close()
	check(g.hud.menu_panel.visible, "closing settings returns to the menu")
	g.hud.toggle_menu()
	g.paused = true
	t0 = g.sim.tick
	await pause(g, 0.6)
	check(g.sim.tick == t0, "pause key pauses")
	await _snap("ingame_paused")
	real(g)     # (multi-core: the real game is safe to touch again)
	g.paused = false
	# resign needs two clicks
	g.hud.toggle_menu()
	g.hud._on_resign()
	check(g.hud.menu_panel.visible and g.hud.resign_btn.text.begins_with("Click again"), "resign asks first")
	g.hud.toggle_menu()
	Settings.set_v("show_fps", true)
	await pause(g, 0.5)
	check(g.hud.fps_label.visible and g.hud.fps_label.text.ends_with("FPS"), "fps counter")
	Settings.set_v("show_fps", false)

	# attack alert: hurt one of my buildings while looking away
	Settings.set_v("brightness", 1.0)
	await pause(g, 3.0)
	var mine := -1
	for id in g.sim.order:
		var e: Dictionary = g.sim.ents[id]
		if e.owner == g.my_slot and e.k == "u":
			mine = id
			break
	g.cam.position = g.iso(g.sim.N, g.sim.N)
	g._last_alert_ms = -100000
	var hit: Dictionary = ent(g, mine)     # (written into the real game: g.sim may be the copy for drawing)
	hit["hp"] -= 1
	hit["hurt"] = real(g).tick      # a blow from someone (hunger doesn't sound the alarm)
	await pause(g, 0.4)
	var saw := false
	for m in g.messages:
		if str(m[0]).begins_with("You are under attack"):
			saw = true
	check(saw, "under-attack alert shows")
	check(g.last_alert_pos != null, "alert remembers where")

	# sounds in a real game: send villagers to work on screen
	var vills := []
	for id in g.sim.order:
		var e: Dictionary = g.sim.ents[id]
		if e.owner == g.my_slot and e.k == "u" and g.sim.udef(e).get("can_build", false):
			vills.append(id)
	var tree_id := -1
	var bestd := 1 << 30
	var v0: Dictionary = g.sim.ents[vills[0]]
	for id in g.sim.order:
		var r: Dictionary = g.sim.ents[id]
		if r.k == "r" and str(r.type) in ["tree", "wood", "palm"]:
			var d: int = absi(r.tx * 1000 - v0.x) + absi(r.ty * 1000 - v0.y)
			if d < bestd:
				bestd = d
				tree_id = id
	if tree_id < 0:
		for id in g.sim.order:
			if g.sim.ents[id].k == "r":
				tree_id = id
				break
	g.send({"t": "gather", "ids": vills, "tgt": tree_id})
	g.cam.position = g.unit_screen(v0)
	for i in 12:
		await pause(g, 1.0)
		g.cam.position = g.unit_screen(g.sim.ents[vills[0]])
	print("sound counts: ", Sfx.counts)
	g.hud.settings_panel.tab_buttons["Audio"].pressed.emit()
	check(Sfx.counts.get("ui_click", 0) > 0, "buttons click")
	check(Sfx.counts.get("alert", 0) > 0, "alert horn played")
	var work := 0
	for k in ["chop", "mine", "farm", "hammer"]:
		work += int(Sfx.counts.get(k, 0))
	check(work > 0, "work sounds play on screen")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	finish("settings_qa")
