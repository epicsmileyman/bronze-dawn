extends Node
## Wide rivers and bridges: a plank bridge built across from one bank to the other (piece by piece),
## units walking over it, breaking a piece; a gated bridge that lets its own side through but not
## enemies, closing and opening its gates, and enemies breaking it down.
##   godot --headless --path . res://tests/suite/bridge_qa.tscn

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func new_sim(seed_v: int) -> Sim:
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": 2, "name": "b", "civ": "wanderers"}], seed_v, {"map": "river", "size": "medium"})
	s.season_ticks = 0
	for p in s.players:
		for r in ["wood", "clay"]:
			p.res[r] = 5000
	return s


## A straight run of water from bank to bank (along x), 4-12 tiles: [land_a, [water tiles], land_b]
func crossing(s: Sim) -> Array:
	var best := []
	for y in range(10, s.N - 10, 3):
		var x := 2
		while x < s.N - 3:
			if s.terrain[s.idx(x, y)] != 3 and s.occ[s.idx(x, y)] == 0 and s.terrain[s.idx(x + 1, y)] == 3:
				var w := []
				var k := x + 1
				while k < s.N - 2 and s.terrain[s.idx(k, y)] == 3:
					w.append(Vector2i(k, y))
					k += 1
				if w.size() >= 5 and w.size() <= 12 and s.occ[s.idx(k, y)] == 0 and s.walkable(Vector2i(x, y)) and s.walkable(Vector2i(k, y)):
					var pl := path_len(s.astar, Vector2i(x, y), Vector2i(k, y))
					if best.is_empty() or pl > best[3]:
						best = [Vector2i(x, y), w, Vector2i(k, y), pl]
				x = k
			x += 1
	return best


func villager_at(s: Sim, slot: int, t: Vector2i) -> Dictionary:
	var u := s.spawn_unit(slot, "villager", t.x, t.y)
	return u


func path_len(g: AStarGrid2D, a: Vector2i, b: Vector2i) -> int:
	var p := g.get_id_path(a, b)
	return 99999 if p.is_empty() else p.size()


