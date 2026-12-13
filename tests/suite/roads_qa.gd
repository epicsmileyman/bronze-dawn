extends "res://tests/kit.gd"
## Beaten Paths: villagers of a player with the upgrade wear roads where they walk most, and walk 10%
## faster on them; without the upgrade nothing wears; unused roads grow over. Paved Roads: the roads they
## walk are paved with brick (1 brick every 2 tiles; none = stays dirt), 35% faster, and paving never grows over. OUT=<prefix> saves a picture.

var peer := 0
var c := Vector2i.ZERO


func _ready() -> void:
	await start()
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	give({"food": 2000, "wood": 2000, "clay": 2000, "metal": 2000, "research": 50})
	c = _field(8)
	var st := start_tile()
	var vs := []
	for k in 4:
		vs.append(unit("villager", c.x - st.x - 6, c.y - st.y + k - 1))
	var ids := vs.map(func(v): return v.id)
	# without the upgrade: no wear at all
	_walk(ids, c, 4)
	check(s.wear.is_empty() and s.roads.is_empty(), "no upgrade: walking wears nothing (%d worn)" % s.wear.size())
	# the upgrade, from the Upgrades window
	s.apply_cmd(peer, {"t": "research", "tech": "beaten_paths"})
	check(s.players[me].techs.has("beaten_paths"), "Beaten Paths researched")
	_walk(ids, c, 14)
	var on_line := 0
	for x in range(c.x - 4, c.x + 5):
		for y in range(c.y - 2, c.y + 3):
			if s.roads.has(s.idx(x, y)):
				on_line += 1
	check(on_line >= 5, "a road forms along the well-walked way (%d road tiles there, %d in all)" % [on_line, s.roads.size()])
	var far := 0
	for i in s.roads:
		if absi(i % s.N - c.x) > 10 or absi(i / s.N - c.y) > 6:
			far += 1
	check(far <= s.roads.size() / 2, "roads are where they walked (%d of %d elsewhere)" % [far, s.roads.size()])
	# speed on the road: 10% more than the same villager off it
	var v: Dictionary = vs[0]
	var road_t := Vector2i(-1, -1)
	for x in range(c.x - 3, c.x + 4):
		for y in range(c.y - 2, c.y + 3):
			if s.roads.has(s.idx(x, y)) and s.roads.has(s.idx(x + 1, y)):
				road_t = Vector2i(x, y)
	check(road_t.x >= 0, "two road tiles side by side to test on")
	if road_t.x >= 0:
		var on := _step_len(v, road_t)
		var grass := _grass(c)
		var off := _step_len(v, grass)
		check(on * 100 >= off * 108 and on * 100 <= off * 112, "on the road 10%% faster (%d vs %d per tick)" % [on, off])
		# another player's villager (no upgrade) gets nothing from it
		var other: Dictionary = unit("villager", road_t.x - st.x, road_t.y - st.y, 1 - me if s.players.size() > 1 else me)
		if other.owner != me:
			var o_on := _step_len(other, road_t)
			var o_off := _step_len(other, grass)
			check(o_on == o_off, "without the upgrade no bonus on the road (%d vs %d)" % [o_on, o_off])
	await _shot("roads")
	real(g)     # (multi-core: the real game is safe to touch again)
	# left alone, roads grow over
	for u in vs:
		s.apply_cmd(peer, {"t": "stop", "ids": [u.id]})
	run(Sim.TPS * 2)
	var had := s.roads.size()
	var saved_wear: Dictionary = s.wear.duplicate()
	var saved_roads: Dictionary = s.roads.duplicate()
	var rounds := 0
	while rounds < 40 and not s.roads.is_empty():
		s._decay_roads()          # (what happens every ROAD_DECAY seconds)
		rounds += 1
	check(had > 0 and s.roads.is_empty(), "unused roads grow over (%d left after %d min)" % [s.roads.size(), rounds * Sim.ROAD_DECAY / 60])
	check(rounds * Sim.ROAD_DECAY >= 10 * 60, "but not too quickly (%d min)" % [rounds * Sim.ROAD_DECAY / 60])
	# Paved Roads: needs Beaten Paths; the roads walked on are paved
	s.wear = saved_wear
	s.roads = saved_roads
	s.players[me].techs["bronze_age"] = true      # (Paved Roads also needs the Bronze Age)
	s.apply_cmd(peer, {"t": "research", "tech": "paved_roads"})
	check(s.players[me].techs.has("paved_roads"), "Paved Roads researched")
	check(s.paved.is_empty(), "nothing is paved until it is walked on")
	s.players[me].res["bricks"] = 0
	_walk(ids, c, 2)
	check(s.paved.is_empty() and not s.roads.is_empty(), "no bricks: the roads stay dirt (%d paved)" % s.paved.size())
	s.players[me].res["bricks"] = 500
	_walk(ids, c, 2)
	check(s.players[me].res["bricks"] == 500 - (s.paved.size() + 1) / 2, "a brick paves 2 tiles (%d paved, %d bricks left)" % [s.paved.size(), s.players[me].res["bricks"]])
	var both := 0
	for i in s.paved:
		if s.roads.has(i):
			both += 1
	check(s.paved.size() >= 4 and both == s.paved.size(), "the roads they walk are paved (%d paved, all on roads: %s)" % [s.paved.size(), both == s.paved.size()])
	var pt := Vector2i(-1, -1)
	for i in s.paved:
		var x: int = i % s.N
		var y: int = i / s.N
		if s.paved.has(s.idx(x + 1, y)):
			pt = Vector2i(x, y)
	check(pt.x >= 0, "two paved tiles side by side to test on")
	if pt.x >= 0:
		var grass2 := _grass(c)
		var p_on := _step_len(v, pt)
		var p_off := _step_len(v, grass2)
		check(p_on * 100 >= p_off * 133 and p_on * 100 <= p_off * 137, "on paving 35%% faster (%d vs %d per tick)" % [p_on, p_off])
		check(int(s.paved[s.idx(pt.x, pt.y)]) == me, "the paving remembers who paved it")
		# an enemy with Paved Roads gets only the dirt-road 10% on someone else's paving
		if s.players.size() > 1 and s.is_enemy(me, 1 - me):
			s.players[1 - me].techs["beaten_paths"] = true
			s.players[1 - me].techs["paved_roads"] = true
			var foe: Dictionary = unit("villager", pt.x - st.x, pt.y - st.y, 1 - me)
			var f_on := _step_len(foe, pt)
			var f_off := _step_len(foe, grass2)
			check(f_on * 100 >= f_off * 108 and f_on * 100 <= f_off * 112, "an enemy with Paved Roads: only 10%% on my paving (%d vs %d)" % [f_on, f_off])
			s.kill(foe)
	await _shot("paved")
	real(g)
	for u in vs:
		s.apply_cmd(peer, {"t": "stop", "ids": [u.id]})
	run(Sim.TPS * 2)
	var n_paved := s.paved.size()
	for k in 40:
		s._decay_roads()
	check(n_paved > 0 and s.paved.size() == n_paved, "paving never grows over (%d of %d left after %d min)" % [s.paved.size(), n_paved, 40 * Sim.ROAD_DECAY / 60])
	var unpaved := 0
	for i in s.roads:
		if not s.paved.has(i):
			unpaved += 1
	check(unpaved == 0, "dirt roads still grow over beside it (%d left)" % unpaved)
	finish("roads_qa")


