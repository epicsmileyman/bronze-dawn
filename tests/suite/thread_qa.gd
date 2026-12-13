extends Node
## Multi-core: the same game played twice, once stepped on this core and once on a second core with
## a copy for drawing, must be the same game (same checksum every 50 steps), and the copy on screen
## must be that game exactly. Also: turning it on and off mid-game, and reaching into the real game
## (authority()) while it runs. TICKS=260 by default.
## And at a low frame rate (4 frames a second) and at game speed 2x, where more than one step is due
## in a frame: as many steps in the same time as on one core, the same game, and turning it off there
## takes effect within a few frames.
var fails := 0


func check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		fails += 1


func _play(main: Node, multi: bool, ticks: int, flip_at := -1) -> Dictionary:
	Settings.values["multi_core"] = multi
	Net.single_player("Thread")
	for i in 3:
		Net.add_ai()
	Net.set_setting("size", "medium")
	Net.set_setting("pop_limit", "1000")
	Net.set_setting("seed", 4242)
	Net.set_setting("bench", "small")
	Net.start_game()
	await get_tree().process_frame
	await get_tree().process_frame
	var g = main.game
	g.rec = null
	# an order arriving over the network at a fixed step (not sent from here: when a sent order lands
	# depends on the frame it was sent in, and the two games must get exactly the same orders)
	var other: Dictionary = g.sim.players[(g.my_slot + 1) % g.sim.players.size()]
	var movers: Array = g.sim.active.filter(func(id): return g.sim.ents[id].k == "u" and g.sim.ents[id].owner == other.slot).slice(0, 20)
	var mid := Vector2(g.sim.N / 2.0, g.sim.N / 2.0)
	var far0 := {}
	for id in movers:
		far0[id] = (Vector2(g.sim.ents[id].x, g.sim.ents[id].y) / Sim.M).distance_to(mid)
	g.buffer[40] = {other.peer: [{"t": "move", "ids": movers, "x": g.sim.N / 2, "y": g.sim.N / 2}]}
	var copy_ok := true
	var seen_multi := false
	var reached := false
	var t0 := Time.get_ticks_msec()
	var last := -1
	while g.sim.tick < ticks and Time.get_ticks_msec() - t0 < 240000:
		g.acc = maxf(g.acc, 0.11)          # (as fast as the steps come, not ten a second)
		await get_tree().process_frame
		if g.back != null:
			if not seen_multi:
				g.authority().snap_split_min = 0      # (the copy shared out between cores, small as this game is)
				g.authority()._snap_check = 1         # (and every copy compared, field by field, with the game it was made of)
			seen_multi = true
			g._helpers = 2
		if g.sim.tick != last:
			last = g.sim.tick
			if flip_at > 0 and last >= flip_at:
				flip_at = -1
				Settings.values["multi_core"] = not Settings.values["multi_core"]
			if last % 50 == 0 and g.my_sums.has(last):
				# the copy on screen is that game exactly
				if g.sim.checksum() != int(g.my_sums[last]):
					copy_ok = false
			if last >= 120 and not reached:
				# reaching into the real game while it runs: safe, and it is ahead of or level with the copy
				var real: Sim = g.authority()
				reached = real.tick >= g.sim.tick and real.ents.size() > 0
	var moved := 0
	for id in movers:
		if g.sim.ents.has(id) and (Vector2(g.sim.ents[id].x, g.sim.ents[id].y) / Sim.M).distance_to(mid) < far0[id] - 5.0:
			moved += 1
	var real_end: Sim = g.authority()
	var out := {"checked": real_end.snap_checked, "diffs": real_end.snap_diffs, "moved": moved, "sums": g.my_sums.duplicate(), "tick": g.sim.tick, "copy_ok": copy_ok, "multi": seen_multi, "reached": reached,
		"desync": g.desync, "steps": g.thread_us[4]}
	main._back_to_menu()
	await get_tree().process_frame
	await get_tree().process_frame
	return out


