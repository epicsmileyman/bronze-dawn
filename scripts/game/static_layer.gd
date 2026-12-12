extends Node2D
## "gpu_static" setting: the snow tint, roads/trodden ground and the scenery (grass tufts, flowers,
## bushes) drawn once into cached canvas items under the world, instead of by script every frame.
## A chunk is only redrawn when what it shows changed (buildings placed or gone, worn ground, the
## season, the zoom detail level); Godot re-sends the cached drawing each frame and leaves out chunks
## off screen. The view's angle is NOT baked in: every vertex is stored as "tile number * 1024 + offset in
## screen pixels" and the PLACE shader puts the tile where the view angle of the moment has it (the
## game's iso()), so the layers stay cached while the view turns (upright scenery keeps upright, roads
## keep their 2:1 blobs and screen-wide lines, as the old per-frame drawing has them at any angle). The grass's wind sway is a tiny shader on the chunks (both frames are
## cached, the shader shows the one the old path would pick). After a change of season or zoom detail
## the chunks are redrawn a few a frame, nearest the view first; until the ones on screen are
## done, refresh() returns false and the game draws the old way that frame.

const CHUNK := 32

var game                     # the game node (scripts/game/game.gd)
var snow: Node2D
var roads: Node2D
var chunks := {}             # Vector2i -> Chunk
var _key := ""
var _tick := -1
var _occ_copy := PackedInt32Array()
var _worn_copy := PackedByteArray()
var _sig := {}               # Vector2i -> int
var _roads_n := -1
var _wear_h := 0
var _roads_tick := -1000
var _pending: Array = []     # chunks still to redraw after a rebuild (nearest the view first)
var _mat: ShaderMaterial
const PER_FRAME := 2         # chunks off screen redrawn a frame while catching up
const ON_SCREEN_PER_FRAME := 3   # chunks on screen redrawn a frame (more: the old path draws meanwhile)
const FAKE := 1024.0          # a vertex is (tile number) * FAKE + (offset from the tile's middle on screen, px)
const PLACE := """
uniform vec2 vrot = vec2(1.0, 0.0);      // the view's turn (cos, sin)
uniform float mid = 32.0;                // the map's middle (tiles)
uniform float sc = 1.0;                  // roads: a tile's width on screen now / at angle 0
uniform vec2 perp0 = vec2(0.0);          // roads: across a link along (1,0), (0,1), (1,1), (1,-1) on screen
uniform vec2 perp1 = vec2(0.0);
uniform vec2 perp2 = vec2(0.0);
uniform vec2 perp3 = vec2(0.0);
vec2 place(vec2 v) {
	vec2 cell = floor(v / 1024.0 + 0.5);
	vec2 off = v - cell * 1024.0;
	vec2 d = cell + 0.5 - vec2(mid);
	vec2 tt = vec2(mid + d.x * vrot.x - d.y * vrot.y, mid + d.x * vrot.y + d.y * vrot.x);
	vec2 at = vec2((tt.x - tt.y) * HALF_W, (tt.x + tt.y) * HALF_H);
	if (off.x > 60.0) {
		// a road link's corner: off.x says which way the link runs, off.y how far across it
		int k = int(floor((off.x - 75.0) / 50.0));
		vec2 p = k == 0 ? perp0 : (k == 1 ? perp1 : (k == 2 ? perp2 : perp3));
		return at + p * off.y * sc;
	}
	return at + off * sc;
}
"""
const ROAD_SHADER := """
shader_type canvas_item;
PLACE
void vertex() {
	VERTEX = place(VERTEX);
}
"""
const SWAY_SHADER := """
shader_type canvas_item;
uniform float t;
varying float ph;
varying float mode;
PLACE
void vertex() {
	ph = COLOR.r * 6.2831853;
	mode = COLOR.g;
	COLOR = vec4(1.0);
	VERTEX = place(VERTEX);
}
void fragment() {
	if (mode > 0.25) {
		bool gust = sin(t * 1.6 - ph) > 0.35;
		if ((mode > 0.75) != gust) {
			discard;
		}
	}
}
"""
## (timing: the cached layers' own script work in a frame, the worst frame printed when over 2 ms)
static var _cost_frame := -1
static var _cost_us := 0
static var _cost_parts := {}
static var worst_us := 0


