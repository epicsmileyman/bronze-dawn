extends Node2D
## Roads worn in by villagers (the Beaten Paths upgrade) and the trodden ground on the way to becoming
## road, drawn by one shader on the ground under the world (both with and without the "gpu_static"
## setting).
##
## The script only keeps a small picture of the map, one pixel a tile: how worn each tile on a path is
## (red; 0: not a path) and whether it is paved (green). The shader works out the rest per pixel on screen: a track runs from each path
## tile's middle (shifted a little at random, so tracks wander instead of following the grid) to the
## path tiles next to it, wider and lighter the more it is used. Its edges are ragged, its dirt mottled
## and dotted with pebbles, and a faint band of trampled grass runs along its sides. Faint trails
## (worn but not yet road) are narrow and see-through. Paved roads (the Paved Roads upgrade) are laid in
## pale, faded, dirty white brick instead: a set width, straighter edges, running bond with mortar lines, a darker kerb, an odd
## brick sunk or gone near the edges, and sand spilled along the sides. The shape is quantised to a fine
## grid, so it reads like the rest of the pixel-art ground.
##
## The node's transform is the view's own tile -> screen mapping (iso() is affine), so the drawing is
## made in tile units once and simply follows the view as it turns and moves.

var game
var _img: Image
var _tex: ImageTexture
var _mat: ShaderMaterial
var _tiles := PackedVector2Array()     # the triangles: every tile within one of a path tile
var _n := -1
var _sim = null
var _roads_n := -1
var _wear_h := 0
var _tick := -1000
var _va := INF

