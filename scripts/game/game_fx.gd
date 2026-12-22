extends "res://scripts/game/game_units.gd"
## Part 8: effects: famine, disasters, weather, scenery and life, sparks.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.


func _feast_progress(e: Dictionary) -> float:
	var span := maxf(1.0, float(int(e.get("feast_until", 0)) - int(e.get("feast_from", 0))))
	return clampf(float(sim.tick - int(e.get("feast_from", sim.tick))) / span, 0.0, 1.0)


func _spawn_blood(at: Vector2, n: int, spread := 1.0) -> void:
	if _sparks.size() > 300:
		return
	var now := Time.get_ticks_msec()
	for i in n:
		var c: Color = BLOOD[randi() % BLOOD.size()]
		_sparks.append([at, now - randi() % 80, c, randi() % 1000, spread])


func _cannibal_fx(e: Dictionary, p: Vector2, fh: float) -> void:
	if not _f_blood:
		return
	var now := Time.get_ticks_msec()
	if e["st"] == "cannibal":
		_feast_seen.erase(e["id"])
		var t: Dictionary = sim.ents.get(int(e["tgt"]), {})
		# each blow: a spray of blood off the victim, and drops on the ground under them
		if not t.is_empty() and sim.tick - e["act_tick"] <= 1 and int(_bite_seen.get(e["id"], -1)) != e["act_tick"]:
			_bite_seen[e["id"]] = e["act_tick"]
			var tp := unit_screen(t)
			_spawn_blood(tp + Vector2(0, -fh * 0.5), 10, 1.3)
			_hit_until[t["id"]] = now + 160
			for k in 3:
				_drops.append([tp + Vector2(randf_range(-8, 8), randf_range(-3, 3)), now])
		return
	# the kill: a burst as the body drops
	var bd: Dictionary = e.get("body", {})
	if bd.is_empty():
		return
	var bp := iso(float(bd.x) / Sim.M, float(bd.y) / Sim.M)
	if not _feast_seen.has(e["id"]):
		_feast_seen[e["id"]] = true
		_spawn_blood(bp + Vector2(0, -6), 26, 1.8)
	# eating: bits of blood flung up as they tear at it, every so often
	if now >= int(_gore_t.get(e["id"], 0)):
		_gore_t[e["id"]] = now + 260 + randi() % 260
		_spawn_blood(bp + Vector2(_face(e) * -3, -4), 4 + randi() % 4, 0.8)


## Blood dripped on the ground during the attack: dark spots that dry up over 20 seconds.
func _draw_drops() -> void:
	if _drops.is_empty() or not _f_blood:
		return
	var now := Time.get_ticks_msec()
	var keep := []
	for dr in _drops:
		var age := float(now - int(dr[1])) / 20000.0
		if age >= 1.0:
			continue
		keep.append(dr)
		var c: Color = BLOOD[2]
		c.a = 0.85 * (1.0 - age)
		draw_rect(Rect2((dr[0] / 2.0).floor() * 2.0, Vector2(2, 2)), c)
	_drops = keep


## Blood around the mouth, down the chest and on the hands of a villager who ate someone; it fades
## over the last 30 seconds.
func _draw_bloodied(e: Dictionary, p: Vector2, fh: float, foot: float) -> void:
	var left := float(int(e.get("bloody_until", 0)) - sim.tick)
	var a := clampf(left / (30.0 * Sim.TPS), 0.0, 1.0)
	if e["st"] == "feast":
		a = clampf(0.35 + _feast_progress(e) * 0.8, 0.0, 1.0)     # bloodier with every mouthful
	var top := p.y - fh + foot
	var s: float = float(_face(e))
	for px in [[0, 8, 0], [2, 8, 1], [-2, 10, 0], [0, 12, 2], [-2, 14, 1], [2, 16, 0], [0, 18, 3], [4, 16, 1], [6, 16, 0], [6, 18, 2], [-6, 16, 1]]:
		var col: Color = BLOOD[int(px[2])]
		col.a = a * 0.95
		draw_rect(Rect2(Vector2(p.x + float(px[0]) * s - 1.0, top + float(px[1])), Vector2(2, 2)), col)


## Old blood where someone was eaten: fades away over a couple of minutes.
func _draw_stains(view: Rect2) -> void:
	if sim.stains.is_empty() or not Settings.get_v("blood"):
		return
	var keep := float(Mods.data.game.get("hunger", {}).get("stain_seconds", 120)) * Sim.TPS
	for st in sim.stains:
		var c := iso(float(st.x) / Sim.M, float(st.y) / Sim.M)
		if not view.has_point(c):
			continue
		var a := clampf(1.0 - float(sim.tick - int(st.tick)) / keep, 0.0, 1.0)
		_draw_blood_pool(c + Vector2(0, 5), int(st.seed), 1.2, a * 0.85)


## The fallen villager a hunger-mad one is eating: lying on the ground, greyed (no gore).
func _draw_body(b: Dictionary, owner: int) -> void:
	var d: Dictionary = Mods.data.units.get(str(b.get("type", "villager")), {})
	var tex := Mods.team_tex_slot(civ_art(owner, d.get("sprite", "")), owner)
	if tex == null:
		return
	var frames := maxi(1, int(d.get("frames", 5)))
	var fw := tex.get_width() / frames
	var fh := tex.get_height() / maxi(1, int(d.get("rows", 1)))
	var p := iso(float(b.x) / Sim.M, float(b.y) / Sim.M)
	var side := 1.0 if _face(b) > 0 else -1.0
	draw_set_transform(p + Vector2(0, -3), side * PI / 2.0, Vector2(1, 1))
	draw_texture_rect_region(tex, Rect2(-fw / 2.0, -fh * 0.55, fw, fh), Rect2(0, 0, fw, fh), Color(0.62, 0.6, 0.58, 0.95))
	# torn open where they're being eaten: red patches over the chest and belly that spread
	if _f_blood:
		var g := clampf(float(b.get("eaten", 0.0)), 0.0, 1.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(b.get("x", 0)) * 31 + int(b.get("y", 0))
		for i in int(4 + g * 14):
			var q := Vector2(rng.randf_range(-fw * 0.18, fw * 0.18), rng.randf_range(-fh * 0.3, fh * 0.12))
			var col: Color = BLOOD[rng.randi() % BLOOD.size()]
			col.a = 0.95
			draw_rect(Rect2((q / 2.0).floor() * 2.0, Vector2(2, 2) * (1 + rng.randi() % 2)), col)
		if g > 0.4:
			draw_rect(Rect2(Vector2(-3, -fh * 0.16), Vector2(6, 4)), Color8(70, 8, 10, 230))     # the opened belly
			draw_rect(Rect2(Vector2(-1, -fh * 0.16 + 1), Vector2(3, 2)), Color8(190, 120, 110, 230))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)


## Snow falling in winter, a few leaves drifting down in autumn (screen space, purely for looks).
func _draw_weather(ci: CanvasItem) -> void:
	var _t0 := Time.get_ticks_usec()
	_draw_weather_inner(ci)
	_perf("weather", _t0)


