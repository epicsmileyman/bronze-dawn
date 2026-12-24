extends "res://tests/kit.gd"
## Construction (CON-1..5), and the card with the ways a building can face (6). PART=<n> runs one part only. OUT=<folder> saves pictures.

var peer := 0


func _ready() -> void:
	own_pointer = true          # (the real mouse may be moving about)
	await start()
	peer = Net.my_id()
	give({"wood": 5000, "clay": 5000, "stone": 5000, "food": 5000, "bricks": 5000, "metal": 5000})
	var part := OS.get_environment("PART")
	if part == "" or part == "1":
		await con1()
	if part == "" or part == "2":
		con2()
	if part == "" or part == "3":
		con3()
	if part == "" or part == "4":
		await con4()
	if part == "" or part == "5":
		await con5()
	if part == "" or part == "6":
		await turn_card()
	finish("construction_qa")


## CON-1: a building site doesn't clear the fog; a finished building does.
func con1() -> void:
	var st := start_tile()
	g.vision.reveal_all = false
	# somewhere still in the fog, on open land
	var spot := Vector2i(-1, -1)
	for r in range(26, 60):
		for k in 64:
			var a := TAU * k / 64.0
			var t := st + Vector2i(int(cos(a) * r), int(sin(a) * r))
			if s.inb(t.x - 4, t.y - 4) and s.inb(t.x + 6, t.y + 6) and s.area_free(t.x - 1, t.y - 1, 4) \
					and not g.vision.is_explored(t.x, t.y) and not g.vision.is_explored(t.x + 3, t.y + 3):
				spot = t
				break
		if spot.x >= 0:
			break
	check(spot.x >= 0, "found fogged ground to build on")
	var v := unit("villager", 0, 1)
	s.apply_cmd(peer, {"t": "build", "ids": [v.id], "b": "house", "x": spot.x, "y": spot.y})
	var site := s.ent(s.occ[s.idx(spot.x, spot.y)])
	check(not site.is_empty() and not site.done, "a house site placed in the fog")
	v.st = "idle"       # (nobody walks there: only the site itself could clear the fog)
	v.path = []
	for i in 12:
		g.vision.update(0.2)
		await frame(g)
	check(not g.vision.is_explored(spot.x + 1, spot.y + 1) and not g.vision.is_explored(spot.x + 3, spot.y + 1),
		"the site leaves the fog where it is")
	site.done = true
	site.hp = s.max_hp(site)
	s.recompute(me)
	for i in 12:
		g.vision.update(0.2)
		await frame(g)
	check(g.vision.is_explored(spot.x + 1, spot.y + 1) and g.vision.is_explored(spot.x + 4, spot.y + 1), "once finished, the house sees around it")
	g.vision.reveal_all = true


