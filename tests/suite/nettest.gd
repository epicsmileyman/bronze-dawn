extends Node
## Real network test with two processes on one machine:
##   ROLE=host   godot --headless --path . res://tests/suite/nettest.tscn
##   ROLE=client godot --headless --path . res://tests/suite/nettest.tscn
## BREAK=1 on both: the client secretly hurts one unit at tick 500 (a deliberate desync) and both must
## save a desync report whose diff names that unit.
## FEATURES=1 on both (with BD_TEST_START_BUILDINGS=barracks,kiln): each side uses the 1.4 features
## (a row of houses, a wall job, auto-train, stances, the kiln's worker, demolishing); same checksums.
## MARKET=1 on both (with BD_TEST_START_BUILDINGS=market): both humans keep the market window open and
## send each other wood again and again (MP-1); both must end with the same materials and no desync.
## Multi-core (the real game stepped on its own thread): BD_SET=multi_core=true on one side or both.
## NET_FPS=5 on one side (tools/check.sh): that side draws only 5 frames a second (it has to make two steps
## in every frame to keep up, the other side waits for its orders; under 7.5 frames a second Godot itself
## hands the game less time than went by, 0.133 s a frame at most, so the game's clock then goes by the
## system's: game_net.gd _clock_delta); END_TICK=n: play to tick n; every 10 s of the
## system's clock each side prints the tick it has reached ("wall <time> tick <n>"), to compare.

