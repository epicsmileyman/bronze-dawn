extends Node
## Screenshot: villagers walking (ground shadows and dust under their feet), effects on High.

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("fx_quality", 3)
	Settings.set_v("shadow_quality", 3)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	var s: Sim = g.sim
	g.vision.reveal_all = true
	var me: int = g.my_slot
	var ids := []
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == me:
			ids.append(id)
	var st: Vector2i = s.start_tiles[me]
	g.send({"t": "move", "ids": ids, "x": st.x + 14, "y": st.y + 3})
	g.cam.zoom = Vector2(3, 3)
	for i in 3:
		for w in 80:
			await get_tree().create_timer(0.1).timeout
			if s.ents[ids[0]].st == "move" and s.ents[ids[0]].pi < s.ents[ids[0]].path.size():
				break
		await get_tree().create_timer(0.4).timeout
		var e: Dictionary = s.ents[ids[0]]
		Settings.set_v("fx_quality", 3)
		g.cam.position = g.unit_screen(e)
		await get_tree().process_frame
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT") + "dust_%d.png" % i)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