## CON-2: villagers walk straight through sites going up (walls too); finished, they block, and anyone
## standing inside is moved out.
func con2() -> void:
	var st := start_tile()
	# a row of half-built palisade right across a villager's way
	var sg := 1 if st.y < s.N / 2 else -1
	var x0 := st.x - 4
	var dy := 8 * sg
	var found := false
	for d in [8, 9, 10, 11]:      # (a stretch of open land: what lies near the start depends on the map)
		for sx in [0, 2, -2, 4, -4, 6, -6]:
			if not found and _rows_ok(st.y + (d - 3) * sg, st.y + (d + 3) * sg, st.x + sx - 2, st.x + sx + 2, false) \
					and _rows_ok(st.y + d * sg, st.y + d * sg, st.x + sx - 10, st.x + sx + 10):
				dy = d * sg
				x0 = st.x + sx - 4
				found = true
	var y0 := st.y + dy
	var v := s.spawn_unit(me, "villager", x0 + 4, y0 - 3 * signi(dy))
	var builder := s.spawn_unit(me, "villager", st.x, st.y)
	var pts := []
	clear_land(x0 - 6, y0, x0 + 14, y0)
	for x in range(x0 - 6, x0 + 15):
		pts.append([x, y0])
	s.apply_cmd(peer, {"t": "wall", "ids": [builder.id], "b": "palisade", "pts": pts})
	builder.st = "idle"
	builder.path = []
	builder.bq = []
	var piece := s.ent(s.occ[s.idx(x0 + 4, y0)])
	check(piece.get("type", "") == "palisade" and not piece.done, "an unbuilt wall across the way")
	check(s.walkable(Vector2i(x0 + 4, y0)), "an unbuilt wall piece can be walked through")
	s.apply_cmd(peer, {"t": "move", "ids": [v.id], "x": x0 + 4, "y": y0 + 3 * signi(dy)})
	var path_len: int = v.path.size()
	check(path_len > 0 and path_len <= 8, "the villager walks straight across (path %d tiles)" % path_len)
	run(Sim.TPS * 10)
	var dest := Vector2i(x0 + 4, y0 + 3 * signi(dy))
	check(Vector2(s.tile_of(v)).distance_to(Vector2(dest)) <= 1.0, "and gets there (%s, aimed at %s)" % [s.tile_of(v), dest])
	# a house site: walkable; a villager standing in it when it's done is moved out
	var h := building("house", false)
	var inside := Vector2i(h.tx + 1, h.ty + 1)
	check(s.walkable(inside), "a house site can be walked through")
	var w := s.spawn_unit(me, "villager", inside.x, inside.y)
	check(s.tile_of(w) == inside, "a villager stands inside the site")
	s._on_complete(h)
	check(not s.walkable(inside), "finished, the house blocks the way")
	var wt := s.tile_of(w)
	check(not (wt.x >= h.tx and wt.y >= h.ty and wt.x < h.tx + 2 and wt.y < h.ty + 2) and s.walkable(wt),
		"the villager inside was moved out to free ground (%s)" % [wt])
	# the wall finished: now it blocks
	for e in s.ents.values():
		if e.k == "b" and e.type == "palisade" and not e.done:
			s._on_complete(e, false)
	check(not s.walkable(Vector2i(x0 + 4, y0)), "a finished wall blocks the way")


## CON-3: a wall dragged out in one go is one job: villagers sent to any piece of it build them all.
func con3() -> void:
	var st := start_tile()
	var dy := 6 if st.y < s.N / 2 else -6
	for d in [6, 5, 4, 3]:      # (a row of open land: what lies near the start depends on the map)
		if _rows_ok(st.y + d * signi(dy), st.y + d * signi(dy), st.x - 6, st.x + 5):
			dy = d * signi(dy)
			break
	var y0 := st.y + dy
	var pts := []
	clear_land(st.x - 6, y0, st.x + 5, y0)
	for x in range(st.x - 6, st.x + 6):
		pts.append([x, y0])
	var placer := s.spawn_unit(me, "villager", st.x, st.y + 2)
	s.apply_cmd(peer, {"t": "wall", "ids": [placer.id], "b": "palisade", "pts": pts})
	var job := 0
	for p in pts:
		var o: int = s.occ[s.idx(p[0], p[1])]
		if job == 0 and o != 0 and s.ents[o].get("type", "") == "palisade":
			job = int(s.ents[o].get("job", 0))
	var pieces := []
	for id in s.buildings_of(me):
		if int(s.ents[id].get("job", 0)) == job and job != 0:
			pieces.append(s.ents[id])
	check(pieces.size() >= 10, "a 12-tile wall placed, all one job (%d pieces)" % pieces.size())
	# the one who placed it is called away; two others are sent to one piece in the middle
	s.apply_cmd(peer, {"t": "move", "ids": [placer.id], "x": st.x, "y": st.y - 3 * signi(dy)})
	var a := s.spawn_unit(me, "villager", st.x - 1, st.y + 1)
	var b := s.spawn_unit(me, "villager", st.x + 1, st.y + 1)
	s.apply_cmd(peer, {"t": "work", "ids": [a.id, b.id], "tgt": pieces[pieces.size() / 2].id})
	var t0 := s.tick
	while s.tick - t0 < 400 * Sim.TPS and not pieces.all(func(p): return not s.ents.has(p.id) or s.ents[p.id].done):
		run(20)
	run(40)
	var done := pieces.filter(func(p): return s.ents.has(p.id) and s.ents[p.id].done).size()
	check(done == pieces.size(), "two villagers sent to one piece built the whole wall (%d of %d, %d s)" % [done, pieces.size(), (s.tick - t0) / Sim.TPS])
	var at: Dictionary = s.ents.get(a.tgt, {})
	check(a.st != "build" and b.st != "build", "and then stopped (%s -> #%s %s done %s job %s/%s at %s; a at %s, bq %s)" % [a.st, a.tgt, at.get("type", "-"), at.get("done"), at.get("job"), job, [at.get("tx"), at.get("ty")], s.tile_of(a), a.get("bq")])


