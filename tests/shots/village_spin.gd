extends "res://tests/kit.gd"
## A big lived-in town for a computer player (about 100 buildings, 200 people, everyone busy), then a
## full 360-degree turn round it, one PNG per frame. OUT=<dir> FRAMES= ZOOM= CIV= WARM=<ticks first>
## BIG=1: about 200 buildings and 1,000 people. PERF=1: time frames standing still and while turning.
## FORT=1: a brick inner wall round the middle and a palisade round the town, gates in both, and
## bridges (some gated) over the water in town.
func _ready() -> void:
	checks = false
	var big := OS.get_environment("BIG") == "1"
	await start({"seed": 31, "map": "plains", "size": "huge" if big else "large", "pop_limit": "1000" if big else "500", "seasons": "off"}, 1)
	var ai := 1 if me == 0 else 0
	var p: Dictionary = s.players[ai]
	p.civ = OS.get_environment("CIV") if OS.get_environment("CIV") != "" else "babylonians"
	p.founded = true
	for r in p.res:
		p.res[r] = 3000
	var c: Vector2i = s.start_tiles[ai]
	# clear the land: everything that isn't the AI's own within 26 tiles
	for id in s.order.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty() or not e.has("tx"):
			continue
		var rr := 36 if big else 26
		if absi(int(e.tx) - c.x) < rr and absi(int(e.ty) - c.y) < rr and (e.k == "r" or e.k == "b"):
			s.kill(e)
	var plan := ["town_center", "palace", "temple", "temple", "market", "barracks", "barracks", "barracks",
		"archery_range", "archery_range", "smithy", "smithy", "kiln", "kiln", "kiln"]
	for i in 6:
		plan.append("storehouse")
	for i in 6:
		plan.append("watchtower")
	for i in (125 if big else 52):
		plan.append("house")
	for i in (40 if big else 16):
		plan.append("farm")
	if big:
		for t in ["barracks", "barracks", "archery_range", "archery_range", "smithy", "kiln", "storehouse", "storehouse",
				"storehouse", "storehouse", "watchtower", "watchtower", "watchtower", "watchtower", "temple", "market"]:
			plan.append(t)
	var fort := OS.get_environment("FORT") == "1"
	var walls := 0
	if fort:
		# walls first (the buildings then fit round them), the gates go into them afterwards
		for ring in [[9, "brick_wall"], [20, "palisade"]]:
			var r: int = ring[0]
			for k2 in range(-r, r + 1):
				for t in [Vector2i(c.x + k2, c.y - r), Vector2i(c.x + k2, c.y + r), Vector2i(c.x - r, c.y + k2), Vector2i(c.x + r, c.y + k2)]:
					if s.inb(t.x, t.y) and s.area_free(t.x, t.y, 1) and _land(t.x, t.y, 1):
						s.spawn_building(ai, ring[1], t.x, t.y, true)
						walls += 1
	var made := 0
	var spots := []
	var reach := 32 if big else 22
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			spots.append(Vector2i(dx, dy))
	spots.sort_custom(func(a, b): return a.length_squared() < b.length_squared())
	for t in plan:
		var n: int = int(Mods.data.buildings[t].get("size", 1))
		var margin := 0 if t == "farm" else 1
		for o in spots:
			var x: int = c.x + o.x - n / 2
			var y: int = c.y + o.y - n / 2
			if t == "farm" and o.length() < (21 if big else 14):
				continue          # fields round the outside
			if fort and t != "farm" and t != "house" and t != "storehouse" and maxi(absi(o.x), absi(o.y)) + n > 9 and made < 12:
				continue          # (the big buildings inside the inner wall)
			if s.area_free(x - margin, y - margin, n + 2 * margin) and _land(x - margin, y - margin, n + 2 * margin):
				var b := s.spawn_building(ai, t, x, y, true)
				if not b.is_empty():
					made += 1
					break
	var gates := 0
	var bridges := 0
	if fort:
		for ring in [[9, "brick_gate"], [20, "wood_gate"]]:
			var r: int = ring[0]
			var sides := [[Vector2i(c.x, c.y - r), 0], [Vector2i(c.x, c.y + r), 0], [Vector2i(c.x - r, c.y), 1], [Vector2i(c.x + r, c.y), 1]]
			if r == 20:
				for k3 in [-12, 12]:
					sides.append([Vector2i(c.x + k3, c.y - r), 0])
					sides.append([Vector2i(c.x + k3, c.y + r), 0])
					sides.append([Vector2i(c.x - r, c.y + k3), 1])
					sides.append([Vector2i(c.x + r, c.y + k3), 1])
			for sd in sides:
				var gt: Array = s.gate_tiles(ai, ring[1], sd[0].x, sd[0].y, sd[1])
				if gt.size() == 2:
					s._spawn_gate(ai, ring[1], gt, true)
					gates += 1
		# bridges over every short stretch of water in town (every other one gated)
		for axis in 2:
			for a in range(-24, 25):
				var b := -24
				while b <= 24:
					var t0: Vector2i = c + (Vector2i(b, a) if axis == 0 else Vector2i(a, b))
					var dstep := Vector2i(1, 0) if axis == 0 else Vector2i(0, 1)
					if s.inb(t0.x, t0.y) and s.terrain[s.idx(t0.x, t0.y)] != 3 and s.inb(t0.x + dstep.x, t0.y + dstep.y) \
							and s.terrain[s.idx(t0.x + dstep.x, t0.y + dstep.y)] == 3:
						var run := []
						var t1: Vector2i = t0 + dstep
						while s.inb(t1.x, t1.y) and s.terrain[s.idx(t1.x, t1.y)] == 3 and run.size() < 7:
							run.append(t1)
							t1 += dstep
						var clear := run.size() >= 1 and run.size() <= 6 and s.inb(t1.x, t1.y) and s.terrain[s.idx(t1.x, t1.y)] != 3
						for t2 in run:
							if s.occ[s.idx(t2.x, t2.y)] != 0:
								clear = false
						if clear and absi(a) % 3 == 1:
							var kind := "gate_bridge" if bridges % 2 == 1 else "bridge"
							for t2 in run:
								var br := s.spawn_building(ai, kind, t2.x, t2.y, true)
								if not br.is_empty():
									br.rot = axis
							bridges += 1
						b += maxi(1, run.size())
					b += 1
		print("FORT: %d wall pieces, %d gates, %d bridges" % [walls, gates, bridges])
	s.recompute(ai)
	# 200 people: villagers and a garrison of every kind of soldier
	var kinds := []
	for i in (880 if big else 150):
		kinds.append("villager")
	for u in ["spearman", "axeman", "archer", "slinger"]:
		for i in (30 if big else 12):
			kinds.append(u)
	kinds.append("leader")
	var people := 0
	var k := 0
	for o in spots:
		if k >= kinds.size():
			break
		var t2: Vector2i = c + o
		if o.length() > 4 and s.inb(t2.x, t2.y) and s.walkable(t2) and s.occ[s.idx(t2.x, t2.y)] == 0 and (big or (o.x + o.y) % 2 == 0):
			if not Mods.data.units.has(kinds[k]):
				k += 1
				continue
			var u := s.spawn_unit(ai, kinds[k], t2.x, t2.y)
			if not u.is_empty():
				people += 1
			k += 1
	var nb := s.buildings_of(ai).size()
	print("VILLAGE: %d buildings, %d people, civ %s" % [nb, people, p.civ])
	check(nb >= (180 if big else 90), "about %d buildings (%d)" % [200 if big else 100, nb])
	check(people >= (900 if big else 190), "about %d people (%d)" % [1000 if big else 200, people])
	g.vision.reveal_all = true
	Settings.set_v("view_rotation", 2)
	# let the computer player put everyone to work
	run(int(OS.get_environment("WARM")) if OS.get_environment("WARM") != "" else 900)
	g.selected = []
	g.zoom_level = float(OS.get_environment("ZOOM")) if OS.get_environment("ZOOM") != "" else 0.8
	g._apply_zoom()
	if OS.get_environment("PERF") == "1":
		g.cam.position = g.iso(c.x + 0.5, c.y + 0.5)
		# (turning the way the game does: easing toward a target, as with Q / E or dragging)
		for phase in ["still", "panning", "turned", "turning", "turning, no blending"]:
			g.blend_angles = phase != "turning, no blending"
			if phase == "turned":
				g.set_view_angle(0.4)
				g.view_target = g.view_angle
				g.cam.position = g.iso(c.x + 0.5, c.y + 0.5)
			var times := []
			g.perf_us.clear()
			var t0 := Time.get_ticks_usec()
			for f in 120:
				if phase == "panning":
					g.cam.position = g.iso(c.x + 0.5 + f * 0.05, c.y + 0.5)
				if phase.begins_with("turning"):
					g.view_target = g.view_angle + 0.3
				await get_tree().process_frame
				var t1 := Time.get_ticks_usec()
				times.append((t1 - t0) / 1000.0)
				t0 = t1
			times.sort()
			var parts := []
			for k2 in g.perf_us:
				parts.append("%s %.1f" % [k2, g.perf_us[k2] / 120000.0])
			print("PERF %s: frame median %.1f ms, worst %.1f ms | per frame (ms): %s" % [phase, times[60], times[119], ", ".join(parts)])
		finish("village_spin")
		return
	var out := OS.get_environment("OUT")
	var frames := int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 480
	if out != "":
		for f in frames:
			g.set_view_angle(TAU * f / frames)
			g.view_target = g.view_angle
			g.cam.position = g.iso(c.x + 0.5, c.y + 0.5)
			for i in (20 if f == 0 else 2):
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("%s/f_%03d.png" % [out, f])
	finish("village_spin")


func _land(x: int, y: int, n: int) -> bool:
	for yy in range(y, y + n):
		for xx in range(x, x + n):
			if not s.inb(xx, yy) or s.terrain[s.idx(xx, yy)] == 3 or s.terrain[s.idx(xx, yy)] >= 5:
				return false
	return true
