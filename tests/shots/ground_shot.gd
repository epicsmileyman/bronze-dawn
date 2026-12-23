extends Node
## The ground and scenery of one map type at its start, quickly (no match played first): open country, a shore and
## round the peaks, in summer, then winter, autumn, turned 40 degrees and far out, each with the cached scenery (static_layer.gd) off and on.
##   MAP=<type> OUT=<folder> [QUICK=1: summer only] [ONLY=turned,winter] [SEED=17] godot --path . res://tests/shots/ground_shot.tscn
var g
var out := OS.get_environment("OUT")


func _ready() -> void:
	for kv in [["fx_quality", 0], ["detail_level", 2], ["multi_core", false], ["hover_info", false], ["edge_scroll", false]]:
		Settings.values[kv[0]] = kv[1]
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	var map := OS.get_environment("MAP")
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("map", map)
	Net.set_setting("seed", OS.get_environment("SEED") if OS.get_environment("SEED") != "" else "17")
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	g = main.game
	var s: Sim = g.sim
	var t0 := Time.get_ticks_usec()
	g._build_decor()
	var t1 := Time.get_ticks_usec()
	g.ground._find_near(s, s.N)
	print("ms: scenery picked %.1f, near water and peaks %.1f (N %d)" % [(t1 - t0) / 1000.0, (Time.get_ticks_usec() - t1) / 1000.0, s.N])
	g.paused = true
	g.vision.reveal_all = true
	g.selected = []
	g.hud.visible = false
	s.season_ticks = 100000
	s.tick = 150000              # (the middle of summer; a picture only: nothing is stepped from here)
	print("LOOK season ", s.season())
	DirAccess.make_dir_recursive_absolute(out)
	var film = load("res://tests/shots/env_film.gd").new()
	var home: Vector2i = s.start_tiles[g.my_slot]
	var spots := {"wild": film._find(s, home, false), "shore": film._find(s, home, true)}
	film.free()
	var best := 1e9
	for id in s.ents:
		var e: Dictionary = s.ents[id]
		if e.k == "r" and e.rtype == "mountain" and Vector2(e.tx, e.ty).distance_to(Vector2(s.N, s.N) * 0.5) < best:
			best = Vector2(e.tx, e.ty).distance_to(Vector2(s.N, s.N) * 0.5)
			spots["peaks"] = Vector2(e.tx, e.ty)
	for nm in spots:
		await _snap("%s_%s" % [map, nm], spots[nm], 1.5)
	if OS.get_environment("QUICK") != "1":
		await _snap(map + "_far", spots["wild"], 0.5)
		g.view_target = deg_to_rad(40.0)      # (or the game eases back to where it was)
		g.set_view_angle(deg_to_rad(40.0))
		await _snap(map + "_turned", spots["shore"], 1.5)
		await _snap(map + "_turnedwild", spots["wild"], 1.5)
		g.view_target = 0.0
		g.set_view_angle(0.0)
		for q in [["autumn", 250000], ["winter", 350000], ["spring", 50000]]:
			s.tick = q[1]
			print("LOOK season ", s.season())
			await _snap(map + "_" + q[0], spots["shore"], 1.5)
	get_tree().quit()


func _snap(nm: String, at: Vector2, zoom: float) -> void:
	var only := OS.get_environment("ONLY")           # ONLY=turned,winter: just these
	if only != "" and not Array(only.split(",")).has(nm.get_slice("_", 1)):
		return
	g.zoom_level = zoom
	g._apply_zoom()
	for on in ([true, false] if OS.get_environment("QUICK") != "1" else [true]):
		preload("res://scripts/game/static_layer.gd").plain = not on
		g.cam.position = g.iso(at.x, at.y)
		for i in 14:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s%s.png" % [out, nm, "" if on else "_off"])
	print("shot ", nm)
