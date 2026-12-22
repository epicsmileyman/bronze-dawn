extends Polygon2D
## The ground, drawn by one shader instead of a grid of diamond tiles: grass, sand and dirt run into
## each other in ragged, dithered patches (the lookup into the map is bent by noise), grass is lush and
## dark beside water and pale and dry far from it (from the soil map), the surfaces are mottled and
## speckled, and the ground is worn to bare earth around buildings. Everything snaps to the 2-pixel
## art grid, so it stays pixel art. Water is drawn on top by the shoreline tiles, over a wet-sand bed.
## Settings > Graphics > Ground: "Natural" (this) or "Classic tiles" (the old tile map).

var game
var map_img: Image          # R: terrain kind, A: worn by buildings (255) or not
var map_tex: ImageTexture
var soil_tex: ImageTexture
var _worn_for := -1         # the game's count of building changes the worn ground was last worked out for
var worn := PackedByteArray()   # 1 on tiles worn bare round buildings (no grass tufts or flowers there)

const SHADER := """
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D map_tex : filter_nearest;
uniform sampler2D soil_tex : filter_linear;
uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform float n_tiles = 64.0;
uniform vec2 view_rot = vec2(1.0, 0.0);     // the view's turn (cos, sin) about the map's middle
uniform bool draw_water = false;             // the tiled water can't turn: with the view turned, water is drawn here
uniform vec3 grass[5];                        // the map type's look (scripts/game/land_look.gd)
uniform vec3 fleck_c;
uniform vec3 sand_c;
uniform vec3 dirt_c;
uniform vec3 grit_lo;
uniform vec3 grit_hi;
uniform vec3 water_mul = vec3(1.0);
uniform vec4 bank;                            // colour, how much
uniform vec2 hollow;
uniform float ripple = 0.0;
uniform float crack = 0.0;
uniform vec4 scree;
uniform float tuft = 0.0;
uniform bool turning = false;                // the view is turning right now (see the speckle below)
varying vec2 wpos;

void vertex() {
	wpos = VERTEX;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

vec4 cell(vec2 t) {
	ivec2 c = clamp(ivec2(floor(t)), ivec2(0), ivec2(int(n_tiles) - 1));
	return texelFetch(map_tex, c, 0);
}

float wet(ivec2 c) {
	c = clamp(c, ivec2(0), ivec2(int(n_tiles) - 1));
	return int(texelFetch(map_tex, c, 0).r * 255.0 + 0.5) == 3 ? 1.0 : 0.0;
}

// how wet a point is: 0 on dry land .. 1 in open water, blended smoothly between tile centres
// (the same rounded shores as the water tiles)
float water_field(vec2 t) {
	vec2 q = t - 0.5;
	ivec2 c = ivec2(floor(q));
	vec2 f = q - floor(q);
	f = f * f * (3.0 - 2.0 * f);
	float a = wet(c), b = wet(c + ivec2(1, 0)), cc = wet(c + ivec2(1, 1)), d = wet(c + ivec2(0, 1));
	return mix(mix(a, b, f.x), mix(d, cc, f.x), f.y);
}

float bayer(vec2 p) {
	int x = int(mod(p.x, 2.0));
	int y = int(mod(p.y, 2.0));
	float v = 0.25;
	if (x == 0 && y == 0) { v = 0.0; }
	if (x == 0 && y == 1) { v = 0.75; }
	if (x == 1 && y == 0) { v = 0.5; }
	return v + 0.125;
}

// distance to the nearest border between cells of a jittered grid (the plates of cracked clay)
float plates(vec2 p) {
	vec2 c = floor(p);
	vec2 f = p - c;
	float a = 9.0;
	float b = 9.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 q = o + vec2(hash(c + o), hash(c + o + 31.0)) * 0.8 + 0.1 - f;
			float l = dot(q, q);
			if (l < a) { b = a; a = l; } else if (l < b) { b = l; }
		}
	}
	return sqrt(b) - sqrt(a);
}

void fragment() {
	vec2 px = floor(wpos / 2.0);                 // one art pixel = 2x2 screen pixels at 1x zoom
	vec2 w = px * 2.0 + 1.0;
	vec2 t = vec2((w.x / 32.0 + w.y / 16.0) * 0.5, (w.y / 16.0 - w.x / 32.0) * 0.5);
	// the view may be turned: back to map tiles
	vec2 tc = t - vec2(n_tiles * 0.5);
	t = vec2(n_tiles * 0.5) + vec2(tc.x * view_rot.x + tc.y * view_rot.y, -tc.x * view_rot.y + tc.y * view_rot.x);
	// the speckle (grass blades, grit, the ragged edges' jitter) is one random value per art pixel on
	// screen. While the view turns the ground slides under the pixels, and that would be a new random
	// value everywhere every frame (the whole ground fizzing like static): while turning it is taken
	// from the spot on the ground instead, so it turns with the land.
	vec2 hp = turning ? floor(t * 16.0) : px;
	float h = hash(hp);
	float n1 = texture(noise_tex, t * 0.11).r - 0.5;
	float n2 = texture(noise_tex, t * 0.11 + vec2(0.37, 0.71)).r - 0.5;
	float n3 = texture(noise_tex, t * 0.47 + vec2(0.13, 0.29)).r - 0.5;
	// ragged borders: where we look in the map is bent by big and small noise, plus a pixel of jitter
	vec2 tw = t + vec2(n1, n2) * 1.1 + vec2(n3, -n3) * 0.45 + (vec2(h, hash(hp + 7.0)) - 0.5) * 0.16;
	vec4 m = cell(tw);
	int kind = int(m.r * 255.0 + 0.5);
	// worn ground round buildings is just dirt (the same as the map's own), with its own ragged edge
	float worn = cell(t + vec2(n2, n1) * 0.9 + vec2(n3, n3) * 0.4 + (vec2(h, hash(hp + 3.0)) - 0.5) * 0.35).a;
	if (worn > 0.5 && kind != 3) {
		kind = 2;
	}
	// soil: how fertile; .g: how near the water; .b: how near a peak
	vec3 land = texture(soil_tex, (t + vec2(n1, n2) * 0.8) / n_tiles).rgb;
	float soil = land.r;
	float big = texture(noise_tex, t * 0.021 + vec2(0.83, 0.19)).r - 0.5;      // patches ten tiles across
	float mott = texture(noise_tex, t * 0.23 + vec2(0.5, 0.2)).r;
	// (the dither between shades of grass: steady while turning, or the bands crawl)
	float d = turning ? 0.5 : bayer(px);
	vec3 col;
	if (kind == 0) {
		// grass: pale and dry (0) .. deep green (1), in 5 dithered bands
		float s = clamp(soil * 1.05 + (mott - 0.5) * 0.35, 0.0, 1.0) * 4.0;
		s = clamp(s + hollow.x * (1.0 - land.g) + hollow.y * big * 2.0, 0.0, 4.0);
		int band = int(clamp(floor(s + d - 0.5), 0.0, 4.0));
		col = grass[band];
		// soft clumps: a lit top and a darker foot
		if (tuft > 0.0) {
			float c1 = texture(noise_tex, t * 0.9 + vec2(0.7, 0.3)).r;
			if (c1 > 0.70 && d > 0.3) col = mix(col, grass[min(band + 1, 4)], tuft);
			else if (c1 < 0.27 && d > 0.3) col *= 1.0 + 0.07 * tuft;
		}
		// blades of grass: darker and lighter flecks
		if (h < 0.07) col *= 0.82;
		else if (h > 0.965) col = mix(col, fleck_c, 0.45);
	} else if (kind == 1 || kind == 3) {
		// sand (and the wet sand under the water)
		col = sand_c;
		if (kind == 3) { col *= vec3(0.884, 0.878, 0.868); }
		if (mott > 0.62 && d > 0.4) col *= 1.04;
		if (mott < 0.36 && d > 0.4) col *= 0.95;
		if (h < 0.035) col *= 0.86;
		else if (h > 0.985) col *= 1.08;
		// wind ripples
		if (fract(t.x * 1.7 + t.y * 0.6 + n3 * 1.5) < 0.06 && h > 0.4) col *= 0.93;
		// the desert's: long bent crests, a lit side and a shaded one, dying away in patches
		if (ripple > 0.0 && kind == 1 && n1 + big > -0.12) {
			float f = fract(t.x * 0.55 + t.y * 1.5 + n3 * 1.1 + n1 * 2.0);
			float l = 0.16 + (n1 + big) * 0.25;
			if (f < l && d > 0.3) col *= 1.0 - 0.085 * ripple;
			else if (f > 0.87 && d > 0.3) col *= 1.0 + 0.055 * ripple;
		}
	} else {
		// dirt
		col = dirt_c;
		if (mott > 0.6 && d > 0.4) col *= 1.05;
		if (mott < 0.38 && d > 0.4) col *= 0.93;
		if (h < 0.04) col = grit_lo;
		else if (h > 0.975) col = grit_hi;
	}
	if (crack > 0.0 && kind == 2 && worn <= 0.5) {
		// a dried-out clay flat: plates with dark cracks between
		float pl = plates(t * 2.3 + vec2(n3, -n3) * 0.5);
		if (pl < 0.075) col = mix(col, grit_lo, 0.85 * crack);
		else if (pl > 0.55) col *= 1.0 + 0.04 * crack;
	}
	if (scree.a > 0.0 && kind != 3 && worn <= 0.5) {
		// broken stone round the peaks: a stony ground thinning out into the grass, chips with a lit edge
		float sc = land.b + n3 * 0.7 + (h - 0.5) * 0.25;
		if (sc > 0.52) {
			col = mix(col, scree.rgb * (mott > 0.55 ? 1.05 : 0.97), scree.a);
		}
		if (sc > 0.30) {
			vec2 q = floor(t * vec2(5.0, 5.0));
			float k = hash(q + 11.0);
			vec2 f = fract(t * 5.0) - 0.5;
			float up = -(f.x + f.y);                 // (towards the top of an unturned screen)
			if (k > 0.80 && abs(f.x) + abs(f.y) < 0.18 + 1.6 * (k - 0.80)) col = scree.rgb * (up > 0.05 ? 1.22 : (up < -0.18 ? 0.66 : 0.98));
		}
	}
	if (bank.a > 0.0 && kind != 3) {
		// the river's black silt, the lakes' damp moss: darkest at the water, breaking up as it leaves it
		float b = land.g + n3 * 0.55 + n1 * 0.45 + (d - 0.5) * 0.10;
		if (b > 0.86) col = mix(col, bank.rgb * (h < 0.06 ? 0.86 : 1.0), bank.a * 0.80);
		else if (b > 0.64) col = mix(col, bank.rgb, bank.a * 0.42);
	}
	if (draw_water) {
		float wf = water_field(t) + n3 * 0.10;
		if (wf >= 0.5) {
			// foam where the water meets the bank, a few glints out in the open water
			float edge = water_field(t + vec2(0.09, 0.09)) + n3 * 0.10;
			float edge2 = water_field(t - vec2(0.09, 0.09)) + n3 * 0.10;
			col = vec3(64.0, 140.0, 168.0) / 255.0;
			if (min(edge, edge2) < 0.5) {
				col = vec3(214.0, 236.0, 232.0) / 255.0;
			} else if (wf > 0.9 && hash(turning ? floor(t * vec2(6.0, 16.0)) : vec2(floor(px.x / 3.0), px.y)) > 0.985) {
				col = vec3(110.0, 186.0, 206.0) / 255.0;
			}
			col *= water_mul;
		} else if (wf >= 0.36) {
			col = wf > 0.45 ? vec3(166.0, 140.0, 96.0) / 255.0 : vec3(186.0, 160.0, 112.0) / 255.0;
			col *= water_mul;
		} else if (wf >= 0.28 && (turning ? h > 0.5 : mod(px.x + px.y, 2.0) == 0.0)) {
			col = mix(col, vec3(186.0, 160.0, 112.0) / 255.0 * water_mul, 0.6);
		}
	}
	COLOR = vec4(col, 1.0);
}
"""


