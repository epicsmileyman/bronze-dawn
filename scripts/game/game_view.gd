extends "res://scripts/game/game_net.gd"
## Part 3: map <-> screen coordinates, turning the view, the camera.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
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


## What units stand still at and turn to (their "tgt"), and how far to the side it must be (px on screen;
## the sim's own 0.2 tiles): straight above or below, they keep facing the way they did.
const AT_TARGET := {"attack": true, "gather": true, "build": true, "craft": true, "cannibal": true}
const TARGET_DX := 6.4


## How far to the right on screen (px) the target of this unit is, 0 for none. The sim's "face" is left
## or right of an unturned view, so on a turned one it can't tell. Static, tables only: _gu_work
## asks too. Called for units standing at work or in a fight, with the view turned.
static func _target_dx(e: Dictionary, ents: Dictionary, sizes: Dictionary, vcos: float, vsin: float) -> float:
	var tv = ents.get(e.get("tgt", 0))
	if not (tv is Dictionary):
		return 0.0
	var t: Dictionary = tv
	var tk: String = t["k"]
	var m := float(Sim.M)
	var dx: float
	var dy: float
	if tk == "u":
		dx = float(t["x"]) / m
		dy = float(t["y"]) / m
	elif t.has("ax"):
		dx = float(t["ax"]) / m
		dy = float(t["ay"]) / m
	else:
		var half := float(sizes.get(t["type"], 1)) * 0.5
		dx = float(t["tx"]) + half
		dy = float(t["ty"]) + half
	dx -= float(e["x"]) / m
	dy -= float(e["y"]) / m
	return ((dx * vcos - dy * vsin) - (dx * vsin + dy * vcos)) * HALF_W


## The sizes _target_dx needs (made once).
func _tgt_sizes() -> Dictionary:
	if _tgt_size.is_empty():
		for defs in [Mods.data.resources, Mods.data.buildings]:
			for k in defs:
				_tgt_size[k] = int(defs[k].get("size", 1))
	return _tgt_size


## Which way a wild animal out of its spot faces on screen: the way it runs ("ahead": what is left of
## its way on the map, tiles), or to the one it gores.
func _beast_face(e: Dictionary, ahead: Vector2) -> int:
	var f := int(e.get("face", 1))
	if _vsin == 0.0 and _vcos == 1.0:
		return f
	var dx := (iso(ahead.x, ahead.y) - iso(0, 0)).x
	if absf(dx) < 0.5:
		dx = 0.0
		var foe = sim.ents.get(int(e.get("angry", 0)))
		if foe != null and foe["k"] == "u" and sim.tick < int(e.get("calm_at", 0)):
			var to := Vector2(foe["x"] - e["ax"], foe["y"] - e["ay"]) / float(Sim.M)
			if to.length() < 0.7:                 # (as near as it runs up to)
				dx = (iso(to.x, to.y) - iso(0, 0)).x
				if absf(dx) <= TARGET_DX:
					dx = 0.0
	if dx != 0.0:
		_sface[e["id"]] = 1 if dx > 0 else -1
	return int(_sface.get(e["id"], f * _face_mul))


## Which way a unit (or animal) faces on screen: when the view is turned, to its target if it stands at
## one, else the way it was last seen moving on screen, else the map facing turned with the view.
func _face(e: Dictionary) -> int:
	var f := int(e.get("face", 1))
	if _vsin == 0.0 and _vcos == 1.0:
		return f
	if not e.has("id"):               # (a body being eaten: only where it lies is kept)
		return f * _face_mul
	var was = _prev_of(e["id"]) if e.get("k", "") == "u" else null
	var tdx := 0.0
	if was != null and AT_TARGET.has(e["st"]) and e["path"].is_empty():
		tdx = _target_dx(e, sim.ents, _tgt_sizes(), _vcos, _vsin)
	if absf(tdx) > TARGET_DX:
		_sface[e["id"]] = 1 if tdx > 0 else -1
	elif was != null:
		var a: Vector2 = was
		var dx := (iso(float(e["x"]) / Sim.M, float(e["y"]) / Sim.M) - iso(a.x / Sim.M, a.y / Sim.M)).x
		if absf(dx) > 0.05:
			_sface[e["id"]] = 1 if dx > 0 else -1
	return int(_sface.get(e["id"], f * _face_mul))


## Which way archer number i inside a tower faces on screen. It keeps no target (the tower looks for it),
## so on a turned view this goes by its last arrow: the arrows in the air know where from and where to.
## All from one tower start at its middle: its own first, then its archers', in the order they stand in.
func _tower_face(garrison: Array, i: int) -> int:
	var u: Dictionary = garrison[i]
	var id: int = u["id"]
	var at := int(u.get("act_tick", -100))
	var known: Array = _aim.get(id, [-1000, 0, 0])
	if known[0] != at and sim.tick - at <= 6:
		var later := 0            # (archers after this one who shot in the same step)
		for j in range(i + 1, garrison.size()):
			if int(garrison[j].get("act_tick", -100)) == at:
				later += 1
		for k in range(sim.shots.size() - 1, -1, -1):
			var sh: Array = sim.shots[k]
			if sh[2] < at:
				break
			if sh[2] == at and sh[0].x == u["x"] and sh[0].y == u["y"]:
				if later == 0:
					known = [at, sh[1].x - sh[0].x, sh[1].y - sh[0].y]
					_aim[id] = known
					break
				later -= 1
	if _vsin == 0.0 and _vcos == 1.0:      # (its aim is kept all the same: the view may be turned next)
		return int(u.get("face", 1))
	if known[0] == at:
		var m := float(Sim.M)
		var dx := (iso(known[1] / m, known[2] / m) - iso(0, 0)).x
		if absf(dx) > TARGET_DX:
			_sface[id] = 1 if dx > 0 else -1
	return int(_sface.get(id, int(u.get("face", 1)) * _face_mul))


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
	# (_process asks for a redraw every frame. Asking here as well drew the whole world TWICE a frame when the
	# caller runs before _process, as the benchmark's turning view and the perf tests do: Godot carries out the
	# redraws asked for in between)
	if not is_processing():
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
	var cur := Vector2(e["x"], e["y"])
	if sim.stepping:
		cur = _at_begin.get(e["id"], cur)      # (a step is under way: still showing the one before)
	var pos: Vector2 = cur
	var was = _prev_of(e["id"])
	if was != null:
		pos = (was as Vector2).lerp(cur, clampf(_disp_acc * Sim.TPS, 0.0, 1.0))
	return iso(pos.x / Sim.M, pos.y / Sim.M)


