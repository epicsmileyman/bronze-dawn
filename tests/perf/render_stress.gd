extends Node
## Frame time with a huge late game: 8 players, ~2,400 units, ~500 buildings, while the game runs.
##   xvfb-run godot --path . res://tests/perf/render_stress.tscn
## CAP=1: everyone at the 1000 population cap (8,000 units: 600 villagers at work and 400 soldiers each,
## the armies meeting in the middle) with 880 buildings.
## FILL=<n>: instead of drawing, time the filling of the units' meshes in GDScript and in Rust.
## SIMTICKS=<n>: instead of drawing, time n steps of the simulation and print where the time goes.
var s: Sim


func free_spot(near: Vector2i, n: int) -> Vector2i:
	for r in range(2, 60):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return Vector2i(near.x + dx, near.y + dy)
	return Vector2i(-1, -1)


func _fill_bench(g, n: int) -> void:
	for i in 60:
		await get_tree().process_frame
	g.paused = true
	g._gu_prepare()
	var nat = g._n_draw
	print("native drawing part: %s, tick %d" % [nat != null, s.tick])
	var home: Vector2 = s.start_tiles[g.my_slot]
	for at in [["still", 0.0], ["turned", 0.6]]:
		for zoom in [1.0, 0.6]:
			g.zoom_level = zoom
			g._apply_zoom()
			g.set_view_angle(at[1])
			g.cam.position = g.iso(home.x, home.y)
			var vp: Vector2 = g.get_viewport_rect().size / g.cam.zoom
			var view := Rect2(g.cam.position - vp / 2 - Vector2(140, 140), vp + Vector2(280, 280))
			var area := view.grow(maxf(300.0, vp.x * 0.25))
			var ms := [[], [], [], []]        # the whole fill in GDScript, in Rust; its loop alone likewise
			for i in n:
				for k in 2:
					g._n_draw = nat if k == 1 else null
					var a := Time.get_ticks_usec()
					g._gu_build(area, view)
					ms[k].append((Time.get_ticks_usec() - a) / 1000.0)
					var job: Dictionary = g._gu_job_of(area, view)
					job.merge({"last": g._last_hp, "hit": g._hit_until})
					a = Time.get_ticks_usec()
					if k == 1:
						nat.gu_fill(job)
					else:
						g._gu_work(job)
					ms[2 + k].append((Time.get_ticks_usec() - a) / 1000.0)
			for m in ms:
				m.sort()
			print("%-6s zoom %.1f: %4d plain, %3d special | fill: GDScript %.2f ms, Rust %.2f ms | loop only: GDScript %.2f, Rust %.2f  (medians of %d)" % [
				at[0], zoom, g._gu_shadow_n, g._gu_special.size(), ms[0][n / 2], ms[1][n / 2], ms[2][n / 2], ms[3][n / 2], n])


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
		var cap := OS.get_environment("CAP") == "1"
		for k in (110 if cap else 60):
			var bt: String = kinds[k % kinds.size()]
			var sp := free_spot(st, int(Mods.data.buildings[bt].get("size", 1)))
			if sp.x >= 0:
				s.spawn_building(p.slot, bt, sp.x, sp.y, true)
		for k in (600 if cap else 200):
			var t := s.nearest_free(st + Vector2i(k % 25 - 12, k / 25 - 12), 30)
			var v := s.spawn_unit(p.slot, "villager", t.x, t.y)
			var res := s.nearest_resource(Vector2i(v.x, v.y), ["wood", "food", "clay", "metal", "wood"][k % 5], 40)
			if not res.is_empty():
				s.apply_cmd(p.peer, {"t": "gather", "ids": [v.id], "tgt": res.id})
		var army := []
		for k in (400 if cap else 100):
			var t := s.nearest_free(st + Vector2i(k % 20 + 8, k / 20 + 8), 30)
			army.append(s.spawn_unit(p.slot, ["spearman", "archer", "axeman", "slinger"][k % 4], t.x, t.y).id)
		s.apply_cmd(p.peer, {"t": "move", "ids": army, "x": s.N / 2, "y": s.N / 2})
	s._update_pop()
	var units := s.active.filter(func(id): return s.ents[id].k == "u").size()
	print("units %d, buildings %d" % [units, s.active.size() - units])
	if OS.get_environment("SIMTICKS") != "":
		var n := int(OS.get_environment("SIMTICKS"))
		g.set_process(false)
		s.profiling = OS.get_environment("NOPROF") == ""      # (NOPROF=1: the true time, without the profiler's own cost)
		if OS.get_environment("WINTER") == "1" and s.season_ticks > 0:
			var order_s: Array = s.D.game.seasons.get("order", [])
			s.tick = s.season_ticks * order_s.find("winter") + 5     # (the middle of things, but in winter)
			for p in s.players:
				p.res.wood = 100000
			print("season: ", s.season())
		var worst_t := 0
		var t00 := Time.get_ticks_usec()
		var marks := []
		for i in n:
			var a := Time.get_ticks_usec()
			s.step()
			var d := Time.get_ticks_usec() - a
			worst_t = maxi(worst_t, d)
			marks.append(d)
			if d > 250000:
				print("  slow step %d (tick %d): %.0f ms" % [i, s.tick, d / 1000.0])
		var total_ms := (Time.get_ticks_usec() - t00) / 1000.0
		marks.sort()
		var u2 := s.active.filter(func(id): return s.ents[id].k == "u").size()
		print("SIM %d ticks: %.1f ms per tick (median %.1f, 95th %.1f, worst %.1f), %d units left" % [n, total_ms / n, marks[n / 2] / 1000.0, marks[n * 95 / 100] / 1000.0, worst_t / 1000.0, u2])
		var keys: Array = s.prof.keys()
		keys.sort_custom(func(a, b): return s.prof[a][0] > s.prof[b][0])
		for key in keys:
			var v: Array = s.prof[key]
			print("  %-14s %7.0f ms (%4.1f%%)  calls %8d  avg %.1f us  slowest %.1f ms" % [key, v[0] / 1000.0, v[0] / 10.0 / total_ms, v[1], float(v[0]) / maxi(1, v[1]), v[2] / 1000.0])
		get_tree().quit()
		return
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
	if OS.get_environment("NOSLICE") == "1":
		g.slice_steps = false
	if OS.get_environment("UITIME") == "1":
		# how long each of the now-and-then jobs takes (each is a pause in the frame it lands on)
		for i in 5:
			await get_tree().process_frame
		var hud = g.hud
		var p: Dictionary = s.players[g.my_slot]
		var jobs := {
			"hud: idle count": func(): hud._update_idle(s),
			"hud: season": func(): hud._update_season(s),
			"hud: food": func(): hud._update_food(s, p),
			"hud: resource tips": func(): hud._update_res_tips(s, p),
			"hud: whole update": func(): hud._process_inner(0.07),
			"vision: update": func(): g.vision.update(0.5),
			"cursor": func(): g._update_cursor(),
			"positions snapshot": func(): g._tick_begin_snapshot() if g.has_method("_tick_begin_snapshot") else g._snapshot_positions(),
			"sim checksum": func(): s.checksum(),
		}
		for name in jobs:
			var best := 1 << 60
			for k in 6:
				var a := Time.get_ticks_usec()
				jobs[name].call()
				best = mini(best, Time.get_ticks_usec() - a)
			print("  %-22s %6.1f ms" % [name, best / 1000.0])
		get_tree().quit()
		return
	# FILL=<n>: how long filling the units' meshes takes (once a game step), n times in GDScript and n times in
	# Rust, taking turns, on the same moment of the game after a few steps of it
	if OS.get_environment("FILL") != "":
		await _fill_bench(g, int(OS.get_environment("FILL")))
		get_tree().quit()
		return
	# ZOOMS=2.0,1.0 / FRAMES=n: fewer zoom levels or frames (quicker runs on a slow box)
	var zooms := [2.0, 1.0, 0.6]
	if OS.get_environment("ZOOMS") != "":
		zooms = Array(OS.get_environment("ZOOMS").split(",")).map(func(z): return float(z))
	for zoom in zooms:
		g.zoom_level = zoom
		g._apply_zoom()
		for i in 20:
			await get_tree().process_frame
		g.perf_us.clear()
		var frames := int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 90
		var t0 := Time.get_ticks_usec()
		var worst := 0
		var sim_worst := 0
		var tick0: int = s.tick
		# TURN=1: the view turns all the time (as while Q / E are held in free rotation), a bit each frame
		var turn := OS.get_environment("TURN") == "1"
		# WORST=<n>: the n slowest frames, and what in them took over 2 ms
		var log := []
		# (LOG=<n>: where every frame went, by the engine's own signals, and the n slowest: scripts/bench/frame_log.gd)
		var flog = null
		if OS.get_environment("LOG") != "":
			flog = load("res://scripts/bench/frame_log.gd").new()
			flog.start(g)
		for i in frames:
			var a := Time.get_ticks_usec()
			var before: Dictionary = g.perf_us.duplicate()
			if turn:
				g.view_target = fposmod(g.view_angle + 0.02, TAU)
				g.set_view_angle(g.view_target)
			await get_tree().process_frame
			worst = maxi(worst, Time.get_ticks_usec() - a)
			sim_worst = maxi(sim_worst, int(g._slice_last))
			if OS.get_environment("WORST") != "":
				var big := []
				for k in g.perf_us:
					var d: int = g.perf_us[k] - before.get(k, 0)
					if d > 2000:
						big.append("%s %.1f" % [k, d / 1000.0])
				log.append([Time.get_ticks_usec() - a, i, ", ".join(big)])
		if flog != null:
			for l in flog.report(int(OS.get_environment("LOG"))):
				print("   log: ", l)
			flog.stop()
		print("   game steps: %d in %d frames; a whole step costs %.0f ms; the most step work in one frame %.0f ms" % [s.tick - tick0, frames, g._step_cost / 1000.0, sim_worst / 1000.0])
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames
		log.sort_custom(func(x, y): return x[0] > y[0])
		for l in log.slice(0, int(OS.get_environment("WORST"))):
			print("   frame %d: %.0f ms | %s" % [l[1], l[0] / 1000.0, l[2]])
		if not log.is_empty():
			print("   99th percentile %.0f ms, median %.0f ms" % [log[log.size() / 100][0] / 1000.0, log[log.size() / 2][0] / 1000.0])
		var parts := []
		for k in g.perf_us:
			parts.append("%s %.1f" % [k, g.perf_us[k] / 1000.0 / frames])
		print("zoom %.1f%s: %.1f ms per frame avg, worst %.0f, draw calls %d | per frame: %s" % [zoom, " turning" if turn else "", ms, worst / 1000.0, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), ", ".join(parts)])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