func _draw_weather_inner(ci: CanvasItem) -> void:
	if sim == null or sim.season_ticks <= 0:
		return
	if Settings.get_v("gpu_weather"):
		if _gpu_weather(ci):
			return
	elif _gw_item.is_valid():
		RenderingServer.canvas_item_set_visible(_gw_item, false)
	if sim.disaster.get("active", false) and sim.disaster.id == "blizzard":
		_draw_blizzard(ci)
		return
	if not Settings.get_v("weather") or _fx == 0:
		return
	var sn := sim.season()
	var vp := get_viewport_rect().size
	var t := Time.get_ticks_msec() / 1000.0
	if sn == "winter":
		var gust := sin(t * 0.25) * 30.0
		var flake := _dot_tex()       # (a dot from a picture: hundreds of them are one order to the graphics card)
		for i in int(300 * _fxm):
			var sx := fposmod(i * 97.13 + sin(t * 0.7 + i) * 18.0 + t * (12.0 + gust), vp.x)
			var sy := fposmod(i * 53.71 + t * (30.0 + (i % 5) * 11.0), vp.y)
			var r := (1.0 + (i % 4) * 0.55) * 1.35      # (a little wider than the flake: the dot fades out at its edge)
			ci.draw_texture_rect(flake, Rect2(sx - r, sy - r, r * 2.0, r * 2.0), false, Color(1, 1, 1, 0.5 + (i % 3) * 0.15))
	elif sn == "autumn":
		var cols := [Color8(204, 112, 40), Color8(222, 160, 60), Color8(170, 74, 36)]
		for i in int(45 * _fxm):
			var sx := fmod(i * 211.7 + t * 22.0 + sin(t * 1.3 + i) * 30.0, vp.x)
			var sy := fmod(i * 131.3 + t * (34.0 + (i % 4) * 8.0), vp.y)
			var a := t * 2.0 + i
			var d := Vector2(cos(a), sin(a) * 0.5) * 3.0
			ci.draw_colored_polygon(PackedVector2Array([Vector2(sx, sy) - d, Vector2(sx, sy) + Vector2(-d.y, d.x) * 0.6, Vector2(sx, sy) + d,
				Vector2(sx, sy) - Vector2(-d.y, d.x) * 0.6]), cols[i % 3])


# ---------------------------------------------------------------- weather on the graphics card
## (setting gpu_weather) Winter snow and the blizzard as one fixed mesh under the overlay: every flake
## or streak is a quad whose place the shader works out from the time, with the same sums as
## _draw_weather / _draw_blizzard. The script only sets a few numbers a frame. Returns true when it
## drew (or rightly drew nothing); false to fall back to the old path (autumn leaves).
var _gw_item := RID()
var _gw_parent := RID()
var _gw_mat: ShaderMaterial
var _gw_key := ""
var _gw_mesh: ArrayMesh

## (Kept robust across graphics drivers: the vertex data is two small whole numbers in the mesh's own
## float positions, all sums in float, and every time-dependent offset is wrapped on the CPU (in
## doubles) to below the screen size before it goes into a uniform, so the shader never sees the
## time itself or products of it in the hundreds of thousands, nor large arguments to mod() or sin().)
const _GW_SHADER := """
shader_type canvas_item;
uniform vec2 vp;
uniform float mode;
uniform float f;
uniform float gust;
// snow: sin phase, x drift, y fall (base and per i%5 step)
uniform float s_ph;
uniform float s_x;
uniform float s_y0;
uniform float s_y1;
// streaks: x (base and per i%6 step), y (base and per i%6 step); gusts: x base, x per index, y
uniform float b_x0;
uniform float b_x1;
uniform float b_y0;
uniform float b_y1;
uniform float g_x0;
uniform float g_x1;
uniform float g_y;
float wrap(float x, float m) {
	return x - m * floor(x / m);
}
void vertex() {
	float fi = floor(VERTEX.x + 0.5);
	float code = floor(VERTEX.y + 0.5);
	float kind = floor((code + 0.5) / 4.0);
	float corner = code - kind * 4.0;
	vec2 c = vec2((corner > 0.5 && corner < 2.5) ? 1.0 : -1.0, corner > 1.5 ? 1.0 : -1.0);
	if (mode < 0.5) {
		float sx = wrap(fi * 97.13 + sin(s_ph + fi) * 18.0 + s_x, vp.x);
		float sy = wrap(fi * 53.71 + s_y0 + wrap(fi, 5.0) * s_y1, vp.y);
		float r = (1.0 + wrap(fi, 4.0) * 0.55) * 1.35;
		VERTEX = vec2(sx, sy) + c * r;
		UV = c * 0.5 + 0.5;
		COLOR = vec4(1.0, 1.0, 1.0, 0.5 + wrap(fi, 3.0) * 0.15);
	} else if (kind > 2.5) {
		// the gloom: 0 all over, 1..24 the edges (6 bands x 4 sides), 25 the white-out
		vec2 p0 = vec2(0.0);
		vec2 p1 = vp;
		COLOR = vec4(0.55, 0.62, 0.72, f * 0.28);
		if (fi > 0.5 && fi < 24.5) {
			float k = floor((fi - 1.0 + 0.5) / 4.0);
			float side = fi - 1.0 - k * 4.0;
			float g = 140.0 * (1.0 - k / 6.0);
			COLOR = vec4(0.82, 0.86, 0.93, f * 0.09);
			if (side < 0.5) { p1 = vec2(vp.x, g); }
			else if (side < 1.5) { p0 = vec2(0.0, vp.y - g); }
			else if (side < 2.5) { p1 = vec2(g, vp.y); }
			else { p0 = vec2(vp.x - g, 0.0); }
		} else if (fi > 24.5) {
			COLOR = vec4(0.93, 0.96, 1.0, f * 0.22 * gust);
		}
		VERTEX = mix(p0, p1, c * 0.5 + 0.5);
	} else {
		vec2 a;
		vec2 b;
		float w;
		if (kind > 1.5) {
			float y = wrap(fi * 61.3 + g_y, vp.y);
			float x = wrap(fi * 211.7 + g_x0 + fi * g_x1, vp.x + 400.0) - 200.0;
			a = vec2(x, y);
			b = a + vec2(140.0, 20.0);
			w = 2.0;
			COLOR = vec4(1.0, 1.0, 1.0, f * 0.25 * gust);
		} else {
			float m6 = wrap(fi, 6.0);
			float sx = wrap(fi * 97.13 + b_x0 + m6 * b_x1, vp.x + 100.0) - 50.0;
			float sy = wrap(fi * 53.71 + b_y0 + m6 * b_y1, vp.y);
			float ln = 4.0 + wrap(fi, 4.0) * 2.5 + gust * 4.0;
			a = vec2(sx, sy);
			b = a + vec2(ln, ln * 0.42);
			w = 1.5;
			if (kind < 0.5) {
				a.y += 1.0;
				b.y += 1.0;
				COLOR = vec4(0.45, 0.52, 0.62, f * 0.35);
			} else {
				COLOR = vec4(1.0, 1.0, 1.0, f * (0.7 + 0.1 * wrap(fi, 3.0)));
			}
		}
		vec2 d = b - a;
		vec2 nrm = vec2(-d.y, d.x) * (w * 0.5 / max(length(d), 0.0001));
		// corners as in _thick_lines: a+n, b+n, b-n, a-n
		vec2 p = (corner < 0.5 || corner > 2.5) ? a : b;
		VERTEX = p + ((corner < 1.5) ? nrm : -nrm);
	}
}
"""


## One quad per entry of kinds: [kind, count] in drawing order; the shader reads (index, corner + 4 kind).
func _gw_build(kinds: Array) -> ArrayMesh:
	var vs := PackedVector2Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for kc in kinds:
		for i in int(kc[1]):
			var k := vs.size()
			for corner in 4:
				vs.append(Vector2(i, corner + 4 * int(kc[0])))
				uv.append(Vector2(1 if corner == 1 or corner == 2 else 0, 1 if corner >= 2 else 0))
			idx.append_array([k, k + 1, k + 2, k, k + 2, k + 3])
	if vs.is_empty():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _gw_material() -> ShaderMaterial:
	if _gw_mat == null:
		var sh := Shader.new()
		sh.code = _GW_SHADER
		_gw_mat = ShaderMaterial.new()
		_gw_mat.shader = sh
	return _gw_mat


