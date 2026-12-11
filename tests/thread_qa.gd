extends Node
## Multi-core: the same game played twice, once stepped on this core and once on a second core with
## a copy for drawing, must be the same game (same checksum every 50 steps), and the copy on screen
## must be that game exactly. Also: turning it on and off mid-game, and reaching into the real game
## (authority()) while it runs. TICKS=260 by default.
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
	var out := {"moved": moved, "sums": g.my_sums.duplicate(), "tick": g.sim.tick, "copy_ok": copy_ok, "multi": seen_multi, "reached": reached,
		"desync": g.desync, "steps": g.thread_us[4]}
	main._back_to_menu()
	await get_tree().process_frame
	await get_tree().process_frame
	return out


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	var was = Settings.values.get("multi_core", false)
	var ticks := int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 260
	var a: Dictionary = await _play(main, false, ticks)
	check(a.tick >= ticks and not a.multi and a.sums.size() >= ticks / 50, "one core: played %d steps, %d checksums" % [a.tick, a.sums.size()])
	Sim.mc_own = int(OS.get_environment("MC_OWN")) if OS.get_environment("MC_OWN") != "" else 7
	var b: Dictionary = await _play(main, true, ticks)
	check(a.moved > 5 and b.moved == a.moved, "the order given at step 40 was carried out either way (%d and %d of 20 units on their way)" % [a.moved, b.moved])
	check(b.tick >= ticks and b.multi and b.steps > ticks / 2, "two cores: played %d steps, %d of them on the second core" % [b.tick, b.steps])
	check(a.sums == b.sums, "the same game either way (%d checksums)" % b.sums.size())
	if a.sums != b.sums:
		print("    one core:  ", a.sums)
		print("    two cores: ", b.sums)
	check(b.copy_ok, "the copy on screen is the real game exactly, every time it was checked")
	check(b.reached, "the real game can be reached while it runs")
	var c: Dictionary = await _play(main, false, ticks, 70)
	check(c.multi and c.sums == a.sums, "turned on at step 70: still the same game (on the second core: %s, %d steps there)" % [c.multi, c.steps])
	if c.sums != a.sums:
		print("    one core:  ", a.sums)
		print("    turned on: ", c.sums)
	var d: Dictionary = await _play(main, true, ticks, 130)
	check(d.sums == a.sums and d.copy_ok, "turned off at step 130: still the same game")
	Settings.values["multi_core"] = was
	print("thread_qa: %s" % ("all passed" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails > 0 else 0)
