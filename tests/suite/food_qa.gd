extends Node
## Food economy: how much a farm really brings in, a gazelle's food and hides, and whether the
## computer players keep themselves fed.   godot --headless --path . res://tests/suite/food_qa.tscn

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func free_spot(s: Sim, slot: int, type: String, near: Vector2i) -> Vector2i:
	var n := int(s.D.buildings[type].get("size", 1))
	for r in range(3, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var x := near.x + dx
				var y := near.y + dy
				if s.can_place(slot, type, x, y) and s.area_free(x - 1, y - 1, n + 2):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


## One villager farming a field 2 tiles from the Village Center for `minutes` (spring, no upgrades).
func farm_rate(soil: int, minutes: int) -> float:
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 5)
	s.season_ticks = 0      # seasons off: plain farm speed
	var st: Vector2i = s.start_tiles[0]
	var tc := s.spawn_building(0, "town_center", st.x, st.y, true)
	var fp := free_spot(s, 0, "farm", Vector2i(st.x + 4, st.y))
	var f := s.spawn_building(0, "farm", fp.x, fp.y, true)
	f.soil = soil
	var v := {}
	for id in s.order:
		if s.ents[id].k == "u" and s.ents[id].type == "villager" and s.ents[id].owner == 0:
			v = s.ents[id]
			break
	s.apply_cmd(1, {"t": "gather", "ids": [v.id], "tgt": f.id})
	for i in 300:
		s.step()
	var f0: int = s.players[0].res.food
	var eaten0: int = s.players[0].get("food_eaten", 0)
	for i in minutes * 60 * Sim.TPS:
		s.step()
	var got: int = s.players[0].res.food - f0 + int(s.players[0].get("food_eaten", 0)) - eaten0
	return float(got) / minutes