func _ready() -> void:
	var role := OS.get_environment("ROLE")
	for ip in ["1.2.3.4", "255.255.255.255", "127.0.0.1", "73.15.200.9"]:
		var c := Net.encode_code(ip, 7777)
		var d := Net.decode_code(c.to_lower())
		assert(d.ip == ip and d.port == 7777)
	print(role, ": code roundtrip ok, 127.0.0.1 -> ", Net.encode_code("127.0.0.1", 7777))
	print(role, ": typo rejected: ", Net.decode_code("K7QM-3XPA-9TRE").is_empty())
	# with a fake slow link (NET_LAG_MS / NET_JITTER_MS on one side) play in real time, as people would
	var laggy := OS.get_environment("NET_TEST_REAL") != ""
	Engine.time_scale = 1.0 if laggy else 8.0
	var end_tick := 900 if laggy else (2100 if OS.get_environment("FEATURES") == "1" else 1000)   # (the Slaver needs time to get there)
	if OS.get_environment("END_TICK") != "":
		end_tick = int(OS.get_environment("END_TICK"))
	if OS.get_environment("NET_FPS") != "":
		Engine.max_fps = int(OS.get_environment("NET_FPS"))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	if role == "host":
		Net.host("Host")
		var t := 0
		while Net.players.size() < 2 and t < 600:
			await get_tree().process_frame
			t += 1
		print("host: lobby players ", Net.players.size(), " lan code ", Net.lan_code, " upnp: ", Net.upnp_state)
		Net.set_civ("egyptians")
		Net.add_ai()
		if OS.get_environment("FEATURES") == "1":
			Net.set_setting("slavery", "on")      # (the hidden rule: a host Slaver goes after a client villager)
		await get_tree().create_timer(1.0).timeout
		Net.start_game()
	else:
		await get_tree().create_timer(1.0).timeout
		Net.join(Net.encode_code("127.0.0.1", 7777), "Client")
		var t := 0
		while not Net.in_game and t < 2000:
			await get_tree().process_frame
			t += 1
		print("client: in game ", Net.in_game, " players ", Net.players.size())
	var g = null
	var t2 := 0
	while g == null and t2 < 200:
		await get_tree().process_frame
		g = main.game
		t2 += 1
	if g == null:
		print(role, ": NO GAME")
		get_tree().quit()
		return
	var sent := false
	var sends := 0
	var next_send := 0
	var at_1000 := []
	var done_steps := {}
	var broke := 0
	var flashes := 0
	var shown := false
	var raw_flicks := 0
	var raw := false
	var stall := 0.0
	var max_delay := 0
	var most_slaves := 0
	var last := Time.get_ticks_msec()
	var wall_mark := int(Time.get_unix_time_from_system()) / 10
	var frames := 0
	var two_step := 0
	var tick_was: int = g.sim.tick
	var t_start := Time.get_ticks_msec()
	print(role, ": multi_core ", Settings.get_v("multi_core"), " max fps ", Engine.max_fps)
	while g.sim.tick < end_tick:
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		frames += 1
		if g.sim.tick - tick_was >= 2:
			two_step += 1          # (two steps shown at once: made in one frame, or by the second core together)
		tick_was = g.sim.tick
		var mark := int(Time.get_unix_time_from_system()) / 10
		if mark != wall_mark:
			wall_mark = mark
			print(role, ": wall ", mark * 10, " tick ", g.sim.tick)
		if g.waiting and g.sim.tick > 3:
			stall += (now - last) / 1000.0
		last = now
		if g.waiting != raw:
			raw = g.waiting
			if raw:
				raw_flicks += 1
				if OS.get_environment("NET_DEBUG") != "" and raw_flicks % 20 == 1:
					var t: int = g.sim.tick + 1
					var miss := []
					for p in g.expected:
						if not g.buffer.has(t) or not g.buffer[t].has(p):
							miss.append(p)
					var ahead := {}
					for p in g.expected:
						var mx := 0
						for k in g.buffer:
							if g.buffer[k].has(p):
								mx = maxi(mx, k)
						ahead[p] = mx - g.sim.tick
					print(role, " stall at tick ", t, " missing ", miss, " commands in hand (ticks ahead) ", ahead, " my delay ", g.delay, " pings ", Net.pings)
		if g.show_waiting != shown:
			shown = g.show_waiting
			if shown:
				flashes += 1
		max_delay = maxi(max_delay, g.delay)
		if OS.get_environment("BREAK") == "1" and role == "client" and broke == 0 and g.sim.tick >= 520:
			for id in g.sim.active:
				if g.sim.ents[id].k == "u":
					broke = id
					g.authority().ents[id].hp -= 1     # (the real game: with multi-core g.sim is only the copy for drawing)
					print("client: broke #", id)
					break
		if OS.get_environment("FEATURES") == "1":
			_features(g, role, done_steps)
			if g.sim.tick % 20 == 0:
				most_slaves = maxi(most_slaves, g.sim.active.filter(func(id): return g.sim.ents[id].get("slave", false)).size())
		if OS.get_environment("MARKET") == "1" and at_1000.is_empty() and g.sim.tick >= 1000:
			for p in g.sim.players:
				at_1000.append("%s:%s" % [p.slot, p.res])
		if OS.get_environment("MARKET") == "1" and g.sim.tick > 40 and g.sim.tick >= next_send and sends < 12:
			# the market window, open and showing prices (what used to desync), then a send to the other human
			if role == "client":         # (only one side looks at prices, as in a real game)
				if not g.hud.market.visible:
					g.hud.market.open()
				g.hud.market._refresh()
			var other := -1
			for p in g.sim.players:
				if p.slot != g.my_slot and int(p.peer) > 0 and p.alive:
					other = p.slot
			if other >= 0:
				g.send({"t": "send", "to": other, "r": "wood" if role == "host" else "food", "n": 50 + sends})
			sends += 1
			next_send = g.sim.tick + 25
		if not sent and g.sim.tick > 20:
			sent = true
			# each human sends their villagers to the nearest bush
			var vs := []
			for id in g.sim.order:
				var e: Dictionary = g.sim.ents[id]
				if e.k == "u" and e.owner == g.my_slot:
					vs.append(id)
			var best := {}
			var bd := 1 << 60
			for id in g.sim.order:
				var e: Dictionary = g.sim.ents[id]
				if e.k == "r" and e.rtype == "food":
					var c: Vector2i = g.sim.center_milli(e)
					var d: int = (c.x - g.sim.ents[vs[0]].x) ** 2 + (c.y - g.sim.ents[vs[0]].y) ** 2
					if d < bd:
						bd = d
						best = e
			g.send({"t": "gather", "ids": vs, "tgt": best.id})
	var secs := (Time.get_ticks_msec() - t_start) / 1000.0
	print(role, ": multi_core in use ", g.back != null, ", %d frames in %.1f s (%.1f a second), %.1f steps a second, two steps at once %d times" % [frames, secs, frames / maxf(secs, 0.001), g.sim.tick / maxf(secs, 0.001), two_step])
	# the host waits (in real seconds) so the other side can finish before it leaves
	await get_tree().create_timer(6.0 if role == "host" else 2.0, true, false, true).timeout
	if OS.get_environment("BREAK") == "1":
		var diff := ""
		if g.desync_dir != "":
			for fn in DirAccess.get_files_at(g.desync_dir):
				if fn.begins_with("diff_"):
					diff = FileAccess.get_file_as_string(g.desync_dir.path_join(fn))
		print(role, ": desync report ", g.desync_dir, " has replay ", FileAccess.file_exists(g.desync_dir.path_join("replay.bdreplay")), " hashes ", FileAccess.file_exists(g.desync_dir.path_join("hashes.var")))
		print(role, ": DIFF ", diff.replace("\n", " | ").left(300))
	if OS.get_environment("MARKET") == "1":
		print(role, ": MARKET sends %d, materials at tick 1000: %s" % [sends, " ".join(at_1000)])
	print(role, ": tick ", g.sim.tick, " my food ", g.sim.players[g.my_slot].res.food, " checksum@1000 ", g.my_sums.get(1000), " desync ", g.desync, " checksum@2000 ", g.my_sums.get(2000), " slaves ", most_slaves, " worn ", g.sim.wear.size(), " roads ", g.sim.roads.size(), " paths ", g.sim.players[g.my_slot].techs.has("beaten_paths"))
	print(role, ": checksum@500 ", g.my_sums.get(500), " checksum@900 ", g.my_sums.get(900), "  waited %.1f s in all, %d stalls (old banner flashes), new banner shown %d times, command delay now %d ticks (max %d)" % [stall, raw_flicks, flashes, g.delay, max_delay])
	get_tree().quit()