func _gpu_weather(ci: CanvasItem) -> bool:
	var blizzard: bool = sim.disaster.get("active", false) and sim.disaster.id == "blizzard"
	var on: bool = Settings.get_v("weather") and _fx != 0
	var key := ""
	if blizzard:
		var n := int((650 if int(Settings.get_v("detail_level")) != 0 else 280) * _fxm) if on else 0
		key = "b%d" % n
	elif on and sim.season() == "winter":
		key = "s%d" % int(300 * _fxm)
	elif on and sim.season() == "autumn":
		if _gw_item.is_valid():
			RenderingServer.canvas_item_set_visible(_gw_item, false)
		return false        # (the autumn leaves: 45 of them, left to the old path)
	if key == "":
		if _gw_item.is_valid():
			RenderingServer.canvas_item_set_visible(_gw_item, false)
		return true
	var prid := ci.get_canvas_item()
	if not _gw_item.is_valid() or _gw_parent != prid:
		if _gw_item.is_valid():
			RenderingServer.free_rid(_gw_item)
		_gw_item = RenderingServer.canvas_item_create()
		_gw_parent = prid
		RenderingServer.canvas_item_set_parent(_gw_item, prid)
		# under the rest of the overlay, as the old path drew the weather first
		RenderingServer.canvas_item_set_draw_behind_parent(_gw_item, true)
		RenderingServer.canvas_item_set_custom_rect(_gw_item, true, Rect2(-100000, -100000, 200000, 200000))
		RenderingServer.canvas_item_set_material(_gw_item, _gw_material().get_rid())
		_gw_key = ""
	if key != _gw_key:
		_gw_key = key
		RenderingServer.canvas_item_clear(_gw_item)
		var n := int(key.substr(1))
		if blizzard:
			_gw_mesh = _gw_build([[3, 26], [0, n], [1, n], [2, 14 if n > 0 else 0]])
		else:
			_gw_mesh = _gw_build([[0, n]])
		if _gw_mesh != null:
			RenderingServer.canvas_item_add_mesh(_gw_item, _gw_mesh.get_rid(), Transform2D(),
				Color.WHITE, RID() if blizzard else _dot_tex().get_rid())
	RenderingServer.canvas_item_set_visible(_gw_item, true)
	var t := Time.get_ticks_msec() / 1000.0
	var vp := get_viewport_rect().size
	var m := _gw_mat
	m.set_shader_parameter("vp", vp)
	m.set_shader_parameter("mode", 1.0 if blizzard else 0.0)
	# (the time-dependent terms of _draw_weather / _draw_blizzard, each wrapped here to the size it is
	# taken modulo of; (a + b) mod m == ((a mod m) + (b mod m)) mod m, so the places are the same)
	if blizzard:
		var gust := 0.5 + 0.5 * sin(t * 0.6) * sin(t * 0.23 + 1.0)
		var wx := vp.x + 100.0
		m.set_shader_parameter("f", disaster_strength())
		m.set_shader_parameter("gust", gust)
		m.set_shader_parameter("b_x0", fposmod(t * 260.0 * (1.0 + gust), wx))
		m.set_shader_parameter("b_x1", fposmod(t * 70.0 * (1.0 + gust), wx))
		m.set_shader_parameter("b_y0", fposmod(t * 260.0 * 0.42, vp.y))
		m.set_shader_parameter("b_y1", fposmod(t * 70.0 * 0.42, vp.y))
		m.set_shader_parameter("g_x0", fposmod(t * 600.0, vp.x + 400.0))
		m.set_shader_parameter("g_x1", fposmod(t * 20.0, vp.x + 400.0))
		m.set_shader_parameter("g_y", fposmod(t * 40.0, vp.y))
	else:
		var g := sin(t * 0.25) * 30.0
		m.set_shader_parameter("s_ph", fposmod(t * 0.7, TAU))
		m.set_shader_parameter("s_x", fposmod(t * (12.0 + g), vp.x))
		m.set_shader_parameter("s_y0", fposmod(t * 30.0, vp.y))
		m.set_shader_parameter("s_y1", fposmod(t * 11.0, vp.y))
	return true


# ---------------------------------------------------------------- natural disasters (drawing)
## 0 -> 1 over the first 5 s of a disaster, back to 0 over the last 5 s.
func disaster_strength() -> float:
	var d: Dictionary = sim.disaster
	if not d.get("active", false):
		return 0.0
	var t := tick_f()
	return clampf((t - float(d.start)) / 50.0, 0.0, 1.0) * clampf((float(d.end) - t) / 50.0, 0.0, 1.0) \
		if d.id != "wildfire" else 1.0


func _draw_flood() -> void:
	if sim.flood_mask.is_empty():
		return
	var n := int(sim.disaster.get("n", 0))
	if _flood_for != n or _flood_tex == null:
		_flood_for = n
		var img := Image.create(sim.N, sim.N, false, Image.FORMAT_RGBA8)
		for y in sim.N:
			for x in sim.N:
				if sim.flood_mask[y * sim.N + x] != 0:
					img.set_pixel(x, y, Color(0.27, 0.56, 0.70, 1.0))
		# 4 pixels a tile, smoothed: rounded shores instead of a staircase of diamonds
		img.resize(sim.N * 4, sim.N * 4, Image.INTERPOLATE_BILINEAR)
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if c.a > 0.0:
					c.a = clampf((c.a - 0.25) * 2.0, 0.0, 1.0)
					img.set_pixel(x, y, Color(0.27, 0.56, 0.70, c.a))
		_flood_tex = ImageTexture.create_from_image(img)
	var f := disaster_strength()
	var t := Time.get_ticks_msec() / 1000.0
	# the muddy water, swelling and shimmering a little
	var a := f * (0.8 + 0.06 * sin(t * 1.7))
	draw_set_transform_matrix(tile_xform())
	draw_texture_rect(_flood_tex, Rect2(0, 0, sim.N, sim.N), false, Color(1, 1, 1, a))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if _lod or f <= 0.05 or _fx == 0:
		return
	# ripples drifting downstream
	var box := visible_tiles(_view_rect().grow(32))
	for ty in range(box[2], box[3] + 1):
		for tx in range(box[0], box[1] + 1):
			if sim.flood_mask[ty * sim.N + tx] == 0:
				continue
			var h := ((tx * 73856093) ^ (ty * 19349663)) & 0xffff
			if h % 5 != 0:
				continue
			var ph := fmod(t * 0.5 + (h % 97) / 97.0, 1.0)
			var c := iso(tx + 0.5, ty + 0.5) + Vector2(-8 + ph * 16, -2 + (h % 7) - 3)
			draw_line(c, c + Vector2(7, 0), Color(0.8, 0.92, 1.0, 0.8 * f * sin(ph * PI)), 1.0)


func _draw_scorch(view: Rect2) -> void:
	for st in sim.scorch:
		var c := iso(float(st.x) + 0.5, float(st.y) + 0.5)
		if not view.has_point(c):
			continue
		var age := float(sim.tick - int(st.tick)) / (300.0 * Sim.TPS)
		var a := clampf(1.0 - age, 0.0, 1.0)
		_ellipse_fill(c + Vector2(0, 2), 15, 7, Color(0.12, 0.09, 0.07, 0.65 * a))
		_ellipse_fill(c + Vector2(2, 1), 9, 4, Color(0.25, 0.2, 0.17, 0.5 * a))
		# a charred stump
		draw_rect(Rect2(c + Vector2(-1, -4), Vector2(3, 5)), Color(0.15, 0.1, 0.07, a))


