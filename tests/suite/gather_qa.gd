extends "res://tests/kit.gd"
## Gathering before a Village Center, farm worker limits, tool cursors and the worker-slot display.
## xvfb-run godot --path . res://tests/suite/gather_qa.tscn

## The screen with the pointer painted in (the system's cursor isn't in pictures).
func _snap(name: String) -> void:
	if OS.get_environment("OUT") == "":
		return
	for i in 6:
		await frame(g)
	var img := stage.get_texture().get_image()
	var c: Texture2D = load(Cursors.DIR + Cursors.current + ".png") if Cursors.current != "arrow" else null
	if c:
		var ci := c.get_image()
		ci.convert(Image.FORMAT_RGBA8)
		ci.resize(ci.get_width() * 2, ci.get_height() * 2, Image.INTERPOLATE_NEAREST)
		img.convert(Image.FORMAT_RGBA8)
		var mp := stage.get_mouse_position() - Vector2(4, 4)
		img.blend_rect(ci, Rect2i(0, 0, ci.get_width(), ci.get_height()), Vector2i(mp))
	save_shot(img, name)


func nearest(s: Sim, from: Dictionary, rtype: String) -> Dictionary:
	return s.nearest_resource(Vector2i(from.x, from.y), rtype, 30)


func _ready() -> void:
	# ---------- 1. gather wood with no Village Center, then build one
	s = two_sides(11)
	var vs := units_of(s, 0, "villager")
	var tree := nearest(s, vs[0], "wood")
	s.apply_cmd(1, {"t": "gather", "ids": vs.map(func(e): return e.id), "tgt": tree.id})
	sim_steps(s, 400)
	var waiting := vs.filter(func(e): return e.st == "return" and e.carry_n > 0 and e.get("waiting", false))
	check(waiting.size() == vs.size(), "all villagers keep their wood and wait (%d / %d)" % [waiting.size(), vs.size()])
	check(vs.all(func(e): return e.path.is_empty()), "waiting villagers stand still")
	var warned := s.events.any(func(ev): return str(ev.msg).contains("nowhere to drop off"))
	check(warned, "player is told to build a Village Center")
	var wood0: int = s.players[0].res.wood
	var leader: Dictionary = units_of(s, 0, "leader")[0]
	var spot := find_spot(s, 0, "town_center", s.tile_of(leader))
	s.apply_cmd(1, {"t": "build", "ids": [leader.id], "b": "town_center", "x": spot.x, "y": spot.y})
	var built := false
	for i in 1500:
		s.step()
		if s.has_capital(0):
			built = true
		if built and s.players[0].res.wood > wood0 + 30:
			break
	check(built, "Village Center got built")
	check(s.players[0].res.wood > wood0, "waiting villagers dropped their wood off (%d -> %d)" % [wood0, s.players[0].res.wood])
	var back := vs.filter(func(e): return s.ents.has(e.id) and e.st in ["gather", "return"])
	check(back.size() == vs.size(), "and went back to chopping (%d / %d)" % [back.size(), vs.size()])

	# ---------- 2. a farm takes at most max_workers
	var mw := int(Mods.data.buildings.farm.get("max_workers", 0))
	check(mw == 1, "farm max_workers is 1")
	var tc := {}
	for id in s.buildings_of(0):
		if s.bdef(s.ents[id]).get("is_capital", false):
			tc = s.ents[id]
	var fs := find_spot(s, 0, "farm", Vector2i(tc.tx, tc.ty))
	var farm := s.spawn_building(0, "farm", fs.x, fs.y, true)
	s.apply_cmd(1, {"t": "gather", "ids": vs.map(func(e): return e.id), "tgt": farm.id})
	sim_steps(s, 200)
	var on_farm := vs.filter(func(e): return e.tgt == farm.id and e.st in ["gather", "return"])
	check(on_farm.size() == mw, "only %d villagers work the farm (got %d)" % [mw, on_farm.size()])
	check(s.workers_at(farm).size() == mw, "workers_at reports the farm crew")
	var others := vs.filter(func(e): return e.tgt != farm.id)
	check(others.all(func(e): return e.st != "idle"), "the rest found something else")
	var food0: int = s.players[0].res.food
	sim_steps(s, 600)
	check(s.players[0].res.food > food0, "farm food arrives (%d -> %d)" % [food0, s.players[0].res.food])
	var still := vs.filter(func(e): return e.tgt == farm.id and e.st in ["gather", "return"])
	check(still.size() == mw, "the same farmer keeps the farm")
	# farms never run out
	sim_steps(s, 3000)
	check(s.ents.has(farm.id) and s.has_food_left(farm), "farm still standing and producing after 5 more minutes")
	var fin: int = s.players[0].food_in
	sim_steps(s, 600)
	check(s.players[0].food_in > fin, "and food keeps coming")

	# ---------- 2a. one villager, several shift-placed buildings: builds them all in order
	var s3 := two_sides(9)
	s3.players[0].res = {"food": 2000, "wood": 2000, "clay": 2000, "metal": 2000}
	var lead3: Dictionary = units_of(s3, 0, "leader")[0]
	var tcs3 := find_spot(s3, 0, "town_center", s3.tile_of(lead3))
	s3.spawn_building(0, "town_center", tcs3.x, tcs3.y, true)
	var v3: Dictionary = units_of(s3, 0, "villager")[0]
	var sites := []
	var anchor := s3.tile_of(v3)
	for i in 3:
		var hs3 := find_spot(s3, 0, "house", anchor + Vector2i(i * 4 - 4, 6))
		s3.apply_cmd(1, {"t": "build", "ids": [v3.id], "b": "house", "x": hs3.x, "y": hs3.y, "q": true})
		sites.append(s3.order[s3.order.size() - 1])
	check(v3.tgt == sites[0] and v3.bq == [sites[1], sites[2]], "first site now, two queued (%s / %s)" % [v3.tgt, v3.bq])
	var order_done := []
	for i in 4000:
		s3.step()
		for sid in sites:
			if s3.ents.has(sid) and s3.ents[sid].done and not sid in order_done:
				order_done.append(sid)
		if order_done.size() == 3:
			break
	check(order_done == sites, "all three built, in order (%s)" % [order_done])
	check(v3.bq.is_empty(), "build list empty afterwards")
	# a plain (non-shift) order replaces the list
	var a1 := find_spot(s3, 0, "house", anchor + Vector2i(0, -8))
	s3.apply_cmd(1, {"t": "build", "ids": [v3.id], "b": "house", "x": a1.x, "y": a1.y, "q": true})
	var a2 := find_spot(s3, 0, "house", anchor + Vector2i(6, -8))
	s3.apply_cmd(1, {"t": "build", "ids": [v3.id], "b": "house", "x": a2.x, "y": a2.y, "q": true})
	check(v3.bq.size() == 1, "queued one more")
	s3.apply_cmd(1, {"t": "move", "ids": [v3.id], "x": anchor.x, "y": anchor.y})
	check(v3.bq.is_empty(), "a move order clears the build list")

	# ---------- 2c. soil quality
	var s4 := two_sides(21, {"map": "river"})
	var lo := 999
	var hi := -1
	var near_w := 0
	var near_n := 0
	var far_w := 0
	var far_n := 0
	for y in s4.N:
		for x in s4.N:
			var v: int = s4.soil[s4.idx(x, y)]
			lo = mini(lo, v)
			hi = maxi(hi, v)
			if s4.terrain[s4.idx(x, y)] != 3:
				var by_water := false
				for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if s4.inb(x + dd.x, y + dd.y) and s4.terrain[s4.idx(x + dd.x, y + dd.y)] == 3:
						by_water = true
				if by_water:
					near_w += v
					near_n += 1
				else:
					far_w += v
					far_n += 1
	check(lo >= 0 and hi == 100 and hi - lo > 50, "soil varies across the map (%d..%d)" % [lo, hi])
	check(near_n > 0 and near_w / near_n > far_w / maxi(far_n, 1) + 10, "riverbanks are more fertile (%d vs %d)" % [near_w / maxi(near_n, 1), far_w / maxi(far_n, 1)])
	var s5 := two_sides(21, {"map": "river"})
	check(s5.soil == s4.soil, "same seed, same soil (multiplayer safe)")
	# farm output follows soil
	var fv := units_of(s4, 0, "villager")
	var spots := []
	for y in range(4, s4.N - 6):
		for x in range(4, s4.N - 6):
			if s4.can_place(0, "farm", x, y) and s4.area_free(x - 1, y - 1, 4):
				spots.append(Vector2i(x, y))
	spots.sort_custom(func(a, b): return s4.soil_of_area(a.x, a.y, 2) < s4.soil_of_area(b.x, b.y, 2))
	var poor: Dictionary = s4.spawn_building(0, "farm", spots[0].x, spots[0].y, true)
	var rich: Dictionary = s4.spawn_building(0, "farm", spots[spots.size() - 1].x, spots[spots.size() - 1].y, true)
	check(poor.soil < 30 and rich.soil > 70, "found poor (%d) and rich (%d) ground" % [poor.soil, rich.soil])
	check(is_equal_approx(s4.soil_mul(0), 0.2) and is_equal_approx(s4.soil_mul(100), 1.5), "farm output: 20% at 0% soil, 150% at 100%")
	check(Sim.soil_name(poor.soil) in ["Poor", "Thin"] and Sim.soil_name(rich.soil) in ["Good", "Rich"], "soil names")
	s4.apply_cmd(1, {"t": "gather", "ids": [fv[0].id], "tgt": poor.id})
	s4.apply_cmd(1, {"t": "gather", "ids": [fv[1].id], "tgt": rich.id})
	for i in 900:
		s4.step()
		if fv[0].get("gt", 0) > 0 and fv[1].get("gt", 0) > 0 and fv[0].tgt == poor.id and fv[1].tgt == rich.id and fv[0].st == "gather" and fv[1].st == "gather":
			break
	check(int(fv[0].gt) > int(fv[1].gt), "rich soil farms faster (ticks per food: poor %d, rich %d)" % [fv[0].gt, fv[1].gt])

	# ---------- 2b. eating and starving
	var s2 := two_sides(5)
	var p0: Dictionary = s2.players[0]
	var expect := 0.0
	for id in s2.order:
		var e: Dictionary = s2.ents[id]
		if e.k == "u" and e.owner == 0:
			expect += float(Mods.data.units[e.type].get("upkeep", 0))
	p0.res.food = 1000
	for i in 600:   # one minute
		s2.step()
	check(absf(p0.upkeep_rate - expect) < 0.01, "upkeep rate is the sum of unit upkeep (%s vs %s)" % [p0.upkeep_rate, expect])
	check(absi((1000 - p0.res.food) - int(expect)) <= 1, "a minute eats %d food (ate %d)" % [int(expect), 1000 - p0.res.food])
	check(p0.food_eaten == 1000 - p0.res.food, "food_eaten tracks it")
	var vil: Dictionary = units_of(s2, 0, "villager")[0]
	var atk0 := s2.stat(vil, "attack", 0)
	var spd0 := s2.stat(vil, "speed", 0)
	p0.res.food = 0
	sim_steps(s2, 70)
	check(p0.starving, "no food: starving")
	check(s2.stat(vil, "attack", 0) < atk0 and s2.stat(vil, "speed", 0) < spd0, "starving units are weaker and slower")
	check(s2.events.any(func(ev): return str(ev.msg).begins_with("Your people are starving")), "starving warning")
	p0.res.food = 500
	sim_steps(s2, 70)
	check(not p0.starving and is_equal_approx(s2.stat(vil, "speed", 0), spd0), "fed again: back to normal")
	p0.techs["nile_granaries"] = true
	s2.recompute(0)
	check(is_equal_approx(s2.stat(vil, "upkeep", 0), 3.0 * 0.75), "Nile Granaries cut upkeep 25%")

	# ---------- 3. in a real game: cursors and slots
	own_pointer = true          # (the real mouse may be moving about)
	await start({}, 1)
	g.ais.clear()
	var my := units_of(s, me, "villager")
	var ids: Array = my.map(func(e): return e.id)
	var r_wood := nearest(s, my[0], "wood")
	var r_metal := nearest(s, my[0], "metal")
	var r_clay := nearest(s, my[0], "clay")
	check(g.cursor_for(ids, r_wood) == "axe", "axe over a tree")
	check(g.cursor_for(ids, r_metal) == "pickaxe", "pickaxe over metal")
	check(g.cursor_for(ids, r_clay) == "shovel", "shovel over clay")
	var animal := {}
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "r" and Mods.data.resources.get(e.type, {}).get("huntable", false):
			animal = e
			break
	check(g.cursor_for(ids, animal) == "spear", "spear over an animal")
	check(g.cursor_for(ids, units_of(s, 1 - me, "villager")[0]) == "sword", "sword over an enemy")
	# give us a Village Center, a finished farm with one farmer, and a building site
	var lead: Dictionary = units_of(s, me, "leader")[0]
	var tcs := find_spot(s, me, "town_center", s.tile_of(lead))
	var gtc: Dictionary = s.spawn_building(me, "town_center", tcs.x, tcs.y, true)
	var f1s := find_spot(s, me, "farm", Vector2i(gtc.tx + 5, gtc.ty))
	var f1: Dictionary = s.spawn_building(me, "farm", f1s.x, f1s.y, true)
	var hs := find_spot(s, me, "house", Vector2i(gtc.tx, gtc.ty + 5))
	var site: Dictionary = s.spawn_building(me, "house", hs.x, hs.y, false)
	g.send({"t": "gather", "ids": [ids[0]], "tgt": f1.id})
	g.send({"t": "work", "ids": [ids[1], ids[2]], "tgt": site.id})
	await pause(g, 1.5)
	check(g.cursor_for(ids, f1) == "sickle", "sickle over our farm")
	check(g.cursor_for(ids, site) == "hammer", "hammer over a building site")
	var info: Array = g.worker_slots(f1)
	check(info.size() == 3 and info[0] == 1 and info[1] == 1, "farm shows its 1 slot filled (%s)" % [info])
	info = g.worker_slots(site)
	check(info.size() == 3 and info[1] == 2, "site shows 2 builders (%s)" % [info])
	check(g._slot_full != null and g._slot_empty != null, "villager outline icons made")
	# real mouse hover: select villagers, move over the farm
	await shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = ids
	g.cam.position = g.iso(f1.tx + 1, f1.ty + 1)
	await frame(g)
	var mp: Vector2 = g.to_screen(g.iso(f1.tx + 1, f1.ty + 1))
	point(mp)
	await wait_for(g, func(): return g.hover_id == f1.id and Cursors.current == "sickle")
	check(g.hover_id == f1.id, "hovering the farm (hover %d, farm %d)" % [g.hover_id, f1.id])
	check(Cursors.current == "sickle", "cursor became the sickle (%s)" % Cursors.current)
	await _snap("hover_farm")
	g.cam.position = g.iso(site.tx + 1, site.ty + 1)
	await frame(g)
	mp = g.to_screen(g.iso(site.tx + 1, site.ty + 1))
	point(mp)
	await wait_for(g, func(): return g.hover_id == site.id and Cursors.current == "hammer")
	check(g.hover_id == site.id, "hovering the building site")
	check(Cursors.current == "hammer", "cursor became the hammer (%s)" % Cursors.current)
	await _snap("hover_site")
	# an empty farm shows grey outlines
	var f2s := find_spot(s, me, "farm", Vector2i(gtc.tx - 5, gtc.ty))
	var f2: Dictionary = s.spawn_building(me, "farm", f2s.x, f2s.y, true)
	g.selected = []
	g.cam.position = g.iso(f2.tx + 1, f2.ty + 1)
	await frame(g)
	mp = g.to_screen(g.iso(f2.tx + 1, f2.ty + 1))
	point(mp)
	await pause(g, 0.3)
	check(g.worker_slots(f2)[1] == 0, "empty farm has no workers")
	check(Cursors.current == "arrow", "nothing selected: normal arrow")
	await _snap("hover_empty_farm")
	# build list path: one villager, three queued houses
	var bv: Dictionary = s.ents[ids[3]]
	s.players[me].res.wood = 2000
	s.players[me].res.clay = 2000
	var anc: Vector2i = s.tile_of(bv)
	var placed := []
	for i in 3:
		for tries in 200:
			var cand: Vector2i = anc + Vector2i(3 + i * 3 + tries % 10 - 5, -2 - tries / 10 + 8)
			if s.can_place(me, "house", cand.x, cand.y):
				s.apply_cmd(Net.my_id(), {"t": "build", "ids": [bv.id], "b": "house", "x": cand.x, "y": cand.y, "q": true})
				placed.append(cand)
				break
	await shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [bv.id]
	g.cam.position = g.iso(placed[1].x, placed[1].y)
	await pause(g, 1.0)
	check(placed.size() == 3 and bv.bq.size() == 2, "in game: two houses waiting (placed %d, queued %d)" % [placed.size(), bv.bq.size()])
	await _snap("build_queue")
	g.selected = []
	# fields of every soil quality side by side, and the soil map while placing a farm
	# find a clear strip of ground for five fields in a row
	var row := []
	var strip := Vector2i(-1, -1)
	for y in range(6, s.N - 8):
		for x in range(6, s.N - 20):
			var clear := true
			for k in 5:
				if not s.area_free(x + k * 3 - 1, y - 1, 4) or not s.can_place(me, "farm", x + k * 3, y):
					clear = false
					break
			if clear:
				strip = Vector2i(x, y)
				break
		if strip.x >= 0:
			break
	for k in 5:
		var ff: Dictionary = s.spawn_building(me, "farm", strip.x + k * 3, strip.y, true)
		ff.soil = [10, 30, 50, 70, 92][k]
		row.append(ff)
	check(row.all(func(f): return not f.is_empty()), "five sample fields placed")
	g.cam.position = g.iso(row[2].tx + 1, row[2].ty + 1)
	g.selected = []
	point(Vector2(640, 420))
	await pause(g, 0.6)
	await picture("farm_soil_row", 0)
	await shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [ids[4]]
	g.start_placing("farm")
	g.cam.position = g.iso(gtc.tx + 6, gtc.ty + 2)
	await frame(g)
	var c2: Vector2 = g.to_screen(g.iso(gtc.tx + 6, gtc.ty + 2))
	point(c2)
	await pause(g, 0.6)
	await picture("farm_soil_place", 0)
	g.placing = ""
	# food readout in the top bar
	s.players[me].res.food = 500
	await pause(g, 2.0)
	var fr: String = g.hud.food_rate.text
	check(fr.ends_with("/m"), "food rate shown (%s)" % fr)
	var tip: String = g.hud.food_panel.get_meta("tip")
	check(tip.contains("Eaten") and tip.contains("Villager"), "food tooltip lists who eats")
	finish("gather_qa")
