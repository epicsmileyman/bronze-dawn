class_name SimpleAI
extends RefCounted
## A basic computer opponent. It runs on every player's machine from the
## same game state, so it stays in sync in multiplayer without sending anything.
## It only reads the sim and returns commands, like a human would give.

var slot: int
var peer: int
var attack_wave := 0
var difficulty := "normal"
# how the difficulty changes behaviour (no cheating, it just plays better)
var every := 10          # ticks between decisions
var max_villagers := 30
var first_attack := 2400 # earliest tick for an attack
var wave_base := 8
var wave_growth := 3
var army_buildings := 2  # how many barracks it builds
var attack_ratio := 1.3  # only attacks when its army is this much bigger than the enemy's
var max_army := 60
var _no_room: Dictionary = {}   # building type -> tick until which we don't search again
var upgrades := true
var barracks_at := 7     # villagers before the first barracks (and a guard of spearmen from then on)
var guard := 3
var boom_guard := 5      # soldiers kept while the village is still growing (see booming in think)


func _init(s: int, p: int, diff: String = "normal") -> void:
	slot = s
	peer = p
	difficulty = diff
	match diff:
		"easy":
			every = 30; max_villagers = 14; first_attack = 6000; wave_base = 5; wave_growth = 2; army_buildings = 1; attack_ratio = 1.6; max_army = 14; upgrades = false; barracks_at = 10; guard = 0
			first_attack = 9000     # (r7: easy beat normal and fielded 1.5x its army at 10 min)
		"normal":
			guard = 4
		"hard":
			# (r7: a first attack at minute 3 at ratio 1.15 threw hard's army away: normal beat hard 3-0)
			every = 8; max_villagers = 30; first_attack = 3000; wave_base = 8; wave_growth = 4; army_buildings = 3; attack_ratio = 1.3; boom_guard = 5; guard = 4


var _scaled := false
var _open_fields: Array = []
# which decision this is: think() runs once every `every` ticks (on tick t with (t + slot) % every == 5),
# so this goes up by exactly one per call. Things done "every so often" test _n, not sim.tick (a
# `sim.tick % 20 == 0` test inside think() never came true for most seats: no AI ever fired a brick).
# Worked out from the tick rather than counted, so it's the same on every machine, also for an AI that
# takes over a player mid-game.
var _n := 0


## Every how many decisions something meant to happen about every `ticks` ticks comes round.
func _every(ticks: int) -> int:
	return maxi(1, ticks / every)