static func note(t0: int, what: String) -> void:
	var f := Engine.get_process_frames()
	if f != _cost_frame:
		if _cost_us > worst_us:
			worst_us = _cost_us
			if worst_us > 2000:
				var parts := ""
				for k in _cost_parts:
					parts += "%s %.2f  " % [k, _cost_parts[k] / 1000.0]
				print("STATIC_LAYER worst frame so far: %.2f ms (%s)" % [worst_us / 1000.0, parts])
		_cost_frame = f
		_cost_us = 0
		_cost_parts = {}
	var us := Time.get_ticks_usec() - t0
	if what != "step-check":      # (a part of "refresh")
		_cost_us += us
	_cost_parts[what] = _cost_parts.get(what, 0) + us


## The snow tint: exactly the old path's rect (the view grown by 300, colour and alpha in the drawing
## itself), redrawn only when the view or the amount changed. (Not a huge fixed rect with a per-frame
## modulate: coordinates of millions lost precision / were clipped and the modulate was applied
## differently on a real graphics card's driver than on the software renderer.)
class Snow extends Node2D:
	var r := Rect2()
	var a := 0.0

	func _draw() -> void:
		if a > 0.0:
			draw_rect(r, Color(0.94, 0.97, 1.0, a))


class Roads extends Node2D:
	var game
	const ROAD_EDGE := Color(0.47, 0.36, 0.24, 0.85)     # (as in game_fx.gd)
	const ROAD_MID := Color(0.66, 0.53, 0.37, 0.9)

	func _draw() -> void:
		var _t0 := Time.get_ticks_usec()
		_draw_roads()
		get_parent().note(_t0, "roads")

	## The old path's shapes (game_fx.gd _draw_roads), as triangles in "tile * FAKE + offset" for the
	## PLACE shader: a blob is Godot's own draw_circle (64 slices, squashed 2:1), a link draw_line's quad.
	func _draw_roads() -> void:
		var sim = game.sim
		if sim == null or sim.wear.is_empty():
			return
		var n: int = sim.N
		var unit: float = Vector2(game.HALF_W, game.HALF_H).length()      # (at angle 0: the shader scales it)
		var edge: Color = ROAD_EDGE
		var ci := get_canvas_item()
		var pts := PackedVector2Array()
		var cols := PackedColorArray()
		var one := PackedColorArray()
		one.resize(192)
		var rw := unit * 0.3
		for i in sim.wear:
			if sim.roads.has(i):
				continue
			var w: int = sim.wear[i]
			if w < Sim.ROAD_AT / 3:
				continue
			pts.append_array(Transform2D(0.0, Vector2(rw, rw * 0.5), 0.0, Vector2(i % n, i / n) * FAKE) * _circle())
			one.fill(Color(edge, 0.45 * float(w) / Sim.ROAD_AT))
			cols.append_array(one)
		if not pts.is_empty():
			RenderingServer.canvas_item_add_triangle_array(ci, PackedInt32Array(), pts, cols)
		if sim.roads.is_empty():
			return
		var links := []               # [tile, other tile, which way (0-3; -1: just the blob)]
		var ways := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]
		for i in sim.roads:
			var x: int = i % n
			var y: int = i / n
			var c := Vector2(x, y) * FAKE
			for k in 4:
				var d: Vector2i = ways[k]
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx < 0 or ny < 0 or nx >= n or ny >= n or not sim.roads.has(ny * n + nx):
					continue
				if d.x != 0 and d.y != 0 and (sim.roads.has(y * n + nx) or sim.roads.has(ny * n + x)):
					continue
				links.append([c, Vector2(nx, ny) * FAKE, k])
			links.append([c, c, -1])
		for pass_i in 2:
			var col: Color = ROAD_EDGE if pass_i == 0 else ROAD_MID
			var wd := unit * (0.78 if pass_i == 0 else 0.56)
			var hw := wd * 0.55 * 0.5
			var lp := PackedVector2Array()
			var cp := PackedVector2Array()
			var blob := Transform2D(0.0, Vector2(wd * 0.5, wd * 0.25), 0.0, Vector2.ZERO) * _circle()
			for l in links:
				var a: Vector2 = l[0]
				var k: int = l[2]
				if k >= 0:
					var b: Vector2 = l[1]
					var o1 := Vector2(100.0 + 50.0 * k, hw)
					var o2 := Vector2(100.0 + 50.0 * k, -hw)
					lp.append_array(PackedVector2Array([a + o1, a + o2, b + o2, a + o1, b + o2, b + o1]))
				cp.append_array(Transform2D(0.0, a) * blob)
			if not lp.is_empty():
				RenderingServer.canvas_item_add_triangle_array(ci, PackedInt32Array(), lp, PackedColorArray([col]))
			RenderingServer.canvas_item_add_triangle_array(ci, PackedInt32Array(), cp, PackedColorArray([col]))

	static var _circ := PackedVector2Array()

	## Godot's draw_circle as loose triangles (64 slices from the middle), radius 1.
	static func _circle() -> PackedVector2Array:
		if _circ.is_empty():
			var step := TAU / 64.0
			for i in 64:
				_circ.append(Vector2.ZERO)
				_circ.append(Vector2(cos(i * step), sin(i * step)))
				_circ.append(Vector2(cos((i + 1) * step), sin((i + 1) * step)))
		return _circ


