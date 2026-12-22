extends "res://tests/kit.gd"
## Villager jobs: the kiln needs a worker (JOB-1); a farm's builder farms it (JOB-2).

var peer := 0


func _ready() -> void:
	await start()
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	give({"wood": 600, "clay": 600, "food": 600, "metal": 600})
	await job1()
	real(g)     # (multi-core: the real game is safe to touch again)
	job2()
	finish("jobs_qa")


func job1() -> void:
	var k := building("kiln", true)
	check(s.bdef(k).has("crafts") and int(s.bdef(k).get("max_workers", 0)) == 1, "the kiln has a worker slot")
	var b0 := int(s.players[me].res.get("bricks", 0))
	run(Sim.TPS * 10)
	check(int(s.players[me].res.get("bricks", 0)) == b0, "with nobody in it, it makes nothing")
	var v := unit("villager", 2, 2)
	var v2 := unit("villager", 3, 2)
	s.apply_cmd(peer, {"t": "work", "ids": [v.id, v2.id], "tgt": k.id})
	check(v.st == "craft" and v2.st != "craft", "one villager goes to work it (one slot): %s, %s" % [v.st, v2.st])
	var clay0 := int(s.players[me].res.clay)
	run(Sim.TPS * 25)
	# the badge over it when hovered, like a farm's: its worker, and how far the batch has got
	var ws: Array = g.worker_slots(k)
	check(ws.size() == 3 and ws[0] == 1 and ws[1] == 1 and ws[2] == "Workers", "hovering the kiln shows Workers 1 / 1 (%s)" % [ws])
	g.vision.reveal_all = true
	g.zoom_level = 2.0
	g._apply_zoom()
	g.cam.position = g.iso(k.tx + 1, k.ty + 1)
	for i in 3:
		await frame(g)
	if OS.get_environment("OUT") != "":
		get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT") + "_kiln_firing.png")
	get_viewport().warp_mouse(g.get_canvas_transform() * g.iso(k.tx + 1.2, k.ty + 1.2))
	for i in 60:           # (at least 4 frames, and until the pointer has got there: the real mouse may be moving)
		if i >= 4 and g.hover_id == k.id:
			break
		await frame(g)
		g._over_world = true
	check(g.hover_id == k.id, "the mouse is on the kiln")
	if OS.get_environment("OUT") != "":
		get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT") + "_kiln_badge.png")
	# while it works the villager is inside (not drawn, not clicked), and the kiln shows fire and smoke
	check(g.in_kiln(v) and not g.in_kiln(v2), "the worker is inside the kiln; the other villager isn't")
	check(s.tick - int(k.get("ctick", -100)) <= 1, "the kiln is firing")
	check(g.pick(g.unit_screen(v) + Vector2(0, -8)).get("id", 0) != v.id, "clicking where it stood doesn't pick it")
	check(not v.id in g.box_units(g.unit_rect(v).grow(4)), "nor does dragging a box there")
	s.apply_cmd(peer, {"t": "stop", "ids": [v.id]})
	run(5)
	check(not g.in_kiln(v) and s.tick - int(k.ctick) > 3, "told to stop, it comes out and the fire dies down")
	s.apply_cmd(peer, {"t": "work", "ids": [v.id], "tgt": k.id})
	run(Sim.TPS * 3)
	var made := int(s.players[me].res.get("bricks", 0)) - b0
	check(made >= 20, "while staffed it turns clay into bricks (%d bricks)" % made)
	check(clay0 - int(s.players[me].res.clay) >= 40, "using up clay (%d)" % (clay0 - int(s.players[me].res.clay)))
	# out of clay: it waits, and starts again when there's clay
	s.players[me].res.clay = 5
	run(Sim.TPS * 10)
	var b1 := int(s.players[me].res.get("bricks", 0))
	run(Sim.TPS * 10)
	check(int(s.players[me].res.get("bricks", 0)) == b1 and k.get("cwait", false), "out of clay: it waits")
	s.players[me].res.clay = 200
	run(Sim.TPS * 10)
	check(int(s.players[me].res.get("bricks", 0)) > b1, "more clay: it carries on")
	# the worker leaves: production stops
	s.apply_cmd(peer, {"t": "stop", "ids": [v.id]})
	run(Sim.TPS * 8)
	var b2 := int(s.players[me].res.get("bricks", 0))
	run(Sim.TPS * 10)
	check(int(s.players[me].res.get("bricks", 0)) == b2, "with the worker gone it stops")
	# the panel says what's going on
	sync_view()     # (multi-core: the selection is of what is on screen)
	g.selected = [k.id]
	g.hud._sig = ""
	for i in 4:
		await frame(g)
	check("worker" in g.hud.info_detail.text.to_lower(), "the panel talks about its worker (%s)" % g.hud.info_detail.text.replace("\n", " | "))


