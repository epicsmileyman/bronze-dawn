extends Node
## A scout runs from home all the way across the map to the enemy's base, then screenshots of the
## trail it uncovered (world view), the scout at the far end, and the full map.
## Pictures go to /home/claude/art/fog_<SHOT>_*.png (SHOT env var, default "after").

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func snap(name: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var tag := OS.get_environment("SHOT")
	if tag == "":
		tag = "after"
	DirAccess.make_dir_recursive_absolute("/home/claude/art")
	get_viewport().get_texture().get_image().save_png("/home/claude/art/fog_%s_%s.png" % [tag, name])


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
	var me: int = g.my_slot
	var mst: Vector2i = s.start_tiles[me]
	var est: Vector2i = s.start_tiles[1 - me]
	var goal := Vector2i(est.x + 4, est.y + 4)
	var sc := s.spawn_unit(me, "scout", mst.x + 2, mst.y + 2)
	g.send({"t": "move", "ids": [sc.id], "x": goal.x, "y": goal.y})
	Engine.time_scale = 8.0
	var t0 := s.tick
	while s.tick - t0 < 3000 and s.tile_of(sc).distance_to(Vector2(goal)) > 6:
		await get_tree().create_timer(0.25).timeout
	Engine.time_scale = 1.0
	ok(s.tile_of(sc).distance_to(Vector2(goal)) <= 6, "the scout crossed the map (%d tiles)" % int(Vector2(mst).distance_to(Vector2(goal))))
	g.selected = [sc.id]
	# the middle of the trail: explored, but nothing of ours sees it any more
	var mid := (mst + goal) / 2
	ok(v.is_explored(mid.x, mid.y) and not v.in_sight(mid.x, mid.y), "the middle of the trail is explored and out of sight")
	g.zoom_level = 1.0
	g._apply_zoom()
	g.cam.position = g.iso(mid.x, mid.y)
	await get_tree().create_timer(0.8).timeout
	var i: int = mid.y * s.N + mid.x
	print("fog alpha over the explored trail: %d (0 = clear)" % v.fog_bytes[i * 2 + 1])
	await snap("trail")
	# the scout at the enemy's base
	g.cam.position = g.unit_screen(sc)
	await get_tree().create_timer(0.8).timeout
	await snap("scout")
	# the whole map
	g.hud.big_map.visible = true
	await get_tree().create_timer(0.8).timeout
	await snap("full_map")
	print("fog_shot: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails else 0)
