extends "res://scripts/game/game_net.gd"
## Part 3: map <-> screen coordinates, turning the view, the camera.
## One class split over files (each extends the one before; scripts/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.



# ================================================================ coordinates


func iso(x: float, y: float) -> Vector2:
	if _vsin != 0.0 or _vcos != 1.0:
		var c := sim.N * 0.5
		var dx := x - c
		var dy := y - c
		x = c + dx * _vcos - dy * _vsin
		y = c + dx * _vsin + dy * _vcos
	return Vector2((x - y) * HALF_W, (x + y) * HALF_H)


func world_to_tile(p: Vector2) -> Vector2:
	var a := p.x / HALF_W
	var b := p.y / HALF_H
	var t := Vector2((a + b) / 2.0, (b - a) / 2.0)
	if _vsin != 0.0 or _vcos != 1.0:
		var c := sim.N * 0.5
		var dx := t.x - c
		var dy := t.y - c
		t = Vector2(c + dx * _vcos + dy * _vsin, c - dx * _vsin + dy * _vcos)
	return t


## How far "down the screen" a point on the map is (what's further down is drawn in front).
func dsum(x: float, y: float) -> float:
	if _vsin == 0.0 and _vcos == 1.0:
		return x + y
	var c := sim.N * 0.5
	return 2.0 * c + (x - c) * (_vcos + _vsin) + (y - c) * (_vcos - _vsin)


## Map tiles -> world, as a transform (for things drawn in tile units: fog, floods).
func tile_xform() -> Transform2D:
	var o := iso(0, 0)
	return Transform2D(iso(1, 0) - o, iso(0, 1) - o, o)


## Which way a unit (or animal) faces on screen: when the view is turned, by the way it was last
## seen moving on screen, else the map facing turned with the view.
func _face(e: Dictionary) -> int:
	var f := int(e.get("face", 1))
	if _vsin == 0.0 and _vcos == 1.0:
		return f
	if e.get("k", "") == "u" and prev_pos.has(e.id):
		var a: Vector2 = prev_pos[e.id]
		var dx := (iso(float(e.x) / Sim.M, float(e.y) / Sim.M) - iso(a.x / Sim.M, a.y / Sim.M)).x
		if absf(dx) > 0.05:
			_sface[e.id] = 1 if dx > 0 else -1
	return int(_sface.get(e.id, f * _face_mul))


## Turn the view to this angle (radians), keeping the spot in the middle of the screen where it is.
func set_view_angle(a: float) -> void:
	var mid := world_to_tile(cam.position) if cam != null else Vector2(sim.N / 2.0, sim.N / 2.0)
	view_angle = fposmod(a, TAU)
	_vcos = cos(view_angle)
	_vsin = sin(view_angle)
	if absf(_vsin) < 0.0001 and absf(_vcos - 1.0) < 0.0001:
		_vcos = 1.0
		_vsin = 0.0
	_vq = posmod(int(round(view_angle / (PI / 2.0))), 4)
	_va = posmod(int(round(view_angle / (TAU / VIEW_ANGLES))), VIEW_ANGLES)
	var east := iso(sim.N * 0.5 + 1.0, sim.N * 0.5 - 1.0) - iso(sim.N * 0.5, sim.N * 0.5)
	_face_mul = -1 if east.x < -0.5 else 1
	if cam != null:
		cam.position = iso(mid.x, mid.y)
	if ground != null:
		ground.update_view()
	_sface.clear()
	_turned_ms = Time.get_ticks_msec()
	queue_redraw()


const FREE_TURN_SPEED := PI * 0.55       # radians a second while Q / E are held (free rotation)


## Is the view turning (easing toward a turn, or spun by dragging in the last moment)? Things that are
## baked for a still view (the ground's seasonal details) wait until it stops.
func is_turning() -> bool:
	return view_target != view_angle or Time.get_ticks_msec() - _turned_ms < 350


## Q / E: a quarter turn either way. (In free mode holding them turns the view smoothly instead:
## see _update_view_turn.)
func turn_view(dir: int) -> void:
	var mode := int(Settings.get_v("view_rotation"))
	if mode == 0 or mode == 2:
		return
	var q: float = round(view_target / (PI / 2.0))
	view_target = (q + dir) * PI / 2.0


## Ease the view toward where it's been turned to (a quarter turn takes about a quarter second).
func _update_view_turn(delta: float) -> void:
	var mode := int(Settings.get_v("view_rotation"))
	if mode == 0 and (view_target != 0.0 or view_angle != 0.0):
		view_target = 0.0
	# free: Q / E held turn the view steadily (about a quarter turn a second), to any angle
	if mode == 2 and not (get_viewport().gui_get_focus_owner() is LineEdit):
		var dir := (1.0 if Input.is_action_pressed("view_right") else 0.0) - (1.0 if Input.is_action_pressed("view_left") else 0.0)
		if dir != 0.0:
			view_target = fposmod(view_angle + dir * FREE_TURN_SPEED * delta, TAU)
			set_view_angle(view_target)
			return
	var diff := wrapf(view_target - view_angle, -PI, PI)
	if diff == 0.0:
		return
	var step := diff * minf(1.0, delta * 14.0)
	if absf(diff) < 0.003:
		step = diff
	set_view_angle(view_angle + step)


func unit_screen(e: Dictionary) -> Vector2:
	var cur := Vector2(e.x, e.y)
	var pos: Vector2 = cur
	if prev_pos.has(e.id):
		pos = (prev_pos[e.id] as Vector2).lerp(cur, clampf(acc * Sim.TPS, 0.0, 1.0))
	return iso(pos.x / Sim.M, pos.y / Sim.M)


func mouse_world() -> Vector2:
	return get_global_mouse_position()


# ================================================================ camera
func _camera_input(delta: float) -> void:
	var v := Vector2.ZERO
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	if not typing:
		if Input.is_action_pressed("cam_left"): v.x -= 1
		if Input.is_action_pressed("cam_right"): v.x += 1
		if Input.is_action_pressed("cam_up"): v.y -= 1
		if Input.is_action_pressed("cam_down"): v.y += 1
	var vp := get_viewport()
	if vp and Settings.edge_scroll and DisplayServer.window_is_focused():
		var m := vp.get_mouse_position()
		var sz := vp.get_visible_rect().size
		if m.x >= 0 and m.y >= 0 and m.x <= sz.x and m.y <= sz.y:
			if m.x < 6: v.x -= 1
			if m.x > sz.x - 6: v.x += 1
			if m.y < 6: v.y -= 1
			if m.y > sz.y - 6: v.y += 1
	cam.position += v * 700.0 * Settings.scroll_speed * delta / cam.zoom.x
	# kept over the map (its four corners, wherever the view has turned them)
	var cs := [iso(0, 0), iso(sim.N, 0), iso(sim.N, sim.N), iso(0, sim.N)]
	var lo := Vector2(minf(minf(cs[0].x, cs[1].x), minf(cs[2].x, cs[3].x)), minf(minf(cs[0].y, cs[1].y), minf(cs[2].y, cs[3].y)))
	var hi := Vector2(maxf(maxf(cs[0].x, cs[1].x), maxf(cs[2].x, cs[3].x)), maxf(maxf(cs[0].y, cs[1].y), maxf(cs[2].y, cs[3].y)))
	cam.position.x = clampf(cam.position.x, lo.x, hi.x)
	cam.position.y = clampf(cam.position.y, lo.y, hi.y)
