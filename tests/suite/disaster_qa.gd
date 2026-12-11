extends Node
## Natural disasters: the lobby option, the 10% roll, and what each one does
## (flood, wildfire, locusts, blizzard), plus two computers staying in step with them on.

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func run(s: Sim, n: int) -> void:
	for i in n:
		s.step()


func _plist() -> Array:
	return [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": ""}]


func _ready() -> void:
	var plist := _plist()
	var off := Sim.new(Mods.data, plist, 11, {"map": "river", "size": "medium"})
	ok(not off.disasters_on, "off by default")
	var s := Sim.new(Mods.data, plist, 11, {"map": "river", "size": "medium", "disasters": "on"})
	ok(s.disasters_on, "the lobby option turns them on")
	var noseason := Sim.new(Mods.data, plist, 11, {"map": "river", "size": "medium", "disasters": "on", "seasons": "off"})
	ok(not noseason.disasters_on, "no seasons, no disasters")

	# the roll: about 1 season in 10
	var hits := 0
	for i in 3000:
		s.disaster = {}
		s.call("_roll_disaster")
		if not s.disaster.is_empty():
			hits += 1
			ok(int(s.disaster.end) <= s.tick + s.season_ticks, "it's over before the season ends")
	s.disaster = {}
	ok(hits > 220 and hits < 380, "10%% chance a season (%d of 3000)" % hits)

	# ---- spring: flood
	var vc := _vc(s, 0)
	var farm := _farm_near_water(s)
	ok(not farm.is_empty(), "a farm by the water")
	# a drop-off right by it, so the farmer can bring food in
	var store := {}
	for r in range(2, 12):
		for dy in range(-r, r + 1):
			for dx in [-r, r]:
				if store.is_empty() and s.area_free(farm.tx + dx, farm.ty + dy, 3):
					store = s.spawn_building(0, "town_center", farm.tx + dx, farm.ty + dy, true)
	ok(not store.is_empty(), "a Village Center by the farm")
	var vil := s.spawn_unit(0, "villager", farm.tx - 1, farm.ty)
	s.apply_cmd(-1, {"t": "gather", "ids": [vil.id], "tgt": farm.id})
	run(s, 120)
	var soil0 := int(farm.get("soil", 0))
	s.force_disaster("spring")
	run(s, 2)
	ok(s.disaster.get("active", false) and s.disaster.id == "flood", "a flood starts")
	ok(s.flooded(farm.tx, farm.ty) and int(farm.get("dz", 0)) > s.tick, "the farm by the water is under the flood")
	var walker := s.spawn_unit(0, "villager", farm.tx + 1, farm.ty + 1)
	var dry := s.spawn_unit(0, "villager", vc.tx - 2, vc.ty - 2)
	walker.spd = 0
	dry.spd = 0
	s.apply_cmd(-1, {"t": "move", "ids": [walker.id], "x": farm.tx + 1, "y": farm.ty + 6})
	run(s, 3)
	ok(not s.flooded(walker.x / Sim.M, walker.y / Sim.M) or int(walker.get("spd", 0)) < int(s.stat(walker, "speed", 1) * Sim.M / Sim.TPS), "wading through the flood is slow")
	var c0 := int(vil.carry_n)
	var f0 := int(s.players[0].food_in) + c0
	run(s, 300)
	ok(int(s.players[0].food_in) + int(vil.carry_n) == f0, "the flooded field gives no food (carry %d -> %d)" % [c0, vil.carry_n])
	run(s, int(s.disaster.end) - s.tick + 2)
	ok(s.disaster.is_empty() and s.flood_mask.is_empty(), "the flood ends")
	ok(int(farm.get("soil", 0)) > soil0 or soil0 >= 100, "silt: the soil got better (%d -> %d)" % [soil0, farm.get("soil", 0)])
	run(s, 300)
	ok(int(s.players[0].food_in) + int(vil.carry_n) > f0, "and the field grows again (%s, %s)" % [vil.st, vil.carry_n])

	# ---- summer: wildfire
	var wood0 := _trees(s)
	s.force_disaster("summer")
	run(s, 2)
	ok(s.disaster.get("active", false) and s.disaster.id == "wildfire" and s.disaster.burning.size() == 1, "a wildfire starts in a wood")
	var first: Dictionary = s.ents[s.disaster.burning.keys()[0]]
	var house := {}
	for r in range(1, 3):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if house.is_empty() and s.area_free(first.tx + dx, first.ty + dy, 1):
					house = s.spawn_building(0, "house", first.tx + dx, first.ty + dy, true) if s.area_free(first.tx + dx, first.ty + dy, s.size_of({"k": "b", "type": "house"})) else {}
	var hp0 := int(house.get("hp", 0))
	run(s, 140)
	ok(int(s.disaster.get("lit", 0)) > 1, "it spreads to other trees (%d lit)" % int(s.disaster.get("lit", 0)))
	if not house.is_empty():
		ok(not s.ents.has(house.id) or int(house.hp) < hp0, "a house next to the fire burns (%d -> %d)" % [hp0, house.hp])
	run(s, 900)
	ok(s.disaster.is_empty(), "the fire dies out")
	ok(_trees(s) < wood0 and s.scorch.size() > 0, "trees burned down (%d -> %d), leaving burnt ground" % [wood0, _trees(s)])

	# ---- autumn: locusts
	s.force_disaster("autumn")
	run(s, 2)
	ok(s.disaster.get("active", false) and s.disaster.id == "locusts", "a locust swarm comes")
	var d0 := _swarm_dist(s, farm)
	var hit := false
	for i in 60:
		run(s, 10)
		if int(farm.get("dz", 0)) > s.tick:
			hit = true
	ok(hit, "it reaches a field and stops it growing (start %d tiles away)" % (d0 / Sim.M))
	run(s, int(s.disaster.get("end", s.tick)) - s.tick + 2)
	ok(s.disaster.is_empty(), "the locusts move on")

	# ---- winter: blizzard
	var spd0 := s.pstat(0, "unit:villager", "speed", 1.0)
	s.force_disaster("winter")
	run(s, 2)
	ok(s.disaster.get("active", false) and s.disaster.id == "blizzard", "a blizzard blows")
	ok(absf(s.pstat(0, "unit:villager", "speed", 1.0) - spd0 * 0.7) < 0.01, "everyone walks 30% slower")
	run(s, 600)
	ok(s.disaster.is_empty() and absf(s.pstat(0, "unit:villager", "speed", 1.0) - spd0) < 0.01, "then back to normal")

	# ---- two computers stay in step with disasters on (every season one, for the test)
	var chance: int = Mods.data.game.disasters.chance
	Mods.data.game.disasters.chance = 100
	var a := Sim.new(Mods.data, plist, 23, {"map": "river", "size": "small", "disasters": "on"})
	var b := Sim.new(Mods.data, plist, 23, {"map": "river", "size": "small", "disasters": "on"})
	a.season_ticks = 1200
	b.season_ticks = 1200
	var ai_a := [SimpleAI.new(0, -1, "hard"), SimpleAI.new(1, -2, "hard")]
	var ai_b := [SimpleAI.new(0, -1, "hard"), SimpleAI.new(1, -2, "hard")]
	var same := true
	var seen := {}
	for t in 6000:
		for pair in [[a, ai_a], [b, ai_b]]:
			var sm: Sim = pair[0]
			if (sm.tick + 1) % 10 == 5:
				for ai in pair[1]:
					for c in ai.think(sm):
						sm.apply_cmd(ai.peer, c)
			sm.step()
		if a.disaster.get("active", false):
			seen[a.disaster.id] = true
		if t % 100 == 0 and a.checksum() != b.checksum():
			same = false
	Mods.data.game.disasters.chance = chance
	ok(same, "both computers agree the whole way")
	ok(seen.size() == 4, "all four disasters came (%s)" % [seen.keys()])

	print("disaster_qa: %d passed, %d failed" % [passes, fails])
	get_tree().quit()


## Where the player started (the game begins with a Leader, not a Village Center).
func _vc(s: Sim, slot: int) -> Dictionary:
	var t: Vector2i = s.start_tiles[slot]
	return {"tx": t.x, "ty": t.y}


func _trees(s: Sim) -> int:
	var n := 0
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "r" and e.rtype == "wood":
			n += 1
	return n


func _swarm_dist(s: Sim, f: Dictionary) -> int:
	var c := s.center_milli(f)
	return absi(c.x - int(s.disaster.x)) + absi(c.y - int(s.disaster.y))


## A farm on land 1-2 tiles from water, near player 0's town.
func _farm_near_water(s: Sim) -> Dictionary:
	var n: int = s.size_of({"k": "b", "type": "farm"})
	var vc := _vc(s, 0)
	var best := {}
	var best_d := 1 << 30
	for y in range(2, s.N - n - 2):
		for x in range(2, s.N - n - 2):
			if not s.area_free(x, y, n):
				continue
			var near := false
			for yy in range(y - 1, y + n + 1):
				for xx in range(x - 1, x + n + 1):
					if s.terrain[s.idx(xx, yy)] == 3:
						near = true
			if not near:
				continue
			var d := absi(x - vc.tx) + absi(y - vc.ty)
			if d < best_d:
				best_d = d
				best = {"x": x, "y": y}
	if best.is_empty():
		return {}
	return s.spawn_building(0, "farm", best.x, best.y, true)
