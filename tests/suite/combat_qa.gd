extends "res://tests/kit.gd"
## Stances (CMB-1) and fighting (CMB-2). PART=1|2. OUT=<prefix> saves pictures.

var peer := 0
var foe := 1


func _ready() -> void:
	await start({"map": OS.get_environment("MAP") if OS.get_environment("MAP") != "" else "plains", "size": "medium"}, 1)
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	foe = 1 if me == 0 else 0
	g.ais.clear()          # (the computer player stays out of it: just these units)
	building("town_center", true)          # (so nobody counts as beaten when their units here fall)
	building("town_center", true, foe)
	g.vision.reveal_all = true
	var part := OS.get_environment("PART")
	if part == "" or part == "1":
		await cmb1()
		real(g)     # (multi-core: the real game is safe to touch again)
	if part == "" or part == "2":
		await cmb2()
		real(g)     # (multi-core: the real game is safe to touch again)
	finish("combat_qa")


## Open ground: a spot with land all round it (trees and rocks there are cleared away).
func _field(n: int) -> Vector2i:
	var st := start_tile()
	var best := st
	for r in range(14, 70):
		for k in 32:
			var a := TAU * k / 32.0
			var c := st + Vector2i(int(cos(a) * r), int(sin(a) * r))
			if not (s.inb(c.x - n, c.y - n) and s.inb(c.x + n, c.y + n)):
				continue
			var ok := true
			for y in range(c.y - n, c.y + n + 1):
				for x in range(c.x - n, c.x + n + 1):
					if s.terrain[s.idx(x, y)] == 3 or (s.occ[s.idx(x, y)] != 0 and s.ents.get(s.occ[s.idx(x, y)], {}).get("k", "") == "b"):
						ok = false
			if ok:
				for y in range(c.y - n, c.y + n + 1):
					for x in range(c.x - n, c.x + n + 1):
						var o: int = s.occ[s.idx(x, y)]
						if o != 0 and s.ents.has(o) and s.ents[o].k == "r":
							s.kill(s.ents[o])
				return c
	return best


func _clear_units(c: Vector2i, n: int) -> void:
	for id in s.active.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if not e.is_empty() and e.k == "u" and absi(s.tile_of(e).x - c.x) <= n + 6 and absi(s.tile_of(e).y - c.y) <= n + 6:
			s.kill(e)


func cmb1() -> void:
	var c := _field(14)
	_clear_units(c, 14)
	# Guard Area: takes on an enemy that comes close, then goes back to its spot
	var g1 := s.spawn_unit(me, "spearman", c.x, c.y)
	s.apply_cmd(peer, {"t": "stance", "ids": [g1.id], "s": "guard"})
	check(str(g1.get("stance", "")) == "guard" and g1.gpt == c, "Guard Area set, guarding where it stands")
	var far := s.spawn_unit(foe, "villager", c.x + 12, c.y)
	run(Sim.TPS * 4)
	check(g1.st != "attack", "an enemy 12 tiles off (outside the guard area) is left alone (%s on #%s %s at %s)" % [g1.st, g1.tgt, s.ents.get(g1.tgt, {}).get("type", "-"), s.tile_of(s.ents.get(g1.tgt, g1))])
	s.kill(far)
	var near := s.spawn_unit(foe, "villager", c.x + 5, c.y + 1)
	var t0 := s.tick
	while s.tick - t0 < Sim.TPS * 40 and s.ents.has(near.id):
		run(10)
	check(not s.ents.has(near.id), "an enemy 5 tiles off is taken on")
	run(Sim.TPS * 10)
	var back := s.tile_of(g1)
	check(maxi(absi(back.x - c.x), absi(back.y - c.y)) <= 1, "then it goes back to its spot (%s, spot %s)" % [back, c])
	# Aggressive: seeks out the closest enemy unit, soldier or villager, far off
	var a1 := s.spawn_unit(me, "axeman" if Mods.data.units.has("axeman") else "spearman", c.x - 3, c.y - 3)
	var toward := Vector2i(signi(s.N / 2 - c.x), signi(s.N / 2 - c.y))
	var pt := c + toward * 16 + Vector2i(-3, -3)
	var prey := s.spawn_unit(foe, "villager", pt.x, pt.y)
	var own := s.spawn_unit(me, "villager", c.x - 3, c.y - 1)
	s.apply_cmd(peer, {"t": "stance", "ids": [a1.id], "s": "aggressive"})
	t0 = s.tick
	while s.tick - t0 < Sim.TPS * 60 and s.ents.has(prey.id):
		run(10)
	check(not s.ents.has(prey.id), "Aggressive: goes over 20 tiles to the closest enemy and takes it on")
	check(s.ents.has(own.id) and own.hp == s.max_hp(own), "never its own side's villagers")
	# stances on a selected group, and they show in the panel
	var grp := []
	for i in 3:
		grp.append(s.spawn_unit(me, "spearman", c.x + i, c.y - 6))
	s.apply_cmd(peer, {"t": "stance", "ids": grp.map(func(u): return u.id), "s": "aggressive"})
	check(grp.all(func(u): return str(u.get("stance", "")) == "aggressive"), "set for a whole group at once")
	sync_view()     # (multi-core: the selection is of what is on screen)
	g.selected = grp.map(func(u): return u.id)
	g.hud._sig = ""
	g.cam.position = g.iso(c.x, c.y - 6)
	for i in 5:
		await frame(g)
	check("Stance: Aggressive" in g.hud.info_detail.text, "the panel shows the stance (%s)" % g.hud.info_detail.text.replace("\n", " | "))
	var btn: Button = null
	for b in g.hud.buttons.get_children():
		if b is Button and str(b.get_meta("stance", "")) == "guard" and not b.is_queued_for_deletion():
			btn = b
	check(btn != null, "with Guard Area and Aggressive buttons")
	if OS.get_environment("OUT") != "":
		get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT") + "_stance.png")
	for u in grp + [g1, a1, own]:
		if s.ents.has(u.id):
			s.kill(u)


