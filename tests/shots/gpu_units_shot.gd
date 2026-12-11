extends Node
## Screenshot pair: the same frozen moment with "gpu_units" off, then on (units by buildings and trees).

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("multi_core", OS.get_environment("MC") == "1")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	var s = g.sim
	g.vision.reveal_all = true
	var me: int = g.my_slot
	var ids := []
	for id in s.ents:
		var e: Dictionary = s.ents[id]
		if e["k"] == "u" and e["owner"] == me:
			ids.append(id)
	var st: Vector2i = s.start_tiles[me]
	g.send({"t": "move", "ids": ids, "x": st.x + 6, "y": st.y - 4})
	g.cam.zoom = Vector2(2.5, 2.5)
	g.cam.position = g.iso(st.x + 3, st.y)
	await get_tree().create_timer(2.6).timeout
	Engine.time_scale = 0.0
	for i in 4:
		await get_tree().process_frame
	var out := OS.get_environment("OUT")
	for on in [false, true]:
		Settings.set_v("gpu_units", on)
		for i in 3:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out + "gu_%s.png" % str(on))
	print("tick ", g.sim.tick, " specials ", g._gu_special.size(), " bands ", g._gu_bands.size())
	Engine.time_scale = 1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