func _ready() -> void:
	var avg := farm_rate(50, 5)
	var rich := farm_rate(100, 5)
	var poor := farm_rate(0, 5)
	print("one farmer, food a minute: poor soil %.0f, average %.0f, rich %.0f" % [poor, avg, rich])
	ok(avg >= 14 and avg <= 24, "a farm on average soil brings in about 20 food a minute (%.0f; it was about 50)" % avg)
	ok(rich > avg and avg > poor and poor > 0, "soil still matters")
	var vil_upkeep := float(Mods.data.units.villager.get("upkeep", 3))
	print("  -> one average farm feeds about %.1f villagers (they eat %d a minute)" % [avg / vil_upkeep, int(vil_upkeep)])
	ok(int(Mods.data.resources.gazelle.amount) == 15, "a gazelle is 15 food")

	# a hunter brings a whole gazelle home: 15 food and 8 leather (1 leather per 2 food, rounded up each load)
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 9)
	var st: Vector2i = s.start_tiles[0]
	s.spawn_building(0, "town_center", st.x, st.y, true)
	for id in s.order.duplicate():     # no other food: just the one gazelle (a hunter moves on to the next food)
		if s.ents.has(id) and s.ents[id].k == "r" and s.ents[id].rtype == "food":
			s.kill(s.ents[id])
	for i in 2:
		s.step()
	var gp := s.nearest_free(Vector2i(st.x + 6, st.y + 1))
	var gz := s.spawn_resource("gazelle", gp.x, gp.y)
	var hunter := {}
	for id in s.order:
		if s.ents[id].k == "u" and s.ents[id].type == "villager" and s.ents[id].owner == 0:
			hunter = s.ents[id]
			break
	var food0: int = s.players[0].res.food
	var ate0: int = s.players[0].get("food_eaten", 0)
	var leather0: int = s.players[0].res.get("leather", 0)
	s.apply_cmd(1, {"t": "gather", "ids": [hunter.id], "tgt": gz.id})
	for i in 1200:
		s.step()
		if not s.ents.has(gz.id) and hunter.carry_n == 0:
			break
	var gained: int = s.players[0].res.food - food0 + int(s.players[0].get("food_eaten", 0)) - ate0
	var hides: int = s.players[0].res.get("leather", 0) - leather0
	ok(not s.ents.has(gz.id), "the gazelle is used up")
	ok(gained == 15, "a gazelle brings in 15 food (%d)" % gained)
	ok(int(Mods.data.game.leather_per_food) == 2 and hides == 8, "...and 8 leather (%d)" % hides)
	# a load that's part gazelle, part berries still brings its hides home
	var bp := s.nearest_free(Vector2i(gp.x + 2, gp.y))
	var bush := s.spawn_resource("bush", bp.x, bp.y)
	var gz2 := s.spawn_resource("gazelle", gp.x, gp.y + 2)
	leather0 = s.players[0].res.get("leather", 0)
	s.apply_cmd(1, {"t": "gather", "ids": [hunter.id], "tgt": gz2.id})
	for i in 1500:
		s.step()
		if not s.ents.has(gz2.id) and hunter.carry_n == 0 and hunter.get("tgt", 0) == bush.id:
			break
	ok(s.players[0].res.get("leather", 0) - leather0 == 8, "a load topped up with berries still brings the gazelle's hides (%d leather)" % (s.players[0].res.get("leather", 0) - leather0))

	# the computer players feed themselves
	var plist := [{"peer": -2, "name": "AI A", "civ": "hittites"}, {"peer": -1, "name": "AI B", "civ": "egyptians"}]
	var m := Sim.new(Mods.data, plist, 12345)
	var ais := [SimpleAI.new(0, -2), SimpleAI.new(1, -1)]
	var starved := [0, 0]
	var peak := [0, 0]
	for t in 15000:
		if (m.tick + 1) % 10 == 5:
			for ai in ais:
				for c in ai.think(m):
					m.apply_cmd(ai.peer, c)
		if (m.tick + 1) % 10 == 7:
			for ai in ais:
				for c in ai.defend(m):
					m.apply_cmd(ai.peer, c)
		m.step()
		if m.tick % 10 == 0:
			for p in 2:
				peak[p] = maxi(peak[p], int(m.players[p].pop))
				# (a side being wiped out in a war - under half its peak people left - starves as its farms burn: not counted)
				if m.players[p].get("starving", false) and int(m.players[p].pop) * 2 >= peak[p]:
					starved[p] += 1
		if m.tick % 3000 == 0:
			var line := "min %d:" % (m.tick / 600)
			for p in 2:
				var fa := 0
				for id in m.buildings_of(p):
					if m.ents[id].type == "farm":
						fa += 1
				line += "  P%d pop %d food %d farms %d starving %ds" % [p, m.players[p].pop, m.players[p].res.food, fa, starved[p]]
			print(line)
		if m.winner != -2:
			break
	for p in 2:
		var pl: Dictionary = m.players[p]
		print("  P%d: civilization %s, %d upgrades: %s  (research left %d)" % [p, pl.civ, pl.techs.size(), ", ".join(pl.techs.keys()), int(pl.res.get("research", 0))])
		# (a match won early gives neither side the full 25 minutes to earn research)
		var early: bool = pl.pop <= 0 or m.tick < 20 * 600
		ok(pl.techs.size() >= (3 if early else 5), "computer player %d buys upgrades with research points (%d%s)" % [p, pl.techs.size(), ", match over at minute %d" % (m.tick / 600) if early else ""])
		ok(pl.civ != str(Mods.data.game.get("start_civ", "")) or not pl.alive, "computer player %d founds a civilization (%s)" % [p, pl.civ])
	for p in 2:
		ok(starved[p] < 120, "computer player %d is never starving for long over 25 min (%d s in total)" % [p, starved[p]])
		ok(peak[p] >= 25, "computer player %d grows past 25 people (peak %d)" % [p, peak[p]])
	print("food_qa: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
	get_tree().quit(1 if fails else 0)
