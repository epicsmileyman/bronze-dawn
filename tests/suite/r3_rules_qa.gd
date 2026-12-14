extends Node
## Round-3 rule fixes: no split of a market trade into small pieces beats one trade (by more than 2%);
## prices top out at 3x so a big sale can't make the bought material a gold mine; a town whose Village
## Center stands is never out for lack of villagers (a free one every 60 s); kiln bricks and wildfire
## deaths are counted; slaves eat the winter extra; cancelling refunds only the time still to go;
## sending to a teammate loses 10% on the way.
## Round 5: prices top out at 2x and come back faster; sends under 50 refused, the fee rounded up;
## demolishing refunds the queue like a cancel; a Village Center shoots 1 more arrow per 2 villagers
## inside; a gatherer gives up a target it can't reach in 30 s; wildfires start 12+ tiles from any
## Village Center and woodcutters walk away from a burning tree; free villagers: 3 a game (none more
## once one is deleted), then out; a finished Palace counts as a capital; 90 s to found again with a
## Leader and 10+ soldiers.
## Round 7: a building's reach adds half its footprint (a Village Center reaches archers shooting it from
## range); villagers sheltering with no food don't hold off the free villager and are let out; wildfires
## start 8+ tiles from a Village Center in the largest clump of trees (and spread); locusts move on to
## another player's fields after eating at one; a defeated player's buildings fall in after 30 s.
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
	ok(wp <= 2000, "after selling 10000 food wood is at most 2x (%.2f; was 3.0)" % (wp / 1000.0))
	p0.res.wood = 1000
	p0.res.food = 0
	s.apply_cmd(-1, {"t": "trade", "give": "wood", "get": "food", "n": 1000})
	print("  10000 food -> %d wood; then 1000 wood -> %d food" % [got, p0.res.food])
	ok(int(p0.res.food) < 2500, "then 1000 wood buys %d food (was 3168)" % p0.res.food)
	s.prices.clear()

	# prices come back 30% of the way every 10 s: from 2x, after 10 s 1.7x
	var wr0: int = s._price("wood")
	for k in 10 * Sim.TPS:
		s.step()
	var wr1: int = s._price("wood")
	ok(wr0 - wr1 >= (wr0 - 1000) * 29 / 100 and wr0 - wr1 <= (wr0 - 1000) * 31 / 100, "10 s later wood's price came back 30%% of the way (%d -> %d)" % [wr0, wr1])
	s.prices.clear()

	# ---- 8. sending: 10% lost on the way (rounded up); under 50 refused
	for c in [[100, 90], [55, 49], [50, 45], [49, 0], [9, 0], [10000, 9000]]:
		p0.res.clay = 20000
		var before: int = p1.res.clay
		s.apply_cmd(-1, {"t": "send", "to": 1, "r": "clay", "n": c[0]})
		var gone: int = c[0] if c[1] > 0 else 0
		ok(int(p1.res.clay) - before == c[1] and int(p0.res.clay) == 20000 - gone, "send %d clay: %d arrives (%d taken)" % [c[0], int(p1.res.clay) - before, 20000 - int(p0.res.clay)])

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

	# ---- R5-6. demolishing a building refunds its queue as a cancel would (the one under way in part)
	var tc2p := spot(0, "town_center", s.start_tiles[0] + Vector2i(0, 12))
	var tc2 := s.spawn_building(0, "town_center", tc2p.x, tc2p.y, true)
	p0.res = {"food": 1000, "wood": 1000, "clay": 1000, "metal": 1000, "leather": 0, "bricks": 0, "research": 0}
	s.apply_cmd(-1, {"t": "train", "b": tc2.id, "u": "villager"})
	s.apply_cmd(-1, {"t": "train", "b": tc2.id, "u": "villager"})
	var need2: int = s._queue_need(tc2, tc2.queue[0])
	while int(tc2.qprog) < need2 / 2:
		s.step()
	var prog2: int = tc2.qprog
	var fd0: int = p0.res.food
	var half: Dictionary = s.demolish_refund(tc2)
	s.apply_cmd(-1, {"t": "delete", "ids": [tc2.id]})
	var vf := int(cost.get("food", 0))
	var want2: int = vf + vf * (need2 - prog2) / need2 + int(half.get("food", 0))
	ok(not s.ents.has(tc2.id) and int(p0.res.food) - fd0 == want2, "demolished with one villager half trained and one waiting: %d food back (want %d, not %d)" % [int(p0.res.food) - fd0, want2, 2 * vf + int(half.get("food", 0))])

	# ---- R5-4. Village Center shelter: 1 arrow + 1 more per 2 villagers inside
	for id in s.active.duplicate():
		if s.ents[id].k == "u":
			s.kill(s.ents[id])          # (nobody else about to hit or be hit)
	p1.team = 2
	s._emask.clear()
	var losses := []
	for inside in [1, 2, 4, 8]:
		tc.garrison = []
		for k in inside:
			var gv := s.spawn_unit(0, "villager", tc.tx - 1, tc.ty)
			gv.st = "garrison"
			gv.tgt = tc.id
			s._do_garrison(gv)
		ok(tc.garrison.size() == inside, "(setup) %d inside" % inside)
		var foe := s.spawn_unit(1, "spearman", tc.tx + 5, tc.ty + 1)
		foe.hp = 100000
		foe.st = "idle"
		s._build_grid()
		# one volley: the hit the foe takes on the tick the Village Center shoots
		var volley := -1
		for k in 10 * Sim.TPS:
			foe.st = "idle"
			foe.path = []
			var h0: int = foe.hp
			var cd0: int = tc.cd
			s.step()
			if int(tc.cd) > cd0 + 1 and volley < 0:
				volley = h0 - int(foe.hp)
		losses.append(volley)
		s.kill(foe)
	tc.garrison = []
	p1.team = 1
	s._emask.clear()
	print("  one volley's damage with 1/2/4/8 inside: ", losses)
	ok(losses[0] > 0 and losses[1] == losses[0] * 2 and losses[2] == losses[0] * 3 and losses[3] == losses[0] * 5,
		"1/2/4/8 villagers inside: 1/2/3/5 arrows (%s)" % [losses])

	# ---- R5-1. a gatherer sent to a tree it can't reach (walled in) gives it up after 30 s
	var wspot := spot(0, "house", s.start_tiles[0] + Vector2i(-10, -6))
	var wt := s.spawn_resource("cedar", wspot.x + 1, wspot.y + 1)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx != 0 or dy != 0:
				s.spawn_building(0, "palisade", wt.tx + dx, wt.ty + dy, true)
	var gv1 := s.spawn_unit(0, "villager", wt.tx - 3, wt.ty)
	s.apply_cmd(-1, {"t": "gather", "ids": [gv1.id], "tgt": wt.id})
	for k in 25 * Sim.TPS:
		s.step()
	ok(gv1.st == "gather" and int(gv1.tgt) == wt.id, "the walled-in tree: still trying after 25 s")
	for k in 15 * Sim.TPS:
		s.step()
	ok(int(gv1.tgt) != wt.id, "after 30+ s it gave the tree up (%s #%d)" % [gv1.st, int(gv1.tgt)])
	for k in 20 * Sim.TPS:
		s.step()
	ok(int(gv1.tgt) != wt.id and (int(gv1.carry_n) > 0 or gv1.st == "return"),
		"and works another (%s, carrying %d)" % [gv1.st, int(gv1.carry_n)])
	s.kill(gv1)

	# ---- R5-8. wildfires: never within FIRE_CLEAR (R7: 8) tiles of a Village Center
	var caps := []
	for id in s.active:
		if s.ents[id].k == "b" and s.ents[id].type == "town_center":
			caps.append(s.center_milli(s.ents[id]))
	var closest := 1 << 30
	for k in 40:
		s.disaster = {"id": "wildfire", "season": "summer", "start": s.tick, "end": s.tick + 600, "active": true}
		if s._start_fire():
			for c in caps:
				closest = mini(closest, Vector2(c).distance_to(Vector2(int(s.disaster.x), int(s.disaster.y))) / Sim.M)
	s.disaster = {}
	ok(closest >= Sim.FIRE_CLEAR and closest < (1 << 30), "40 fires started: the nearest %d tiles from a Village Center" % closest)
	# a woodcutter whose tree catches fire walks away
	var ct: Dictionary = {}
	var cbd := 1 << 30
	var cfrom: Vector2i = s.start_tiles[0]
	for id in s.ents:
		var t: Dictionary = s.ents[id]
		if t.k == "r" and str(t.get("rtype", "")) == "wood":
			var d: int = absi(t.tx - cfrom.x) + absi(t.ty - cfrom.y)
			if d < cbd:
				cbd = d
				ct = t
	var cv := s.spawn_unit(0, "villager", ct.tx, ct.ty + 2)
	s.apply_cmd(-1, {"t": "gather", "ids": [cv.id], "tgt": ct.id})
	var tw := 0
	while tw < 30 * Sim.TPS and int(cv.timer) == 0:
		s.step()
		tw += 1
	ok(int(cv.timer) > 0, "(setup) a villager cutting a tree")
	s.disaster = {"id": "wildfire", "season": "summer", "start": s.tick, "end": s.tick + 600, "active": true,
		"burning": {ct.id: s.tick}, "lit": 1, "x": ct.tx * Sim.M, "y": ct.ty * Sim.M}
	s.step()
	var nt: Dictionary = s.ents.get(int(cv.tgt), {})
	ok(not nt.is_empty() and nt.id != ct.id and maxi(absi(nt.tx - ct.tx), absi(nt.ty - ct.ty)) > Sim.FIRE_AVOID_TILES,
		"its tree caught fire: it takes another away from the fire (%s)" % [[nt.get("tx"), nt.get("ty")]])
	for k in 6 * Sim.TPS:
		s.step()
	var cvt := s.tile_of(cv)
	ok(s.ents.has(cv.id) and maxi(absi(cvt.x - ct.tx), absi(cvt.y - ct.ty)) >= 3,
		"...and walks off (%d tiles away 6 s later, %s)" % [maxi(absi(cvt.x - ct.tx), absi(cvt.y - ct.ty)), cv.st])
	s.disaster = {}
	s.kill(cv)

	# deleting a free villager: no more of them
	var fv := s.spawn_unit(1, "villager", s.start_tiles[1].x, s.start_tiles[1].y + 3)
	fv["freev"] = true
	s.apply_cmd(-2, {"t": "delete", "ids": [fv.id]})
	ok(int(p1.get("free_n", 0)) == Sim.FREE_VILLAGER_MAX, "a free villager deleted: no more free ones for that player")
	p1.erase("free_n")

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
	# a third, deleted; then none more, and with nobody left: out
	for id in s.active.duplicate():
		var e: Dictionary = s.ents[id]
		if e.owner == 0 and e.k == "u":
			s.kill(e)
	t0 = s.tick
	while s.tick < t0 + 62 * Sim.TPS and count.call() == 0:
		s.step()
	ok(count.call() == 1 and int(p0.free_n) == 3, "a third free villager (%d given)" % int(p0.free_n))
	var del := []
	for id in s.active:
		if s.ents[id].owner == 0 and s.ents[id].k == "u":
			del.append(id)
	s.apply_cmd(-1, {"t": "delete", "ids": del})
	t0 = s.tick
	while s.tick < t0 + 70 * Sim.TPS and p0.alive:
		s.step()
	ok(count.call() == 0 and not p0.alive, "3 free villagers used up, nobody left: defeated (alive %s, after %d s)" % [p0.alive, (s.tick - t0) / Sim.TPS])

	# ---- R5-3. a finished Palace counts as a capital; with a Leader and 10+ soldiers, 90 s to found again
	var st1: Vector2i = s.start_tiles[1]
	p1.techs["palaces"] = true
	var pal_at := spot(1, "palace", st1 + Vector2i(-8, 8))
	var pal := s.spawn_building(1, "palace", pal_at.x, pal_at.y, true)
	for id in s.buildings_of(1).duplicate():
		if s.ents[id].type == "town_center":
			s.kill(s.ents[id])
	for k in 3 * Sim.TPS:
		s.step()
	ok(p1.alive, "Village Center gone, a finished Palace standing: still in")
	var army := []
	for k in 10:
		army.append(s.spawn_unit(1, "spearman", st1.x + k % 5, st1.y + 3 + k / 5))
	var ld := s.spawn_unit(1, "leader", st1.x, st1.y + 6)
	s.kill(pal)
	for k in 85 * Sim.TPS:
		s.step()
	ok(p1.alive, "the last capital fallen, a Leader and 10 soldiers: still in 85 s later")
	for k in 6 * Sim.TPS:
		s.step()
	ok(not p1.alive, "...and out once the 90 s are up with no new Village Center")

	_round7()
	print("R3 RULES QA ", "PASS" if fails == 0 else "FAIL")
	get_tree().quit()


