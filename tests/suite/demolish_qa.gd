extends "res://tests/kit.gd"
## Demolishing your own buildings: half of what they cost comes back (finished or still going up, an
## upgraded one counts its upgrade, a gate's two halves pay out once), queued training is refunded in
## full, nothing for buildings you started with, and never someone else's. Plus the panel's button
## (two clicks). OUT=<prefix> saves screenshots of the button and the message.

var peer := 0


func _ready() -> void:
	own_pointer = true          # (the real mouse may be moving about, or resting on the panel)
	await start({}, 1)
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	var st := start_tile()
	var v := unit("villager", 1, 1)
	give({"wood": 1000, "clay": 1000, "stone": 1000, "food": 1000, "bricks": 1000})

	# a house: placed (paid), then pulled down before it's built
	var spot := _free(2)
	var cost: Dictionary = s.build_cost(me, "house")
	var r0: Dictionary = s.players[me].res.duplicate()
	s.apply_cmd(peer, {"t": "build", "ids": [v.id], "b": "house", "x": spot.x, "y": spot.y})
	var h := s.ent(s.occ[s.idx(spot.x, spot.y)])
	check(h.get("type", "") == "house" and not h.done, "the house is placed and going up")
	check(h.get("paid", {}) == cost, "the house remembers what it cost (%s)" % [h.get("paid", {})])
	var r1: Dictionary = s.players[me].res.duplicate()
	s.apply_cmd(peer, {"t": "delete", "ids": [h.id]})
	check(not s.ents.has(h.id), "the house under construction is gone")
	for r in cost:
		check(int(s.players[me].res[r]) == int(r1[r]) + int(cost[r]) / 2,
			"half the %s back for the unfinished house (%d -> %d, cost %d)" % [r, r1[r], s.players[me].res[r], cost[r]])
	check(s.occ[s.idx(spot.x, spot.y)] == 0, "its ground is free again")

	# a finished barracks with two soldiers queued: half the building, the queue in full
	spot = _free(3)
	var bc: Dictionary = s.build_cost(me, "barracks")
	s.apply_cmd(peer, {"t": "build", "ids": [v.id], "b": "barracks", "x": spot.x, "y": spot.y})
	var bk := s.ent(s.occ[s.idx(spot.x, spot.y)])
	bk.done = true
	bk.hp = s.max_hp(bk)
	s.recompute(me)
	var trains: Array = s.bdef(bk).get("trains", [])
	var before_q: Dictionary = s.players[me].res.duplicate()
	if trains.size() > 0:
		s.apply_cmd(peer, {"t": "train", "b": bk.id, "u": trains[0]})
		s.apply_cmd(peer, {"t": "train", "b": bk.id, "u": trains[0]})
	check(bk.queue.size() == 2, "two soldiers queued")
	s.apply_cmd(peer, {"t": "delete", "ids": [bk.id]})
	check(not s.ents.has(bk.id), "the finished barracks is gone")
	for r in bc:
		check(int(s.players[me].res[r]) == int(before_q[r]) + int(bc[r]) / 2,
			"%s: queued soldiers refunded in full, half the barracks back" % r)

	# a wall line: each piece pays its own half; an upgraded piece counts the upgrade too
	var wy := st.y + 9
	var pts := []
	for x in range(st.x - 3, st.x + 4):
		pts.append([x, wy])
	for p in pts:
		for k in [s.occ[s.idx(p[0], p[1])]]:
			if k != 0 and s.ents.has(k) and s.ents[k].k == "r":
				s.kill(s.ents[k])
	s.apply_cmd(peer, {"t": "wall", "ids": [v.id], "b": "palisade", "pts": pts})
	var pieces := []
	for p in pts:
		var id: int = s.occ[s.idx(p[0], p[1])]
		if id != 0 and s.ents.get(id, {}).get("type", "") == "palisade":
			pieces.append(s.ents[id])
	check(pieces.size() >= 5, "a wall line went up (%d pieces)" % pieces.size())
	for e in pieces:
		e.done = true
		e.hp = s.max_hp(e)
	var pc: Dictionary = s.build_cost(me, "palisade")
	var up_cost: Dictionary = Mods.data.buildings.palisade.upgrade.cost
	s.apply_cmd(peer, {"t": "upgrade", "ids": [pieces[0].id]})
	run(int(Mods.data.buildings.palisade.upgrade.get("time", 10)) * Sim.TPS + 5)
	var upg := s.ent(pieces[0].id)
	check(upg.get("type", "") == "brick_wall", "the first piece was upgraded to brick")
	var want := {}
	for r in pc:
		want[r] = int(pc[r]) / 2
	for r in up_cost:
		want[r] = int(want.get(r, 0)) + int(up_cost[r]) / 2 if not pc.has(r) else int(pc[r] + up_cost[r]) / 2
	check(s.demolish_refund(upg) == want, "an upgraded piece gives back half of both (%s, want %s)" % [s.demolish_refund(upg), want])
	var r2: Dictionary = s.players[me].res.duplicate()
	var ids := pieces.map(func(e): return e.id)
	s.apply_cmd(peer, {"t": "delete", "ids": ids})
	check(pieces.all(func(e): return not s.ents.has(e.id)), "the whole wall is gone")
	var got_w := int(s.players[me].res.wood) - int(r2.wood)
	var exp_w := (pieces.size() - 1) * (int(pc.wood) / 2) + int(want.get("wood", 0))
	check(got_w == exp_w, "wood back for the wall: %d (want %d)" % [got_w, exp_w])
	check(s.events.size() == 0 or "buildings demolished" in str(s.events[-1]), "one message for the whole wall (%s)" % [s.events.back() if s.events.size() else ""])

	# a gate: both halves pay out once, whichever half is demolished
	spot = Vector2i(st.x, st.y - 9)
	for dx in range(-1, 3):
		var k: int = s.occ[s.idx(spot.x + dx, spot.y)]
		if k != 0 and s.ents.has(k) and s.ents[k].k == "r":
			s.kill(s.ents[k])
	var gc: Dictionary = s.build_cost(me, "wood_gate")
	s.apply_cmd(peer, {"t": "build", "ids": [v.id], "b": "wood_gate", "x": spot.x, "y": spot.y, "r": 0})
	var g0 := s.ent(s.occ[s.idx(spot.x, spot.y)])
	check(g0.get("type", "") == "wood_gate" and g0.has("pair"), "a two-piece gate was placed")
	if g0.has("pair"):
		var g1 := s.ent(int(g0.pair))
		check(s.demolish_refund(g1) == s.demolish_refund(g0), "either half of the gate refunds the same")
		var r3: Dictionary = s.players[me].res.duplicate()
		s.apply_cmd(peer, {"t": "delete", "ids": [g1.id, g0.id]})
		check(not s.ents.has(g0.id) and not s.ents.has(g1.id), "both gate halves are gone")
		check(int(s.players[me].res.wood) - int(r3.wood) == int(gc.wood) / 2, "the gate paid out once: %d wood (cost %d)" % [int(s.players[me].res.wood) - int(r3.wood), gc.wood])

	# the building you start with: nothing back; and you can't pull down someone else's
	var tc_id := -1
	for id in s.buildings_of(me):
		if s.bdef(s.ents[id]).get("is_capital", false) or s.ents[id].type == "storehouse":
			tc_id = id
	if tc_id > 0:
		check(s.demolish_refund(s.ents[tc_id]).is_empty(), "a starting building gives nothing back")
	var other := building("house", true, 1) if s.players.size() > 1 else {}
	if not other.is_empty():
		s.apply_cmd(peer, {"t": "delete", "ids": [other.id]})
		check(s.ents.has(other.id), "someone else's building can't be demolished")

	# the panel: a Demolish button with the refund in its description; two clicks to pull it down
	spot = _free(2)
	s.apply_cmd(peer, {"t": "build", "ids": [v.id], "b": "house", "x": spot.x, "y": spot.y})
	var h2 := s.ent(s.occ[s.idx(spot.x, spot.y)])
	h2.done = true
	h2.hp = s.max_hp(h2)
	g.cam.position = g.iso(h2.tx + 1, h2.ty + 1)
	await show_panel(g, [h2.id])
	real(g)     # (multi-core: the real game is safe to touch again)
	var btn: Button = g.hud.buttons.find_child("Demolish", true, false)
	check(btn != null, "the house's panel has a Demolish button")
	if btn != null:
		await _shot("0_button")
		real(g)     # (multi-core: the real game is safe to touch again)
		check("half" in str(btn.get_meta("tip", "")) and "15 wood" in str(btn.get_meta("tip", "")), "it says what comes back (%s)" % str(btn.get_meta("tip", "")).replace("\n", " | "))
		btn.pressed.emit()
		run(2)
		check(s.ents.has(h2.id) and btn.text == "Sure?", "one click only asks 'Sure?'")
		await _shot("1_sure")
		real(g)     # (multi-core: the real game is safe to touch again)
		btn.pressed.emit()
		run(3)
		check(not s.ents.has(h2.id), "the second click demolishes it")
		for i in 6:
			await frame(g)
		await _shot("2_done")
		real(g)     # (multi-core: the real game is safe to touch again)
	finish("demolish_qa")


func _free(n: int) -> Vector2i:
	var st := start_tile()
	for r in range(3, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.area_free(st.x + dx - 1, st.y + dy - 1, n + 2) \
						and s.can_place(me, "house" if n == 2 else "barracks", st.x + dx, st.y + dy):
					return Vector2i(st.x + dx, st.y + dy)
	return st


func _shot(name: String) -> void:
	if OS.get_environment("OUT") == "":
		return
	await frame(g)
	await frame(g)
	stage.get_texture().get_image().save_png("%s_%s.png" % [OS.get_environment("OUT"), name])
