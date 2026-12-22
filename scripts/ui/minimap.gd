extends Control
## The map: the small one in the corner and the full-screen one share this code.
## Diamond-shaped: terrain, resources, everyone's units and buildings, the camera view, and grey
## over ground you haven't explored yet (see vision.gd). Enemy units only show while in sight.
##
## Small map: click to open the full map; right-click to send selected units there.
## Full map: click to move the camera there (and close it); right-click to send selected units.

var game  # game.gd
var big := false
var _accum := 0.0

signal want_big
signal want_close


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = "" if big else "Click: open the full map (%s)\nRight-click: send the selected units there" % Settings.key_name("toggle_map")


## Map tile (x, y) -> point on this control (the diamond fits the control, centred).
func _frame() -> Rect2:
	# keep the map's 2:1 shape however the control is sized
	var w := size.x
	var h := size.y
	if w > h * 2.0:
		w = h * 2.0
	else:
		h = w / 2.0
	return Rect2((size - Vector2(w, h)) / 2.0, Vector2(w, h))


func tile_to_local(x: float, y: float) -> Vector2:
	var n: float = game.sim.N
	var f := _frame()
	return f.position + Vector2((x - y + n) / (2.0 * n) * f.size.x, (x + y) / (2.0 * n) * f.size.y)


func local_to_tile(p: Vector2) -> Vector2:
	var n: float = game.sim.N
	var f := _frame()
	var q := p - f.position
	var a := q.x / f.size.x * 2.0 * n - n   # x - y
	var b := q.y / f.size.y * 2.0 * n       # x + y
	return Vector2((a + b) / 2.0, (b - a) / 2.0)


const SPLIT_AT := 1500      # this many units and buildings or more: gone through over two frames
func _process(delta: float) -> void:
	if game == null or game.sim == null or not is_visible_in_tree():
		return
	_accum += delta
	var every: float = [1.0, 0.3, 0.1][clampi(int(Settings.get_v("minimap_rate")), 0, 2)]
	var n: int = game.sim.active.size()
	# view_threads (only with multi_core: see vision.gd): the going-through on a worker thread, taken
	# a frame or a few later; the drawing then uses the last result taken
	# (and always with multi_core when the library is there: it only reads, and the units' tables come from another core)
	_threaded = game.back != null and game.vision != null and (Settings.get_v("view_threads") or _nat_can())
	if _job >= 0 and not game.just_landed() and WorkerThreadPool.is_task_completed(_job):
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		_take_job()
	if _threaded or _job >= 0:
		if _job < 0 and _accum > (minf(every, 0.12) if big else every) and game.may_run("minimap"):
			_accum = 0.0
			var _t0 := Time.get_ticks_usec()
			_start_job()
			if not big:
				game._perf("minimap", _t0)
		return
	if _pre_phase == 1:
		if not game.may_run("minimap"):
			return
		# (the second half of a big map's things, the frame after the first; then it is drawn)
		var _t1 := Time.get_ticks_usec()
		_gather(n / 2, n, _pre_dots, _pre_blds)
		_pre_phase = 0
		_pre_ready = true
		queue_redraw()
		if not big:
			game._perf("minimap", _t1)
	elif _accum > (minf(every, 0.12) if big else every) and game.may_run("minimap"):
		_accum = 0.0
		var _tn := Time.get_ticks_usec()
		if game.vision != null and _nat_shapes():
			queue_redraw()
			if not big:
				game._perf("minimap", _tn)
		elif n >= SPLIT_AT and game.vision != null:
			var _t0 := Time.get_ticks_usec()
			_pre_dots = {}
			_pre_blds = []
			_gpu = Settings.get_v("gpu_minimap_fog")
			if _gpu:
				_px_begin()
			_gather(0, n / 2, _pre_dots, _pre_blds)
			_pre_phase = 1
			if not big:
				game._perf("minimap", _t0)
		else:
			queue_redraw()


## The buildings and dots of the whole map worked out in one go by the library (native/bd_sim/src/view.rs), as the
## triangles of the very rectangles _draw_inner would draw one by one: one order to the graphics card.
## (Not with gpu_minimap_fog, which has a picture of its own.) False: it can't.
var _shapes: Array = []            # [points, colours, corners, the frame they are for]
var _shape_in := {}                # what a helper core is making them from


func _nat_can() -> bool:
	return game.vision != null and game.vision._nv != null and not Settings.get_v("gpu_minimap_fog")


