extends Node
## Walls, gates, towers on walls, upgrades, breaking through.
## xvfb-run godot --path . res://tests/suite/wall_qa.tscn

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func free_area(s: Sim, near: Vector2i, n: int) -> Vector2i:
	for r in range(2, 30):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if s.area_free(near.x + dx, near.y + dy, n):
					return Vector2i(near.x + dx, near.y + dy)
	return Vector2i(-1, -1)


func run(s: Sim, ticks: int) -> void:
	for i in ticks:
		s.step()


func _ready() -> void:
	# line tiles: 4-connected, from a to b
	var lt: Array = load("res://scripts/game/game.gd").line_tiles(Vector2i(0, 0), Vector2i(5, 3))
	var conn := true
	for i in range(1, lt.size()):
		var d: Vector2i = lt[i] - lt[i - 1]
		if absi(d.x) + absi(d.y) != 1:
			conn = false
	ok(conn and lt[0] == Vector2i(0, 0) and lt[-1] == Vector2i(5, 3) and lt.size() == 9, "wall line is 4-connected end to end (%s)" % [lt])

	var plist := []
	for k in 3:
		plist.append({"peer": -1 - k, "name": "p%d" % k, "civ": "", "team": [1, 1, 2][k]})
	var s := Sim.new(Mods.data, plist, 11, {"map": "plains", "size": "large"})
	var p0: Dictionary = s.players[0]
	for r in s.resources():
		p0.res[r] = 5000
	s.players[2].res.wood = 5000
	var st: Vector2i = s.start_tiles[0]
	# an 8x8 clear area for a walled yard
	var o := Vector2i(-1, -1)
	for r in range(4, 40):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if o.x < 0 and s.area_free(st.x + dx, st.y + dy, 14):     # (room to walk round it too)
					o = Vector2i(st.x + dx + 3, st.y + dy + 3)
	ok(o.x >= 0, "room for a yard")
	# clear the trees and bushes right round it, so the way in and out doesn't hang on the map's layout
	for id in s.order.duplicate():
		var r: Dictionary = s.ents.get(id, {})
		if not r.is_empty() and r.k == "r" and r.tx >= o.x - 6 and r.tx <= o.x + 13 and r.ty >= o.y - 6 and r.ty <= o.y + 13:
			s.kill(r)
	var vils := []
	for k in 4:
		vils.append(s.spawn_unit(0, "villager", o.x - 2, o.y + k))
	var ids := vils.map(func(v): return v.id)
	# the four sides of the ring, as two-click lines
	var ring := []
	var corners := [o, o + Vector2i(7, 0), o + Vector2i(7, 7), o + Vector2i(0, 7), o]
	for k in 4:
		var seg: Array = load("res://scripts/game/game.gd").line_tiles(corners[k], corners[k + 1])
		ring.append_array(seg.map(func(t): return [t.x, t.y]))
	var wood0: int = p0.res.wood
	s.apply_cmd(-1, {"t": "wall", "ids": ids, "b": "palisade", "pts": ring})
	var pieces := s.buildings_of(0).filter(func(id): return s.ents[id].type == "palisade")
	ok(pieces.size() == 28, "28 palisade pieces placed (got %d)" % pieces.size())
	ok(p0.res.wood == wood0 - 28 * 4, "paid 4 wood a piece")
	ok(vils.all(func(v): return v.st == "build" and v.bq.size() == 27), "every villager has the whole wall to build")
	var t0 := s.tick
	run(s, 1500)
	var done := pieces.filter(func(id): return s.ents.has(id) and s.ents[id].done).size()
	ok(done == 28, "the villagers finish the whole wall (%d/28 in %d s)" % [done, (s.tick - t0) / 10])
	# placing again on the same tiles does nothing
	s.apply_cmd(-1, {"t": "wall", "ids": ids, "b": "palisade", "pts": ring.slice(0, 5)})
	ok(s.buildings_of(0).filter(func(id): return s.ents[id].type == "palisade").size() == 28, "no double walls")

	# walls block: an enemy outside can't path inside
	var inside := o + Vector2i(3, 3)
	var outside := s.nearest_free(o + Vector2i(-3, 3))     # (open ground just outside the yard)
	var foe := s.spawn_unit(2, "spearman", outside.x, outside.y)
	s.set_path(foe, inside)
	var end: Vector2i = foe.path[-1] if foe.path.size() > 0 else Vector2i(-99, -99)
	ok(end != inside, "enemy can't find a way into the walled yard")
	var mine := s.spawn_unit(0, "spearman", outside.x, outside.y + 1)
	s.set_path(mine, inside)
	ok(mine.path.is_empty() or mine.path[-1] != inside, "a closed wall keeps me out too (no gate yet)")

	s.kill(foe)      # (out of the way while the gate goes up, or my soldier stops to fight it)
	# a gate built into the wall: my units and my ally's pass, enemies don't
	var gate_t := o + Vector2i(0, 3)
	ok(s.can_place(0, "wood_gate", gate_t.x, gate_t.y), "gate can go onto my wall")
	ok(not s.can_place(2, "wood_gate", gate_t.x, gate_t.y), "not onto someone else's wall")
	s.apply_cmd(-1, {"t": "build", "ids": ids, "b": "wood_gate", "x": gate_t.x, "y": gate_t.y})
	var g := s.ent(s.occ[s.idx(gate_t.x, gate_t.y)])
	ok(g.type == "wood_gate", "the wall piece was replaced by a gate")
	run(s, 400)
	ok(g.done, "gate finished")
	# gates are two tiles wide, along the wall
	var mate := s.ent(int(g.get("pair", 0)))
	ok(not mate.is_empty() and mate.type == "wood_gate", "the gate is two tiles wide")
	ok(not mate.is_empty() and mate.tx == g.tx and absi(mate.ty - g.ty) == 1, "both halves run along the wall")
	ok(not mate.is_empty() and mate.done, "both halves finished together")
	ok(s.buildings_of(0).filter(func(id): return s.ents[id].type == "wood_gate").size() == 2, "it's one gate in two halves")
	s.set_path(mine, inside)
	ok(mine.path.size() > 0 and mine.path[-1] == inside, "my soldier walks in through my gate")
	var ally := s.spawn_unit(1, "spearman", outside.x, outside.y - 1)
	s.set_path(ally, inside)
	ok(ally.path.size() > 0 and ally.path[-1] == inside, "my ally walks in through my gate")
	foe = s.spawn_unit(2, "spearman", outside.x, outside.y)
	s.set_path(foe, inside)
	ok(foe.path.is_empty() or foe.path[-1] != inside, "the enemy still can't get in")
	s.kill(foe)
	# actually walking through
	s.apply_cmd(-1, {"t": "move", "ids": [mine.id], "x": inside.x, "y": inside.y})
	run(s, 200)
	ok(s.tile_of(mine) == inside, "my soldier really gets inside (at %s)" % [s.tile_of(mine)])

	# a tower on the wall
	var tw_t := o + Vector2i(7, 0)
	s.apply_cmd(-1, {"t": "build", "ids": ids, "b": "wood_tower", "x": tw_t.x, "y": tw_t.y})
	var tw := s.ent(s.occ[s.idx(tw_t.x, tw_t.y)])
	ok(tw.type == "wood_tower", "watchtower built on the wall corner")
	run(s, 400)
	ok(tw.done and s.stat(tw, "attack") > 0, "wooden watchtower finished and armed")

	# upgrades: one piece, then the whole wall at once
	var pc := s.ent(pieces[1])
	pc.hp = s.max_hp(pc) / 2
	var br0: int = p0.res.bricks
	s.apply_cmd(-1, {"t": "upgrade", "ids": [pc.id]})
	ok(p0.res.bricks == br0 - 6 and pc.queue.size() == 1, "upgrade costs 6 bricks and takes time")
	run(s, 70)
	ok(pc.type == "brick_wall", "palisade became a brick wall")
	ok(absi(pc.hp - s.max_hp(pc) / 2) <= 2, "kept its damage (half health: %d/%d)" % [pc.hp, s.max_hp(pc)])
	var all_ids := s.buildings_of(0).filter(func(id): return s.bdef(s.ents[id]).has("upgrade"))
	s.apply_cmd(-1, {"t": "upgrade", "ids": all_ids})
	run(s, 200)
	var left := s.buildings_of(0).filter(func(id): return s.ents[id].type in ["palisade", "wood_gate", "wood_tower"]).size()
	ok(left == 0, "the whole wall upgraded to brick (%d wooden left)" % left)
	ok(s.ents[g.id].type == "brick_gate" and s.ents[tw.id].type == "watchtower", "gate and tower upgraded too")
	ok(s.ents[mate.id].type == "brick_gate", "both halves of the gate upgraded")
	ok(p0.res.bricks >= 0, "gate paid for once")
	s.set_path(mine, outside)
	ok(mine.path.size() > 0 and mine.path[-1] == outside, "the brick gate still lets me out")

	# a gate on open ground, turned either way; and taking out one half brings the whole gate down
	var free_g := o + Vector2i(12, 2)
	p0.res.wood += 200
	s.apply_cmd(-1, {"t": "build", "ids": ids, "b": "wood_gate", "x": free_g.x, "y": free_g.y, "r": 1})
	var fg := s.ent(s.occ[s.idx(free_g.x, free_g.y)])
	var fm := s.ent(int(fg.get("pair", 0)))
	ok(not fm.is_empty() and fm.tx == fg.tx, "turned gate on open ground runs along y")
	s.kill(fm)
	ok(not s.ents.has(fg.id), "one half destroyed: the whole gate falls")

	# enemies ordered at something inside break through the wall
	var house := s.spawn_building(0, "house", o.x + 3, o.y + 3, true)
	ok(not house.is_empty(), "house inside the yard")
	var raiders := []
	for k in 4:
		raiders.append(s.spawn_unit(2, "axeman", o.x - 3, o.y + 1 + k))
	s.apply_cmd(-3, {"t": "attack", "ids": raiders.map(func(u): return u.id), "tgt": house.id})
	var hit_wall := false
	for i in 900:
		s.step()
		for u in raiders:
			if s.ents.has(u.id) and s.bdef(s.ent(u.tgt)).get("wall", false) if not s.ent(u.tgt).is_empty() and s.ent(u.tgt).k == "b" else false:
				hit_wall = true
	ok(hit_wall, "raiders attack the wall that's in their way")
	# make a hole: a raider gets in and goes back to the house (the tower is taken down first, and
	# fresh raiders sent if the tower got the first lot: what's tested here is the way in)
	if s.ents.has(tw.id):
		s.kill(tw)
	if raiders.all(func(u): return not s.ents.has(u.id)):
		raiders = []
		for k in 4:
			raiders.append(s.spawn_unit(2, "axeman", o.x - 3, o.y + 1 + k))
		s.apply_cmd(-3, {"t": "attack", "ids": raiders.map(func(u): return u.id), "tgt": house.id})
	var hole := o + Vector2i(0, 1)
	var wp := s.ent(s.occ[s.idx(hole.x, hole.y)])
	if not wp.is_empty() and wp.k == "b":
		s.kill(wp)
	var hurt := false
	for i in 900:
		s.step()
		if not s.ents.has(house.id) or house.hp < s.max_hp(house):
			hurt = true
			break
	if not hurt:
		print("  hole ", hole, " walkable ", s.walkable(hole), " o ", o)
		for u in raiders:
			if s.ents.has(u.id):
				print("  raider at ", s.tile_of(u), " st ", u.st, " tgt ", s.ent(u.tgt).get("type", "?"), " path ", u.path.size())
		var rows := []
		for y in range(o.y - 4, o.y + 10):
			var row := ""
			for x in range(o.x - 6, o.x + 10):
				var oc: int = s.occ[s.idx(x, y)]
				row += "~" if s.terrain[s.idx(x, y)] == 3 else ("." if oc == 0 else str(s.ents[oc].k))
			rows.append(row)
		print("\n".join(rows))
	ok(hurt, "through the hole, they go back for the house")

	# can't afford the whole line: as many pieces as you can pay for
	var p2: Dictionary = s.players[2]
	p2.res.wood = 4 * 5
	var v2 := s.spawn_unit(2, "villager", s.start_tiles[2].x, s.start_tiles[2].y)
	var far := free_area(s, s.start_tiles[2], 1)
	var line: Array = load("res://scripts/game/game.gd").line_tiles(far, far + Vector2i(9, 0)).map(func(t): return [t.x, t.y])
	s.apply_cmd(-3, {"t": "wall", "ids": [v2.id], "b": "palisade", "pts": line})
	ok(s.buildings_of(2).filter(func(id): return s.ents[id].type == "palisade").size() == 5, "only the pieces you can afford")
	ok(p2.res.wood == 0, "spent exactly that")

	# ---- archers in a tower
	var s2 := Sim.new(Mods.data, [{"peer": -1, "name": "a", "civ": "", "team": 0}, {"peer": -2, "name": "b", "civ": "", "team": 0}], 5, {"map": "plains", "size": "large"})
	var q0: Dictionary = s2.players[0]
	var base: Vector2i = free_area(s2, s2.start_tiles[0], 3)
	var tw2 := s2.spawn_building(0, "watchtower", base.x + 1, base.y + 1, true)
	var archers := []
	for k in 6:
		archers.append(s2.spawn_unit(0, "archer", base.x - 2, base.y + k))
	var sp := s2.spawn_unit(0, "spearman", base.x - 3, base.y)
	s2.call("_update_pop")
	var pop0: int = q0.pop
	s2.apply_cmd(-1, {"t": "garrison", "ids": archers.map(func(u): return u.id) + [sp.id], "tgt": tw2.id})
	ok(sp.st != "garrison", "spearmen can't go in the tower")
	run(s2, 120)
	ok(tw2.get("garrison", []).size() == 2, "2 archers inside, no more (%d)" % tw2.get("garrison", []).size())
	var outside_n := archers.filter(func(u): return s2.ents.has(u.id)).size()
	ok(outside_n == 4, "the other 4 stay outside")
	s2.call("_update_pop")
	ok(q0.pop == pop0, "archers inside still count as people (%d -> %d)" % [pop0, q0.pop])
	# the tower with archers kills faster than an empty one
	var tw3 := s2.spawn_building(0, "watchtower", base.x + 1, base.y + 12, true)
	if tw3.is_empty():
		var b3 := free_area(s2, base + Vector2i(0, 14), 1)
		tw3 = s2.spawn_building(0, "watchtower", b3.x, b3.y, true)
	var fa := s2.spawn_unit(1, "champion", tw2.tx + 3, tw2.ty)
	var fb := s2.spawn_unit(1, "champion", tw3.tx + 3, tw3.ty)
	var ha: int = fa.hp
	var hb: int = fb.hp
	fa.st = "idle"; fb.st = "idle"
	for i in 60:
		fa.x = (tw2.tx + 3) * Sim.M + 500; fa.y = tw2.ty * Sim.M + 500; fa.st = "idle"
		fb.x = (tw3.tx + 3) * Sim.M + 500; fb.y = tw3.ty * Sim.M + 500; fb.st = "idle"
		s2.step()
	var da: int = ha - (fa.hp if s2.ents.has(fa.id) else 0)
	var db: int = hb - (fb.hp if s2.ents.has(fb.id) else 0)
	ok(da * 2 > db * 3, "archers inside add their arrows (%d damage vs %d)" % [da, db])
	# ... but only as far as their own bows reach (+1.5 tiles for the height): past that only the tower shoots
	for f in [fa, fb]:
		if s2.ents.has(f.id):
			s2.kill(f)
	var ga := s2.spawn_unit(1, "champion", tw2.tx + 8, tw2.ty)
	var t_far: int = s2.tick
	for i in 60:
		ga.x = (tw2.tx + 8) * Sim.M; ga.y = tw2.ty * Sim.M + 500; ga.st = "idle"
		s2.step()
	ok(tw2.garrison.all(func(u): return int(u.get("act_tick", -1)) < t_far), "archers inside don't shoot past their own range + 1.5")
	if s2.ents.has(ga.id):
		s2.kill(ga)
	ga = s2.spawn_unit(1, "champion", tw2.tx + 4, tw2.ty)
	t_far = s2.tick
	for i in 60:
		ga.x = (tw2.tx + 4) * Sim.M; ga.y = tw2.ty * Sim.M + 500; ga.st = "idle"
		s2.step()
	ok(tw2.garrison.any(func(u): return int(u.get("act_tick", -1)) >= t_far), "...and do shoot within it")
	if s2.ents.has(ga.id):
		s2.kill(ga)
	# let one out, then the tower falls and the rest climb out
	var first_id: int = tw2.garrison[0].id
	s2.apply_cmd(-1, {"t": "ungarrison", "b": tw2.id, "u": first_id})
	ok(s2.ents.has(first_id) and tw2.garrison.size() == 1, "one archer let out")
	s2.upgrade_to(tw2, "watchtower")
	s2.kill(tw2)
	ok(archers.filter(func(u): return s2.ents.has(u.id)).size() == 6, "the tower falls, everyone climbs out alive")

	print("wall_qa: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails else 0)