const SHADER := """
shader_type canvas_item;
render_mode blend_mix;
uniform sampler2D data : filter_nearest;
uniform int n = 64;
varying vec2 tp;

void vertex() {
	tp = VERTEX;
}

uint hash2(ivec2 p, uint salt) {
	uint h = uint(p.x) * 1664525u + uint(p.y) * 1013904223u + salt * 2654435761u;
	h ^= h >> 16u;
	h *= 2246822519u;
	h ^= h >> 13u;
	h *= 3266489917u;
	h ^= h >> 16u;
	return h;
}
float h01(ivec2 p, uint salt) {
	return float(hash2(p, salt) & 65535u) / 65535.0;
}
float vnoise(vec2 p, uint salt) {
	ivec2 i = ivec2(floor(p));
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = h01(i, salt);
	float b = h01(i + ivec2(1, 0), salt);
	float c = h01(i + ivec2(0, 1), salt);
	float d = h01(i + ivec2(1, 1), salt);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
// a path tile's middle, shifted a little (the same for every pixel that looks at it)
vec2 mid(ivec2 t) {
	return vec2(t) + 0.5 + (vec2(h01(t, 1u), h01(t, 2u)) - 0.5) * 0.36;
}
// half the track's width at this much wear (paving: a set width)
float half_w(float s, float paved) {
	return paved > 0.5 ? 0.34 : mix(0.08, 0.33, s);
}
// a paved road: brick in running bond, laid along the tiles
vec4 bricks(vec2 at, float best) {
	vec2 q = (floor(at * 32.0) + 0.5) / 32.0;
	float row = floor(q.y * 6.0);
	float bx = q.x * 3.0 + mod(row, 2.0) * 0.5;
	ivec2 id = ivec2(int(floor(bx)), int(row));
	float fx = fract(bx);
	float fy = fract(q.y * 6.0);
	float r = h01(id, 8u);
	vec3 sand = vec3(0.66, 0.56, 0.41);
	vec3 grime = vec3(0.55, 0.47, 0.35);
	// bricks sunk or gone: often near the edges, now and then in the middle
	float gone = h01(id, 9u);
	if ((best < 0.09 && gone > 0.75) || gone > 0.95) {
		return vec4(sand * (0.8 + 0.2 * h01(ivec2(floor(at * 32.0)), 10u)), 0.95);
	}
	if (fx < 0.1 || fy < 0.18) {
		return vec4(0.47, 0.41, 0.32, 1.0);      // mortar, filled with dirt
	}
	// pale, sun-faded brick: off-white with a little cream or grey
	vec3 col = r > 0.85 ? vec3(0.84, 0.78, 0.66) : (r < 0.12 ? vec3(0.76, 0.75, 0.71) : vec3(0.83, 0.81, 0.75));
	col *= 0.9 + 0.14 * h01(id, 11u);
	// chipped corners
	if (fx < 0.24 && fy < 0.42 && h01(id, 13u) > 0.6) {
		col = mix(col, grime, 0.6);
	}
	// dirt: big blotches, fine grime, and more of it down the middle where feet and carts go
	col = mix(col, grime, 0.55 * smoothstep(0.25, 0.8, vnoise(at * 2.2, 12u)));
	col = mix(col, grime, 0.26 * vnoise(at * 9.0, 14u));
	col = mix(col, grime * 0.88, 0.3 * smoothstep(0.1, 0.24, best) * vnoise(at * 4.0, 15u));
	// a darker kerb at the edges
	if (best < 0.04) {
		col = vec3(0.64, 0.60, 0.52) * (0.9 + 0.12 * r);
	}
	return vec4(col, 1.0);
}

void fragment() {
	// (on a fine grid, like the ground's own pixels)
	vec2 p = (floor(tp * 22.0) + 0.5) / 22.0;
	ivec2 b = ivec2(floor(p));
	// how worn the 5 x 5 tiles round this one are
	float g[25];
	float pv[25];
	for (int y = 0; y < 5; y++) {
		for (int x = 0; x < 5; x++) {
			ivec2 t = b + ivec2(x - 2, y - 2);
			bool inside = t.x >= 0 && t.y >= 0 && t.x < n && t.y < n;
			vec2 d = inside ? texelFetch(data, t, 0).rg : vec2(0.0);
			g[y * 5 + x] = d.r;
			pv[y * 5 + x] = d.g;
		}
	}
	float best = -1.0;      // how far inside the nearest track (tiles; below 0: outside it)
	float bs = 0.0;         // how worn that track is
	float bp = 0.0;         // whether it is paved (1) or dirt (0)
	for (int y = 1; y < 4; y++) {
		for (int x = 1; x < 4; x++) {
			float s = g[y * 5 + x];
			if (s <= 0.0) {
				continue;
			}
			ivec2 t = b + ivec2(x - 2, y - 2);
			vec2 c = mid(t);
			float pp = pv[y * 5 + x];
			float v = half_w(s, pp) - length(p - c);
			if (v > best) {
				best = v;
				bs = s;
				bp = pp;
			}
			for (int dy = -1; dy <= 1; dy++) {
				for (int dx = -1; dx <= 1; dx++) {
					if (dx == 0 && dy == 0) {
						continue;
					}
					float su = g[(y + dy) * 5 + x + dx];
					if (su <= 0.0) {
						continue;
					}
					// a diagonal step only where the way round by the straight steps isn't path too
					if (dx != 0 && dy != 0 && (g[y * 5 + x + dx] > 0.0 || g[(y + dy) * 5 + x] > 0.0)) {
						continue;
					}
					vec2 cu = mid(t + ivec2(dx, dy));
					vec2 ab = cu - c;
					float h = clamp(dot(p - c, ab) / dot(ab, ab), 0.0, 1.0);
					float ss = mix(s, su, h);
					float pp = h < 0.5 ? pv[y * 5 + x] : pv[(y + dy) * 5 + x + dx];
					float vv = half_w(ss, pp) - length(p - c - ab * h);
					if (vv > best) {
						best = vv;
						bs = ss;
						bp = pp;
					}
				}
			}
		}
	}
	// ragged edges (paving: only a little)
	best += ((vnoise(p * 4.0, 3u) - 0.5) * 0.10 + (vnoise(p * 11.0, 4u) - 0.5) * 0.05) * (bp > 0.5 ? 0.3 : 1.0);
	float feather = 0.08;
	if (best < -feather) {
		discard;
	}
	if (bp > 0.5) {
		if (best < 0.0) {
			// sand spilled along the sides
			COLOR = vec4(0.64, 0.55, 0.40, (1.0 + best / feather) * 0.45);
		} else {
			COLOR = bricks(tp, best);
		}
	} else {
		// faint trails are see-through, roads almost solid
		float o = mix(0.42, 0.95, smoothstep(0.08, 0.62, bs));
		vec3 trampled = vec3(0.47, 0.43, 0.25);
		vec3 dirt_edge = vec3(0.56, 0.44, 0.29);
		vec3 dirt_mid = vec3(0.76, 0.64, 0.46);
		vec3 col;
		float a;
		if (best < 0.0) {
			// the trampled grass along the sides
			col = trampled;
			a = (1.0 + best / feather) * 0.30 * o;
		} else {
			// soft from the edge in: packed pale dust in the middle, no hard outline
			float k = smoothstep(0.0, mix(0.05, 0.13, bs), best);
			col = mix(dirt_edge, dirt_mid, k * mix(0.55, 1.0, smoothstep(0.15, 0.6, bs)));
			// mottled dirt, palest where it is walked most
			col *= 0.91 + 0.16 * vnoise(p * 7.0, 5u);
			col += vec3(0.035, 0.03, 0.02) * smoothstep(0.12, 0.24, best);
			// grass showing through the middle of a faint trail
			col = mix(col, trampled, (1.0 - smoothstep(0.1, 0.45, bs)) * 0.45 * vnoise(p * 9.0, 7u));
			// pebbles
			float r = h01(ivec2(floor(tp * 22.0)), 6u);
			if (best > 0.04 && r > 0.972) {
				col = r > 0.988 ? vec3(0.84, 0.80, 0.72) : vec3(0.44, 0.35, 0.25);
			}
			a = o * mix(0.45, 1.0, k);
		}
		COLOR = vec4(col, a);
	}
}
"""