func _nat_shapes() -> bool:
	_shapes = []
	if not _nat_can():
		return false
	var job := _shape_job()
	if game.vision._nv.map_shapes(job) != true:
		return false
	_shapes = [job["pts"], job["colors"], job["idx"], job["f"]]
	_pre_ready = true
	return true


static func _shape_run(job: Dictionary, nat) -> void:
	job["ok"] = nat.map_shapes(job)


func _shape_job() -> Dictionary:
	var v: Vision = game.vision
	var sim: Sim = game.sim
	var f := _frame()
	var cols := PackedColorArray()
	var light := PackedColorArray()
	var friends: Array = []
	for o in sim.players.size():
		var c: Color = Mods.team_color(o)
		cols.append(c)
		light.append(c.lightened(0.2))
		friends.append(v.is_friend(o))
	var bsize := {}
	var bdefs: Dictionary = sim.D["buildings"]
	for ty in bdefs:
		bsize[ty] = int(bdefs[ty].get("size", 1))
	return {"ents": sim.ents, "active": sim.active, "f": f, "unit_px": 3.0 if not big else maxf(3.0, f.size.x / sim.N * 0.9),
		"cols": cols, "light": light, "edge": Color8(30, 20, 14), "friends": friends, "bsize": bsize, "n": sim.N,
		"all": v.reveal_all, "keep": v.keep_units, "explored": v.explored, "seen": v.seen, "cells": v.cells}


## The units and buildings in sim.active[i0..i1) as the map shows them: one dot a spot for units
## (dots: spot -> owner), a record a building (blds: [x, y, half width, owner]).
## (Each player's colour and side is looked up once, and the sums are done here in the loop instead
## of through helper calls: this runs for thousands of things, several times a second.)
var _pre_dots := {}
var _pre_blds: Array = []
var _pre_ready := false
var _pre_phase := 0
## gpu_minimap_fog: the dots go into a pixel grid (one pixel a dot, a packed RGBA colour), drawn as one texture
var _gpu := false
var _px := PackedInt32Array()
var _px_w := 0
var _px_h := 0
var _px_img: Image
var _px_tex: ImageTexture
var _px_cols := PackedInt32Array()
func _px_begin() -> void:
	var f := _frame()
	var unit_px := 3.0 if not big else maxf(3.0, f.size.x / game.sim.N * 0.9)
	var w := int(size.x / unit_px) + 2
	var h := int(size.y / unit_px) + 2
	if w != _px_w or h != _px_h:
		_px_w = w
		_px_h = h
		_px = PackedInt32Array()
		_px.resize(w * h)
		_px_img = null
		_px_tex = null
	else:
		_px.fill(0)
	_px_cols = PackedInt32Array()
	for o in game.sim.players.size():
		var c: Color = Mods.team_color(o).lightened(0.2)
		_px_cols.append(c.r8 | (c.g8 << 8) | (c.b8 << 16) | (255 << 24))


func _gather(i0: int, i1: int, dots: Dictionary, blds: Array) -> void:
	var sim: Sim = game.sim
	var gpu := _gpu
	var pw := _px_w
	var ph := _px_h
	var v: Vision = game.vision
	var f := _frame()
	var unit_px := 3.0 if not big else maxf(3.0, f.size.x / sim.N * 0.9)
	var np: int = sim.players.size()
	var friends: Array = []
	for o in np:
		friends.append(v.is_friend(o))
	var ents: Dictionary = sim.ents
	var act: Array = sim.active
	var n_map: int = sim.N
	var nf := float(n_map)
	var sx := f.size.x / (2.0 * nf)
	var sy := f.size.y / (2.0 * nf)
	var ox := f.position.x + nf * sx
	var oy := f.position.y
	var m := float(Sim.M)
	var all: bool = v.reveal_all
	var keep: bool = v.keep_units
	var explored: PackedByteArray = v.explored
	var seen: PackedByteArray = v.seen
	var cells: int = v.cells
	var cell: int = Vision.CELL
	var tile_px := f.size.x / nf
	for i in range(i0, mini(i1, act.size())):
		var e = ents.get(act[i])
		if e == null:
			continue
		var o: int = e["owner"]
		if o < 0:
			continue
		if e["k"] == "b":
			# enemy buildings: once you've seen where they stand
			if not friends[o] and not v.building_known(e):
				continue
			var n := sim.size_of(e)
			var bx: float = e["tx"] + n / 2.0
			var by: float = e["ty"] + n / 2.0
			blds.append([ox + (bx - by) * sx, oy + (bx + by) * sy, tile_px * n * 0.5 + 1.0, o])
		else:
			var ux: float = e["x"] / m
			var uy: float = e["y"] / m
			# enemy units: where you've explored, or only while in sight (lobby "Fog of war")
			if not all and not friends[o]:
				var tx := int(ux)
				var ty := int(uy)
				if tx < 0 or ty < 0 or tx >= n_map or ty >= n_map:
					continue
				if keep:
					if explored[ty * n_map + tx] != 1:
						continue
				elif seen[(ty / cell) * cells + tx / cell] != 1:
					continue
			var kx := int((ox + (ux - uy) * sx) / unit_px)
			var ky := int((oy + (ux + uy) * sy) / unit_px)
			if gpu:
				# (the same spot as the old path's dot, first owner kept: one pixel of the grid)
				if kx >= 0 and ky >= 0 and kx < pw and ky < ph:
					var pi := ky * pw + kx
					if _px[pi] == 0:
						_px[pi] = _px_cols[o]
				continue
			var key := kx * 8192 + ky
			if not dots.has(key):
				dots[key] = o