## 10 v 10: everyone engages, nobody stands idle with an enemy in reach, targets get shared out,
## archers step back from hand-to-hand fighters, and it's settled.
func cmb2() -> void:
	var c := _field(14)
	_clear_units(c, 14)
	var mine := []
	var theirs := []
	for i in 5:
		mine.append(s.spawn_unit(me, "spearman", c.x - 3, c.y - 4 + i * 2))
		mine.append(s.spawn_unit(me, "archer", c.x - 6, c.y - 4 + i * 2))
		theirs.append(s.spawn_unit(foe, "spearman", c.x + 3, c.y - 4 + i * 2))
		theirs.append(s.spawn_unit(foe, "archer", c.x + 6, c.y - 4 + i * 2))
	var all_u := mine + theirs
	var idle_bad := 0
	var idle_since := {}
	var max_on_one := 0
	var stepped := 0
	var t0 := s.tick
	var shot_taken := false
	while s.tick - t0 < Sim.TPS * 120 and mine.any(func(u): return s.ents.has(u.id)) and theirs.any(func(u): return s.ents.has(u.id)):
		run(5)
		if not shot_taken and s.tick - t0 > Sim.TPS * 4 and OS.get_environment("OUT") != "":
			shot_taken = true
			g.cam.position = g.iso(c.x, c.y)
			for i in 2:
				await frame(g)
			get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT") + "_10v10.png")
		for u in all_u:
			if not s.ents.has(u.id):
				continue
			if int(u.get("kite_at", 0)) > s.tick - 5 and int(u.get("kite_at", 0)) > 0:
				stepped += 1
			if u.st == "idle":
				if not idle_since.has(u.id):
					idle_since[u.id] = s.tick
				var en: Dictionary = s._find_enemy(u, int(s.stat(u, "range", 1) * Sim.M) + 4 * Sim.M, true)
				if not en.is_empty() and en.k == "u" and s.tick - int(idle_since[u.id]) > Sim.TPS * 3 / 2:
					idle_bad += 1
			else:
				idle_since.erase(u.id)
		for k in s.attackers:
			max_on_one = maxi(max_on_one, int(s.attackers[k]))
	var left_m: int = mine.filter(func(u): return s.ents.has(u.id)).size()
	var left_t: int = theirs.filter(func(u): return s.ents.has(u.id)).size()
	check(left_m == 0 or left_t == 0, "the fight is settled within 2 minutes (%d v %d left, %d s)" % [left_m, left_t, (s.tick - t0) / Sim.TPS])
	check(idle_bad == 0, "nobody stood idle with an enemy in reach (%d times)" % idle_bad)
	check(max_on_one <= 5, "targets were shared out (at most %d on one enemy)" % max_on_one)
	# an archer with a spearman on it steps back between shots
	var c2 := _field(8)
	_clear_units(c2, 8)
	var ar := s.spawn_unit(me, "archer", c2.x, c2.y)
	var sp := s.spawn_unit(foe, "spearman", c2.x + 1, c2.y)
	sp.st = "attack"
	sp.tgt = ar.id
	ar.st = "attack"
	ar.tgt = sp.id
	var moved := 0
	var last := s.tile_of(ar)
	var t1 := s.tick
	while s.tick - t1 < Sim.TPS * 12 and s.ents.has(ar.id) and s.ents.has(sp.id):
		run(2)
		if s.ents.has(ar.id) and s.tile_of(ar) != last:
			moved += 1
			last = s.tile_of(ar)
	check(moved > 0 or stepped > 0, "an archer steps back from a spearman on it (moved %d times)" % moved)