func _round7() -> void:
	# ---- R7-1. a building looks for targets from its middle out to its range + half its footprint
	fresh()
	var p0: Dictionary = s.players[0]
	var p1: Dictionary = s.players[1]
	p1.team = 2
	s._emask.clear()
	for id in s.active.duplicate():
		if s.ents[id].k == "u":
			s.kill(s.ents[id])
	var tc: Dictionary = {}
	for id in s.buildings_of(0):
		if s.ents[id].type == "town_center":
			tc = s.ents[id]
	var gv := s.spawn_unit(0, "villager", tc.tx - 1, tc.ty)
	gv.st = "garrison"
	gv.tgt = tc.id
	s._do_garrison(gv)
	var rng := int(s.stat(tc, "range", 6))
	var hits := []
	# an archer 5.5 tiles from the Village Center's edge (7 from its middle) and one 7.5 off (9 from the middle)
	for off in [rng - 1, rng + 1]:
		var ar := s.spawn_unit(1, "archer", tc.tx + 3 + off, tc.ty + 1)
		ar.hp = 100000
		s._build_grid()
		var h0: int = ar.hp
		for k in 5 * Sim.TPS:
			ar.st = "idle"
			ar.path = []
			s.step()
		hits.append(h0 - int(ar.hp))
		s.kill(ar)
	ok(hits[0] > 0, "an archer %.1f tiles from a Village Center's edge (in reach of it, 7 from its middle) is shot (%d damage)" % [rng - 0.5, hits[0]])
	ok(hits[1] == 0, "one %.1f tiles off is out of reach (%d)" % [rng + 1.5, hits[1]])
	tc.garrison = []

	# ---- R7-2. villagers sheltering with no food: don't count, and are let out (to find food)
	for b in s.buildings_of(0):
		s.ents[b].queue = []
	var inside := []
	for k in 2:
		var v := s.spawn_unit(0, "villager", tc.tx - 1, tc.ty + k)
		v.st = "garrison"
		v.tgt = tc.id
		s._do_garrison(v)
		inside.append(v)
	p0.res = {"food": 0, "wood": 0, "clay": 0, "metal": 0, "leather": 0, "bricks": 0, "research": 0}
	ok(tc.garrison.size() == 2 and not s._has_or_can_make_villager(p0), "2 villagers sheltering, no food: they don't count as villagers")
	p0.res.food = 10
	ok(s._has_or_can_make_villager(p0), "(with food they do)")
	p0.res.food = 0
	for k in Sim.TPS + 1:
		s.step()
	var out := 0
	for v in inside:
		if s.active.has(v.id):
			out += 1
	ok(tc.garrison.is_empty() and out == 2, "...and within a second they are let out (%d out, %d inside)" % [out, tc.garrison.size()])
	for v in inside:
		s.kill(v)
	p1.team = 1
	s._emask.clear()

	# ---- R7-3. wildfire: starts in the largest clump of trees 8+ tiles from any Village Center, and spreads
	var most := 0
	s.force_disaster("summer")
	for k in 100 * Sim.TPS:
		s.step()
		if s.disaster.is_empty():
			break
		most = maxi(most, int(s.disaster.get("lit", 0)))
	ok(most >= 15, "a wildfire takes hold: %d trees caught fire" % most)

	# ---- R7-4. locusts: after eating at one player's fields they move on to another player's
	fresh()
	var farms := {0: [], 1: []}
	for k in 2:
		for j in 3:
			var at := spot(k, "farm", s.start_tiles[k] + Vector2i(-6, 4 * j - 4))
			farms[k].append(s.spawn_building(k, "farm", at.x, at.y, true))
	s.force_disaster("autumn")
	var seq := []
	var eaten := {0: false, 1: false}
	for k in 95 * Sim.TPS:
		s.step()
		if s.disaster.is_empty():
			break
		var last := int(s.disaster.get("last", -1))
		if seq.is_empty() or seq[-1] != last:
			seq.append(last)
			print("  t=%ds target owner %d, %d tiles away" % [k / Sim.TPS, last, Vector2(int(s.disaster.tx) - int(s.disaster.x), int(s.disaster.ty) - int(s.disaster.y)).length() / Sim.M])
		for o in 2:
			for f in farms[o]:
				if int(f.get("dz", 0)) > s.tick:
					eaten[o] = true
	print("  locust targets by owner: ", seq)
	var alternates := seq.size() >= 2
	for i in range(1, seq.size()):
		if seq[i] == seq[i - 1]:
			alternates = false
	ok(alternates, "the swarm goes from one player's fields to the other's (%s)" % [seq])
	ok(eaten[0] and eaten[1], "both players' fields get eaten (%s)" % [eaten])

	# ---- R7-6. a defeated player's buildings fall in 30 s after (armies don't chase them)
	fresh()
	p1 = s.players[1]
	p1.team = 2
	s._emask.clear()
	for k in Sim.TPS:
		s.step()
	for id in s.buildings_of(1).duplicate():
		if s.ents[id].type == "town_center":
			s.kill(s.ents[id])
	s._check_victory()
	var nb := s.buildings_of(1).size()
	ok(not p1.alive and nb > 0, "(setup) player 2 defeated with %d buildings left" % nb)
	var sc0 := s.scorch.size()
	for k in 28 * Sim.TPS:
		s.step()
	ok(s.buildings_of(1).size() == nb, "28 s later they still stand")
	for k in 3 * Sim.TPS:
		s.step()
	ok(s.buildings_of(1).is_empty() and s.scorch.size() > sc0, "after 30 s they have fallen in, leaving rubble (%d left)" % s.buildings_of(1).size())