## A game played in real time for `secs` seconds with every frame held to at least `frame_ms`, at game
## speed `speed`; then on to step `upto` (for the checksums). `off_after`: multi-core is turned off once
## the `secs` are over, and the frames until the game is back on one core are counted.
func _pace(main: Node, multi: bool, frame_ms: int, speed: float, secs: float, upto: int, off_after := false) -> Dictionary:
	Settings.values["multi_core"] = multi
	Settings.values["game_speed"] = speed
	Net.single_player("Thread")
	for i in 3:
		Net.add_ai()
	Net.set_setting("size", "medium")
	Net.set_setting("pop_limit", "1000")
	Net.set_setting("seed", 4242)
	Net.set_setting("bench", "small")
	Net.start_game()
	await get_tree().process_frame
	await get_tree().process_frame
	var g = main.game
	g.rec = null
	var other: Dictionary = g.sim.players[(g.my_slot + 1) % g.sim.players.size()]
	var movers: Array = g.sim.active.filter(func(id): return g.sim.ents[id].k == "u" and g.sim.ents[id].owner == other.slot).slice(0, 20)
	g.buffer[30] = {other.peer: [{"t": "move", "ids": movers, "x": g.sim.N / 2, "y": g.sim.N / 2}]}
	var tick0: int = g.sim.tick
	var t0 := Time.get_ticks_msec()
	var frames := 0
	var seen_multi := false
	var most := 0              # the most steps that came in in one frame
	var last: int = g.sim.tick
	var in_order := true
	while Time.get_ticks_msec() - t0 < secs * 1000.0:
		var f0 := Time.get_ticks_msec()
		await get_tree().process_frame
		frames += 1
		seen_multi = seen_multi or g.back != null
		most = maxi(most, g.sim.tick - last)
		in_order = in_order and g.sim.tick >= last
		last = g.sim.tick
		var left := frame_ms - (Time.get_ticks_msec() - f0)
		if left > 0:
			OS.delay_msec(left)
	var steps: int = g.sim.tick - tick0
	var off_frames := -1
	if off_after:
		Settings.values["multi_core"] = false
		off_frames = 0
		while g.back != null and off_frames < 300:
			var f0 := Time.get_ticks_msec()
			await get_tree().process_frame
			off_frames += 1
			in_order = in_order and g.sim.tick >= last
			last = g.sim.tick
			var left := frame_ms - (Time.get_ticks_msec() - f0)
			if left > 0:
				OS.delay_msec(left)
	var t1 := Time.get_ticks_msec()
	while g.sim.tick < upto and Time.get_ticks_msec() - t1 < 120000:
		g.acc = maxf(g.acc, 0.21)
		await get_tree().process_frame
		in_order = in_order and g.sim.tick >= last
		last = g.sim.tick
	var out := {"steps": steps, "frames": frames, "sums": g.my_sums.duplicate(), "tick": g.sim.tick, "multi": seen_multi, "most": most,
		"off_frames": off_frames, "back": g.back != null, "on_thread": g.thread_us[4], "in_order": in_order, "left": g.buffer.has(30)}
	main._back_to_menu()
	await get_tree().process_frame
	await get_tree().process_frame
	return out


