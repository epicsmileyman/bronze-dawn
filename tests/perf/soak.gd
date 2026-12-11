extends Node
## Rendering soak: a 4-player game played by computers for MINUTES of real time at 4x speed, no
## screenshots, the camera roaming, menus and windows opened now and then. Catches crashes and
## memory that keeps growing.  MINUTES=10 xvfb-run godot --path . res://tests/perf/soak.tscn
func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var mins := float(OS.get_environment("MINUTES") if OS.get_environment("MINUTES") != "" else "10")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	for k in 3:
		Net.add_ai()
	Net.set_setting("disasters", "on")
	Net.set_setting("seasons", "1")
	Net.set_setting("map", OS.get_environment("MAP") if OS.get_environment("MAP") != "" else "river")
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	g.vision.reveal_all = true
	Engine.time_scale = 4.0
	var t0 := Time.get_ticks_msec()
	var k := 0
	var mem0 := Performance.get_monitor(Performance.MEMORY_STATIC)
	var frames0 := Engine.get_frames_drawn()
	while Time.get_ticks_msec() - t0 < mins * 60000.0:
		await get_tree().create_timer(5.0 * Engine.time_scale).timeout
		k += 1
		var s: Sim = g.sim
		var st: Vector2i = s.start_tiles[k % s.start_tiles.size()]
		g.cam.position = g.iso(st.x + (k % 5) * 3, st.y + (k % 3) * 3)
		g.zoom_level = [0.8, 1.5, 2.5, 3.5][k % 4]
		g._apply_zoom()
		match k % 6:
			1: g.hud.tree.open()
			2: g.hud.tree.visible = false
			3: g.hud.open_big_map()
			4: g.hud.close_big_map()
			5: g.selected = s.buildings_of(g.my_slot).slice(0, 1)
		var fps := (Engine.get_frames_drawn() - frames0) / 5.0
		frames0 = Engine.get_frames_drawn()
		print("t=%3ds tick=%6d ents=%5d fps=%5.1f mem=%6.1f MB tex=%6.1f MB objs=%d nodes=%d" % [(Time.get_ticks_msec() - t0) / 1000, s.tick, s.ents.size(), fps,
			Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
			Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	print("soak done, memory grew %.1f MB" % ((Performance.get_monitor(Performance.MEMORY_STATIC) - mem0) / 1048576.0))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
