extends Node
## Market, kiln, leather, bricks.
## xvfb-run godot --path . res://tests/suite/market_qa.tscn

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	var plist := []
	for k in 3:
		plist.append({"peer": -1 - k, "name": "p%d" % k, "civ": "", "team": 1 if k < 2 else 0})     # p0, p1 teammates
	var s := Sim.new(Mods.data, plist, 7, {"map": "plains", "size": "large"})
	ok("leather" in s.resources() and "bricks" in s.resources(), "leather and bricks exist")
	var p0: Dictionary = s.players[0]
	ok(p0.res.leather == 0 and p0.res.bricks == 0, "start with no leather or bricks")
	ok(s.tech_buildings("bartering").is_empty(), "Bartering is bought from the Upgrades window (no building)")
	var st: Vector2i = s.start_tiles[0]
	var spot := Vector2i(-1, -1)
	for r in range(6, 20):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if spot.x < 0 and s.area_free(st.x + dx, st.y + dy, 3):
					spot = Vector2i(st.x + dx, st.y + dy)
	ok(spot.x >= 0, "found room for a market")
	# can't place the market before Bartering
	ok(not s.can_place(0, "market", spot.x, spot.y), "market locked before Bartering")
	p0.res.wood += 1000; p0.res.food += 1000; p0.res.clay += 1000
	# trade refused without a market
	var w_before: int = p0.res.wood
	s.apply_cmd(-1, {"t": "trade", "give": "wood", "get": "food", "n": 100})
	ok(p0.res.wood == w_before and not s.has_market(0), "no trades without a market")
	var wood0: int = p0.res.wood
	p0.techs["bartering"] = true
	ok(s.can_place(0, "market", spot.x, spot.y), "market unlocked after Bartering")
	var m := s.spawn_building(0, "market", spot.x, spot.y, true)
	ok(s.has_market(0), "finished market counts")
	# trade: 100 wood -> food at 75%
	var q := s.trade_quote("wood", "food", 100)
	ok(q == 75, "quote 100 wood -> 75 food (got %d)" % q)
	var food0: int = p0.res.food
	s.apply_cmd(-1, {"t": "trade", "give": "wood", "get": "food", "n": 100})
	ok(p0.res.wood == wood0 - 100 and p0.res.food == food0 + 75, "trade swaps materials")
	ok(s.market_value("wood") < 1.0 and s.market_value("food") > 1.0, "prices shift after a trade")
	ok(s.trade_quote("wood", "food", 100) < 75, "selling more of the same pays less")
	s.apply_cmd(-1, {"t": "trade", "give": "metal", "get": "food", "n": 999999})
	ok(p0.res.food == food0 + 75, "can't trade what you don't have")
	# prices drift back over time
	var wv := s.market_value("wood")
	for i in 600:
		s.step()
	ok(s.market_value("wood") > wv, "prices recover over time")
	# send
	var p1: Dictionary = s.players[1]
	var p1w: int = p1.res.wood
	var p0w: int = p0.res.wood
	s.apply_cmd(-1, {"t": "send", "to": 1, "r": "wood", "n": 50})
	ok(p1.res.wood == p1w + 45 and p0.res.wood == p0w - 50, "sent wood arrives, less the 10%% lost on the way (%d of 50)" % (p1.res.wood - p1w))
	var p2: Dictionary = s.players[2]
	var p2w: int = p2.res.wood
	s.apply_cmd(-1, {"t": "send", "to": 2, "r": "wood", "n": 50})
	ok(p2.res.wood == p2w, "can't send to a player who isn't a teammate")
	s.apply_cmd(-2, {"t": "send", "to": 0, "r": "wood", "n": 10})
	ok(p1.res.wood == p1w + 45, "player without a market can't send")
	s.apply_cmd(-1, {"t": "send", "to": 0, "r": "wood", "n": 10})
	ok(p1.res.wood == p1w + 45, "can't send to yourself")
	# kiln: clay + wood -> bricks
	var k := {}
	for r in range(6, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if k.is_empty() and maxi(absi(dx), absi(dy)) == r and s.area_free(st.x + dx - 1, st.y + dy - 1, 4):
					k = s.spawn_building(0, "kiln", st.x + dx, st.y + dy, true)
	# (it needs a villager working it: JOB-1, tested fully in jobs_qa)
	var kw := s.spawn_unit(0, "villager", k.tx + 2, k.ty + 2)
	var clay0: int = p0.res.clay
	s.apply_cmd(-1, {"t": "work", "ids": [kw.id], "tgt": k.id})
	for i in 30:
		s.step()
	ok(p0.res.clay == clay0 - 20, "firing bricks costs clay")
	for i in 70:
		s.step()
	ok(p0.res.bricks >= 10, "kiln makes 10 bricks (got %d)" % p0.res.bricks)
	ok(int(p0.stats.made.get("bricks", 0)) == p0.res.bricks, "the kiln's bricks count as made (%d)" % int(p0.stats.made.get("bricks", 0)))
	s.apply_cmd(-1, {"t": "stop", "ids": [kw.id]})
	s.apply_cmd(-1, {"t": "produce", "b": k.id, "what": "gold"})
	ok(k.queue.is_empty(), "kiln only makes what it knows")
	# leather from a hunt
	var tcs := Vector2i(-1, -1)
	for r in range(3, 25):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if tcs.x < 0 and s.area_free(st.x + dx, st.y + dy, int(Mods.data.buildings.town_center.size)):
					tcs = Vector2i(st.x + dx, st.y + dy)
	s.spawn_building(0, "town_center", tcs.x, tcs.y, true)
	var vil := s.spawn_unit(0, "villager", st.x + 2, st.y + 2)
	vil.carry_t = "food"; vil.carry_n = 10; vil.hides = 10
	var lea0: int = p0.res.leather
	vil.st = "return"
	for i in 300:
		if vil.carry_n == 0:
			break
		s.step()
	ok(p0.res.leather - lea0 == 5, "hunting brings back leather, 1 per 2 food (%d)" % (p0.res.leather - lea0))
	# costs
	ok(Mods.data.units.archer.cost.has("leather"), "archers need leather")
	ok(Mods.data.buildings.temple.cost.has("bricks"), "temple needs bricks")
	# determinism: two sims with the same trades hash the same
	print("market_qa: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails else 0)
