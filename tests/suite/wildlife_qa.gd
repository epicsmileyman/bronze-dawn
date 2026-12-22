extends "res://tests/kit.gd"
## The small life of the map types (scripts/game/wildlife.gd): each map has its own and no more than the limit; it never
## touches the game (checksum, the shared random numbers); it keeps to what is in sight, to the zoom, the season and the
## settings; it runs from units; it stands the view turned, the map's corners, a match watched from its recording, and
## going back to the menu. Prints what a frame of its script costs.
const W := preload("res://scripts/game/wildlife.gd")
const NAMES := ["duck", "heron", "dragonfly", "butterfly", "frog", "lizard", "marmot", "vulture", "eagle", "swallow",
	"devil", "sand", "gust", "mist", "cloud"]
var w


func _ready() -> void:
	checks = false
	for kv in [["fx_quality", 3], ["scenery", true], ["detail_level", 2], ["edge_scroll", false]]:
		Settings.values[kv[0]] = kv[1]
	for map in W.MAPS:
		await _new_game(map)
		await _map(map)
	await _rules()
	await _recording()
	finish("wildlife_qa")


func _new_game(map: String) -> void:
	if g == null:
		await start({"seed": 17, "map": map, "size": "small"})
	else:
		Net.single_player("Matt")
		Net.set_setting("seed", 17)
		Net.set_setting("map", map)
		Net.start_game()
		await get_tree().process_frame
		g = main.game
	s = real(g)
	w = g._wildlife
	# (held still: the test goes through its frames by hand)
	g.paused = true
	settle(g)


## n frames of the wildlife alone, and the most things there were in one.
func _go(n: int, each := Callable()) -> int:
	var most := 0
	for i in n:
		w._process(0.034)
		most = maxi(most, w.things.size())
		if each.is_valid():
			each.call()
	return most


func _look_at(x: float, y: float) -> void:
	g.cam.position = g.iso(x, y)
	g.cam.force_update_scroll()


## The middle of the 8 x 8 bucket with the most shore (or none on a dry map: my start).
func _shore() -> Vector2:
	var best := Vector2(start_tile())
	var most := 0
	for cy in range(1, s.N / 8 - 1):
		for cx in range(1, s.N / 8 - 1):
			var c: Array = w._cell(cx, cy)
			var n: int = mini(c[1].size(), 12) + mini(c[3].size(), 20)
			if n > most:
				most = n
				best = Vector2(cx * 8 + 4, cy * 8 + 4)
	return best


func _map(map: String) -> void:
	g.vision.reveal_all = true
	g.zoom_level = 1.5
	g._apply_zoom()
	var own: Array = W.MAPS[map].map(func(r): return r[0])
	var sum := s.checksum()
	seed(99)
	var want := randi()
	seed(99)
	var met := {}
	var stray := [0]
	var most := 0
	# (every tile with a building, a tree, a rock, an animal, fish on it)
	var taken := {}
	for e in s.ents.values():
		if e["k"] != "u":
			for dy in s.size_of(e):
				for dx in s.size_of(e):
					taken[(int(e["ty"]) + dy) * s.N + int(e["tx"]) + dx] = str(e["type"])
	var on := {}
	var note := func():
		for th in w.things:
			met[th.k] = true
			if not th.k in own:
				stray[0] += 1
			if th.k in [W.DUCK, W.HERON, W.FROG, W.LIZARD, W.MARMOT] and th.st < 8:
				var i := floori(th.p.y) * s.N + floori(th.p.x)
				if taken.has(i):
					on["%s on %s" % [NAMES[th.k], taken[i]]] = true
	var at := _shore()
	_look_at(at.x, at.y)
	most = maxi(most, _go(700, note))
	_look_at(start_tile().x, start_tile().y)
	most = maxi(most, _go(500, note))
	# the corners of the map, the view turned
	for p in [Vector2(0, 0), Vector2(s.N, 0), Vector2(s.N, s.N), Vector2(0, s.N)]:
		_look_at(p.x, p.y)
		most = maxi(most, _go(60, note))
	check(randi() == want, "%s: the shared random numbers are left alone" % map)
	for deg in [37, 90, 180, 301]:
		g.set_view_angle(deg_to_rad(deg))
		_look_at(at.x, at.y)
		most = maxi(most, _go(80, note))
		await get_tree().process_frame           # (and drawn; what else is drawn uses the shared random numbers)
	g.set_view_angle(0.0)
	print("%s: %s, at most %d" % [map, ", ".join(met.keys().map(func(k): return NAMES[k])), most])
	check(s.checksum() == sum, "%s: the game's checksum is the same" % map)
	check(on.is_empty(), "%s: nothing sits where a building or resource is (%s)" % [map, on.keys()])
	check(stray[0] == 0, "%s: only its own kinds" % map)
	check(met.size() >= own.size() - 1, "%s: nearly all its kinds came (%d of %d)" % [map, met.size(), own.size()])
	check(most > 4 and most <= W.LIMIT[3], "%s: at most %d things (%d)" % [map, W.LIMIT[3], most])
	# the cost, drawing included
	_look_at(at.x, at.y)
	_go(200)
	var us: Array[int] = []
	for i in 40:
		var was: int = g.perf_us.get("wildlife", 0)
		await get_tree().process_frame
		if int(g.perf_us.get("wildlife", 0)) > was:      # (at 60 frames a second every other one is left out)
			us.append(int(g.perf_us["wildlife"]) - was)
	us.sort()
	print("COST %s: %d things, %.3f ms a drawn frame (middle), %.3f (best tenth); every other frame at 60 a second" % [map, w.things.size(), us[us.size() / 2] / 1000.0, us[us.size() / 10] / 1000.0])
	check(us[us.size() / 10] < 1000, "%s: cheap (%.3f ms)" % [map, us[us.size() / 10] / 1000.0])


