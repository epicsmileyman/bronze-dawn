extends Node
## Screenshots: villagers walking with effects on High, "gpu_units" off then on at the same moment
## (the dust under their feet: the puffs are driven by the clock, so they are a little further on in the
## second picture). OUT=<prefix> for the PNGs.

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
	for w in 80:
		await get_tree().create_timer(0.1).timeout
		if s.ents[ids[0]].st == "move" and s.ents[ids[0]].pi < s.ents[ids[0]].path.size():
			break
	await get_tree().create_timer(0.4).timeout
	g.cam.position = g.unit_screen(s.ents[ids[0]])
	Engine.time_scale = 0.0
	for i in 10:
		await get_tree().process_frame
	for on in [false, true]:
		Settings.set_v("gpu_units", on)
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT") + "gdust_%s.png" % str(on))
	print("dust instances ", g._gu_dust_n, " plain shadows ", g._gu_shadow_n)
	Engine.time_scale = 1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
