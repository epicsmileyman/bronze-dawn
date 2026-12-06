extends "res://tests/kit.gd"
## A full 360-degree turn round a lived-in town, one PNG per frame (OUT=<dir>, FRAMES=). Like env_shot: computer players build for a while, then the camera
## looks at one of their towns. MAP=<river|desert|plains|lakes> OUT=<png> TICKS=<n>
func _ready() -> void:
	checks = false
	var map := OS.get_environment("MAP")
	await start({"seed": 17, "map": map, "size": "small"}, 2)
	var ticks := int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 6000
	run(ticks)
	g.vision.reveal_all = true
	# the AI town with the most buildings
	var best := 1
	var most := -1
	for p in s.players:
		if p.slot == me:
			continue
		var nb: int = s.buildings_of(p.slot).size()
		if nb > most:
			most = nb
			best = p.slot
	var vc := {}
	for id in s.buildings_of(best):
		if s.ents[id].type == "town_center":
			vc = s.ents[id]
	var c: Vector2 = Vector2(vc.tx + 1.5, vc.ty + 2.5) if not vc.is_empty() else Vector2(s.start_tiles[best])
	if OS.get_environment("NEAR_WATER") == "1":
		# the town nearest a stretch of water, framed with it
		var pick := c
		var pickd := 1e9
		var pickw := c
		for p in s.players:
			if p.slot == me:
				continue
			for id in s.buildings_of(p.slot):
				if s.ents[id].type != "town_center":
					continue
				var tcc := Vector2(s.ents[id].tx + 1.5, s.ents[id].ty + 1.5)
				var w := _near_water(tcc)
				if tcc.distance_to(w) < pickd:
					pickd = tcc.distance_to(w)
					pick = tcc
					pickw = w
		c = pick.lerp(pickw, float(OS.get_environment("LERP")) if OS.get_environment("LERP") != "" else 0.8)
	g.selected = []
	Settings.set_v("view_rotation", 2)
	g.blend_angles = OS.get_environment("BLEND") == "1"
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
	print("SPIN %s: %s, %d buildings" % [map, s.players[best].get("civ", ""), most])
	finish("spin_shot")


func _near_water(c: Vector2) -> Vector2:
	var bestd := 1e9
	var wt := c
	for y in range(maxi(0, int(c.y) - 40), mini(s.N, int(c.y) + 40)):
		for x in range(maxi(0, int(c.x) - 40), mini(s.N, int(c.x) + 40)):
			if s.terrain[s.idx(x, y)] != 3:
				continue
			var wet := 0
			for dy in range(-6, 7, 2):
				for dx in range(-6, 7, 2):
					if s.inb(x + dx, y + dy) and s.terrain[s.idx(x + dx, y + dy)] == 3:
						wet += 1
			var dd := Vector2(x, y).distance_to(c)
			if wet >= 20 and dd < bestd:   # a river, not the town pond
				bestd = dd
				wt = Vector2(x, y)
	return wt
