extends "res://tests/kit.gd"
## How soon something new that stands still (an animal, a tree, a building) is on screen after the step that brought
## it, with the view straight and turned, at many and at few frames a second: within SOON_MS, or SOON_FRAMES where
## frames are longer. The cached meshes are made again a few frames after a step (game_static.gd _gs_update, one heavy
## job a frame), which must never add up to something a player sees.
## (Nothing is drawn here, so that there are as many frames a second as asked for.)
const SOON_MS := 80.0
const SOON_FRAMES := 3


func _ready() -> void:
	checks = false                # (it puts things on the map by hand)
	await start({"seed": 77, "map": "plains", "size": "small"}, 1)
	for k in ["gpu_units", "gpu_statics"]:
		Settings.values[k] = true
	g.ais.clear()
	g.vision.reveal_all = true
	Settings.set_v("view_rotation", 2)
	var st := start_tile()
	g.cam.position = g.iso(st.x, st.y)
	g._clamp_camera()
	RenderingServer.render_loop_enabled = false
	OS.low_processor_usage_mode_sleep_usec = 1000
	for deg in [0, 90, 225]:
		g.set_view_angle(deg_to_rad(deg))
		g.view_target = g.view_angle
		for fps in [0, 60, 40, 25, 15]:
			Engine.max_fps = fps
			await get_tree().create_timer(1.0).timeout      # (the turn is over, _frame_base has settled)
			await _look(deg, fps)
	Engine.max_fps = 0
	RenderingServer.render_loop_enabled = true
	finish("still_qa")


func _look(deg: int, fps: int) -> void:
	var worst := {}
	s = real(g)
	var spot := Vector2i(-1, -1)            # (an empty stretch near my start)
	var from := start_tile()
	for dy in range(-10, 10):
		for dx in range(-10, 10):
			if spot.x < 0 and s.area_free(from.x + dx, from.y + dy, 7):
				spot = from + Vector2i(dx, dy)
	check(spot.x >= 0, "room for a house")
	var late := []
	for round_ in 5:
		for kind in ["deer", "cedar", "house"]:
			var quiet := 0                # (nothing left to make again from the last one)
			while (quiet < 3 or g._gs_redo or not g._gs_pending.is_empty()) and quiet < 200:
				await get_tree().process_frame
				quiet += 1
			s = real(g)
			var at := spot + Vector2i(round_, 0)
			var e: Dictionary = s.spawn_building(me, "house", at.x, at.y, true) if kind == "house" else s.spawn_resource(kind, at.x, at.y)
			var ck := Vector2i(int(e.tx) / Sim.CELL, int(e.ty) / Sim.CELL)
			var old = g._gs_cell.get(ck)
			# (counted from the step that brings it to the screen's copy of the game)
			var tick: int = g.sim.tick
			while g.sim.tick == tick or not g.sim.ents.has(e.id):
				await get_tree().process_frame
			var t0 := Time.get_ticks_usec()
			var n := 0
			# (multi-core: the first drawing afresh may still be for the last thing's going: until this one is in it)
			while (is_same(g._gs_cell.get(ck), old) or (kind == "deer" and not e.id in g._gs_special)) and n < 200:
				await get_tree().process_frame
				n += 1
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			if ms > worst.get(kind, [0, 0.0])[1]:
				worst[kind] = [n, ms]
			if old == null:
				check(false, "%s: its bucket was drawn before" % kind)
			if ms > SOON_MS and n > SOON_FRAMES:
				late.append("%s: %d frames, %.0f ms" % [kind, n, ms])
			if kind == "deer":
				check(e.id in g._gs_special, "%d deg: the deer is among what is drawn" % deg)
			s = real(g)
			s.kill(e)
	print("%d deg, %s fps (frame %.1f ms): worst %s" % [deg, fps if fps > 0 else "all the", g._frame_base * 1000.0,
		", ".join(worst.keys().map(func(k): return "%s %d frames %.0f ms" % [k, worst[k][0], worst[k][1]]))])
	check(late.is_empty(), "%d deg, %d fps: new still things are on screen soon (%s)" % [deg, fps, late])
