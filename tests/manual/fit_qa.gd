extends Node
## Every menu button fits on screen at common window sizes (auto UI scale).
## One screen size per run, full screen:  SIZE=1920x1080 xvfb-run -s "-screen 0 1920x1080x24" godot --path . res://tests/manual/fit_qa.tscn
## (tests/manual/fit_all.sh runs every size; SHOTS=1 saves pictures; UI=1.5 for a fixed UI scale instead of auto)

const SIZES := [Vector2i(1280, 720), Vector2i(1280, 800), Vector2i(1366, 768), Vector2i(1440, 900), Vector2i(1536, 864),
	Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(1920, 1032), Vector2i(2560, 1440),
	Vector2i(2560, 1600), Vector2i(2560, 1552), Vector2i(1024, 768), Vector2i(1280, 1024), Vector2i(1100, 720)]
var fails := 0


func check(where: String, sz: Vector2i) -> void:
	for i in 8:
		await get_tree().process_frame
	var vr := get_viewport().get_visible_rect()
	var bad := []
	for b in get_tree().root.find_children("*", "BaseButton", true, false):
		if not b.is_visible_in_tree():
			continue
		# inside a scroll box: only needs to be reachable, not on screen
		var p: Node = b.get_parent()
		var scrolled := false
		while p != null:
			if p is ScrollContainer and p.name != "MenuScroll":
				scrolled = true
				break
			p = p.get_parent()
		if scrolled:
			continue
		var r: Rect2 = b.get_global_rect()
		if r.size.x < 2 or r.size.y < 2:
			continue
		if not vr.grow(1).encloses(r):
			bad.append("%s '%s' %s" % [b.name, b.get("text") if b.get("text") != null else "", r])
	if bad.size() > 0:
		fails += 1
		print("FAIL %s at %s (scale %.2f, view %s): %d off screen, e.g. %s" % [where, sz, get_tree().root.content_scale_factor, vr.size, bad.size(), bad.slice(0, 3)])
	else:
		print("ok   %s at %s (scale %.2f, view %s)" % [where, sz, get_tree().root.content_scale_factor, vr.size])
	if OS.get_environment("SHOTS") != "":
		get_viewport().get_texture().get_image().save_png("/home/claude/art/fit_%s_%dx%d.png" % [where, sz.x, sz.y])


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.player_name = "Matt"
	Settings.set_v("window_mode", 0)
	if OS.get_environment("UI") != "":
		Settings.set_v("ui_auto", false)
		Settings.set_v("ui_scale", float(OS.get_environment("UI")))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	var want := OS.get_environment("SIZE").split("x")
	DisplayServer.window_set_position(Vector2i(0, 0))
	DisplayServer.window_set_size(Vector2i(int(want[0]), int(want[1])))
	await get_tree().create_timer(1.0).timeout
	Settings.apply_ui_scale()
	print("window ", DisplayServer.window_get_size(), " viewport ", get_tree().root.size)
	for sz in [DisplayServer.window_get_size()]:
		await check("home", sz)
		main.show_settings(true)
		await check("settings", sz)
		main.show_settings(false)
		Net.host("Matt")
		Net.add_ai()
		Net.add_ai()
		Net.add_ai()
		await check("lobby", sz)
		for i in 4:
			Net.add_ai()
		await check("lobby8", sz)
		Net.leave()
		await get_tree().create_timer(0.3).timeout
	print("fit_qa: %d failures" % fails)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails > 0 else 0)
