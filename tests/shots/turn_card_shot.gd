extends "res://tests/kit.gd"
## The building in hand, and the card that shows after R (beside it, never over it), the interface at 125%.
## Moves the real mouse. OUT=<folder>


func _ready() -> void:
	checks = false
	DisplayServer.window_set_position(Vector2i.ZERO)
	await start({"seed": 386329604, "map": "plains", "size": "medium"})
	give({"wood": 5000, "food": 5000, "clay": 5000, "bricks": 5000, "metal": 5000})
	building("town_center", true)
	var v := unit("villager", 1, 1)
	g.selected = [v.id]
	g.vision = null
	g.zoom_level = 2.0
	g._apply_zoom()
	var st := start_tile()
	g.cam.position = g.iso(st.x - 7, st.y + 2)
	get_tree().root.content_scale_factor = 1.25
	g._apply_zoom()
	await get_tree().create_timer(0.5).timeout      # (the interface takes its size)
	await _mouse(Vector2(0.4, 0.5))
	g.start_placing("barracks")
	await _snap("placing")
	g._turn_placing()
	await _snap("turned")
	g.start_placing("farm")
	g._turn_placing()
	await _snap("turned_farm")
	g.start_placing("brick_gate")
	g._turn_placing()
	await _snap("turned_gate")
	g.start_placing("palace")
	await _mouse(Vector2(0.88, 0.6))
	g._turn_placing()
	await _snap("turned_edge")
	finish("turn_card_shot")


func _snap(name: String) -> void:
	await get_tree().create_timer(0.6).timeout
	if g._rot_t > 0.0:
		g._rot_t = Time.get_ticks_msec() / 1000.0 - 0.25      # (drawn slowly here: the card's time would be over)
	g.queue_redraw()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	save_shot(g.get_viewport().get_texture().get_image(), name)


## The mouse to a place on the screen (0..1 each way).
func _mouse(part: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = part * Vector2(get_tree().root.size)
	mm.global_position = mm.position
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
	for i in 5:
		await get_tree().process_frame
	print("mouse on the map: ", g._over_world, " at ", g.get_viewport().get_mouse_position(), " of ", g.get_viewport_rect().size)