func think(sim: Sim) -> Array:
	# a higher population limit (lobby option): grow a bigger town and army to match
	if not _scaled:
		_scaled = true
		var f := clampf(float(sim.max_pop) / 150.0, 1.0, 5.0)
		max_villagers = int(round(max_villagers * f))
		max_army = int(round(max_army * f))
		army_buildings = int(round(army_buildings * sqrt(f)))
	_n = (sim.tick + slot) / every
	var cmds := []
	var me: Dictionary = sim.players[slot]
	if not me.alive:
		return cmds
	var villagers := []
	var army := []
	var bld := {}          # type -> Array of buildings
	var unfinished := []
	# (our own only, in the order of sim.active: the game keeps that list, see Sim.owned_active)
	for id in sim.owned_active(slot):
		var e: Dictionary = sim.ents[id]
		if e["owner"] != slot:
			continue
		if e["k"] == "u":
			if sim.udef(e).get("can_build", false):
				villagers.append(e)
			else:
				army.append(e)
		elif e["k"] == "b":
			if not bld.has(e["type"]):
				bld[e["type"]] = []
			bld[e["type"]].append(e)
			if not e["done"]:
				unfinished.append(e)
	var tc: Dictionary = {}
	for t in bld:
		for b in bld[t]:
			if sim.bdef(b).get("is_capital", false) and b.done:
				tc = b
	if tc.is_empty():
		return _found_village(sim, cmds, villagers + army, unfinished)
	var res: Dictionary = me.res
	# food brought in over the last minute (from the game's own gathered tally), for the army's upkeep check
	if sim.tick - _food_tick >= 600:
		var got := int(me.get("stats", {}).get("gathered", {}).get("food", 0))
		if _food_tick > 0:
			_food_inc = (got - _food_mark) * 600 / maxi(1, sim.tick - _food_tick)
		_food_mark = got
		_food_tick = sim.tick
	# saving up for the first barracks: past ten villagers, every other building waits until we can
	# also pay for it (otherwise houses and fields ate every bit of wood and clay, and some towns never
	# got a barracks or a single soldier)
	_reserve = {}
	if villagers.size() >= mini(barracks_at, max_villagers - 2) and bld.get("barracks", []).is_empty():
		_reserve = sim.build_cost(slot, "barracks")

	# our farms with room for another farmer, for _nearest_resource (one pass, not one per villager)
	_open_fields = []
	for f in bld.get("farm", []):
		if f.done and sim.has_food_left(f) and sim.claims.get(f.id, []).size() < int(sim.bdef(f).get("max_workers", 99)):
			_open_fields.append(f)
	# ---- idle villagers: help build, otherwise gather what we're short of
	var counts := {"food": 0, "wood": 0, "clay": 0, "metal": 0}
	for v in villagers:
		if v.st in ["gather", "return"]:
			var t := sim.ent(v.tgt)
			if not t.is_empty():
				var rt: String = sim._rtype(t)
				counts[rt] = counts.get(rt, 0) + 1
	var want := {"food": 0.40, "wood": 0.37, "clay": 0.13, "metal": 0.10}
	if me.techs.has("bronze_age") or villagers.size() > 14:
		want = {"food": 0.36, "wood": 0.32, "clay": 0.13, "metal": 0.19}
	# everyone eats: put enough extra hands on food to feed the whole population
	# (one farmer brings in roughly 35 food a minute at the farm's normal rate)
	if villagers.size() > 0:
		# (about 20 a minute on average soil since farms were slowed down; a bit less allows for winter)
		var per_farmer := maxf(4.0, 17.0 * float(sim.D.buildings.get("farm", {}).get("resource", {}).get("rate", 1.0)))
		want.food += clampf(float(me.get("upkeep_rate", 0.0)) / per_farmer / villagers.size(), 0.0, 0.5)
	if me.get("starving", false):
		want.food += 0.15
	# a working kiln eats clay: two more hands on it
	if bld.get("kiln", []).any(func(k): return k.done) and villagers.size() > 0:
		want.clay += 2.0 / villagers.size()
	# winter is coming: farms grow at half speed and everyone eats more. Through autumn, put by about
	# ten minutes of food (measured: towns that didn't lost a third to half of their people in winter)
	var winter_goal := 0
	var nxt := ""
	var order_s: Array = sim.D.get("game", {}).get("seasons", {}).get("order", []) if sim.season_ticks > 0 else []
	if order_s.size() > 0:
		nxt = str(order_s[(sim.tick / sim.season_ticks + sim.season_shift + 1) % order_s.size()])
	var cold_next: bool = nxt != "" and sim.D["game"]["seasons"]["list"].get(nxt, {}).get("cold", false)
	if cold_next or sim.season_def().get("cold", false):
		winter_goal = int(float(me.get("upkeep_rate", 0.0)) * 10.0)
	var winter_short: bool = int(res.get("food", 0)) < winter_goal
	# saving up for the Palace (it's what makes research fast): metal is what usually runs short,
	# soldiers and elite upgrades spent every bit of it
	_palace_save = upgrades and me.techs.has("palaces") and not bld.has("palace") and villagers.size() >= 18
	var pal_cost: Dictionary = sim.build_cost(slot, "palace") if sim.D.buildings.has("palace") else {}
	if _palace_save and int(res.get("metal", 0)) < int(pal_cost.get("metal", 0)) + 20:
		want.metal += 0.1
	# (and wood: houses, fields and soldiers spent it as fast as it came, so the Palace never got its 300)
	if _palace_save and int(res.get("wood", 0)) < int(pal_cost.get("wood", 0)) + 20:
		want.wood += 0.12
		# (capped at the wood we have, and not at all once the saving has lapsed: see _pal_lapsed)
		if not _pal_lapsed(sim, res, pal_cost):
			_reserve["wood"] = maxi(int(_reserve.get("wood", 0)), mini(int(pal_cost.get("wood", 0)), int(res.get("wood", 0))))
	# (in the winter itself too, while it lasts: no more mouths than the store can feed)
	if winter_short and villagers.size() > 0:
		var short_part := clampf(float(winter_goal - int(res.get("food", 0))) / maxf(1.0, float(winter_goal)), 0.0, 1.0)
		want.food += 0.1 + 0.2 * short_part
	# out of room and short of what a house costs (clay, usually): get some hands on it now
	if me.pop_cap - me.pop <= 4 and me.pop_cap < sim.max_pop:
		for r in sim.build_cost(slot, "house"):
			if res.get(r, 0) < int(sim.build_cost(slot, "house")[r]) * 2 and want.has(r):
				want[r] += 0.15
	# no barracks yet and can't pay for one: get hands on what it still needs (clay, usually)
	if villagers.size() >= mini(barracks_at, max_villagers - 2) and bld.get("barracks", []).size() < (army_buildings if villagers.size() >= mini(10, max_villagers - 2) else 1):
		var bc: Dictionary = sim.build_cost(slot, "barracks")
		for r in bc:
			if res.get(r, 0) < int(bc[r]) and want.has(r):
				want[r] += 0.12
	# lean away from what we're hoarding, toward what we're short of
	for r in want:
		var have: int = res.get(r, 0)
		if r == "food" and winter_short:
			continue        # (still putting food by for the winter: not hoarding)
		if have > 700:
			want[r] *= 0.15
		elif have > 400:
			want[r] *= 0.45
		elif have < 60:
			want[r] *= 1.5
	# farms and houses are wood: keep wood coming while there are fields to lay out
	var farm_count: int = bld.get("farm", []).size()
	if res.get("wood", 0) < 150 and farm_count * int(sim.D.buildings.get("farm", {}).get("max_workers", 99)) < want.food * villagers.size():
		want.wood *= 1.6
	# out of room for people and nobody at all gathering what a house needs: move two over right now
	# (waiting for the usual rebalance below could leave the town stuck at its cap for minutes)
	if me.pop_cap - me.pop <= 2 and me.pop_cap < sim.max_pop and villagers.size() >= 4:
		for r in sim.build_cost(slot, "house"):
			if res.get(r, 0) < int(sim.build_cost(slot, "house")[r]) and counts.get(r, 0) == 0:
				var moved := 0
				for v in villagers:
					if moved >= 2:
						break
					if v.st == "gather" and v.carry_n == 0:
						var t := sim.ent(v.tgt)
						if not t.is_empty() and sim._rtype(t) != r and counts.get(sim._rtype(t), 0) >= 3:
							var target := _nearest_resource(sim, v, r)
							if not target.is_empty():
								cmds.append({"t": "gather", "ids": [v.id], "tgt": target.id})
								counts[sim._rtype(t)] -= 1
								counts[r] = counts.get(r, 0) + 1
								moved += 1
	# every ~20 s, move a few workers from the most over-staffed job to the most needed one
	if _n % _every(100 if winter_short else 200) == 0 and villagers.size() >= 8:
		var over := ""
		var under := ""
		var worst_over := 0.0
		var worst_under := 0.0
		for r in want:
			var gap: float = counts[r] - want[r] * villagers.size()
			if gap > worst_over:
				worst_over = gap
				over = r
			if -gap > worst_under:
				worst_under = -gap
				under = r
		# (nobody at all on something we need: move someone from the biggest job, even when no job
		# is over-staffed: a town with nobody on clay can't build houses, ever)
		var need_one: bool = under != "" and counts.get(under, 0) == 0 and worst_under >= 1
		if need_one and (over == "" or worst_over < 2):
			over = ""
			for r in counts:
				if r != under and counts[r] >= 3 and (over == "" or counts[r] > counts[over]):
					over = r
			worst_over = 2.0
		if over != "" and under != "" and worst_over >= 2 and (worst_under >= 2 or need_one):
			var move := mini(int(worst_over / 2), 4)
			for v in villagers:
				if move <= 0:
					break
				if v.st == "gather" and v.carry_n == 0:
					var t := sim.ent(v.tgt)
					if not t.is_empty() and sim._rtype(t) == over:
						var target := _nearest_resource(sim, v, under)
						if not target.is_empty():
							cmds.append({"t": "gather", "ids": [v.id], "tgt": target.id})
							counts[over] -= 1
							counts[under] += 1
							move -= 1
	# stuck gatherers: 'gather' on the same node with nothing more in hand for 30 s (a tree they can't
	# reach: 19 of 30 villagers once stood at one for 7 minutes) go to another node of the same kind
	var seen := {}
	for v in villagers:
		seen[v.id] = true
		if v.st != "gather":
			_carry.erase(v.id)
			continue
		var tg := int(v.get("tgt", 0))
		var cn := int(v.get("carry_n", 0))
		var rec: Array = _carry.get(v.id, [])
		if rec.is_empty() or int(rec[0]) != tg or int(rec[1]) != cn:
			_carry[v.id] = [tg, cn, sim.tick]
		elif sim.tick - int(rec[2]) >= 300:
			var stuck := sim.ent(tg)
			_carry[v.id] = [tg, cn, sim.tick]
			if not stuck.is_empty() and stuck.get("k", "") != "b":
				var other := sim.nearest_resource(sim.center_milli(v), sim._rtype(stuck), 24, func(t): return int(t.id) != tg)
				if other.is_empty():
					other = _nearest_resource(sim, v, "food" if sim._rtype(stuck) != "food" else "wood")
				if not other.is_empty() and int(other.id) != tg:
					cmds.append({"t": "gather", "ids": [v.id], "tgt": other.id})
	if _n % _every(600) == 0:
		for id in _carry.keys():
			if not seen.has(id):
				_carry.erase(id)
	var sent := 0
	for v in villagers:
		if v.st != "idle":
			continue
		# a dozen a turn is plenty (the rest get their turn next time; searching for work isn't free)
		sent += 1
		if sent > 12:
			break
		if unfinished.size() > 0:
			cmds.append({"t": "work", "ids": [v.id], "tgt": unfinished[0].id})
			continue
		var best_t := "food"
		var best_gap := -999.0
		for r in want:
			var gap: float = want[r] * maxi(villagers.size(), 1) - counts[r]
			if gap > best_gap:
				best_gap = gap
				best_t = r
		var target := _nearest_resource(sim, v, best_t)
		if target.is_empty():
			target = _nearest_resource(sim, v, "wood")
			best_t = "wood"        # (count them where they actually went)
		if not target.is_empty():
			cmds.append({"t": "gather", "ids": [v.id], "tgt": target.id})
			counts[best_t] = counts.get(best_t, 0) + 1

	# ---- economy
	var queued_vills := 0
	for q in tc.queue:
		if q.k == "u":
			queued_vills += 1
	# (hoarding thousands at a full army: a few more hands, more towers, every upgrade it can pay for)
	if villagers.size() + queued_vills < max_villagers + (6 if _hoard else 0) and tc.queue.size() < 2 and _afford(sim, sim.unit_cost(slot, "villager")):
		cmds.append({"t": "train", "b": tc.id, "u": "villager"})
	var building_house := unfinished.any(func(b): return b.type == "house")
	if me.pop_cap - me.pop <= 4 and me.pop_cap < sim.max_pop and not building_house:
		_build(sim, cmds, villagers, tc, "house")
	if villagers.size() >= 8 and not bld.has("storehouse"):
		_build(sim, cmds, villagers, tc, "storehouse", 6)
	_remote_storehouse(sim, cmds, villagers, tc, bld)
	var farms: int = bld.get("farm", []).size()
	var wild_food := sim.nearest_resource(sim.center_milli(tc), "food", 14)
	# enough farm spots for the villagers we want on food (each farm only takes max_workers)
	var per_farm := maxi(1, int(sim.D.buildings.get("farm", {}).get("max_workers", 99)))
	var food_hands := ceili(want.food * villagers.size())
	var need_farms := mini(20, ceili(float(food_hands) / per_farm) if per_farm < 99 else villagers.size() / 3)
	# short of food: under 200, or under two minutes of what everyone eats
	var food_short: bool = res.get("food", 0) < maxi(200, int(float(me.get("upkeep_rate", 0.0)) * 2.0)) or winter_short
	# only lay out another field when every farm we have (or are building) is spoken for
	var free_farms := 0
	for fb in bld.get("farm", []):
		if not fb.done or sim.claims.get(fb.id, []).size() < per_farm:
			free_farms += 1
	if villagers.size() >= 7 and farms < need_farms and free_farms == 0 and (farms < 2 or wild_food.is_empty() or food_short or farms * 2 < need_farms):
		_build_farm(sim, cmds, villagers, tc, bld)
	if villagers.size() >= mini(barracks_at, max_villagers - 2) and bld.get("barracks", []).size() < (army_buildings if villagers.size() >= mini(10, max_villagers - 2) else 1):
		_build(sim, cmds, villagers, tc, "barracks", 5)
	# (sooner when enemy archers have come: slingers are the answer to them)
	if villagers.size() >= (8 if _saw_archers else 14) and bld.has("barracks") and not bld.has("archery_range"):
		_build(sim, cmds, villagers, tc, "archery_range", 5)
	# later on: a Palace, for the Research the advanced upgrades need
	if upgrades and me.techs.has("bronze_age") and villagers.size() >= 18:
		if me.techs.has("palaces") and not bld.has("palace"):
			_build(sim, cmds, villagers, tc, "palace", 6)
		# a Temple once there are bricks to spare (royal guard, medicine and the like are researched there)
		if bld.has("smithy") and not bld.has("temple") and (bld.has("palace") or not me.techs.has("palaces")):
			_build(sim, cmds, villagers, tc, "temple", 6)
	# scholars: villagers into the Palace to write research faster (it holds 3)
	for pb in bld.get("palace", []):
		var want_s := mini(int(sim.bdef(pb).get("garrison", 3)), 3) if villagers.size() >= 16 else 0
		if pb.done and pb.get("garrison", []).size() < want_s and _n % _every(60) == 0:
			for v in villagers:
				if v.st in ["gather", "idle"] and v.carry_n == 0:
					cmds.append({"t": "garrison", "ids": [v.id], "tgt": pb.id})
					break
	# claim ruins near home with an Outpost (one going up at a time)
	if villagers.size() >= 10 and _n % _every(150) == 0 and not unfinished.any(func(b): return b.type == "outpost"):
		_claim_ruin(sim, cmds, villagers, tc)
	# a kiln to fire bricks (smithy, temple and watchtower need them)
	if villagers.size() >= 13 and not bld.has("kiln"):
		_build(sim, cmds, villagers, tc, "kiln", 5)
	# (the kiln leaves enough clay for the barracks and a house: it used to burn every lump into
	# bricks, and an AI with no barracks never got one)
	var clay_keep := 20
	# (only for the first two: hard's third one kept the kiln cold all game)
	if bld.get("barracks", []).size() < mini(army_buildings, 2):
		clay_keep += int(sim.build_cost(slot, "barracks").get("clay", 0))
	if not _reserve.is_empty():
		clay_keep = maxi(clay_keep, int(_reserve.get("clay", 0)) + 20)
	for k in bld.get("kiln", []):
		# the kiln only works with a villager in it (JOB-1): put one there while bricks are wanted and
		# clay can be spared, take them off again when not
		var brick_goal := 160
		if me.techs.has("palaces") and not bld.has("palace"):
			brick_goal = int(pal_cost.get("bricks", 200))
		elif bld.get("watchtower", []).size() < 2:
			brick_goal = 160 + int(sim.build_cost(slot, "watchtower").get("bricks", 0))
		if me.techs.has("bronze_age") and not bld.has("temple"):
			brick_goal = maxi(brick_goal, 200)
		var want_bricks: bool = k.done and res.get("bricks", 0) < brick_goal and res.get("clay", 0) >= 60 + clay_keep
		var at: Array = sim.claims.get(k.id, [])
		if want_bricks and at.is_empty() and villagers.size() > 0 and _n % _every(20) == 0:
			# (the first free hand from a different place in the list each time)
			var off: int = (_n / _every(20)) % villagers.size()
			for i in villagers.size():
				var w: Dictionary = villagers[(off + i) % villagers.size()]
				if w.st in ["gather", "idle"] and int(w.get("carry_n", 0)) == 0:
					cmds.append({"t": "work", "ids": [w.id], "tgt": k.id})
					break
		elif not want_bricks and at.size() > 0 and not k.get("cbatch", false):
			cmds.append({"t": "stop", "ids": at})
	if villagers.size() >= 16 and not bld.has("smithy"):
		_build(sim, cmds, villagers, tc, "smithy", 5)
	# one or two watchtowers by the Village Center by mid game (raids on the villagers decided most games)
	var towers: int = bld.get("watchtower", []).size()
	if villagers.size() >= 15 and towers < (4 if _hoard else 1 if sim.tick < 9000 and not bld.has("palace") else 2) and bld.has("kiln") \
			and not unfinished.any(func(b): return b.type == "watchtower") and int(res.get("bricks", 0)) >= int(sim.build_cost(slot, "watchtower").get("bricks", 0)) + (int(pal_cost.get("bricks", 0)) if _palace_save and towers > 0 else 0):
		_build(sim, cmds, villagers, tc, "watchtower", 3)
	# later on: Bartering, a market, and swapping big surpluses for what's short
	if upgrades and me.techs.has("tools") and villagers.size() >= 20:
		if me.techs.has("bartering") and not bld.has("market"):
			_build(sim, cmds, villagers, tc, "market", 6)
	if sim.has_market(slot) and _n % _every(50) == 0:
		var rich := ""
		var poor := ""
		for r in ["food", "wood", "clay", "metal"]:
			if res.get(r, 0) > 900 and (rich == "" or res[r] > res[rich]):
				rich = r
			if res.get(r, 0) < 150 and (poor == "" or res[r] < res[poor]):
				poor = r
		if rich != "" and poor != "" and sim.trade_quote(rich, poor, 100) >= 40:
			cmds.append({"t": "trade", "give": rich, "get": poor, "n": 100})
	# ---- upgrades: research points only, instant. Buy the next one on the list we can afford.
	_research(sim, cmds, me, bld, upgrades, villagers.size())
	# tier 2: once in the Bronze Age, spend spare metal turning its soldiers into Elites
	if upgrades and me.techs.has("bronze_age") and not _palace_save:
		for b in bld.get("barracks", []) + bld.get("archery_range", []):
			if not b.done or not b.queue.is_empty():
				continue
			for t in sim.bdef(b).get("researches", []):
				var td: Dictionary = sim.D.techs.get(t, {})
				if not td.has("upgrades_unit") or me.techs.has(t) or sim._tech_queued(slot, t):
					continue
				var cost: Dictionary = td.get("cost", {})
				if _afford(sim, cost) and int(me.res.get("metal", 0)) >= int(cost.get("metal", 0)) + 60:
					cmds.append({"t": "research", "b": b.id, "tech": t})
					break
	# ---- found a civilization, then research its own upgrades
	if sim.can_choose_civ(slot):
		var opts := []
		for c in sim.D.civs:
			if sim.D.civs[c].get("selectable", true):
				opts.append(c)
		if opts.size() > 0:
			# the civs shuffled by the map's seed, seat i gets the i-th (seats k and k+5 used to get the
			# same civ, and seat 1 was always seat 0's plus three). Integer LCG: the same on every machine.
			var h: int = (sim.map_seed % 1000003) * 7 + (sim.map_seed / 1000003) % 97 + 1
			for i in range(opts.size() - 1, 0, -1):
				h = (h * 1103515245 + 12345) % 2147483648
				var j: int = (h / 65536) % (i + 1)
				var sw = opts[i]
				opts[i] = opts[j]
				opts[j] = sw
			cmds.append({"t": "choose_civ", "civ": opts[slot % opts.size()]})

	# ---- army
	# defend: enemies close to the town center get attacked by everyone free
	var tcc := sim.center_milli(tc)
	var intruder := {}
	# the first enemy (lowest id) within 14 tiles of the town center, looked up in the grid
	for id in sim.units_near(tcc, 14 * Sim.M):
		var e: Dictionary = sim.ents[id]
		if sim.is_enemy(slot, e.owner) and (intruder.is_empty() or e.id < intruder.id):
			intruder = e
		if e.owner >= 0 and sim.is_enemy(slot, e.owner) and "archer" in sim.udef(e).get("tags", []):
			_saw_archers = true
	# economy first: past a small guard, no more soldiers until the village is three-quarters grown
	# (they ate the food new villagers needed, and a town that lost workers to a raid never recovered)
	# (but not while the town was hit in the last two minutes: an early rush found it with no soldiers)
	if not intruder.is_empty():
		_hit_tick = sim.tick
	# (hard: the army from 22 of its 34 villagers on, like normal's 22 of 30: booming to 25 let normal's
	# army come first, and it lost)
	var booming: bool = villagers.size() < int(max_villagers * (0.65 if difficulty == "hard" else 0.75)) and army.size() >= boom_guard and intruder.is_empty() and (_hit_tick < 0 or sim.tick - _hit_tick > 1200)
	# (easy: no more than 8 soldiers before minute 15)
	var army_full: bool = army.size() >= (mini(max_army, 8) if difficulty == "easy" and sim.tick < 9000 else max_army) or (difficulty == "easy" and sim.tick % 600 >= 300)
	var stock := 0
	for r in ["food", "wood", "clay", "metal"]:
		stock += int(res.get(r, 0))
	_hoard = army.size() >= max_army and stock >= 3000
	# autumn: no bigger army than the food coming in can carry through the winter (everyone's upkeep at
	# most 0.7 of the food brought in a minute; big armies starved by 14-39 soldiers in the winter). The
	# surplus goes out to fight rather than standing at home eating.
	var upkeep_cap: bool = cold_next and not sim.season_def().get("cold", false) and _food_inc >= 0 and army.size() >= 5 \
			and float(me.get("upkeep_rate", 0.0)) * 10.0 > 7.0 * float(_food_inc)
	if upkeep_cap:
		army_full = true
	# no more mouths to feed while the food doesn't keep up (an army that outgrew its farms starved the
	# whole town, villagers first): unless we're being attacked, wait until there's a minute's food put by
	var hungry: bool = me.get("starving", false) or (int(res.get("food", 0)) < int(float(me.get("upkeep_rate", 0.0))) and army.size() >= 5)
	# (and through autumn and winter, while the winter's food isn't put by, past a guard of ten)
	# (and while the food coming in each minute doesn't cover what everyone eats, more so before winter,
	# unless a good ten minutes of food is put by)
	if _food_inc >= 0 and army.size() >= 5 and int(res.get("food", 0)) < int(float(me.get("upkeep_rate", 0.0)) * 10.0):
		var need: float = float(me.get("upkeep_rate", 0.0)) * (1.25 if cold_next else 1.0)
		if float(_food_inc) < need:
			hungry = true
	# (and no more soldiers while the food store is under 200, for an army of ten or more and from autumn
	# on: at any size it held every army at its guard of four, the food store sits under 200 early on)
	if int(res.get("food", 0)) < 200 and army.size() >= maxi(guard, 1) and (army.size() >= 10 or cold_next or sim.season_def().get("cold", false)):
		hungry = true
	var hold: bool = (hungry or (winter_short and army.size() >= 10)) and intruder.is_empty()
	# Slavery rule on: two or three Slavers, kept apart from the army and sent after enemy villagers
	var slavers := army.filter(func(u): return "slaver" in sim.udef(u).get("tags", []))
	if sim.slavery_on and slavers.size() > 0:
		army = army.filter(func(u): return not "slaver" in sim.udef(u).get("tags", []))
		if _n % _every(50) == 0:
			var prey := _enemy_villager(sim, tc)
			var free_s := slavers.filter(func(u): return u.st != "attack")
			if not prey.is_empty() and free_s.size() > 0:
				cmds.append({"t": "attack", "ids": free_s.map(func(u): return u.id), "tgt": prey.id})
	if sim.slavery_on and slavers.size() < 3 and army.size() >= 5 and not hold and not booming:
		for b in bld.get("barracks", []):
			if b.done and b.queue.size() < 2 and "slaver" in sim.bdef(b).get("trains", []) and _afford(sim, sim.unit_cost(slot, "slaver")):
				cmds.append({"t": "train", "b": b.id, "u": "slaver"})
				break
	# a small guard from the first barracks on (before, the first soldier came at twelve villagers and an
	# early rush of four spearmen at minute 3 met nobody)
	var guarding: bool = army.size() < guard and villagers.size() >= mini(barracks_at, max_villagers - 2)
	# Palace saving lapses after 3 minutes without getting any closer to it (it blocked all training
	# for 12+ minutes in a town whose gatherers had stalled)
	var pal_hold: bool = _palace_save and army.size() >= 10 and not _pal_lapsed(sim, res, pal_cost)
	for b in [] if (booming or army_full or hold) and not guarding else bld.get("barracks", []) + bld.get("archery_range", []):
		if b.done and b.queue.size() < 2 and (villagers.size() >= mini(12, max_villagers - 2) or guarding):
			var opts: Array = sim.bdef(b).get("trains", []).filter(func(u): return not sim.D.units.get(u, {}).has("rule"))
			var pick: String = opts[(sim.tick / 100 + b.id) % opts.size()]
			if guarding:
				pick = opts[0]
			elif _saw_tower and "axeman" in opts and (_n + b.id) % 2 == 0:
				pick = "axeman"
			# (enemy archers seen: slingers, they hit archers extra hard)
			if _saw_archers and "slinger" in opts:
				pick = "slinger"
			# (past a guard of ten, the metal for the Palace isn't spent on soldiers)
			if pal_hold and int(sim.unit_cost(slot, pick).get("metal", 0)) > 0:
				pick = opts[0]
				if int(sim.unit_cost(slot, pick).get("metal", 0)) > 0 and int(res.get("metal", 0)) - int(sim.unit_cost(slot, pick).get("metal", 0)) < int(sim.build_cost(slot, "palace").get("metal", 0)):
					continue
			# (nor the Palace's wood)
			if pal_hold and int(res.get("wood", 0)) - int(sim.unit_cost(slot, pick).get("wood", 0)) < int(pal_cost.get("wood", 0)):
				continue
			if sim.has_reqs(slot, sim.D.units[pick].get("requires", [])) and _afford(sim, sim.unit_cost(slot, pick)):
				cmds.append({"t": "train", "b": b.id, "u": pick})
			elif _afford(sim, sim.unit_cost(slot, opts[0])):
				cmds.append({"t": "train", "b": b.id, "u": opts[0]})
	var idle_army := army.filter(func(u): return u.st == "idle")
	# (every decision: help used to arrive 130-290 s after a teammate's raid began)
	if intruder.is_empty() and int(me.get("team", 0)) != 0:
		if _help_team(sim, cmds, me, army):
			return cmds
	if not intruder.is_empty():
		var defenders := army.filter(func(u): return u.st != "attack")
		# (archers: defend() decides who goes after them; melee alone only chased them round in circles)
		if "archer" in sim.udef(intruder).get("tags", []):
			defenders = []
		if defenders.size() > 0:
			cmds.append({"t": "attack", "ids": defenders.map(func(u): return u.id), "tgt": intruder.id})
		return cmds
	# an enemy tower going up (or up) close to our Village Center: the whole army on it, now (tower creep
	# won 9 of 9 games while the waves went round it); from then on half the soldiers are axemen
	if army.size() >= 3 and _n % _every(30) == 0:
		var tw := _creep_tower(sim, tc)
		if not tw.is_empty():
			_saw_tower = true
			var go := army.filter(func(u): return u.st != "attack" or int(u.tgt) != int(tw.id))
			# (axemen first in the list: their blows count extra on buildings)
			go = go.filter(func(u): return u.type == "axeman") + go.filter(func(u): return u.type != "axeman")
			if go.size() > 0:
				cmds.append({"t": "attack", "ids": go.map(func(u): return u.id), "tgt": tw.id})
			return cmds
	# (capped at 20: waves of 23-44 never went against armies of 19-27 at the population cap)
	var wave_size := mini(wave_base + attack_wave * wave_growth, 20)
	# a full army that can't grow any more goes anyway (rather than standing at home all game)
	if army_full and difficulty != "easy":
		wave_size = mini(wave_size, wave_base)      # (but still as a proper group, not one at a time)
	var target := _enemy_target(sim, tc) if sim.tick > first_attack and (idle_army.size() >= wave_size or idle_army.size() >= wave_base and _n % _every(50) == 0) else {}
	# (an enemy with under three soldiers: a first-wave-sized group is plenty)
	if not target.is_empty() and idle_army.size() < wave_size and int(sim.mil_count.get(int(target.owner), 0)) >= 3:
		target = {}
	# strong enough? Measured against the army of the player we'd be attacking (with several enemies,
	# all their armies added together are almost never smaller than ours)
	var their_army: int = int(sim.mil_count.get(int(target.get("owner", -1)), 0)) if not target.is_empty() else 0
	var ratio := attack_ratio
	var alive := sim.players.filter(func(p): return p.alive).size()
	if alive >= 5 and not target.is_empty():
		# many neighbours: only what stands at home by their Village Center counts (the rest is out fighting
		# someone else), and 1.1 is enough (at 1.3 nobody ever moved before their army was full)
		ratio = minf(ratio, 1.1)
		their_army = _army_at_home(sim, int(target.owner))
	elif sim.tick > 12000:
		# late in a small game: a bit less caution every five minutes past minute 20, down to 0.9
		# (stalemates went on for an hour)
		ratio = maxf(0.9, ratio - 0.1 * float((sim.tick - 12000) / 3000 + 1))
	if not target.is_empty() and (army.size() >= their_army * ratio or army_full):
		# still under a tower (no way round): the whole wave on the tower first (and from now on, half
		# the barracks' soldiers are axemen: their blows count extra on buildings)
		var tw := _covering_tower(sim, target)
		if not tw.is_empty():
			target = tw
			_saw_tower = true
		cmds.append({"t": "attack", "ids": idle_army.map(func(u): return u.id), "tgt": target.id})
		attack_wave += 1
	elif idle_army.size() > 0 and _n % _every(100) == 0:
		# gather the army in front of the town center (only those not already there)
		var rally := Vector2i(tc.tx + 4, tc.ty + 4)
		var far := idle_army.filter(func(u): return maxi(absi(sim.tile_of(u).x - rally.x), absi(sim.tile_of(u).y - rally.y)) > 8)
		if far.size() > 0:
			cmds.append({"t": "move", "ids": far.map(func(u): return u.id), "x": rally.x, "y": rally.y})
	return cmds


