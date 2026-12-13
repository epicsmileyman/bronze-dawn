extends Node
## Round-3 rule fixes: no split of a market trade into small pieces beats one trade (by more than 2%);
## prices top out at 3x so a big sale can't make the bought material a gold mine; a town whose Village
## Center stands is never out for lack of villagers (a free one every 60 s); kiln bricks and wildfire
## deaths are counted; slaves eat the winter extra; cancelling refunds only the time still to go;
## sending to a teammate loses 10% on the way.
## xvfb-run godot --path . res://tests/suite/r3_rules_qa.tscn

var fails := 0
var s: Sim


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func spot(slot: int, type: String, near: Vector2i) -> Vector2i:
	var n := int(s.D.buildings[type].get("size", 1))
	for r in range(3, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.can_place(slot, type, near.x + dx, near.y + dy) \
						and s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return near + Vector2i(dx, dy)
	return Vector2i(-1, -1)


func fresh() -> void:
	var plist := []
	for k in 2:
		plist.append({"peer": -1 - k, "name": "p%d" % k, "civ": "wanderers", "team": 1})
	s = Sim.new(Mods.data, plist, 11, {"map": "plains", "size": "medium"})
	for k in 2:
		var st: Vector2i = s.start_tiles[k]
		var p := spot(k, "town_center", st)
		s.spawn_building(k, "town_center", p.x, p.y, true)
		var m := spot(k, "house", st + Vector2i(9, 0))
		s.spawn_building(k, "market", m.x, m.y, true)
	for i in 3:
		s.step()


## n of `give` sold in pieces of `piece`, from the usual prices: how much `get` comes back.
func sold_in_pieces(give: String, get_r: String, n: int, piece: int) -> int:
	s.prices.clear()
	var p0: Dictionary = s.players[0]
	p0.res[give] = n
	p0.res[get_r] = 0
	var left := n
	while left > 0:
		var q := mini(piece, left)
		s.apply_cmd(-1, {"t": "trade", "give": give, "get": get_r, "n": q})
		left -= q
	return int(p0.res[get_r])


func _ready() -> void:
	fresh()
	var p0: Dictionary = s.players[0]
	var p1: Dictionary = s.players[1]
	ok(s.has_market(0) and s.has_market(1) and not s.is_enemy(0, 1), "(setup) two teammates with Markets")

	# ---- 1. splitting a trade never beats one trade
	var worst := 0.0
	for n in [100, 1000, 10000]:
		var one := sold_in_pieces("food", "wood", n, n)
		for piece in [1, 2, 3, 4, 5, 7, 10, 13, 25, 33, 50, 99, 100, 101, 150, 250, 333, 500, 999]:
			if piece >= n:
				continue
			var split := sold_in_pieces("food", "wood", n, piece)
			worst = maxf(worst, float(split) / float(one))
			ok(split * 100 <= one * 102, "%d food in pieces of %d: %d wood vs %d in one trade" % [n, piece, split, one])
	print("  best split / one trade: %.4f" % worst)
	ok(sold_in_pieces("food", "wood", 1000, 3) < sold_in_pieces("food", "wood", 1000, 1000), "333 trades of 3 food get less than one of 1000 (was 666 vs 595)")

	# ---- 2. a big sale tops the bought price out at 3x; buying back after it isn't a windfall
	var got := sold_in_pieces("food", "wood", 10000, 10000)
	var wp := s._price("wood")
	ok(wp <= 3000, "after selling 10000 food wood is at most 3x (%.2f; was 5.16)" % (wp / 1000.0))
	p0.res.wood = 1000
	p0.res.food = 0
	s.apply_cmd(-1, {"t": "trade", "give": "wood", "get": "food", "n": 1000})
	print("  10000 food -> %d wood; then 1000 wood -> %d food" % [got, p0.res.food])
	ok(int(p0.res.food) < 2500, "then 1000 wood buys %d food (was 3168)" % p0.res.food)
	s.prices.clear()

	# ---- 8. sending: 10% lost on the way (rounded down)
	for c in [[100, 90], [15, 14], [9, 9], [10000, 9000]]:
		p0.res.clay = 20000
		var before: int = p1.res.clay
		s.apply_cmd(-1, {"t": "send", "to": 1, "r": "clay", "n": c[0]})
		ok(int(p1.res.clay) - before == c[1] and int(p0.res.clay) == 20000 - c[0], "send %d clay: %d arrives" % [c[0], int(p1.res.clay) - before])

	# ---- 7. cancelling: all back before it starts, the share of the time left once it has
	var tc: Dictionary = {}
	for id in s.buildings_of(0):
		if s.ents[id].type == "town_center":
			tc = s.ents[id]
	p0.res = {"food": 1000, "wood": 1000, "clay": 1000, "metal": 1000, "leather": 0, "bricks": 0, "research": 0}
	var cost: Dictionary = s.unit_cost(0, "villager")
	var f0: int = p0.res.food
	s.apply_cmd(-1, {"t": "train", "b": tc.id, "u": "villager"})
	s.apply_cmd(-1, {"t": "cancel", "b": tc.id, "i": 0})
	ok(int(p0.res.food) == f0 and tc.queue.is_empty(), "cancelled before it starts: all %d food back" % int(cost.get("food", 0)))
	s.apply_cmd(-1, {"t": "train", "b": tc.id, "u": "villager"})
	s.apply_cmd(-1, {"t": "train", "b": tc.id, "u": "villager"})
	var need: int = s._queue_need(tc, tc.queue[0])
	while int(tc.qprog) < need / 4:
		s.step()
	var prog: int = tc.qprog
	var fq: int = p0.res.food
	s.apply_cmd(-1, {"t": "cancel", "b": tc.id, "i": 1})
	ok(int(p0.res.food) == fq + int(cost.get("food", 0)), "the one still waiting in line: all back")
	fq = p0.res.food
	s.apply_cmd(-1, {"t": "cancel", "b": tc.id, "i": 0})
	var want := int(cost.get("food", 0)) * (need - prog) / need
	ok(int(p0.res.food) == fq + want and want < int(cost.get("food", 0)), "a quarter trained: %d of %d food back (%d/%d ticks left)" % [int(p0.res.food) - fq, int(cost.get("food", 0)), need - prog, need])

	# ---- 6. slaves eat the winter extra (1 a minute x1.2 x1.25 = 1.5)
	var order_s: Array = s.D.game.seasons.order
	s.season_shift = (order_s.find("winter") - (s.tick / s.season_ticks) % order_s.size() + order_s.size() * 2) % order_s.size()
	ok(s.season() == "winter", "(setup) winter")
	p0.res.food = 5000
	s._eat()
	var r0: float = p0.upkeep_rate
	var sl := s.spawn_unit(0, "villager", s.start_tiles[0].x, s.start_tiles[0].y + 4)
	sl["slave"] = true
	s._eat()
	ok(is_equal_approx(float(p0.upkeep_rate) - r0, 1.5), "a slave eats 1.5 food a minute in winter (%.2f)" % (float(p0.upkeep_rate) - r0))
	s.season_shift = (order_s.find("spring") - (s.tick / s.season_ticks) % order_s.size() + order_s.size() * 2) % order_s.size()
	s._eat()
	r0 = p0.upkeep_rate
	s.kill(sl)
	s._eat()
	ok(is_equal_approx(r0 - float(p0.upkeep_rate), 1.0), "...and 1 in spring (%.2f)" % (r0 - float(p0.upkeep_rate)))

	# ---- 4b. a unit burnt in a wildfire counts as lost
	var tree: Dictionary = {}
	var st0: Vector2i = s.start_tiles[0]
	var bestd := 1 << 30
	for id in s.ents:
		var t: Dictionary = s.ents[id]
		if t.k == "r" and str(t.get("rtype", "")) == "wood":
			var d: int = absi(t.tx - st0.x) + absi(t.ty - st0.y)
			if d < bestd:
				bestd = d
				tree = t
	ok(not tree.is_empty(), "(setup) a tree")
	if not tree.is_empty():
		var vic := s.spawn_unit(0, "villager", tree.tx + 1, tree.ty)
		for k in 5:
			s.step()
		vic.x = tree.tx * Sim.M + Sim.M / 2
		vic.y = tree.ty * Sim.M + Sim.M / 2
		vic.path = []
		vic.hp = 1
		s._build_grid()
		var lost0 := int(p0.stats.units_lost)
		s.disaster = {"id": "wildfire", "season": "summer", "start": s.tick, "end": s.tick + 600, "active": true,
			"burning": {tree.id: s.tick}, "lit": 1, "x": vic.x, "y": vic.y}
		for k in 12:
			s.step()
		ok(not s.ents.has(vic.id), "the villager standing in the fire dies")
		ok(int(p0.stats.units_lost) == lost0 + 1, "...and counts as a unit lost (%d -> %d)" % [lost0, p0.stats.units_lost])
		s.disaster = {}

	# ---- 3. no villagers, nothing to make one with, Village Center standing: still in, free villager
	for id in s.active.duplicate():
		var e: Dictionary = s.ents[id]
		if e.owner == 0 and e.k == "u":
			s.kill(e)
	for b in s.buildings_of(0):
		s.ents[b].queue = []
	p0.res = {"food": 0, "wood": 0, "clay": 0, "metal": 0, "leather": 0, "bricks": 0, "research": 0}
	s.step()
	var t0 := s.tick
	var first := -1
	var count := func():
		var n := 0
		for id in s.active:
			if s.ents[id].owner == 0 and s.ents[id].k == "u" and s._is_villager(s.ents[id]):
				n += 1
		return n
	while s.tick < t0 + 70 * Sim.TPS:
		s.step()
		if first < 0 and count.call() > 0:
			first = s.tick - t0
	ok(p0.alive, "no villagers, no food, Village Center standing: still in the game")
	ok(first >= 59 * Sim.TPS and first <= 61 * Sim.TPS, "a free villager after 60 s (%d ticks)" % first)
	ok(count.call() == 1, "just the one (%d)" % count.call())
	# it dies too: another one 60 s later
	for id in s.active.duplicate():
		var e: Dictionary = s.ents[id]
		if e.owner == 0 and e.k == "u":
			s.kill(e)
	t0 = s.tick
	first = -1
	while s.tick < t0 + 70 * Sim.TPS:
		s.step()
		if first < 0 and count.call() > 0:
			first = s.tick - t0
	ok(p0.alive and first >= 59 * Sim.TPS and first <= 62 * Sim.TPS, "and another 60 s after losing that one (%d ticks)" % first)
	# the Village Center falls: out
	for id in s.buildings_of(0).duplicate():
		s.kill(s.ents[id])
	s._check_victory()
	ok(not p0.alive, "with the Village Center gone: defeated")

	print("R3 RULES QA ", "PASS" if fails == 0 else "FAIL")
	get_tree().quit()