class Chunk extends Node2D:
	var game
	var cx := 0
	var cy := 0

	func _draw() -> void:
		var _t0 := Time.get_ticks_usec()
		_draw_chunk()
		get_parent().note(_t0, "chunk")

	func _draw_chunk() -> void:
		var sim = game.sim
		if sim == null or game._decor.is_empty() or game._decor_tex == null:
			return
		var n: int = sim.N
		var worn: PackedByteArray = game.ground.worn if game.ground != null else PackedByteArray()
		var sn: String = sim.season() if sim.season_ticks > 0 else "summer"
		var dry := sn == "autumn" or sn == "winter"
		var winter := sn == "winter"
		var autumn := sn == "autumn"
		var has_worn := not worn.is_empty()
		var occ: PackedInt32Array = sim.occ
		var frames_of: Array = game._decor_dry if dry else game._decor_frames
		var small_i := 1 if dry else 0
		var small_ok: bool = not game._lod
		var tex: Texture2D = game._decor_tex
		for ty in range(cy, mini(n, cy + CHUNK)):
			var row := ty * n
			for tx in range(cx, mini(n, cx + CHUNK)):
				var i := row + tx
				var di: int = game._decor[i]
				if di < 0 or occ[i] != 0:
					continue
				if game._decor_flower[di] and (winter or (autumn and (tx + ty) % 3 != 0)):
					continue
				if not small_ok and game._decor_small[di][small_i]:
					continue
				if has_worn and worn[i] != 0:
					continue
				var frames: Array = frames_of[di]
				var h := ((tx * 2654435761) ^ (ty * 40503)) & 0xffff
				# (the tile's number * FAKE + the offset from its middle on screen: the shader places it)
				var c: Vector2 = Vector2(tx, ty) * FAKE + Vector2(float(h % 17) - 8.0, float((h >> 5) % 9) - 4.0)
				var r: Rect2 = frames[0]
				if frames.size() > 1:
					# the wind's gust: both frames drawn, the shader shows the one the old path would pick
					# (sin(t * 1.6 - (tx + ty) * 0.45) > 0.35), its phase passed in the colour's red
					var ph := fposmod((tx + ty) * 0.45, TAU) / TAU
					draw_texture_rect_region(tex, Rect2(c - Vector2(r.size.x / 2.0, r.size.y - 4.0), r.size), r, Color(ph, 0.5, 1.0))
					var r1: Rect2 = frames[1]
					draw_texture_rect_region(tex, Rect2(c - Vector2(r1.size.x / 2.0, r1.size.y - 4.0), r1.size), r1, Color(ph, 1.0, 1.0))
				else:
					draw_texture_rect_region(tex, Rect2(c - Vector2(r.size.x / 2.0, r.size.y - 4.0), r.size), r, Color(0.0, 0.0, 1.0))


func setup(g) -> void:
	game = g
	show_behind_parent = true
	snow = Snow.new()
	add_child(snow)
	roads = Roads.new()
	roads.game = g
	var sh := Shader.new()
	sh.code = ROAD_SHADER.replace("PLACE", _place_code())
	_road_mat = ShaderMaterial.new()
	_road_mat.shader = sh
	roads.material = _road_mat
	add_child(roads)
	# (its vertices are not screen places: never left out as "off screen")
	RenderingServer.canvas_item_set_custom_rect(roads.get_canvas_item(), true, Rect2(-1e7, -1e7, 2e7, 2e7))


