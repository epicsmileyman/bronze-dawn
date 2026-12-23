extends Node
## Every menu screen at the window's size (tests/shots/menus_all.sh runs several sizes). Also says which buttons
## stick out of the screen. OUT=<folder>, UI=1.5 for a fixed interface size, ONLY=home,lobby for some of them.
const Kit = preload("res://tests/kit.gd")

var main: Node


func _snap(name: String) -> void:
	var only := OS.get_environment("ONLY")
	if only != "" and not name.get_slice("_", 0) in only.split(","):
		return
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	var view := get_viewport().get_visible_rect()
	for b in get_tree().root.find_children("*", "BaseButton", true, false):
		var p: Node = b.get_parent()
		while p != null and not (p is ScrollContainer and p.name != "MenuScroll"):
			p = p.get_parent()
		if p == null and b.is_visible_in_tree() and not view.grow(1).encloses(b.get_global_rect()):
			print("OFF SCREEN in ", name, ": ", b.get("text"), " ", b.get_global_rect(), " view ", view.size)
	var img := get_viewport().get_texture().get_image()
	Kit.save_shot(img, "%s_%dx%d" % [name, img.get_width(), img.get_height()])


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.player_name = "Matt"
	if OS.get_environment("UI") != "":
		Settings.set_v("ui_auto", false)
		Settings.set_v("ui_scale", float(OS.get_environment("UI")))
	await get_tree().create_timer(0.5).timeout
	DisplayServer.window_set_position(Vector2i.ZERO)
	DisplayServer.window_set_size(DisplayServer.screen_get_size())      # (the settings' own window size is 1280x720)
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Settings.apply_ui_scale()
	print("view ", get_viewport().get_visible_rect().size, " scale ", get_tree().root.content_scale_factor)
	await _snap("home")
	Updater.latest = "9.9"
	Updater.state = Updater.AVAILABLE
	Updater.changed.emit()
	main._show_join(true)
	Net.join("nonsense", "Matt")
	await _snap("join")
	main._on_version_mismatch("1.45", "9.9", true, "the host")
	await _snap("version")
	main.version_notice.visible = false
	main.show_settings(true)
	for t in SettingsPanel.TABS:
		main.settings_panel.show_tab(t)
		await _snap("settings_" + t.to_lower())
	Settings.stage("vsync", not Settings.peek("vsync"))
	main.settings_panel.close()
	await _snap("settings_leave")
	main.settings_panel.discard_changes()
	main.show_settings(false)

	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("seed", 7)
	await _snap("lobby_single")
	Net.set_team(1, 1)
	Net.set_team(-1, 1)
	await _snap("lobby_teams")
	Net.leave()
	Net.host("Matt")
	for i in 7:
		Net.add_ai()
	Net.invite_code = "K7QM-3XPA-9TRD"
	Net.lan_code = "B2FF-0C1D-77AA"
	Net.vpn_code = "9XQ1-MM4T-30PD"
	main._refresh_lobby()
	await _snap("lobby_online")
	main.hidden_open = true
	Net.blocked = true
	Net.upnp_state = "Your internet provider doesn't let friends connect in to this PC."
	main._refresh_lobby()
	await _snap("lobby_blocked")
	Net.blocked = false
	Net.leave()

	Net.single_player("Matt")
	for i in 7:
		Net.add_ai()
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	g.hud.toggle_menu()
	await _snap("pause_menu")
	g.hud._menu_page(1)
	await _snap("pause_info")
	g.hud._menu_page(0)
	g.hud.leave_window.visible = true
	await _snap("pause_leave")
	g.hud.menu_panel.visible = false
	g.hud.settings_panel.visible = true
	await _snap("pause_settings")
	g.hud.settings_panel.visible = false
	g.paused = true
	await _snap("pause_message")
	var cover := CanvasLayer.new()
	cover.set_script(load("res://scripts/game/warm_up.gd"))
	g.add_child(cover)
	cover.setup(g)
	cover.set_process(false)
	await _snap("loading")
	cover.queue_free()
	main._show_benchmark("Bronze Dawn benchmark\n(an example)", "user://benchmarks/example.txt")
	await _snap("report")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