func _nearest_resource(sim: Sim, from: Dictionary, rtype: String) -> Dictionary:
	var c := sim.center_milli(from)
	# first choice: what's closest to the Village Center or a storehouse (shortest trips home)
	var home := sim.resource_near_dropoff(slot, rtype, c, 14)
	if not home.is_empty() and rtype != "food":
		return home
	var best := home if not home.is_empty() else sim.nearest_resource(c, rtype, 18)
	if best.is_empty():
		# used up around here: look further out (then anywhere), rather than standing idle
		for far in [40, sim.N]:
			best = sim.nearest_resource(c, rtype, far)
			if not best.is_empty():
				return best
	var best_d := 1 << 60
	if not best.is_empty():
		var bc := sim.center_milli(best)
		best_d = (bc.x - c.x) * (bc.x - c.x) + (bc.y - c.y) * (bc.y - c.y)
	# our own farms with a free spot count as food sources too (listed once per turn, in think)
	for t in (_open_fields if rtype == "food" else []):
		if sim.claims.get(t.id, []).size() < int(sim.bdef(t).get("max_workers", 99)):
			var tc := sim.center_milli(t)
			var d: int = (tc.x - c.x) * (tc.x - c.x) + (tc.y - c.y) * (tc.y - c.y)
			if d < best_d:
				best_d = d
				best = t
	if best_d > (18 * Sim.M) * (18 * Sim.M):
		return {}
	return best