func setup(g) -> void:
	game = g
	var sim: Sim = g.sim
	var n: int = sim.N
	show_behind_parent = true
	map_img = Image.create(n, n, false, Image.FORMAT_RGBA8)
	_find_near(sim, n)
	var soil_img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var i := y * n + x
			map_img.set_pixel(x, y, Color8(sim.terrain[i], 0, 0, 0))
			soil_img.set_pixel(x, y, Color8(int(sim.soil[i] * 255 / 100), near_water[i], near_peak[i]))
	map_tex = ImageTexture.create_from_image(map_img)
	soil_tex = ImageTexture.create_from_image(soil_img)
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.02
	noise.seed = sim.map_seed
	var nimg := noise.get_seamless_image(256, 256)
	var ntex := ImageTexture.create_from_image(nimg)
	var sh := Shader.new()
	sh.code = SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("map_tex", map_tex)
	mat.set_shader_parameter("soil_tex", soil_tex)
	mat.set_shader_parameter("noise_tex", ntex)
	mat.set_shader_parameter("n_tiles", float(n))
	var mt: String = sim.map_type
	mat.set_shader_parameter("grass", PackedVector3Array(Look.ground(mt, "grass").map(_v3)))
	mat.set_shader_parameter("fleck_c", _v3(Look.ground(mt, "fleck")))
	mat.set_shader_parameter("sand_c", _v3(Look.ground(mt, "sand")))
	mat.set_shader_parameter("dirt_c", _v3(Look.ground(mt, "dirt")))
	mat.set_shader_parameter("grit_lo", _v3(Look.ground(mt, "grit")[0]))
	mat.set_shader_parameter("grit_hi", _v3(Look.ground(mt, "grit")[1]))
	mat.set_shader_parameter("water_mul", _v3(Look.ground(mt, "water")))
	for k in ["bank", "scree"]:
		var v := _v3(Look.ground(mt, k)[0])
		mat.set_shader_parameter(k, Vector4(v.x, v.y, v.z, Look.ground(mt, k)[1]))
	mat.set_shader_parameter("hollow", Vector2(Look.ground(mt, "hollow")[0], Look.ground(mt, "hollow")[1]))
	for k in ["ripple", "crack", "tuft"]:
		mat.set_shader_parameter(k, Look.ground(mt, k))
	material = mat
	_game = g
	update_view()
	update_worn(true)