var _road_mat: ShaderMaterial
var _placed_va := INF
var _placed_n := -1


func _place_code() -> String:
	return PLACE.replace("HALF_W", "%.1f" % float(game.HALF_W)).replace("HALF_H", "%.1f" % float(game.HALF_H))


## The view angle of the moment to the shaders, and each chunk's box on screen (what Godot leaves out
## as off screen goes by it): only when the angle or the map changed.
func _place(force := false) -> void:
	var sim = game.sim
	if not force and game.view_angle == _placed_va and sim.N == _placed_n:
		return
	_placed_va = game.view_angle
	_placed_n = sim.N
	var rot := Vector2(game._vcos, game._vsin)
	var o: Vector2 = game.iso(0, 0)
	var unit0: float = Vector2(game.HALF_W, game.HALF_H).length()
	var mats := [_road_mat]
	if _mat != null:
		mats.append(_mat)
	for m in mats:
		m.set_shader_parameter("vrot", rot)
		m.set_shader_parameter("mid", sim.N * 0.5)
	_road_mat.set_shader_parameter("sc", (game.iso(1, 0) - o).length() / unit0)
	var ways := [Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, -1)]
	for k in 4:
		# (draw_line's own: across the line from its start to its end)
		var d: Vector2 = o - game.iso(ways[k].x, ways[k].y)
		_road_mat.set_shader_parameter("perp%d" % k, d.orthogonal().normalized())
	for k in chunks:
		RenderingServer.canvas_item_set_custom_rect(chunks[k].get_canvas_item(), true, _chunk_rect(k))


## Called once a frame from the game's _draw (cheap unless something changed this step).
## Returns false while chunks on screen are still being redrawn (the game then draws the old way).
func refresh(snow_amt: float) -> bool:
	var _t0 := Time.get_ticks_usec()
	var ok := _refresh(snow_amt)
	note(_t0, "refresh")
	return ok


func _refresh(snow_amt: float) -> bool:
	var sim = game.sim
	# (snow_amt is already the tint's alpha: the old path draws Color(0.94, 0.97, 1.0, 0.34 * snow))
	var sr: Rect2 = game._view_rect().grow(300) if snow_amt > 0.0 else Rect2()
	if sr != snow.r or snow_amt != snow.a:
		snow.r = sr
		snow.a = snow_amt
		snow.queue_redraw()
	if sim == null:
		return true
	_place()
	if _mat != null:
		_mat.set_shader_parameter("t", _sway_t())
	# roads: rebuilt when a road is laid, and at most once a second for the trodden ground fading in
	if sim.roads.size() != _roads_n or (sim.tick - _roads_tick >= Sim.TPS and sim.wear.hash() != _wear_h):
		_roads_n = sim.roads.size()
		_wear_h = sim.wear.hash()
		_roads_tick = sim.tick
		roads.queue_redraw()
	var scen: bool = Settings.get_v("scenery") and not game._decor.is_empty() and game._decor_tex != null
	if not scen:
		if _key != "":
			_key = ""
			_pending = []
			for c in chunks.values():
				c.visible = false
		return true
	var sn: String = sim.season() if sim.season_ticks > 0 else "summer"
	var key := "%s|%s|%d" % [sn, game._lod, sim.N]      # (not the view angle: the shader places things)
	var n: int = sim.N
	if key != _key:
		_key = key
		_tick = sim.tick
		_rebuild_all()
	elif sim.tick != _tick:
		var _th := Time.get_ticks_usec()
		_tick = sim.tick
		var worn: PackedByteArray = game.ground.worn if game.ground != null else PackedByteArray()
		# (a plain compare with last step's copy; only the bands of 32 rows that differ are looked into)
		var occ: PackedInt32Array = sim.occ
		if occ != _occ_copy or worn != _worn_copy:
			for by in range(0, n, CHUNK):
				var a := by * n
				var b := mini(n, by + CHUNK) * n
				if occ.slice(a, b) == _occ_copy.slice(a, b) and (worn.is_empty() or worn.slice(a, b) == _worn_copy.slice(a, b)):
					continue
				for bx in range(0, n, CHUNK):
					var k := Vector2i(bx, by)
					if not chunks.has(k) or not chunks[k].visible:
						continue      # (still waiting for its redraw)
					var s := _chunk_sig(k, n, worn)
					if s != _sig.get(k, 0):
						_sig[k] = s
						chunks[k].queue_redraw()
			_occ_copy = occ.duplicate()
			_worn_copy = worn.duplicate()
		note(_th, "step-check")
	if _pending.is_empty():
		return true
	# catching up after a rebuild: the chunks on screen first, then a few more a frame
	var view: Rect2 = game._view_rect().grow(96)
	var worn2: PackedByteArray = game.ground.worn if game.ground != null else PackedByteArray()
	var left := []
	var done := 0
	var on_screen_left := false
	var off_screen := []
	for k in _pending:
		if view.intersects(_chunk_rect(k)):
			if done < ON_SCREEN_PER_FRAME:
				_redraw_chunk(k, n, worn2)
				done += 1
			else:
				on_screen_left = true
				left.append(k)
		else:
			off_screen.append(k)
	for k in off_screen:
		if not on_screen_left and done < PER_FRAME:
			_redraw_chunk(k, n, worn2)
			done += 1
		else:
			left.append(k)
	_pending = left
	return not on_screen_left


