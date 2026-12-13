extends Node
## Full QA pass:  godot --headless --path . res://tests/suite/qa.tscn
## Part 1: data integrity. Part 2: every gameplay mechanic, scripted.

var fails: Array = []
var passes := 0


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails.append(what)
		print("  FAIL: ", what)


func _ready() -> void:
	data_checks()
	gameplay_checks()
	print("\n===== QA: %d passed, %d failed =====" % [passes, fails.size()])
	for f in fails:
		print("  - ", f)
	get_tree().quit()


# ================================================================ 1. data
func _sprite_ok(path) -> bool:
	if typeof(path) != TYPE_STRING or path == "":
		return false
	return Mods.tex(path) != null


func data_checks() -> void:
	print("===== 1) data integrity =====")
	var D: Dictionary = Mods.data
	check(Mods.errors.is_empty(), "mod loader errors: %s" % [Mods.errors])
	for u in D.units:
		var d: Dictionary = D.units[u]
		check(_sprite_ok(d.get("sprite")), "unit %s sprite" % u)
		check(_sprite_ok(d.get("icon")), "unit %s icon" % u)
		for r in d.get("requires", []):
			check(D.techs.has(r), "unit %s requires unknown tech %s" % [u, r])
		for k in d.get("cost", {}):
			check(k in D.game.resources, "unit %s cost has unknown resource %s" % [u, k])
		var made := false
		for b in D.buildings:
			if u in D.buildings[b].get("trains", []):
				made = true
		# (the Leader is never trained: you start with him and he founds your Village Center)
		if d.has("upgraded_from"):
			# tier 2: made by upgrading the base unit, which must be trained somewhere, by a tech
			var base: String = str(d.upgraded_from)
			check(D.units.has(base), "unit %s upgraded_from unknown unit %s" % [u, base])
			var by_tech := false
			for t in D.techs:
				var up: Dictionary = D.techs[t].get("upgrades_unit", {})
				if up.get("from") == base and up.get("to") == u:
					by_tech = true
			check(by_tech, "no tech upgrades %s to %s" % [base, u])
			made = not made and by_tech     # not trained directly, only through the upgrade
		check(made or "leader" in d.get("tags", []), "unit %s is not trained anywhere" % u)
		if d.has("rows"):
			var t := Mods.tex(d.sprite)
			check(t != null and t.get_height() % int(d.rows) == 0, "unit %s sheet height fits %d rows" % [u, d.rows])
	for b in D.buildings:
		var d: Dictionary = D.buildings[b]
		check(d.get("sprites", []).size() == 3, "building %s has 3 stage sprites" % b)
		for sp in d.get("sprites", []):
			check(_sprite_ok(sp), "building %s sprite %s" % [b, sp])
		check(_sprite_ok(d.get("icon")), "building %s icon" % b)
		for u in d.get("trains", []):
			check(D.units.has(u), "building %s trains unknown unit %s" % [b, u])
		for t in d.get("researches", []):
			check(D.techs.has(t), "building %s researches unknown tech %s" % [b, t])
		for r in d.get("requires", []):
			check(D.techs.has(r), "building %s requires unknown tech %s" % [b, r])
		for r in d.get("dropoff", []):
			check(r in ["food", "wood", "clay", "metal"], "building %s drop-off %s" % [b, r])
		# can someone build it?
		var builder := false
		for u in D.units:
			var ud: Dictionary = D.units[u]
			if not ud.get("can_build", false):
				continue
			if ud.has("builds") and not b in ud.builds:
				continue
			if d.has("built_by"):
				for tg in d.built_by:
					if tg in ud.get("tags", []):
						builder = true
			else:
				builder = true
		check(builder, "building %s can be built by someone" % b)
	for t in D.techs:
		var d: Dictionary = D.techs[t]
		check(_sprite_ok(d.get("icon")), "tech %s icon" % t)
		for r in d.get("requires", []):
			check(D.techs.has(r), "tech %s requires unknown %s" % [t, r])
		if d.has("upgrades_unit"):
			var up: Dictionary = d.upgrades_unit
			check(D.units.has(str(up.get("from", ""))) and D.units.has(str(up.get("to", ""))), "tech %s upgrades unknown units %s" % [t, up])
			if D.units.has(str(up.get("to", ""))):
				check(D.units[up.to].get("upgraded_from") == up.get("from"), "tech %s: %s should say upgraded_from %s" % [t, up.to, up.get("from")])
		if d.has("civ"):
			check(D.civs.has(d.civ), "tech %s for unknown civ %s" % [t, d.civ])
			check(t in D.civs[d.civ].get("techs", []), "tech %s listed under its civ" % t)
		# (an upgrade no building lists is bought straight from the Upgrades window)
		var where := 0
		for b in D.buildings:
			if t in D.buildings[b].get("researches", []):
				where += 1
		check(where <= 1, "tech %s is researched at one place at most" % t)
		for e in d.get("effects", []):
			var tg: String = str(e.get("target", ""))
			var ok := tg.begins_with("tag:") or tg in ["unit:*", "building:*"]
			if tg.begins_with("unit:") and tg != "unit:*":
				ok = D.units.has(tg.substr(5))
			if tg.begins_with("building:") and tg != "building:*":
				ok = D.buildings.has(tg.substr(9))
			check(ok, "tech %s effect targets %s" % [t, tg])
			check(e.has("add") or e.has("mul"), "tech %s effect has add/mul" % t)
	for c in D.civs:
		check(_sprite_ok(D.civs[c].get("icon")), "civ %s icon" % c)
		for t in D.civs[c].get("techs", []):
			check(D.techs.has(t), "civ %s unique tech %s exists" % [c, t])
	for r in D.resources:
		var d: Dictionary = D.resources[r]
		for sp in d.get("sprites", []):
			check(_sprite_ok(sp), "resource %s sprite" % r)
		check(d.get("type", "") in ["food", "wood", "clay", "metal"] or (d.get("obstacle", false) and d.get("type", "") == "mountain"), "resource %s type" % r)
	var g: Dictionary = D.game
	for k in ["near_start", "scattered"]:
		for r in g.get("map_resources", {}).get(k, {}):
			check(D.resources.has(r), "game map_resources %s has unknown %s" % [k, r])
	for u in g.get("start_units", {}):
		check(D.units.has(u), "start unit %s exists" % u)
	check(D.civs.has(str(g.get("start_civ", ""))), "start civ exists")
	for kind in g.get("tiles", {}):
		for sp in g.tiles[kind]:
			check(_sprite_ok(sp), "tile %s" % sp)
	for r in g.get("resource_icons", {}):
		check(_sprite_ok(g.resource_icons[r]), "resource icon %s" % r)
	print("data checks done (%d passed so far)" % passes)


