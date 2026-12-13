extends Node
const Kit = preload("res://tests/kit.gd")     # real(g), settle(g): both multi_core modes
## Replays: a real match (player + 2 AIs) is recorded, then played back from the file and must end
## in exactly the same state. Also checks the F9 bug report folder.

var passes := 0
var fails := 0


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	OS.set_environment("BD_TEST", "1")
	Settings.player_name = "Matt"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Matt")
	Net.add_ai()
	Net.add_ai()
	Net.set_setting("seed", 777)
	Net.start_game()
	await get_tree().process_frame
	var g = main.game
	g.slice_steps = false        # (run by hand below: a step is always done in one go)
	check(g.rec != null, "live match is being recorded")
	check(g.ais.size() == 2, "two AIs running live")
	# the player does something too: send villagers on a walk
	var mine := []
	for id in g.sim.active:
		var e: Dictionary = g.sim.ents[id]
		if e.k == "u" and e.owner == g.my_slot:
			mine.append(id)
	for i in 1500:
		if i == 30:
			g.send({"t": "move", "ids": mine, "x": g.sim.start_tiles[g.my_slot].x + 6, "y": g.sim.start_tiles[g.my_slot].y + 6})
		if i == 500 or i == 1000:
			g.rec.save()     # autosaves mid-match: the file is built from several chunks
		g._process(0.1)
		Kit.real(g)          # (multi-core: waits for the step this frame began, so every frame makes one)
	Kit.settle(g)            # (...and the last one is on screen: g.sim and the real game at the same tick)
	var rs: Sim = Kit.real(g)
	check(g.rec.chunks.size() > 10, "commands packed in many chunks (%d)" % g.rec.chunks.size())
	var end_tick: int = rs.tick
	var end_sum: int = rs.checksum()
	var n_ents: int = rs.ents.size()
	check(end_tick > 300, "match ran (%d ticks)" % end_tick)
	check(g.rec.all_cmds().size() > 0, "commands recorded (%d ticks with commands)" % g.rec.all_cmds().size())
	var player_cmds := 0
	var allc: Dictionary = g.rec.all_cmds()
	for t in allc:
		for pc in allc[t]:
			if int(pc[0]) == g.my_peer:
				player_cmds += 1
	check(player_cmds >= 1, "the player's own command is in the recording")

	# F9
	g.selected = mine.slice(0, 2)
	var dir: String = g.save_bug_report()
	check(FileAccess.file_exists(dir + "/replay.bdreplay"), "bug report has the replay")
	check(FileAccess.file_exists(dir + "/screenshot.png"), "bug report has a screenshot")
	var info := FileAccess.get_file_as_string(dir + "/info.txt")
	check(info.contains("tick %d" % end_tick) and info.contains("selected: 2"), "bug report info.txt describes the moment")
	check(FileAccess.file_exists(dir + "/log.txt"), "bug report has the game's log")
	check(info.contains("errors in log this session:"), "info.txt counts logged errors")
	# F10 debug view draws without errors
	var k10 := InputEventKey.new()
	k10.keycode = KEY_F10
	k10.pressed = true
	g._unhandled_input(k10)
	check(g.debug_view, "F10 turns the debug view on")
	for i in 5:
		await get_tree().process_frame
	check(g._debug_line(g.sim.ents[mine[0]]).begins_with("villager"), "debug line names the unit")
	g._unhandled_input(k10)
	check(not g.debug_view, "F10 again turns it off")

	# pressing F9 (the default key) makes a report too
	var n_before := DirAccess.get_directories_at("user://bug_reports").size()
	await get_tree().create_timer(1.1).timeout      # folder names are per second
	var key := InputEventKey.new()
	key.keycode = KEY_F9
	key.pressed = true
	g._unhandled_input(key)
	check(DirAccess.get_directories_at("user://bug_reports").size() == n_before + 1, "F9 key saves a bug report")

	# play it back from the file
	var rep := Replay.load_file(dir + "/replay.bdreplay")
	check(not rep.is_empty(), "replay file loads")
	check(int(rep.get("end_tick", 0)) == end_tick, "replay ends where the match was (%s vs %d)" % [rep.get("end_tick"), end_tick])
	main._back_to_menu()
	await get_tree().process_frame
	main.start_replay(rep)
	await get_tree().process_frame
	var r = main.game
	check(r.rec == null and r.ais.is_empty(), "playback doesn't record or run AIs")
	r.fast_forward(end_tick)
	check(r.sim.tick == end_tick, "playback reached the end")
	check(r.replay_mismatch == -1, "playback matched every recorded checksum (first mismatch %d)" % r.replay_mismatch)
	check(r.sim.checksum() == end_sum, "playback ends in exactly the same state")
	check(r.sim.ents.size() == n_ents, "same number of entities")
	# watching in real time also works and stops at the end
	for i in 20:
		r._process(0.1)
	check(r.sim.tick == end_tick, "watching stops at the end of the recording")

	print("===== REPLAY QA: %d passed, %d failed =====" % [passes, fails])
	get_tree().quit(1 if fails else 0)
