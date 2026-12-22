extends Node
## The same places of one map type, for before-and-after pictures and films: open country, a shore, a town.
##   MAP=<river|desert|plains|lakes|mountains> OUT=<folder> [SECS=5: films as numbered JPEGs] [ZOOM=1.5]
##   godot --fixed-fps 30 --path . res://tests/shots/env_film.tscn
var g


func _ready() -> void:
	Settings.values["fx_quality"] = 3
	Settings.values["detail_level"] = 2
	Settings.values["multi_core"] = false
	Settings.values["hover_info"] = false
	Settings.values["edge_scroll"] = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	var map := OS.get_environment("MAP")
	seed(4711)
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("map", map)
	Net.set_setting("seed", "17")
	Net.start_game()
	await get_tree().create_timer(3.0).timeout
	g = main.game
	var s: Sim = g.sim
	g.ais.clear()
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	RenderingServer.render_loop_enabled = false
	Engine.time_scale = 8.0
	while s.tick < 3600:
		await get_tree().create_timer(4.0).timeout
	Engine.time_scale = 1.0
	RenderingServer.render_loop_enabled = true
	g.vision.reveal_all = true
	g.selected = []
	g.hud.visible = false
	print("ENV ", map, " seed ", s.settings.get("seed", "?"), " tick ", s.tick, " N ", s.N, " sum ", s.checksum())
	var home: Vector2i = s.start_tiles[g.my_slot]
	var spots := {"wild": _find(s, home, false), "shore": _find(s, home, true), "town": Vector2(home)}
	for nm in spots:
		await _look(map + "_" + nm, spots[nm])
	get_tree().quit()


## Open country: the 13 x 13 tiles with the most different things on them, away from any town; or the shore nearest home.
func _find(s: Sim, home: Vector2i, shore: bool) -> Vector2:
	var best := Vector2(home)
	var score := -1e9
	for cy in range(16, s.N - 16, 6):
		for cx in range(16, s.N - 16, 6):
			var d := Vector2(cx, cy).distance_to(Vector2(home))
			var far := 1e9
			for t in s.start_tiles:
				far = minf(far, Vector2(cx, cy).distance_to(Vector2(t)))
			if far < 22.0:
				continue
			var kinds := {}
			var water := 0
			for y in range(cy - 8, cy + 9, 2):
				for x in range(cx - 8, cx + 9, 2):
					var t: int = s.terrain[y * s.N + x]
					kinds[t] = kinds.get(t, 0) + 1
					water += 1 if t == 3 else 0
			var v := -d * 0.05
			if shore:
				v -= absf(water - 32) * 0.4
			else:
				v += kinds.size() * 2.0 - water * 0.6
			if v > score:
				score = v
				best = Vector2(cx, cy)
	return best


func _look(name: String, at: Vector2) -> void:
	var out := OS.get_environment("OUT")
	var secs := float(OS.get_environment("SECS")) if OS.get_environment("SECS") != "" else 0.0
	g.zoom_level = float(OS.get_environment("ZOOM")) if OS.get_environment("ZOOM") != "" else 1.5
	g._apply_zoom()
	g.cam.position = g.iso(at.x, at.y)
	for i in 45:
		await get_tree().process_frame
	DirAccess.make_dir_recursive_absolute(out + ("/" + name if secs > 0.0 else ""))
	for i in maxi(1, int(secs * 30.0)):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(("%s/%s/%04d.jpg" % [out, name, i]) if secs > 0.0 else "%s/%s.jpg" % [out, name], 0.93)
		await get_tree().process_frame
	print("shot ", name, " at ", at)
