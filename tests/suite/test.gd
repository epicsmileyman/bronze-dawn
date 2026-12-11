extends Node
## Headless checks:  godot --headless --path . res://tests/suite/test.tscn
## 1. Two copies of an AI-vs-AI match with the same seed must stay identical.
## 2. The real menu -> lobby -> game flow runs without script errors.

func _ready() -> void:
	var ok := true
	var plist := [{"peer": -2, "name": "AI A", "civ": "hittites"}, {"peer": -1, "name": "AI B", "civ": "egyptians"}]
	var a := Sim.new(Mods.data, plist, 12345)
	var b := Sim.new(Mods.data, plist, 12345)
	var ais_a := [SimpleAI.new(0, -2), SimpleAI.new(1, -1)]
	var ais_b := [SimpleAI.new(0, -2), SimpleAI.new(1, -1)]
	var t0 := Time.get_ticks_msec()
	for t in 9000:
		for pair in [[a, ais_a], [b, ais_b]]:
			var s: Sim = pair[0]
			if (s.tick + 1) % 10 == 5:
				for ai in pair[1]:
					for c in ai.think(s):
						s.apply_cmd(ai.peer, c)
			if (s.tick + 1) % 10 == 7:
				for ai in pair[1]:
					for c in ai.defend(s):
						s.apply_cmd(ai.peer, c)
			s.step()
		if a.tick % 100 == 0 and a.checksum() != b.checksum():
			print("DESYNC at tick ", a.tick)
			ok = false
			break
		if a.tick % 1500 == 0:
			_report(a)
		if a.winner != -2:
			break
	print("sim ms: ", Time.get_ticks_msec() - t0, "  ticks: ", a.tick, "  winner: ", a.winner)
	_report(a)
	print("DETERMINISM ", "OK" if ok else "FAILED")

	# ---- full UI flow
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Tester")
	Net.add_ai()
	Net.start_game()
	for i in 240:
		await get_tree().process_frame
	var g = main.game
	print("UI flow: game tick ", g.sim.tick if g else -1, ", entities ", g.sim.order.size() if g else -1)
	# select villagers and order a house via the real input path
	if g:
		var vs := []
		for id in g.sim.order:
			var e: Dictionary = g.sim.ents[id]
			if e.k == "u" and e.owner == g.my_slot:
				vs.append(id)
		g.selected = vs
		var st: Vector2i = g.sim.start_tiles[g.my_slot]
		# the leader founds the village (free), villagers build a house next to it
		var spot := Vector2i(-1, -1)
		for r in range(2, 10):
			for dx in range(-r, r + 1):
				if spot.x < 0 and g.sim.area_free(st.x + dx - 1, st.y - r - 1, 5):
					spot = Vector2i(st.x + dx, st.y - r)
		g.send({"t": "build", "ids": vs, "b": "town_center", "x": spot.x, "y": spot.y})
		g.send({"t": "build", "ids": vs, "b": "house", "x": spot.x + 5, "y": spot.y})
		for i in 200:
			await get_tree().process_frame
		var houses := 0
		for id in g.sim.order:
			var e: Dictionary = g.sim.ents[id]
			if e.k == "b" and e.type in ["house", "town_center"] and e.owner == g.my_slot:
				houses += 1
		print("UI flow: village center + house placed: ", houses, " (food ", g.sim.players[g.my_slot].res, ") at tick ", g.sim.tick)
		g.quit_requested.emit()
		await get_tree().process_frame
	print("TESTS DONE")
	get_tree().quit()


func _report(s: Sim) -> void:
	for p in s.players:
		var counts := {}
		for id in s.order:
			var e: Dictionary = s.ents[id]
			if e.owner == p.slot:
				counts[e.type] = counts.get(e.type, 0) + 1
		print("  t=%d %s [%s pts %d] alive=%s res=%s pop=%d/%d techs=%s %s" % [s.tick, p.name, p.civ, p.tech_points, p.alive, p.res, p.pop, p.pop_cap, p.techs.keys(), counts])