func _enemy_target(sim: Sim, tc: Dictionary) -> Dictionary:
	var best := {}
	var best_d := 1 << 60
	var c := sim.center_milli(tc)
	# a player down to a handful of people is finished off first (a crippled player off to the side
	# used to be left alone for 30+ minutes while waves went at the nearest town)
	var weak := {}
	for pl in sim.players:
		if pl.alive and sim.is_enemy(slot, pl.slot) and int(pl.get("pop", 0)) < 5:
			weak[pl.slot] = true
	# only the enemies' own building lists (not every unit and building on the map); ties to the lower id
	for pl in sim.players:
		# (not a dead player's leftover buildings: the last two armies both marched on one, 100+ tiles off)
		if not pl.alive or not sim.is_enemy(slot, pl.slot):
			continue
		for id in sim.buildings_of(pl.slot):
			var t: Dictionary = sim.ents[id]
			var p := sim.center_milli(t)
			var d: int = (p.x - c.x) * (p.x - c.x) + (p.y - c.y) * (p.y - c.y)
			if weak.has(int(pl.slot)):
				d /= 16
			# under a tower's guns (archers in it cost us 51-87 soldiers a game): go round, to what isn't
			# covered (counted as twice as far), unless it's the tower itself
			elif not _covering_tower(sim, t).is_empty():
				d *= 4
			if d < best_d or (d == best_d and not best.is_empty() and t.id < best.id):
				best_d = d
				best = t
	return best


