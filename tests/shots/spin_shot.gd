extends "res://tests/shots/env_shot.gd"
## A full 360-degree turn round a lived-in town (env_shot's: MAP=, TICKS=, NEAR_WATER=1, LERP=, ZOOM=), one PNG per
## frame: OUT=<dir> FRAMES=<n>. PERF=1: the frames timed instead. BLEND=0: no blending between the building angles.
func _ready() -> void:
	checks = false
	var c: Vector2 = await _town()
	g.selected = []
	Settings.set_v("view_rotation", 2)
	g.blend_angles = OS.get_environment("BLEND") != "0"
	g.zoom_level = float(OS.get_environment("ZOOM")) if OS.get_environment("ZOOM") != "" else 1.6
	g._apply_zoom()
	if OS.get_environment("PERF") == "1":
		# turn a full circle in 4 seconds of frames, timing every frame
		var times := []
		var t0 := Time.get_ticks_usec()
		for f in 240:
			g.set_view_angle(TAU * f / 240.0)
			g.view_target = g.view_angle
			g.cam.position = g.iso(c.x, c.y)
			await get_tree().process_frame
			var t1 := Time.get_ticks_usec()
			times.append((t1 - t0) / 1000.0)
			t0 = t1
		times.sort()
		print("PERF frame ms: median %.1f, 95%% %.1f, worst %.1f" % [times[120], times[228], times[239]])
		finish("spin_shot")
		return
	var out := OS.get_environment("OUT")
	var frames := int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 144
	for f in frames:
		var ang := TAU * f / frames
		g.set_view_angle(ang)
		g.view_target = g.view_angle
		g.cam.position = g.iso(c.x, c.y)
		for i in (20 if f == 0 else 2):
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s/f_%03d.png" % [out, f])
	print("SPIN %s: %s, %d buildings" % [OS.get_environment("MAP"), s.players[best].get("civ", ""), most])
	finish("spin_shot")
