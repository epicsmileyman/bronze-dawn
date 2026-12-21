extends CanvasLayer
## The first moments of a game, behind a plain cover: everything the graphics card meets for the first time
## is drawn once now, so the frames the player sees don't stop for it. On a new install (or after an update
## of the game or the graphics driver) each shader is compiled at its first drawing: frames of 65-135 ms
## all through the first minutes (v1.38 benchmark, first pass). Later starts find them in the shader cache
## and this takes some twenty quick frames.
##   - Probe: each kind of drawing order (lines, shapes, pictures, text, meshes, instanced meshes) with each
##     of the game's materials, the falling snow's, the roads' and the scenery's included
##   - pictures read from disk or painted when first needed: the seasons' ground details, blood, dots
##   - the static meshes and the buildings' first shadows, made at a quicker pace than in play
##   - the view itself turned and zoomed out for a few frames (the ground's water, the pictures' other angles)
## Only the drawing is touched: the game (and an online game's clock) runs on underneath. LIMIT_MS at most.
## Off in tests (they take pictures in the first second): BD_WARM=1 / 0 turns it on or off by hand.

const LIMIT_MS := 8000
const TURNS := [0.05, 0.1, 0.3, 0.55, 0.75, 0.95, 1.2, 1.4, 1.95, 2.6]   # view angles drawn (every fourth zoomed out)
var game
var _i := 0
var _turn := -1                        # which of TURNS comes next (-1: not begun)
var _t0 := 0
var _zoom := 0.0
var _angle := 0.0
var _target := 0.0
var _cam := Vector2.ZERO
var _probes: Array = []


static func wanted(tree: SceneTree) -> bool:
	var want := OS.get_environment("BD_WARM")
	if want != "":
		return want != "0"
	if DisplayServer.get_name() == "headless":
		return false
	return tree.current_scene == null or not tree.current_scene.scene_file_path.begins_with("res://tests/")


## Everything the game draws with, once: `what` picks the material the orders are drawn under.
class Probe extends Node2D:
	var game
	var what := ""

	func _draw() -> void:
		var dot: Texture2D = game._dot_tex()
		match what:
			"weather":
				var m: ArrayMesh = game._gw_build([[0, 2], [1, 2], [2, 2], [3, 2]])
				draw_mesh(m, dot)
				draw_mesh(m, null)
				set_meta("mesh", m)      # (kept until the frame is drawn)
				return
			"roads":
				RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), PackedInt32Array(),
					PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]), PackedColorArray([Color.WHITE]))
				return
			"scenery":
				draw_texture_rect_region(dot, Rect2(0, 0, 8, 8), Rect2(0, 0, 8, 8))
				return
		var tri := PackedVector2Array([Vector2(0, 0), Vector2(20, 0), Vector2(10, 12)])
		var c := Color(0.5, 0.6, 0.4, 0.5)
		draw_line(Vector2.ZERO, Vector2(20, 5), c, 1.0)
		draw_line(Vector2.ZERO, Vector2(20, 5), c)
		draw_polyline(tri, c, 1.5)
		draw_polyline(tri, c)
		draw_multiline_colors(tri + PackedVector2Array([Vector2(3, 3)]), PackedColorArray([c, c]), 1.0)
		draw_colored_polygon(tri, c)
		draw_primitive(tri, PackedColorArray([c, c, c]), PackedVector2Array())
		draw_circle(Vector2(5, 5), 4.0, c)
		draw_arc(Vector2(5, 5), 6.0, 0, TAU, 12, c, 1.0)
		draw_rect(Rect2(0, 0, 10, 10), c)
		draw_rect(Rect2(0, 0, 10, 10), c, false, 1.0)
		game._thick_lines(self, PackedVector2Array([Vector2.ZERO, Vector2(9, 9)]), PackedColorArray([c]), 1.0)
		draw_texture(dot, Vector2.ZERO, c)
		draw_texture_rect_region(dot, Rect2(0, 0, 8, 8), Rect2(0, 0, 8, 8), Color(2.5, 2.2, 2.1, 0.5))    # (a team colour, half faded: TEAM_SHADER)
		draw_set_transform(Vector2(4, 4), 0.5, Vector2.ONE)
		draw_texture(dot, Vector2.ZERO)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		for f in [UITheme.font(), UITheme.bold_font()]:
			for size in [12, 14, 16]:
				draw_string_outline(f, Vector2(0, 12), "0123456789", HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, c)
				draw_string(f, Vector2(0, 12), "0123456789?+-:/", HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)
		draw_style_box(UITheme.panel_style(), Rect2(0, 0, 100, 60))
		var box := StyleBoxFlat.new()
		box.set_corner_radius_all(3)
		box.set_border_width_all(1)
		draw_style_box(box, Rect2(0, 0, 40, 30))
		# (one instance of each kind a mesh of the units and static things holds: see _gu_shader_code)
		var mm: MultiMesh = game._gu_new_mm()
		var buf := PackedFloat32Array()
		for k in [3, 4, 5, 6, 7, 8]:
			buf.append_array(PackedFloat32Array([16, 0, 0, 0, 0, 16, 0, 0, 0.1, 0.1, 0.1, k / 8.0, 0, 0, 1, 1]))
		buf.append_array(PackedFloat32Array([16, 0, 0, 0, 0, 16, 0, 0, 0.5, 0.5, 0.5, 1, 1, -4096, 8, 8]))
		game._gu_fill(mm, buf)
		draw_multimesh(mm, dot)
		set_meta("mm", mm)               # (kept until the frame is drawn)