## The first (lowest id) enemy tower (finished or going up) of a living player within 15 tiles of our
## Village Center, or {}.
func _creep_tower(sim: Sim, tc: Dictionary) -> Dictionary:
	var c := sim.center_milli(tc)
	for pl in sim.players:
		if not pl.alive or not sim.is_enemy(slot, pl.slot):
			continue
		for id in sim.buildings_of(pl.slot):
			var w: Dictionary = sim.ents[id]
			if sim.bdef(w).get("is_capital", false) or int(sim.bdef(w).get("attack", 0)) <= 0:
				continue
			var q := sim.center_milli(w)
			if maxi(absi(q.x - c.x), absi(q.y - c.y)) <= 15 * Sim.M:
				return w
	return {}


## The first (lowest id) finished enemy tower whose guns reach building t (not t itself), or {}.
func _covering_tower(sim: Sim, t: Dictionary) -> Dictionary:
	var p := sim.center_milli(t)
	for id in sim.buildings_of(int(t["owner"])):
		var w: Dictionary = sim.ents[id]
		if w["id"] == t["id"] or not w["done"] or sim.bdef(w).get("is_capital", false) or int(sim.bdef(w).get("attack", 0)) <= 0:
			continue
		var r: int = (int(sim.bdef(w).get("range", 0)) + 2) * Sim.M
		var q := sim.center_milli(w)
		if absi(q.x - p.x) <= r and absi(q.y - p.y) <= r:
			return w
	return {}


## A player's finished Village Center (their first), or {}.
func _capital_of(sim: Sim, who: int) -> Dictionary:
	for id in sim.buildings_of(who):
		var b: Dictionary = sim.ents[id]
		if b["done"] and sim.bdef(b).get("is_capital", false):
			return b
	return {}


## The first (lowest id) enemy soldier within 14 tiles of a player's Village Center, or {}.
func _raider_near(sim: Sim, who: int, cap: Dictionary) -> Dictionary:
	var best := {}
	for id in sim.units_near(sim.center_milli(cap), 14 * Sim.M):
		var e: Dictionary = sim.ents[id]
		if sim.is_enemy(who, e["owner"]) and e["owner"] >= 0 and sim.is_military(e) and (best.is_empty() or e["id"] < best["id"]):
			best = e
	return best


## How many soldiers a player has standing within 20 tiles of their own Village Center.
func _army_at_home(sim: Sim, who: int) -> int:
	var cap := _capital_of(sim, who)
	if cap.is_empty():
		return int(sim.mil_count.get(who, 0))
	var n := 0
	for id in sim.units_near(sim.center_milli(cap), 20 * Sim.M):
		var e: Dictionary = sim.ents[id]
		if e["owner"] == who and sim.is_military(e):
			n += 1
	return n


