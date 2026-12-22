extends "res://tests/kit.gd"
## Everything turns with the view: walls (built from a post and arms), a two-tile gate, a plank bridge,
## a gated bridge and a ruin, each seen from 8 angles (an eighth of a turn apart). Checks the parts
## exist and saves grids of screenshots: OUT=<dir> (walls.png, bridges.png, ruin.png).
func _ready() -> void:
	checks = false
	await start({"seed": 5, "map": "river", "size": "medium"}, 0)
	g.vision.reveal_all = true
	Settings.set_v("view_rotation", 2)
	s.season_ticks = 0
	s.players[me].res.wood += 5000
	s.players[me].res.clay += 5000
	var o := start_tile() + Vector2i(6, 6)
	# clear a patch for the walls
	for id in s.order.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty() or e.k == "u" or not e.has("tx"):
			continue
		if absi(int(e.tx) - o.x - 3) < 8 and absi(int(e.ty) - o.y - 3) < 8:
			s.kill(e)
	var ring := []
	for x in range(0, 7):
		ring.append(Vector2i(o.x + x, o.y))
	for y in range(1, 6):
		ring.append(Vector2i(o.x + 6, o.y + y))
	for x in range(0, 6):
		ring.append(Vector2i(o.x + x, o.y + 5))
	for t in ring:
		var kind := "palisade" if t.y == o.y else "brick_wall"
		if s.can_place(me, kind, t.x, t.y):
			s.spawn_building(me, kind, t.x, t.y, true)
	s.spawn_unit(me, "villager", o.x + 3, o.y + 2)
	s._spawn_gate(me, "wood_gate", s.gate_tiles(me, "wood_gate", o.x + 3, o.y, 0), true)
	var gt: Dictionary = s.ents.get(s.occ[s.idx(o.x + 3, o.y)], {})
	check(not gt.is_empty() and gt.type == "wood_gate" and gt.done, "a gate was built into the wall")
	# the art: every kind of wall and gate has its parts from every angle
	for k in ["palisade", "brick_wall"]:
		for st in 3:
			for part in ["post", "arm"]:
				var p := "res://mods/core/sprites/buildings/walls/%s_%d_%s.png" % [k, st, part]
				check(ResourceLoader.exists(p) and _full_sheet(p), "%s has its angles" % p.get_file())
	for k in ["wood_gate", "brick_gate"]:
		for st in 3:
			var p := "res://mods/core/sprites/buildings/walls/%s_wide_%d_c.png" % [k, st]
			check(ResourceLoader.exists(p) and _full_sheet(p), "%s has its angles" % p.get_file())
	for b in ["bridge", "gate_bridge"]:
		for st in 3:
			var p := "res://mods/core/sprites/buildings/bridges/%s_%d.png" % [b, st]
			check(_full_sheet(p), "%s has its angles" % p.get_file())
	for k in ["granary", "lodge", "pottery", "mine", "fort", "shrine"]:
		check(_full_sheet("res://mods/core/sprites/buildings/ruins/ruin_%s.png" % k), "ruin %s has its angles" % k)
	# bridges over the river: a plank one and a gated one
	var cr := _crossing()
	check(not cr.is_empty(), "found a stretch of river")
	var bc := Vector2(o.x, o.y)
	if not cr.is_empty():
		for t in cr[1]:
			var b := s.spawn_building(me, "bridge", t.x, t.y, true)
			b.rot = 0
		for t in cr[1]:
			var t2: Vector2i = t + Vector2i(0, 3)
			if s.terrain[s.idx(t2.x, t2.y)] == 3 and s.occ[s.idx(t2.x, t2.y)] == 0:
				var b2 := s.spawn_building(me, "gate_bridge", t2.x, t2.y, true)
				b2.rot = 0
		var mid: Vector2i = cr[1][cr[1].size() / 2]
		bc = Vector2(mid.x + 0.5, mid.y + 2.0)
	# a ruin
	var rc := Vector2(o.x, o.y)
	var best := 1e9
	for id in s.ruins:
		var e: Dictionary = s.ents[id]
		var dd := Vector2(e.tx, e.ty).distance_to(Vector2(o.x, o.y))
		if dd < best:
			best = dd
			rc = Vector2(e.tx + 1.0, e.ty + 1.0)
	run(5)
	var out := OS.get_environment("OUT")
	if out != "":
		await _grid(Vector2(o.x + 3.5, o.y + 3.0), 1.6, out + "/walls.png")
		real(g)     # (multi-core: the real game is safe to touch again)
		await _grid(bc, 1.6, out + "/bridges.png")
		real(g)     # (multi-core: the real game is safe to touch again)
		await _grid(rc, 2.2, out + "/ruin.png")
		real(g)     # (multi-core: the real game is safe to touch again)
	var spin := OS.get_environment("SPIN")
	if spin != "":
		# a full turn round the walls and the bridges, one PNG per frame
		var c := bc if OS.get_environment("SPIN_AT") == "bridges" else Vector2(o.x + 3.5, o.y + 3.0)
		g.zoom_level = 1.5
		g._apply_zoom()
		for f in 240:
			g.set_view_angle(TAU * f / 240.0)
			g.view_target = g.view_angle
			g.cam.position = g.iso(c.x, c.y)
			for i in (10 if f == 0 else 2):
				await frame(g)
			get_viewport().get_texture().get_image().save_png("%s/f_%03d.png" % [spin, f])
	finish("turn_all_shot")


## Has this picture its sheet, with every angle the game draws?
func _full_sheet(p: String) -> bool:
	return ResourceLoader.exists(p.get_basename() + "_turn.png") and g._angles_of(p) == g.VIEW_ANGLES


func _grid(c: Vector2, zoom: float, path: String) -> void:
	g.zoom_level = zoom
	g._apply_zoom()
	var shots := []
	for k in 8:
		g.set_view_angle(TAU * k / 8.0)
		g.view_target = g.view_angle
		g.cam.position = g.iso(c.x, c.y)
		for i in 8:
			await frame(g)
		var im := get_viewport().get_texture().get_image()
		var w := im.get_width()
		var h := im.get_height()
		shots.append(im.get_region(Rect2i(w / 4, h / 4, w / 2, h / 2)))
	var cw: int = shots[0].get_width()
	var ch: int = shots[0].get_height()
	var grid := Image.create(cw * 4, ch * 2, false, shots[0].get_format())
	for k in 8:
		grid.blit_rect(shots[k], Rect2i(0, 0, cw, ch), Vector2i((k % 4) * cw, (k / 4) * ch))
	grid.save_png(path)


func _crossing() -> Array:
	var o := start_tile()
	var best := []
	var bd := 1e9
	for y in range(10, s.N - 10, 2):
		var x := 2
		while x < s.N - 3:
			if s.terrain[s.idx(x, y)] != 3 and s.terrain[s.idx(x + 1, y)] == 3:
				var w := []
				var k := x + 1
				while k < s.N - 2 and s.terrain[s.idx(k, y)] == 3:
					w.append(Vector2i(k, y))
					k += 1
				if w.size() >= 4 and w.size() <= 9 and w.all(func(t): return s.occ[s.idx(t.x, t.y)] == 0):
					var dd := Vector2(x, y).distance_to(Vector2(o))
					if dd < bd:
						bd = dd
						best = [Vector2i(x, y), w]
				x = k
			x += 1
	return best