func _ellipse_fill(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in 24:
		var an := k * TAU / 24.0
		pts.append(c + Vector2(cos(an) * rx, sin(an) * ry))
	draw_colored_polygon(pts, col)


func _draw_disaster_world(view: Rect2) -> void:
	var d: Dictionary = sim.disaster
	if not d.get("active", false):
		return
	match d.id:
		"wildfire":
			_draw_fire(view)
		"locusts":
			_draw_locusts(view)
		"flood":
			_draw_flooded_fields(view)


## Flooded fields: the water over the rows, a few green tips poking out.
func _draw_flooded_fields(view: Rect2) -> void:
	var f := disaster_strength()
	var t := Time.get_ticks_msec() / 1000.0
	for fid in sim.disaster.get("fields", []):
		var e = sim.ents.get(fid)
		if e == null:
			continue
		var n := sim.size_of(e)
		var c := iso(e["tx"] + n * 0.5, e["ty"] + n * 0.5)
		if not view.has_point(c):
			continue
		var pts := PackedVector2Array([iso(e["tx"], e["ty"]), iso(e["tx"] + n, e["ty"]), iso(e["tx"] + n, e["ty"] + n), iso(e["tx"], e["ty"] + n)])
		draw_colored_polygon(pts, Color(0.27, 0.56, 0.70, 0.82 * f))
		if _lod:
			continue
		for k in 9:
			var p := iso(e["tx"] + 0.4 + (k % 3) * (n - 0.8) / 2.0, e["ty"] + 0.4 + (k / 3) * (n - 0.8) / 2.0)
			draw_line(p, p + Vector2(0, -3), Color(0.45, 0.65, 0.3, f), 1.0)
		for k in 4:
			var ph := fmod(t * 0.4 + k * 0.25 + fid * 0.13, 1.0)
			var p := c + Vector2(-20 + ph * 40, -10 + k * 6)
			draw_line(p, p + Vector2(8, 0), Color(0.82, 0.93, 1.0, 0.7 * f * sin(ph * PI)), 1.0)


## A soft round shadow for under a unit's feet (made once).
func _shadow_tex() -> Texture2D:
	if _shadow == null:
		var img := Image.create(24, 10, false, Image.FORMAT_RGBA8)
		for y in 10:
			for x in 24:
				var dx := (x + 0.5 - 12.0) / 12.0
				var dy := (y + 0.5 - 5.0) / 5.0
				var d := dx * dx + dy * dy
				img.set_pixel(x, y, Color(0.05, 0.04, 0.02, clampf(0.75 * (1.0 - d * d), 0.0, 0.55)))
		_shadow = ImageTexture.create_from_image(img)
	return _shadow


func _build_decor() -> void:
	_decor_tex = load("res://mods/core/sprites/tiles/decor.png")
	var f := FileAccess.open("res://mods/core/sprites/tiles/decor.json", FileAccess.READ)
	if _decor_tex == null or f == null:
		return
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	var rects := {}                # name -> [Rect2 per frame]
	for k in data:
		var arr := []
		for r in data[k]:
			arr.append(Rect2(r[0], r[1], r[2], r[3]))
		rects[k] = arr
	_decor_names = data.keys()
	# per kind, worked out once (the draw loop runs for every tile in view every frame): is it a flower,
	# is it small (left out when zoomed far out), its pictures, and its pictures when dry
	_decor_flower.clear()
	_decor_small.clear()
	_decor_frames.clear()
	_decor_dry.clear()
	_decor_tall.clear()
	for nm0 in _decor_names:
		var nm: String = nm0
		_decor_flower.append(nm.begins_with("flowers"))
		var high: float = rects[nm][0].size.y
		_decor_tall.append(2 if high > 48.0 else (1 if high > 26.0 else 0))
		var cut := nm.rfind("_")
		var dn := nm.left(cut) + "_dry" + nm.substr(cut)      # (its picture for autumn and winter, if it has one)
		if not rects.has(dn):
			dn = nm
		_decor_frames.append(rects[nm])
		_decor_dry.append(rects[dn])
		_decor_small.append([_is_small(nm), _is_small(dn)])
	var idx_of := {}
	for i in _decor_names.size():
		idx_of[_decor_names[i]] = i
	var kinds := {}                # name without its number -> its pictures' places in the list
	for nm0 in _decor_names:
		var base := str(nm0).left(str(nm0).rfind("_"))
		if not kinds.has(base):
			kinds[base] = []
		kinds[base].append(idx_of[nm0])
	var n: int = sim.N
	_decor.resize(n * n)
	_decor.fill(-1)
	_decor_off.resize(n * n)
	# where things grow together: two soft patterns over the land, a few tiles across
	var pa := FastNoiseLite.new()
	pa.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	pa.fractal_type = FastNoiseLite.FRACTAL_NONE
	pa.frequency = 0.075
	pa.seed = sim.map_seed & 0xffff
	var pb: FastNoiseLite = pa.duplicate()
	pb.frequency = 0.06
	pb.seed = (sim.map_seed & 0xffff) + 101
	var pick := func(prefix: String, h: int, count: int) -> int:
		return int(idx_of.get("%s_%d" % [prefix, h % count], -1))
	var yellow := {idx_of.get("flowers_1", -2): true}
	var stony: bool = sim.map_type in ["mountains", "desert"]
	var near: PackedByteArray = ground.near_water
	var terrain: PackedByteArray = sim.terrain
	for y in n:
		for x in n:
			var i := y * n + x
			var tr: int = terrain[i]
			var h := ((x * 73856093) ^ (y * 19349663) ^ (sim.map_seed * 83492791)) & 0x7fffffff
			var roll := h % 1000
			var h2 := h / 1000
			var shore: bool = near[i] == 204      # (water right beside it)
			var d := -1
			if tr == 3:
				var by_land := false
				for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(2, 0), Vector2i(0, 2)]:
					var xx: int = x + dd.x
					var yy: int = y + dd.y
					if xx >= 0 and yy >= 0 and xx < n and yy < n and sim.terrain[yy * n + xx] != 3:
						by_land = true
				if by_land and roll < 140 and x > 0 and y > 0 and x < n - 1 and y < n - 1:
					d = pick.call("lily", h2, 3)
			elif shore and roll < 520:
				d = pick.call("reeds", h2, 3)
			elif tr == 0:
				var s: int = sim.soil[i]
				if s >= 45:
					if roll < 260: d = pick.call("tuft", h2, 3)
					elif roll < 330: d = pick.call("flowers", h2, 4)
					elif roll < 375: d = pick.call("bush", h2, 2)
					elif roll < 385: d = pick.call("rock", h2, 3)
				else:
					if roll < 170: d = pick.call("tuft_dry", h2, 3)
					elif roll < 200: d = pick.call("bush_dry", h2, 2)
					elif roll < 225: d = pick.call("rock", h2, 3)
					elif roll < 235: d = pick.call("flowers", h2, 4)
			elif tr == 1:
				if roll < 22: d = pick.call("rock", h2, 3)
				elif roll < 70: d = pick.call("scrub", h2, 2)
				elif roll < 77: d = pick.call("boulders", h2, 2)
				elif roll < 105: d = pick.call("tuft_dry", h2, 3)
			elif tr == 2:
				if roll < 40: d = pick.call("rock", h2, 3)
				elif roll < 55: d = pick.call("boulders", h2, 2)
				elif roll < 95: d = pick.call("scrub", h2, 2)
			# (a well mixed number: with a plain product of x and y, stands of bushes stood in rows like an orchard)
			var hm := hash(Vector3i(x, y, sim.map_seed))
			_decor_off[i] = Vector2((hm >> 10) % 27 - 13, (hm >> 15) % 15 - 7)
			var own := _decor_own(tr, shore, i, (hm >> 20) % 1000, pa.get_noise_2d(x, y), pb.get_noise_2d(x, y), x < 1 or y < 1 or x > n - 2 or y > n - 2)
			if yellow.has(d) and (stony or tr != 0):
				d += 1                          # (no yellow specks among the stones: they'd look like gold)
			if own == "-":
				d = -1
			elif own != "":
				var pics: Array = kinds[own]
				d = pics[(hm & 0x3ff) % pics.size()]
			_decor[i] = d


