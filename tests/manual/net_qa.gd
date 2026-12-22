extends Node
## Multiplayer edge cases, two processes:
##   ROLE=host   godot --headless --path . res://tests/manual/net_qa.tscn
##   ROLE=client godot --headless --path . res://tests/manual/net_qa.tscn
##   ROLE=badmods godot ...   (a client with different mods)
const Kit = preload("res://tests/kit.gd")
var role := ""
var statuses := []


func _ready() -> void:
	role = OS.get_environment("ROLE")
	Net.status.connect(func(m): statuses.append(m))
	Engine.time_scale = 8.0
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	match role:
		"host":
			await host(main)
		"client":
			await client(main)
		"badmods":
			await badmods()
		"pinghost":
			Engine.time_scale = 1.0
			Net.host("Matt")
			Net.add_ai()
			Net.set_ai_difficulty(-1, "hard")
			await wait_for(func(): return Net.players.size() == 3, 6000)
			await get_tree().create_timer(0.5).timeout
			Net.start_game()
			await wait_for(func(): return main.game != null and main.game.sim.tick > 30, 8000)
			var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
			print("pinghost: peers ", multiplayer.get_peers(), " get_peer ", [enet.get_peer(multiplayer.get_peers()[0])] if multiplayer.get_peers().size() > 0 else [])
			await get_tree().create_timer(2.0).timeout
			print("pinghost: ping table ", Net.pings)
			await get_tree().create_timer(6.0).timeout
		"pingclient":
			Engine.time_scale = 1.0
			await get_tree().create_timer(2.0).timeout
			Net.join("127.0.0.1", "Friend")
			await wait_for(func(): return main.game != null, 6000)
			var g = main.game
			await wait_for(func(): return g.sim.tick > 40, 8000)
			await get_tree().create_timer(2.5).timeout
			# press Esc like a player would
			var e := InputEventKey.new()
			e.keycode = KEY_ESCAPE
			e.pressed = true
			Input.parse_input_event(e)
			await get_tree().create_timer(1.2).timeout
			print("pingclient: menu open = ", g.hud.menu_panel.visible, "  ping table ", Net.pings)
			Kit.save_shot(get_viewport().get_texture().get_image(), "menu_pings")
		"host2":
			Net.host("Host")
			await wait_for(func(): return Net.players.size() == 2, 6000)
			Net.start_game()
			await wait_for(func(): return main.game != null and main.game.sim.tick > 200, 6000)
			print("host2: leaving mid-game at tick ", main.game.sim.tick)
			Net.leave()
		"client2":
			await get_tree().create_timer(2.0).timeout
			Net.join("127.0.0.1", "Client")
			await wait_for(func(): return main.game != null, 6000)
			var back: bool = await wait_for(func(): return main.game == null and main.menu != null, 8000)
			print("client2: host left -> back at main menu = ", back, ", message: ", main.status_label.text if main.status_label else "")
	get_tree().quit()


func wait_for(cond: Callable, max_frames := 3000) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await get_tree().process_frame
	return false


func host(main) -> void:
	Net.host("Host")
	Net.set_setting("map", "lakes")
	Net.set_setting("resources", "rich")
	Net.add_ai()
	Net.set_ai_difficulty(-1, "hard")
	# a bad-mods client tries first and must be refused; then the real client joins
	var ok: bool = await wait_for(func(): return Net.players.size() == 3, 6000)
	print("host: client joined = ", ok, "  players ", Net.players.keys())
	await get_tree().create_timer(1.0).timeout
	Net.start_game()
	var g = null
	await wait_for(func(): return main.game != null)
	g = main.game
	await wait_for(func(): return g.sim.tick > 300)
	print("host: tick ", g.sim.tick, " expected peers ", g.expected)
	# the client drops out around tick 400; the host must carry on
	var t_drop := -1
	await wait_for(func(): return g.expected.size() == 1, 6000)
	t_drop = g.sim.tick
	var resumed: bool = await wait_for(func(): return g.sim.tick > t_drop + 200, 6000)
	print("host: client left at tick ", t_drop, ", game kept running = ", resumed, " (tick ", g.sim.tick, "), messages: ", g.messages.map(func(m): return m[0]).slice(-2))


func client(main) -> void:
	await get_tree().create_timer(4.0).timeout
	Net.join(Net.encode_code("127.0.0.1", 7777), "Client")
	await wait_for(func(): return Net.players.size() >= 3)
	print("client: lobby synced: map=", Net.settings.get("map"), " resources=", Net.settings.get("resources"),
		" ai difficulty=", Net.players.get(-1, {}).get("difficulty"))
	await wait_for(func(): return main.game != null, 6000)
	var g = main.game
	print("client: in game, map ", g.sim.map_type, ", ais ", g.ais.size())
	await wait_for(func(): return g.sim.tick > 400, 6000)
	print("client: leaving at tick ", g.sim.tick, " checksum ", g.sim.checksum())
	Net.leave()


func badmods() -> void:
	await get_tree().create_timer(1.5).timeout
	Mods.content_hash = "different"
	Net.join("127.0.0.1", "Cheater")
	await get_tree().create_timer(3.0).timeout
	print("badmods: refused = ", Net.players.is_empty(), "  message: ", statuses.filter(func(m): return "mods" in m))
