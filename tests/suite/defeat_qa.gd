extends Node
## A town that has lost every villager and can't make another is defeated; one that can still train
## (or trade at its Market for the one thing it's short of) carries on.

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func spot(s: Sim, slot: int, type: String, near: Vector2i) -> Vector2i:
	var n := int(s.D.buildings[type].get("size", 1))
	for r in range(3, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.can_place(slot, type, near.x + dx, near.y + dy) \
						and s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return near + Vector2i(dx, dy)
	return Vector2i(-1, -1)


## A fresh match: player 0 has founded a Village Center, kept a soldier, lost every villager.
func setup(res: Dictionary, market: bool) -> Sim:
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "Matt", "civ": "wanderers"}, {"peer": -1, "name": "AI", "civ": "wanderers"}], 21)
	var st: Vector2i = s.start_tiles[0]
	var p := spot(s, 0, "town_center", st)
	s.spawn_building(0, "town_center", p.x, p.y, true)
	if market:
		# (placed straight away: a Market normally needs an upgrade first)
		var m := spot(s, 0, "house", st + Vector2i(9, 0))
		s.spawn_building(0, "market", m.x, m.y, true)
	# the other player founds too, so the match isn't over for them either
	var p1 := spot(s, 1, "town_center", s.start_tiles[1])
	s.spawn_building(1, "town_center", p1.x, p1.y, true)
	for id in s.active.duplicate():
		var e: Dictionary = s.ents[id]
		if e.owner == 0 and e.k == "u":
			s.kill(e)
	s.spawn_unit(0, "spearman", st.x + 3, st.y + 3)
	for k in 3:
		s.step()
	s.players[0].res = res.duplicate()
	s._check_victory()
	if market and not s.has_market(0):
		print("FAIL: (test setup) the Market wasn't placed")
	return s


func _ready() -> void:
	var cost: Dictionary = Mods.data.units.villager.get("cost", {})
	print("a villager costs ", cost)
	var rich := {"food": 500, "wood": 0, "clay": 0, "metal": 0}
	var poor := {"food": 0, "wood": 0, "clay": 0, "metal": 0}
	var s := setup(rich, false)
	ok(s.players[0].alive, "no villagers but food for one: still in the game")
	s = setup(poor, false)
	ok(not s.players[0].alive, "no villagers and nothing to make one with: defeated")
	var said := false
	for ev in s.events:
		if "no villagers left" in str(ev):
			said = true
	ok(said, "everyone is told why")
	s = setup({"food": 0, "wood": 800, "clay": 0, "metal": 0}, true)
	ok(s.players[0].alive, "no food but wood to sell at their Market: still in the game")
	s = setup({"food": 0, "wood": 800, "clay": 0, "metal": 0}, false)
	ok(not s.players[0].alive, "the same wood with no Market: defeated")
	# a villager still in training keeps them going
	s = setup(rich, false)
	var tc: Dictionary = {}
	for id in s.buildings_of(0):
		if s.ents[id].type == "town_center":
			tc = s.ents[id]
	s.apply_cmd(1, {"t": "train", "b": tc.id, "u": "villager"})
	s.players[0].res = poor.duplicate()
	s._check_victory()
	ok(s.players[0].alive, "a villager in training: still in the game")
	print("DEFEAT QA ", "PASS" if fails == 0 else "FAIL")
	get_tree().quit()