## Left out when zoomed far out?
static func _is_small(nm: String) -> bool:
	for k in ["tuft", "flowers", "lily", "lotus", "stand", "sherds", "bones", "shroom", "anthill", "moss", "fern", "heather", "drift", "stump", "scree", "thorn"]:
		if nm.begins_with(k):
			return true
	return false


## The scenery that belongs to this map type (tools/art/gen_decor.py): the kind for a tile, "" for whatever grows on
## every map, "-" for bare ground. roll 0-999; a, b: the two patterns (about -0.8 .. 0.8), so that things stand in
## stands and meadows with open land between them.
func _decor_own(tr: int, shore: bool, i: int, roll: int, a: float, b: float, rim: bool) -> String:
	var wet: int = ground.near_water[i]
	var rocky: int = ground.near_peak[i]
	match sim.map_type:
		"river":
			if tr == 3:
				return "lotus" if not rim and wet == 255 and a > 0.15 and roll < 260 and _by_land(i) else ""
			if shore:
				if a > -0.15:
					return "papyrus" if roll < 560 else ("drift" if roll < 590 else "")
				return "drift" if roll < 70 else ("papyrus" if roll < 120 else "")
			if tr == 0 and wet >= 153 and a > 0.1:
				return "papyrus" if roll < 260 else ""
			if tr == 0 and b > 0.42 and sim.soil[i] >= 40:
				return "flowers" if roll < 420 else ""
		"desert":
			if tr == 1 and not shore:
				if a > 0.36 and b < 0.2:            # (a few fields of dunes, open sand between)
					return "dune" if roll < 300 else "-"
				if b > 0.25:
					return "thorn" if roll < 210 else ""
				return "bones" if roll < 4 else ("sherds" if roll < 9 else ("thorn" if roll < 18 else ""))
			if tr == 2:
				return "sherds" if roll < 10 else ("bones" if roll < 15 else ("thorn" if roll < 30 else ""))
			if shore and tr == 0:
				return "papyrus" if roll < 180 else ""
		"plains":
			if tr == 0 and not shore:
				if a > 0.26:
					return "stand" if roll < 200 + int((a - 0.26) * 3000.0) else ""
				if b > 0.30:
					return ("flowers_poppy" if a < -0.12 else "flowers_flax") if roll < 150 + int((b - 0.30) * 1100.0) else ""
				return "anthill" if roll < 5 else ("stand" if roll < 22 else "")
		"lakes":
			if tr == 3:
				return "lily" if not rim and a > 0.0 and roll < 380 and _by_land(i) else ""
			if shore:
				return "cattail" if roll < (620 if a > -0.2 else 120) else ("moss" if roll < 680 else "")
			if tr == 0:
				if wet >= 102 and a > 0.15 and roll < 160:
					return "cattail"
				if b > 0.24:
					return "fern" if roll < 330 else ("shroom" if roll < 380 else ("moss" if roll < 400 else ""))
				return "moss" if roll < 9 else ("shroom" if roll < 24 else ("fern" if roll < 44 else ""))
		"mountains":
			if tr == 3 or shore:
				return ""
			if rocky >= 153:
				return "scree" if roll < 170 else ("snowpatch" if roll < 240 and a > -0.1 else "")
			if tr == 2 or rocky > 0:
				return "scree" if roll < 90 else ("heather" if roll < 130 and tr == 0 else "")
			if tr == 0:
				if a > 0.26:
					return "heather" if roll < 180 + int((a - 0.26) * 1300.0) else ""
				if b > 0.30:
					return "flowers_alpine" if roll < 420 else ""
				return "stump" if roll < 6 else ""
	return ""


func _by_land(i: int) -> bool:
	var n: int = sim.N
	return sim.terrain[i - 1] != 3 or sim.terrain[i + 1] != 3 or sim.terrain[i - n] != 3 or sim.terrain[i + n] != 3


func _draw_decor(view: Rect2) -> void:
	if _decor.is_empty() or _decor_tex == null or not Settings.get_v("scenery"):
		return
	var box := visible_tiles(view.grow(64))
	var small_ok := not _lod                       # tufts and flowers vanish when zoomed far out
	var t := Time.get_ticks_msec() / 1000.0
	var n: int = sim.N
	var worn: PackedByteArray = ground.worn if ground != null else PackedByteArray()
	# the seasons: flowers in spring and summer (fewer in autumn, none in winter); grass and bushes
	# dry and golden in autumn and winter
	var sn := sim.season() if sim.season_ticks > 0 else "summer"
	var dry := sn == "autumn" or sn == "winter"
	var winter := sn == "winter"
	var autumn := sn == "autumn"
	var has_worn := not worn.is_empty()
	var occ: PackedInt32Array = sim.occ
	var stand := _stand
	var off := _decor_off
	var frames_of: Array = _decor_dry if dry else _decor_frames
	var small_i := 1 if dry else 0
	var tex := _decor_tex
	# (iso() written out: a step along either side of the map is always the same step on screen)
	var o := iso(0.5, 0.5)
	var ax := iso(1.5, 0.5) - o
	var ay := iso(0.5, 1.5) - o
	var gust: float = t * 1.6
	for ty in range(box[2], box[3] + 1):
		var row := ty * n
		var o_row := o + ay * ty
		for tx in range(box[0], box[1] + 1):
			var i := row + tx
			var di: int = _decor[i]
			if di < 0 or occ[i] != 0 or stand[i] != 0:
				continue
			if _decor_flower[di] and (winter or (autumn and (tx + ty) % 3 != 0)):
				continue
			if not small_ok and _decor_small[di][small_i]:
				continue
			if has_worn and worn[i] != 0:
				continue      # (the packed ground round buildings is kept clear)
			var frames: Array = frames_of[di]
			var fr := 0
			if frames.size() > 1:
				# a gust of wind rolling across the land
				fr = 1 if sin(gust - (tx + ty) * 0.45) > 0.35 else 0
			var r: Rect2 = frames[fr]
			var sz := r.size
			draw_texture_rect_region(tex, Rect2(o_row + ax * tx + off[i] - Vector2(sz.x / 2.0, sz.y - 4.0), sz), r)