var _game
const Look := preload("res://scripts/game/land_look.gd")
var near_water := PackedByteArray()     # per tile: 255 in the water, less with every tile away from it, 0 from 5 tiles on
var near_peak := PackedByteArray()      # per tile: the same round the mountains


static func _v3(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


func _find_near(sim: Sim, n: int) -> void:
	near_water.resize(n * n)
	near_water.fill(0)
	near_peak.resize(n * n)
	near_peak.fill(0)
	var wet: Array = []
	for i in n * n:
		if sim.terrain[i] == 3:
			near_water[i] = 255
			wet.append(i)
	_spread(near_water, wet, n)
	var rocky: Array = []
	for id in sim.ents:
		var e: Dictionary = sim.ents[id]
		if e["k"] == "r" and e.get("rtype", "") == "mountain":
			var sz: int = sim.size_of(e)
			for y in range(maxi(e["ty"], 0), mini(e["ty"] + sz, n)):
				for x in range(maxi(e["tx"], 0), mini(e["tx"] + sz, n)):
					near_peak[y * n + x] = 255
					rocky.append(y * n + x)
	_spread(near_peak, rocky, n)


## Fills outward from the tiles given, 51 less a tile.
static func _spread(a: PackedByteArray, front: Array, n: int) -> void:
	for v in [204, 153, 102, 51]:
		var nxt: Array = []
		for i in front:
			var x: int = i % n
			if x > 0 and a[i - 1] == 0:
				a[i - 1] = v
				nxt.append(i - 1)
			if x < n - 1 and a[i + 1] == 0:
				a[i + 1] = v
				nxt.append(i + 1)
			if i >= n and a[i - n] == 0:
				a[i - n] = v
				nxt.append(i - n)
			if i + n < n * n and a[i + n] == 0:
				a[i + n] = v
				nxt.append(i + n)
		front = nxt


## Is the view turning right now? (The game tells us each frame; only a change reaches the shader.)
var _turning := false
func set_turning(on: bool) -> void:
	if on != _turning:
		_turning = on
		(material as ShaderMaterial).set_shader_parameter("turning", on)


## The view was turned: the map's outline moves, and the shader looks up tiles the turned way.
func update_view() -> void:
	var n: int = _game.sim.N
	polygon = PackedVector2Array([_game.iso(0, 0), _game.iso(n, 0), _game.iso(n, n), _game.iso(0, n)])
	(material as ShaderMaterial).set_shader_parameter("view_rot", Vector2(cos(_game.view_angle), sin(_game.view_angle)))
	(material as ShaderMaterial).set_shader_parameter("draw_water", _game.view_angle != 0.0)


## Bare, packed earth around buildings: a tile round each (two round a Village Center); fields and walls
## have their own look and are left out. Called every frame: nothing happens until the game's count of
## building changes moves on (game.buildings_ver(): one number to compare, not a walk through everyone
## on the map), and then only the buildings that came, went or changed kind are worked in or out (each
## tile counts the buildings wearing it). The map picture goes to the graphics card again only when a
## tile really became worn or grew back: not when a building is finished, or a wall or a field is put up.
func update_worn(force := false) -> void:
	var sim: Sim = game.sim
	var ver: int = game.buildings_ver()
	var n: int = sim.N
	if _worn_n != n or _worn_sim != sim:
		force = true
	if ver == _worn_for and not force:
		return
	_worn_for = ver
	var changed := false
	if force:
		_worn_n = n
		_worn_sim = sim
		_worn_b.clear()
		_worn_cnt.resize(n * n)
		_worn_cnt.fill(0)
		worn.resize(n * n)
		worn.fill(0)
		_data = map_img.get_data()
		for i in n * n:
			_data[i * 4 + 3] = 0
		changed = true
	var ents: Dictionary = sim.ents
	var grid: Array = sim._bgrid.values()
	var count := 0
	for bl in grid:
		for id in bl:
			var b = ents.get(id)
			if b == null:
				continue
			count += 1
			var old = _worn_b.get(id)
			if old != null:
				if old[0] == b["type"] and old[1] == b["owner"]:
					continue
				changed = _worn_add(old, -1, n) or changed      # (upgraded or taken over: worked out again)
			var d: Dictionary = sim.bdef(b)
			var rec: Array = [b["type"], b["owner"], 0, 0, 0, 0]
			if not (d.get("flat", false) or d.has("wall")):
				var sz := sim.size_of(b)
				var pad := 2 if d.get("is_capital", false) else 1
				var btx: int = b["tx"]
				var bty: int = b["ty"]
				rec[2] = maxi(btx - pad, 0)
				rec[3] = mini(btx + sz + pad, n)
				rec[4] = maxi(bty - pad, 0)
				rec[5] = mini(bty + sz + pad, n)
				changed = _worn_add(rec, 1, n) or changed
			_worn_b[id] = rec
	if count != _worn_b.size():
		# (some are gone: which)
		var seen := {}
		for bl in grid:
			for id in bl:
				seen[id] = true
		for id in _worn_b.keys():
			if not seen.has(id):
				changed = _worn_add(_worn_b[id], -1, n) or changed
				_worn_b.erase(id)
	if changed:
		map_img.set_data(n, n, false, Image.FORMAT_RGBA8, _data)
		map_tex.update(map_img)


var _worn_b: Dictionary = {}              # building id -> [type, owner, x0, x1, y0, y1] (the tiles it wears; x0 == x1: none)
var _worn_cnt := PackedInt32Array()       # per tile: how many buildings wear it
var _worn_n := 0
var _worn_sim = null
var _data := PackedByteArray()            # the map picture's bytes (alpha: worn)


## A building's tiles worked in (by = 1) or out (-1): true if a tile became worn or grew back.
func _worn_add(rec: Array, by: int, n: int) -> bool:
	var flipped := false
	for y in range(rec[4], rec[5]):
		for x in range(rec[2], rec[3]):
			var i: int = y * n + x
			var c := _worn_cnt[i] + by
			_worn_cnt[i] = c
			if by > 0 and c == 1:
				worn[i] = 1
				_data[i * 4 + 3] = 255
				flipped = true
			elif by < 0 and c == 0:
				worn[i] = 0
				_data[i * 4 + 3] = 0
				flipped = true
	return flipped