func _rules() -> void:
	await _new_game("lakes")
	g.zoom_level = 1.5
	g._apply_zoom()
	# in the fog: nothing is there, or shows, where I can't see
	g.vision.reveal_all = false
	var at := _shore()
	_look_at(at.x, at.y)
	g._view_last = Rect2i()
	g._waiting_jobs(0.3)
	_go(200)
	check(w.things.filter(func(th): return th.shown and th.al > 0.0).is_empty(), "nothing in unexplored land (%d)" % w.things.size())
	var scout := s.spawn_unit(me, "villager", int(at.x), int(at.y))
	step(g, 8)
	g._waiting_jobs(1.0)
	var bad := [0]
	var seen_n := [0]
	_go(500, func():
		for th in w.things:
			if th.al > 0.0 and th.shown and th.tile >= 0:
				seen_n[0] += 1
				if not g.vision.visible_tile(floori(th.p.x), floori(th.p.y)):
					bad[0] += 1)
	check(bad[0] == 0, "only where I see (%d of %d outside)" % [bad[0], seen_n[0]])
	s = real(g)
	s.kill(s.ents[scout.id])
	# settings, zoom
	g.vision.reveal_all = true
	_go(150)
	check(w.things.size() > 8, "plenty on High (%d)" % w.things.size())
	Settings.values["fx_quality"] = 1
	_go(10)
	check(_go(200) <= W.LIMIT[1] and not w.things.is_empty(), "few on Low (%d)" % w.things.size())
	Settings.values["fx_quality"] = 0
	_go(2)
	check(w.things.is_empty(), "none with Effects off")
	Settings.values["fx_quality"] = 3
	Settings.values["scenery"] = false
	check(_go(60) == 0, "none without scenery")
	Settings.values["scenery"] = true
	g.zoom_level = 0.5
	g._apply_zoom()
	check(_go(60) == 0, "none zoomed far out")
	g.zoom_level = 1.5
	g._apply_zoom()
	_look_at(at.x, at.y)
	_go(200)
	# (the game stands still here, so what is put into it would never reach multi-core's copy on screen)
	if g.back != null:
		g._set_multi_core(false)
		s = g.sim
	# a unit comes near a duck, a frog...: off they go
	for k in [W.DUCK, W.FROG]:
		var one = null
		for th in w.things:
			if th.k == k and th.st < 8 and th.al > 0.0 and th.lead == null:
				one = th
		check(one != null, "a %s to startle" % NAMES[k])
		if one == null:
			continue
		var foe := s.spawn_unit(me, "villager", int(one.p.x), int(one.p.y))
		s._build_grid()
		var from: Vector2 = one.p
		_go(40)
		check(not one in w.things or one.st == 9 or one.p.distance_to(from) > 1.0, "the %s is off when a unit comes" % NAMES[k])
		s.kill(foe)
		s._build_grid()
	# winter
	s.season_ticks = 50000
	s.season_shift = s.D["game"]["seasons"]["order"].find("winter")
	_go(200)
	check(w.things.filter(func(th): return th.k in W.NOT_IN_WINTER).is_empty(), "no insects or frogs in winter")
	check(not w.things.filter(func(th): return th.k == W.DUCK).is_empty(), "the ducks stay")
	# never under the pointer
	check(w.find_children("*", "Control", true, false).is_empty() and w.find_children("*", "CollisionObject2D", true, false).is_empty(), "nothing to click")
	var ids := [w.get_instance_id(), w._sky.get_instance_id()]
	main._back_to_menu()
	for i in 4:
		await get_tree().process_frame
	check(not is_instance_id_valid(ids[0]) and not is_instance_id_valid(ids[1]), "gone with the game, back at the menu")


## A match played a little, then watched from its recording: the same small life, the same end.
func _recording() -> void:
	await _new_game("lakes")
	g.paused = false
	run(120)
	g.paused = true
	var dir := OS.get_user_data_dir() + "/wildlife_qa"
	DirAccess.make_dir_recursive_absolute(dir)
	var end := s.checksum()
	var to: int = s.tick
	g.rec.set_end(to)
	g.rec.save(dir + "/r.bdreplay", true)
	var rep: Dictionary = preload("res://scripts/game/replay.gd").load_file(dir + "/r.bdreplay")
	check(not rep.is_empty(), "the recording loads")
	if rep.is_empty():
		return
	main._back_to_menu()
	await get_tree().process_frame
	main.start_replay(rep)
	await get_tree().process_frame
	g = main.game
	w = g._wildlife
	g.vision.reveal_all = true
	g.zoom_level = 1.5
	g._apply_zoom()
	var at := Vector2(g.sim.start_tiles[g.my_slot])
	_look_at(at.x, at.y)
	var guard := 0
	while g.sim.tick < to and guard < 1000:
		g._process(0.1)
		w._process(0.05)
		guard += 1
	check(g.sim.tick == to and g.sim.checksum() == end and g.replay_mismatch == -1, "watched to the same end (tick %d of %d)" % [g.sim.tick, to])
	_go(100)
	check(not w.things.is_empty(), "life in it too (%d)" % w.things.size())
