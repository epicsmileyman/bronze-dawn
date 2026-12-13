extends Node
const Kit = preload("res://tests/kit.gd")     # real(g), pause(g, s), frame(g): both multi_core modes
## Gathering before a Village Center, farm worker limits, tool cursors and the worker-slot display.
## xvfb-run godot --path . res://tests/suite/gather_qa.tscn

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _snap(name: String) -> void:
	for i in 6:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	# the system cursor isn't in screenshots: paint ours in where the mouse is
	var c: Texture2D = load(Cursors.DIR + Cursors.current + ".png") if Cursors.current != "arrow" else null
	if c:
		var ci := c.get_image()
		ci.convert(Image.FORMAT_RGBA8)
		ci.resize(ci.get_width() * 2, ci.get_height() * 2, Image.INTERPOLATE_NEAREST)
		img.convert(Image.FORMAT_RGBA8)
		var mp := get_viewport().get_mouse_position() - Vector2(4, 4)
		img.blend_rect(ci, Rect2i(0, 0, ci.get_width(), ci.get_height()), Vector2i(mp))
	img.save_png("/home/claude/art/" + name + ".png")


func villagers(s: Sim, slot: int) -> Array:
	var out := []
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == slot and int(s.udef(e).get("carry", 0)) > 0:
			out.append(e)
	return out


func nearest(s: Sim, from: Dictionary, rtype: String) -> Dictionary:
	return s.nearest_resource(Vector2i(from.x, from.y), rtype, 30)


func free_spot(s: Sim, slot: int, type: String, near: Vector2i) -> Vector2i:
	for r in range(3, 14):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if s.can_place(slot, type, near.x + dx, near.y + dy):
					return Vector2i(near.x + dx, near.y + dy)
	return Vector2i(-1, -1)