## CON-4: dragging with a house picked places a row of houses, a tile apart, with a ghost on each
## spot and the total cost shown; spots that can't take a house are skipped.
func con4() -> void:
	var st := start_tile()
	g.vision.reveal_all = true
	var v := s.spawn_unit(me, "villager", st.x, st.y + 2)
	sync_view()     # (multi-core: the selection is of what is on screen)
	g.selected = [v.id]
	g.placing = "house"
	# a clear strip of land for four houses (from x0, 3 tiles apart)
	var y0 := st.y + (12 if st.y < s.N / 2 else -14)       # (clear of the other parts' walls)
	var x0 := st.x - 6
	clear_land(x0 - 1, y0 - 1, x0 + 12, y0 + 2)
	g.row_anchor = Vector2i(x0, y0)
	g.zoom_level = 1.0
	g._apply_zoom()
	g.cam.position = g.iso(x0 + 5, y0 + 1)
	for i in 2:
		await frame(g)          # (the view has moved there)
	# the mouse at the far end of the drag (the house's middle there)
	point(g.get_canvas_transform() * g.iso(x0 + 10, y0 + 1))
	await frame(g)
	var plan: Array = g.row_plan()
	check(plan[0].size() == 4, "a drag 9 tiles long plans 4 houses (%d: %s)" % [plan[0].size(), plan[0]])
	check(plan[0].size() < 2 or (plan[0][1] - plan[0][0]) == Vector2i(3, 0), "one free tile between them")
	await picture("con4_drag")
	var cost: Dictionary = s.build_cost(me, "house")
	var wood0: int = s.players[me].res.wood
	var n_ok: int = plan[2].filter(func(b): return b).size()
	g._place_row(false)
	run(3)
	var placed := []
	for t in plan[0]:
		var o: int = s.occ[s.idx(t.x, t.y)]
		if o != 0 and s.ents[o].type == "house" and not s.ents[o].done:
			placed.append(s.ents[o])
	check(placed.size() == n_ok and n_ok >= 2, "the row's house sites were placed (%d of %d)" % [placed.size(), n_ok])
	check(wood0 - s.players[me].res.wood == int(cost.wood) * placed.size(), "paid for each one (%d wood)" % (wood0 - s.players[me].res.wood))
	check(placed.all(func(h): return int(h.get("job", 0)) == int(placed[0].get("job", -1))), "one job: the villager builds them all")
	# a spot that's blocked is skipped, the rest still go
	g.placing = "house"
	var y1 := y0
	for d in [4, 5, 6, 7, 8]:      # (open land: not on a ruin or a building)
		y1 = y0 + (d if st.y < s.N / 2 else -d)
		if _rows_ok(y1 - 1, y1 + 2, x0 - 1, x0 + 12):
			break
	clear_land(x0 - 1, y1 - 1, x0 + 12, y1 + 2)
	s.spawn_resource("rock" if Mods.data.resources.has("rock") else "metal", x0 + 3, y1)
	g.row_anchor = Vector2i(x0, y1)
	point(g.get_canvas_transform() * g.iso(x0 + 10, y1 + 1))
	await frame(g)
	var p2: Array = g.row_plan()
	check(p2[1].has(false) and p2[1].has(true) and p2[2] == p2[1], "blocked spots are skipped, the rest still go (%s)" % [p2[1]])
	g.row_anchor = Vector2i(-1, -1)
	g.placing = ""


