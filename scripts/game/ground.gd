extends Polygon2D
## The ground, drawn by one shader instead of a grid of diamond tiles: grass, sand and dirt run into
## each other in ragged, dithered patches (the lookup into the map is bent by noise), grass is lush and
## dark beside water and pale and dry far from it (from the soil map), the surfaces are mottled and
## speckled, and the ground is worn to bare earth around buildings. Everything snaps to the 2-pixel
## art grid, so it stays pixel art. Water is drawn on top by the shoreline tiles, over a wet-sand bed.
## Settings > Graphics > Ground: "Natural" (this) or "Classic tiles" (the old tile map).

var game
var _worn_idx := PackedInt32Array()     # the tiles worn at the last update (cleared at the next)
var map_img: Image          # R: terrain kind, A: worn by buildings (255) or not
var map_tex: ImageTexture
var soil_tex: ImageTexture
var _worn_for := -1         # building count the worn ground was last worked out for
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
	float soil = texture(soil_tex, (t + vec2(n1, n2) * 0.8) / n_tiles).r;
	float mott = texture(noise_tex, t * 0.23 + vec2(0.5, 0.2)).r;
	// (the dither between shades of grass: steady while turning, or the bands crawl)
	float d = turning ? 0.5 : bayer(px);
	vec3 col;
	if (kind == 0) {
		// grass: pale and dry (0) .. deep green (1), in 5 dithered bands
		float s = clamp(soil * 1.05 + (mott - 0.5) * 0.35, 0.0, 1.0) * 4.0;
		float band = floor(s + d - 0.5);
		vec3 g0 = vec3(0.80, 0.72, 0.44);
		vec3 g1 = vec3(0.70, 0.70, 0.36);
		vec3 g2 = vec3(0.56, 0.66, 0.29);
		vec3 g3 = vec3(0.43, 0.60, 0.24);
		vec3 g4 = vec3(0.33, 0.52, 0.21);
		col = g4;
		if (band <= 0.0) { col = g0; }
		else if (band <= 1.0) { col = g1; }
		else if (band <= 2.0) { col = g2; }
		else if (band <= 3.0) { col = g3; }
		// blades of grass: darker and lighter flecks
		if (h < 0.07) col *= 0.82;
		else if (h > 0.965) col = mix(col, vec3(0.86, 0.88, 0.52), 0.45);
	} else if (kind == 1 || kind == 3) {
		// sand (and the wet sand under the water)
		col = vec3(0.86, 0.74, 0.53);
		if (kind == 3) { col = vec3(0.76, 0.65, 0.46); }
		if (mott > 0.62 && d > 0.4) col *= 1.04;
		if (mott < 0.36 && d > 0.4) col *= 0.95;
		if (h < 0.035) col *= 0.86;
		else if (h > 0.985) col *= 1.08;
		// wind ripples
		if (fract(t.x * 1.7 + t.y * 0.6 + n3 * 1.5) < 0.06 && h > 0.4) col *= 0.93;
	} else {
		// dirt
		col = vec3(0.68, 0.54, 0.38);
		if (mott > 0.6 && d > 0.4) col *= 1.05;
		if (mott < 0.38 && d > 0.4) col *= 0.93;
		if (h < 0.04) col = vec3(0.52, 0.40, 0.28);
		else if (h > 0.975) col = vec3(0.80, 0.70, 0.56);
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
		} else if (wf >= 0.36) {
			col = wf > 0.45 ? vec3(166.0, 140.0, 96.0) / 255.0 : vec3(186.0, 160.0, 112.0) / 255.0;
		} else if (wf >= 0.28 && (turning ? h > 0.5 : mod(px.x + px.y, 2.0) == 0.0)) {
			col = mix(col, vec3(186.0, 160.0, 112.0) / 255.0, 0.6);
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
	_worn_idx.clear()
	var soil_img := Image.create(n, n, false, Image.FORMAT_L8)
	for y in n:
		for x in n:
			var i := y * n + x
			map_img.set_pixel(x, y, Color8(sim.terrain[i], 0, 0, 0))
			soil_img.set_pixel(x, y, Color8(int(sim.soil[i] * 255 / 100), 0, 0))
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
	material = mat
	_game = g
	update_view()
	update_worn(true)


var _game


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


## Bare, packed earth around buildings: a tile round each (two round a Village Center). Worked out
## again whenever the number of buildings changes (fields have their own look and are left out).
func update_worn(force := false) -> void:
	var sim: Sim = game.sim
	var count := 0
	var ents: Dictionary = sim.ents
	for id in sim.active:
		if ents[id]["k"] == "b":
			count += 1
	if count == _worn_for and not force:
		return
	_worn_for = count
	# (straight in the image's bytes, and only the tiles worn last time cleared: reading and writing
	# every pixel one by one took over 10 ms at the population cap, all in one frame)
	var n: int = sim.N
	worn.resize(n * n)
	worn.fill(0)
	var data := map_img.get_data()
	for i in _worn_idx:
		data[i * 4 + 3] = 0
	_worn_idx.clear()
	for id in sim.active:
		var b: Dictionary = ents[id]
		if b["k"] != "b":
			continue
		var d: Dictionary = sim.bdef(b)
		if d.get("flat", false) or d.has("wall"):
			continue
		var sz := sim.size_of(b)
		var pad := 2 if d.get("is_capital", false) else 1
		var btx: int = b["tx"]
		var bty: int = b["ty"]
		for y in range(maxi(bty - pad, 0), mini(bty + sz + pad, n)):
			for x in range(maxi(btx - pad, 0), mini(btx + sz + pad, n)):
				var i := y * n + x
				if worn[i] == 0:
					worn[i] = 1
					data[i * 4 + 3] = 255
					_worn_idx.append(i)
	map_img.set_data(n, n, false, Image.FORMAT_RGBA8, data)
	map_tex.update(map_img)