## The nearest enemy villager to our Village Center (for the Slavers), or {}.
func _enemy_villager(sim: Sim, tc: Dictionary) -> Dictionary:
	var best := {}
	var best_d := 1 << 60
	var c := sim.center_milli(tc)
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e["k"] != "u" or e["owner"] < 0 or not sim.is_enemy(slot, e["owner"]) or e.has("slave") or not sim.udef(e).get("can_build", false):
			continue
		if "leader" in sim.udef(e).get("tags", []):
			continue
		var p := sim.center_milli(e)
		var d: int = (p.x - c.x) * (p.x - c.x) + (p.y - c.y) * (p.y - c.y)
		if d < best_d:
			best_d = d
			best = e
	return best


## Teammates: the army goes to one whose Village Center is being raided, and (with a market) spare
## materials go to one that is starving, short or under attack. True when the army was sent.
func _help_team(sim: Sim, cmds: Array, me: Dictionary, army: Array) -> bool:
	var sent_army := false
	for p in sim.players:
		var who: int = p["slot"]
		if who == slot or not p["alive"] or sim.is_enemy(slot, who):
			continue
		var cap := _capital_of(sim, who)
		if cap.is_empty():
			continue
		var raider := _raider_near(sim, who, cap)
		# their Village Center took a hit since our last look: whoever is near it
		var hp0 := int(_ally_hp.get(who, int(cap["hp"])))
		_ally_hp[who] = int(cap["hp"])
		if raider.is_empty() and int(cap["hp"]) < hp0:
			for id in sim.units_near(sim.center_milli(cap), 20 * Sim.M):
				var e: Dictionary = sim.ents[id]
				if sim.is_enemy(who, e["owner"]) and e["owner"] >= 0 and (raider.is_empty() or e["id"] < raider["id"]):
					raider = e
		if not raider.is_empty() and not sent_army:
			var go := army.filter(func(u): return u.st != "attack")
			if go.size() >= 3:
				cmds.append({"t": "attack", "ids": go.map(func(u): return u.id), "tgt": raider.id})
				sent_army = true
		var pr: Dictionary = p["res"]
		# a teammate with no food or no villagers left: food now, even from a small store (we keep 200)
		if _n % _every(50) == 0 and (_n / _every(50)) % 6 == 0 and sim.has_market(slot) and "food" in sim.tradeable() and int(me.res.get("food", 0)) >= 250 and int(me.res.get("food", 0)) < 500 \
				and (int(pr.get("food", 0)) <= 0 or _villagers_of(sim, who) == 0):
			cmds.append({"t": "send", "to": who, "r": "food", "n": mini(200, int(me.res.get("food", 0)) - 200)})
		if sim.has_market(slot) and _n % _every(50) == 0 and (_n / _every(50)) % 6 == 0:
			for r in ["food", "wood", "clay", "metal"]:
				var short: bool = int(pr.get(r, 0)) < 150 or (r == "food" and p.get("starving", false))
				if (short or not raider.is_empty() and int(pr.get(r, 0)) < 300) and int(me.res.get(r, 0)) >= 500 and r in sim.tradeable():
					cmds.append({"t": "send", "to": who, "r": r, "n": 200})
	return sent_army


func _villagers_of(sim: Sim, who: int) -> int:
	var n := 0
	for id in sim.owned_active(who):
		var e: Dictionary = sim.ents[id]
		if e["k"] == "u" and e["owner"] == who and sim.udef(e).get("can_build", false):
			n += 1
	return n


func _claim_ruin(sim: Sim, cmds: Array, villagers: Array, tc: Dictionary) -> void:
	if not sim.D.buildings.has("outpost") or not _spare(sim, sim.build_cost(slot, "outpost"), "outpost"):
		return
	var best := {}
	var bd := 30 * Sim.M
	for id in sim.ruins:
		var r: Dictionary = sim.ents.get(id, {})
		if r.is_empty() or not sim.ent(int(r.get("site", 0))).is_empty():
			continue
		var a := sim.center_milli(tc)
		var b := sim.center_milli(r)
		var d := maxi(absi(a.x - b.x), absi(a.y - b.y))
		if d < bd:
			bd = d
			best = r
	if best.is_empty():
		return
	for y in range(best.ty - 1, best.ty + 3):
		for x in range(best.tx - 1, best.tx + 3):
			if sim.can_place(slot, "outpost", x, y) and sim.ruin_for_outpost(x, y).get("id", 0) == best.id:
				var builder: Dictionary = villagers[(sim.tick / 10) % villagers.size()]
				cmds.append({"t": "build", "ids": [builder.id], "b": "outpost", "x": x, "y": y})
				return


func _build(sim: Sim, cmds: Array, villagers: Array, tc: Dictionary, type: String, min_r := 3) -> void:
	if not sim.D.buildings.has(type) or not _spare(sim, sim.build_cost(slot, type), type):
		return
	if villagers.is_empty() or sim.tick < int(_no_room.get(type, 0)):
		return
	var n := int(sim.D.buildings[type].get("size", 1))
	var cx: int = tc.tx + 1
	var cy: int = tc.ty + 1
	# a big town spreads out further from its center
	var reach := 14 + int(sim.buildings_of(slot).size() / 6)
	for r in range(min_r, mini(reach, 40)):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var x := cx + dx
				var y := cy + dy
				# leave a one-tile gap around buildings so paths stay open
				if sim.area_free(x - 1, y - 1, n + 2) and sim.can_place(slot, type, x, y):
					var builder: Dictionary = villagers[(sim.tick / 10) % villagers.size()]
					cmds.append({"t": "build", "ids": [builder.id], "b": type, "x": x, "y": y})
					return
	_no_room[type] = sim.tick + 300   # nowhere to put it: try again in 30 s


## Upgrades cost research points only and are instant. Work down a priority list and buy the first
## one we can research now (needs its building, its requirements and the points). Our civilization's
## own upgrades come right after Palaces (a Palace and its scholars write research much faster).
## (the cheap ones with a direct effect first: a tools-first computer player won 7 of 9 test games against
## bronze-age-first ones)
const RESEARCH_ORDER := ["pottery", "tools", "irrigation", "bronze_age", "beaten_paths", "palaces",
	"bronze_weapons", "plough", "bronze_axes", "military_drill", "fletching", "bronze_armor", "bartering",
	"shaft_mining", "town_watch", "masonry", "wheel", "paved_roads", "recurve_practice", "medicine"]
## How many of the next upgrades on the list it looks at: it buys the first of them it can pay for
## (rather than saving up for one while points pile up), but never runs further down the list than this,
## so a dear one near the top still comes soon.
const RESEARCH_LOOKAHEAD := 3
## These are always saved up for (the Bronze Age opens most of the rest, the Palace writes research
## several times faster): nothing further down is bought while one of them is waiting.
const RESEARCH_KEY := ["bronze_age", "palaces"]
## Each civilization's own upgrades, strongest first (any others follow in the data's order). The first is
## a cheap one (12 points; the Assyrians have none, so their 14) so it comes soon: Hittites starting on
## iron smelting (17) rarely got any civ upgrade at all.
const CIV_TECH_FIRST := {
	"hittites": ["hattusa_walls", "iron_smelting", "hittite_law", "royal_guard"],
	"assyrians": ["standing_army", "iron_weapons", "royal_roads", "siege_craft"],
	"egyptians": ["composite_bows", "nile_granaries", "pyramid_builders", "medjay"],
	"babylonians": ["ziggurat_builders", "code_of_laws", "babylonian_math", "hanging_gardens"],
	"romans": ["aqueducts", "legionary_drill", "testudo", "roman_concrete"],
}


