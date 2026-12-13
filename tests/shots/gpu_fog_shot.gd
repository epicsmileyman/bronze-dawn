extends Node
## Screenshot pairs for buildings under the fog of war with "gpu_statics" off and on (gpu_units on in
## both): two enemy houses seen by a villager of ours and then left in the fog (the villager is removed),
## one more never seen; then one of the seen ones is destroyed while in the fog. Then the remaining seen
## house changes owner (a test-only change: the game has no building capture) and must show its new
## colour. <OUT>fogb_<seen|gone|owner>_<false|true>.png.

func _snap(g, out: String, tag: String) -> void:
	for on in [false, true]:
		Settings.set_v("gpu_statics", on)
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out + "fogb_%s_%s.png" % [tag, str(on)])
	print("%s: tick %d static bands %d plain %d special %d" % [tag, g.sim.tick, g._gs_bands.size(), g._gs_nplain, g._gs_nspecial])


func _steps(g, n: int) -> void:
	Engine.time_scale = 1.0
	var t1: int = g.sim.tick
	while g.sim.tick < t1 + n:
		await get_tree().process_frame
	Engine.time_scale = 0.0
	var same := 0
	var t0: int = g.sim.tick
	for i in 120:
		await get_tree().process_frame
		same = same + 1 if g.sim.tick == t0 else 0
		t0 = g.sim.tick
		if same >= 8:
			break


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("multi_core", OS.get_environment("MC") == "1")
	Settings.set_v("gpu_units", true)
	Settings.set_v("gpu_statics", true)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	g._gs_count = true
	var s = g.authority()
	var me: int = g.my_slot
	var other: int = 1 - me
	var st: Vector2i = s.start_tiles[me]
	var c: Vector2i = st + Vector2i(22, 2)
	for e in s.ents.values().duplicate():
		if s.ents.has(e["id"]) and e["k"] == "r" and absi(int(e["tx"]) - c.x) <= 14 and absi(int(e["ty"]) - c.y) <= 8:
			s.kill(e)
	var a: Dictionary = s.spawn_building(other, "house", c.x - 2, c.y - 3, true)
	var b: Dictionary = s.spawn_building(other, "house", c.x - 2, c.y + 3, true)
	var far: Dictionary = s.spawn_building(other, "house", c.x + 11, c.y, true)
	var seer: Dictionary = s.spawn_unit(me, "villager", c.x - 4, c.y + 1)
	g.cam.zoom = Vector2(1.0, 1.0)
	g.cam.position = g.iso(c.x + 2.5, c.y + 0.5)
	await _steps(g, 15)
	s = g.authority()
	print("seen: a ", g.vision.can_see(g.sim.ents[a["id"]]), " b ", g.vision.can_see(g.sim.ents[b["id"]]), " far ", g.vision.can_see(g.sim.ents[far["id"]]))
	s.kill(s.ents[seer["id"]])
	await _steps(g, 12)
	var out := OS.get_environment("OUT")
	await _snap(g, out, "seen")
	Settings.set_v("gpu_statics", true)
	for i in 4:
		await get_tree().process_frame
	s = g.authority()
	s.kill(s.ents[b["id"]])
	await _steps(g, 4)
	await _snap(g, out, "gone")
	Settings.set_v("gpu_statics", true)
	for i in 4:
		await get_tree().process_frame
	s = g.authority()
	s.ents[a["id"]]["owner"] = me
	await _steps(g, 4)
	await _snap(g, out, "owner")
	Engine.time_scale = 1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