func _ready() -> void:
	# ---- rivers are wide now
	var widths := []
	for sd in [3, 17, 99, 1234]:
		var rs := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "x"}, {"peer": -1, "name": "b", "civ": "x"}], sd, {"map": "river", "size": "medium"})
		var water := 0
		for i in rs.N * rs.N:
			if rs.terrain[i] == 3:
				water += 1
		widths.append(snappedf(100.0 * water / (rs.N * rs.N), 0.1))
	print("  river maps, % water: ", widths)
	ok(widths.all(func(w): return w >= 4.0), "River Valley rivers are a lot wider (was about 2.5% water)")

	var s := new_sim(7)
	var cr := crossing(s)
	ok(not cr.is_empty(), "found a stretch of river to bridge")
	if cr.is_empty():
		get_tree().quit(1)
		return
	var bank_a: Vector2i = cr[0]
	var water: Array = cr[1]
	var bank_b: Vector2i = cr[2]
	print("  bridging %d tiles of water from %s to %s" % [water.size(), bank_a, bank_b])
	var before := path_len(s.astar, bank_a, bank_b)
	ok(before > water.size() + 4, "without a bridge the way across is long (%s steps)" % ("none" if before == 99999 else str(before)))

	# ---- a plank bridge, built by two villagers from bank A
	var v1 := villager_at(s, 0, bank_a + Vector2i(-1, 0))
	var v2 := villager_at(s, 0, bank_a + Vector2i(-1, 1))
	var pts := [[bank_a.x, bank_a.y]]
	for t in water:
		pts.append([t.x, t.y])
	pts.append([bank_b.x, bank_b.y])
	var wood0: int = s.players[0].res.wood
	s.apply_cmd(1, {"t": "wall", "ids": [v1.id, v2.id], "b": "bridge", "pts": pts})
	var pieces := []
	for t in water:
		var o: int = s.occ[s.idx(t.x, t.y)]
		if o != 0 and s.ents[o].type == "bridge":
			pieces.append(s.ents[o])
	ok(pieces.size() == water.size(), "one bridge piece on every water tile, none on the banks (%d)" % pieces.size())
	ok(s.players[0].res.wood == wood0 - 8 * water.size(), "paid 8 wood a piece")
	ok(pieces.all(func(p): return int(p.get("rot", -1)) == 0), "pieces turned to run along the span")
	ok(path_len(s.astar, bank_a, bank_b) == before, "not crossable while it's going up")
	var t0 := s.tick
	while s.tick - t0 < 240 * Sim.TPS and not pieces.all(func(p): return p.done):
		s.step()
	ok(pieces.all(func(p): return p.done), "built right across, piece by piece from the near bank (%d s)" % ((s.tick - t0) / Sim.TPS))
	var after := path_len(s.astar, bank_a, bank_b)
	ok(after <= water.size() + 3, "now the way across is straight over it (%d steps)" % after)
	# a villager walks over
	var w := villager_at(s, 0, bank_a)
	s.apply_cmd(1, {"t": "move", "ids": [w.id], "x": bank_b.x, "y": bank_b.y})
	var on_bridge := false
	for i in 30 * Sim.TPS:
		s.step()
		var tl := s.tile_of(w)
		if tl in water:
			on_bridge = true
	ok(on_bridge and s.tile_of(w).distance_to(bank_b) <= 1.5, "a villager walks across it")
	# an enemy can use a plain bridge too
	var en := villager_at(s, 1, bank_b + Vector2i(1, 0))
	ok(path_len(s.grid_for(1), bank_b, bank_a) <= water.size() + 3, "a plain bridge: enemies can cross it too")
	# break the middle piece: whoever is on it falls in and drowns (CON-5), the way across is cut
	var mid: Dictionary = pieces[pieces.size() / 2]
	var stander := villager_at(s, 0, Vector2i(mid.tx, mid.ty))
	mid.hp = 0
	s.dying[mid.id] = true
	s.step()
	ok(not s.ents.has(mid.id) and s.terrain[s.idx(mid.tx, mid.ty)] == 3, "a broken piece is gone: water again")
	ok(s.ents.has(stander.id) and stander.st == "drown", "whoever was standing on it falls in")
	ok(s.splash_fx.size() > 0 and int(s.splash_fx[-1].tick) == s.tick, "with a splash where they fell")
	ok(s.events.any(func(ev): return "fell in the river when a bridge went down" in str(ev)), "and its owner is told")
	for k in Sim.DROWN_SECONDS * Sim.TPS + 1:
		s.step()
	ok(not s.ents.has(stander.id), "and drowns after %d s" % Sim.DROWN_SECONDS)
	ok(path_len(s.astar, bank_a, bank_b) > water.size() + 4, "and the bridge can't be crossed any more")

	# ---- a gated bridge, a little further along the river
	var s2 := new_sim(7)
	var g1 := villager_at(s2, 0, bank_a + Vector2i(-1, 0))
	s2.apply_cmd(1, {"t": "wall", "ids": [g1.id], "b": "gate_bridge", "pts": pts})
	var gp := []
	for t in water:
		var o: int = s2.occ[s2.idx(t.x, t.y)]
		if o != 0:
			gp.append(s2.ents[o])
	var t1 := s2.tick
	while s2.tick - t1 < 400 * Sim.TPS and not gp.all(func(p): return p.done):
		s2.step()
	ok(gp.size() == water.size() and gp.all(func(p): return p.done), "gated bridge built (%d s)" % ((s2.tick - t1) / Sim.TPS))
	var mine := path_len(s2.grid_for(0), bank_a, bank_b)
	var theirs := path_len(s2.grid_for(1), bank_b, bank_a)
	ok(mine <= water.size() + 3, "gates open: my people cross (%d steps)" % mine)
	ok(theirs > water.size() + 4, "but enemies can't (%s)" % ("no way" if theirs == 99999 else "%d steps round" % theirs))
	s2.apply_cmd(1, {"t": "lock", "ids": [gp[0].id], "on": true})
	ok(gp.all(func(p): return p.get("locked", false)), "closing one end's gates closes the whole bridge")
	ok(path_len(s2.grid_for(0), bank_a, bank_b) > water.size() + 4, "gates closed: not even my own people cross")
	s2.apply_cmd(2, {"t": "lock", "ids": [gp[0].id], "on": false})
	ok(gp[0].get("locked", false), "only the owner can open them")
	s2.apply_cmd(1, {"t": "lock", "ids": [gp[gp.size() - 1].id], "on": false})
	ok(path_len(s2.grid_for(0), bank_a, bank_b) <= water.size() + 3, "opened again: my people cross")
	# enemies break it down: a few spearmen on the far bank attack the end piece
	var last: Dictionary = gp[gp.size() - 1]
	var spears := []
	for k in 4:
		spears.append(s2.spawn_unit(1, "spearman", bank_b.x + 1, bank_b.y + k - 1).id)
	s2.apply_cmd(2, {"t": "attack", "ids": spears, "tgt": last.id})
	var t2 := s2.tick
	while s2.ents.has(last.id) and s2.tick - t2 < 300 * Sim.TPS:
		s2.step()
	ok(not s2.ents.has(last.id), "enemies can break a gated bridge down (%d s)" % ((s2.tick - t2) / Sim.TPS))

	# ---- same game, same result
	var cs := []
	for k in 2:
		var d := new_sim(7)
		var dv := villager_at(d, 0, bank_a + Vector2i(-1, 0))
		d.apply_cmd(1, {"t": "wall", "ids": [dv.id], "b": "gate_bridge", "pts": pts})
		for i in 120 * Sim.TPS:
			d.step()
		d.apply_cmd(1, {"t": "lock", "ids": [d.occ[d.idx(water[0].x, water[0].y)]], "on": true})
		for i in 20 * Sim.TPS:
			d.step()
		cs.append(d.checksum())
	ok(cs[0] == cs[1], "same game, same result")
	print("bridge_qa: %d failures" % fails)
	get_tree().quit(1 if fails > 0 else 0)
