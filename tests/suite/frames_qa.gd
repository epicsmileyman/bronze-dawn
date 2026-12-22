extends "res://tests/kit.gd"
## No frame does everything at once: with the game stepped on a second core, the frame a step is taken over in holds
## none of the jobs that can wait (the fog, the small map, the top bar, sounds, the still meshes, the bars'
## lists, filling the units' meshes), and no frame holds two of them. Told by WHICH jobs ran in each frame (the game's
## own timers name them), not by how long they took, so a busy computer doesn't fail it: a job that had
## waited too long and went ahead (game_base.gd may_run) is let through, and there must be few of those.
## (Nothing is drawn here, so that there are many frames to a step, as on a player's PC.)

## What must not run in a frame that takes a step over.
const NOT_LANDING := ["overlay:lists", "gs:check", "gs:build", "gpu:job", "minimap", "hud", "tick:sounds and alerts"]


func _ready() -> void:
	OS.set_environment("MC", "1")
	Settings.values["multi_core"] = true
	Settings.values["view_threads"] = false
	for k in ["gpu_units", "gpu_statics", "gpu_static"]:
		Settings.values[k] = true
	await start({"seed": 11, "size": "medium"}, 3)
	for p in s.players:
		var c: Vector2i = s.start_tiles[p.slot]
		for r in s.resources():
			p.res[r] = 50000
		for q in 120:
			var t := s.nearest_free(c + Vector2i(q % 12 - 6, q / 12 - 5), 30)
			var v := s.spawn_unit(p.slot, "villager" if q % 3 else "spearman", t.x, t.y)
			var res := s.nearest_resource(Vector2i(v.x, v.y), ["wood", "food", "clay", "metal"][q % 4], 60)
			if not res.is_empty():
				s.apply_cmd(p.peer, {"t": "gather", "ids": [v.id], "tgt": res.id})
	s._update_pop()
	var st: Vector2i = s.start_tiles[me]
	g.cam.position = g.iso(st.x, st.y)
	g._clamp_camera()
	await get_tree().create_timer(2.0).timeout
	RenderingServer.render_loop_enabled = false
	Engine.max_fps = 0
	OS.low_processor_usage_mode_sleep_usec = 1000
	await _frames(30)
	check(g.back != null, "the game steps on a second core")
	var landed := 0
	var shared := 0
	var late := {}
	var before: Dictionary = g.perf_us.duplicate()
	var jobs0: Dictionary = g.heavy_n.duplicate()
	var leads0: Array = g.gu_leads.duplicate()
	var n := 0
	var tick0: int = g.sim.tick
	var until := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < until:
		var forced: int = g.heavy_n["forced"]
		var jobs: int = g.heavy_n["jobs"]
		await get_tree().process_frame
		n += 1
		var ran := {}
		for k in g.perf_us:
			if g.perf_us[k] != before.get(k, 0):
				ran[k] = true
		before = g.perf_us.duplicate()
		var step: bool = ran.has("tick:taking over the step")
		landed += 1 if step else 0
		if g.heavy_n["forced"] != forced:
			continue                 # (one that had waited its 0.1 s: a busy computer)
		if g.heavy_n["jobs"] - jobs > 1:
			shared += 1
		if step:
			for k in NOT_LANDING:
				# (tick:sounds and alerts: the step's own part of it runs with the step, the units' sounds later)
				if ran.has(k) and not (k == "tick:sounds and alerts" and g._screen_due):
					late[k] = late.get(k, 0) + 1
	RenderingServer.render_loop_enabled = true
	var jobs_n: int = g.heavy_n["jobs"] - jobs0["jobs"]
	var forced_n: int = g.heavy_n["forced"] - jobs0["forced"]
	print("%d frames, %d of them took a step over (%d steps), %d jobs, %d of them after waiting too long; batches made ahead %d, filled again %d" % [
		n, landed, g.sim.tick - tick0, jobs_n, forced_n, g.gu_leads[0] - leads0[0], g.gu_leads[1] - leads0[1]])
	check(landed > 40, "the game went on: %d steps" % landed)
	check(jobs_n > 60, "the jobs were done: %d" % jobs_n)
	check(shared == 0, "no frame held two of the jobs that can wait (%d did)" % shared)
	if n > landed * 8:                # (many frames to a step, as on a player's PC: no excuses)
		check(late.is_empty(), "nothing that can wait ran in a frame that took a step over: %s" % str(late))
		check(forced_n * 20 <= jobs_n, "hardly any job had to wait too long (%d of %d)" % [forced_n, jobs_n])
		if g._n_draw != null:
			check(g.gu_leads[0] - leads0[0] > landed * 0.8, "the units' batches were made ahead of the step (%d of %d)" % [g.gu_leads[0] - leads0[0], landed])
	else:
		print("(only %d frames to %d steps on this computer now: the order of things was not judged)" % [n, landed])
	finish("frames_qa")


func _frames(k: int) -> void:
	for i in k:
		await get_tree().process_frame