## The sway's clock, wrapped on the CPU to one period of sin(t * 1.6 - ph) (the shader sees small numbers only).
static func _sway_t() -> float:
	return fposmod(Time.get_ticks_msec() / 1000.0, TAU / 1.6)


func _redraw_chunk(k: Vector2i, n: int, worn: PackedByteArray) -> void:
	_sig[k] = _chunk_sig(k, n, worn)
	chunks[k].visible = true      # (becoming visible redraws it)
	chunks[k].queue_redraw()


## Shown or hidden without the node's own visibility: that would redraw every chunk when shown again.
func show_layer(on: bool) -> void:
	RenderingServer.canvas_item_set_visible(get_canvas_item(), on)


## A chunk's box on screen (its four corners through the view's angle; the scenery stands up to ~48 px).
func _chunk_rect(k: Vector2i) -> Rect2:
	var r := Rect2(game.iso(k.x, k.y), Vector2.ZERO)
	r = r.expand(game.iso(k.x + CHUNK, k.y))
	r = r.expand(game.iso(k.x, k.y + CHUNK))
	r = r.expand(game.iso(k.x + CHUNK, k.y + CHUNK))
	return r.grow_individual(16, 48, 16, 8)


func _chunk_sig(k: Vector2i, n: int, worn: PackedByteArray) -> int:
	var occ: PackedInt32Array = game.sim.occ
	var x1 := mini(n, k.x + CHUNK)
	var s := 17
	for ty in range(k.y, mini(n, k.y + CHUNK)):
		s = s * 31 + hash(occ.slice(ty * n + k.x, ty * n + x1))
		if not worn.is_empty():
			s = s * 31 + hash(worn.slice(ty * n + k.x, ty * n + x1))
	return s


func _rebuild_all() -> void:
	var sim = game.sim
	var n: int = sim.N
	var worn: PackedByteArray = game.ground.worn if game.ground != null else PackedByteArray()
	_occ_copy = sim.occ.duplicate()
	_worn_copy = worn.duplicate()
	if _mat == null:
		var sh := Shader.new()
		sh.code = SWAY_SHADER.replace("PLACE", _place_code())
		_mat = ShaderMaterial.new()
		_mat.shader = sh
		_mat.set_shader_parameter("t", _sway_t())
	_pending = []
	for cy in range(0, n, CHUNK):
		for cx in range(0, n, CHUNK):
			var k := Vector2i(cx, cy)
			var c: Chunk = chunks.get(k)
			if c == null:
				c = Chunk.new()
				c.game = game
				c.cx = cx
				c.cy = cy
				c.material = _mat
				add_child(c)
				chunks[k] = c
			# (hidden until redrawn: an old drawing is of another season or detail level)
			c.visible = false
			_pending.append(k)
	# nearest the middle of the view first
	var mid: Vector2 = game.world_to_tile(game.cam.position) if game.cam != null else Vector2(n / 2.0, n / 2.0)
	_pending.sort_custom(func(a, b): return (Vector2(a) + Vector2(CHUNK, CHUNK) / 2.0).distance_squared_to(mid) < (Vector2(b) + Vector2(CHUNK, CHUNK) / 2.0).distance_squared_to(mid))
	_place(true)