## The villagers walk to and fro across the field n times.
func _walk(ids: Array, c0: Vector2i, n: int) -> void:
	for k in n:
		var dest := c0 + Vector2i(6 if k % 2 == 0 else -6, 0)
		s.apply_cmd(peer, {"t": "move", "ids": ids, "x": dest.x, "y": dest.y})
		var t0 := s.tick
		while s.tick - t0 < Sim.TPS * 30:
			run(5)
			var moving := false
			for id in ids:
				if str(s.ents[id].get("st", "")) == "move":
					moving = true
			if not moving:
				break


## How far unit u moves in one step heading east from the middle of tile t.
func _step_len(u: Dictionary, t: Vector2i) -> int:
	u.x = t.x * Sim.M + Sim.M / 2
	u.y = t.y * Sim.M + Sim.M / 2
	u.path = [t + Vector2i(1, 0)]
	u.pi = 0
	u.spd = 0
	var x0: int = u.x
	s.step_move(u)
	return int(u.x) - x0


func _grass(c0: Vector2i) -> Vector2i:
	for y in range(c0.y + 3, c0.y + 8):
		for x in range(c0.x - 6, c0.x + 6):
			if not s.roads.has(s.idx(x, y)) and not s.roads.has(s.idx(x + 1, y)) and s.terrain[s.idx(x, y)] != 3:
				return Vector2i(x, y)
	return c0 + Vector2i(0, 6)


## Open ground: a spot with land all round it (trees and rocks there are cleared away).
func _field(n: int) -> Vector2i:
	var st := start_tile()
	var best := st
	for r in range(14, 70):
		for k in 32:
			var a := TAU * k / 32.0
			var cc := st + Vector2i(int(cos(a) * r), int(sin(a) * r))
			if not (s.inb(cc.x - n, cc.y - n) and s.inb(cc.x + n, cc.y + n)):
				continue
			var ok := true
			for y in range(cc.y - n, cc.y + n + 1):
				for x in range(cc.x - n, cc.x + n + 1):
					if s.terrain[s.idx(x, y)] == 3 or (s.occ[s.idx(x, y)] != 0 and s.ents.get(s.occ[s.idx(x, y)], {}).get("k", "") == "b"):
						ok = false
			if ok:
				for y in range(cc.y - n, cc.y + n + 1):
					for x in range(cc.x - n, cc.x + n + 1):
						var o: int = s.occ[s.idx(x, y)]
						if o != 0 and s.ents.has(o) and s.ents[o].k == "r":
							s.kill(s.ents[o])
				return cc
	return best


func _shot(name: String) -> void:
	if OS.get_environment("OUT") == "":
		return
	g.cam.position = g.iso(c.x + 0.5, c.y + 0.5)
	g.zoom_level = 1.6
	g._apply_zoom()
	for i in 4:
		await frame(g)
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [OS.get_environment("OUT"), name])
