extends "res://tests/kit.gd"
## Camera: edge panning (CAM-1), zoom toward the mouse (CAM-2), middle-mouse drag (CAM-3).

func _world_at(screen: Vector2) -> Vector2:
	return g.get_canvas_transform().affine_inverse() * screen


func _ready() -> void:
	await start()
	var sz: Vector2 = get_viewport().get_visible_rect().size
	# CAM-1: starts within ~16 px, stronger nearer the edge, nothing further in; all 4 edges and corners
	check(g.edge_push_at(Vector2(sz.x / 2, sz.y / 2), sz) == Vector2.ZERO, "no push in the middle")
	check(g.edge_push_at(Vector2(30, sz.y / 2), sz) == Vector2.ZERO, "no push 30 px from the edge")
	var far: Vector2 = g.edge_push_at(Vector2(14, sz.y / 2), sz)
	var near: Vector2 = g.edge_push_at(Vector2(1, sz.y / 2), sz)
	check(far.x < 0 and near.x < far.x and near.x >= -1.0, "left edge: starts gently 14 px in (%.2f), full at the edge (%.2f)" % [far.x, near.x])
	check(g.edge_push_at(Vector2(sz.x - 1, sz.y / 2), sz).x > 0.9, "right edge")
	check(g.edge_push_at(Vector2(sz.x / 2, 1), sz).y < -0.9, "top edge")
	check(g.edge_push_at(Vector2(sz.x / 2, sz.y - 1), sz).y > 0.9, "bottom edge")
	var corner: Vector2 = g.edge_push_at(Vector2(1, 1), sz)
	check(corner.x < -0.9 and corner.y < -0.9, "corner pushes both ways")
	check(g.edge_push_at(Vector2(-5, 100), sz) == Vector2.ZERO, "nothing with the mouse outside the window")
	g._mouse_in_window = false
	check(g.edge_push() == Vector2.ZERO, "nothing once the mouse has left the window")
	g._mouse_in_window = true
	# the HUD: hovering the resource bar along the top doesn't move the map; the very top edge does
	get_viewport().warp_mouse(Vector2(60, 14))
	for i in 3:
		await get_tree().process_frame
	var over_bar: bool = get_viewport().gui_get_hovered_control() != null
	check(over_bar and g.edge_push() == Vector2.ZERO, "hovering the resource bar doesn't pan (on the bar: %s)" % over_bar)
	get_viewport().warp_mouse(Vector2(sz.x / 2, 1))
	for i in 3:
		await get_tree().process_frame
	check(get_viewport().gui_get_hovered_control() == null and g.edge_push().y < -0.5 or not DisplayServer.window_is_focused(),
		"right at the top edge, above the bar, it still pans up")
	get_viewport().warp_mouse(sz / 2)          # (back in the middle, or the rest would pan away)
	for i in 3:
		await get_tree().process_frame
	# smooth: the speed builds up over a few frames instead of jumping
	g._cam_vel = Vector2.ZERO
	var p0: Vector2 = g.cam.position
	Input.action_press("cam_right")
	var speeds := []
	for i in 6:
		g._camera_input(1.0 / 60.0)
		speeds.append(g._cam_vel.x)
	Input.action_release("cam_right")
	check(speeds[0] > 0 and speeds[0] < speeds[2] and speeds[2] < speeds[5], "panning eases in (%s)" % [speeds.map(func(v): return int(v))])
	g.cam.position = p0
	g._cam_vel = Vector2.ZERO
	# CAM-2: the spot under the mouse stays under it, zooming in and out, anywhere on screen
	var b := building("house", true)
	for z in [[1.0, 2.0], [2.0, 0.8], [0.8, 3.0]]:
		g.zoom_level = z[0]
		g._apply_zoom()
		g.cam.position = g.iso(b.tx + 1, b.ty + 1) + Vector2(-120, 80)
		await get_tree().process_frame
		var m := Vector2(sz.x * 0.7, sz.y * 0.35)
		var before := _world_at(m)
		g.zoom_at(z[1], m)
		await get_tree().process_frame
		var after := _world_at(m)
		check(before.distance_to(after) < 1.5, "zoom %.1f -> %.1f keeps the spot under the mouse (moved %.2f px)" % [z[0], z[1], before.distance_to(after)])
	# CAM-3: middle-drag moves the map 1:1 with the mouse
	g.zoom_level = 1.5
	g._apply_zoom()
	g.cam.position = g.iso(b.tx + 1, b.ty + 1)
	await get_tree().process_frame
	var m2 := Vector2(sz.x / 2, sz.y / 2)
	var grab := _world_at(m2)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_MIDDLE
	press.pressed = true
	press.position = m2
	g._unhandled_input(press)
	var mv := InputEventMouseMotion.new()
	mv.relative = Vector2(140, -60)
	mv.position = m2 + mv.relative
	g._unhandled_input(mv)
	await get_tree().process_frame
	var now := _world_at(m2 + mv.relative)
	check(grab.distance_to(now) < 1.5, "middle-drag: the grabbed spot stays under the mouse (off by %.2f)" % grab.distance_to(now))
	var angle0: float = g.view_angle
	check(g.edge_push() == Vector2.ZERO, "no edge panning while dragging")
	press.pressed = false
	g._unhandled_input(press)
	check(not g._pan_drag and g.view_angle == angle0, "letting go ends the drag; the view didn't turn")
	finish("camera_qa")
