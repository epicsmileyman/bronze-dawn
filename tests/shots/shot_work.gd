extends Node
## Puts villagers on every job and photographs them mid-animation.
func _ready() -> void:
	Settings.player_name = "Matt"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("map", "plains")
	Net.set_setting("seed", 4242)
	Net.start_game()
	await get_tree().process_frame
	var g = main.game
	g.slice_steps = false        # (run by hand below: a step is always done in one go)
	var s: Sim = g.sim
	var me: int = g.my_slot
	var st: Vector2i = s.start_tiles[me]
	s.players[me].res = {"food": 2000, "wood": 2000, "clay": 2000, "metal": 2000}
	# a village center, a farm and a house under construction next to the start
	var spots := []
	for r in range(2, 14):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.area_free(st.x + dx - 1, st.y + dy - 1, 5):
					spots.append(Vector2i(st.x + dx, st.y + dy))
	var tc := s.spawn_building(me, "town_center", spots[0].x, spots[0].y, true)
	var farm := {}
	var house := {}
	for sp in spots:
		if farm.is_empty() and s.area_free(sp.x - 1, sp.y - 1, 4):
			farm = s.spawn_building(me, "farm", sp.x, sp.y, true)
		elif house.is_empty() and s.area_free(sp.x - 1, sp.y - 1, 4):
			house = s.spawn_building(me, "barracks", sp.x, sp.y, false)
	var vs := []
	for i in 10:
		vs.append(s.spawn_unit(me, "villager", st.x + (i % 4), st.y + 2 + i / 4))
	var jobs := [["palm", 0], ["palm", 1], ["bush", 0], ["clay", 0], ["metal", 0], ["gazelle", 0], ["gazelle", 1]]
	var k := 0
	for j in jobs:
		var near := []
		for id in s.order:
			var e: Dictionary = s.ents[id]
			if e.k == "r" and e.type == j[0]:
				near.append(e)
		near.sort_custom(func(a, b): return (a.tx - st.x) ** 2 + (a.ty - st.y) ** 2 < (b.tx - st.x) ** 2 + (b.ty - st.y) ** 2)
		if near.size() > j[1]:
			s.apply_cmd(Net.my_id(), {"t": "gather", "ids": [vs[k].id], "tgt": near[j[1]].id})
		k += 1
	s.apply_cmd(Net.my_id(), {"t": "gather", "ids": [vs[7].id], "tgt": farm.id})
	s.apply_cmd(Net.my_id(), {"t": "work", "ids": [vs[8].id, vs[9].id], "tgt": house.id})
	var seen := {}
	for i in 600:
		g._process(0.1)
		for v in vs:
			var a: String = g._work_action(v)
			if a != "":
				seen[a] = seen.get(a, 0) + 1
			if v.carry_n > 0 and a == "" and v.st == "return":
				seen["carry " + v.carry_t] = seen.get("carry " + v.carry_t, 0) + 1
		if i == 250:
			break
	print("animations seen (frames): ", seen)
	g.selected = []
	# a fresh construction site plus a village center training villagers, for the progress bars
	var bsite := {}
	for sp in spots:
		if bsite.is_empty() and s.area_free(sp.x - 1, sp.y - 1, 5):
			bsite = s.spawn_building(me, "barracks", sp.x, sp.y, false)
	var helpers := []
	for i in 3:
		helpers.append(s.spawn_unit(me, "villager", bsite.tx + 3, bsite.ty + 3 + i).id)
	s.apply_cmd(Net.my_id(), {"t": "work", "ids": helpers, "tgt": bsite.id})
	for i in 3:
		s.apply_cmd(Net.my_id(), {"t": "train", "b": tc.id, "u": "villager"})
	for i in 60:
		g._process(0.1)
	g.cam.zoom = Vector2(2.0, 2.0)
	g.cam.position = (g.iso(bsite.tx + 1.5, bsite.ty + 1.5) + g.iso(tc.tx + 1.5, tc.ty + 1.5)) / 2.0 + Vector2(0, -50)
	for f in 4:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/progress_bars.png")
	print("site progress ", bsite.prog, " tc queue ", tc.queue.size(), " qprog ", tc.qprog)
	g.cam.zoom = Vector2(2.6, 2.6)
	var shots := 0
	# photograph each worker up close
	for idx in [0, 2, 3, 4, 5, 7, 8]:
		var v: Dictionary = s.ents.get(vs[idx].id, {})
		if v.is_empty():
			continue
		g.cam.position = g.unit_screen(v) + Vector2(0, -20)
		for f in 3:
			await get_tree().process_frame
		await get_tree().create_timer(0.07 * idx).timeout
		get_viewport().get_texture().get_image().save_png("/home/claude/art/work_%d.png" % idx)
		print("job ", idx, " state ", v.st, " action ", g._work_action(v), " carry ", v.carry_n, v.carry_t)
		shots += 1
	get_tree().quit()
