extends "res://tests/kit.gd"
## Winter hunger, starvation deaths, eating the dead after a long famine, firewood for heat.

func _ready() -> void:
	var plist := [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": ""}]
	var s := Sim.new(Mods.data, plist, 5, {"map": "plains", "size": "small"})
	s.season_ticks = 1200
	var p: Dictionary = s.players[0]
	var eat0 := s.pstat(0, "unit:villager", "upkeep", 0.0)
	var sol0 := s.pstat(0, "unit:spearman", "upkeep", 0.0)
	sim_steps(s, 1200 * 3)
	check(s.season() == "winter", "winter")
	check(absf(s.pstat(0, "unit:villager", "upkeep", 0.0) - eat0 * 1.5) < 0.01, "villagers eat 50%% more in winter (%.2f -> %.2f)" % [eat0, s.pstat(0, "unit:villager", "upkeep", 0.0)])
	check(absf(s.pstat(0, "unit:spearman", "upkeep", 0.0) - sol0 * 1.2) < 0.01, "soldiers 20% more")
	# firewood: homes burn wood; with none, homes don't warm anyone
	var st: Vector2i = s.start_tiles[0]
	var at := find_spot(s, 0, "town_center", st, 0)
	var tc := s.spawn_building(0, "town_center", at.x, at.y, true)
	at = find_spot(s, 0, "house", at, 0, 4)
	s.spawn_building(0, "house", at.x, at.y, true)
	check(s.firewood_per_min(0) == 6.0, "Village Center + house burn 6 wood a minute (%.1f)" % s.firewood_per_min(0))
	p.res.wood = 100
	p.res.food = 5000
	var v := s.spawn_unit(0, "villager", tc.tx + 4, tc.ty + 1)
	sim_steps(s, 600)
	check(p.res.wood == 94, "a minute of winter burned 6 wood (%d left)" % p.res.wood)
	check(not v.get("cold", false), "warm beside a heated home")
	p.res.wood = 0
	sim_steps(s, 70)
	check(p.no_firewood, "out of firewood")
	check(v.get("cold", false), "with no firewood even villagers at home get cold")
	p.res.wood = 200
	sim_steps(s, 70)
	check(not p.no_firewood and not v.get("cold", false), "wood again: fires lit, warm again")
	# starvation: no food, everyone weakens and the weakest die
	p.res.food = 0
	var vils := []
	for k in 6:
		vils.append(s.spawn_unit(0, "villager", tc.tx + 5, tc.ty + k))
	var sp := s.spawn_unit(0, "spearman", tc.tx + 6, tc.ty)
	sim_steps(s, 70)
	check(p.starving, "starving")
	check(not s.ents.has(sp.id) or sp.hp < s.max_hp(sp), "starving: the unpaid soldier goes hungry first")
	var t0 := s.tick
	while s.tick - t0 < 3000 and vils.any(func(u): return s.ents.has(u.id)):
		p.res.food = 0
		sim_steps(s, 10)
	check(vils.all(func(u): return not s.ents.has(u.id)), "villagers starve to death (%d s)" % ((s.tick - t0) / 10))
	while s.tick - t0 < 4200 and int(p.despair_until) <= s.tick:
		p.res.food = 0
		sim_steps(s, 10)
	check(int(p.despair_until) > s.tick, "after a long famine the survivors turned to the dead, and are shaken")
	check(s.pstat(0, "unit:villager", "gather_rate", 1.0) < s.pstat(1, "unit:villager", "gather_rate", 1.0), "shaken villagers work slower")
	# fed again: no more losses
	p.res.food = 5000
	sim_steps(s, 70)
	var h: int = sp.hp if s.ents.has(sp.id) else -1
	sim_steps(s, 120)
	check(not p.starving and (h < 0 or sp.hp >= h), "fed again: no more losses")
	# a long famine: the hungriest villager hunts down another, kills them and eats
	var s2 := Sim.new(Mods.data, plist, 9, {"map": "plains", "size": "small", "seasons": "off"})
	var q: Dictionary = s2.players[0]
	var st2: Vector2i = s2.start_tiles[0]
	var group := []
	for k in 6:
		var t := s2.nearest_free(st2 + Vector2i(3 + k % 3, 3 + k / 3), 6)
		group.append(s2.spawn_unit(0, "villager", t.x, t.y))
	q.res.food = 0
	sim_steps(s2, 70)
	check(q.starving and not s2.is_desperate(0), "starving, not yet desperate")
	q.starve_since = s2.tick - 95 * Sim.TPS      # skip ahead in the famine
	for k in group:
		k.hp = 25
	group[2].hp = 12                             # the hungriest
	var hunter := {}
	for i in 80:
		q.res.food = 0
		s2.step()
		for gu in group:
			if s2.ents.has(gu.id) and gu.st == "cannibal":
				hunter = gu
		if not hunter.is_empty():
			break
	check(not hunter.is_empty() and hunter.id == group[2].id, "the hungriest villager turns on another")
	if hunter.is_empty():
		finish("hunger_qa")
		return
	var prey := s2.ent(hunter.get("tgt", 0))
	check(not prey.is_empty() and prey.id != hunter.id and prey.owner == 0, "it goes after one of its own")
	var feasted := false
	for i in 900:
		q.res.food = 0
		s2.step()
		if s2.ents.has(hunter.id) and hunter.st == "feast":
			feasted = true
			check(not hunter.get("body", {}).is_empty(), "the body lies there while it eats")
			break
	check(feasted and not s2.ents.has(prey.id), "the prey was killed and the hunter sits down to eat")
	var food0: int = q.res.food
	sim_steps(s2, 90)
	check(hunter.st != "feast" and q.res.food >= food0 + 20, "after eating: +25 food (%d -> %d)" % [food0, q.res.food])
	check(int(q.despair_until) > s2.tick, "and everyone is shaken")
	# an order stops a hunter
	q.res.food = 0
	sim_steps(s2, 70)
	q.starve_since = s2.tick - 95 * Sim.TPS
	q.next_hunt = 0
	var h2 := {}
	for i in 80:
		q.res.food = 0
		s2.step()
		for gu in group:
			if s2.ents.has(gu.id) and gu.st == "cannibal":
				h2 = gu
		if not h2.is_empty():
			break
	check(not h2.is_empty(), "hungry again: a second hunter")
	if not h2.is_empty():
		s2.apply_cmd(-1, {"t": "move", "ids": [h2.id], "x": st2.x, "y": st2.y})
		check(h2.st == "move", "an order snaps a hunter out of it")
	finish("hunger_qa")
