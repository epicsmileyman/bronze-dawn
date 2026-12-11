extends Node2D
## "gpu_static" setting: the snow tint, roads/trodden ground and the scenery (grass tufts, flowers,
## bushes) drawn once into cached canvas items under the world, instead of by script every frame.
## A chunk is only redrawn when what it shows changed (buildings placed or gone, worn ground, the
## season, the zoom detail level, the view's angle); Godot re-sends the cached drawing each frame and
## leaves out chunks off screen. (Wind sway of the grass is not shown on this path.)

const CHUNK := 32

var game                     # the game node (scripts/game.gd)
var snow: Node2D
var roads: Node2D
var chunks := {}             # Vector2i -> Chunk
var _key := ""
var _tick := -1
var _occ_h := 0
var _worn_h := 0
var _sig := {}               # Vector2i -> int
var _roads_n := -1
var _wear_h := 0
var _roads_tick := -1000


class Snow extends Node2D:
	func _draw() -> void:
		draw_rect(Rect2(-1.0e6, -1.0e6, 2.0e6, 2.0e6), Color(0.94, 0.97, 1.0, 0.34))


class Roads extends Node2D:
	var game
	const ROAD_EDGE := Color(0.47, 0.36, 0.24, 0.85)     # (as in game_fx.gd)
	const ROAD_MID := Color(0.66, 0.53, 0.37, 0.9)

	func _draw() -> void:
		var sim = game.sim
		if sim == null or sim.wear.is_empty():
			return
		var n: int = sim.N
		var unit: float = (game.iso(1, 0) - game.iso(0, 0)).length()
		var edge: Color = ROAD_EDGE
		for i in sim.wear:
			if sim.roads.has(i):
				continue
			var w: int = sim.wear[i]
			if w < Sim.ROAD_AT / 3:
				continue
			var c: Vector2 = game.iso(i % n + 0.5, i / n + 0.5)
			draw_set_transform(c, 0, Vector2(1.0, 0.5))
			draw_circle(Vector2.ZERO, unit * 0.3, Color(edge, 0.45 * float(w) / Sim.ROAD_AT))
		draw_set_transform(Vector2.ZERO)
		if sim.roads.is_empty():
			return
		var links := []
		for i in sim.roads:
			var x: int = i % n
			var y: int = i / n
			var c: Vector2 = game.iso(x + 0.5, y + 0.5)
			for d in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(-1, 1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx < 0 or ny < 0 or nx >= n or ny >= n or not sim.roads.has(ny * n + nx):
					continue
				if d.x < 0 or (d.x == 0 and d.y < 0):
					continue
				if d.x != 0 and d.y != 0 and (sim.roads.has(y * n + nx) or sim.roads.has(ny * n + x)):
					continue
				links.append([c, game.iso(nx + 0.5, ny + 0.5)])
			links.append([c, c])
		for pass_i in 2:
			var col: Color = ROAD_EDGE if pass_i == 0 else ROAD_MID
			var wd := unit * (0.78 if pass_i == 0 else 0.56)
			for l in links:
				var a: Vector2 = l[0]
				var b: Vector2 = l[1]
				if a != b:
					draw_line(a, b, col, wd * 0.55)
				draw_set_transform(a, 0, Vector2(1.0, 0.5))
				draw_circle(Vector2.ZERO, wd * 0.5, col)
				draw_set_transform(Vector2.ZERO)


class Chunk extends Node2D:
	var game
	var cx := 0
	var cy := 0

	func _draw() -> void:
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
				var r: Rect2 = frames_of[di][0]
				var h := ((tx * 2654435761) ^ (ty * 40503)) & 0xffff
				var c: Vector2 = game.iso(tx + 0.5, ty + 0.5) + Vector2(float(h % 17) - 8.0, float((h >> 5) % 9) - 4.0)
				draw_texture_rect_region(tex, Rect2(c - Vector2(r.size.x / 2.0, r.size.y - 4.0), r.size), r)


func setup(g) -> void:
	game = g
	show_behind_parent = true
	snow = Snow.new()
	add_child(snow)
	roads = Roads.new()
	roads.game = g
	add_child(roads)


## Called once a frame from the game's _draw (cheap unless something changed this step).
func refresh(snow_amt: float) -> void:
	var sim = game.sim
	snow.visible = snow_amt > 0.0
	snow.modulate = Color(1, 1, 1, snow_amt)
	if sim == null:
		return
	# roads: rebuilt when a road is laid, and at most once a second for the trodden ground fading in
	if sim.roads.size() != _roads_n or (sim.tick - _roads_tick >= Sim.TPS and sim.wear.hash() != _wear_h):
		_roads_n = sim.roads.size()
		_wear_h = sim.wear.hash()
		_roads_tick = sim.tick
		roads.queue_redraw()
	var scen: bool = Settings.get_v("scenery") and not game._decor.is_empty() and game._decor_tex != null
	for c in chunks.values():
		c.visible = scen
	if not scen:
		return
	var sn: String = sim.season() if sim.season_ticks > 0 else "summer"
	var key := "%s|%s|%.4f|%d" % [sn, game._lod, game.view_angle, sim.N]
	var n: int = sim.N
	if key != _key:
		_key = key
		_tick = sim.tick
		_rebuild_all()
		return
	if sim.tick == _tick:
		return
	_tick = sim.tick
	var worn: PackedByteArray = game.ground.worn if game.ground != null else PackedByteArray()
	var oh: int = hash(sim.occ)
	var wh: int = hash(worn)
	if oh == _occ_h and wh == _worn_h:
		return
	_occ_h = oh
	_worn_h = wh
	for k in chunks:
		var s := _chunk_sig(k, n, worn)
		if s != _sig.get(k, 0):
			_sig[k] = s
			chunks[k].queue_redraw()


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
	_occ_h = hash(sim.occ)
	_worn_h = hash(worn)
	for cy in range(0, n, CHUNK):
		for cx in range(0, n, CHUNK):
			var k := Vector2i(cx, cy)
			var c: Chunk = chunks.get(k)
			if c == null:
				c = Chunk.new()
				c.game = game
				c.cx = cx
				c.cy = cy
				add_child(c)
				chunks[k] = c
			_sig[k] = _chunk_sig(k, n, worn)
			c.queue_redraw()
	roads.queue_redraw()