## Where this unit stood before the last step (what's drawn eases on from there), or null.
func _prev_of(id: int):
	return prev_pos.get(id)


## The game's clock for things that move between steps (arrows in flight, effects): the last finished
## step plus the part of a step gone by since.
func tick_f() -> float:
	# (_disp_acc runs 0..1 step over _disp_span steps' time: more than one when several steps were taken over together)
	return float(_disp_tick) + 1.0 + (_disp_acc * Sim.TPS - 1.0) * _disp_span


func mouse_world() -> Vector2:
	return get_global_mouse_position()


# ================================================================ camera
const EDGE_MARGIN := 16.0        # screen pixels from the window's edge where edge panning starts (CAM-1)
const EDGE_ON_HUD := 6.0          # ...and where it starts on the HUD (in the interface's own pixels), which reaches the edge itself


func _camera_input(delta: float) -> void:
	var v := Vector2.ZERO
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	if not typing:
		if Input.is_action_pressed("cam_left"): v.x -= 1
		if Input.is_action_pressed("cam_right"): v.x += 1
		if Input.is_action_pressed("cam_up"): v.y -= 1
		if Input.is_action_pressed("cam_down"): v.y += 1
	var e := edge_push()
	if e != Vector2.ZERO:
		v = (v + e).limit_length(1.0) if v != Vector2.ZERO else e
	# eased: speeds up and slows down smoothly instead of jumping between stopped and full speed
	var want := v * 700.0 * Settings.scroll_speed
	_cam_vel = _cam_vel.lerp(want, 1.0 - exp(-14.0 * delta))
	if _cam_vel.length() < 2.0 and want == Vector2.ZERO:
		_cam_vel = Vector2.ZERO
	cam.position += _cam_vel * delta / cam.zoom.x
	_clamp_camera()


## Edge panning: how hard the mouse pushes the view (0-1 each way). Starts EDGE_MARGIN pixels in and
## gets faster the closer to the edge; nothing while the window isn't focused, the mouse is outside it
## or on the HUD (but for its outermost pixels), or the map is being dragged with the middle button.
func edge_push() -> Vector2:
	var vp := get_viewport()
	if vp == null or not Settings.edge_scroll or not DisplayServer.window_is_focused() or not _mouse_in_window \
			or _pan_drag:
		return Vector2.ZERO
	# not while the mouse is on the HUD (the resource bar along the top, the panels, the minimap):
	# pointing at those mustn't move the map. Right against the edge of the screen it still pans.
	var all := vp.get_visible_rect()
	var m := vp.get_mouse_position()
	if vp.gui_get_hovered_control() != null and all.grow(-EDGE_ON_HUD).has_point(m):
		return Vector2.ZERO
	return edge_push_at(m, all.size)


func edge_push_at(m: Vector2, sz: Vector2) -> Vector2:
	if m.x < 0 or m.y < 0 or m.x > sz.x or m.y > sz.y:
		return Vector2.ZERO
	var mg := EDGE_MARGIN / get_tree().root.content_scale_factor
	return Vector2(_ramp(sz.x - m.x, mg) - _ramp(m.x, mg), _ramp(sz.y - m.y, mg) - _ramp(m.y, mg))


func _ramp(d: float, mg: float) -> float:
	if d >= mg:
		return 0.0
	return lerpf(0.3, 1.0, clampf(1.0 - d / mg, 0.0, 1.0))


## Zoom so the spot under the mouse stays under the mouse (CAM-2).
func zoom_at(new_level: float, mouse: Vector2) -> void:
	if cam == null:
		zoom_level = new_level
		return
	var off := mouse - get_viewport().get_visible_rect().size / 2.0
	var before := off / cam.zoom
	zoom_level = new_level
	_apply_zoom()
	cam.position += before - off / cam.zoom
	_clamp_camera()


## The view kept over the map (its four corners, wherever the view has turned them).
func _clamp_camera() -> void:
	var cs := [iso(0, 0), iso(sim.N, 0), iso(sim.N, sim.N), iso(0, sim.N)]
	var lo := Vector2(minf(minf(cs[0].x, cs[1].x), minf(cs[2].x, cs[3].x)), minf(minf(cs[0].y, cs[1].y), minf(cs[2].y, cs[3].y)))
	var hi := Vector2(maxf(maxf(cs[0].x, cs[1].x), maxf(cs[2].x, cs[3].x)), maxf(maxf(cs[0].y, cs[1].y), maxf(cs[2].y, cs[3].y)))
	cam.position.x = clampf(cam.position.x, lo.x, hi.x)
	cam.position.y = clampf(cam.position.y, lo.y, hi.y)
