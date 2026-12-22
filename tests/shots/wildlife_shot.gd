extends "res://tests/kit.gd"
## The small life of the map types (scripts/game/wildlife.gd), without playing a game first: per map the places of
## env_film's "wild" and "shore", SECS of game each, a picture every EVERY frames, and what a frame's script cost.
##   MAPS=river,lakes OUT=<folder> [SECS=8] [EVERY=30] [TURN=<degrees>] [SEASON=winter] [ZOOM=1.5]
##   godot --fixed-fps 30 --path . res://tests/shots/wildlife_shot.tscn


func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.get_environment(k) != "" else d


func _ready() -> void:
	checks = false
	Settings.values["fx_quality"] = 3
	Settings.values["detail_level"] = 2
	var out := _env("OUT", "/tmp/wildlife")
	DirAccess.make_dir_recursive_absolute(out)
	for map in _env("MAPS", "river,desert,plains,lakes,mountains").split(","):
		if g == null:
			await start({"seed": 17, "map": map})
		else:
			Net.single_player("Matt")
			Net.set_setting("seed", 17)
			Net.set_setting("map", map)
			Net.start_game()
			await get_tree().process_frame
			g = main.game
			s = g.sim
		if _env("SEASON", "") != "":
			s.season_ticks = 50000
			s.season_shift = s.D["game"]["seasons"]["order"].find(_env("SEASON", ""))
		g.vision.reveal_all = true
		g.hud.visible = false
		g.zoom_level = float(_env("ZOOM", "1.5"))
		g._apply_zoom()
		g.set_view_angle(deg_to_rad(float(_env("TURN", "0"))))
		g.view_target = g.view_angle
		var film := preload("res://tests/shots/env_film.gd").new()
		for shore in [false, true]:
			var at: Vector2 = film._find(s, s.start_tiles[g.my_slot], shore)
			g.cam.position = g.iso(at.x, at.y)
			var most := 0
			var us: Array[int] = []
			var n := int(float(_env("SECS", "8")) * 30.0)
			for i in n:
				var was: int = g.perf_us.get("wildlife", 0)
				await get_tree().process_frame
				us.append(int(g.perf_us.get("wildlife", 0)) - was)
				most = maxi(most, g._wildlife.things.size())
				if i % int(_env("EVERY", "30")) == 0 and i > 0:
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_jpg("%s/%s_%s_%04d.jpg" % [out, map, "shore" if shore else "wild", i], 0.95)
			var kinds := {}
			for th in g._wildlife.things:
				kinds[th.k] = kinds.get(th.k, 0) + 1
			us.sort()               # (the middle one: on a busy machine the mean is the other programs')
			print("LIFE %s %s: at most %d things, %.3f ms a frame drawn (middle; nine in ten under %.3f), now %s" % [map, "shore" if shore else "wild", most, us[n / 2] / 1000.0, us[n * 9 / 10] / 1000.0, kinds])
		film.free()
	get_tree().quit()
