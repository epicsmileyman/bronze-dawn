extends "res://tests/kit.gd"
## A scout runs from home all the way across the map to the enemy's base, then screenshots of the
## trail it uncovered (world view), the scout at the far end, and the full map.
## Pictures go to $OUT/fog_<SHOT>_*.png (SHOT env var, default "after").


func snap(name: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var tag := OS.get_environment("SHOT")
	if tag == "":
		tag = "after"
	save_shot(get_viewport().get_texture().get_image(), "fog_%s_%s" % [tag, name])


## (a fog_spread pass still under way; false with code that has none)
func _busy(v: Vision, what: String) -> bool:
	var i = v.get(what)
	return i != null and int(i) >= 0


func _ready() -> void:
	await start({"size": "medium", "seed": 4242}, 1)     # (the same map every run, so pictures can be compared pixel for pixel)
	g.ais.clear()
	# the game stands still from here on, and the scout is put down step by step along its way, the
	# fog brought up to date at each (FOG_SPREAD=1: with the fog_spread setting, each pass run through)
	Engine.time_scale = 0.0
	if OS.get_environment("FOG_SPREAD") == "1":
		Settings.values["fog_spread"] = true
	var v: Vision = g.vision
	var mst: Vector2i = s.start_tiles[me]
	var est: Vector2i = s.start_tiles[1 - me]
	var goal := Vector2i(est.x + 4, est.y + 4)
	var sc := s.spawn_unit(me, "scout", mst.x + 2, mst.y + 2)
	var steps := int(Vector2(mst).distance_to(Vector2(goal)) / 2.0) + 1
	for k in steps + 1:
		var at := Vector2(mst + Vector2i(2, 2)).lerp(Vector2(goal), float(k) / steps)
		sc.x = int(at.x) * Sim.M + Sim.M / 2
		sc.y = int(at.y) * Sim.M + Sim.M / 2
		g.prev_pos.erase(sc.id)
		v.update(1.0)
		while _busy(v, "_pass_i") or _busy(v, "_base_i"):
			v.update(0.0)
	check(s.tile_of(sc).distance_to(Vector2(goal)) <= 6, "the scout crossed the map (%d tiles)" % int(Vector2(mst).distance_to(Vector2(goal))))
	g.selected = [sc.id]
	# the middle of the trail: explored, but nothing of ours sees it any more
	var mid := (mst + goal) / 2
	check(v.is_explored(mid.x, mid.y) and not v.in_sight(mid.x, mid.y), "the middle of the trail is explored and out of sight")
	g.zoom_level = 1.0
	g._apply_zoom()
	g.cam.position = g.iso(mid.x, mid.y)
	await get_tree().create_timer(0.8, true, false, true).timeout
	var i: int = mid.y * s.N + mid.x
	print("fog alpha over the explored trail: %d (0 = clear)" % v.fog_bytes[i * 2 + 1])
	await snap("trail")
	# the scout at the enemy's base
	g.cam.position = g.unit_screen(sc)
	await get_tree().create_timer(0.8, true, false, true).timeout
	await snap("scout")
	# the whole map
	g.hud.big_map.visible = true
	await get_tree().create_timer(0.8, true, false, true).timeout
	await snap("full_map")
	finish("fog_shot")