## Which scenery stands near a wall or bridge (see _stand in game_base.gd). Called every frame: one number compared
## until a building comes or goes, and then only the walls that did are worked in or out.
func _stand_update() -> void:
	var bver: int = buildings_ver()
	if bver == _stand_bver and _stand_sim == sim and _stand.size() == sim.N * sim.N:
		return
	if just_landed() and _stand_sim == sim and _stand.size() == sim.N * sim.N:
		return                    # (next frame)
	_stand_bver = bver
	var n: int = sim.N
	if _stand_sim != sim or _stand.size() != n * n:
		_stand_sim = sim
		_stand.resize(n * n)
		_stand.fill(0)
		_stand_near.clear()
		_stand_b.clear()
		_stand_ver += 1
	var ents: Dictionary = sim.ents
	var seen := 0
	var changed := false
	var grid: Array = sim._bgrid.values()
	for bl in grid:
		for id in bl:
			var b = ents.get(id)
			if b == null:
				continue
			var kind = _stand_kind.get(b["type"])
			if kind == null:
				var d: Dictionary = sim.bdef(b)
				kind = 2 if d.get("bridge", false) else (1 if d.get("wall", false) else 0)
				_stand_kind[b["type"]] = kind
			if kind == 0:
				continue
			seen += 1
			if _stand_b.has(id):
				continue
			var tiles := []
			var sz := sim.size_of(b)
			for y in range(maxi(int(b["ty"]) - 2, 0), mini(int(b["ty"]) + sz + 2, n)):
				for x in range(maxi(int(b["tx"]) - 2, 0), mini(int(b["tx"]) + sz + 2, n)):
					var i := y * n + x
					var far := x < int(b["tx"]) - 1 or x > int(b["tx"]) + sz or y < int(b["ty"]) - 1 or y > int(b["ty"]) + sz
					if _decor[i] >= 0 and _decor_tall[_decor[i]] > (1 if far else 0):      # (only the boulders reach two tiles)
						if not _stand_near.has(i):
							_stand_near[i] = {}
						_stand_near[i][id] = kind == 2      # (a bridge: drawn further back than it stands)
						tiles.append(i)
						changed = _stand_set(i) or changed
			_stand_b[id] = tiles
	if seen != _stand_b.size():
		var here := {}
		for bl in grid:
			for id in bl:
				here[id] = true
		for id in _stand_b.keys():
			if not here.has(id):
				for i in _stand_b[id]:
					_stand_near[i].erase(id)
					changed = _stand_set(i) or changed
				_stand_b.erase(id)
	if changed:
		_stand_ver += 1


func _stand_set(i: int) -> bool:
	var near: Dictionary = _stand_near[i]
	var v := 0 if near.is_empty() else 1
	if near.is_empty():
		_stand_near.erase(i)
	if _stand[i] == v:
		return false
	_stand[i] = v
	return true


## The standing scenery in view (tiles x0..x1, y0..y1), in drawing order. Made once and kept until the view
## turns, a wall comes or goes, or the view leaves the part of the map it was made for.
func _stand_list(x0: int, x1: int, y0: int, y1: int) -> PackedInt64Array:
	if _stand_near.is_empty() or _decor_tex == null or not Settings.get_v("scenery"):
		return PackedInt64Array()
	var box := Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)
	var want := [view_angle, _stand_bver]
	if want == _stand_for and _stand_box.encloses(box):
		return _stand_keys
	if _stand_for.is_empty() or _stand_for[1] != _stand_bver:
		_stand_geo.clear()
	_stand_for = want
	_stand_box = box.grow(0 if is_turning() else 12)
	_stand_keys.clear()
	var n: int = sim.N
	for i in _stand_near:
		if _stand[i] != 0 and _stand_box.has_point(Vector2i(i % n, i / n)):
			_stand_keys.append(((int(floor(_stand_depth(i) * 256.0)) + 0x40000000) << 32) | int(i))
	_stand_keys.sort()
	return _stand_keys


## Where a tile's scenery comes in the drawing order: after every wall near it that it stands in front of, before
## the ones it stands behind (the cached meshes draw a whole depth row of walls at once, at the row's start).
func _stand_depth(i: int) -> float:
	var cx := _vcos + _vsin                 # (dsum() written out: this runs for each in view every frame of a turn)
	var cy := _vcos - _vsin
	var c := sim.N * 0.5
	var x := i % sim.N + 0.5 - c
	var y := i / sim.N + 0.5 - c
	var d := x * cx + y * cy
	var lo := -INF
	var hi := INF
	for id in _stand_near[i]:
		var g = _stand_geo.get(id)
		if g == null:
			g = _stand_wall(id, c)
			_stand_geo[id] = g
		var w: float = g.position.x * cx + g.position.y * cy      # (the depth it is drawn at)
		if _stand_near[i][id]:
			# a bridge piece: drawn BRIDGE_BACK further back than it stands. In front or behind goes by the
			# side of the whole span, not of the piece (so all pieces near agree), past its end by the piece
			var side: float = d - w
			if g.size.x < 0.0 and y != g.position.y:
				side = (y - g.position.y) * cy
			elif g.size.y < 0.0 and x != g.position.x:
				side = (x - g.position.x) * cx
			if side > 0.0:
				lo = maxf(lo, w - BRIDGE_BACK + 1.0 / 256.0)
			else:
				hi = minf(hi, w - BRIDGE_BACK - 1.0 / 256.0)
			continue
		var near := w                                             # (the depth of its nearest part)
		if g.size != Vector2.ZERO:
			# a gate of two tiles is one picture, drawn at its front half's depth
			w = maxf(w, g.end.x * cx + g.end.y * cy)
			near = clampf(x, g.position.x, g.end.x) * cx + clampf(y, g.position.y, g.end.y) * cy
		if d > near:
			lo = maxf(lo, w + 1.0 / 256.0)
		else:
			hi = minf(hi, floorf(2.0 * c + w) - 2.0 * c - 1.0 / 256.0)
	return 2.0 * c + maxf(minf(d, hi), lo)


## Where a wall stands: its middle (from the map's middle), and for a two-tile gate a box from the middle
## of one half to the middle of the other. A bridge piece: its middle, and -1 along the way its span runs.
func _stand_wall(id: int, c: float) -> Rect2:
	var e: Dictionary = sim.ents.get(id, {})
	if e.is_empty():
		return Rect2(-1e6, -1e6, 0, 0)
	var h := sim.size_of(e) * 0.5 - c
	var a := Vector2(e["tx"] + h, e["ty"] + h)
	if sim.bdef(e).get("bridge", false):
		return Rect2(a, Vector2(0, -1) if int(e.get("rot", 0)) % 2 == 1 else Vector2(-1, 0))
	var m: Dictionary = sim.ents.get(int(e.get("pair", 0)), {})
	return Rect2(a, Vector2.ZERO) if m.is_empty() else Rect2(a, Vector2.ZERO).expand(Vector2(m.tx + h, m.ty + h))


## One tile's standing scenery (as _draw_decor draws it).
func _draw_standing(i: int) -> void:
	if sim.occ[i] != 0 or (ground != null and not ground.worn.is_empty() and ground.worn[i] != 0):
		return
	var tx: int = i % sim.N
	var ty: int = i / sim.N
	var sn := sim.season() if sim.season_ticks > 0 else "summer"
	var frames: Array = (_decor_dry if sn == "autumn" or sn == "winter" else _decor_frames)[_decor[i]]
	var fr := 0
	if frames.size() > 1:
		fr = 1 if sin(Time.get_ticks_msec() / 1000.0 * 1.6 - (tx + ty) * 0.45) > 0.35 else 0
	var r: Rect2 = frames[fr]
	var c := iso(tx + 0.5, ty + 0.5) + _decor_off[i]
	draw_texture_rect_region(_decor_tex, Rect2(c - Vector2(r.size.x / 2.0, r.size.y - 4.0), r.size), r)


