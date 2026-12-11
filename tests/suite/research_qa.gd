extends Node
## Palaces and World Landmarks: the Palace writes Research, advanced upgrades need it, it can't be traded.

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	var s := Sim.new(Mods.data, [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": ""}], 4, {"map": "plains", "size": "large"})
	var p: Dictionary = s.players[0]
	ok("research" in s.resources() and p.res.research == 5, "Research is a resource, starting at 5 (%d)" % p.res.research)
	var all_cost := true
	for t in Mods.data.techs:
		var rc := int(Mods.data.techs[t].cost.get("research", 0))
		if rc < 1 or rc > 10:
			all_cost = false
	ok(all_cost, "every upgrade costs 1-10 research")
	ok(Mods.data.techs.iron_weapons.cost.research > Mods.data.techs.pottery.cost.research, "valuable upgrades cost more")
	ok(Mods.data.buildings.values().all(func(b): return not b.get("cost", {}).has("research")), "buildings don't cost research")
	ok(Mods.data.units.values().all(func(u): return not u.get("cost", {}).has("research")), "units don't cost research")
	ok(not "research" in s.tradeable(), "the market doesn't deal in research")
	# upgrades cost research points only, and happen at once
	# (the tier-2 Elite upgrades are the exception: they also cost metal, as asked for)
	ok(Mods.data.techs.values().all(func(t): return t.has("upgrades_unit") or t.get("cost", {}).keys() == ["research"]), "every upgrade costs research points only (no materials), except Elite troops")
	ok(Mods.data.techs.values().all(func(t): return not t.has("upgrades_unit") or int(t.get("cost", {}).get("metal", 0)) > 0), "Elite troop upgrades cost metal")
	ok(Mods.data.techs.values().all(func(t): return not t.has("time")), "no upgrade has a research time")
	ok(int(Mods.data.game.civ_unlock_points) == 10, "founding a civilization takes 10 research points spent on upgrades")
	for r in ["food", "wood", "clay", "metal", "bricks", "leather"]:
		p.res[r] = 3000
	var st: Vector2i = s.start_tiles[0]
	var tc := {}
	for r in range(3, 20):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if tc.is_empty() and s.area_free(st.x + dx, st.y + dy, 3):
					tc = s.spawn_building(0, "town_center", st.x + dx, st.y + dy, true)
	# the upgrade needs the Bronze Age
	s.apply_cmd(-1, {"t": "research", "b": tc.id, "tech": "palaces"})
	ok(tc.queue.is_empty(), "Palaces needs the Bronze Age first")
	# the Village Center writes slowly: 1 a minute
	var r_tc: int = p.res.research
	for i in 600:
		s.step()
	ok(p.res.research - r_tc == 1, "a Village Center writes 1 research a minute (%d)" % (p.res.research - r_tc))
	p.techs["bronze_age"] = true
	p.res.research = 40
	s.recompute(0)
	var spot := Vector2i(-1, -1)
	for r in range(5, 30):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if spot.x < 0 and s.area_free(st.x + dx, st.y + dy, 4):
					spot = Vector2i(st.x + dx, st.y + dy)
	ok(not s.can_place(0, "palace", spot.x, spot.y), "no Palace before the upgrade")
	s.apply_cmd(-1, {"t": "research", "b": tc.id, "tech": "palaces"})
	ok(p.techs.has("palaces") and tc.queue.is_empty(), "Palaces researched at the Village Center, at once")
	for i in 420:
		s.step()
	ok(p.techs.has("palaces"), "upgrade done")
	ok(s.can_place(0, "palace", spot.x, spot.y), "now the Palace can be built")
	# no research left, no upgrade
	p.res.research = 0
	s.apply_cmd(-1, {"t": "research", "b": tc.id, "tech": "wheel"})
	ok(tc.queue.is_empty(), "can't research The Wheel with no research")
	var pal := s.spawn_building(0, "palace", spot.x, spot.y, true)
	ok(not pal.is_empty(), "Palace built")
	ok(s.count_of(0, "palace") == 1, "one palace")
	var far := Vector2i(-1, -1)
	for r in range(12, 40):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if far.x < 0 and s.area_free(st.x + dx, st.y + dy, 4):
					far = Vector2i(st.x + dx, st.y + dy)
	ok(not s.can_place(0, "palace", far.x, far.y), "only one Palace per player")
	var r0: int = p.res.research
	for i in 600:
		s.step()
	ok(p.res.research - r0 == 3, "Village Center + Palace: 1 + 2 = 3 a minute (%d)" % (p.res.research - r0))
	# scholars: villagers inside the Palace
	var vs := []
	for k in 6:
		vs.append(s.spawn_unit(0, "villager", spot.x - 1, spot.y + k % 4))
	var sp := s.spawn_unit(0, "spearman", spot.x - 2, spot.y)
	s.apply_cmd(-1, {"t": "garrison", "ids": vs.map(func(v): return v.id) + [sp.id], "tgt": pal.id})
	for i in 150:
		s.step()
	ok(pal.get("garrison", []).size() == 5, "5 villagers work inside, no more (%d)" % pal.get("garrison", []).size())
	ok(sp.st != "garrison" and s.ents.has(sp.id), "soldiers can't be scholars")
	var r1: int = p.res.research
	for i in 600:
		s.step()
	ok(p.res.research - r1 == 8, "full Palace: 1 + 2 + 5x1 = 8 a minute (%d)" % (p.res.research - r1))
	s.apply_cmd(-1, {"t": "ungarrison", "b": pal.id})
	ok(pal.garrison.is_empty() and vs.all(func(v): return s.ents.has(v.id)), "everyone comes back out")
	s.apply_cmd(-1, {"t": "research", "b": tc.id, "tech": "wheel"})
	ok(p.techs.has("wheel"), "with research banked, The Wheel can be researched (at once)")
	# can't be traded or given away
	s.spawn_building(0, "market", far.x, far.y, true)
	var rr: int = p.res.research
	var r1b: int = s.players[1].res.research
	s.apply_cmd(-1, {"t": "trade", "give": "research", "get": "food", "n": 50})
	s.apply_cmd(-1, {"t": "send", "to": 1, "r": "research", "n": 50})
	ok(p.res.research == rr and s.players[1].res.research == r1b, "research can't be sold or sent")
	# an upgrade with no materials at all: only the points go, and it works straight away
	for r in ["food", "wood", "clay", "metal", "bricks", "leather"]:
		p.res[r] = 0
	p.res.research = 3
	var tp0: int = p.tech_points
	var gather0: float = s.pstat(0, "unit:villager", "gather_rate")
	s.apply_cmd(-1, {"t": "research", "b": tc.id, "tech": "tools"})
	ok(p.techs.has("tools") and p.res.research == 1, "Better Tools with no materials: just 2 research points (left %d)" % p.res.research)
	ok(s.pstat(0, "unit:villager", "gather_rate") > gather0, "...and villagers gather faster that same moment")
	ok(p.res.food == 0 and p.res.wood == 0 and p.res.clay == 0 and p.res.metal == 0, "no food, wood, clay or metal spent")
	ok(p.tech_points == tp0 + 2, "the 2 points count towards founding a civilization (%d)" % (p.tech_points - tp0))
	s.apply_cmd(-1, {"t": "research", "b": tc.id, "tech": "irrigation"})
	ok(not p.techs.has("irrigation") and p.res.research == 1, "not enough points: nothing happens")
	print("research_qa: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails else 0)
