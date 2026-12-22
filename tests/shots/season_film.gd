extends Node
## Films the town in each season, and each season's disaster, as numbered JPEGs (the clock is jumped ahead).
##   OUT=<folder> [STILL=1: one picture of each] godot --fixed-fps 30 --path . res://tests/shots/season_film.tscn
const SECS := 7.0
const DIS_SECS := 5.0
var g


func _film(name: String, secs: float) -> void:
	var out := OS.get_environment("OUT")
	var still := OS.get_environment("STILL") != ""
	DirAccess.make_dir_recursive_absolute(out + "/" + name)
	for i in (40 if still else int(secs * 30)):
		await RenderingServer.frame_post_draw
		if not still or i == 39:
			get_viewport().get_texture().get_image().save_jpg("%s/%s/%04d.jpg" % [out, name, i], 0.93)
		await get_tree().process_frame
	print("filmed ", name)


func _wait(secs: float, speed := 1.0) -> void:
	RenderingServer.render_loop_enabled = false
	Engine.time_scale = speed
	await get_tree().create_timer(secs).timeout
	Engine.time_scale = 1.0
	RenderingServer.render_loop_enabled = true


func _ready() -> void:
	Settings.values["fx_quality"] = 3
	Settings.values["detail_level"] = 2
	Settings.values["multi_core"] = false
	Settings.values["hover_info"] = false
	Settings.values["edge_scroll"] = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("disasters", "on")
	Net.start_game()
	await get_tree().create_timer(3.0).timeout
	g = main.game
	var s: Sim = g.sim
	g.ais.clear()
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	while s.tick < 5000:
		await _wait(20.0, 8.0)
	print("town at tick ", s.tick)
	g.vision.reveal_all = true
	g._go_capital()
	g.selected = []
	var home: Vector2 = g.cam.position
	g.hud.visible = false
	Input.warp_mouse(Vector2(640, 300))
	var names := ["spring", "summer", "autumn", "winter"]
	for k in 4:
		var sn: String = names[k]
		s.disaster = {}
		s.season_ticks = maxi(1, int(s.tick / (k + 0.5))) if k > 0 else s.tick + 50000
		for p in s.players:
			s.recompute(p.slot)
		s.call("_update_cold")
		g._apply_brightness()
		g.cam.position = home
		g.zoom_level = 1.6
		g._apply_zoom()
		await _wait(2.5)
		print(sn, " is ", s.season(), ", into ", s.tick % s.season_ticks, " left ", s.season_left())
		await _film("%d_%s" % [k * 2, sn], SECS)
		s.force_disaster(sn)
		while not s.disaster.get("active", false):
			await get_tree().process_frame
		g.hud._disaster_show_me()
		if sn == "summer" or sn == "autumn":
			await _wait(22.0, 4.0)
			g.hud._disaster_show_me()
		else:
			await _wait(4.0)
		if sn == "autumn":
			g.cam.position = g.iso(float(s.disaster.x) / Sim.M, float(s.disaster.y) / Sim.M)
		g.selected = []
		g.zoom_level = 1.4
		g._apply_zoom()
		g.hud.disaster_box.visible = false
		await _film("%d_%s" % [k * 2 + 1, s.disaster.id], DIS_SECS)
		s.flood_mask = PackedByteArray()
	get_tree().quit()