## One core and two, paced the same way: as many steps in the time, and the same game.
func _pace_pair(main: Node, what: String, frame_ms: int, speed: float, secs: float, upto: int) -> void:
	var one: Dictionary = await _pace(main, false, frame_ms, speed, secs, upto)
	var two: Dictionary = await _pace(main, true, frame_ms, speed, secs, upto, true)
	print("  (%s: one core %d steps in %d frames, most in a frame %d; two cores %d steps in %d frames, most in a frame %d)" % [
		what, one.steps, one.frames, one.most, two.steps, two.frames, two.most])
	check(not one.multi and two.multi and two.on_thread >= two.steps, "%s: played on the second core (%d steps there)" % [what, two.on_thread])
	# (counted per frame: on a slow or busy machine the frames themselves come slower than paced, one
	# core's more so, as it makes the steps in them; at most STEPS_A_FRAME a frame either way. So two
	# cores make at least as many steps a frame as one, less a little, and never more than the clock
	# made due in the time)
	var due := secs * Sim.TPS * speed
	var r1 := float(one.steps) / maxi(1, one.frames)
	var r2 := float(two.steps) / maxi(1, two.frames)
	check(one.steps > secs * 2 and r2 >= r1 * 0.8 and two.steps <= due * 1.1 + 2 and one.steps <= due * 1.1 + 2,
		"%s: as many steps a frame on two cores as on one (%.2f and %.2f; %d and %d steps of the %d due)" % [what, r2, r1, two.steps, one.steps, int(due)])
	check(two.most >= 2, "%s: more than one step between two frames on the second core (most: %d)" % [what, two.most])
	check(two.off_frames >= 0 and two.off_frames <= 3 and not two.back, "%s: turned off, back on one core within a few frames (%d)" % [what, two.off_frames])
	check(one.tick >= upto and two.tick >= upto and one.sums.size() >= upto / 50 and one.sums == two.sums and two.in_order and not two.left,
		"%s: the same game either way, also after turning it off (%d checksums)" % [what, two.sums.size()])
	if one.sums != two.sums:
		print("    one core:  ", one.sums)
		print("    two cores: ", two.sums)


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	var was = Settings.values.get("multi_core", false)
	var ticks := int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 260
	var a: Dictionary = await _play(main, false, ticks)
	check(a.tick >= ticks and not a.multi and a.sums.size() >= ticks / 50, "one core: played %d steps, %d checksums" % [a.tick, a.sums.size()])
	var b: Dictionary = await _play(main, true, ticks)
	check(a.moved > 5 and b.moved == a.moved, "the order given at step 40 was carried out either way (%d and %d of 20 units on their way)" % [a.moved, b.moved])
	check(b.tick >= ticks and b.multi and b.steps > ticks / 2, "two cores: played %d steps, %d of them on the second core" % [b.tick, b.steps])
	check(a.sums == b.sums, "the same game either way (%d checksums)" % b.sums.size())
	if a.sums != b.sums:
		print("    one core:  ", a.sums)
		print("    two cores: ", b.sums)
	check(b.copy_ok, "the copy on screen is the real game exactly, every time it was checked")
	check(b.checked > ticks / 4 and b.diffs == 0, "each copy for drawing equal, field by field, to the game it was made of (%d compared, %d differences)" % [b.checked, b.diffs])
	check(b.reached, "the real game can be reached while it runs")
	var c: Dictionary = await _play(main, false, ticks, 70)
	check(c.multi and c.sums == a.sums, "turned on at step 70: still the same game (on the second core: %s, %d steps there)" % [c.multi, c.steps])
	if c.sums != a.sums:
		print("    one core:  ", a.sums)
		print("    turned on: ", c.sums)
	var d: Dictionary = await _play(main, true, ticks, 130)
	check(d.sums == a.sums and d.copy_ok, "turned off at step 130: still the same game")
	check(c.checked > 20 and c.diffs == 0 and d.diffs == 0, "the copies equal to the game also when turned on or off mid-game (%d and %d compared, %d and %d differences)" % [c.checked, d.checked, c.diffs, d.diffs])
	var speed_was = Settings.values.get("game_speed", 1.0)
	await _pace_pair(main, "4 frames a second", 250, 1.0, 5.0, 110)
	await _pace_pair(main, "game speed 2x at 10 frames a second", 100, 2.0, 5.0, 160)
	Settings.values["game_speed"] = speed_was
	Settings.values["multi_core"] = was
	print("thread_qa: %s" % ("all passed" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails > 0 else 0)