func setup(g) -> void:
	game = g
	show_behind_parent = true
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	material = _mat


## Called once a frame from the game's _draw: picks up new wear (at most once a second, or at once
## when a road is laid; on a map full of roads it shows some frames later) and follows the view.
func refresh() -> void:
	var sim = game.sim
	if sim == null:
		visible = false
		return
	var n: int = sim.N
	if n != _n:
		_n = n
		_img = Image.create(n, n, false, Image.FORMAT_RG8)
		_tex = ImageTexture.create_from_image(_img)
		_mat.set_shader_parameter("data", _tex)
		_mat.set_shader_parameter("n", n)
		_roads_n = -1
		_at = -1
		_va = INF
	if _at >= 0 and sim == _sim:
		if not game.just_landed():      # (not in the frame a step is taken over in)
			_work(sim, SLICE_US)
	elif game.just_landed() and _sim == sim:
		pass                      # (a step was taken over this frame: next frame)
	elif sim.roads.size() + sim.paved.size() * 100003 != _roads_n or (sim.tick - _tick >= Sim.TPS and sim.wear.hash() != _wear_h) \
			or (sim != _sim and sim.tick < _tick):
		if sim == _sim and not game.may_run("roads"):
			return
		_roads_n = sim.roads.size() + sim.paved.size() * 100003
		_wear_h = sim.wear.hash()
		_tick = sim.tick
		_rebuild(sim)
	_sim = sim
	visible = not _tiles.is_empty()
	if game.view_angle != _va:
		_va = game.view_angle
		var o: Vector2 = game.iso(0, 0)
		transform = Transform2D(game.iso(1, 0) - o, game.iso(0, 1) - o, o)