# ================================================================ 2. gameplay
func fresh() -> Sim:
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "Me", "civ": ""}, {"peer": -1, "name": "Foe", "civ": ""}], 31337, {"map": "plains", "size": "small"})
	return s


func run(s: Sim, ticks: int) -> void:
	for i in ticks:
		s.step()


func find(s: Sim, f: Callable) -> Dictionary:
	for id in s.order:
		if f.call(s.ents[id]):
			return s.ents[id]
	return {}


func count(s: Sim, f: Callable) -> int:
	var n := 0
	for id in s.order:
		if f.call(s.ents[id]):
			n += 1
	return n


func free_spot(s: Sim, near: Vector2i, n: int) -> Vector2i:
	for r in range(1, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return Vector2i(near.x + dx, near.y + dy)
	return Vector2i(-1, -1)


func gameplay_checks() -> void:
	print("\n===== 2) gameplay mechanics =====")
	var s := fresh()
	var me := 0
	var st: Vector2i = s.start_tiles[me]
	var leader := find(s, func(e): return e.owner == me and e.type == "leader")
	var vills := []
	for id in s.order:
		if s.ents[id].owner == me and s.ents[id].type == "villager":
			vills.append(s.ents[id])
	check(not leader.is_empty() and vills.size() == 5, "start: 1 leader + 5 villagers")
	check(not s.has_capital(me), "start: no village center yet")
	check(s.players[me].pop_cap == 0, "start: no housing")

	# villagers may not found a village; the leader can, for free
	var vc_spot := free_spot(s, st, 3)
	var res_before: Dictionary = s.players[me].res.duplicate()
	s.apply_cmd(1, {"t": "build", "ids": [vills[0].id], "b": "town_center", "x": vc_spot.x, "y": vc_spot.y})
	check(not s.has_capital(me), "villager cannot found a village center")
	s.apply_cmd(1, {"t": "build", "ids": [leader.id], "b": "town_center", "x": vc_spot.x, "y": vc_spot.y})
	var vc := find(s, func(e): return e.owner == me and e.type == "town_center")
	check(not vc.is_empty(), "leader founds a village center")
	check(s.players[me].res == res_before, "first village center is free")
	check(s.build_cost(me, "town_center").size() > 0, "second village center costs resources")
	# everyone helps build it
	s.apply_cmd(1, {"t": "work", "ids": vills.map(func(v): return v.id), "tgt": vc.id})
	var t := 0
	while not vc.done and t < 3000:
		s.step()
		t += 1
	check(vc.done, "village center completes (%ds with 6 builders)" % (t / 10))
	check(vc.hp == s.max_hp(vc), "finished building at full HP")
	s._update_pop()
	check(s.players[me].pop_cap == 5, "village center gives 5 housing")
	# building placed on top of units pushes them out
	var stuck := 0
	for v in vills + [leader]:
		if not s.walkable(s.tile_of(v)):
			stuck += 1
	check(stuck == 0, "no unit left inside a building")
	# the Leader who founded it settles into it and leaves the map
	run(s, 60)
	check(not s.ents.has(leader.id), "the founding leader settles into the village center")
	# a Leader trained later (for another Village Center): stand one in for the checks below
	var lspot: Vector2i = s.nearest_free(Vector2i(vc.tx - 2, vc.ty - 2), 8, me)
	leader = s.spawn_unit(me, "leader", lspot.x, lspot.y)

	# gather every resource type and drop it off
	for rt in ["wood", "food", "clay", "metal"]:
		var node := {}
		var best := 1 << 60
		for id in s.order:
			var e: Dictionary = s.ents[id]
			if e.k == "r" and e.rtype == rt and not e.get("alive", false):
				var d: int = (e.tx - vc.tx) * (e.tx - vc.tx) + (e.ty - vc.ty) * (e.ty - vc.ty)
				if d < best:
					best = d
					node = e
		if node.is_empty():
			check(false, "a %s resource exists on the map" % rt)
			continue
		var before: int = s.players[me].res[rt]
		s.apply_cmd(1, {"t": "gather", "ids": [vills[0].id], "tgt": node.id})
		run(s, 900)
		check(s.players[me].res[rt] > before, "gathered and dropped off %s (+%d in 90s)" % [rt, s.players[me].res[rt] - before])
	# carrying by weight: 20 to start, light things come home in bigger loads than heavy ones
	var cv: Dictionary = vills[0]
	var probe := {"k": "r", "type": "palm"}
	check(s.carry_cap(cv, probe, "wood") == 10 and s.carry_cap(cv, probe, "food") == 10, "10 wood or food a trip")
	check(s.carry_cap(cv, probe, "clay") == 8, "8 clay a trip")
	check(s.carry_cap(cv, probe, "metal") == 6, "6 copper a trip")
	check(s.carry_cap(cv, {"k": "r", "type": "gazelle"}, "food") == 6, "6 meat a trip (each with its hide)")
	# hunting
	var gz := find(s, func(e): return e.type == "gazelle")
	if not gz.is_empty():
		var fb: int = s.players[me].food_in      # (food brought in: the stockpile itself also gets eaten)
		var lb: int = s.players[me].res.get("leather", 0)
		s.apply_cmd(1, {"t": "gather", "ids": [vills[1].id], "tgt": gz.id})
		run(s, 900)
		check(not gz.get("alive", true) or not s.ents.has(gz.id), "gazelle was hunted down")
		check(s.players[me].food_in > fb, "hunting brought food home")
		check(s.players[me].res.get("leather", 0) > lb, "and its hides, as leather")
	# resource depletion frees the tile
	var bush := find(s, func(e): return e.type == "bush")
	if not bush.is_empty():
		var bt := Vector2i(bush.tx, bush.ty)
		bush.amount = 1
		s.apply_cmd(1, {"t": "gather", "ids": [vills[2].id], "tgt": bush.id})
		run(s, 400)
		check(not s.ents.has(bush.id), "depleted resource disappears")
		check(s.walkable(bt), "depleted resource frees its tile")

	# build every other building with plenty of resources
	s.players[me].res = {"food": 99999, "wood": 99999, "clay": 99999, "metal": 99999, "leather": 99999, "bricks": 99999, "research": 99999}
	s.players[me].techs["bartering"] = true
	s.players[me].techs["palaces"] = true
	s.players[me].techs["bronze_age"] = true
	s.recompute(me)
	var built := {}
	for b in Mods.data.buildings:
		if b == "town_center" or Mods.data.buildings[b].has("ruin") or Mods.data.buildings[b].get("needs_ruin", false):
			continue   # ruins only come with the map; outposts need one (tests/suite/ruin_qa.gd)
		if Mods.data.buildings[b].get("bridge", false):
			continue   # bridges go on water (tests/suite/bridge_qa.gd)
		if Mods.data.buildings[b].get("hidden", false):
			continue   # upgrade-only (stone houses: tests/suite/housing_qa.gd)
		var n := int(Mods.data.buildings[b].get("size", 1))
		var sp := free_spot(s, Vector2i(vc.tx + 1, vc.ty + 1), n)
		var before: Dictionary = s.players[me].res.duplicate()
		s.apply_cmd(1, {"t": "build", "ids": [vills[3].id, vills[4].id], "b": b, "x": sp.x, "y": sp.y})
		var e := find(s, func(x): return x.owner == me and x.type == b and not x.done)
		check(not e.is_empty(), "villagers place a %s" % b)
		if e.is_empty():
			continue
		var cost: Dictionary = Mods.data.buildings[b].get("cost", {})
		var paid := true
		for r in cost:
			if before[r] - s.players[me].res[r] != int(cost[r]):
				paid = false
		check(paid, "%s cost was paid" % b)
		var tt := 0
		while not e.done and tt < 3000:
			s.step()
			tt += 1
		check(e.done, "%s gets built (%ds)" % [b, tt / 10])
		built[b] = e
	s._update_pop()
	var housing := int(Mods.data.buildings.town_center.get("pop_provided", 0))
	for b in built:
		housing += int(Mods.data.buildings[b].get("pop_provided", 0))
	check(s.players[me].pop_cap == housing, "village center + houses = %d housing (got %d)" % [housing, s.players[me].pop_cap])
	# the Palace's extra housing would spoil the full-house checks below: take it down
	if built.has("palace"):
		s.kill(built.palace)
		s._update_pop()
	# leader can't build houses
	var hs := free_spot(s, st, 2)
	var houses_before := count(s, func(e): return e.type == "house")
	s.apply_cmd(1, {"t": "build", "ids": [leader.id], "b": "house", "x": hs.x, "y": hs.y})
	check(count(s, func(e): return e.type == "house") == houses_before, "leader cannot build houses")
	# blocked placement
	var cnt_b := s.order.size()
	s.apply_cmd(1, {"t": "build", "ids": [vills[3].id], "b": "house", "x": vc.tx, "y": vc.ty})
	check(s.order.size() == cnt_b, "cannot build on top of another building")

	# training + population cap
	var p: Dictionary = s.players[me]
	s._update_pop()
	var room: int = p.pop_cap - p.pop
	for i in room + 2:
		s.apply_cmd(1, {"t": "train", "b": vc.id, "u": "villager"})
	run(s, 1200)
	s._update_pop()
	check(p.pop <= p.pop_cap, "training stops at the housing limit (%d/%d)" % [p.pop, p.pop_cap])
	check(vc.queue.size() > 0, "extra villagers wait in the queue when housing is full")
	# cancel refunds
	# (all back if it hasn't started; once started, the share of the training time still to go: one
	# finished and waiting for a house gets nothing back)
	var food_b: int = p.res.food
	var qn: int = vc.queue.size()
	var back := 50
	if qn == 1 and vc.qprog > 0:
		var need: int = s._queue_need(vc, vc.queue[0])
		back = 50 * maxi(0, need - vc.qprog) / need
	s.apply_cmd(1, {"t": "cancel", "b": vc.id, "i": qn - 1})
	check(vc.queue.size() == qn - 1 and p.res.food == food_b + back, "cancel removes the item and refunds it (%d back)" % back)
	# queue limit
	for i in 8:
		s.apply_cmd(1, {"t": "train", "b": vc.id, "u": "villager"})
	check(vc.queue.size() <= 5, "queue is capped at 5")
	while vc.queue.size() > 0:
		s.apply_cmd(1, {"t": "cancel", "b": vc.id, "i": 0})
	# unit limits: one champion, one leader
	if built.has("temple"):
		s.apply_cmd(1, {"t": "train", "b": built.temple.id, "u": "champion"})
		s.apply_cmd(1, {"t": "train", "b": built.temple.id, "u": "champion"})
		check(built.temple.queue.size() == 1, "only one champion can be queued")
		s.apply_cmd(1, {"t": "cancel", "b": built.temple.id, "i": 0})
	s.apply_cmd(1, {"t": "train", "b": vc.id, "u": "leader"})
	check(vc.queue.size() == 0, "can't train a second leader while yours lives")

	# rally point to a resource sends new villagers to gather it
	for i in 3:
		var hsp := free_spot(s, Vector2i(vc.tx - 6, vc.ty), 2)
		s.spawn_building(me, "house", hsp.x, hsp.y, true)
	s._update_pop()
	var tree := find(s, func(e): return e.k == "r" and e.rtype == "wood")
	s.apply_cmd(1, {"t": "rally", "b": vc.id, "x": tree.tx, "y": tree.ty})
	var ids_before := s.order.duplicate()
	s.apply_cmd(1, {"t": "train", "b": vc.id, "u": "villager"})
	run(s, 120)
	var newbie := find(s, func(e): return e.k == "u" and not (e.id in ids_before))
	check(not newbie.is_empty() and newbie.st in ["gather", "return"] and newbie.tgt == tree.id, "rally on a tree sends new villagers to chop it")

	# farms are permanent: they keep producing and never disappear
	if built.has("farm"):
		var farm: Dictionary = built.farm
		check(s.has_food_left(farm), "finished farm has food")
		var fin0: int = s.players[0].food_in
		s.apply_cmd(1, {"t": "gather", "ids": [vills[4].id], "tgt": farm.id})
		run(s, 600)
		check(s.ents.has(farm.id) and s.has_food_left(farm), "a farm never runs out")
		check(s.players[0].food_in > fin0, "farm food comes in")

	# upgrades + requirements + points + civ
	var p2: Dictionary = s.players[me]
	p2.techs.erase("bronze_age")
	s.recompute(me)
	if built.has("smithy"):
		s.apply_cmd(1, {"t": "research", "b": built.smithy.id, "tech": "bronze_weapons"})
		check(built.smithy.queue.is_empty(), "can't research Bronze Weapons before the Bronze Age")
	var atk0 := s.pstat(me, "unit:spearman", "attack")
	s.apply_cmd(1, {"t": "research", "b": vc.id, "tech": "bronze_age"})
	run(s, 450)
	check(p2.techs.has("bronze_age"), "Bronze Age researched")
	if built.has("smithy"):
		s.apply_cmd(1, {"t": "research", "b": built.smithy.id, "tech": "bronze_weapons"})
		run(s, 320)
		check(s.pstat(me, "unit:spearman", "attack") == atk0 + 2, "Bronze Weapons gives spearmen +2 attack")
		s.apply_cmd(1, {"t": "research", "b": built.smithy.id, "tech": "bronze_weapons"})
		check(built.smithy.queue.is_empty(), "can't research the same upgrade twice")
	check(p2.tech_points > 0, "upgrade points counted (%d)" % p2.tech_points)
	s.apply_cmd(1, {"t": "research", "b": vc.id, "tech": "hattusa_walls"})
	check(vc.queue.is_empty(), "civ-only upgrade refused while a Wanderer")
	p2.tech_points = 999
	s.apply_cmd(1, {"t": "choose_civ", "civ": "hittites"})
	check(p2.civ == "hittites", "found the Hittites")
	s.apply_cmd(1, {"t": "research", "b": vc.id, "tech": "nile_granaries"})
	check(vc.queue.is_empty(), "other civ's upgrade refused")
	# HP upgrades raise current HP of existing buildings
	var hp_b: int = vc.hp
	s.apply_cmd(1, {"t": "research", "b": vc.id, "tech": "hattusa_walls"})
	check(p2.techs.has("hattusa_walls") and vc.queue.is_empty(), "own civ's upgrade accepted (at once, no queue)")
	run(s, 10)
	check(vc.hp > hp_b, "Walls of Hattusa raised existing building HP (%d -> %d)" % [hp_b, vc.hp])

	# combat with towers and village center
	# (the Village Center doesn't fight back: the towers built earlier do, at anyone in range)
	var twr := s.buildings_of(me).filter(func(i): return s.stat(s.ents[i], "attack") > 0)
	var near_t: Vector2i = Vector2i(vc.tx + 5, vc.ty + 1) if twr.is_empty() else s.nearest_free(Vector2i(s.ents[twr[0]].tx + 2, s.ents[twr[0]].ty))
	var foe_sp := s.spawn_unit(1, "spearman", near_t.x, near_t.y)
	var hp0: int = foe_sp.hp
	run(s, 60)
	check(not s.ents.has(foe_sp.id) or foe_sp.hp < hp0, "towers shoot enemies in range")
	if built.has("watchtower"):
		var wt: Dictionary = built.watchtower
		var foe2 := s.spawn_unit(1, "villager", wt.tx + 3, wt.ty)
		var h2: int = foe2.hp
		run(s, 60)
		check(not s.ents.has(foe2.id) or foe2.hp < h2, "watchtower shoots enemies in range")

	# destroying a building frees its tiles
	if built.has("house"):
		var h: Dictionary = built.house
		var tile := Vector2i(h.tx, h.ty)
		var axes := []
		for i in 6:
			var sp := s.nearest_free(Vector2i(h.tx + 3, h.ty + i % 2))
			axes.append(s.spawn_unit(1, "axeman", sp.x, sp.y))
		s.apply_cmd(-1, {"t": "attack", "ids": axes.map(func(a): return a.id), "tgt": h.id})
		var tt2 := 0
		while s.ents.has(h.id) and tt2 < 1200:
			s.step()
			tt2 += 1
		check(not s.ents.has(h.id), "enemy axemen can destroy a house (%ds)" % (tt2 / 10))
		check(s.walkable(tile), "destroyed building frees its tiles")
		for a in axes:
			if s.ents.has(a.id):
				s.kill(a)

	# delete command
	var victim := s.spawn_unit(me, "villager", vc.tx - 2, vc.ty - 2)
	s.apply_cmd(1, {"t": "delete", "ids": [victim.id]})
	check(not s.ents.has(victim.id), "delete removes your own unit")
	var enemy_v := find(s, func(e): return e.owner == 1 and e.k == "u")
	if not enemy_v.is_empty():
		s.apply_cmd(1, {"t": "delete", "ids": [enemy_v.id]})
		check(s.ents.has(enemy_v.id), "can't delete an enemy unit")
	# commands for someone else's units are ignored
	var mine := find(s, func(e): return e.owner == me and e.type == "villager")
	var pos0 := Vector2i(mine.x, mine.y)
	s.apply_cmd(-1, {"t": "move", "ids": [mine.id], "x": 1, "y": 1})
	run(s, 30)
	check(mine.st != "move" or Vector2i(mine.x, mine.y) == pos0, "a player can't move another player's units")

	# defeat: losing the leader and every village center
	var s2 := fresh()
	s2.step()
	check(s2.players[0].alive and s2.players[1].alive, "both players alive at the start (leaders count)")
	for id in s2.order.duplicate():
		var e: Dictionary = s2.ents.get(id, {})
		if not e.is_empty() and e.owner == 1 and e.type == "leader":
			s2.kill(e)
	run(s2, 20)
	check(not s2.players[1].alive, "no leader and no village center = defeated")
	check(s2.winner == 0, "the other player wins")
	# leader dies but village center stands = still in
	var s3 := fresh()
	var l3 := find(s3, func(e): return e.owner == 1 and e.type == "leader")
	var sp3 := free_spot(s3, s3.start_tiles[1], 3)
	s3.spawn_building(1, "town_center", sp3.x, sp3.y, true)
	s3.kill(l3)
	run(s3, 20)
	check(s3.players[1].alive, "a village center keeps you in the game without a leader")
	# resign
	s3.apply_cmd(1, {"t": "resign"})
	run(s3, 20)
	check(not s3.players[0].alive and s3.winner == 1, "resigning ends your game")
	print("gameplay checks done")