var _threaded := false
var _job := -1
var _job_out := {}


func _exit_tree() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		_job_out = {}


## (main thread) Everything the worker reads, taken now: the drawing copy's ents/active (replaced, never
## changed, by Sim.adopt), copies of the fog arrays, and the sums of where things go on this control.
func _start_job() -> void:
	if _nat_can():
		_shape_in = _shape_job()
		_job = WorkerThreadPool.add_task(_shape_run.bind(_shape_in, game.vision._nv_aside), false, "minimap")
		return
	var sim: Sim = game.sim
	var v: Vision = game.vision
	var gpu: bool = Settings.get_v("gpu_minimap_fog")
	var f := _frame()
	var unit_px := 3.0 if not big else maxf(3.0, f.size.x / sim.N * 0.9)
	var cols := PackedInt32Array()
	var friends: Array = []
	for o in sim.players.size():
		var c: Color = Mods.team_color(o).lightened(0.2)
		cols.append(c.r8 | (c.g8 << 8) | (c.b8 << 16) | (255 << 24))
		friends.append(v.is_friend(o))
	var bsize := {}
	var bdefs: Dictionary = sim.D["buildings"]
	for ty in bdefs:
		bsize[ty] = int(bdefs[ty].get("size", 1))
	var job := {"ents": sim.ents, "active": sim.active, "gpu": gpu, "f": f, "unit_px": unit_px, "cols": cols,
		"friends": friends, "bsize": bsize, "n": sim.N, "m": float(Sim.M), "all": v.reveal_all, "keep": v.keep_units,
		"explored": v.explored.duplicate(), "seen": v.seen.duplicate(), "cells": v.cells,
		"pw": int(size.x / unit_px) + 2, "ph": int(size.y / unit_px) + 2}
	_job_out = {}
	_job = WorkerThreadPool.add_task(_gather_job.bind(job, _job_out), false, "minimap")


## (main thread) The worker's result becomes what is drawn.
func _take_job() -> void:
	if not _shape_in.is_empty():
		var job := _shape_in
		_shape_in = {}
		if job.get("ok", false) == true:
			_shapes = [job["pts"], job["colors"], job["idx"], job["f"]]
			_pre_ready = true
			queue_redraw()
		game._drop_later([job])
		return
	var out := _job_out
	_job_out = {}
	if not out.has("dots"):
		return
	_pre_dots = out["dots"]
	_pre_blds = out["blds"]
	_gpu = out["gpu"]
	if _gpu:
		if out["pw"] != _px_w or out["ph"] != _px_h:
			_px_w = out["pw"]
			_px_h = out["ph"]
			_px_img = null
			_px_tex = null
		_px = out["px"]
	_pre_ready = true
	queue_redraw()


