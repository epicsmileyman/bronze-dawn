extends Node
## Screenshots of the landscape (the whole map revealed) on several map types and zooms.
##   MAPS=river,lakes,desert,plains  OUT=<folder>
const Kit = preload("res://tests/kit.gd")

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	var maps := (OS.get_environment("MAPS") if OS.get_environment("MAPS") != "" else "river,lakes,desert,plains").split(",")
	for mp in maps:
		Net.single_player("Matt")
		Net.add_ai()
		Net.set_setting("map", mp)
		Net.start_game()
		await get_tree().create_timer(1.2).timeout
		var g = main.game
		var s: Sim = g.sim
		g.vision.reveal_all = true
		g.paused = true
		var mm := InputEventMouseMotion.new()
		mm.position = Vector2(1270, 300)
		Input.warp_mouse(mm.position)
		Input.parse_input_event(mm)
		var st: Vector2i = s.start_tiles[g.my_slot]
		var spots := [[st + Vector2i(10, -8), 1.0], [st + Vector2i(-14, 12), 1.6], [Vector2i(s.N / 2, s.N / 2), 0.6]]
		var k := 0
		for sp in spots:
			g.zoom_level = sp[1]
			g._apply_zoom()
			g.cam.position = g.iso(sp[0].x, sp[0].y)
			for i in 30:
				await get_tree().process_frame
			Kit.save_shot(get_viewport().get_texture().get_image(), "world_%s_%d" % [mp, k])
			k += 1
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
