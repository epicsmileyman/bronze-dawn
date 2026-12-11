extends Node
## Big-match load test: 8 players on the huge map, ~300 units each (2,400 in all) and 60+ buildings each,
## villagers working, armies marching on each other. Prints the cost of a game tick.
##   godot --headless --path . res://tests/perf/stress.tscn
const PER_VILLAGERS := 200
const PER_SOLDIERS := 100

var s: Sim


func free_spot(near: Vector2i, n: int) -> Vector2i:
	for r in range(2, 60):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return Vector2i(near.x + dx, near.y + dy)
	return Vector2i(-1, -1)


func build_town() -> void:
	for p in s.players:
		var st: Vector2i = s.start_tiles[p.slot]
		for r in s.resources():
			p.res[r] = 50000
		for t in ["bronze_age", "palaces", "bartering"]:
			p.techs[t] = true
		s.recompute(p.slot)
		var kinds := ["house", "house", "house", "farm", "farm", "storehouse", "barracks", "archery_range", "house", "farm"]
		for k in 60:
			var bt: String = kinds[k % kinds.size()]
			var n := int(Mods.data.buildings[bt].get("size", 1))
			var sp := free_spot(st, n)
			if sp.x >= 0:
				s.spawn_building(p.slot, bt, sp.x, sp.y, true)
		for k in PER_VILLAGERS:
			var t := s.nearest_free(st + Vector2i(k % 15 - 7, k / 15 - 7), 20)
			var v := s.spawn_unit(p.slot, "villager", t.x, t.y)
			var rt: String = ["wood", "food", "clay", "metal", "wood"][k % 5]
			var res := s.nearest_resource(Vector2i(v.x, v.y), rt, 40)
			if not res.is_empty():
				s.apply_cmd(p.peer, {"t": "gather", "ids": [v.id], "tgt": res.id})
		var army := []
		for k in PER_SOLDIERS:
			var t := s.nearest_free(st + Vector2i(k % 10 + 8, k / 10 + 8), 20)
			army.append(s.spawn_unit(p.slot, ["spearman", "archer", "axeman", "slinger"][k % 4], t.x, t.y).id)
		# march on the next player
		var foe_st: Vector2i = s.start_tiles[(p.slot + 1) % s.players.size()]
		s.apply_cmd(p.peer, {"t": "move", "ids": army, "x": foe_st.x, "y": foe_st.y})
	s._update_pop()


func _ready() -> void:
	var plist := []
	for i in 8:
		plist.append({"peer": -(i + 1), "name": "P%d" % i, "civ": ""})
	var t0 := Time.get_ticks_msec()
	s = Sim.new(Mods.data, plist, 77, {"map": "river", "size": "huge", "resources": "normal", "pop_limit": "1000"})
	build_town()
	var units := 0
	var blds := 0
	for id in s.active:
		if s.ents[id].k == "u":
			units += 1
		elif s.ents[id].owner >= 0:
			blds += 1
	print("set up in %d ms: %d units, %d buildings, %d entities in all" % [Time.get_ticks_msec() - t0, units, blds, s.order.size()])
	var ais := []
	for i in 8:
		ais.append(SimpleAI.new(i, -(i + 1), "hard"))
	s.profiling = OS.get_environment("PROF") != "0"
	var ticks := int(OS.get_environment("TICKS") if OS.get_environment("TICKS") != "" else "600")
	var worst := 0
	var times := []
	var t_ai := 0
	var t_def := 0
	var t_all := Time.get_ticks_usec()
	for k in ticks:
		var t := s.tick + 1
		var ta := Time.get_ticks_usec()
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					s.apply_cmd(ai.peer, c)
		var tdef := Time.get_ticks_usec()
		for ai in ais:
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					s.apply_cmd(ai.peer, c)
		var tb := Time.get_ticks_usec()
		t_def += tb - tdef
		s.step()
		var td := Time.get_ticks_usec()
		t_ai += tb - ta
		worst = maxi(worst, td - ta)
		times.append(td - ta)
	var total := (Time.get_ticks_usec() - t_all) / 1000.0
	var sorted_t := times.duplicate()
	sorted_t.sort()
	var spikes := times.filter(func(x): return x > 50000).size()
	print("median %.1f ms, 95%% %.1f ms, 99%% %.1f ms, ticks over 50 ms: %d (first one at tick %d)" % [sorted_t[sorted_t.size() / 2] / 1000.0,
		sorted_t[int(sorted_t.size() * 0.95)] / 1000.0, sorted_t[int(sorted_t.size() * 0.99)] / 1000.0, spikes,
		times.find(times.filter(func(x): return x > 50000)[0]) if spikes else -1])
	units = 0
	for id in s.active:
		if s.ents[id].k == "u":
			units += 1
	print("%d ticks: %.2f ms/tick average, worst %.1f ms  (units now %d; a tick must stay well under 100 ms)" % [ticks, total / ticks, worst / 1000.0, units])
	print("  AI           %7.0f ms (%4.1f%%)  of which defend %.0f ms" % [t_ai / 1000.0, t_ai / 10.0 / total, t_def / 1000.0])
	var ap := {}
	for ai in ais:
		if "prof" in ai:
			for k in ai.prof:
				ap[k] = ap.get(k, 0) + ai.prof[k]
	var ak := ap.keys()
	ak.sort()
	for k in ak:
		print("    ai %-12s %6.0f ms" % [k, ap[k] / 1000.0])
	var keys: Array = s.prof.keys()
	keys.sort_custom(func(a, b): return s.prof[a][0] > s.prof[b][0])
	for key in keys:
		var v: Array = s.prof[key]
		print("  %-12s %7.0f ms (%4.1f%%)  calls %8d  avg %.1f us" % [key, v[0] / 1000.0, v[0] / 10.0 / total, v[1], float(v[0]) / maxi(1, v[1])])
	get_tree().quit()
