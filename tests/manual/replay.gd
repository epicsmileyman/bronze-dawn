extends Node
## Play back a recorded match (a bug report from Matt) and look at it.
##   REPLAY=<file.bdreplay or bug report folder>  (default: newest in user://replays)
##   TICK=<n>        stop at this tick (default: end of recording; 600 ticks = 1 minute)
##   SHOT=<png>      save a screenshot there at the end
##   CAM=<x,y>       camera on this tile (default: the recording player's camera from info.txt, else start)
##   SLOT=<n>        view as this player slot (default: whoever recorded it)
##   REVEAL=1        no fog of war
##   CHECKS=1        run the rule checks (scripts/sim/sim_checks.gd) every tick: first tick each one breaks
##   ENT=<id,id>     print these entities in full (and select them: DEBUG=1 shows the first one's data)
##   DEBUG=1         screenshot with the F10 debug view (ids + states over everything)
## Prints: version/mod warnings, whether playback stayed identical to the recording, a per-player summary.
func _ready() -> void:
	OS.set_environment("BD_TEST", "1")
	var path := OS.get_environment("REPLAY")
	var info := ""
	if path == "":
		path = Replay.newest()
	if DirAccess.dir_exists_absolute(path):
		info = FileAccess.get_file_as_string(path.path_join("info.txt"))
		path = path.path_join("replay.bdreplay")
	var rep := Replay.load_file(path)
	if rep.is_empty():
		print("REPLAY: could not load ", path)
		get_tree().quit(1)
		return
	print("REPLAY: %s  recorded %s  version %s  ticks %d (%d:%02d)" % [path, rep.get("started", "?"), rep.game_version,
		int(rep.end_tick), int(rep.end_tick) / 600, (int(rep.end_tick) / 10) % 60])
	if rep.game_version != Net.VERSION:
		print("REPLAY WARNING: recorded with version %s, this is %s" % [rep.game_version, Net.VERSION])
	if rep.mod_hash != Mods.content_hash:
		print("REPLAY WARNING: different mods/data (recorded %s, here %s) - playback may drift" % [rep.mod_hash, Mods.content_hash])
	for p in rep.plist:
		print("  player ", p)
	if info != "":
		print("--- info.txt ---\n", info, "----------------")

	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	main.start_replay(rep)
	await get_tree().process_frame
	var g = main.game
	if OS.get_environment("SLOT") != "":
		g.my_slot = int(OS.get_environment("SLOT"))
		g.vision = Vision.new(g.sim, g.my_slot, g.grass_tint)
	var to := int(rep.end_tick)
	if OS.get_environment("TICK") != "":
		to = int(OS.get_environment("TICK"))
	if OS.get_environment("CHECKS") == "1":
		var r := Replay.simulate(rep, to, true)
		print("REPLAY CHECKS: %d rules broken" % r.broken.size())
		for b in r.broken:
			print("  RULE BROKEN ", b)
	var t0 := Time.get_ticks_msec()
	g.fast_forward(to)
	print("REPLAY: ran to tick %d in %.1f s" % [g.sim.tick, (Time.get_ticks_msec() - t0) / 1000.0])
	if g.replay_mismatch >= 0:
		print("REPLAY DRIFT: state differs from the recording from tick %d on (code or data changed since, or a determinism bug)" % g.replay_mismatch)
	else:
		print("REPLAY MATCH: identical to the recording at every checksum")
	var s: Sim = g.sim
	for i in s.players.size():
		var p: Dictionary = s.players[i]
		var units := 0
		var blds := 0
		for id in s.active:
			var e: Dictionary = s.ents[id]
			if e.owner == i:
				if e.k == "u": units += 1
				else: blds += 1
		print("  slot %d %s alive %s units %d buildings %d res %s" % [i, p.get("name", "?"), p.alive, units, blds, p.res])
	for idt in OS.get_environment("ENT").split(",", false):
		print("  ent ", idt, ": ", s.ents.get(int(idt), "(gone)"))
		if s.ents.has(int(idt)):
			g.selected.append(int(idt))

	var shot := OS.get_environment("SHOT")
	if shot != "":
		g.debug_view = OS.get_environment("DEBUG") == "1"
		if OS.get_environment("REVEAL") == "1":
			g.vision.reveal_all = true
		var cam := OS.get_environment("CAM")
		if cam == "" and info != "":
			for line in info.split("\n"):
				if line.begins_with("camera at tile "):
					cam = line.trim_prefix("camera at tile ").split(" ")[0]
		var tile: Vector2 = Vector2(s.start_tiles[g.my_slot])
		if cam != "":
			var xy := cam.split(",")
			tile = Vector2(float(xy[0]), float(xy[1]))
		g.cam.position = g.iso(tile.x, tile.y)
		g.replay.end_tick = g.sim.tick     # hold still here (no pause banner in the picture)
		for i in 30:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(shot)
		print("REPLAY: screenshot ", shot)
	get_tree().quit()