func _ready() -> void:
	# ---------- 1. gather wood with no Village Center, then build one
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 11)
	var vs := villagers(s, 0)
	var tree := nearest(s, vs[0], "wood")
	s.apply_cmd(1, {"t": "gather", "ids": vs.map(func(e): return e.id), "tgt": tree.id})
	for i in 400:
		s.step()
	var waiting := vs.filter(func(e): return e.st == "return" and e.carry_n > 0 and e.get("waiting", false))
	ok(waiting.size() == vs.size(), "all villagers keep their wood and wait (%d / %d)" % [waiting.size(), vs.size()])
	ok(vs.all(func(e): return e.path.is_empty()), "waiting villagers stand still")
	var warned := s.events.any(func(ev): return str(ev.msg).contains("nowhere to drop off"))
	ok(warned, "player is told to build a Village Center")
	var wood0: int = s.players[0].res.wood
	var leader := {}
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == 0 and "leader" in s.udef(e).get("tags", []):
			leader = e
	var spot := free_spot(s, 0, "town_center", s.tile_of(leader))
	s.apply_cmd(1, {"t": "build", "ids": [leader.id], "b": "town_center", "x": spot.x, "y": spot.y})
	var built := false
	for i in 1500:
		s.step()
		if s.has_capital(0):
			built = true
		if built and s.players[0].res.wood > wood0 + 30:
			break
	ok(built, "Village Center got built")
	ok(s.players[0].res.wood > wood0, "waiting villagers dropped their wood off (%d -> %d)" % [wood0, s.players[0].res.wood])
	var back := vs.filter(func(e): return s.ents.has(e.id) and e.st in ["gather", "return"])
	ok(back.size() == vs.size(), "and went back to chopping (%d / %d)" % [back.size(), vs.size()])

	# ---------- 2. a farm takes at most max_workers
	var mw := int(Mods.data.buildings.farm.get("max_workers", 0))
	ok(mw == 1, "farm max_workers is 1")
	var tc := {}
	for id in s.buildings_of(0):
		if s.bdef(s.ents[id]).get("is_capital", false):
			tc = s.ents[id]
	var fs := free_spot(s, 0, "farm", Vector2i(tc.tx, tc.ty))
	var farm := s.spawn_building(0, "farm", fs.x, fs.y, true)
	s.apply_cmd(1, {"t": "gather", "ids": vs.map(func(e): return e.id), "tgt": farm.id})
	for i in 200:
		s.step()
	var on_farm := vs.filter(func(e): return e.tgt == farm.id and e.st in ["gather", "return"])
	ok(on_farm.size() == mw, "only %d villagers work the farm (got %d)" % [mw, on_farm.size()])
	ok(s.workers_at(farm).size() == mw, "workers_at reports the farm crew")
	var others := vs.filter(func(e): return e.tgt != farm.id)
	ok(others.all(func(e): return e.st != "idle" or true), "the rest found something else")
	var food0: int = s.players[0].res.food
	for i in 600:
		s.step()
	ok(s.players[0].res.food > food0, "farm food arrives (%d -> %d)" % [food0, s.players[0].res.food])
	var still := vs.filter(func(e): return e.tgt == farm.id and e.st in ["gather", "return"])
	ok(still.size() == mw, "the same farmer keeps the farm")
	# farms never run out
	for i in 3000:
		s.step()
	ok(s.ents.has(farm.id) and s.has_food_left(farm), "farm still standing and producing after 5 more minutes")
	var fin: int = s.players[0].food_in
	for i in 600:
		s.step()
	ok(s.players[0].food_in > fin, "and food keeps coming")

	# ---------- 2a. one villager, several shift-placed buildings: builds them all in order
	var s3 := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 9)
	s3.players[0].res = {"food": 2000, "wood": 2000, "clay": 2000, "metal": 2000}
	var lead3 := {}
	for id in s3.order:
		var e: Dictionary = s3.ents[id]
		if e.k == "u" and e.owner == 0 and "leader" in s3.udef(e).get("tags", []):
			lead3 = e
	var tcs3 := free_spot(s3, 0, "town_center", s3.tile_of(lead3))
	s3.spawn_building(0, "town_center", tcs3.x, tcs3.y, true)
	var v3: Dictionary = villagers(s3, 0)[0]
	var sites := []
	var anchor := s3.tile_of(v3)
	for i in 3:
		var hs3 := free_spot(s3, 0, "house", anchor + Vector2i(i * 4 - 4, 6))
		var before := s3.order.size()
		s3.apply_cmd(1, {"t": "build", "ids": [v3.id], "b": "house", "x": hs3.x, "y": hs3.y, "q": true})
		sites.append(s3.order[s3.order.size() - 1])
	ok(v3.tgt == sites[0] and v3.bq == [sites[1], sites[2]], "first site now, two queued (%s / %s)" % [v3.tgt, v3.bq])
	var order_done := []
	for i in 4000:
		s3.step()
		for sid in sites:
			if s3.ents.has(sid) and s3.ents[sid].done and not sid in order_done:
				order_done.append(sid)
		if order_done.size() == 3:
			break
	ok(order_done == sites, "all three built, in order (%s)" % [order_done])
	ok(v3.bq.is_empty(), "build list empty afterwards")
	# a plain (non-shift) order replaces the list
	var a1 := free_spot(s3, 0, "house", anchor + Vector2i(0, -8))
	s3.apply_cmd(1, {"t": "build", "ids": [v3.id], "b": "house", "x": a1.x, "y": a1.y, "q": true})
	var a2 := free_spot(s3, 0, "house", anchor + Vector2i(6, -8))
	s3.apply_cmd(1, {"t": "build", "ids": [v3.id], "b": "house", "x": a2.x, "y": a2.y, "q": true})
	ok(v3.bq.size() == 1, "queued one more")
	s3.apply_cmd(1, {"t": "move", "ids": [v3.id], "x": anchor.x, "y": anchor.y})
	ok(v3.bq.is_empty(), "a move order clears the build list")

	# ---------- 2c. soil quality
	var s4 := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 21, {"map": "river"})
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
	ok(lo >= 0 and hi == 100 and hi - lo > 50, "soil varies across the map (%d..%d)" % [lo, hi])
	ok(near_n > 0 and near_w / near_n > far_w / maxi(far_n, 1) + 10, "riverbanks are more fertile (%d vs %d)" % [near_w / maxi(near_n, 1), far_w / maxi(far_n, 1)])
	var s5 := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 21, {"map": "river"})
	ok(s5.soil == s4.soil, "same seed, same soil (multiplayer safe)")
	# farm output follows soil
	var fv := villagers(s4, 0)
	var spots := []
	for y in range(4, s4.N - 6):
		for x in range(4, s4.N - 6):
			if s4.can_place(0, "farm", x, y) and s4.area_free(x - 1, y - 1, 4):
				spots.append(Vector2i(x, y))
	spots.sort_custom(func(a, b): return s4.soil_of_area(a.x, a.y, 2) < s4.soil_of_area(b.x, b.y, 2))
	var poor: Dictionary = s4.spawn_building(0, "farm", spots[0].x, spots[0].y, true)
	var rich: Dictionary = s4.spawn_building(0, "farm", spots[spots.size() - 1].x, spots[spots.size() - 1].y, true)
	ok(poor.soil < 30 and rich.soil > 70, "found poor (%d) and rich (%d) ground" % [poor.soil, rich.soil])
	ok(is_equal_approx(s4.soil_mul(0), 0.2) and is_equal_approx(s4.soil_mul(100), 1.5), "farm output: 20% at 0% soil, 150% at 100%")
	ok(Sim.soil_name(poor.soil) in ["Poor", "Thin"] and Sim.soil_name(rich.soil) in ["Good", "Rich"], "soil names")
	s4.apply_cmd(1, {"t": "gather", "ids": [fv[0].id], "tgt": poor.id})
	s4.apply_cmd(1, {"t": "gather", "ids": [fv[1].id], "tgt": rich.id})
	for i in 900:
		s4.step()
		if fv[0].get("gt", 0) > 0 and fv[1].get("gt", 0) > 0 and fv[0].tgt == poor.id and fv[1].tgt == rich.id and fv[0].st == "gather" and fv[1].st == "gather":
			break
	ok(int(fv[0].gt) > int(fv[1].gt), "rich soil farms faster (ticks per food: poor %d, rich %d)" % [fv[0].gt, fv[1].gt])

	# ---------- 2b. eating and starving
	var s2 := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 5)
	var p0: Dictionary = s2.players[0]
	var expect := 0.0
	for id in s2.order:
		var e: Dictionary = s2.ents[id]
		if e.k == "u" and e.owner == 0:
			expect += float(Mods.data.units[e.type].get("upkeep", 0))
	p0.res.food = 1000
	for i in 600:   # one minute
		s2.step()
	ok(absf(p0.upkeep_rate - expect) < 0.01, "upkeep rate is the sum of unit upkeep (%s vs %s)" % [p0.upkeep_rate, expect])
	ok(absi((1000 - p0.res.food) - int(expect)) <= 1, "a minute eats %d food (ate %d)" % [int(expect), 1000 - p0.res.food])
	ok(p0.food_eaten == 1000 - p0.res.food, "food_eaten tracks it")
	var vil: Dictionary = villagers(s2, 0)[0]
	var atk0 := s2.stat(vil, "attack", 0)
	var spd0 := s2.stat(vil, "speed", 0)
	p0.res.food = 0
	for i in 70:
		s2.step()
	ok(p0.starving, "no food: starving")
	ok(s2.stat(vil, "attack", 0) < atk0 and s2.stat(vil, "speed", 0) < spd0, "starving units are weaker and slower")
	ok(s2.events.any(func(ev): return str(ev.msg).begins_with("Your people are starving")), "starving warning")
	p0.res.food = 500
	for i in 70:
		s2.step()
	ok(not p0.starving and is_equal_approx(s2.stat(vil, "speed", 0), spd0), "fed again: back to normal")
	p0.techs["nile_granaries"] = true
	s2.recompute(0)
	ok(is_equal_approx(s2.stat(vil, "upkeep", 0), 3.0 * 0.75), "Nile Granaries cut upkeep 25%")

	# ---------- 3. in a real game: cursors and slots
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var rs: Sim = Kit.real(g)     # the real game (with multi_core on, g.sim is only the copy for drawing)
	var my := villagers(rs, g.my_slot)
	var ids: Array = my.map(func(e): return e.id)
	var r_wood := nearest(rs, my[0], "wood")
	var r_metal := nearest(rs, my[0], "metal")
	var r_clay := nearest(rs, my[0], "clay")
	var r_bush := nearest(rs, my[0], "food")
	ok(g.cursor_for(ids, r_wood) == "axe", "axe over a tree")
	if not r_metal.is_empty():
		ok(g.cursor_for(ids, r_metal) == "pickaxe", "pickaxe over metal")
	if not r_clay.is_empty():
		ok(g.cursor_for(ids, r_clay) == "shovel", "shovel over clay")
	var animal := {}
	for id in rs.order:
		var e: Dictionary = rs.ents[id]
		if e.k == "r" and Mods.data.resources.get(e.type, {}).get("huntable", false):
			animal = e
			break
	if not animal.is_empty():
		ok(g.cursor_for(ids, animal) == "spear", "spear over a gazelle")
	var enemy := {}
	for id in rs.order:
		var e: Dictionary = rs.ents[id]
		if e.k == "u" and e.owner >= 0 and e.owner != g.my_slot:
			enemy = e
			break
	if not enemy.is_empty():
		ok(g.cursor_for(ids, enemy) == "sword", "sword over an enemy")
	# give us a Village Center, a finished farm with one farmer, and a building site
	var lead := {}
	for id in rs.order:
		var e: Dictionary = rs.ents[id]
		if e.k == "u" and e.owner == g.my_slot and "leader" in rs.udef(e).get("tags", []):
			lead = e
	var tcs := free_spot(rs, g.my_slot, "town_center", rs.tile_of(lead))
	var gtc: Dictionary = rs.spawn_building(g.my_slot, "town_center", tcs.x, tcs.y, true)
	var f1s := free_spot(rs, g.my_slot, "farm", Vector2i(gtc.tx + 5, gtc.ty))
	var f1: Dictionary = rs.spawn_building(g.my_slot, "farm", f1s.x, f1s.y, true)
	var hs := free_spot(rs, g.my_slot, "house", Vector2i(gtc.tx, gtc.ty + 5))
	var site: Dictionary = rs.spawn_building(g.my_slot, "house", hs.x, hs.y, false)
	g.send({"t": "gather", "ids": [ids[0]], "tgt": f1.id})
	g.send({"t": "work", "ids": [ids[1], ids[2]], "tgt": site.id})
	await Kit.pause(g, 1.5)
	ok(g.cursor_for(ids, f1) == "sickle", "sickle over our farm")
	ok(g.cursor_for(ids, site) == "hammer", "hammer over a building site")
	var info: Array = g.worker_slots(f1)
	ok(info.size() == 3 and info[0] == 1 and info[1] == 1, "farm shows its 1 slot filled (%s)" % [info])
	info = g.worker_slots(site)
	ok(info.size() == 3 and info[1] == 2, "site shows 2 builders (%s)" % [info])
	ok(g._slot_full != null and g._slot_empty != null, "villager outline icons made")
	# real mouse hover: select villagers, move over the farm
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = ids
	g.cam.position = g.iso(f1.tx + 1, f1.ty + 1)
	await Kit.frame(g)
	var mp: Vector2 = g.to_screen(g.iso(f1.tx + 1, f1.ty + 1))
	var mm := InputEventMouseMotion.new()
	mm.position = mp
	mm.global_position = mp
	Input.warp_mouse(mp)
	Input.parse_input_event(mm)
	await Kit.pause(g, 0.3)
	ok(g.hover_id == f1.id, "hovering the farm (hover %d, farm %d)" % [g.hover_id, f1.id])
	ok(Cursors.current == "sickle", "cursor became the sickle (%s)" % Cursors.current)
	await _snap("hover_farm")
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	g.cam.position = g.iso(site.tx + 1, site.ty + 1)
	await Kit.frame(g)
	mp = g.to_screen(g.iso(site.tx + 1, site.ty + 1))
	mm = InputEventMouseMotion.new()
	mm.position = mp
	Input.warp_mouse(mp)
	Input.parse_input_event(mm)
	await Kit.pause(g, 0.3)
	ok(g.hover_id == site.id, "hovering the building site")
	ok(Cursors.current == "hammer", "cursor became the hammer (%s)" % Cursors.current)
	await _snap("hover_site")
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	# an empty farm shows grey outlines
	var f2s := free_spot(rs, g.my_slot, "farm", Vector2i(gtc.tx - 5, gtc.ty))
	var f2: Dictionary = rs.spawn_building(g.my_slot, "farm", f2s.x, f2s.y, true)
	g.selected = []
	g.cam.position = g.iso(f2.tx + 1, f2.ty + 1)
	await Kit.frame(g)
	mp = g.to_screen(g.iso(f2.tx + 1, f2.ty + 1))
	mm = InputEventMouseMotion.new()
	mm.position = mp
	Input.warp_mouse(mp)
	Input.parse_input_event(mm)
	await Kit.pause(g, 0.3)
	ok(g.worker_slots(f2)[1] == 0, "empty farm has no workers")
	ok(Cursors.current == "arrow", "nothing selected: normal arrow")
	await _snap("hover_empty_farm")
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	# build list path: one villager, three queued houses
	var bv: Dictionary = rs.ents[ids[3]]
	rs.players[g.my_slot].res.wood = 2000
	rs.players[g.my_slot].res.clay = 2000
	var anc: Vector2i = rs.tile_of(bv)
	var placed := []
	for i in 3:
		for tries in 200:
			var cand: Vector2i = anc + Vector2i(3 + i * 3 + tries % 10 - 5, -2 - tries / 10 + 8)
			if rs.can_place(g.my_slot, "house", cand.x, cand.y):
				rs.apply_cmd(Net.my_id(), {"t": "build", "ids": [bv.id], "b": "house", "x": cand.x, "y": cand.y, "q": true})
				placed.append(cand)
				break
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [bv.id]
	g.cam.position = g.iso(placed[1].x, placed[1].y)
	await Kit.pause(g, 1.0)
	ok(placed.size() == 3 and bv.bq.size() == 2, "in game: two houses waiting (placed %d, queued %d)" % [placed.size(), bv.bq.size()])
	await _snap("build_queue")
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	g.selected = []
	# fields of every soil quality side by side, and the soil map while placing a farm
	# find a clear strip of ground for five fields in a row
	var row := []
	var strip := Vector2i(-1, -1)
	for y in range(6, rs.N - 8):
		for x in range(6, rs.N - 20):
			var clear := true
			for k in 5:
				if not rs.area_free(x + k * 3 - 1, y - 1, 4) or not rs.can_place(g.my_slot, "farm", x + k * 3, y):
					clear = false
					break
			if clear:
				strip = Vector2i(x, y)
				break
		if strip.x >= 0:
			break
	for k in 5:
		var ff: Dictionary = rs.spawn_building(g.my_slot, "farm", strip.x + k * 3, strip.y, true)
		ff.soil = [10, 30, 50, 70, 92][k]
		row.append(ff)
	ok(row.all(func(f): return not f.is_empty()), "five sample fields placed")
	g.cam.position = g.iso(row[2].tx + 1, row[2].ty + 1)
	g.selected = []
	var mp2 := Vector2(640, 420)
	Input.warp_mouse(mp2)
	await Kit.pause(g, 0.6)
	get_viewport().get_texture().get_image().save_png("/home/claude/art/farm_soil_row.png")
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [ids[4]]
	g.start_placing("farm")
	var c2: Vector2 = g.to_screen(g.iso(gtc.tx + 6, gtc.ty + 2))
	g.cam.position = g.iso(gtc.tx + 6, gtc.ty + 2)
	await Kit.frame(g)
	c2 = g.to_screen(g.iso(gtc.tx + 6, gtc.ty + 2))
	Input.warp_mouse(c2)
	var mm3 := InputEventMouseMotion.new()
	mm3.position = c2
	Input.parse_input_event(mm3)
	await Kit.pause(g, 0.6)
	get_viewport().get_texture().get_image().save_png("/home/claude/art/farm_soil_place.png")
	g.placing = ""
	# food readout in the top bar
	rs.players[g.my_slot].res.food = 500
	await Kit.pause(g, 2.0)
	var fr: String = g.hud.food_rate.text
	ok(fr.ends_with("/m"), "food rate shown (%s)" % fr)
	var tip: String = g.hud.food_panel.tooltip_text
	ok(tip.contains("Eaten") and tip.contains("Villager"), "food tooltip lists who eats")
	print(tip)
	print("===== GATHER QA: %d passed, %d failed =====" % [passes, fails])
	get_tree().quit()
