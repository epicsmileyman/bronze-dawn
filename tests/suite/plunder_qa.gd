extends Node
## Destroying an enemy's storehouse or Village Center: you carry off its share of their stockpile.
##   godot --headless --path . res://tests/suite/plunder_qa.tscn

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func spot(s: Sim, slot: int, near: Vector2i, n: int) -> Vector2i:
	for r in range(3, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return near + Vector2i(dx, dy)
	return Vector2i(-1, -1)


func _ready() -> void:
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "me", "civ": "wanderers"}, {"peer": 2, "name": "foe", "civ": "wanderers"}], 5, {"map": "plains"})
	s.season_ticks = 0
	var me: Dictionary = s.players[0]
	var foe: Dictionary = s.players[1]
	var fst: Vector2i = s.start_tiles[1]
	var vc := s.spawn_building(1, "town_center", fst.x, fst.y, true)
	var sp1 := spot(s, 1, fst + Vector2i(6, 0), 2)
	var st1 := s.spawn_building(1, "storehouse", sp1.x, sp1.y, true)
	foe.res = {"food": 600, "wood": 400, "clay": 200, "metal": 100, "leather": 50, "bricks": 30, "research": 20}
	me.res = {"food": 0, "wood": 0, "clay": 0, "metal": 0, "leather": 0, "bricks": 0, "research": 0}
	# a storehouse: they have two drop-offs (VC + this), so it holds half of each
	var army := []
	for k in 8:
		army.append(s.spawn_unit(0, "axeman", st1.tx - 3, st1.ty + k - 3).id)
	s.apply_cmd(1, {"t": "attack", "ids": army, "tgt": st1.id})
	var t0 := s.tick
	while s.ents.has(st1.id) and s.tick - t0 < 300 * Sim.TPS:
		s.step()
	ok(not s.ents.has(st1.id), "the army brings the storehouse down (%d s)" % ((s.tick - t0) / Sim.TPS))
	print("  me: ", me.res, "\n  foe: ", foe.res)
	ok(me.res.wood == 200 and me.res.clay == 100 and me.res.metal == 50, "took half their wood, clay and metal (one of their two drop-offs)")
	ok(me.res.food > 0 and foe.res.food < 600 - 250, "and about half their food")
	ok(me.res.leather == 0 and me.res.bricks == 0 and me.res.research == 0, "leather, bricks and research aren't kept in a storehouse")
	ok(foe.res.wood == 200 and foe.res.clay == 100, "they lost what you took")
	ok(int(me.stats.get("plundered", {}).get("wood", 0)) == 200, "it goes on the scoreboard")
	ok(s.loot_fx.size() == 1, "the haul is shown over the ruins")
	ok(s.events.any(func(e): return e.slot == 0 and "plundered" in str(e.msg)), "you're told what you took")
	ok(s.events.any(func(e): return e.slot == 1 and "carried off" in str(e.msg)), "they're told what they lost")
	# now their Village Center, the last drop-off: everything that's left
	var wood_left: int = foe.res.wood
	vc.hp = 1
	vc.killer = 0
	s.dying[vc.id] = true
	s.step()
	ok(me.res.wood == 200 + wood_left and foe.res.wood == 0, "the last drop-off holds everything left (%d wood)" % wood_left)
	# your own building, or one that burns down by itself: nothing changes hands
	var s2 := Sim.new(Mods.data, [{"peer": 1, "name": "me", "civ": "wanderers"}, {"peer": 2, "name": "foe", "civ": "wanderers"}], 5, {"map": "plains"})
	var mst: Vector2i = s2.start_tiles[0]
	var mine := s2.spawn_building(0, "storehouse", mst.x, mst.y, true)
	s2.players[0].res.wood = 300
	mine.killer = -1
	s2.dying[mine.id] = true
	s2.step()
	ok(s2.players[0].res.wood == 300, "a storehouse lost to fire (no enemy) keeps its stock")
	var mine2 := s2.spawn_building(0, "storehouse", mst.x + 4, mst.y, true)
	mine2.killer = 0
	s2.dying[mine2.id] = true
	s2.step()
	ok(s2.players[0].res.wood == 300, "deleting your own storehouse doesn't lose anything")
	print("plunder_qa: %d failures" % fails)
	get_tree().quit(1 if fails > 0 else 0)