func job2() -> void:
	var st := start_tile()
	var v := unit("villager", -2, 2)
	var spot := Vector2i(-1, -1)
	for r in range(4, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := st + Vector2i(dx, dy)
				if spot.x < 0 and maxi(absi(dx), absi(dy)) == r and s.area_free(t.x - 1, t.y - 1, 5) and s.can_place(me, "farm", t.x, t.y):
					spot = t
	s.apply_cmd(peer, {"t": "build", "ids": [v.id], "b": "farm", "x": spot.x, "y": spot.y})
	var f := s.ent(s.occ[s.idx(spot.x, spot.y)])
	check(f.get("type", "") == "farm", "a farm placed")
	var t0 := s.tick
	while s.tick - t0 < Sim.TPS * 120 and not f.done:
		run(10)
	run(20)
	check(f.done, "the farm got built")
	check(v.st in ["gather", "return"] and int(v.tgt) == f.id, "its builder farms it (%s #%s)" % [v.st, v.tgt])
	# two builders: one farms (one slot), the other doesn't wait about on it
	var w1 := unit("villager", -3, 3)
	var w2 := unit("villager", -4, 3)
	var spot2 := Vector2i(-1, -1)
	for r in range(4, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := st + Vector2i(dx, dy)
				if spot2.x < 0 and maxi(absi(dx), absi(dy)) == r and s.area_free(t.x - 1, t.y - 1, 5) and s.can_place(me, "farm", t.x, t.y):
					spot2 = t
	s.apply_cmd(peer, {"t": "build", "ids": [w1.id, w2.id], "b": "farm", "x": spot2.x, "y": spot2.y})
	var f2 := s.ent(s.occ[s.idx(spot2.x, spot2.y)])
	t0 = s.tick
	while s.tick - t0 < Sim.TPS * 120 and not f2.done:
		run(10)
	run(30)
	var farming := [w1, w2].filter(func(u): return u.st in ["gather", "return"] and int(u.tgt) == f2.id).size()
	check(farming == 1, "with two builders, one farms it (%d)" % farming)
	# finished fields can be walked across (not round)
	check(s.walkable(Vector2i(f.tx, f.ty)) and s.walkable(Vector2i(f.tx + 1, f.ty + 1)), "a finished farm can be walked on")
	var wk := s.spawn_unit(me, "villager", f.tx - 2, f.ty)
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			s.apply_cmd(p, {"t": "move", "ids": [wk.id], "x": f.tx + 3, "y": f.ty})
	var through: bool = wk.path.any(func(t): return t.x >= f.tx and t.x < f.tx + 2 and t.y >= f.ty and t.y < f.ty + 2)
	check(through and wk.path.size() <= 6, "a villager crosses it in a straight line (%d steps, through it: %s)" % [wk.path.size(), through])
	var t1 := s.tick
	while s.tick - t1 < Sim.TPS * 10 and s.tile_of(wk) != Vector2i(f.tx + 3, f.ty):
		run(5)
	check(s.tile_of(wk) == Vector2i(f.tx + 3, f.ty), "and gets to the other side")