func setup(g) -> void:
	game = g
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000             # (after the game's own look at the view this frame)
	var cover := ColorRect.new()
	cover.color = Color(0.09, 0.07, 0.055)
	cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(cover)
	var l := UITheme.title("Getting the game ready...", 28)
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cover.add_child(l)
	_t0 = Time.get_ticks_msec()
	_zoom = game.zoom_level
	_angle = game.view_angle
	_target = game.view_target


func _probe(what: String, mat: Material) -> void:
	var p := Probe.new()
	p.game = game
	p.what = what
	p.position = game.cam.position
	if what == "world":
		p.use_parent_material = true
	else:
		p.material = mat
	game.add_child(p)
	_probes.append(p)


func _view(angle: float, zoom: float) -> void:
	game.zoom_level = zoom
	game._apply_zoom()
	game.view_target = angle
	if game.view_angle != angle:
		game.set_view_angle(angle)


func _process(_delta: float) -> void:
	if not is_instance_valid(game) or game.sim == null:
		return
	if Time.get_ticks_msec() - _t0 > LIMIT_MS:
		_done()
		return
	_i += 1
	match _i:
		1:
			return                         # (the game's own first frame: makes its layers and materials)
		2:
			_probe("plain", null)
			_probe("world", null)
			_probe("weather", game._gw_material())
			if game._road_layer != null:
				_probe("roads", game._road_layer._mat)
			if game._static_layer != null and game._static_layer._mat != null:
				_probe("scenery", game._static_layer._mat)
			return
		3:
			for kind in ["snow", "leaves", "flowers", "dry"]:
				game._load_details(kind)
			game._shadow_tex()
			game._gu_white()
			for v in 8:
				game._blood_pool(v, 1.2)
			return
	# (the static meshes and the buildings' shadows made first, quicker than in play: see _gs_update)
	if _turn < 0:
		if game._gs_redo or not game._gs_pending.is_empty():
			return
		_turn = 0
		_cam = game.cam.position
	if _turn < TURNS.size():
		_view(TURNS[_turn], 1.0 if _turn % 4 != 3 else 0.6)
		_turn += 1
	elif _turn == TURNS.size():
		_back()
		_turn += 1
	elif not game._gs_redo and game._gs_pending.is_empty():
		_done()


## The view as the player left it.
func _back() -> void:
	_view(_angle, _zoom)
	game.view_target = _target
	game.cam.position = _cam
	game._turned_ms = -100000               # (not turning any more)
	for p in _probes:
		p.queue_free()
	_probes.clear()


func _done() -> void:
	if _turn >= 0 and _turn <= TURNS.size():
		_back()                            # (out of time in the middle)
	for p in _probes:
		p.queue_free()
	game.warming = false
	queue_free()