func _draw_life(view: Rect2) -> void:
	if _fx == 0 or not Settings.get_v("scenery"):
		return
	var t := Time.get_ticks_msec() / 1000.0
	# fish rising in the water: a ring spreading out now and then
	if t >= _next_ring:
		_next_ring = t + 0.9 / maxf(_fxm, 0.3)
		var box := visible_tiles(view)
		for k in 12:
			var x := randi_range(box[0], box[1])
			var y := randi_range(box[2], box[3])
			if sim.terrain[y * sim.N + x] == 3:
				_rings.append([iso(x + randf(), y + randf()), t])
				break
	var keep := []
	for rg in _rings:
		var a: float = (t - float(rg[1])) / 1.6
		if a >= 1.0:
			continue
		keep.append(rg)
		var rr := 2.0 + a * 9.0
		var pts := PackedVector2Array()
		for k in 13:
			var an := k * TAU / 12.0
			pts.append(rg[0] + Vector2(cos(an) * rr, sin(an) * rr * 0.5))
		draw_polyline(pts, Color(0.85, 0.95, 1.0, 0.7 * (1.0 - a)), 1.0)
	_rings = keep
	# butterflies over the flowers (Medium effects and up)
	var sn := sim.season() if sim.season_ticks > 0 else "summer"
	if _fx >= 2 and not _lod and (sn == "spring" or sn == "summer"):
		var box := visible_tiles(view)
		var shown := 0
		for ty in range(box[2], box[3] + 1, 2):
			for tx in range(box[0], box[1] + 1, 2):
				var di: int = _decor[ty * sim.N + tx]
				if di < 0 or not str(_decor_names[di]).begins_with("flowers") or ((tx * 7 + ty * 13) % 3) != 0:
					continue
				var ph := t * 0.9 + tx * 1.3 + ty * 0.7
				var p := iso(tx + 0.5, ty + 0.5) + Vector2(sin(ph) * 14.0, cos(ph * 1.3) * 6.0 - 14.0 - sin(ph * 2.1) * 4.0)
				var col: Color = [Color(1, 1, 1), Color(1, 0.85, 0.3), Color(0.95, 0.55, 0.3), Color(0.7, 0.75, 1.0)][(tx + ty) % 4]
				var flap := int(t * 10.0 + tx) % 2 == 0
				draw_rect(Rect2(p + Vector2(-2, 0), Vector2(2 if flap else 1, 2)), col)
				draw_rect(Rect2(p + Vector2(1, 0), Vector2(2 if flap else 1, 2)), col)
				shown += 1
				if shown > int(10 * _fxm):
					break
			if shown > int(10 * _fxm):
				break
	# a flock of birds crossing the sky every so often, with their shadows on the ground
	if t >= _next_flock:
		_next_flock = t + randf_range(14.0, 30.0) / maxf(_fxm, 0.4)
		var dir := Vector2.from_angle(randf_range(-0.5, 0.5) + (PI if randf() < 0.5 else 0.0))
		var start := view.get_center() - dir * (view.size.length() * 0.6) + Vector2(0, randf_range(-view.size.y, view.size.y) * 0.3)
		_flocks.append([start, dir * randf_range(55.0, 80.0), randi_range(4, 9), t])
	var fk := []
	for fl in _flocks:
		var age: float = t - float(fl[3])
		var head: Vector2 = fl[0] + fl[1] * age
		if age > 40.0:
			continue
		fk.append(fl)
		var side: Vector2 = Vector2(-fl[1].y, fl[1].x).normalized()
		var back: Vector2 = -fl[1].normalized()
		for b in int(fl[2]):
			var row := (b + 1) / 2
			var s := 1.0 if b % 2 == 0 else -1.0
			var p := head + back * row * 9.0 + side * s * row * 7.0
			# shadow on the ground below, then the bird (wings up / wings level)
			draw_rect(Rect2(p + Vector2(-2, 60), Vector2(4, 1)), Color(0, 0, 0, 0.18))
			var up := int(t * 7.0 + b * 1.7) % 2 == 0
			var bc := Color(0.18, 0.15, 0.13, 0.9)
			if up:
				draw_rect(Rect2(p + Vector2(-3, -1), Vector2(2, 1)), bc)
				draw_rect(Rect2(p + Vector2(1, -1), Vector2(2, 1)), bc)
				draw_rect(Rect2(p + Vector2(-1, 0), Vector2(2, 1)), bc)
			else:
				draw_rect(Rect2(p + Vector2(-3, 0), Vector2(6, 1)), bc)
	_flocks = fk


## Flames on every burning tree: a glow on the ground, licking tongues of fire, smoke and sparks.
func _draw_fire(view: Rect2) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var burn := float(sim.disaster_def().get("burn_seconds", 14)) * Sim.TPS
	for id in sim.disaster.burning:
		var e = sim.ents.get(id)
		if e == null:
			continue
		var base := iso(e["tx"] + 0.5, e["ty"] + 0.5)
		if not view.has_point(base):
			continue
		if vision != null and not vision.reveal_all and not vision.is_explored(e["tx"], e["ty"]):
			continue
		var age := clampf((float(sim.tick) - float(sim.disaster.burning[id])) / burn, 0.0, 1.0)
		var size := 0.6 + 0.6 * sin(minf(age * 1.6, 1.0) * PI * 0.5) * (1.0 - maxf(0.0, age - 0.75) * 2.5)
		var ph := float(id % 13) * 0.7
		_ellipse_fill(base + Vector2(0, 2), 22 * size, 10 * size, Color(1.0, 0.45, 0.1, 0.22 + 0.06 * sin(t * 9 + ph)))
		if not _lod and _fx >= 1:
			# smoke rising and drifting with the wind
			for k in [0, 2, 3, 5][_fx]:
				var s := fmod(t * 0.35 + k / 3.0 + ph, 1.0)
				var p := base + Vector2(sin(s * 4 + ph) * 4 + s * 18, -30 * size - s * 46)
				_disc(p, 4 + s * 9, Color(0.22, 0.2, 0.19, 0.45 * (1.0 - s)))
		# tongues of fire: dark red at the back, yellow at the heart
		for layer in 3:
			var col: Color = [Color(0.85, 0.2, 0.06, 0.9), Color(1.0, 0.55, 0.1, 0.92), Color(1.0, 0.88, 0.4, 0.95)][layer]
			var w := (12.0 - layer * 3.5) * size
			var h := (34.0 - layer * 9.0) * size
			for k in 3:
				var off := (k - 1) * w * 0.6
				var fl := sin(t * (11.0 + k * 2.3) + ph + k) * 0.18 + 1.0
				var top := base + Vector2(off + sin(t * 7 + k + ph) * 2.5, -h * fl * (0.75 if k != 1 else 1.0))
				draw_colored_polygon(PackedVector2Array([base + Vector2(off - w * 0.5, 2), top, base + Vector2(off + w * 0.5, 2)]), col)
		if not _lod and _fx >= 1:
			for k in [0, 2, 4, 8][_fx]:
				var s := fmod(t * 0.8 + k * 0.27 + ph, 1.0)
				draw_rect(Rect2(base + Vector2(sin(s * 9 + k) * 10, -10 - s * 50 * size), Vector2(1.5, 1.5)), Color(1, 0.8, 0.3, 1.0 - s))