func _research(sim: Sim, cmds: Array, me: Dictionary, bld: Dictionary, upgrades: bool, villagers: int) -> void:
	# (easy: a few basic upgrades, one a minute at most; enough points for a civilization too: it never
	# researched past the Bronze Age, so never got the 15 points a civilization takes)
	if villagers < 6 or _n % _every(50 if upgrades else 600) != 0:
		return
	# bricks: being made (a finished kiln) or already in store
	var bricks: bool = int(me.res.get("bricks", 0)) > 0 or bld.get("kiln", []).any(func(k): return k.done)
	var order: Array = ["tools", "pottery", "bronze_age", "irrigation", "beaten_paths"] if not upgrades else RESEARCH_ORDER.duplicate()
	var key_own := ""
	if upgrades and not sim.is_wanderer(slot):
		var own: Array = sim.D.civs.get(me.civ, {}).get("techs", []).duplicate()
		# strongest first (CIV_TECH_FIRST); the first one is saved up for right after the Bronze Age,
		# the rest come after the Palace (it speeds them up)
		var lead: Array = CIV_TECH_FIRST.get(me.civ, []).filter(func(t): return t in own)
		own = lead + own.filter(func(t): return not t in lead)
		var after := order.find("palaces") + 1      # (a Palace first: it speeds up all the rest)
		var ba := order.find("bronze_age") + 1
		if own.size() > 0:
			key_own = own[0]
			order = order.slice(0, ba) + [own[0]] + order.slice(ba, after) + own.slice(1) + order.slice(after)
	var looked := 0
	for t in order:
		if me.techs.has(t) or not sim.D.techs.has(t) or not sim.tech_allowed(slot, t):
			continue
		# a Palace and paved roads are built of bricks: no use before there are any
		if t in ["palaces", "paved_roads"] and not bricks:
			continue
		var td: Dictionary = sim.D.techs[t]
		if not sim.has_reqs(slot, td.get("requires", [])):
			continue
		var anywhere := sim.tech_buildings(t).is_empty()     # bought from the Upgrades window
		var at := {}
		for bt in bld:
			for b in bld[bt]:
				if at.is_empty() and b.done and t in sim.bdef(b).get("researches", []):
					at = b
		if at.is_empty() and not anywhere:
			continue        # no building for it yet: on to the next one
		if not _afford(sim, td.get("cost", {})):
			looked += 1
			if not _hoard and (looked >= RESEARCH_LOOKAHEAD or t in RESEARCH_KEY or t == key_own):
				return      # save up for these rather than running down to the cheap ones at the bottom
			continue
		cmds.append({"t": "research", "b": 0 if anywhere else at.id, "tech": t})
		return


## Villagers working wood, clay or metal far from every drop-off (the near ones are used up): put a
## storehouse next to where they work so they don't walk across the map with every load.
func _remote_storehouse(sim: Sim, cmds: Array, villagers: Array, tc: Dictionary, bld: Dictionary) -> void:
	if _n % _every(300) != 0 or bld.get("storehouse", []).size() >= 10:
		return
	if bld.get("storehouse", []).any(func(b): return not b.done):
		return
	var drops: Array = [tc]
	drops.append_array(bld.get("storehouse", []))
	var far_t := {}
	var far_n := 0
	var builder := {}
	for v in villagers:
		if not v.st in ["gather", "return"]:
			continue
		var t := sim.ent(int(v.get("tgt", 0)))
		if t.is_empty() or t.k != "r" or sim._rtype(t) == "food":
			continue
		# heavy things come home in small loads (clay 8, copper 5 a trip): a long walk with each costs
		# far more, so they get a storehouse sooner
		var reach: int = 8 if sim._rtype(t) in ["clay", "metal"] else 13
		var near := false
		for d in drops:
			if maxi(absi(t.tx - d.tx), absi(t.ty - d.ty)) <= reach:
				near = true
				break
		if not near:
			far_n += 1
			if far_t.is_empty():
				far_t = t
				builder = v
	if far_n >= 2:
		_build(sim, cmds, [builder], {"tx": far_t.tx - 1, "ty": far_t.ty - 1}, "storehouse", 2)


## Farms go right next to a drop-off (Village Center or storehouse) so the farmer's trips are short.
## When those spots are all used, put up a storehouse further out and farm around that.
func _build_farm(sim: Sim, cmds: Array, villagers: Array, tc: Dictionary, bld: Dictionary) -> void:
	if not _spare(sim, sim.build_cost(slot, "farm"), "farm") or sim.tick < int(_no_room.get("farm", 0)):
		return
	var drops: Array = [tc]
	drops.append_array(bld.get("storehouse", []))
	var n := int(sim.D.buildings.farm.get("size", 2))
	var best := Vector2i(-1, -1)
	var best_score := -9999
	for d in drops:
		var ds := sim.size_of(d)
		for r in range(1, 5):
			for dy in range(-r - n, ds + r + 1):
				for dx in range(-r - n, ds + r + 1):
					var x: int = d.tx + dx
					var y: int = d.ty + dy
					# only the ring at distance r, keeping a one-tile lane around each field
					if maxi(maxi(-dx - n, dx - ds + 1), maxi(-dy - n, dy - ds + 1)) != r:
						continue
					if sim.area_free(x - 1, y - 1, n + 2) and sim.can_place(slot, "farm", x, y):
						# closer is better, but good soil is worth a short walk
						var score := sim.soil_of_area(x, y, n) - r * 12
						if score > best_score:
							best_score = score
							best = Vector2i(x, y)
	if best.x >= 0:
		var builder: Dictionary = villagers[(sim.tick / 10) % villagers.size()]
		cmds.append({"t": "build", "ids": [builder.id], "b": "farm", "x": best.x, "y": best.y})
		return
	# no room near any drop-off: a new storehouse further out (fields will follow around it)
	var building_store: bool = bld.get("storehouse", []).any(func(b): return not b.done)
	if not building_store:
		_build(sim, cmds, villagers, tc, "storehouse", 7)
	_no_room["farm"] = sim.tick + 100


## No finished Village Center yet: the Leader founds one near the start, everyone helps.
func _found_village(sim: Sim, cmds: Array, units: Array, unfinished: Array) -> Array:
	var leader := {}
	for u in units:
		if "leader" in sim.udef(u).get("tags", []):
			leader = u
	var site := {}
	for b in unfinished:
		if sim.bdef(b).get("is_capital", false):
			site = b
	if site.is_empty():
		if leader.is_empty():
			return cmds
		var bt := ""
		for t in sim.D.buildings:
			if sim.D.buildings[t].get("is_capital", false) and sim.can_unit_build(leader, t):
				bt = t
		if bt == "" or not sim.can_afford(slot, sim.build_cost(slot, bt)):
			return cmds
		var n := int(sim.D.buildings[bt].get("size", 3))
		var st: Vector2i = sim.start_tiles[slot] if slot < sim.start_tiles.size() else sim.tile_of(leader)
		# a little toward the middle of the map, with room around it
		var cx: int = st.x + signi(sim.N / 2 - st.x) * 2
		var cy: int = st.y + signi(sim.N / 2 - st.y) * 2
		for r in range(0, 10):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if maxi(absi(dx), absi(dy)) != r:
						continue
					var x := cx + dx - n / 2
					var y := cy + dy - n / 2
					if sim.area_free(x - 1, y - 1, n + 2) and sim.can_place(slot, bt, x, y):
						cmds.append({"t": "build", "ids": [leader.id], "b": bt, "x": x, "y": y})
						return cmds
		return cmds
	var helpers := units.filter(func(u): return u.st == "idle" and sim.udef(u).get("can_build", false))
	if helpers.size() > 0:
		cmds.append({"t": "work", "ids": helpers.map(func(u): return u.id), "tgt": site.id})
	return cmds