static func _expl(explored: PackedByteArray, n: int, x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < n and y < n and explored[y * n + x] == 1


## (worker thread) The same as _gather over all of sim.active, reading only the job's own references.
static func _gather_job(job: Dictionary, out: Dictionary) -> void:
	var ents: Dictionary = job["ents"]
	var act: Array = job["active"]
	var gpu: bool = job["gpu"]
	var f: Rect2 = job["f"]
	var unit_px: float = job["unit_px"]
	var cols: PackedInt32Array = job["cols"]
	var friends: Array = job["friends"]
	var bsize: Dictionary = job["bsize"]
	var n_map: int = job["n"]
	var m: float = job["m"]
	var all: bool = job["all"]
	var keep: bool = job["keep"]
	var explored: PackedByteArray = job["explored"]
	var seen: PackedByteArray = job["seen"]
	var cells: int = job["cells"]
	var pw: int = job["pw"]
	var ph: int = job["ph"]
	var cell: int = Vision.CELL
	var px := PackedInt32Array()
	if gpu:
		px.resize(pw * ph)
	var dots := {}
	var blds: Array = []
	var nf := float(n_map)
	var sx := f.size.x / (2.0 * nf)
	var sy := f.size.y / (2.0 * nf)
	var ox := f.position.x + nf * sx
	var oy := f.position.y
	var tile_px := f.size.x / nf
	var np := friends.size()
	# (declared types only: the small map's worker and the big one's may both be in here, see _copy_ents in sim.gd)
	for id in act:
		var ev = ents.get(id)
		if not (ev is Dictionary):
			continue
		var e: Dictionary = ev
		var ek: String = e["k"]
		var o: int = e["owner"]
		if o < 0 or o >= np:
			continue
		var friend: bool = friends[o]
		if ek == "b":
			var n: int = bsize.get(e["type"], 1)
			if not all and not friend:
				# (Vision.building_known: its middle or a corner explored)
				# (no shared array literal looped over here: each corner checked by hand)
				var k := n - 1
				var x0: int = e["tx"]
				var y0: int = e["ty"]
				if not (_expl(explored, n_map, x0 + k / 2, y0 + k / 2) or _expl(explored, n_map, x0, y0) \
						or _expl(explored, n_map, x0 + k, y0) or _expl(explored, n_map, x0, y0 + k) or _expl(explored, n_map, x0 + k, y0 + k)):
					continue
			var bx := float(e["tx"]) + n / 2.0
			var by := float(e["ty"]) + n / 2.0
			blds.append([ox + (bx - by) * sx, oy + (bx + by) * sy, tile_px * n * 0.5 + 1.0, o])
		elif ek == "u":
			var ux := float(e["x"]) / m
			var uy := float(e["y"]) / m
			if not all and not friend:
				var tx := int(ux)
				var ty := int(uy)
				if tx < 0 or ty < 0 or tx >= n_map or ty >= n_map:
					continue
				if keep:
					if explored[ty * n_map + tx] != 1:
						continue
				elif seen[(ty / cell) * cells + tx / cell] != 1:
					continue
			var kx := int((ox + (ux - uy) * sx) / unit_px)
			var ky := int((oy + (ux + uy) * sy) / unit_px)
			if gpu:
				if kx >= 0 and ky >= 0 and kx < pw and ky < ph:
					var pi := ky * pw + kx
					if px[pi] == 0:
						px[pi] = cols[o]
				continue
			var key := kx * 8192 + ky
			if not dots.has(key):
				dots[key] = o
	out["dots"] = dots
	out["blds"] = blds
	out["gpu"] = gpu
	out["px"] = px
	out["pw"] = pw
	out["ph"] = ph


func _draw() -> void:
	if game == null or game.sim == null or game.vision == null:
		return
	var _t0 := Time.get_ticks_usec()
	_draw_inner()
	if not big:
		game._perf("minimap", _t0)


func _draw_inner() -> void:
	var sim: Sim = game.sim
	var v: Vision = game.vision
	var f := _frame()
	if big:
		draw_rect(Rect2(Vector2.ZERO, size), Color8(22, 16, 12))
	draw_texture_rect(v.base_tex, f, false)
	var unit_px := 3.0 if not big else maxf(3.0, f.size.x / sim.N * 0.9)
	# ruins: a stone-grey diamond, ringed in the colour of whoever holds it (once explored)
	for id in sim.ruins:
		var r: Dictionary = sim.ents.get(id, {})
		if r.is_empty() or not v.is_explored(r.tx, r.ty):
			continue
		var c := tile_to_local(r.tx + 1.0, r.ty + 1.0)
		var k := 4.0 if not big else 7.0
		var pts := PackedVector2Array([c + Vector2(0, -k * 0.75), c + Vector2(k, 0), c + Vector2(0, k * 0.75), c + Vector2(-k, 0)])
		draw_colored_polygon(pts, Color8(220, 212, 190))
		var cl := int(r.get("claim", -1))
		pts.append(pts[0])
		draw_polyline(pts, Mods.team_color(cl) if cl >= 0 else Color8(60, 50, 40), 1.0)
	# units: one dot per spot on the map (thousands of soldiers in a crowd would be thousands of
	# overlapping dots otherwise)
	# With thousands of things the going-through is done ahead of the drawing, half one frame and half
	# the next (_process), so no single frame carries all of it; otherwise it is done here.
	if _nat_can():
		if _shapes.is_empty() or _shapes[3] != f or (not _threaded and not _pre_ready):
			_nat_shapes()
	else:
		_shapes = []
	if not _shapes.is_empty():
		_pre_dots = {}
		_pre_blds = []
		_gpu = false
		if not (_shapes[2] as PackedInt32Array).is_empty():
			RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _shapes[2], _shapes[0], _shapes[1])
	elif not _pre_ready and not _threaded:
		_pre_dots = {}
		_pre_blds = []
		_gpu = Settings.get_v("gpu_minimap_fog")
		if _gpu:
			_px_begin()
		_gather(0, sim.active.size(), _pre_dots, _pre_blds)
	if not _threaded:
		_pre_ready = false
	var np: int = sim.players.size()
	var edge := Color8(30, 20, 14)
	for b in _pre_blds:
		var s: float = b[2]
		draw_rect(Rect2(b[0] - s - 1, b[1] - s / 2.0 - 1, s * 2 + 2, s + 2), edge)
	var cols: Array = []
	var light: Array = []
	for o in np:
		cols.append(Mods.team_color(o))
		light.append((cols[o] as Color).lightened(0.2))
	for b in _pre_blds:
		var s: float = b[2]
		draw_rect(Rect2(b[0] - s, b[1] - s / 2.0, s * 2, s), cols[b[3]])
	if _gpu:
		# all the dots in one picture (one draw call), its pixels unit_px across
		var bytes := _px.to_byte_array()
		if _px_img == null:
			_px_img = Image.create_from_data(_px_w, _px_h, false, Image.FORMAT_RGBA8, bytes)
			_px_tex = ImageTexture.create_from_image(_px_img)
		else:
			_px_img.set_data(_px_w, _px_h, false, Image.FORMAT_RGBA8, bytes)
			_px_tex.update(_px_img)
		draw_texture_rect(_px_tex, Rect2(Vector2.ZERO, Vector2(_px_w, _px_h) * unit_px), false)
	var dot := Vector2(unit_px, unit_px)
	for key in _pre_dots:
		draw_rect(Rect2(Vector2((key / 8192) * unit_px, (key % 8192) * unit_px), dot), light[_pre_dots[key]])
	# grey over what you haven't explored
	if not v.reveal_all:
		draw_texture_rect(v.fog_tex, f, false)
	# camera view
	var cam: Camera2D = game.cam
	var vp: Vector2 = game.get_viewport_rect().size / cam.zoom
	var corners := [cam.position - vp / 2, cam.position + Vector2(vp.x, -vp.y) / 2, cam.position + vp / 2, cam.position + Vector2(-vp.x, vp.y) / 2]
	var pts2 := PackedVector2Array()
	for c in corners:
		var t: Vector2 = game.world_to_tile(c)
		pts2.append(tile_to_local(t.x, t.y))
	pts2.append(pts2[0])
	draw_polyline(pts2, Color8(250, 230, 170), 1.0 if not big else 2.0)
	if big:
		var fnt := UITheme.font()
		var txt := "Explored: %d%%     Click: go there     Right-click: send selected units     %s / Esc: close" % [
			int(round(v.explored_fraction() * 100)), Settings.key_name("toggle_map")]
		draw_string(fnt, Vector2(16, size.y - 14), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color8(240, 224, 190))


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev["button_index"] == MOUSE_BUTTON_LEFT and ev["pressed"]:
		if big:
			_jump(ev["position"])
			want_close.emit()
		else:
			want_big.emit()
		accept_event()
	elif ev is InputEventMouseButton and ev["button_index"] == MOUSE_BUTTON_RIGHT and ev["pressed"]:
		# right-click sends selected units there
		var t := local_to_tile(ev["position"])
		var ids: Array = game._my_selected_units()
		if ids.size() > 0 and game.sim.inb(floori(t.x), floori(t.y)):
			game.send({"t": "move", "ids": ids, "x": floori(t.x), "y": floori(t.y)})
			Sfx.play("ui_command")
		accept_event()


func _jump(p: Vector2) -> void:
	var t := local_to_tile(p)
	t.x = clampf(t.x, 0, game.sim.N)
	t.y = clampf(t.y, 0, game.sim.N)
	game.cam.position = game.iso(t.x, t.y)