## Every tile from (xa, ya) to (xb, yb) is open ground (or, with res, a resource that can be cleared away).
func _rows_ok(ya: int, yb: int, xa: int, xb: int, res := true) -> bool:
	for y in range(mini(ya, yb), maxi(ya, yb) + 1):
		for x in range(xa, xb + 1):
			if not s.inb(x, y):
				return false
			var k: int = s.occ[s.idx(x, y)]
			if k != 0 and s.ents.has(k) and s.ents[k].k == "r" and res and not D_obstacle(s.ents[k]):
				continue
			if k != 0 or not s.walkable(Vector2i(x, y)):
				return false
	return true


func D_obstacle(r: Dictionary) -> bool:
	return Mods.data.resources.get(r.type, {}).get("obstacle", false)


## CON-5: pulling down a bridge with people on it: they fall in and drown (with a splash).
func con5() -> void:
	var st := start_tile()
	var spot := Vector2i(-1, -1)
	for r in range(2, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := st + Vector2i(dx, dy)
				if spot.x < 0 and maxi(absi(dx), absi(dy)) == r and s.inb(t.x, t.y) and s.terrain[s.idx(t.x, t.y)] == 3 \
						and s.occ[s.idx(t.x, t.y)] == 0:
					spot = t
	check(spot.x >= 0, "found water")
	g.vision.reveal_all = true
	var br := s.spawn_building(me, "bridge", spot.x, spot.y, true)
	s._on_complete(br, false)
	check(s.walkable(spot), "a finished bridge piece to stand on")
	var a := s.spawn_unit(me, "villager", spot.x, spot.y)
	var b := s.spawn_unit(me, "villager", spot.x, spot.y)
	check(s.tile_of(a) == spot and s.tile_of(b) == spot, "two villagers on it")
	g.cam.position = g.iso(spot.x + 0.5, spot.y + 0.5)
	g.zoom_level = 2.0
	g._apply_zoom()
	s.apply_cmd(peer, {"t": "delete", "ids": [br.id]})
	check(not s.ents.has(br.id) and s.terrain[s.idx(spot.x, spot.y)] == 3, "the bridge piece is pulled down")
	check(a.st == "drown" and b.st == "drown" and s.ents.has(a.id), "both villagers on it fall in and struggle")
	check(s.events.any(func(ev): return "2 of your people fell in the river" in str(ev)), "the owner is told")
	s.apply_cmd(peer, {"t": "move", "ids": [a.id], "x": st.x, "y": st.y})
	check(a.st == "drown", "they can't be ordered out")
	run(Sim.TPS)
	for i in 3:
		await frame(g)
	await picture("con5_struggle", 0)
	check(s.ents.has(a.id) and s.ents.has(b.id), "still struggling after 1 s")
	run(Sim.TPS * 3 / 2)
	for i in 3:
		await frame(g)
	await picture("con5_sinking", 0)
	run(Sim.TPS)
	check(not s.ents.has(a.id) and not s.ents.has(b.id), "after 3 s they go under and drown")
	for i in 3:
		await frame(g)
	await picture("con5_splash", 0)


## The card with the ways a building can face: only after a turn, gone again soon, never over the building in hand.
func turn_card() -> void:
	var st := start_tile()
	g.vision.reveal_all = true
	var v := s.spawn_unit(me, "villager", st.x, st.y + 2)
	sync_view()
	g.selected = [v.id]
	g.row_anchor = Vector2i(-1, -1)
	g.zoom_level = 1.5
	g._apply_zoom()
	g.cam.position = g.iso(st.x, st.y)
	var vp: Vector2 = g.get_viewport_rect().size
	point(vp / 2.0)
	for i in 5:
		await frame(g)
	for type in ["barracks", "brick_gate"]:
		g.start_placing(type)
		check(g._rotate_alpha() == 0.0, "%s just picked: no card" % type)
		var key := InputEventKey.new()
		key.keycode = KEY_R
		key.physical_keycode = KEY_R
		key.pressed = true
		stage.push_input(key, true)
		check(g._rotate_alpha() == 1.0, "R pressed: the card shows (%s)" % type)
		g._rot_t -= 2.3
		check(g._rotate_alpha() > 0.0 and g._rotate_alpha() < 1.0, "it fades (%s, %.2f)" % [type, g._rotate_alpha()])
		g._rot_t -= 0.3
		check(g._rotate_alpha() == 0.0, "and is gone after 2.5 s (%s)" % type)
	g._turn_placing()
	g._cancel_placing()
	check(g._rotate_alpha() == 0.0, "cancelled: no card")
	g._turn_placing()
	g.start_placing("house")
	check(g._rotate_alpha() == 0.0, "another building picked: hidden again")
	var shown := 0
	var none := []
	var bad := []
	for type in ["barracks", "farm", "palace", "outpost", "brick_gate", "house"]:
		g.start_placing(type)
		for zoom in [0.5, 1.0, 2.0, 3.0]:
			g.zoom_level = zoom
			g._apply_zoom()
			for a in [0.0, 0.7]:
				g.set_view_angle(a)
				g.view_target = a
				for at in [Vector2(0.5, 0.5), Vector2(0.03, 0.5), Vector2(0.97, 0.5), Vector2(0.5, 0.04), Vector2(0.5, 0.96), Vector2(0.97, 0.96), Vector2(0.03, 0.04)]:
					g.cam.position = g.iso(st.x, st.y)
					g.cam.force_update_scroll()
					point(vp * at)
					g._turn_placing()
					var ghost: Rect2 = g._ghost_rect()
					var pt: Vector2i = g._placement_tile()
					var card: Dictionary = g._rotate_card()
					var what := "%s zoom %.1f angle %.1f at %s" % [type, zoom, a, at]
					if not ghost.grow(1).has_point(g.to_screen(g.iso(pt.x + 0.5, pt.y + 0.5))) or not ghost.grow(1).has_point(vp * at):
						bad.append(what + ": the building isn't where it is said to be")
					if card.is_empty():
						none.append(what)
						continue
					shown += 1
					if card.rect.grow(20).intersects(ghost):
						bad.append(what + ": over the building")
					if not Rect2(Vector2.ZERO, vp).encloses(card.rect):
						bad.append(what + ": off the screen")
	g.set_view_angle(0.0)
	g.view_target = 0.0
	check(bad.is_empty(), "the card stays clear of the building and on the screen (%s)" % [bad.slice(0, 6)])
	print("card shown at %d places, no room at %d: %s" % [shown, none.size(), none])
	check(none.size() * 10 <= shown, "there is nearly always room for it (%d of %d without)" % [none.size(), none.size() + shown])
	# a row of houses being dragged out: beside all of it
	g.start_placing("house")
	g.zoom_level = 1.0
	g._apply_zoom()
	g.cam.position = g.iso(st.x, st.y)
	g.cam.force_update_scroll()
	point(vp * Vector2(0.45, 0.5))
	g.row_anchor = g._placement_tile() + Vector2i(-6, 0)
	var row: Rect2 = g._ghost_rect()
	check(row.has_point(g.to_screen(g.iso(g.row_anchor.x + 1, g.row_anchor.y + 1))) and not g._rotate_card().rect.intersects(row), "clear of a whole row of houses")
	g.row_anchor = Vector2i(-1, -1)
	# clear of the panels and the bar where there's room
	g.start_placing("barracks")
	g.zoom_level = 1.0
	g._apply_zoom()
	for i in 20:
		await frame(g)
	point(vp * Vector2(0.4, 0.6))
	g._turn_placing()
	var r: Rect2 = g._rotate_card().rect
	check(g.hud.covered_rects().size() >= 5 and not g.hud.covered_rects().any(func(c): return c.intersects(r)), "clear of the panels (%s)" % r)
	g._cancel_placing()
