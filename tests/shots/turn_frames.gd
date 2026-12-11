extends Node
## Pictures of the ground as the view turns (OUT=<prefix>; SET=key=value,... settings; ANGLES=deg,deg):
##   xvfb-run godot --path . res://tests/shots/turn_frames.tscn
func _ready() -> void:
	if OS.get_environment("OUT") == "":
		print("turn_frames: set OUT=<prefix> for the pictures")
		get_tree().quit()
		return
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Shot")
	Net.add_ai()
	Net.set_setting("seed", 77)
	Net.start_game()
	await get_tree().process_frame
	var g = main.game
	for kv in OS.get_environment("SET").split(",", false):
		Settings.values[kv.split("=")[0]] = str_to_var(kv.split("=")[1])
	Settings.values["view_rotation"] = 2
	Settings.apply()
	g.vision.reveal_all = true
	g.paused = true
	var st: Vector2i = g.sim.start_tiles[g.my_slot]
	# somewhere with water in view, if there is any near
	var spot := Vector2(st)
	for r in range(4, 40):
		var found := false
		for k in 16:
			var c := st + Vector2i(int(cos(k * TAU / 16) * r), int(sin(k * TAU / 16) * r))
			if g.sim.inb(c.x, c.y) and g.sim.terrain[g.sim.idx(c.x, c.y)] == 3:
				spot = (Vector2(st) + Vector2(c)) / 2.0
				found = true
				break
		if found:
			break
	g.zoom_level = float(OS.get_environment("ZOOM")) if OS.get_environment("ZOOM") != "" else 1.2
	g._apply_zoom()
	if OS.get_environment("SWEEP") != "":
		# a steady turn, a picture per frame (for a video): SWEEP=<frames>, STEP=<degrees a frame>
		var step := float(OS.get_environment("STEP")) if OS.get_environment("STEP") != "" else 1.5
		for f in int(OS.get_environment("SWEEP")):
			g.view_target = deg_to_rad(f * step)
			g.set_view_angle(g.view_target)
			g.cam.position = g.iso(spot.x, spot.y)
			await get_tree().process_frame
			await get_tree().process_frame
			get_viewport().get_texture().get_image().save_jpg("%s_%03d.jpg" % [OS.get_environment("OUT"), f], 0.95)
		get_tree().quit()
		return
	var angles := OS.get_environment("ANGLES").split(",", false) if OS.get_environment("ANGLES") != "" else PackedStringArray(["0", "2", "10", "45", "90", "200"])
	for a in angles:
		g.view_target = deg_to_rad(float(a))
		g.set_view_angle(g.view_target)
		g.cam.position = g.iso(spot.x, spot.y)
		for i in 3:
			g.set_view_angle(g.view_target)          # (still turning)
			g.cam.position = g.iso(spot.x, spot.y)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s_%s_turning.png" % [OS.get_environment("OUT"), a])
		await get_tree().create_timer(0.6).timeout
		for i in 3:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [OS.get_environment("OUT"), a])
	get_tree().quit()
