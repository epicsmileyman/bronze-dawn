extends "res://tests/kit.gd"
## Wild animals and fishing: food by size, big game taking several spears, boars and aurochs charging
## the hunter who wounds them (and calming down), fish shoals off the shore worked from the bank, and
## every map type getting its own animals.   godot --headless --path . res://tests/suite/animals_qa.tscn

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


func new_sim(seed_v: int, map := "river") -> Sim:
	return two_sides(seed_v, {"map": map})


func villager(s: Sim) -> Dictionary:
	return units_of(s, 0, "villager")[0]


func clear_food(s: Sim) -> void:
	for id in s.order.duplicate():
		if s.ents.has(id) and s.ents[id].k == "r" and s.ents[id].rtype == "food":
			s.kill(s.ents[id])
	sim_steps(s, 2)


## One villager hunts one animal: returns [food brought home, seconds, villager hp lost, charged?]
func hunt(type: String) -> Array:
	var s := new_sim(9)
	s.season_ticks = 0
	var st: Vector2i = s.start_tiles[0]
	s.spawn_building(0, "town_center", st.x, st.y, true)
	clear_food(s)
	var gp := s.nearest_free(Vector2i(st.x + 7, st.y + 1))
	var a := s.spawn_resource(type, gp.x, gp.y)
	var v := villager(s)
	var hp0: int = v.hp
	var low: int = v.hp
	var charged := false
	var f0: int = s.players[0].res.food
	var e0: int = int(s.players[0].get("food_eaten", 0))
	s.apply_cmd(1, {"t": "gather", "ids": [v.id], "tgt": a.id})
	var t := 0
	while t < 240 * Sim.TPS:
		s.step()
		t += 1
		if a.has("ax"):
			charged = true
		if s.ents.has(v.id):
			low = mini(low, int(v.hp))
		if not s.ents.has(a.id) and v.carry_n == 0:
			break
	return [s.players[0].res.food - f0 + int(s.players[0].get("food_eaten", 0)) - e0, t / Sim.TPS, hp0 - low, charged, s.ents.has(v.id)]


