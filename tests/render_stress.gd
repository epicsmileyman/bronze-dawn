extends Node
## Frame time with a huge late game: 8 players, ~2,400 units, ~500 buildings, while the game runs.
##   xvfb-run godot --path . res://tests/render_stress.tscn
var s: Sim


func free_spot(near: Vector2i, n: int) -> Vector2i:
	for r in range(2, 60):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return Vector2i(near.x + dx, near.y + dy)
	return Vector2i(-1, -1)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	# QUALITY=0/1/2: measure with the Low / Medium / High graphics preset
	if OS.get_environment("QUALITY") != "":
		Settings.set_quality(int(OS.get_environment("QUALITY")))
	# SHADOWS / POST / FX = 0..3: override one quality setting (to see what each costs)
	for k in [["SHADOWS", "shadow_quality"], ["POST", "post_quality"], ["FX", "fx_quality"], ["GROUND", "ground_style"], ["SCENERY", "scenery"]]:
		if OS.get_environment(k[0]) != "":
			Settings.values[k[1]] = int(OS.get_environment(k[0])) if k[0] != "SCENERY" else OS.get_environment(k[0]) == "1"
	Settings.values["fps_cap"] = 5          # unlimited: measure the real cost
	Settings.apply()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Perf")
	for i in 7:
		Net.add_ai()
	Net.set_setting("size", "huge")
	Net.set_setting("pop_limit", "1000")
	Net.start_game()
	await get_tree().create_timer(0.5).timeout
	var g = main.game
	s = g.sim
	for p in s.players:
		var st: Vector2i = s.start_tiles[p.slot]
		for r in s.resources():
			p.res[r] = 50000
		var kinds := ["house", "house", "house", "farm", "farm", "storehouse", "barracks", "archery_range", "house", "farm"]
		for k in 60:
			var bt: String = kinds[k % kinds.size()]
			var sp := free_spot(st, int(Mods.data.buildings[bt].get("size", 1)))
			if sp.x >= 0:
				s.spawn_building(p.slot, bt, sp.x, sp.y, true)
		for k in 200:
			var t := s.nearest_free(st + Vector2i(k % 15 - 7, k / 15 - 7), 20)
			var v := s.spawn_unit(p.slot, "villager", t.x, t.y)
			var res := s.nearest_resource(Vector2i(v.x, v.y), ["wood", "food", "clay", "metal", "wood"][k % 5], 40)
			if not res.is_empty():
				s.apply_cmd(p.peer, {"t": "gather", "ids": [v.id], "tgt": res.id})
		var army := []
		for k in 100:
			var t := s.nearest_free(st + Vector2i(k % 10 + 8, k / 10 + 8), 20)
			army.append(s.spawn_unit(p.slot, ["spearman", "archer", "axeman", "slinger"][k % 4], t.x, t.y).id)
		s.apply_cmd(p.peer, {"t": "move", "ids": army, "x": s.N / 2, "y": s.N / 2})
	s._update_pop()
	var units := s.active.filter(func(id): return s.ents[id].k == "u").size()
	print("units %d, buildings %d" % [units, s.active.size() - units])
	var st0: Vector2i = s.start_tiles[g.my_slot]
	g.cam.position = g.iso(st0.x, st0.y)
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(640, 300)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
	# select a big mixed group, so the panel is busy too
	g.selected = s.active.filter(func(id): return s.ents[id].k == "u" and s.ents[id].owner == g.my_slot).slice(0, 150)
	# PAUSED=1: the game stands still, so only drawing is measured (the simulation isn't in the numbers)
	if OS.get_environment("PAUSED") != "":
		g.paused = true
	for zoom in [2.0, 1.0, 0.6]:
		g.zoom_level = zoom
		g._apply_zoom()
		for i in 20:
			await get_tree().process_frame
		g.perf_us.clear()
		var frames := 90
		var t0 := Time.get_ticks_usec()
		var worst := 0
		for i in frames:
			var a := Time.get_ticks_usec()
			await get_tree().process_frame
			worst = maxi(worst, Time.get_ticks_usec() - a)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames
		var parts := []
		for k in g.perf_us:
			parts.append("%s %.1f" % [k, g.perf_us[k] / 1000.0 / frames])
		print("zoom %.1f: %.1f ms per frame avg, worst %.0f, draw calls %d | per frame: %s" % [zoom, ms, worst / 1000.0, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), ", ".join(parts)])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
