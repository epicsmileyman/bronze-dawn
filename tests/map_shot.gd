extends Node
## Exploring: the maps start grey, units reveal around them, a scout uncovers the way to the enemy.
## Also the full-screen map (minimap click / M).

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func _mouse(p: Vector2) -> void:
	Input.warp_mouse(p)
	var mm := InputEventMouseMotion.new()
	mm.position = p
	Input.parse_input_event(mm)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.set_setting("size", "medium")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = g.sim
	g.ais.clear()
	var v: Vision = g.vision
	ok(s.N == 144, "medium map is 144x144 (was 64x64)")
	await get_tree().create_timer(0.6).timeout
	var f0 := v.explored_fraction()
	ok(f0 > 0.0 and f0 < 0.05, "at the start only the area around home is explored (%.1f%%)" % (f0 * 100))
	var me: int = g.my_slot
	var foe := 1 - me
	var est: Vector2i = s.start_tiles[foe]
	ok(not v.is_explored(est.x, est.y) and not v.in_sight(est.x, est.y), "the enemy's base starts hidden")
	# train a scout and run it across the map to the enemy
	var mst: Vector2i = s.start_tiles[me]
	var sc := s.spawn_unit(me, "scout", mst.x + 2, mst.y + 2)
	ok(int(s.udef(sc).sight) > int(s.udef(s.spawn_unit(me, "villager", mst.x + 3, mst.y + 2)).sight), "scouts see further than villagers")
	g.send({"t": "move", "ids": [sc.id], "x": est.x + 4, "y": est.y + 4})
	Engine.time_scale = 8.0
	var t0 := s.tick
	while s.tick - t0 < 2400 and s.tile_of(sc).distance_to(Vector2(est.x + 4, est.y + 4)) > 6:
		await get_tree().create_timer(0.25).timeout
	Engine.time_scale = 1.0
	await get_tree().create_timer(0.6).timeout
	var f1 := v.explored_fraction()
	ok(f1 > f0 * 2, "the scout's trip uncovered more of the map (%.1f%% -> %.1f%%)" % [f0 * 100, f1 * 100])
	ok(v.is_explored(est.x, est.y) and v.in_sight(est.x, est.y), "the scout found the enemy base and sees it now")
	# screenshots: small map in the corner, then the full map
	g.selected = [sc.id]
	_mouse(Vector2(640, 300))
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/minimap_fog.png")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = g.hud.minimap.size / 2
	g.hud.minimap._gui_input(click)
	ok(g.hud.big_map.visible, "clicking the minimap opens the full map")
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/big_map.png")
	# clicking on the full map moves the camera there and closes it
	var before: Vector2 = g.cam.position
	var c2 := InputEventMouseButton.new()
	c2.button_index = MOUSE_BUTTON_LEFT
	c2.pressed = true
	c2.position = g.hud.big_minimap.tile_to_local(est.x, est.y)
	g.hud.big_minimap._gui_input(c2)
	ok(not g.hud.big_map.visible and g.cam.position.distance_to(g.iso(est.x, est.y)) < 40, "clicking the full map jumps there and closes it")
	var k := InputEventKey.new()
	k.keycode = Settings.key_for("toggle_map")
	k.physical_keycode = k.keycode
	k.pressed = true
	g._unhandled_input(k)
	ok(g.hud.big_map.visible, "M opens the full map too")
	await get_tree().create_timer(0.5).timeout
	print("map_shot: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails else 0)
