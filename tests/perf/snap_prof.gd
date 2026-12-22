extends Node
## Times the snapshot a multi-core game makes after every step, part by part, and checks the copy
## made from it is the same game (same checksum). LEVEL=small|medium|large|extreme.

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	Net.single_player("Prof")
	var lv := Benchmark.level_of(OS.get_environment("LEVEL") if OS.get_environment("LEVEL") != "" else "small")
	for i in int(lv.players) - 1:
		Net.add_ai()
	Net.set_setting("size", lv.size)
	Net.set_setting("pop_limit", "1000")
	Net.set_setting("seed", 20261209)
	Net.set_setting("bench", lv.id)
	Net.start_game()
	await get_tree().process_frame
	await get_tree().process_frame
	var g = main.game
	g.set_process(false)
	var s: Sim = g.sim
	for i in 30:
		s.step()
	var t0 := Time.get_ticks_usec()
	var f := s.make_front()
	print("snap_prof: %d things; making the copy %.1f ms; checksums %d / %d %s" % [s.ents.size(), (Time.get_ticks_usec() - t0) / 1000.0,
		s.checksum(), f.checksum(), "SAME" if s.checksum() == f.checksum() else "DIFFERENT"])
	# part by part
	var costs := []
	for n in s._snap_names:
		var v = s.get(n)
		if typeof(v) == TYPE_DICTIONARY or typeof(v) == TYPE_ARRAY:
			var t := Time.get_ticks_usec()
			var c = v.duplicate(true)
			costs.append([Time.get_ticks_usec() - t, n, v.size()])
	var te := Time.get_ticks_usec()
	var es := {}
	for id in s.ents:
		var e: Dictionary = s.ents[id]
		es[id] = e.duplicate(true) if e.k == "b" else e.duplicate()
	costs.append([Time.get_ticks_usec() - te, "ents", s.ents.size()])
	costs.sort_custom(func(a, b): return a[0] > b[0])
	for c in costs.slice(0, 12):
		print("  %-14s %7.2f ms  (%d entries)" % [c[1], c[0] / 1000.0, c[2]])
	var total := 0
	for i in 5:
		s.step()
		var t := Time.get_ticks_usec()
		var snap := s.snapshot()
		total += Time.get_ticks_usec() - t
		if i == 4:
			var same := 0
			for id in snap.ents:
				if f.ents.has(id) and is_same(f.ents[id], snap.ents[id]):
					same += 1
			print("snap_prof: %d of %d things unchanged since the step before (not copied again)" % [same, snap.ents.size()])
		t = Time.get_ticks_usec()
		var old := f.adopt(snap)
		var t_adopt := Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		old.clear()
		if i == 4:
			print("snap_prof: taking over alone %.2f ms; dropping the old copy (done on the second core in the game) %.1f ms" % [t_adopt / 1000.0, (Time.get_ticks_usec() - t) / 1000.0])
		if i == 4:
			print("snap_prof: a snapshot %.1f ms, taking it over %.2f ms; after 5 more steps checksums %s" % [total / 5000.0,
				(Time.get_ticks_usec() - t) / 1000.0, "SAME" if s.checksum() == f.checksum() else "DIFFERENT"])
	# the snapshot without and with tables filled in again (Sim.snapshot's `reuse`), over the same
	# stretch of game: the steps take turns, one without, one with (each copy taken over by the copy
	# for drawing, as in the game, so nothing but the last copy is held)
	var both := [[0, 0, 0], [0, 0, 0]]     # [usec, copies, longest] without, with
	var steps_n := int(OS.get_environment("STEPS")) if OS.get_environment("STEPS") != "" else 40
	for i in steps_n:
		s.step()
		var r := i % 2
		var t := Time.get_ticks_usec()
		var snap := s.snapshot(0, r == 1)
		var us := Time.get_ticks_usec() - t
		both[r][0] += us
		both[r][1] += 1
		both[r][2] = maxi(both[r][2], us)
		f.adopt(snap).clear()
	print("snap_prof: a snapshot over the same %d steps, taking turns: new tables %.2f ms (longest %.2f), tables filled in again %.2f ms (longest %.2f); checksums %s" % [steps_n,
		both[0][0] / 1000.0 / maxi(1, both[0][1]), both[0][2] / 1000.0, both[1][0] / 1000.0 / maxi(1, both[1][1]), both[1][2] / 1000.0,
		"SAME" if s.checksum() == f.checksum() else "DIFFERENT"])
	# the GDScript's copy (tables filled in again) and the native one, taking turns over the same game, each with
	# a copy for drawing of its own kind
	if s._n_core != null and s._n_core.has_method("copy_begin"):
		var su := [[0, 1 << 60, 0], [0, 1 << 60, 0], [0, 1 << 60, 0]]
		for round in 4 * 3:              # (the three ways take turns, a few steps each)
			var r := round % 3
			s._nat_copy = r > 0
			for w in ["_last_es", "_prev_es", "_spare", "_last_vars"]:
				s.set(w, {})
			for i in 3 + maxi(1, steps_n / 4):
				s.step()
				var t := Time.get_ticks_usec()
				var snap := s.snapshot(1 if r == 2 else 0, true)
				var us := Time.get_ticks_usec() - t
				f.adopt(snap)
				if i >= 3:               # (the first ones fill the tables)
					su[r][0] += us
					su[r][1] = mini(su[r][1], us)
					su[r][2] += 1
		print("snap_prof: a snapshot, taking turns: GDScript %.2f ms (best %.2f), native %.2f ms (best %.2f), native with a helping core %.2f ms (best %.2f)" % [
			su[0][0] / 1000.0 / su[0][2], su[0][1] / 1000.0, su[1][0] / 1000.0 / su[1][2], su[1][1] / 1000.0, su[2][0] / 1000.0 / su[2][2], su[2][1] / 1000.0])
		s._nat_copy = true
		# where the native one's time goes (the best of each over the same number of steps)
		s._last_es = {}
		s._prev_es = {}
		s._last_vars = {}
		var bestp := {}
		var note := func(what: String, from: int): bestp[what] = mini(bestp.get(what, 1 << 60), Time.get_ticks_usec() - from)
		for i in steps_n:
			s.step()
			var t := Time.get_ticks_usec()
			for n in s._snap_names:
				var v = s.get(n)
				var ty := typeof(v)
				if ty == TYPE_DICTIONARY or ty == TYPE_ARRAY:
					if n in Sim.SNAP_SHARED:
						var t2 := Time.get_ticks_usec()
						s._last_vars[n] = s._n_core.shared_copy(v, s._last_vars.get(n))
						note.call("  " + n, t2)
					else:
						v.duplicate(true)
			note.call("the other variables", t)
			t = Time.get_ticks_usec()
			var made = s._n_core.copy_begin(s.ents, s._last_es, s._prev_es, 1)
			note.call("lining up", t)
			t = Time.get_ticks_usec()
			s._n_core.copy_part(0, 1)
			note.call("units, buildings, resources", t)
			t = Time.get_ticks_usec()
			s._n_core.copy_end(s.active)
			note.call("who moved, whose is what", t)
			s._prev_es = s._last_es
			s._last_es = made
		for i in 5:
			var t := Time.get_ticks_usec()
			var a: int = s._n_core.checksum(s)
			note.call("checksum", t)
			t = Time.get_ticks_usec()
			var b: int = s._n_core.checksum_by_name(s)
			note.call("checksum, looked up by name", t)
			if a != b:
				print("FAIL: snap_prof: checksums differ")
		for w in bestp:
			print("snap_prof: native, best: %-30s %.2f ms" % [w, bestp[w] / 1000.0])
		s._last_es = {}
		s._prev_es = {}
		s._last_vars = {}
	for h in [0, 1, 3, 5]:
		var best := 1 << 60
		for i in 3:
			var t := Time.get_ticks_usec()
			var snap := s.snapshot(h)
			best = mini(best, Time.get_ticks_usec() - t)
			var keep: Dictionary = snap.ents
			if i == 2:
				print("snap_prof: a snapshot with %d helping cores: %.1f ms (%d things)" % [h, best / 1000.0, keep.size()])
	# which fields of a unit or resource hold lists (shared with the copy: must never be changed in place)
	var held := {}
	for id in s.ents:
		var e: Dictionary = s.ents[id]
		if e.k == "b":
			continue
		for k in e:
			if typeof(e[k]) == TYPE_DICTIONARY or typeof(e[k]) == TYPE_ARRAY:
				held["%s.%s" % [e.k, k]] = int(held.get("%s.%s" % [e.k, k], 0)) + 1
	print("snap_prof: lists held by units and resources: ", held)
	var strs := {}
	for id in s.ents:
		var e: Dictionary = s.ents[id]
		for k in e:
			if typeof(e[k]) == TYPE_STRING or typeof(e[k]) == TYPE_STRING_NAME:
				strs["%s.%s" % [e.k, k]] = int(strs.get("%s.%s" % [e.k, k], 0)) + 1
	print("snap_prof: text held: ", strs)
	var u: Dictionary = {}
	for id in s.active:
		if s.ents[id].k == "u":
			u = s.ents[id]
			break
	print("snap_prof: a unit has %d fields: %s" % [u.size(), u.keys()])
	get_tree().quit()