## The swarm: a shadow on the ground and a seething cloud of insects, drifting with the sim's position.
func _draw_locusts(view: Rect2) -> void:
	var d: Dictionary = sim.disaster
	var r := float(sim.disaster_def().get("radius", 7))
	var c := iso(float(d.x) / Sim.M, float(d.y) / Sim.M)
	# smooth it out between game steps
	if _swarm_draw == Vector2.INF:
		_swarm_draw = c
	_swarm_draw = _swarm_draw.lerp(c, clampf(get_process_delta_time() * 6.0, 0.0, 1.0))
	c = _swarm_draw
	if not view.grow(r * HALF_W * 2).has_point(c):
		return
	var f := disaster_strength()
	var t := Time.get_ticks_msec() / 1000.0
	# the shadow it throws, then a thick cloud (densest in the middle) seething round and round
	_ellipse_fill(c + Vector2(0, 10), r * HALF_W * 0.75, r * HALF_H * 0.75, Color(0.1, 0.08, 0.02, 0.14 * f))
	_ellipse_fill(c + Vector2(0, 10), r * HALF_W * 0.45, r * HALF_H * 0.45, Color(0.1, 0.08, 0.02, 0.12 * f))
	_ellipse_fill(c + Vector2(0, -30), r * HALF_W * 0.5, r * HALF_H * 0.5, Color(0.25, 0.2, 0.08, 0.18 * f))
	var n := int((260 if _lod else 900) * maxf(0.3, _fxm))
	for i in n:
		var a := i * 2.399 + t * (0.6 + (i % 7) * 0.15) * (1 if i % 2 else -1)
		var rr := pow(float((i * 7919) % 1000) / 1000.0, 0.8)
		var p := c + Vector2(cos(a) * rr * r * HALF_W * 0.8, sin(a) * rr * r * HALF_H * 0.8 - 30 - sin(t * 3 + i) * 10)
		var col := Color(0.2, 0.17, 0.06, 0.9 * f) if i % 3 else Color(0.5, 0.47, 0.2, 0.9 * f)
		# wings flicking: every bug is a tiny 2- or 3-pixel dash
		draw_rect(Rect2(p, Vector2(3 if (i + int(t * 20)) % 2 else 2, 2)), col)


## A blizzard over the whole screen: thick driving snow, wind streaks and a white-out that comes and goes.
func _draw_blizzard(ci: CanvasItem) -> void:
	var f := disaster_strength()
	var vp := get_viewport_rect().size
	var t := Time.get_ticks_msec() / 1000.0
	var gust := 0.5 + 0.5 * sin(t * 0.6) * sin(t * 0.23 + 1.0)
	# a grey-blue gloom over everything, thickest at the edges, plus a white-out that comes in gusts
	ci.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.55, 0.62, 0.72, f * 0.28))
	var edge := 140.0
	for k in 6:
		var g := edge * (1.0 - k / 6.0)
		var col := Color(0.82, 0.86, 0.93, f * 0.09)
		ci.draw_rect(Rect2(0, 0, vp.x, g), col)
		ci.draw_rect(Rect2(0, vp.y - g, vp.x, g), col)
		ci.draw_rect(Rect2(0, 0, g, vp.y), col)
		ci.draw_rect(Rect2(vp.x - g, 0, g, vp.y), col)
	ci.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.93, 0.96, 1.0, f * 0.22 * gust))
	if not Settings.get_v("weather") or _fx == 0:
		return       # effects turned down: just the gloom
	# driving snow: streaks slanting with the wind, each with a darker edge so it shows against the snow
	var n := int((650 if int(Settings.get_v("detail_level")) != 0 else 280) * _fxm)
	# (all the streaks go to the graphics card as two orders, the dark edges and the white, not one
	# order a line: that was thousands of them a frame)
	var dark := PackedVector2Array()
	var white := PackedVector2Array()
	var whites := PackedColorArray()
	dark.resize(n * 2)
	white.resize(n * 2)
	whites.resize(n)
	var w3 := [Color(1, 1, 1, f * 0.7), Color(1, 1, 1, f * 0.8), Color(1, 1, 1, f * 0.9)]
	var wx := vp.x + 100
	for i in n:
		var spd := 260.0 + (i % 6) * 70.0
		var sx := fposmod(i * 97.13 + t * spd * (1.0 + gust), wx) - 50
		var sy := fposmod(i * 53.71 + t * spd * 0.42, vp.y)
		var ln := 4.0 + (i % 4) * 2.5 + gust * 4.0
		dark[i * 2] = Vector2(sx, sy + 1)
		dark[i * 2 + 1] = Vector2(sx + ln, sy + ln * 0.42 + 1)
		white[i * 2] = Vector2(sx, sy)
		white[i * 2 + 1] = Vector2(sx + ln, sy + ln * 0.42)
		whites[i] = w3[i % 3]
	if n > 0:
		var darks := PackedColorArray()
		darks.resize(n)
		darks.fill(Color(0.45, 0.52, 0.62, f * 0.35))
		_thick_lines(ci, dark, darks, 1.5)
		_thick_lines(ci, white, whites, 1.5)
	var gusts := PackedVector2Array()
	for i in 14:
		var y := fposmod(i * 61.3 + t * 40.0, vp.y)
		var x := fposmod(i * 211.7 + t * (600.0 + i * 20.0), vp.x + 400) - 200
		gusts.append(Vector2(x, y))
		gusts.append(Vector2(x + 140, y + 20))
	var gcols := PackedColorArray()
	gcols.resize(14)
	gcols.fill(Color(1, 1, 1, f * 0.25 * gust))
	_thick_lines(ci, gusts, gcols, 2.0)


## Many lines of some width (pts: two points a line; cols: one colour a line) as ONE order to the
## graphics card: each line a thin four-cornered strip, all of them in one mesh. (Godot's own
## draw_line and draw_multiline with a width send an order a line.)
func _thick_lines(ci: CanvasItem, pts: PackedVector2Array, cols: PackedColorArray, width: float) -> void:
	var n := cols.size()
	if n == 0:
		return
	var vs := PackedVector2Array()
	var cs := PackedColorArray()
	var idx := PackedInt32Array()
	vs.resize(n * 4)
	cs.resize(n * 4)
	idx.resize(n * 6)
	var hw := width * 0.5
	for i in n:
		var a: Vector2 = pts[i * 2]
		var b: Vector2 = pts[i * 2 + 1]
		var d := b - a
		var ln := d.length()
		var nrm := Vector2(-d.y, d.x) * (hw / ln) if ln > 0.0001 else Vector2(0, hw)
		var k := i * 4
		vs[k] = a + nrm
		vs[k + 1] = b + nrm
		vs[k + 2] = b - nrm
		vs[k + 3] = a - nrm
		var c: Color = cols[i]
		cs[k] = c
		cs[k + 1] = c
		cs[k + 2] = c
		cs[k + 3] = c
		var q := i * 6
		idx[q] = k
		idx[q + 1] = k + 1
		idx[q + 2] = k + 2
		idx[q + 3] = k
		idx[q + 4] = k + 2
		idx[q + 5] = k + 3
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, vs, cs)


func _spawn_sparks(at: Vector2, n: int, col: Color) -> void:
	if _sparks.size() > 240:
		return
	var now := Time.get_ticks_msec()
	for i in n:
		_sparks.append([at, now, col, randi() % 1000])


func _draw_sparks() -> void:
	if _sparks.is_empty():
		return
	var now := Time.get_ticks_msec()
	var keep := []
	for sp in _sparks:
		var age := float(now - int(sp[1])) / 380.0
		if age >= 1.0:
			continue
		keep.append(sp)
		var sd: int = sp[3]
		var ang := sd * 0.0251
		var spread: float = sp[4] if sp.size() > 4 else 1.0
		var dist := (6.0 + float(sd % 9)) * age * spread
		var p: Vector2 = sp[0] + Vector2(cos(ang) * dist, sin(ang) * dist * 0.6 - 10.0 * age + 14.0 * age * age)
		var c: Color = sp[2]
		c.a = 1.0 - age
		draw_rect(Rect2(p, Vector2(3, 3)), c)
	_sparks = keep