## FEATURES=1: each human uses the new features once, at set ticks (commands go through the network
## like any other, so both games must stay the same).
func _features(g, role: String, done: Dictionary) -> void:
	var sim = g.sim
	var me: int = g.my_slot
	var vs := []
	var bld := {}
	for id in sim.order:
		var e: Dictionary = sim.ents[id]
		if e.owner != me:
			continue
		if e.k == "u" and e.type == "villager":
			vs.append(id)
		elif e.k == "b":
			bld[e.type] = e
	if vs.size() < 2:
		return
	var st: Vector2i = sim.start_tiles[me]
	var step := func(name: String, at: int) -> bool:
		if done.has(name) or sim.tick < at:
			return false
		done[name] = true
		print(role, ": feature ", name, " at tick ", sim.tick)
		return true
	if step.call("houses", 60):
		var spots := []
		for i in 3:
			spots.append([st.x - 6 + i * 3, st.y + 7])
		g.send({"t": "build_many", "ids": [vs[0]], "b": "house", "spots": spots})
	if step.call("wall", 90):
		var pts := []
		for x in range(st.x - 6, st.x + 2):
			pts.append([x, st.y - 8])
		g.send({"t": "wall", "ids": [vs[1]], "b": "palisade", "pts": pts})
	if step.call("auto", 110) and bld.has("barracks"):
		g.send({"t": "auto_train", "b": bld.barracks.id, "u": str(sim.bdef(bld.barracks).trains[0])})
	if step.call("auto_vc", 120) and bld.has("town_center"):
		g.send({"t": "auto_train", "b": bld.town_center.id, "u": "villager"})
	if step.call("kiln", 130) and bld.has("kiln") and vs.size() > 2:
		g.send({"t": "work", "ids": [vs[2]], "tgt": bld.kiln.id})
	if step.call("paths", 50):
		g.send({"t": "research", "tech": "beaten_paths"})
	for k in 6:
		if step.call("tread%d" % k, 140 + k * 60) and vs.size() > 3:
			var tread: Array = vs.slice(3)
			g.send({"t": "move", "ids": tread, "x": st.x + (5 if k % 2 == 0 else -5), "y": st.y + 4})
	if role == "host" and step.call("slaver", 70) and bld.has("barracks"):
		g.send({"t": "train", "b": bld.barracks.id, "u": "slaver"})
	if role == "host" and not done.has("hunt") and sim.tick >= 240:
		var sl := -1
		for id in sim.active:
			var e: Dictionary = sim.ents[id]
			if e.owner == me and e.k == "u" and e.type == "slaver":
				sl = id
		var prey := {}
		var bd := 1 << 60
		for id in sim.active:
			var e: Dictionary = sim.ents[id]
			if sl >= 0 and e.k == "u" and e.type == "villager" and e.owner != me and e.owner >= 0 and sim.is_enemy(me, e.owner):
				var d: int = sim.dist_to(sim.ents[sl], e)
				if d < bd:
					bd = d
					prey = e
		if sl >= 0 and not prey.is_empty() and step.call("hunt", 0):
			g.send({"t": "attack", "ids": [sl], "tgt": prey.id})
			print("host: slaver #", sl, " sent after villager #", prey.id, ", ", bd / Sim.M, " tiles away")
	if step.call("stance", 300):
		var mil := []
		for id in sim.active:
			var e: Dictionary = sim.ents[id]
			if e.owner == me and e.k == "u" and sim.is_military(e) and e.type != "slaver":
				mil.append(id)
		g.send({"t": "stance", "ids": mil, "s": "guard" if role == "host" else "aggressive"})
	if step.call("demolish", 400):
		for id in sim.order:
			var e: Dictionary = sim.ents[id]
			if e.owner == me and e.k == "b" and e.type == "house":
				g.send({"t": "delete", "ids": [id]})
				break
