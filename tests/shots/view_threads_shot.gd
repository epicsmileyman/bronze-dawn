extends Node
## view_threads (minimap dots gathered on a worker thread) off and on, with multi_core on, at the same game
## moment (Engine.time_scale = 0; the minimap is made to refresh by hand), with gpu_minimap_fog off and on.
## Saves the corner minimap as PNG pairs to $OUT (default /tmp/vshot_threads/) to be compared by eye.

var out := "/tmp/vshot_threads/"
var g


func _frames(n: int) -> void:
	for i in n:
		g.hud.minimap._accum = 100.0      # (its clock stands still with time_scale 0)
		await get_tree().process_frame


func _ready() -> void:
	if OS.get_environment("OUT") != "":
		out = OS.get_environment("OUT")
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.add_ai()
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(4.0).timeout
	g = main.game
	# thousands of units spread over the map (more than the split point), then multi_core switched on
	var sm: Sim = g.sim
	var k := 0
	for y in range(4, sm.N - 4, 3):
		for x in range(4, sm.N - 4, 3):
			if sm.occ[y * sm.N + x] == 0 and sm.terrain[y * sm.N + x] != 3:
				sm.spawn_unit(k % 3, "spearman", x, y)
				k += 1
	print("spawned ", k)
	Settings.set_v("multi_core", true)      # (the game switches over on its next frame)
	await _frames(3)
	print("multi_core back: ", g.back != null, " active ", g.sim.active.size())
	g.vision.reveal_all = true      # (every unit's dot shows)
	Engine.time_scale = 0.0
	await _frames(3)
	var mm: Control = g.hud.minimap
	for gpu in [false, true]:
		Settings.set_v("gpu_minimap_fog", gpu)
		for on in [false, true]:
			Settings.set_v("view_threads", on)
			# (what the last picture used is wiped: the next one must come from a new going-through)
			mm._pre_dots = {}
			mm._pre_blds = []
			mm._px = PackedInt32Array()
			mm._px.resize(mm._px_w * mm._px_h)
			await _frames(8)
			mm.queue_redraw()
			await _frames(2)
			var img: Image = get_viewport().get_texture().get_image()
			var r := Rect2i(Vector2i(mm.global_position), Vector2i(mm.size))
			var part := img.get_region(r)
			part.resize(r.size.x * 3, r.size.y * 3, Image.INTERPOLATE_NEAREST)
			part.save_png(out + "minimap_gpu%d_%s.png" % [int(gpu), "on" if on else "off"])
			print("shot gpu=", gpu, " threads=", on)
	Settings.set_v("view_threads", false)
	Settings.set_v("gpu_minimap_fog", false)
	Engine.time_scale = 1.0
	get_tree().quit()
