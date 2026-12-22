extends Node
## Screenshots of the Controls settings tab, scrolled top to bottom. OUT=<folder>.
const Kit = preload("res://tests/kit.gd")

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.player_name = "Matt"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.5).timeout
	main.show_settings(true)
	main.settings_panel.show_tab("Controls")
	await get_tree().create_timer(0.5).timeout
	var sc: ScrollContainer = null
	for s in main.settings_panel.find_children("*", "ScrollContainer", true, false):
		if s.is_visible_in_tree():
			sc = s
	var k := 0
	var last := -1
	while k < 8:
		for i in 6:
			await get_tree().process_frame
		Kit.save_shot(get_viewport().get_texture().get_image(), "controls_%d" % k)
		k += 1
		if sc == null or sc.scroll_vertical == last:
			break
		last = sc.scroll_vertical
		sc.scroll_vertical += int(sc.size.y) - 40
		await get_tree().process_frame
		if sc.scroll_vertical == last:
			break
	print("shots ", k)
	get_tree().quit()
