extends Node
const Kit = preload("res://tests/kit.gd")     # real(g), pause(g, s), frame(g): both multi_core modes
## The lobby shows the map's seed; typing an old seed back in brings back the same map.
## xvfb-run godot --path . res://tests/suite/seed_qa.tscn

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func terrain_of(seed_v: int) -> String:
	var plist := [{"peer": 1, "name": "", "civ": ""}, {"peer": -1, "name": "", "civ": ""}]
	var st := Net.settings.duplicate()
	var s := Sim.new(Mods.data, plist, seed_v, st)
	return str(s.terrain).sha256_text() + str(s.start_tiles)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.player_name = "Matt"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	# (hosting needs the game's port: another test hosting on this machine right now (the network
	# checks, another checkout's run) has it. Wait for it rather than go on without a lobby, and say
	# so and stop instead of hanging if it never comes free)
	var hosted := Net.host("Matt")
	var waited := 0
	while hosted != OK and waited < 90:
		await get_tree().create_timer(1.0).timeout
		waited += 1
		hosted = Net.host("Matt")
	if hosted != OK:
		print("FAIL: could not host: the game's port was in use by another program for %d s" % waited)
		get_tree().quit(1)
		return
	Net.add_ai()
	Net.set_setting("map", "mountains")
	await get_tree().create_timer(1.0).timeout
	var first := int(Net.settings.seed)
	ok(main.seed_edit.text == str(first), "the lobby shows the seed (%s)" % main.seed_edit.text)
	var map1 := terrain_of(first)
	await get_tree().create_timer(0.5).timeout
	Kit.save_shot(get_viewport().get_texture().get_image(), "lobby_seed")
	Net.reroll_map()
	await get_tree().create_timer(0.5).timeout
	ok(int(Net.settings.seed) != first and main.seed_edit.text == str(Net.settings.seed), "New Map: a new seed, shown")
	ok(terrain_of(int(Net.settings.seed)) != map1, "and a different map")
	main.seed_edit.text = str(first)
	main.seed_edit.text_submitted.emit(main.seed_edit.text)
	await get_tree().create_timer(0.5).timeout
	ok(int(Net.settings.seed) == first, "typing the old seed back sets it")
	ok(terrain_of(first) == map1, "and brings back the same map")
	main.seed_edit.text = "hello"
	main.seed_edit.text_submitted.emit("hello")
	ok(int(Net.settings.seed) == first and main.seed_edit.text == str(first), "nonsense is ignored")
	# a Random game's seed, with the environment it turned out to be picked by name: the same map
	var plist := [{"peer": 1, "name": "", "civ": ""}, {"peer": -1, "name": "", "civ": ""}]
	for sd in [12345, 777, 900000001]:
		var r := Sim.new(Mods.data, plist, sd, {"map": "random", "size": "medium"})
		var named := Sim.new(Mods.data, plist, sd, {"map": r.map_type, "size": "medium"})
		ok(r.terrain == named.terrain and r.start_tiles == named.start_tiles, "Random with seed %d (%s) = %s with that seed" % [sd, r.map_type, r.map_type])
	print("seed_qa: %d failures" % fails)
	Net.leave()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails > 0 else 0)