## Runs every second for every difficulty: if enemies are near the village, send the
## army at them. Normal/Hard also arm nearby villagers when the army is outnumbered.
func defend(sim: Sim) -> Array:
	var cmds := []
	if not sim.players[slot].alive:
		return cmds
	var tc := {}
	# (our first Village Center: our buildings only, in the order they were made, which is sim.active's)
	for id in sim.buildings_of(slot):
		var e: Dictionary = sim.ents[id]
		if e["owner"] == slot and e["k"] == "b" and sim.bdef(e).get("is_capital", false):
			tc = e
			break
	if tc.is_empty():
		return cmds
	var c := sim.center_milli(tc)
	var R := 14 * Sim.M
	# quick look: any enemy soldier near the village at all? (15 tiles: the all-clear for those hiding)
	var R2 := 15 * Sim.M
	var cell := Sim.CELL * Sim.M
	var any := false
	for gy in range((c.y - R2) / cell, (c.y + R2) / cell + 1):
		for gx in range((c.x - R2) / cell, (c.x + R2) / cell + 1):
			for id in sim._grid.get(Vector2i(gx, gy), []):
				var u: Dictionary = sim.ents.get(id, {})
				if not u.is_empty() and sim.is_enemy(slot, u.owner) and sim.is_military(u):
					var q := sim.center_milli(u)
					if absi(q.x - c.x) <= R2 and absi(q.y - c.y) <= R2:
						any = true
	# out of food: hiding only starves them (a last villager sat in the Village Center for 7 minutes and
	# starved there): out to work, raid or not, after a minute inside (a short raid still finds them hidden)
	var no_food: bool = int(sim.players[slot].res.get("food", 0)) <= 0 and _hid_since >= 0 and sim.tick - _hid_since >= 600
	if not tc.get("garrison", []).any(func(u): return sim.udef(u).get("can_build", false)):
		_hid_since = -1
	if not any or no_food:
		# all clear: let the villagers out of the Village Center again (back to work, see think)
		if tc.get("garrison", []).any(func(u): return sim.udef(u).get("can_build", false)):
			cmds.append({"t": "ungarrison", "b": tc.id})
		return cmds
	var intruders := []
	var army := []
	var vills := []
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		var eo: int = e["owner"]
		if e["k"] != "u" or eo < 0:
			continue
		var p := sim.center_milli(e)
		var near: bool = absi(p.x - c.x) < R and absi(p.y - c.y) < R
		if eo != slot:
			if near and sim.is_military(e) and sim.is_enemy(slot, eo):
				intruders.append(e)
		elif sim.is_military(e):
			army.append(e)
		elif near and sim.udef(e).get("can_build", false):
			vills.append(e)
	if intruders.is_empty() or no_food:
		return cmds
	var tgt: Dictionary = intruders[0]
	var free := army.filter(func(u): return u.st != "attack" or sim.ent(u.tgt).get("k", "") == "b")
	# archers: melee soldiers on their own only chased them round (archer rushes lost 0-1 archers). Ranged
	# soldiers go after the archers; melee go for raiders that aren't archers, or for the archers only with
	# two to one, and otherwise wait by the Village Center (under its arrows)
	var archers := intruders.filter(func(u): return "archer" in sim.udef(u).get("tags", []))
	if archers.size() > 0:
		var others := intruders.filter(func(u): return not "archer" in sim.udef(u).get("tags", []))
		var ranged := free.filter(func(u): return "ranged" in sim.udef(u).get("tags", []))
		# (melee already off after an archer count as free here: they're called back too)
		var melee := army.filter(func(u): return not "ranged" in sim.udef(u).get("tags", []) and (u in free or _is_archer(sim, sim.ent(int(u.get("tgt", 0))))))
		if ranged.size() > 0:
			cmds.append({"t": "attack", "ids": ranged.map(func(u): return u.id), "tgt": archers[0].id})
		if melee.size() > 0:
			if others.size() > 0:
				cmds.append({"t": "attack", "ids": melee.map(func(u): return u.id), "tgt": others[0].id})
			elif melee.size() + ranged.size() >= 2 * archers.size():
				cmds.append({"t": "attack", "ids": melee.map(func(u): return u.id), "tgt": archers[0].id})
			else:
				var home := melee.filter(func(u): return u.st != "move" and maxi(absi(sim.center_milli(u).x - c.x), absi(sim.center_milli(u).y - c.y)) > 4 * Sim.M)
				if home.size() > 0:
					cmds.append({"t": "move", "ids": home.map(func(u): return u.id), "x": tc.tx + 1, "y": tc.ty + 1})
		free = []
	if free.size() > 0:
		cmds.append({"t": "attack", "ids": free.map(func(u): return u.id), "tgt": tgt.id})
	# villagers near the raiders into the Village Center while it has room (it holds them if the data
	# says so: "garrison" on the town center); the rest may still be armed below
	var room: int = int(sim.bdef(tc).get("garrison", 0)) - tc.get("garrison", []).size()
	# (hard: when the army is outnumbered, every villager near the raid takes up arms instead)
	# (only with three to one or better: fewer, and the villagers were cut down for nothing)
	var to_arms: bool = difficulty == "hard" and army.size() < intruders.size() and vills.size() >= 3 * (intruders.size() - army.size())
	if room > 0 and tc["done"] and not to_arms:
		var hide := vills.filter(func(u): return u.st != "garrison").slice(0, room)
		if hide.size() > 0:
			cmds.append({"t": "garrison", "ids": hide.map(func(u): return u.id), "tgt": tc.id})
			if _hid_since < 0:
				_hid_since = sim.tick
			vills = vills.filter(func(u): return not u in hide)
	if difficulty != "easy" and army.size() < intruders.size():
		var n := vills.size() if to_arms else mini(vills.size(), int(intruders.size() * 1.5) - army.size())
		var militia := vills.slice(0, maxi(0, n)).filter(func(u): return u.st != "attack")
		if militia.size() > 0:
			cmds.append({"t": "attack", "ids": militia.map(func(u): return u.id), "tgt": tgt.id})
	return cmds


func _is_archer(sim: Sim, e: Dictionary) -> bool:
	return e.get("k", "") == "u" and "archer" in sim.udef(e).get("tags", [])


## Like can_afford, but keeps about half a minute of food so the people don't go hungry.
var _reserve: Dictionary = {}
var _palace_save := false
var _hit_tick := -1      # last tick an enemy was near our Village Center
var _pal_best := -1      # most wood+metal held while saving for the Palace, and when that last went up
var _pal_tick := 0
var _carry: Dictionary = {}   # villager id -> [target id, carry, tick it last changed] (stuck gatherers)
var _ally_hp: Dictionary = {} # teammate slot -> their Village Center's hp at our last look
var _saw_tower := false  # a wave had to go at a tower: train more axemen
var _hid_since := -1     # tick villagers were first sent into the Village Center (-1: none inside)
var _saw_archers := false   # enemy archers came near our Village Center: train slingers
var _hoard := false      # a full army and 3000+ materials put by: spend them (see think)


## Saving for the Palace counts as lapsed after 3 minutes with no progress (the wood and metal held
## not going up), then for 3 minutes, then it starts again from what's held then.
func _pal_lapsed(sim: Sim, res: Dictionary, cost: Dictionary) -> bool:
	if not _palace_save:
		_pal_best = -1
		return false
	var held: int = mini(int(res.get("wood", 0)), int(cost.get("wood", 0))) + mini(int(res.get("metal", 0)), int(cost.get("metal", 0)))
	if _pal_best < 0 or held > _pal_best:
		_pal_best = held
		_pal_tick = sim.tick
	if sim.tick - _pal_tick >= 3600:
		_pal_best = held
		_pal_tick = sim.tick
	return sim.tick - _pal_tick >= 1800
var _food_inc := -1      # food brought in over the last minute (-1: not measured yet)
var _food_mark := 0
var _food_tick := 0


## Can we pay for this building and still have what we're saving up for (the barracks)? The barracks
## itself, a house when we're out of room and a field while hungry don't wait.
func _spare(sim: Sim, cost: Dictionary, type: String) -> bool:
	if not sim.can_afford(slot, cost):
		return false
	if _reserve.is_empty() or type in ["barracks", "palace"]:
		return true
	var me: Dictionary = sim.players[slot]
	if type == "house" and me.pop_cap - me.pop <= 3:
		return true
	if type == "farm" and (me.get("starving", false) or int(me.res.get("food", 0)) < 100):
		return true
	for r in cost:
		if int(me.res.get(r, 0)) - int(cost[r]) < int(_reserve.get(r, 0)):
			return false
	return true


func _afford(sim: Sim, cost: Dictionary) -> bool:
	if not sim.can_afford(slot, cost):
		return false
	var me: Dictionary = sim.players[slot]
	var reserve := int(float(me.get("upkeep_rate", 0.0)) * 0.5)
	return int(me.res.get("food", 0)) - int(cost.get("food", 0)) >= reserve
