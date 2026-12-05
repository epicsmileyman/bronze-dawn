extends Node
## Abandoned buildings: on every map, claimed by an Outpost beside them, +5% each, lost with the outpost.

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	for mp in ["river", "desert", "plains", "lakes"]:
		for sz in ["small", "medium", "large"]:
			var s0 := Sim.new(Mods.data, [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": ""}], 3, {"map": mp, "size": sz})
			var kinds := {}
			for id in s0.ruins:
				kinds[s0.ents[id].type] = true
			ok(kinds.size() == 6, "%s %s map has all 6 kinds of ruin (%d ruins, %d kinds)" % [mp, sz, s0.ruins.size(), kinds.size()])
	var s := Sim.new(Mods.data, [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": "", "team": 0}], 7, {"map": "plains", "size": "large"})
	var gran := {}
	for id in s.ruins:
		if s.ents[id].type == "ruin_granary":
			gran = s.ents[id]
	ok(not gran.is_empty(), "an old granary")
	var far_ok := true
	for id in s.ruins:
		for st in s.start_tiles:
			if maxi(absi(st.x - s.ents[id].tx), absi(st.y - s.ents[id].ty)) < 13:
				far_ok = false
	ok(far_ok, "ruins keep away from the start points")
	# outposts: only beside a ruin
	ok(not s.can_place(0, "outpost", s.start_tiles[0].x + 3, s.start_tiles[0].y + 3), "no outpost away from ruins")
	var spot := Vector2i(gran.tx - 1, gran.ty)
	ok(s.can_place(0, "outpost", spot.x, spot.y), "outpost right beside the granary")
	var p0: Dictionary = s.players[0]
	for r in s.resources():
		p0.res[r] = 1000
	var v := s.spawn_unit(0, "villager", spot.x - 1, spot.y)
	var fr0 := s.pstat(0, "building:farm", "farm_rate", 1.0)
	s.apply_cmd(-1, {"t": "build", "ids": [v.id], "b": "outpost", "x": spot.x, "y": spot.y})
	var op := s.ent(s.occ[s.idx(spot.x, spot.y)])
	ok(op.type == "outpost" and op.ruin == gran.id, "outpost placed, tied to the granary")
	ok(not s.can_place(1, "outpost", gran.tx + 2, gran.ty), "a second outpost can't claim the same ruin")
	for i in 400:
		s.step()
	ok(op.done and gran.claim == 0, "finished outpost claims the granary")
	var fr1 := s.pstat(0, "building:farm", "farm_rate", 1.0)
	ok(absf(fr1 / fr0 - 1.05) < 0.001, "farms produce 5% more (%.3f -> %.3f)" % [fr0, fr1])
	ok(absf(s.pstat(1, "building:farm", "farm_rate", 1.0) - fr0) < 0.001, "the other player doesn't get it")
	# a second, different ruin stacks a different bonus
	var mine := {}
	for id in s.ruins:
		if s.ents[id].type == "ruin_mine":
			mine = s.ents[id]
	var m0 := s.pstat(0, "unit:villager", "gather_metal", 1.0)
	var op2 := s.spawn_building(0, "outpost", mine.tx - 1, mine.ty, true)
	ok(mine.claim == 0 and absf(s.pstat(0, "unit:villager", "gather_metal", 1.0) / m0 - 1.05) < 0.001, "the mine gives +5% metal")
	ok(absf(s.pstat(0, "building:farm", "farm_rate", 1.0) - fr1) < 0.001, "and the farming bonus stays")
	# lose the outpost, lose the bonus; then the enemy can take it
	s.kill(op)
	ok(gran.claim == -1 and absf(s.pstat(0, "building:farm", "farm_rate", 1.0) - fr0) < 0.001, "outpost destroyed: bonus gone")
	ok(s.can_place(1, "outpost", gran.tx + 2, gran.ty), "now the other player can claim it")
	var op3 := s.spawn_building(1, "outpost", gran.tx + 2, gran.ty, true)
	ok(gran.claim == 1 and s.pstat(1, "building:farm", "farm_rate", 1.0) > fr0, "and gets the bonus")
	# ruins can't be attacked or selected as a target
	var sp := s.spawn_unit(1, "spearman", gran.tx - 2, gran.ty - 2)
	s.apply_cmd(-2, {"t": "attack", "ids": [sp.id], "tgt": gran.id})
	ok(sp.st != "attack", "ruins can't be attacked")
	# nobody can build a ruin
	var before := s.ruins.size()
	s.apply_cmd(-1, {"t": "build", "ids": [v.id], "b": "ruin_fort", "x": s.start_tiles[0].x + 4, "y": s.start_tiles[0].y + 4})
	ok(s.buildings_of(0).filter(func(id): return s.ents[id].type == "ruin_fort").is_empty(), "players can't build ruins")
	# deterministic
	var a := Sim.new(Mods.data, [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": ""}], 99, {"map": "river", "size": "medium"})
	var b := Sim.new(Mods.data, [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": ""}], 99, {"map": "river", "size": "medium"})
	ok(a.ruins.map(func(id): return [a.ents[id].type, a.ents[id].tx, a.ents[id].ty]) == b.ruins.map(func(id): return [b.ents[id].type, b.ents[id].tx, b.ents[id].ty]), "same seed, same ruins")
	print("ruin_qa: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails else 0)
