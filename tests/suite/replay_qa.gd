extends Node
## Play, leave to the main menu, play again (different maps and settings), five times over: no errors,
## no leftover game nodes, memory doesn't keep growing.  xvfb-run godot --path . res://tests/suite/replay_qa.tscn
var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.player_name = "Matt"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	var maps := ["river", "mountains", "desert", "lakes", "plains"]
	var mem := []
	var nodes := []
	for k in maps.size():
		Net.single_player("Matt")
		for a in k % 3 + 1:
			Net.add_ai()
		Net.set_setting("map", maps[k])
		Net.set_setting("seasons", ["1", "5", "10", "20", "off"][k])
		Net.set_setting("disasters", "on" if k % 2 == 0 else "off")
		Net.start_game()
		await get_tree().create_timer(1.0).timeout
		var g = main.game
		ok(g != null and g.sim != null and g.sim.map_type == maps[k], "game %d started on %s" % [k + 1, maps[k]])
		Engine.time_scale = 6.0
		await get_tree().create_timer(6.0).timeout
		Engine.time_scale = 1.0
		# open the in-game menu and leave
		g.hud.menu_panel.visible = true
		await get_tree().create_timer(0.3).timeout
		g.quit_requested.emit()
		await get_tree().create_timer(1.0).timeout
		ok(main.game == null and main.menu != null and is_instance_valid(main.menu), "back at the main menu")
		mem.append(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0)
		nodes.append(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	print("memory after each game (MB): ", mem.map(func(m): return snappedf(m, 0.1)))
	print("nodes after each game: ", nodes)
	ok(mem[-1] - mem[1] < 30.0, "memory doesn't keep growing game after game")
	ok(nodes[-1] - nodes[1] < 50, "no game nodes left behind")
	print("replay_qa: %d failures" % fails)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails > 0 else 0)