func _ready() -> void:
	var R: Dictionary = Mods.data.resources
	# bigger animals, more food
	var sizes := ["hare", "gazelle", "ostrich", "deer", "boar", "aurochs"]
	for i in sizes.size() - 1:
		check(int(R[sizes[i]].amount) < int(R[sizes[i + 1]].amount), "%s gives less food than %s" % [sizes[i], sizes[i + 1]])
	check(R.boar.has("aggressive") and R.aurochs.has("aggressive") and not R.gazelle.has("aggressive") and not R.deer.has("aggressive"),
		"boars and aurochs fight back, gazelles and deer don't")
	for type in sizes:
		var r := hunt(type)
		print("  %-8s food %3d in %3ds, hunter lost %2d hp, charged: %s" % [type, r[0], r[1], r[2], r[3]])
		check(r[4], "the hunter survives a %s" % type)
		check(r[0] == int(R[type].amount), "a whole %s comes home (%d food)" % [type, r[0]])
		check(r[3] == R[type].has("aggressive"), "%s charges only if it's an aggressive kind" % type)
		if R[type].has("aggressive"):
			check(r[2] > 0, "a %s hurts the hunter" % type)
		else:
			check(r[2] == 0, "a %s doesn't hurt anyone" % type)
	# calming down: wound a boar once, walk away; it goes back to its spot and grazes
	var s := new_sim(4)
	var st: Vector2i = s.start_tiles[0]
	s.spawn_building(0, "town_center", st.x, st.y, true)
	clear_food(s)
	var gp := s.nearest_free(Vector2i(st.x + 7, st.y + 1))
	var boar := s.spawn_resource("boar", gp.x, gp.y)
	var v := villager(s)
	s.apply_cmd(1, {"t": "gather", "ids": [v.id], "tgt": boar.id})
	var t := 0
	while int(boar.hp) == int(R.boar.hp) and t < 60 * Sim.TPS:
		s.step()
		t += 1
	check(boar.has("ax") and int(boar.get("angry", 0)) == v.id, "a wounded boar turns on its hunter")
	s.apply_cmd(1, {"t": "move", "ids": [v.id], "x": st.x - 2, "y": st.y - 2})
	sim_steps(s, 25 * Sim.TPS)
	check(not boar.has("ax") and boar.alive and s.ents.has(boar.id), "left alone, it calms down and goes back to grazing")
	check(s.occ[s.idx(boar.tx, boar.ty)] == boar.id, "and is back on its own spot")
	# a boar whose hunter dies the moment it's wounded (still on its own spot): it just settles down
	var s3 := new_sim(6)
	var st3: Vector2i = s3.start_tiles[0]
	var bp := s3.nearest_free(Vector2i(st3.x + 7, st3.y + 1))
	var b3 := s3.spawn_resource("boar", bp.x, bp.y)
	var h3 := villager(s3)
	s3._wound_beast(b3, h3)
	check(b3.has("ax"), "(a wounded boar, out to charge)")
	s3.kill(h3)
	sim_steps(s3, 30)
	check(not b3.has("ax") and s3.ents.has(b3.id), "its hunter gone before it moved: it calms down on the spot (no error)")
	# fishing
	var fs := new_sim(13, "lakes")
	var fish := []
	for id in fs.order:
		if fs.ents[id].k == "r" and fs.ents[id].type == "fish":
			fish.append(fs.ents[id])
	print("  lakes map: %d fish shoals" % fish.size())
	check(fish.size() >= 10, "a lakes map has fish")
	check(fish.all(func(f): return fs.terrain[fs.idx(f.tx, f.ty)] == 3), "fish are all in the water")
	check(fish.all(func(f): return DIRS.any(func(d): return fs.terrain[fs.idx(f.tx + d.x, f.ty + d.y)] != 3)), "next to the shore")
	# a villager fishes a shoal and brings food home (no hides)
	fs.season_ticks = 0
	var fst: Vector2i = fs.start_tiles[0]
	fs.spawn_building(0, "town_center", fst.x, fst.y, true)
	var fv := villager(fs)
	var best := {}
	var bd := 1 << 30
	for f in fish:
		var d := absi(f.tx - fst.x) + absi(f.ty - fst.y)
		if d < bd:
			bd = d
			best = f
	var food0: int = fs.players[0].res.food
	var hide0: int = int(fs.players[0].res.get("hide", 0))
	fs.apply_cmd(1, {"t": "gather", "ids": [fv.id], "tgt": best.id})
	var got_line := false
	for i in 240 * Sim.TPS:
		fs.step()
		if fv.st == "gather" and fv.tgt == best.id and fv.path.is_empty() and fs.tick - fv.act_tick < 3:
			got_line = true
	check(got_line, "the villager stands on the bank and fishes (shoal %d tiles away)" % bd)
	var gotf: int = fs.players[0].res.food - food0
	print("  fished %d food in 4 minutes" % gotf)
	check(gotf > 0, "fish bring food home")
	check(int(fs.players[0].res.get("hide", 0)) == hide0, "fish have no hides")
	# every map type gets its own animals
	for m in ["river", "desert", "plains", "lakes", "mountains"]:
		var ms := new_sim(21, m)
		var cnt := {}
		for id in ms.order:
			var e: Dictionary = ms.ents[id]
			if e.k == "r" and (R[e.type].get("huntable", false) or R[e.type].get("water", false)):
				cnt[e.type] = int(cnt.get(e.type, 0)) + 1
		print("  %-7s %s" % [m, cnt])
		check(cnt.size() >= 4, "%s has several kinds of animal" % m)
		if m == "desert":
			check(cnt.has("ostrich") and not cnt.has("deer"), "ostriches in the desert, no deer")
		else:
			check(not cnt.has("ostrich"), "no ostriches on %s" % m)
	# determinism with charging animals about
	var cs := []
	for k in 2:
		var d := new_sim(33, "plains")
		var dv := villager(d)
		var ag := {}
		for id in d.order:
			if d.ents[id].k == "r" and d.ents[id].type == "aurochs":
				ag = d.ents[id]
				break
		d.apply_cmd(1, {"t": "gather", "ids": [dv.id], "tgt": ag.id})
		sim_steps(d, 90 * Sim.TPS)
		cs.append(d.checksum())
	check(cs[0] == cs[1], "same game, same result (with an aurochs hunt)")
	# keeps working: when a shoal runs out, the fisher finds more food up to 20 tiles away (not 12)
	for gap in [17, 24]:
		var ks := new_sim(5)
		ks.season_ticks = 0
		var kst: Vector2i = ks.start_tiles[0]
		ks.spawn_building(0, "town_center", kst.x, kst.y, true)
		clear_food(ks)
		var sx := 1 if kst.x < ks.N / 2 else -1     # (toward the middle: starts sit on a circle, some near an edge)
		var b1 := ks.spawn_resource("bush", ks.nearest_free(Vector2i(kst.x + 4 * sx, kst.y)).x, kst.y)
		b1.amount = 2
		var far := ks.nearest_free(Vector2i(kst.x + (4 + gap) * sx, kst.y))
		var b2 := ks.spawn_resource("bush", far.x, far.y)
		var kv := villager(ks)
		ks.apply_cmd(1, {"t": "gather", "ids": [kv.id], "tgt": b1.id})
		sim_steps(ks, 90 * Sim.TPS)
		var moved_on: bool = kv.tgt == b2.id or b2.amount < int(Mods.data.resources.bush.amount)
		check(moved_on == (gap < 20), "a bush %d tiles on: villager %s" % [gap, "keeps going" if gap < 20 else "stops (too far)"])
	_room_for_animals()
	finish("animals_qa")


## Nothing is built on or right beside a live animal (it would stand half on it); walls may run past.
func _room_for_animals() -> void:
	var s := new_sim(9)
	var st: Vector2i = s.start_tiles[0]
	s.spawn_building(0, "town_center", st.x, st.y, true)
	for id in s.order.duplicate():
		if s.ents.has(id) and s.ents[id].k == "r":
			s.kill(s.ents[id])
	s.players[0].res.wood = 5000
	var at := Vector2i(-1, -1)
	for r in range(6, 20):
		for d in DIRS:
			var c: Vector2i = st + d * r
			if at.x < 0 and s.area_free(c.x - 4, c.y - 4, 9):
				at = c
	check(at.x >= 0 and s.can_place(0, "farm", at.x, at.y), "open ground: a farm fits")
	var a := s.spawn_resource("gazelle", at.x - 1, at.y)
	check(not s.can_place(0, "farm", at.x, at.y), "not right beside a gazelle")
	check(not s.can_place(0, "farm", at.x - 1, at.y), "nor on it")
	check(s.can_place(0, "farm", at.x + 1, at.y), "a tile further off it fits")
	check(s.can_place(0, "palisade", at.x - 1, at.y + 1), "a wall may run past it")
	var v := villager(s)
	var n: int = s.count_of(0, "farm")
	s.apply_cmd(1, {"t": "build", "ids": [v.id], "b": "farm", "x": at.x, "y": at.y})
	check(s.count_of(0, "farm") == n, "the order itself is refused too")
	a["alive"] = false
	check(s.can_place(0, "farm", at.x, at.y), "once it is dead it's no bar")
