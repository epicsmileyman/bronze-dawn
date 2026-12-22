extends "res://tests/kit.gd"
## A town that has lost every villager is never out while its Village Center stands: if it can't train
## one (or trade at its Market for the one thing it's short of) the Village Center gives a free villager
## every 60 s. Losing the Village Center is the end.

## A fresh match: player 0 has founded a Village Center, kept a soldier, lost every villager.
func setup(res: Dictionary, market: bool) -> Sim:
	var s := two_sides(21)
	var st: Vector2i = s.start_tiles[0]
	var p := find_spot(s, 0, "town_center", st)
	s.spawn_building(0, "town_center", p.x, p.y, true)
	if market:
		# (placed straight away: a Market normally needs an upgrade first)
		var m := find_spot(s, 0, "house", st + Vector2i(9, 0))
		s.spawn_building(0, "market", m.x, m.y, true)
	# the other player founds too, so the match isn't over for them either
	var p1 := find_spot(s, 1, "town_center", s.start_tiles[1])
	s.spawn_building(1, "town_center", p1.x, p1.y, true)
	for id in s.active.duplicate():
		var e: Dictionary = s.ents[id]
		if e.owner == 0 and e.k == "u":
			s.kill(e)
	s.spawn_unit(0, "spearman", st.x + 3, st.y + 3)
	sim_steps(s, 3)
	s.players[0].res = res.duplicate()
	s._check_victory()
	check(s.has_market(0) == market, "(test setup) a Market only when asked for")
	return s


func _ready() -> void:
	var rich := {"food": 500, "wood": 0, "clay": 0, "metal": 0}
	var poor := {"food": 0, "wood": 0, "clay": 0, "metal": 0}
	var s := setup(rich, false)
	check(s.players[0].alive, "no villagers but food for one: still in the game")
	s = setup(poor, false)
	check(s.players[0].alive, "no villagers and nothing to make one with, but the Village Center stands: still in")
	sim_steps(s, 61 * Sim.TPS)
	var vils := units_of(s, 0, "villager").size()
	check(s.players[0].alive and vils == 1, "...and the Village Center calls in a free villager within 60 s (%d)" % vils)
	check(s.events.any(func(ev): return "called in a new one" in str(ev)), "the player is told")
	s = setup({"food": 0, "wood": 800, "clay": 0, "metal": 0}, true)
	check(s.players[0].alive, "no food but wood to sell at their Market: still in the game")
	s = setup({"food": 0, "wood": 800, "clay": 0, "metal": 0}, false)
	check(s.players[0].alive, "the same wood with no Market: still in (the Village Center stands)")
	# the Village Center falls: out
	for id in s.buildings_of(0).duplicate():
		s.kill(s.ents[id])
	s._check_victory()
	check(not s.players[0].alive, "the Village Center destroyed: defeated")
	# a villager still in training keeps them going
	s = setup(rich, false)
	var tc: Dictionary = {}
	for id in s.buildings_of(0):
		if s.ents[id].type == "town_center":
			tc = s.ents[id]
	s.apply_cmd(1, {"t": "train", "b": tc.id, "u": "villager"})
	s.players[0].res = poor.duplicate()
	s._check_victory()
	check(s.players[0].alive, "a villager in training: still in the game")
	finish("defeat_qa")