## How worn a tile on a path is, 0..1 (0: not a path): faint trails up to about half, roads above.
static func strength(sim, i: int) -> float:
	var w: int = sim.wear.get(i, 0)
	if sim.roads.has(i):
		return 0.55 + 0.45 * clampf(float(w - Sim.ROAD_AT) / float(Sim.ROAD_MAX - Sim.ROAD_AT), 0.0, 1.0)
	var lo := Sim.ROAD_AT / 3
	if w < lo:
		return 0.0
	return 0.1 + 0.35 * clampf(float(w - lo) / float(Sim.ROAD_AT - lo), 0.0, 1.0)


## The picture and the triangles are made again from every worn tile, all in one go only when there are few: late in
## a long match there are 15,000, which took 70 ms on the test PC, once a second, in one frame. So it is worked
## through a little in every frame (SLICE_US), and shown when it is all done.
const FEW := 600               # worn tiles that are simply done at once
const SLICE_US := 1000
var _keys: Array = []          # the worn tiles (and after them the roads) as the work began
var _at := -1                  # how far it has got (-1: nothing under way)
var _data := PackedByteArray()
var _near := PackedByteArray() # 1: this tile has its triangles
var _pts := PackedVector2Array()
var _shown := PackedByteArray()   # _near of the triangles drawn now


func _rebuild(sim) -> void:
	_keys = sim.wear.keys()
	for i in sim.roads:
		if not sim.wear.has(i):
			_keys.append(i)
	_at = 0
	_data = PackedByteArray()
	_data.resize(_n * _n * 2)
	_near = PackedByteArray()
	_near.resize(_n * _n)
	_pts = PackedVector2Array()
	_work(sim, 0 if _keys.size() <= FEW else SLICE_US)


## Goes on with it for about `us` (0: to the end).
func _work(sim, us: int) -> void:
	var n: int = _n
	var until := Time.get_ticks_usec() + us
	var wear: Dictionary = sim.wear
	var roads: Dictionary = sim.roads
	var paved: Dictionary = sim.paved
	var lo := Sim.ROAD_AT / 3
	var data := _data
	var near := _near
	var pts := _pts
	_data = PackedByteArray()      # (held once only: else every write would copy it)
	_near = PackedByteArray()
	_pts = PackedVector2Array()
	var k := _at
	var total := _keys.size()
	while k < total:
		if us > 0 and k % 32 == 0 and Time.get_ticks_usec() >= until and k > _at:
			break
		var i: int = _keys[k]
		k += 1
		var road: bool = roads.has(i)
		if not road and int(wear.get(i, 0)) < lo:
			continue
		var s := strength(sim, i) if wear.has(i) else 0.55
		if s <= 0.0:
			continue
		data[i * 2] = clampi(int(s * 255.0), 1, 255)
		if paved.has(i):
			data[i * 2 + 1] = 255
		var x: int = i % n
		var y: int = i / n
		for ty in range(maxi(y - 1, 0), mini(y + 2, n)):
			for tx in range(maxi(x - 1, 0), mini(x + 2, n)):
				var t := ty * n + tx
				if near[t] == 0:
					near[t] = 1
					var a := Vector2(tx, ty)
					var c := Vector2(tx + 1, ty + 1)
					pts.append(a)
					pts.append(Vector2(tx + 1, ty))
					pts.append(c)
					pts.append(a)
					pts.append(c)
					pts.append(Vector2(tx, ty + 1))
	if k < total:
		_at = k
		_data = data
		_near = near
		_pts = pts
		return
	_at = -1
	_keys = []
	_img.set_data(n, n, false, Image.FORMAT_RG8, data)
	_tex.update(_img)
	if near != _shown:             # (else the same tiles as before, only worn more or less: that is in the picture)
		_shown = near
		_tiles = pts
		queue_redraw()


func _draw() -> void:
	if _tiles.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), PackedInt32Array(), _tiles, PackedColorArray([Color.WHITE]))
