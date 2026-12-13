extends Node2D
## Roads worn in by villagers (the Beaten Paths upgrade) and the trodden ground on the way to becoming
## road, drawn by one shader on the ground under the world (both with and without the "gpu_static"
## setting).
##
## The script only keeps a small picture of the map, one pixel a tile: how worn each tile on a path is
## (0: not a path). The shader works out the rest per pixel on screen: a track runs from each path
## tile's middle (shifted a little at random, so tracks wander instead of following the grid) to the
## path tiles next to it, wider and lighter the more it is used. Its edges are ragged, its dirt mottled
## and dotted with pebbles, and a faint band of trampled grass runs along its sides. Faint trails
## (worn but not yet road) are narrow and see-through. The shape is quantised to a fine grid, so it
## reads like the rest of the pixel-art ground.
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
// half the track's width at this much wear
float half_w(float s) {
	return mix(0.08, 0.33, s);
}

void fragment() {
	// (on a fine grid, like the ground's own pixels)
	vec2 p = (floor(tp * 22.0) + 0.5) / 22.0;
	ivec2 b = ivec2(floor(p));
	// how worn the 5 x 5 tiles round this one are
	float g[25];
	for (int y = 0; y < 5; y++) {
		for (int x = 0; x < 5; x++) {
			ivec2 t = b + ivec2(x - 2, y - 2);
			bool inside = t.x >= 0 && t.y >= 0 && t.x < n && t.y < n;
			g[y * 5 + x] = inside ? texelFetch(data, t, 0).r : 0.0;
		}
	}
	float best = -1.0;      // how far inside the nearest track (tiles; below 0: outside it)
	float bs = 0.0;         // how worn that track is
	for (int y = 1; y < 4; y++) {
		for (int x = 1; x < 4; x++) {
			float s = g[y * 5 + x];
			if (s <= 0.0) {
				continue;
			}
			ivec2 t = b + ivec2(x - 2, y - 2);
			vec2 c = mid(t);
			float v = half_w(s) - length(p - c);
			if (v > best) {
				best = v;
				bs = s;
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
					float vv = half_w(ss) - length(p - c - ab * h);
					if (vv > best) {
						best = vv;
						bs = ss;
					}
				}
			}
		}
	}
	// ragged edges
	best += (vnoise(p * 4.0, 3u) - 0.5) * 0.10 + (vnoise(p * 11.0, 4u) - 0.5) * 0.05;
	float feather = 0.08;
	if (best < -feather) {
		discard;
	}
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
## when a road is laid) and follows the view.
func refresh() -> void:
	var sim = game.sim
	if sim == null:
		visible = false
		return
	var n: int = sim.N
	if n != _n:
		_n = n
		_img = Image.create(n, n, false, Image.FORMAT_R8)
		_tex = ImageTexture.create_from_image(_img)
		_mat.set_shader_parameter("data", _tex)
		_mat.set_shader_parameter("n", n)
		_roads_n = -1
		_va = INF
	if sim.roads.size() != _roads_n or (sim.tick - _tick >= Sim.TPS and sim.wear.hash() != _wear_h) \
			or (sim != _sim and sim.tick < _tick):
		_roads_n = sim.roads.size()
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


func _rebuild(sim) -> void:
	var n: int = sim.N
	var data := PackedByteArray()
	data.resize(n * n)
	var near := {}
	for i in sim.wear:
		var s := strength(sim, i)
		if s <= 0.0:
			continue
		data[i] = clampi(int(s * 255.0), 1, 255)
		var x: int = i % n
		var y: int = i / n
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var tx := x + dx
				var ty := y + dy
				if tx >= 0 and ty >= 0 and tx < n and ty < n:
					near[ty * n + tx] = true
	for i in sim.roads:
		if data[i] == 0:
			data[i] = 140
			var x: int = i % n
			var y: int = i / n
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var tx := x + dx
					var ty := y + dy
					if tx >= 0 and ty >= 0 and tx < n and ty < n:
						near[ty * n + tx] = true
	_img.set_data(n, n, false, Image.FORMAT_R8, data)
	_tex.update(_img)
	var pts := PackedVector2Array()
	pts.resize(near.size() * 6)
	var k := 0
	for i in near:
		var x := float(i % n)
		var y := float(i / n)
		pts[k] = Vector2(x, y)
		pts[k + 1] = Vector2(x + 1, y)
		pts[k + 2] = Vector2(x + 1, y + 1)
		pts[k + 3] = Vector2(x, y)
		pts[k + 4] = Vector2(x + 1, y + 1)
		pts[k + 5] = Vector2(x, y + 1)
		k += 6
	_tiles = pts
	queue_redraw()


func _draw() -> void:
	if _tiles.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), PackedInt32Array(), _tiles, PackedColorArray([Color.WHITE]))
