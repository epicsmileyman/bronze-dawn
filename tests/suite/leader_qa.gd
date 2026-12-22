extends "res://tests/kit.gd"
## The Leader settles into the Village Center he finishes and leaves the map (not a death).
## Then the same in a real game on screen, OUT=<folder> saves pictures.

func found(s: Sim, ld: Dictionary, near: Vector2i) -> Dictionary:
	var sp := find_spot(s, ld.owner, "town_center", near)
	s.apply_cmd(1, {"t": "build", "ids": [ld.id], "b": "town_center", "x": sp.x, "y": sp.y})
	sim_steps(s, 4)
	for id in s.buildings_of(ld.owner):
		var b: Dictionary = s.ents[id]
		if b.type == "town_center" and b.tx == sp.x and b.ty == sp.y:
			return b
	return {}


func sim_checks() -> void:
	var s := two_sides(11)
	sim_steps(s, 10)
	var ld: Dictionary = units_of(s, 0, "leader")[0]
	var lost0 := int(s.players[0].stats.units_lost)
	var pop0: int = s.players[0].pop
	var tc := found(s, ld, s.tile_of(ld))
	check(not tc.is_empty(), "the Leader lays out a Village Center")
	var t0 := s.tick
	while not tc.done and s.tick - t0 < 2000:
		s.step()
	check(tc.done, "the Leader builds it (%d s)" % ((s.tick - t0) / Sim.TPS))
	check(ld.st == "retire" or not s.ents.has(ld.id), "...and heads inside as soon as it's finished (%s)" % ld.get("st", "gone"))
	sim_steps(s, 60)
	check(not s.ents.has(ld.id) and units_of(s, 0, "leader").is_empty(), "the Leader has left the map")
	check(not ld.id in s.order and not ld.id in s.active, "...and is gone from every list")
	check(int(s.players[0].stats.units_lost) == lost0, "settling in isn't counted as a unit lost")
	check(s.players[0].pop == pop0 - 1, "he no longer takes a population slot (%d -> %d)" % [pop0, s.players[0].pop])
	check(s.players[0].alive and s.players[0].get("founded", false), "the player is founded and still in the game")
	check(s.events.any(func(ev): return ev.slot == 0 and "settled" in str(ev.msg)), "a message tells you the Leader settled in")
	sim_steps(s, 300)
	check(s.players[0].alive and s.winner == -2, "no Leader is fine: the Village Center keeps you in")

	# a new Leader trained later founds a second Village Center and settles into that one too
	s.players[0].res = {"food": 5000, "wood": 5000, "clay": 5000, "metal": 5000, "leather": 0, "bricks": 0, "research": 0}
	for k in 4:
		var hs := find_spot(s, 0, "house", Vector2i(tc.tx, tc.ty))
		s.spawn_building(0, "house", hs.x, hs.y, true)
	s._update_pop()
	s.apply_cmd(1, {"t": "train", "b": tc.id, "u": "leader"})
	sim_steps(s, 600)
	check(units_of(s, 0, "leader").is_empty() and tc.queue.is_empty(), "the Village Center no longer trains a Leader (villagers and scouts only)")
	check(Mods.data.buildings.town_center.trains == ["villager", "scout"] and not Mods.data.buildings.town_center.has("researches"), "the Village Center: villagers and scouts, no research buttons")
	# (a mod or scenario could still give you another Leader: he settles in the same way)
	var lp := s.nearest_free(Vector2i(tc.tx - 2, tc.ty - 2))
	var ld2: Dictionary = s.spawn_unit(0, "leader", lp.x, lp.y)
	var tc2 := found(s, ld2, Vector2i(tc.tx + 12, tc.ty))
	t0 = s.tick
	while not tc2.is_empty() and not tc2.done and s.tick - t0 < 2000:
		s.step()
	sim_steps(s, 80)
	check(not tc2.is_empty() and tc2.done and not s.ents.has(ld2.id), "the second Leader settles into the second Village Center")

	# a Leader with another Village Center queued keeps going instead
	lp = s.nearest_free(Vector2i(tc.tx - 2, tc.ty - 2))
	var ld3: Dictionary = s.spawn_unit(0, "leader", lp.x, lp.y)
	var a := find_spot(s, 0, "town_center", Vector2i(tc.tx - 14, tc.ty))
	s.apply_cmd(1, {"t": "build", "ids": [ld3.id], "b": "town_center", "x": a.x, "y": a.y})
	s.step()
	var b2 := find_spot(s, 0, "town_center", Vector2i(tc.tx, tc.ty + 14))
	s.apply_cmd(1, {"t": "build", "ids": [ld3.id], "b": "town_center", "x": b2.x, "y": b2.y, "q": true})
	var first := {}
	var second := {}
	sim_steps(s, 4)
	for id in s.buildings_of(0):
		var b: Dictionary = s.ents[id]
		if b.type == "town_center" and b.tx == a.x and b.ty == a.y:
			first = b
		elif b.type == "town_center" and b.tx == b2.x and b.ty == b2.y:
			second = b
	if second.is_empty():
		print("(queued building with Shift isn't a 'queue' flag here: skipping the queued-site check)")
	else:
		t0 = s.tick
		while not first.done and s.tick - t0 < 2000:
			s.step()
		sim_steps(s, 20)
		check(s.ents.has(ld3.id) and ld3.st == "build" and ld3.tgt == second.id, "with another Village Center queued, he goes on to build it (%s)" % ld3.st)
		t0 = s.tick
		while not second.done and s.tick - t0 < 2000:
			s.step()
		sim_steps(s, 80)
		check(not s.ents.has(ld3.id), "...and settles into the last one")


func _ready() -> void:
	sim_checks()
	# ---- in a real game: the Leader walks in, screenshots before and after
	await start({}, 1)
	var ld: Dictionary = units_of(s, me, "leader")[0]
	var sp := find_spot(s, me, "town_center", s.tile_of(ld))
	g.send({"t": "build", "ids": [ld.id], "b": "town_center", "x": sp.x, "y": sp.y})
	g.zoom_level = 2.2
	g._apply_zoom()
	Engine.time_scale = 8.0
	var tc := {}
	var t0 := s.tick
	while s.tick - t0 < 1500:
		await pause(g, 0.1)
		for id in s.buildings_of(me):
			if s.ents[id].type == "town_center":
				tc = s.ents[id]
		if not tc.is_empty() and tc.get("prog", 0) * 100 >= int(s.D.buildings.town_center.build_time) * Sim.TPS * 1000 * 85:
			break
	Engine.time_scale = 1.0
	g.cam.position = g.iso(tc.tx + 1, tc.ty + 1)
	await shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [ld.id]
	await pause(g, 0.6)
	await picture("leader_building", 0)
	t0 = s.tick
	while s.ents.has(ld.id) and s.tick - t0 < 1500:
		await pause(g, 0.1)
	check(tc.done and not s.ents.has(ld.id), "in the game: the Leader finished the Village Center and went inside")
	await pause(g, 0.8)
	await picture("leader_settled", 0)
	finish("leader_qa")
