extends "res://scripts/game/game_static.gd"
## Part 7: drawing units: one at a time (the usual way) and, with the gpu_units setting, ordinary
## units in batches the graphics card moves by itself.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.


## Fallen in the river (bridge gone): up to the chest in the water, bobbing, arms flailing and turning
## this way and that, splashing, for most of DROWN_SECONDS; then it slips under, leaving rings.
func _draw_drowning(e: Dictionary, tex: Texture2D, frames: int, fw: int, fh: int, foot: float, p: Vector2) -> void:
	var ms := Time.get_ticks_msec() + int(e["id"]) * 137
	var t := clampf(float(sim.tick - int(e.get("drown_at", sim.tick))) / float(Sim.DROWN_SECONDS * Sim.TPS), 0.0, 1.0)
	var under := smoothstep(0.62, 1.0, t)                  # 0 while struggling, 1 when gone under
	var water_y := p.y - 1.0
	var bob := sin(ms * 0.011) * 1.6 * (1.0 - under)
	var sway := sin(ms * 0.019) * 2.2 * (1.0 - under)
	var sink := fh * 0.42 + (fh - foot - fh * 0.42 + 2.0) * under + bob
	var top := p.y - fh + foot + sink
	var vis := clampf(water_y - top, 0.0, float(fh))
	# flailing: arms up (the strike pose) and down, turning back and forth
	var f := mini(3 if (ms / 180) % 2 == 0 else 0, frames - 1)
	var left := (ms / 330) % 2 == 0
	if vis > 0.5:
		var x := p.x - fw / 2.0 + sway
		if left:
			draw_texture_rect_region(_flipped(tex), Rect2(x, top, fw, vis), Rect2(tex.get_width() - (f + 1) * fw, 0, fw, vis), Color(0.85, 0.92, 1.0))
		else:
			draw_texture_rect_region(tex, Rect2(x, top, fw, vis), Rect2(f * fw, 0, fw, vis), Color(0.85, 0.92, 1.0))
	# the water around them: a churned patch, rings spreading out, drops thrown up
	draw_set_transform(Vector2(p.x + sway, water_y), 0, Vector2(1.0, 0.42))
	draw_circle(Vector2.ZERO, 9.0 - 4.0 * under, Color(0.86, 0.94, 1.0, 0.35 * (1.0 - under * 0.6)))
	for k in 3:
		var ph := fmod(ms / 700.0 + k / 3.0, 1.0)
		draw_arc(Vector2.ZERO, 6.0 + ph * 16.0, 0, TAU, 20, Color(0.92, 0.97, 1.0, 0.6 * (1.0 - ph)), 1.2)
	draw_set_transform(Vector2.ZERO)
	if under < 0.9:
		for k in 4:
			var ph := fmod(ms / 420.0 + k * 0.27, 1.0)
			var dx := (k - 1.5) * 4.0 + sin(k * 2.3 + ms * 0.003) * 2.0
			draw_circle(Vector2(p.x + sway + dx, water_y - 4.0 - sin(ph * PI) * (9.0 - 6.0 * under)), 1.3, Color(0.95, 0.98, 1.0, 0.8 * (1.0 - ph)))
	else:
		# bubbles where they went down
		for k in 3:
			var ph := fmod(ms / 500.0 + k * 0.33, 1.0)
			draw_arc(Vector2(p.x + (k - 1) * 3.0, water_y - ph * 4.0), 1.2 + ph, 0, TAU, 8, Color(1, 1, 1, 0.7 * (1.0 - ph)), 1.0)


const SLAVE_TINT := Color(0.74, 0.7, 0.66)     # slaves: drab and grimy
const CARRY_ORDER := ["food", "wood", "clay", "metal"]

# ---- drawing units. With hundreds on screen this is most of a frame's script time, so:
# what is the same for every unit of a kind and owner (its sheet and the sheet's measures, its full
# health, whether it builds) is looked up once and kept (_u_kind, emptied every second: an upgrade
# shows within that); where each unit stands on screen and which way it faces is worked out in one
# pass (_units_under), which also lays down every ground shadow and dust puff.
var _u_kind: Dictionary = {}                 # owner -> {unit type -> [see _unit_kind]}
var _u_kind_at := -1
var _starving: Array = []                    # per player this frame
var _dot: Texture2D


## What every unit of this kind and owner shares:
## [0 sheet, 1 frames, 2 frame width, 3 frame height, 4 foot, 5 job rows, 6 job frames, 7 carry sheet or
##  null, 8 builds?, 9 full health, 10 the sheet mirrored (made when first needed)]
func _unit_kind(e: Dictionary) -> Array:
	var per = _u_kind.get(e["owner"])
	if per == null:
		per = {}
		_u_kind[e["owner"]] = per
	var k = per.get(e["type"])
	if k == null:
		var d: Dictionary = sim.udef(e)
		var tex := Mods.team_tex_slot(civ_art(e["owner"], d.get("sprite", "")), e["owner"])
		var frames := maxi(1, int(d.get("frames", 5)))
		var fw := 0
		var fh := 0
		if tex != null:
			fw = tex.get_width() / frames
			fh = tex.get_height() / maxi(1, int(d.get("rows", 1)))
		k = [tex, frames, fw, fh, fh / 10.0, d.get("anim_rows", {}), maxi(1, int(d.get("anim_frames", 4))),
			Mods.tex(d.carry_sprite) if d.has("carry_sprite") else null, bool(d.get("can_build", false)), sim.max_hp(e), null]
		per[e["type"]] = k
	return k


## A soft round dot (dust puffs: a textured dot batches; a drawn circle is a polygon of its own).
func _dot_tex() -> Texture2D:
	if _dot == null:
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				var d := Vector2(x - 7.5, y - 7.5).length() / 7.5
				img.set_pixel(x, y, Color(1, 1, 1, clampf((1.0 - d) * 2.2, 0.0, 1.0)))
		_dot = ImageTexture.create_from_image(img)
	return _dot


## What goes over the units, drawn once they all are (so the graphics card gets the sprites in one
## run, not a sprite, a bar, a sprite, a puff...): health bars, and breath in the cold.
var _discs: Array = []                       # smoke and fire: Vector3(x, y, radius)
var _disc_cols := PackedColorArray()
## A soft round blob (smoke, flame), drawn with everything else that goes over the units: a circle
## drawn on the spot is an order of its own to the graphics card, and breaks up the run of sprites.
func _disc(at: Vector2, r: float, col: Color) -> void:
	_discs.append(Vector3(at.x, at.y, r * 1.15))       # (a little wider: the blob fades out at its edge)
	_disc_cols.append(col)


var _bars: Array = []                        # Vector3(left, top, how full)
var _bar_own := PackedByteArray()            # ...and whose (owner + 1)
var _puffs: Array = []                       # Vector3(x, y, how far along the puff is)
func _units_over() -> void:
	if not _discs.is_empty():
		var dot0 := _dot_tex()
		for i in _discs.size():
			var q: Vector3 = _discs[i]
			draw_texture_rect(dot0, Rect2(q.x - q.z, q.y - q.z, q.z * 2.0, q.z * 2.0), false, _disc_cols[i])
		_discs.clear()
		_disc_cols.clear()
	if not _bars.is_empty():
		var back := Color(0, 0, 0, 0.7)
		for b in _bars:
			draw_rect(Rect2(b.x, b.y, 16.0, 3.0), back)
		for i in _bars.size():
			var b: Vector3 = _bars[i]
			var o: int = _bar_own[i] - 1
			var col := Color(0.3, 0.9, 0.3) if o == my_slot else (Color(0.9, 0.3, 0.3) if o < 0 or sim.is_enemy(my_slot, o) \
				else Color(0.35, 0.65, 0.95))   # allies blue
			draw_rect(Rect2(b.x + 0.5, b.y + 0.5, 15.0 * b.z, 2.0), col)
		_bars.clear()
		_bar_own.clear()
	if not _puffs.is_empty():
		var dot := _dot_tex()
		for q in _puffs:
			var r: float = 1.5 + q.z * 2.0
			draw_texture_rect(dot, Rect2(q.x - r, q.y - r, r * 2.0, r * 2.0), false, Color(1, 1, 1, 0.55 * (1.0 - q.z / 0.6)))
		_puffs.clear()


## One pass over this frame's units (in drawing order): where each stands and faces, then all their
## ground shadows, then all the dust under the ones walking (fx on High).
func _units_under(keys: PackedInt64Array, view: Rect2) -> void:
	if sim.tick / Sim.TPS != _u_kind_at:
		_u_kind_at = sim.tick / Sim.TPS
		_u_kind.clear()
	_starving.clear()
	for pl in sim.players:
		_starving.append(bool(pl.get("starving", false)))
	_u_pos.clear()
	_u_face.clear()
	var ents: Dictionary = sim.ents
	var m := float(Sim.M)
	var k := clampf(_disp_acc * Sim.TPS, 0.0, 1.0)
	var stepping: bool = sim.stepping
	var turned := _vsin != 0.0 or _vcos != 1.0
	var mid := sim.N * 0.5
	var tick: int = sim.tick
	var sizes := _tgt_sizes()
	var dust := PackedVector2Array()          # feet of the walkers, for the dust
	var dust_f := PackedByteArray()
	var want_dust := _fx >= 3
	var last := -1
	for kk in keys:
		if kk == last:
			continue
		last = kk
		var id := kk & 0xffffffff
		var e: Dictionary = ents[id]
		if e["k"] != "u":
			continue
		var st: String = e["st"]
		if st == "craft" and tick - e["act_tick"] <= 3:
			_u_pos.append(Vector2(INF, 0))            # at work inside the kiln
			_u_face.append(1)
			continue
		# its feet on screen: eased from where it stood before the last step to where it stands now
		var ex: float = e["x"]
		var ey: float = e["y"]
		var cx := ex
		var cy := ey
		if stepping:
			var ab = _at_begin.get(id)
			if ab != null:
				cx = ab.x
				cy = ab.y
		var pp = prev_pos.get(id)
		if pp != null:
			cx = pp.x + (cx - pp.x) * k
			cy = pp.y + (cy - pp.y) * k
		var tx := cx / m
		var ty := cy / m
		if turned:
			var dx := tx - mid
			var dy := ty - mid
			tx = mid + dx * _vcos - dy * _vsin
			ty = mid + dx * _vsin + dy * _vcos
		var p := Vector2((tx - ty) * HALF_W, (tx + ty) * HALF_H)
		if not view.has_point(p):
			_u_pos.append(Vector2(INF, 0))
			_u_face.append(1)
			continue
		# which way it faces on screen (with the view turned: the way it last walked across the screen)
		var fc: int = e.get("face", 1)
		if turned:
			var tdx := 0.0                    # (at work or in a fight: to its target, see _target_dx)
			if AT_TARGET.has(e["st"]) and e["path"].is_empty():
				tdx = _target_dx(e, ents, sizes, _vcos, _vsin)
			if absf(tdx) > TARGET_DX:
				_sface[id] = 1 if tdx > 0 else -1
			elif pp != null:
				var mx: float = (ex - pp.x) / m
				var my: float = (ey - pp.y) / m
				var sdx := ((mx * _vcos - my * _vsin) - (mx * _vsin + my * _vcos)) * HALF_W
				if absf(sdx) > 0.05:
					_sface[id] = 1 if sdx > 0 else -1
			fc = int(_sface.get(id, fc * _face_mul))
		_u_pos.append(p)
		_u_face.append(fc + 1)
		if want_dust and e["pi"] < e["path"].size() and (st == "move" or st == "attack" or st == "return" or st == "gather" or st == "build"):
			dust.append(p)
			dust_f.append(fc + 1)
	if _f_shadows >= 1:
		var sh := _shadow_tex()
		var off := Vector2(-12, -5)
		for p in _u_pos:
			if p.x != INF:
				draw_texture(sh, p + off)
	if not dust.is_empty():
		var dot := _dot_tex()
		var tt0: float = Time.get_ticks_msec() / 1000.0
		for i in dust.size():
			var p: Vector2 = dust[i]
			var fc := float(dust_f[i]) - 1.0
			var tt := tt0 + p.x * 0.013          # (each walker's puffs out of step with its neighbours')
			for n in 2:
				var ph := fmod(tt * 2.2 + n * 0.5, 1.0)
				var r := (1.5 + ph * 2.5) * 1.25
				draw_texture_rect(dot, Rect2(p.x - fc * (4 + ph * 7) - r, p.y - 1 - ph * 3 - r, r * 2, r * 2), false, Color(0.62, 0.52, 0.38, 0.36 * (1.0 - ph)))


func _draw_unit(e: Dictionary, p: Vector2, fc: int) -> void:
	var kind := _unit_kind(e)
	var tex: Texture2D = kind[0]
	if tex == null:
		draw_circle(p + Vector2(0, -6), 5, Mods.team_color(e["owner"]))
		return
	var id: int = e["id"]
	var st: String = e["st"]
	var tick: int = sim.tick
	var frames: int = kind[1]
	var fw: int = kind[2]
	var fh: int = kind[3]
	var foot: float = kind[4]
	var moving: bool = e["pi"] < e["path"].size()          # (has somewhere to walk to)
	var has_path: bool = not e["path"].is_empty()
	var f := 0
	var act := ""
	var row := 0
	if st == "move":
		f = 1 + int((tick / 2 + id) % 2)
	elif st != "idle":
		var since: int = tick - e["act_tick"]
		if st == "attack":
			if since < 3:
				f = 3
			elif has_path:
				f = 1 + int((tick / 2 + id) % 2)
		elif st == "gather" or st == "build" or st == "craft":
			if since < 2:
				f = 4 if (tick / 3 + id) % 2 == 0 else 0
			elif has_path:
				f = 1 + int((tick / 2 + id) % 2)
		elif st == "return":
			if has_path:   # standing still while waiting for a drop-off
				f = 1 + int((tick / 2 + id) % 2)
		# job animations: farming, chopping, mining, digging, building, picking, hunting, butchering
		if _f_anim and (since <= 3 or st == "feast" or st == "cannibal"):
			act = _work_action(e)
	f = mini(f, frames - 1)
	if act != "":
		var rows: Dictionary = kind[5]
		if act == "fish":
			f = mini(3, frames - 1)         # holding the rod out (arm stretched; _draw_fishing_line draws the rod)
		elif rows.has(act):
			row = int(rows[act])
			f = int(Time.get_ticks_msec() / 140 + id * 3) % int(kind[6])
	if st == "drown":
		_draw_drowning(e, tex, frames, fw, fh, foot, p)
		return
	# effects: a flash and sparks when hit
	if _fx >= 2:
		var lh = _last_hp.get(id)
		var hp: int = e["hp"]
		if lh != hp:
			if lh != null and hp < int(lh):
				_hit_until[id] = Time.get_ticks_msec() + 140
				_spawn_sparks(p + Vector2(0, -fh * 0.45), 5 if _fx == 2 else 9, Color(1.0, 0.85, 0.5))
			_last_hp[id] = hp
	var cold: bool = e.get("cold", false)      # (below this also means "tinted": mad or just hit)
	var breath := cold                          # breath clouds only in the real cold
	var mad: bool = e["st"] == "cannibal" or e["st"] == "feast" or e.get("awol", false)
	if e["st"] == "feast" and not e.get("body", {}).is_empty():
		if Settings.get_v("blood"):
			var span := maxf(1.0, float(int(e.get("feast_until", 0)) - int(e.get("feast_from", 0))))
			var grow := clampf(float(sim.tick - int(e.get("feast_from", sim.tick))) / span, 0.0, 1.0)
			_draw_blood_pool(iso(float(e["body"].x) / Sim.M, float(e["body"].y) / Sim.M) + Vector2(0, 5), e["id"], 0.8 + 0.4 * grow, 1.0)
		var bd: Dictionary = e["body"].duplicate()      # (a copy: drawing never writes into the game state)
		bd["eaten"] = _feast_progress(e)
		_draw_body(bd, e["owner"])
	if mad:
		cold = true
		# wild-eyed and flushed while hunting; only faintly while eating (so the blood shows)
		cold_tint = Color(1.3, 0.72, 0.68) if e["st"] == "cannibal" else Color(1.1, 0.92, 0.9)
	else:
		cold_tint = Color(0.72, 0.86, 1.25)
	# facing left: drawn from a mirrored copy of the sheet (made once), so there's no transform switch
	# between sprites and they stay batched; in the mirrored sheet frame f sits at the other end
	if not _hit_until.is_empty() and _hit_until.has(id):
		if Time.get_ticks_msec() < int(_hit_until[id]):
			cold = true
			cold_tint = Color(1.9, 1.5, 1.4)
		else:
			_hit_until.erase(id)
	var tint := cold_tint if cold else (SLAVE_TINT if e.has("slave") else Color.WHITE)
	if fc < 0:
		var ftex = kind[10]
		if ftex == null:
			ftex = _flipped(tex)
			kind[10] = ftex
		draw_texture_rect_region(ftex, Rect2(p.x - fw / 2.0, p.y - fh + foot, fw, fh), Rect2(tex.get_width() - (f + 1) * fw, row * fh, fw, fh), tint)
	else:
		draw_texture_rect_region(tex, Rect2(p.x - fw / 2.0, p.y - fh + foot, fw, fh), Rect2(f * fw, row * fh, fw, fh), tint)
	if _f_blood and (int(e.get("bloody_until", 0)) > sim.tick or e["st"] == "feast"):
		_draw_bloodied(e, p, fh, foot)
	if act == "fish":
		_draw_fishing_line(e, p, fh)
	if e["st"] == "cannibal" or e["st"] == "feast":
		_cannibal_fx(e, p, fh)
	if breath and not _lod:
		# breath clouds puffing in the cold
		var ph := fmod(Time.get_ticks_msec() / 900.0 + e["id"] * 0.37, 1.0)
		if ph < 0.6:
			_puffs.append(Vector3(p.x + 5 * fc + ph * 6 * fc, p.y - fh * 0.8 - ph * 5, ph))
	# carrying a load home: show it on the shoulder
	if e["carry_n"] > 0 and act == "" and not _lod and kind[7] != null:
		var ct: Texture2D = kind[7]
		var ci: int = CARRY_ORDER.find(e["carry_t"])
		if ci >= 0:
			var cs := ct.get_height()
			var bob := 1.0 if ((st == "move" or st == "return" or st == "retire") and int(Time.get_ticks_msec() / 200) % 2 == 0) else 0.0
			draw_texture_rect_region(ct, Rect2(p.x - cs / 2.0 - 4.0 * fc, p.y - fh * 0.78 + bob, cs, cs), Rect2(ci * cs, 0, cs, cs))
	if (e["hp"] < int(kind[9]) or Settings.always_show_health) and not _sel_set.has(id):
		_bars.append(Vector3(p.x - 8.0, p.y - UNIT_H - 4.0, clampf(float(e["hp"]) / maxf(1.0, kind[9]), 0.0, 1.0)))
		_bar_own.append(e["owner"] + 1)
	var starving: bool = e["owner"] >= 0 and _starving[e["owner"]]
	if starving:
		_draw_hunger(e, p + Vector2(0, -fh + foot - 9), mad)
	# my villagers with nothing to do: a "?" over their heads until they get an order
	if st == "idle" and e["owner"] == my_slot and kind[8] and not e.get("arms", false):
		_draw_question(p + Vector2(0, -fh + foot - (20 if starving else 6)))


## The same picture mirrored left-right, made the first time it's needed and kept.
func _flipped(tex: Texture2D) -> Texture2D:
	var t = _flip_cache.get(tex)
	if t == null:
		var img := _img_of(tex)
		if img == null:
			return tex
		img = img.duplicate()
		if img.is_compressed():
			img.decompress()
		img.flip_x()
		t = ImageTexture.create_from_image(img)
		_flip_cache[tex] = t
	return t


func _draw_question(at: Vector2) -> void:
	var f := UITheme.bold_font()
	var bob := sin(Time.get_ticks_msec() / 260.0) * 1.5 if Settings.get_v("unit_animations") else 0.0
	var pos := Vector2(at.x - 4.5, at.y + bob)
	draw_string_outline(f, pos, "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color8(40, 26, 12))
	draw_string(f, pos, "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color8(255, 222, 90))


func _draw_hunger(e: Dictionary, at: Vector2, mad: bool) -> void:
	if _food_icon == null:
		_food_icon = Mods.tex(Mods.data.game.get("resource_icons", {}).get("food", ""))
	var pl: Dictionary = sim.players[e["owner"]]
	var need := float(Mods.data.game.get("hunger", {}).get("desperate_after", 90)) * Sim.TPS
	var frac := clampf(float(sim.tick - int(pl.get("starve_since", sim.tick))) / need, 0.0, 1.0)
	if mad:
		frac = 1.0
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 120.0) if mad else 1.0
	var col := Color(1, 0.25, 0.2) if mad else Color(1.0, 0.85 - 0.6 * frac, 0.25 - 0.15 * frac)
	if _food_icon:
		var sz := 9.0
		draw_texture_rect(_food_icon, Rect2(at - Vector2(sz / 2.0, sz), Vector2(sz, sz)), false,
			Color(1.0, 0.45, 0.4, pulse) if mad else Color(1, 1, 1, 0.95))
	var bar := Rect2(at.x - 6, at.y + 1, 12, 2)
	draw_rect(bar.grow(1), Color(0.1, 0.06, 0.04, 0.9))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), Color(col.r, col.g, col.b, pulse))


func _draw_blood_pool(c: Vector2, seed: int, size: float, alpha: float) -> void:
	# one of 8 shapes, at sizes in tenths: painted once into a small picture, then one draw each frame
	# (painting it from ~50 dots every frame was slow with a few of these about)
	var t := _blood_pool(seed, size)
	var cc := Vector2(floorf(c.x / 2.0) * 2.0, floorf(c.y / 2.0) * 2.0)
	draw_texture(t, cc - t.get_size() / 2.0, Color(1, 1, 1, alpha))


func _blood_pool(seed: int, size: float) -> Texture2D:
	var sz := clampf(snappedf(size, 0.1), 0.3, 2.0)
	var key := Vector2i(posmod(seed, 8), int(round(sz * 10)))
	var t: Texture2D = _pool_cache.get(key)
	if t == null:
		t = _bake_pool(key.x, sz)
		_pool_cache[key] = t
	return t


func _bake_pool(variant: int, size: float) -> Texture2D:
	var half := int(ceil(30.0 * size)) + 4
	half += half % 2
	var img := Image.create(half * 2, half, false, Image.FORMAT_RGBA8)
	var o := Vector2(half, half / 2.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = variant * 7919 + 17
	var dot := func(q: Vector2, w: int, col: Color) -> void:
		var p := Vector2i(int(floorf(q.x / 2.0) * 2.0 + o.x), int(floorf(q.y / 2.0) * 2.0 + o.y))
		img.fill_rect(Rect2i(p, Vector2i(w, w)).intersection(Rect2i(0, 0, img.get_width(), img.get_height())), col)
	var n := int(44 * size)
	for i in n:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 19.0 * size
		var col: Color = BLOOD[rng.randi() % BLOOD.size()]
		col.a = 0.9 if r < 12.0 * size else 0.7
		dot.call(Vector2(cos(a) * r, sin(a) * r * 0.5), 2 * (1 + rng.randi() % 2), col)
	# a few spatters further out
	for i in 5:
		var a := rng.randf() * TAU
		var r := (20.0 + rng.randf() * 8.0) * size
		var col: Color = BLOOD[rng.randi() % BLOOD.size()]
		col.a = 0.8
		dot.call(Vector2(cos(a) * r, sin(a) * r * 0.5), 2, col)
	return ImageTexture.create_from_image(img)


## Which grazing frame an animal shows now. Each animal keeps its own pace (0.45-1.1 s a step) and its
## own starting point, and each step picks its pose at random, so it sometimes holds a pose a while
## and a herd never moves in step. Worked out from the id and the clock: nothing to store.
func _graze_frame(id: int, frames: int) -> int:
	if frames <= 1:
		return 0
	var h := (id * 2654435761) & 0x7fffffff
	var period := 450 + h % 650
	var step := (Time.get_ticks_msec() + (h >> 10) % 7000) / period
	var r := (((step * 1103515245 + id * 12345 + 7) & 0x7fffffff) >> 8) & 0xffff
	return r % frames


## Which job animation a unit should show right now ("" = none).
func _work_action(e: Dictionary) -> String:
	if e["st"] == "feast":
		return "butcher"     # crouched over the body, tearing at it
	if e["st"] == "cannibal" and e["path"].is_empty() and sim.tick - e["act_tick"] < 15:
		return "chop"        # clubbing the victim, blow after blow
	if not (e["st"] in ["gather", "build", "craft"]) or sim.tick - e["act_tick"] > 3:
		return ""
	if e["st"] == "build" or e["st"] == "craft":
		return "build"
	var t: Dictionary = sim.ents.get(e["tgt"], {})
	if t.is_empty():
		return ""
	if t["k"] == "b":
		return str(sim.bdef(t).get("gather_action", "farm"))
	var rd: Dictionary = Mods.data.resources.get(t["type"], {})
	if rd.get("huntable", false):
		return "hunt" if t.get("alive", false) else "butcher"
	return str(rd.get("action", "pick"))


## Fishing: a rod held out over the water, the line sagging down to a bobber that dips now and then.
func _draw_fishing_line(e: Dictionary, p: Vector2, fh: float) -> void:
	var t: Dictionary = sim.ents.get(e["tgt"], {})
	if t.is_empty():
		return
	var tip := p + Vector2(14 * _face(e), -fh * 0.72)
	var hand := p + Vector2(4 * _face(e), -fh * 0.42)
	draw_line(hand, tip, Color(0.42, 0.3, 0.18), 1.5)
	var tt: float = Time.get_ticks_msec() / 1000.0 + e["id"] * 0.9
	var c := iso(float(t["tx"]) + 0.5, float(t["ty"]) + 0.5)
	var bob := c + Vector2(sin(e["id"] * 1.3) * 8.0, cos(e["id"] * 0.7) * 4.0)
	var dip := 2.0 if fmod(tt, 3.1) < 0.35 else sin(tt * 3.0) * 0.6
	bob.y += dip
	var mid := (tip + bob) / 2 + Vector2(0, 6)
	var pts := PackedVector2Array()
	for i in 9:
		var k := i / 8.0
		pts.append(tip.lerp(mid, k).lerp(mid.lerp(bob, k), k))
	draw_polyline(pts, Color(0.92, 0.92, 0.85, 0.75), 1.0)
	draw_circle(bob, 2.0, Color(0.85, 0.2, 0.15))
	draw_circle(bob + Vector2(0, -1), 1.0, Color(1, 1, 1))
	if dip > 1.0:
		draw_arc(bob + Vector2(0, 1), 5.0, 0, TAU, 12, Color(0.9, 0.96, 1.0, 0.5), 1.0)


# ---- "gpu_units": plain units (walking, standing, working without a job animation, nothing over their
# heads) drawn by the graphics card. Once a game step every plain unit in (and around) the view goes
# into the mesh of its depth band (one diagonal row of tiles: tx + ty after turning the view) and its
# sheet; the sorted pass in _draw() draws each band's meshes just before the first thing standing in
# front of that band. Each instance carries where it stands now (transform) and how far back it stood
# a step ago (px, in the transform's two spare floats): the node's shader eases it by gu_k, set once a frame. Everything else
# (special units: see _gu_plain) stays on the old per-unit path, found and drawn each frame as before.
const GU_FLOATS := 16                         # per instance: 2D transform (8), colour (4), custom (4)
var _gu_tick := -1
var _gu_sim = null
var _gu_area := Rect2()                       # the part of the world the bands were filled for
var _gu_pool: Array = []                      # MultiMeshes to reuse
var _gu_quad: ArrayMesh
var _gu_old_mat: Material
var _gu_on := false
var _gu_sel := {}                             # the selection the bands were filled with
var _gu_selh := 0
var _gu_lod := false
var _gu_ms := 0                               # when the bands were filled (the hit flashes count from it)
var _gu_stats := OS.get_environment("GU_STATS") != ""   # print plain / special counts once a second


# The view turning: instances are placed for the angle they were filled at (_gu_va_fill); the shader
# moves each one's anchor (its feet) to where the current angle puts it. On screen that is a linear map
# about the map's middle (gu_c): screen -> tiles, turn by the angle since, tiles -> screen (gu_rx, gu_ry
# its columns, set in _gu_prepare). The picture itself only moves (upright sprites are not turned). The
# depth bands keep the filled angle's order (redone each step, or as soon as the worker is free).
const GU_TURN_CODE := """uniform bool gu_turned = false;
uniform vec2 gu_rx = vec2(1.0, 0.0);
uniform vec2 gu_ry = vec2(0.0, 1.0);
uniform vec2 gu_c = vec2(0.0);
vec2 gu_moved(vec2 al, vec2 back, mat4 mm) {
	// (al: the anchor in the quad's units; back: how far back it stood, px; the result in the quad's units)
	vec2 sc = vec2(mm[0].x, mm[1].y);
	if (!gu_turned) {
		return back * (1.0 - gu_k) / sc;
	}
	vec2 aw = (mm * vec4(al, 0.0, 1.0)).xy;
	vec2 d = aw - gu_c + back * (1.0 - gu_k);
	return (gu_rx * d.x + gu_ry * d.y + gu_c - aw) / sc;
}
// ("gpu_statics") things standing still are placed relative to a point on the ground, given in tiles in
// the spare floats of the instance's transform: where the view of the moment has that point
// (gs_o: the map's middle in tiles, and its height on screen; gs_tx, gs_ty: a tile's step on screen)
uniform vec3 gs_o = vec3(0.0);
uniform vec2 gs_tx = vec2(32.0, 16.0);
uniform vec2 gs_ty = vec2(-32.0, 16.0);
vec2 gs_at(mat4 mm) {
	vec2 d = vec2(mm[2].x, mm[2].y) - gs_o.xy;
	return (vec2(0.0, gs_o.z) + gs_tx * d.x + gs_ty * d.y) / vec2(mm[0].x, mm[1].y);
}
// ... and buildings with a sheet of turned pictures show the ones for the angle of the moment, picked
// here (nothing is filled again while the view turns): the picture drawn in full, the one mixed over it
// (both as pictures on from the building's own turn) and how much of it (0: none); set in _gs_prepare
uniform vec3 gs_pic = vec3(0.0);
varying vec2 gs_uv2;
varying float gs_mix;
// (a sheet with fewer pictures, an older mod's, gives the nearest: how many it has across and down is its size
// over one picture's; the same rounding as game_static.gd _nearest_angle)
float gs_index(float base, float v, vec2 grid) {
	float n = grid.x * grid.y;
	return mod(floor(mod(base + v, VANGLES) * n / VANGLES + 0.5), n);
}
vec2 gs_frame(float i, vec2 uv, vec2 size, vec2 grid) {
	float row = floor((i + 0.5) / grid.x);
	return (vec2(i - row * grid.x, row) + uv) * size;
}
"""
var _gu_va_fill := 0.0                         # the view angle the bands in the meshes were filled for
var _gu_va := 0.0


func _gu_shader_code() -> String:
	# What an instance carries, and how exactly (Godot 4.3, GL Compatibility: the 8 floats of the 2D
	# transform reach the shader as they are, 32-bit, the two spare ones included (MODEL_MATRIX[2].xy);
	# colour and custom data are squeezed to 16-bit half floats: whole numbers are exact only up to 2048,
	# fractions to 11 bits). So: places and distances in px go in the transform; custom data holds small
	# whole numbers or coarse fractions; the colour holds only tints, flags and whole numbers of 8ths /
	# 255ths within 0..1, read with rounding (they would survive 8-bit storage too).
	#   custom.w == 0: not an instance (an ordinary draw).
	#   custom.y < -0.5: a building's picture ("gpu_statics"): custom = its place in the sheet in texels,
	#     (+-(1 + x), -(1 + y), +-w, h): x < 0 = in its owner's colour, w < 0 = mirrored; colour = the
	#     team colour or tint, a = fade; spare floats = its ground point (tiles).
	#   custom.y < -3000: a building with a sheet of turned pictures: custom = (1 + its own turn in pictures,
	#     -4096, one picture's size in the sheet, texels); colour = the team colour; the picture by gs_pic
	#     (-8192, a wall's part: the nearest picture alone, nothing mixed over it).
	#   else by colour a, in 8ths: 8 a unit's frame, from the units' atlas (custom = its row's top left in
	#     texels, +-frame width (< 0: mirrored), frame height; colour r = frame * 2 + slave in 255ths,
	#     g = job frames * 16 + phase in 255ths, b = ms left of its hit flash in 255ths); 6 a carried load,
	#     from the atlas too (custom = picture's top left, +-size, height on the unit px; colour g = bobs);
	#     7 a one-row picture: carried load, ground shadow (custom = picture, anchor x, pictures in the
	#     sheet, anchor y; colour g = bobs); 5 a tree, rock, bush or cast shadow ("gpu_statics": custom = its
	#     part of the sheet, spare floats = ground point); 4 a flat bar (colour rgb, custom = alpha, anchor
	#     x, y in px, 1); 3 a dust puff (custom = which of the two, 0, facing, 1).
	#   Units' spare floats: how far back it stood a step ago, px (eased away by gu_k).
	return TEAM_SHADER.replace("varying vec4 vcol;", "varying vec4 vcol;\nuniform float gu_k = 1.0;\nuniform float gu_t = 0.0;\nuniform float gu_bob = 0.0;\nuniform float gu_dt = 0.0;\nuniform float gu_dust = 0.0;\n" + GU_TURN_CODE.replace("VANGLES", "%d.0" % VIEW_ANGLES)).replace(
		"void vertex() {\n\tvcol = COLOR;\n}", """void vertex() {
	int kind = int(floor(COLOR.a * 8.0 + 0.5));
	gs_uv2 = UV;
	gs_mix = 0.0;
	if (INSTANCE_CUSTOM.w == 0.0) {
		vcol = COLOR;
	} else if (INSTANCE_CUSTOM.y < -3000.0) {
		vec2 uv = UV;
		float base = INSTANCE_CUSTOM.x - 1.0;
		vec2 grid = max(floor(1.0 / (TEXTURE_PIXEL_SIZE * INSTANCE_CUSTOM.zw) + 0.01), vec2(1.0));
		float i1 = gs_index(base, gs_pic.x, grid);
		float i2 = gs_index(base, gs_pic.y, grid);
		UV = gs_frame(i1, uv, INSTANCE_CUSTOM.zw, grid) * TEXTURE_PIXEL_SIZE;
		gs_uv2 = gs_frame(i2, uv, INSTANCE_CUSTOM.zw, grid) * TEXTURE_PIXEL_SIZE;
		// (walls, -8192: the nearest picture alone)
		gs_mix = i1 == i2 || INSTANCE_CUSTOM.y < -6000.0 ? 0.0 : gs_pic.z;
		vcol = vec4(COLOR.rgb + 2.0, 1.0);
		VERTEX += gs_at(MODEL_MATRIX);
	} else if (INSTANCE_CUSTOM.y < -0.5) {
		vec2 uv = UV;
		if (INSTANCE_CUSTOM.z < 0.0) {
			uv.x = 1.0 - uv.x;
		}
		bool team = INSTANCE_CUSTOM.x < 0.0;
		vec2 px = vec2(abs(INSTANCE_CUSTOM.x), -INSTANCE_CUSTOM.y) - 1.0;
		UV = (px + uv * abs(INSTANCE_CUSTOM.zw)) * TEXTURE_PIXEL_SIZE;
		vcol = team ? vec4(COLOR.rgb + 2.0, COLOR.a) : COLOR;
		VERTEX += gs_at(MODEL_MATRIX);
	} else if (kind == 5) {
		UV = INSTANCE_CUSTOM.xy + UV * INSTANCE_CUSTOM.zw;
		vcol = vec4(1.0);
		VERTEX += gs_at(MODEL_MATRIX);
	} else if (kind == 8) {
		VERTEX += gu_moved(vec2(0.5, 0.9), MODEL_MATRIX[2].xy, MODEL_MATRIX);
		vec2 uv = UV;
		if (INSTANCE_CUSTOM.z < 0.0) {
			uv.x = 1.0 - uv.x;
		}
		// (in the units' atlas, _gu_slot: custom = the frame row's top left in texels, +-frame width, height;
		// colour r = frame * 2 + slave, in 255ths)
		float fs = floor(COLOR.r * 255.0 + 0.5);
		float f = floor(fs * 0.5 + 0.01);
		bool slave = fs - f * 2.0 > 0.5;
		float code = floor(COLOR.g * 255.0 + 0.5);
		if (code > 0.5) {
			float nf = floor(code / 16.0 + 0.001);
			f += mod(gu_t + code - nf * 16.0, nf);
		}
		vec2 fsz = abs(INSTANCE_CUSTOM.zw);
		UV = (vec2(INSTANCE_CUSTOM.x + f * fsz.x, INSTANCE_CUSTOM.y) + uv * fsz) * TEXTURE_PIXEL_SIZE;
		vcol = gu_dt < COLOR.b * 255.0 - 0.5 ? vec4(1.9, 1.5, 1.4, 1.0) : (slave ? vec4(0.74, 0.7, 0.66, 1.0) : vec4(1.0));
	} else if (kind == 7) {
		VERTEX += gu_moved(INSTANCE_CUSTOM.yw, MODEL_MATRIX[2].xy, MODEL_MATRIX);
		if (COLOR.g > 0.5) {
			VERTEX.y += gu_bob / MODEL_MATRIX[1].y;
		}
		UV = vec2((INSTANCE_CUSTOM.x + UV.x) / INSTANCE_CUSTOM.z, UV.y);
		vcol = vec4(1.0);
	} else if (kind == 6) {
		// a carried load in the units' atlas: custom = its picture's top left in texels, +-its size (< 0: the
		// unit faces left), how high on the unit (px); colour g = bobs
		float cs = abs(INSTANCE_CUSTOM.z);
		float sg = INSTANCE_CUSTOM.z < 0.0 ? -1.0 : 1.0;
		VERTEX += gu_moved(vec2((cs * 0.5 + 4.0 * sg) / cs, INSTANCE_CUSTOM.w / cs), MODEL_MATRIX[2].xy, MODEL_MATRIX);
		if (COLOR.g > 0.5) {
			VERTEX.y += gu_bob / MODEL_MATRIX[1].y;
		}
		UV = (INSTANCE_CUSTOM.xy + UV * cs) * TEXTURE_PIXEL_SIZE;
		vcol = vec4(1.0);
	} else if (kind == 4) {
		VERTEX += gu_moved(INSTANCE_CUSTOM.yz / vec2(MODEL_MATRIX[0].x, MODEL_MATRIX[1].y), MODEL_MATRIX[2].xy, MODEL_MATRIX);
		vcol = vec4(COLOR.rgb, INSTANCE_CUSTOM.x);
	} else if (kind == 3) {
		// (as _units_under's puffs: out of step by where the walker is, growing, lifting and fading)
		vec2 mv = gu_moved(vec2(0.0), MODEL_MATRIX[2].xy, MODEL_MATRIX);
		float ph = fract(gu_dust + (MODEL_MATRIX[3].x + mv.x) * 0.0286 + INSTANCE_CUSTOM.x * 0.5);
		float r = (1.5 + ph * 2.5) * 1.25;
		VERTEX = mv + vec2(-INSTANCE_CUSTOM.z * (4.0 + ph * 7.0), -1.0 - ph * 3.0) + (UV * 2.0 - 1.0) * r;
		vcol = vec4(0.62, 0.52, 0.38, 0.36 * (1.0 - ph));
	} else {
		vcol = COLOR;
	}
}""").replace("""		COLOR = mag ? vec4((vcol.rgb - 2.0) * t.r, t.a) : t;
""", """		COLOR = mag ? vec4((vcol.rgb - 2.0) * t.r, t.a) : t;
		if (gs_mix > 0.0) {
			// the next angle's picture over it, in the same dot pattern (as a second drawing would be)
			ivec2 bp = ivec2(floor(gs_uv2 / TEXTURE_PIXEL_SIZE));
			if (gs_mix > (BAYER[(bp.x & 3) + (bp.y & 3) * 4] + 0.5) / 16.0) {
				vec4 b = texture(TEXTURE, gs_uv2);
				if (b.r > 0.298 && b.g < 0.251 && abs(b.r - b.b) < 0.153) {
					b.rgb = (vcol.rgb - 2.0) * b.r;
				}
				float a = b.a + COLOR.a * (1.0 - b.a);
				COLOR = vec4((b.rgb * b.a + COLOR.rgb * COLOR.a * (1.0 - b.a)) / max(a, 0.0001), a);
			}
		}
""")


func _gu_new_mm() -> MultiMesh:
	if _gu_quad == null:
		_gu_quad = ArrayMesh.new()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
		arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
		arr[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
		arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
		_gu_quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _gu_quad
	return mm


func _gu_fill(mm: MultiMesh, buf: PackedFloat32Array) -> void:
	var n := buf.size() / GU_FLOATS
	if mm.instance_count != n:
		mm.instance_count = n
	if n > 0:
		mm.buffer = buf


## Called once a frame from _draw(): whether plain units take the graphics-card path this frame
## (filling the bands again when a new step has arrived or the view left the filled area).
func _gu_prepare() -> bool:
	# (also while the view turns: see GU_TURN_CODE)
	var want: bool = Settings.get_v("gpu_units") and not Settings.always_show_health
	if want != _gu_on:
		_gu_on = want
		if want:
			_nat_draw_load()
			if _gu_mat == null:
				var sh := Shader.new()
				sh.code = _gu_shader_code()
				_gu_mat = ShaderMaterial.new()
				_gu_mat.shader = sh
			_gu_old_mat = material
			material = _gu_mat
		else:
			material = _gu_old_mat
			_gu_tick = -1
			_gu_ready = false
	# ("view_threads" with multi_core: filled on another core; see _gu_start)
	if _gu_task >= 0 and WorkerThreadPool.is_task_completed(_gu_task):
		var _tw := Time.get_ticks_usec()
		WorkerThreadPool.wait_for_task_completion(_gu_task)
		_gu_task = -1
		if want:
			_gu_take(_gu_job)
		_perf("gpu:build", _tw)
		_perf("gpu:take", _tw)
	if not want:
		return false
	if not _gu_lead_job.is_empty() and _gu_lead_task < 0:
		var _tl := Time.get_ticks_usec()
		_gu_lead_take()
		_perf("gpu:build", _tl)
	var threaded: bool = back != null and Settings.get_v("view_threads")
	var vp := get_viewport_rect().size / cam.zoom
	var view := Rect2(cam.position - vp / 2 - Vector2(140, 140), vp + Vector2(280, 280))
	var selh: int = selected.hash()
	# (also while a step is under way: a new step has only just begun when the tick changes, and every
	# unit is placed where it stood when the step began, as _units_under does)
	var encl := _gu_area.encloses(view)
	if view_angle != _gu_va_fill:
		# (turned since: the view's corners where the filled angle had them)
		var a := _gu_va_fill - view_angle
		encl = true
		for cp in [view.position, view.end, Vector2(view.position.x, view.end.y), Vector2(view.end.x, view.position.y)]:
			encl = encl and _gu_area.has_point(_gu_turn_pt(cp, a))
	if not (threaded and _gu_task >= 0) and (sim.tick != _gu_tick or _gu_sim != sim or not encl \
			or selh != _gu_selh or _lod != _gu_lod \
			or (view_angle != _gu_va_fill and not is_turning())):
		# (turning: filled once a step as when the view is still, on the worker too (it used to fill again
		# as soon as it was free: a millisecond of handing over a frame). The shader takes the batches the
		# rest of the way; which way a unit faces and its row are a step stale until then.)
		_gu_selh = selh
		_gu_lod = _lod
		_gu_sel.clear()
		for sid in selected:
			_gu_sel[sid] = true
		var _t := Time.get_ticks_usec()
		if threaded:
			_gu_start(view.grow(maxf(300.0, vp.x * 0.25)), view)
		else:
			_gu_build(view.grow(maxf(300.0, vp.x * 0.25)), view)
			_gu_shown = sim.tick
			_gu_ready = true
			_gu_va = view_angle
			_gu_va_fill = view_angle
		_perf("gpu:build", _t)
	if _gu_tick < 0 or not _gu_ready:
		return false              # (nothing filled yet)
	# (batches of an earlier step than the one shown, while the next are being filled: eased to their end)
	_gu_mat.set_shader_parameter("gu_k", clampf(_disp_acc * Sim.TPS + float(sim.tick - _gu_shown), 0.0, 1.0))
	var ms := Time.get_ticks_msec()
	_gu_mat.set_shader_parameter("gu_t", float(ms / 140))
	_gu_mat.set_shader_parameter("gu_bob", 1.0 if int(ms / 200) % 2 == 0 else 0.0)
	_gu_mat.set_shader_parameter("gu_dt", float(ms - _gu_ms))
	_gu_mat.set_shader_parameter("gu_dust", fmod(ms / 1000.0 * 2.2, 1.0))
	var turned := _gu_va != view_angle
	if turned or _gu_turned:
		_gu_turned = turned
		_gu_mat.set_shader_parameter("gu_turned", turned)
		if turned:
			# the angle since the fill, as a map of the screen about the map's middle (see GU_TURN_CODE)
			var a := view_angle - _gu_va
			var c := Vector2(0.0, sim.N * HALF_H)
			_gu_mat.set_shader_parameter("gu_rx", _gu_turn_pt(c + Vector2(1, 0), a) - c)
			_gu_mat.set_shader_parameter("gu_ry", _gu_turn_pt(c + Vector2(0, 1), a) - c)
			_gu_mat.set_shader_parameter("gu_c", c)
	return true


## A point on screen turned by angle a about the map's middle (where iso() puts it after the view turns
## by a more): screen -> tiles, turn, tiles -> screen.
func _gu_turn_pt(sp: Vector2, a: float) -> Vector2:
	var c := Vector2(0.0, sim.N * HALF_H)
	var d := sp - c
	var tx := (d.x / HALF_W + d.y / HALF_H) * 0.5
	var ty := (d.y / HALF_H - d.x / HALF_W) * 0.5
	var ca := cos(a)
	var sa := sin(a)
	var rx := tx * ca - ty * sa
	var ry := tx * sa + ty * ca
	return c + Vector2((rx - ry) * HALF_W, (rx + ry) * HALF_H)


## Whether this unit can be drawn by the band meshes: nothing about it the shader doesn't do.
func _gu_plain(e: Dictionary, kind: Array) -> bool:
	if kind[0] == null:
		return false
	var st: String = e["st"]
	if st == "drown" or st == "feast" or st == "cannibal" or st == "craft" or st == "retire":
		return false
	if e.get("cold", false) or e.get("awol", false):
		return false
	if e["hp"] < int(kind[9]) and _gu_sel.has(e["id"]):
		return false              # (hurt and selected: its bar is left out; the old path knows)
	if int(e.get("bloody_until", 0)) > sim.tick:
		return false
	var o: int = e["owner"]
	if o >= 0 and _starving[o]:
		return false
	if st == "idle" and o == my_slot and kind[8] and not e.get("arms", false):
		return false              # (the "?" over its head)
	if st != "idle" and st != "move" and _f_anim and sim.tick - e["act_tick"] <= 3:
		var act := _work_action(e)
		if act == "fish" or (act != "" and not kind[5].has(act)):
			return false          # (fishing: the rod and line; a job without its row: as the old path does)
	return true


func _gu_build(area: Rect2, view: Rect2) -> void:
	_gu_lead_same = false
	if _n_draw != null and _gu_build_native(area, view):
		return
	_gu_tick = sim.tick
	_gu_ms = Time.get_ticks_msec()
	var now := _gu_ms
	var stepping: bool = sim.stepping
	var fx2: bool = _fx >= 2
	var want_dust: bool = _fx >= 3
	var n_plain := 0
	_gu_sim = sim
	_gu_area = area
	_gu_special.clear()
	if sim.tick / Sim.TPS != _u_kind_at:
		_u_kind_at = sim.tick / Sim.TPS
		_u_kind.clear()
	_starving.clear()
	for pl in sim.players:
		_starving.append(bool(pl.get("starving", false)))
	var fog := vision != null and not vision.reveal_all
	var friends: Array = []
	if fog:
		for pl in sim.players:
			friends.append(vision.is_friend(pl.slot))
	# the grid buckets under the area
	var c0: Vector2 = world_to_tile(area.position)
	var c1: Vector2 = world_to_tile(area.position + Vector2(area.size.x, 0))
	var c2: Vector2 = world_to_tile(area.end)
	var c3: Vector2 = world_to_tile(area.position + Vector2(0, area.size.y))
	var cellf := float(Sim.CELL)
	var gx0 := floori(clampf(minf(minf(c0.x, c1.x), minf(c2.x, c3.x)), 0, sim.N - 1) / cellf) - 1
	var gx1 := floori(clampf(maxf(maxf(c0.x, c1.x), maxf(c2.x, c3.x)), 0, sim.N - 1) / cellf) + 1
	var gy0 := floori(clampf(minf(minf(c0.y, c1.y), minf(c2.y, c3.y)), 0, sim.N - 1) / cellf) - 1
	var gy1 := floori(clampf(maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y)), 0, sim.N - 1) / cellf) + 1
	var ents: Dictionary = sim.ents
	var m := float(Sim.M)
	var turned := _vsin != 0.0 or _vcos != 1.0
	var mid := sim.N * 0.5
	var tick: int = sim.tick
	var seen := {}
	var ubuf := PackedFloat32Array()            # the units (each with its load after it), as met...
	var keys := PackedInt64Array()              # ...and their band and order (_gu_key)
	var btab := _gu_btab(gx0, gx1, gy0, gy1)
	var sizes := _tgt_sizes()
	var shadow := PackedFloat32Array()
	var dust := PackedFloat32Array()         # walking dust (fx High), drawn after the shadows
	var bars := PackedFloat32Array()          # the dark backs...
	var fills := PackedFloat32Array()         # ...then the fills over them (as _units_over draws them)
	var anim: bool = _f_anim
	var inst := PackedFloat32Array()
	inst.resize(GU_FLOATS)
	for gy in range(gy0, gy1 + 1):
		for gx in range(gx0, gx1 + 1):
			var ul = sim._grid.get(Vector2i(gx, gy))
			if not ul:
				continue
			for id in ul:
				if seen.has(id):
					continue
				seen[id] = true
				var e = ents.get(id)
				if e == null or e["k"] != "u":
					continue
				var kind := _unit_kind(e)
				if not _gu_plain(e, kind) or keys.size() * 2 >= GU_K_MAXI:
					_gu_special.append(id)
					continue
				var slot := _gu_slot(kind[0])
				if slot.x < 0:
					_gu_special.append(id)          # (its sheet isn't in the atlas: the old path)
					continue
				if fog and not (e["owner"] >= 0 and friends[e["owner"]]) and not vision.can_see(e):
					continue
				var ex: float = e["x"]
				var ey: float = e["y"]
				if stepping:
					var ab = _at_begin.get(id)
					if ab != null:
						ex = ab.x
						ey = ab.y
				var tx := ex / m
				var ty := ey / m
				var px := tx
				var py := ty
				var pp = prev_pos.get(id)
				if pp != null:
					px = pp.x / m
					py = pp.y / m
				if turned:
					var dx := tx - mid
					var dy := ty - mid
					tx = mid + dx * _vcos - dy * _vsin
					ty = mid + dx * _vsin + dy * _vcos
					dx = px - mid
					dy = py - mid
					px = mid + dx * _vcos - dy * _vsin
					py = mid + dx * _vsin + dy * _vcos
				var p := Vector2((tx - ty) * HALF_W, (tx + ty) * HALF_H)
				if not area.has_point(p):
					continue
				var fc: int = e.get("face", 1)
				if turned:
					var tdx := 0.0                    # (at work or in a fight: to its target, see _target_dx)
					if AT_TARGET.has(e["st"]) and e["path"].is_empty():
						tdx = _target_dx(e, ents, sizes, _vcos, _vsin)
					if absf(tdx) > TARGET_DX:
						_sface[id] = 1 if tdx > 0 else -1
					elif pp != null:
						var mx: float = (ex - pp.x) / m
						var my: float = (ey - pp.y) / m
						var sdx := ((mx * _vcos - my * _vsin) - (mx * _vsin + my * _vcos)) * HALF_W
						if absf(sdx) > 0.05:
							_sface[id] = 1 if sdx > 0 else -1
					fc = int(_sface.get(id, fc * _face_mul))
				n_plain += 1
				# hit since the last fill: its flash (and sparks), as _draw_unit does it
				var rem := 0
				if fx2:
					var lh = _last_hp.get(id)
					var hp: int = e["hp"]
					if lh != hp:
						if lh != null and hp < int(lh):
							_hit_until[id] = now + 140
							if view.has_point(p):
								_spawn_sparks(p + Vector2(0, -float(kind[3]) * 0.45), 5 if _fx == 2 else 9, Color(1.0, 0.85, 0.5))
						_last_hp[id] = hp
					var hu = _hit_until.get(id)
					if hu != null:
						rem = int(hu) - now
						if rem <= 0:
							_hit_until.erase(id)
							rem = 0
				var ddx := (px - py) * HALF_W - p.x       # how far back it stood (eased away by the shader)
				var ddy := (px + py) * HALF_H - p.y
				# its frame, as _draw_unit picks it (without job rows: those units take the old path)
				var st: String = e["st"]
				var has_path: bool = not e["path"].is_empty()
				var f := 0
				if st == "move":
					f = 1 + int((tick / 2 + id) % 2)
				elif st != "idle":
					var since: int = tick - e["act_tick"]
					if st == "attack":
						if since < 3:
							f = 3
						elif has_path:
							f = 1 + int((tick / 2 + id) % 2)
					elif st == "gather" or st == "build":
						if since < 2:
							f = 4 if (tick / 3 + id) % 2 == 0 else 0
						elif has_path:
							f = 1 + int((tick / 2 + id) % 2)
					elif st == "return":
						if has_path:
							f = 1 + int((tick / 2 + id) % 2)
				var frames: int = kind[1]
				f = mini(f, frames - 1)
				var fw: int = kind[2]
				var fh: int = kind[3]
				var row := 0
				var code := 0             # a job row: its frame is picked by the shader from the clock
				if anim and st != "idle" and st != "move" and tick - e["act_tick"] <= 3:
					var act := _work_action(e)
					if act != "":
						row = int(kind[5][act])
						var nf: int = kind[6]
						f = 0
						code = mini(nf, 15) * 16 + ((id * 3) % nf) % 16
				inst[0] = fw
				inst[3] = p.x - fw / 2.0
				inst[5] = fh
				inst[7] = p.y - fh + float(kind[4])
				inst[2] = ddx                 # (how far back it stood, px: the transform's two spare floats, full 32-bit)
				inst[8] = float(f * 2 + (1 if e.has("slave") else 0)) / 255.0
				inst[6] = ddy
				inst[9] = code / 255.0         # (a job row: frames * 16 + phase, a whole number of 255ths)
				inst[10] = clampf(float(rem), 0.0, 255.0) / 255.0
				inst[11] = 1.0                # (kind 8 of 8: a unit's frame; see the shader)
				inst[12] = float(slot.x)      # (whole texels in the atlas: its row's top left, +-frame width (< 0: mirrored), height)
				inst[13] = float(slot.y + row * fh)
				inst[14] = (-1.0 if fc < 0 else 1.0) * fw
				inst[15] = fh
				var band := int(floor(tx + ty))
				# (a building of the same row that stands in front of this unit and may overlap it: the unit
				# goes with the row behind, drawn before that building, as the sorted pass would have it)
				var brow = btab.get(band)
				if brow != null:
					var ukey: float = floor((tx + ty) * 256.0)
					var uacross: float = tx - ty
					for q in range(0, brow.size(), 4):
						if (brow[q] > ukey or (brow[q] == ukey and brow[q + 1] > id)) and absf(brow[q + 2] - uacross) < brow[q + 3]:
							band -= 1
							break
				var at := ubuf.size() / GU_FLOATS
				ubuf.append_array(inst)
				var carried := false
				# carrying a load home: on the shoulder (as _draw_unit puts it), right after the unit
				if code == 0 and e["carry_n"] > 0 and kind[7] != null and not _lod:
					var ci: int = CARRY_ORDER.find(e["carry_t"])
					var cslot := _gu_slot(kind[7])
					if ci >= 0 and cslot.x >= 0:
						var ct: Texture2D = kind[7]
						var cs := float(ct.get_height())
						var sg := -1.0 if fc < 0 else 1.0
						inst[0] = cs
						inst[3] = p.x - cs / 2.0 - 4.0 * sg
						inst[5] = cs
						inst[7] = p.y - fh * 0.78
						inst[2] = ddx
						inst[8] = 0.0
						inst[6] = ddy
						inst[9] = 1.0 if (st == "move" or st == "return") else 0.0     # (bobs as it walks)
						inst[10] = 0.0
						inst[11] = 0.75               # (kind 6: a load from the atlas)
						inst[12] = float(cslot.x) + ci * cs     # (its picture's top left, texels)
						inst[13] = float(cslot.y)
						inst[14] = cs * sg                      # (its size; < 0: facing left)
						inst[15] = fh * 0.78                    # (how high on the unit, px)
						ubuf.append_array(inst)
						carried = true
				keys.append(_gu_key(band, floor((tx + ty) * 256.0), id, carried, at))
				# hurt: its health bar (a dark back, then the fill in its side's colour), drawn over all units
				var mhp := float(kind[9])
				if e["hp"] < int(kind[9]):
					var o: int = e["owner"]
					var col := Color(0.3, 0.9, 0.3) if o == my_slot else (Color(0.9, 0.3, 0.3) if o < 0 or sim.is_enemy(my_slot, o) \
						else Color(0.35, 0.65, 0.95))
					var bx := p.x - 8.0
					var by := p.y - UNIT_H - 4.0
					var bw := 15.0 * clampf(float(e["hp"]) / maxf(1.0, mhp), 0.0, 1.0)
					inst[0] = 16.0
					inst[3] = bx
					inst[5] = 3.0
					inst[7] = by
					inst[2] = ddx
					inst[8] = 0.0
					inst[6] = ddy
					inst[9] = 0.0
					inst[10] = 0.0
					inst[11] = 0.5                # (kind 4: a flat bar in the colour; custom = alpha, its anchor (the unit's feet) in px, 1)
					inst[12] = 0.7
					inst[13] = 8.0
					inst[14] = UNIT_H + 4.0
					inst[15] = 1.0
					bars.append_array(inst)
					bw = maxf(bw, 0.01)
					inst[0] = bw
					inst[3] = bx + 0.5
					inst[5] = 2.0
					inst[7] = by + 0.5
					inst[2] = ddx
					inst[8] = col.r
					inst[6] = ddy
					inst[9] = col.g
					inst[10] = col.b
					inst[11] = 0.5
					inst[12] = 1.0
					inst[13] = 7.5
					inst[14] = UNIT_H + 3.5
					inst[15] = 1.0
					fills.append_array(inst)
				# its ground shadow (24 x 10, under its feet)
				inst[0] = 24.0
				inst[3] = p.x - 12.0
				inst[5] = 10.0
				inst[7] = p.y - 5.0
				inst[2] = ddx
				inst[8] = 0.0
				inst[6] = ddy
				inst[9] = 0.0
				inst[10] = 0.0
				inst[11] = 0.875
				inst[12] = 0.0
				inst[13] = 0.5               # (anchor: its middle)
				inst[14] = 1.0
				inst[15] = 0.5
				shadow.append_array(inst)
				if want_dust and e["pi"] < e["path"].size() and (st == "move" or st == "attack" or st == "return" or st == "gather" or st == "build"):
					# walking: two dust puffs behind its feet (kind 3: the shader grows, lifts and fades them by the clock)
					inst[0] = 1.0
					inst[3] = p.x
					inst[5] = 1.0
					inst[7] = p.y
					inst[11] = 0.375
					inst[12] = 0.0
					inst[13] = 0.0
					inst[14] = float(fc)
					inst[15] = 1.0
					dust.append_array(inst)
					inst[12] = 1.0
					dust.append_array(inst)
	# into the meshes, back to front
	_gu_put_bands(_gu_order(ubuf, keys))
	if _gu_shadow_mm == null:
		_gu_shadow_mm = _gu_new_mm()
	_gu_fill(_gu_shadow_mm, shadow)
	_gu_shadow_n = shadow.size() / GU_FLOATS
	_gu_dust_take(dust)
	if _gu_bar_mm == null:
		_gu_bar_mm = _gu_new_mm()
	bars.append_array(fills)
	if _gu_stats and sim.tick % Sim.TPS == 0:
		print("gpu_units: tick %d plain %d special %d" % [sim.tick, n_plain, _gu_special.size()])
	_gu_fill(_gu_bar_mm, bars)
	_gu_bar_n = bars.size() / GU_FLOATS


func _gu_dust_take(dust: PackedFloat32Array) -> void:
	_gu_dust_n = dust.size() / GU_FLOATS
	if _gu_dust_mm == null:
		if _gu_dust_n == 0:
			return
		_gu_dust_mm = _gu_new_mm()
	_gu_fill(_gu_dust_mm, dust)


## A white texel: what the flat bars are drawn with (not left to the renderer's stand-in for "no texture").
func _gu_white() -> Texture2D:
	if _gu_white_tex == null:
		var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_gu_white_tex = ImageTexture.create_from_image(img)
	return _gu_white_tex


# ---- The units' atlas: every unit sheet (each side's own colours) and carry sheet the bands use, copied
# into one texture as they are first met, so that a depth row's units, of whatever kind, go in ONE mesh
# in the sorted pass's order (depth, then id) with their loads right after them. 2048 wide, as tall as
# needed in powers of two up to 2048 (16 MB at most; one side's sheets take ~0.1 M texels). Sheets sit on
# whole texels with 2 clear texels between them; texel places stay below 2048 (exact in the 16-bit
# custom data). A sheet that doesn't fit gets (-1, -1): its units take the old path.
const GU_ATLAS_W := 2048
const GU_ATLAS_PAD := 2
var _gu_atlas_img: Image
var _gu_atlas: ImageTexture
var _gu_at: Dictionary = {}                   # sheet -> Vector2i its top left in the atlas ((-1, -1): not in it)
var _gu_shelf := Vector3i(0, 0, 0)            # the shelf being filled: x, y, height
var _gu_atlas_dirty := false


func _gu_slot(tex: Texture2D) -> Vector2i:
	if tex == null:
		return Vector2i(-1, -1)
	var s = _gu_at.get(tex)
	if s != null:
		return s
	var out := Vector2i(-1, -1)
	var img: Image = tex.get_image()
	if img != null:
		img = img.duplicate()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		var w := img.get_width() + GU_ATLAS_PAD
		var h := img.get_height() + GU_ATLAS_PAD
		if _gu_shelf.x + w > GU_ATLAS_W:
			_gu_shelf = Vector3i(0, _gu_shelf.y + _gu_shelf.z, 0)
		if w <= GU_ATLAS_W and _gu_shelf.y + h <= GU_ATLAS_W:
			var ah := 256 if _gu_atlas_img == null else _gu_atlas_img.get_height()
			while ah < _gu_shelf.y + h:
				ah *= 2
			if _gu_atlas_img == null or ah != _gu_atlas_img.get_height():
				var grown := Image.create(GU_ATLAS_W, ah, false, Image.FORMAT_RGBA8)
				if _gu_atlas_img != null:
					grown.blit_rect(_gu_atlas_img, Rect2i(Vector2i.ZERO, _gu_atlas_img.get_size()), Vector2i.ZERO)
				_gu_atlas_img = grown
			out = Vector2i(_gu_shelf.x, _gu_shelf.y)
			_gu_atlas_img.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), out)
			_gu_shelf.x += w
			_gu_shelf.z = maxi(_gu_shelf.z, h)
			_gu_atlas_dirty = true
	_gu_at[tex] = out
	return out


## The atlas as the meshes draw it (sent to the graphics card again after sheets were added).
func _gu_atlas_tex() -> Texture2D:
	if _gu_atlas_dirty:
		_gu_atlas_dirty = false
		if _gu_atlas == null:
			_gu_atlas = ImageTexture.create_from_image(_gu_atlas_img)
		elif _gu_atlas.get_size() != Vector2(_gu_atlas_img.get_size()):
			_gu_atlas.set_image(_gu_atlas_img)
		else:
			_gu_atlas.update(_gu_atlas_img)
	return _gu_atlas


# The band of each unit record, packed into one 64-bit sort key with the sorted pass's order inside it:
# band + 2 (12 bits) | depth in 1/256 tiles past the band's start (9: a unit moved to the row behind is
# 256..511) | id (25) | a load follows (1) | its first instance (16).
const GU_K_BAND := 51
const GU_K_DEPTH := 42
const GU_K_ID := 17
const GU_K_MAXI := 65535


static func _gu_key(band: int, ukey: float, id: int, carry: bool, at: int) -> int:
	return (clampi(band + 2, 0, 4095) << GU_K_BAND) | (clampi(int(ukey) - band * 256, 0, 511) << GU_K_DEPTH) \
		| ((id & 0x1FFFFFF) << GU_K_ID) | ((1 << 16) if carry else 0) | at


## The records (unit, then its load) sorted by their keys and cut into bands: [[band, instances], ...]
## back to front. (Static: the worker does it too.)
static func _gu_order(ubuf: PackedFloat32Array, keys: PackedInt64Array) -> Array:
	keys.sort()
	var out: Array = []
	var cur := -999999
	var buf := PackedFloat32Array()
	for k in keys:
		var b: int = (k >> GU_K_BAND) - 2
		if b != cur:
			if cur != -999999:
				out.append([cur, buf])
			cur = b
			buf = PackedFloat32Array()
		var i: int = (k & 0xFFFF) * GU_FLOATS
		buf.append_array(ubuf.slice(i, i + (GU_FLOATS * 2 if (k & 0x10000) != 0 else GU_FLOATS)))
	if cur != -999999:
		out.append([cur, buf])
	return out


## The sorted bands into the meshes (one each, drawn with the atlas).
func _gu_put_bands(order: Array) -> void:
	var used := 0
	_gu_bands.clear()
	var at := _gu_atlas_tex()
	for ob in order:
		if used >= _gu_pool.size():
			_gu_pool.append(_gu_new_mm())
		var mm: MultiMesh = _gu_pool[used]
		used += 1
		_gu_fill(mm, ob[1])
		_gu_bands.append([(int(ob[0]) + 1) * 256, (int(ob[0]) + 1) * HALF_H, [[mm, at]]])
	for i in range(used, _gu_pool.size()):
		_gu_fill(_gu_pool[i], PackedFloat32Array())


## Draws one band's meshes (unless the whole row is off screen: rows are level strips on screen).
func _gu_emit(bi: int, view: Rect2) -> void:
	var b: Array = _gu_bands[bi]
	var y: float = b[1]
	if not _gu_turned and (y < view.position.y - HALF_H * 2.0 or y - 120.0 > view.end.y):
		return
	for mt in b[2]:
		draw_multimesh(mt[0], mt[1])


# ---- "view_threads" (with multi_core and gpu_units): the bands are filled on another core. The drawing
# copy of the game (sim) has its tables replaced, never changed in place, when a step is taken over, and
# prev_pos likewise: a job takes its own references to them here, on the main thread, with everything
# else it needs worked out in small tables (the sheets of each kind, the job of each kind of target,
# the fog); the worker (_gu_work, static: it touches no node) reads only those and hands back the
# filled arrays; the next frame after it is done they go into the meshes (_gu_take). Until then the
# last step's batches are drawn (eased to their end). Units it can't decide (a kind or a target not in
# its tables yet) take the old path that step, and the tables are filled for the next.
var _gu_task := -1
var _gu_job: Dictionary = {}
var _gu_ready := false                        # a result is in the meshes
var _gu_shown := -1                           # the tick of the batches in the meshes
var _gu_wkind: Dictionary = {}                # "owner:type" -> [tex, frames, fw, fh, foot, anim rows, anim frames, carry tex, builds, full hp, rows, carry size, carry width, sheet's place in the atlas, carry sheet's]
var _gu_wkind_at := -1
var _gu_acts: Dictionary = {}                 # "k:type[:a]" of a target -> its job animation
var _gu_wlast: Dictionary = {}                # the worker's own: unit id -> hp at its last fill
var _gu_whit: Dictionary = {}                 # the worker's own: unit id -> time its flash ends
var _gu_reps: Dictionary = {}                 # "owner:type" -> a unit of that kind (to look the kinds up again)


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		_gu_lead_end()
		for name in _readers:
			WorkerThreadPool.wait_for_task_completion(_readers[name])
		_readers.clear()
	if what == NOTIFICATION_EXIT_TREE and _gu_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_gu_task)
		_gu_task = -1


func _gu_wkind_of(e: Dictionary) -> void:
	var k := _unit_kind(e)
	var tex: Texture2D = k[0]
	if tex == null:
		_gu_wkind["%d:%s" % [e["owner"], e["type"]]] = []
		return
	var ct: Texture2D = k[7]
	_gu_wkind["%d:%s" % [e["owner"], e["type"]]] = [tex, k[1], k[2], k[3], k[4], (k[5] as Dictionary).duplicate(), k[6], ct, k[8], k[9],
		float(tex.get_height()) / float(k[3]), float(ct.get_height()) if ct != null else 0.0, float(ct.get_width()) if ct != null else 0.0,
		_gu_slot(tex), _gu_slot(ct)]


## The buildings in the buckets the bands are filled from, by depth row: [sort key's depth (1/256 tiles),
## id, across (x - y after the view's turn, tiles), how near across a unit must be to overlap it, ...].
## The units of a row are drawn as one mesh after everything further back; a unit that the sorted pass
## would draw BEFORE a building of its own row (further back by a fraction of a tile at a turned view, or
## at the same depth and older, as ties go by id) is moved to the row behind with this: see the band
## choice in _gu_build / _gu_work. (Bridges are drawn under everyone: not in it.)
func _gu_btab(gx0: int, gx1: int, gy0: int, gy1: int) -> Dictionary:
	var out := {}
	var bgrid: Dictionary = sim._bgrid
	if bgrid.is_empty():
		return out
	var fog := vision != null and not vision.reveal_all
	var ents: Dictionary = sim.ents
	if _n_draw != null:
		var got = _n_draw.gu_btab(_gu_btab_of(bgrid, ents, gx0, gx1, gy0, gy1))
		if got != null:
			return got
	for gy in range(gy0, gy1 + 1):
		for gx in range(gx0, gx1 + 1):
			var bl = bgrid.get(Vector2i(gx, gy))
			if not bl:
				continue
			for bid in bl:
				var e = ents.get(bid)
				if e == null or e["k"] != "b" or (fog and not vision.can_see(e)):
					continue
				if sim.bdef(e).get("bridge", false):
					continue
				var n := sim.size_of(e)
				var cx: float = e["tx"] + n * 0.5
				var cy: float = e["ty"] + n * 0.5
				var depth := dsum(cx, cy)
				var row := floori(depth)
				var g = out.get(row)
				if g == null:
					g = PackedFloat64Array()
				else:
					out[row] = null           # (packed arrays are copied on write)
				g.append(floor(depth * 256.0))
				g.append(float(bid))
				g.append(iso(cx, cy).x / HALF_W)
				g.append(n + 0.8)
				out[row] = g
	return out


## What the library's gu_btab is handed.
func _gu_btab_of(bgrid: Dictionary, ents: Dictionary, gx0: int, gx1: int, gy0: int, gy1: int) -> Dictionary:
	var fog := vision != null and not vision.reveal_all
	var friends: Array = []
	if fog:
		for pl in sim.players:
			friends.append(vision.is_friend(pl["slot"]))
	return {"bgrid": bgrid, "ents": ents, "defs": sim.D["buildings"], "fog": fog, "friends": friends,
		"explored": vision.explored if fog else PackedByteArray(), "N": sim.N, "vcos": _vcos, "vsin": _vsin, "mid": sim.N * 0.5,
		"gx0": gx0, "gx1": gx1, "gy0": gy0, "gy1": gy1}


# ---- Ahead of the step (multi-core, gpu_units, the library there): a step that is made is not shown at
# once. First another core fills the units' batches from the snapshot nobody reads yet; a frame or two
# later the copy for drawing takes the snapshot over and the batches go into the meshes, in the same frame:
# nothing on screen is ever of two steps at once, and the frame the step arrives in doesn't have to go through
# every unit round the view (4-6 ms on a cold cache). The step shows a frame later than it could; it eases on
# from there over a step's time as always. What the filling notes (hits, flashes, facings) it keeps
# in tables of its own and hands back, so no table is ever touched by two cores.
var _gu_lead_task := -1
var _gu_lead_job: Dictionary = {}             # under way, or done and not yet in the meshes
var _gu_lead_t := 0
var _gu_lead_last: Dictionary = {}            # its own: unit id -> hp, unit id -> when its flash ends (as _last_hp, _hit_until)
var _gu_lead_hit: Dictionary = {}
var _gu_lead_same := false                    # they say what the view's own tables say (not after a filling on this core)
var gu_leads := [0, 0]                        # (for the tests) steps shown with batches made ahead; ahead but filled again


## A step is made and waits in `snap`: may it be taken over this frame? (No: its batches are being made.)
func _gu_lead(snap: Dictionary, busy: bool) -> bool:
	if _gu_lead_task >= 0:
		if not WorkerThreadPool.is_task_completed(_gu_lead_task) and Time.get_ticks_usec() - _gu_lead_t < 40000:
			return false
		_gu_lead_end()
		return true
	if busy or _n_draw == null or not _gu_on or not _gu_ready or _gu_sim != sim or warming or _gu_task >= 0 or cam == null \
			or Settings.get_v("view_threads"):
		return true
	var _t := Time.get_ticks_usec()
	var tick: int = snap["tick"]
	if _gu_wkind_at != sim.tick / Sim.TPS:
		# (once a second the kinds are looked up again, as _gu_build_native)
		_u_kind_at = sim.tick / Sim.TPS
		_u_kind.clear()
		_gu_wkind_at = _u_kind_at
		_gu_wkind = _gu_wkind.duplicate()     # (a kind whose example has died keeps its entry: see _gu_start)
		for key in _gu_reps:
			var e = sim.ents.get(_gu_reps[key])
			if e != null and e["k"] == "u":
				_gu_wkind_of(e)
	var vp := get_viewport_rect().size / cam.zoom
	var view := Rect2(cam.position - vp / 2 - Vector2(140, 140), vp + Vector2(280, 280))
	var job := _gu_job_of(view.grow(maxf(300.0, vp.x * 0.25)), view, snap)
	if not _gu_lead_same:
		_gu_lead_last = _last_hp.duplicate()
		_gu_lead_hit = _hit_until.duplicate()
		_gu_lead_same = true
	# (the selection as it will be then: without those who fell in this step, see _process_inner)
	var ents: Dictionary = snap["ents"]
	var left: Array = selected.filter(func(id): return ents.has(id))
	var sel := {}
	for sid in left:
		sel[sid] = true
	job["near"] = _near_job(snap["ents"], snap["_grid"])
	job.merge({"now_main": true, "lead": true, "sel": sel, "selh": left.hash(), "tick": tick, "reps": {},
		"last": _gu_lead_last, "hit": _gu_lead_hit}, true)
	_gu_lead_job = job
	_gu_lead_t = _t
	_gu_lead_task = WorkerThreadPool.add_task(_gu_lead_run.bind(job, _n_draw), true, "gpu_units ahead")
	_perf("gpu:ahead", _t)
	return false


static func _gu_lead_run(job: Dictionary, nat) -> void:
	job["ok"] = nat.gu_lead(job)


func _gu_lead_end() -> void:
	if _gu_lead_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_gu_lead_task)
		_gu_lead_task = -1


## In the frame the step was taken over in (from _gu_prepare): its batches into the meshes. If they can't be used
## nothing happens, and _gu_prepare fills them as usual.
func _gu_lead_take() -> void:
	var job := _gu_lead_job
	_gu_lead_job = {}
	if not is_same(job["ents"], sim.ents) or job.get("ok", false) != true or not job.has("bands"):
		_gu_lead_same = false
		gu_leads[1] += 1
		_drop_later([job])
		return
	gu_leads[0] += 1
	_gu_tick = sim.tick
	_gu_ms = int(job["now"])
	_gu_sim = sim
	_gu_area = job["area"]
	_gu_selh = job["selh"]
	_gu_sel = job["sel"]
	_gu_lod = job["lod"]
	_gu_shown = sim.tick
	_gu_ready = true
	_gu_va = float(job["va"])
	_gu_va_fill = _gu_va
	_gu_reps.merge(job["reps"], true)
	var d: PackedInt64Array = job["d_hp"]
	for i in range(0, d.size(), 2):
		_last_hp[d[i]] = d[i + 1]
	d = job["d_flash"]
	for i in range(0, d.size(), 2):
		if d[i + 1] > 0:
			_hit_until[d[i]] = d[i + 1]
		else:
			_hit_until.erase(d[i])
	if _gu_va == view_angle:       # (turned since: those facings were for another view)
		d = job["d_face"]
		for i in range(0, d.size(), 2):
			_sface[d[i]] = d[i + 1]
	for h in job["hits"]:
		_spawn_sparks(h[1], 5 if _fx == 2 else 9, Color(1.0, 0.85, 0.5))
	_starving.assign(job["starving"])
	_near = job["near"]
	_near["tick"] = sim.tick
	_near.erase("ents")
	_near.erase("grid")
	_gu_learn(job)                  # (kinds of units and of targets met for the first time: drawn the old way this once)
	var _tp := Time.get_ticks_usec()
	_gu_put(job)
	_perf("gpu:put", _tp)
	_drop_later([job])


func _gu_start(area: Rect2, view: Rect2) -> void:
	_gu_tick = sim.tick
	_gu_va_fill = view_angle
	_gu_sim = sim
	_gu_area = area
	if sim.tick / Sim.TPS != _gu_wkind_at:
		# (once a second, like _u_kind: an upgrade shows within that) the kinds seen are looked up again,
		# in place: a kind whose example unit has died since keeps its entry (dropping it sent every unit
		# of that kind down the old path for a step: the slowest frames). The table is a new one, so a
		# finished job's reference to the old one is never written to.
		_gu_wkind_at = sim.tick / Sim.TPS
		var reps: Dictionary = _gu_reps
		_gu_wkind = _gu_wkind.duplicate()
		for key in reps:
			var e = sim.ents.get(reps[key])
			if e != null:
				_gu_wkind_of(e)
	_gu_job = _gu_job_of(area, view)
	_gu_task = WorkerThreadPool.add_task(_gu_run.bind(_gu_job, _n_draw), false, "gpu_units bands")


## Everything the filling needs to know, in one table (see _gu_work). `snap`: of a step not taken over yet (see _gu_lead).
func _gu_job_of(area: Rect2, view: Rect2, snap = null) -> Dictionary:
	var starving: Array = []
	var friends: Array = []
	for pl in (sim.players if snap == null else snap["players"]):
		starving.append(bool(pl.get("starving", false)))
		friends.append(vision == null or vision.is_friend(pl["slot"]))
	var cols: Array = []                  # bar colour per owner + 1
	cols.append(Color(0.9, 0.3, 0.3))
	for pl in sim.players:
		var o: int = pl["slot"]
		while cols.size() <= o + 1:
			cols.append(Color(0.9, 0.3, 0.3))
		cols[o + 1] = Color(0.3, 0.9, 0.3) if o == my_slot else (Color(0.9, 0.3, 0.3) if sim.is_enemy(my_slot, o) else Color(0.35, 0.65, 0.95))
	var fog := vision != null and not vision.reveal_all
	var c0: Vector2 = world_to_tile(area.position)
	var c1: Vector2 = world_to_tile(area.position + Vector2(area.size.x, 0))
	var c2: Vector2 = world_to_tile(area.end)
	var c3: Vector2 = world_to_tile(area.position + Vector2(0, area.size.y))
	var cellf := float(Sim.CELL)
	var g := {
		"gx0": floori(clampf(minf(minf(c0.x, c1.x), minf(c2.x, c3.x)), 0, sim.N - 1) / cellf) - 1,
		"gx1": floori(clampf(maxf(maxf(c0.x, c1.x), maxf(c2.x, c3.x)), 0, sim.N - 1) / cellf) + 1,
		"gy0": floori(clampf(minf(minf(c0.y, c1.y), minf(c2.y, c3.y)), 0, sim.N - 1) / cellf) - 1,
		"gy1": floori(clampf(maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y)), 0, sim.N - 1) / cellf) + 1,
		"ents": sim.ents, "grid": sim._grid, "prev": prev_pos, "at_begin": _at_begin, "stepping": sim.stepping,
		"tick": sim.tick, "now": Time.get_ticks_msec(), "N": sim.N, "area": area, "view": view,
		"kinds": _gu_wkind, "acts": _gu_acts, "starving": starving, "friends": friends, "cols": cols,
		"my_slot": my_slot, "sel": _gu_sel.duplicate(), "lod": _lod, "anim": _f_anim, "fx2": _fx >= 2, "want_dust": _fx >= 3,
		"fog": fog, "keep_units": vision.keep_units if fog else false,
		"vis": vision.vis if fog else PackedByteArray(), "vis_rect": vision.vis_rect if fog else Rect2i(),
		"seen": vision.seen if fog else PackedByteArray(), "cells": vision.cells if fog else 0,
		"explored": vision.explored if fog else PackedByteArray(),
		"last": _gu_wlast, "hit": _gu_whit, "reps": _gu_reps,
		"vcos": _vcos, "vsin": _vsin, "mid": sim.N * 0.5, "face_mul": _face_mul, "va": view_angle,
		"sface": _sface.duplicate() if view_angle != 0.0 else {}, "sizes": _tgt_sizes(),
	}
	if snap != null:
		g["ents"] = snap["ents"]
		g["grid"] = snap["_grid"]
		g["prev"] = snap["moved"]
		g["at_begin"] = snap["moved"]
		g["stepping"] = false
		g["btab_of"] = _gu_btab_of(snap["_bgrid"], snap["ents"], g["gx0"], g["gx1"], g["gy0"], g["gy1"])
		return g
	g["btab"] = _gu_btab(g["gx0"], g["gx1"], g["gy0"], g["gy1"])
	return g


# The filling in Rust (native/bd_sim/src/draw.rs): the whole loop in one call, the tables of _gu_job_of in and
# packed arrays out. The GDScript below and in _gu_build stays as the fallback (no library, or one of
# another version) and as the reference: tests/suite/draw_native_qa compares the two.
const DRAW_ABI := 2
var _n_draw = null                            # (untyped: the class doesn't exist where the library didn't load)
var _gu_native_runs := 0                      # fills made by it on the main thread (the test looks)


## BD_NATIVE=off, or a list of names without "draw" in it: all GDScript (as the sim's systems, see sim_base.gd).
func _nat_draw_load() -> void:
	_n_draw = null
	var want := Sim.nat_want if Sim.nat_want != "" else OS.get_environment("BD_NATIVE")
	want = want.trim_suffix("!")
	if want == "off" or want == "0" or (want != "" and want != "all" and want != "1" and not "draw" in want.split(",", false)):
		return
	if ClassDB.class_exists(&"BdDraw"):
		var d = ClassDB.instantiate(&"BdDraw")
		if int(d.abi()) == DRAW_ABI:
			_n_draw = d
	if _n_draw == null and "draw" in want.split(",", false):
		printerr("FAIL: BD_NATIVE asks for 'draw' but the native library has no BdDraw (tools/native_build.sh)")


## The worker's job: in Rust, or here.
static func _gu_run(job: Dictionary, nat) -> void:
	if nat == null or nat.gu_fill(job) != true:
		_gu_work(job)


## _gu_build in Rust. False: it can't (nothing was changed).
func _gu_build_native(area: Rect2, view: Rect2) -> bool:
	if _gu_task >= 0:
		return false              # (view_threads was just switched off: its last job still uses the tables)
	if sim.tick / Sim.TPS != _u_kind_at:
		_u_kind_at = sim.tick / Sim.TPS
		_u_kind.clear()
	if _gu_wkind_at != _u_kind_at or _gu_sim != sim:
		# (once a second the kinds are looked up again, as _u_kind)
		_gu_wkind_at = _u_kind_at
		_gu_wkind = {}
		for key in _gu_reps:
			var e = sim.ents.get(_gu_reps[key])
			if e != null and e["k"] == "u":
				_gu_wkind_of(e)
	var _tj := Time.get_ticks_usec()
	var job := _gu_job_of(area, view)
	_perf("gpu:job", _tj)
	job["now_main"] = true
	# (the view's own tables, written to at the end)
	job["last"] = _last_hp
	job["hit"] = _hit_until
	job["sface"] = _sface
	# (a kind of unit or of target met for the first time: looked up, and filled again)
	for i in 3:
		if _n_draw.gu_fill(job) != true:
			return false
		if job.has("bands"):
			break
		_gu_learn(job)
	if not job.has("bands"):
		return false
	_gu_tick = sim.tick
	_gu_ms = int(job["now"])
	_gu_sim = sim
	_gu_area = area
	_gu_native_runs += 1
	for h in job["hits"]:
		_spawn_sparks(h[1], 5 if _fx == 2 else 9, Color(1.0, 0.85, 0.5))
	_starving.assign(job["starving"])
	var _tp := Time.get_ticks_usec()
	_gu_put(job)
	_perf("gpu:put", _tp)
	if _gu_stats and sim.tick % Sim.TPS == 0:
		print("gpu_units: tick %d plain %d special %d (native)" % [sim.tick, int(job["n_plain"]), _gu_special.size()])
	return true


## The worker: fills the band arrays from the job's tables only (see above). Writes its results into job.
static func _gu_work(job: Dictionary) -> void:
	var ents: Dictionary = job["ents"]
	var grid: Dictionary = job["grid"]
	var prev: Dictionary = job["prev"]
	var at_begin: Dictionary = job["at_begin"]
	var stepping: bool = job["stepping"]
	var tick: int = job["tick"]
	var now: int = job["now"]
	var N: int = job["N"]
	var area: Rect2 = job["area"]
	var view: Rect2 = job["view"]
	var kinds: Dictionary = job["kinds"]
	var acts: Dictionary = job["acts"]
	var starving: Array = job["starving"]
	var friends: Array = job["friends"]
	var cols: Array = job["cols"]
	var my_slot: int = job["my_slot"]
	var sel: Dictionary = job["sel"]
	var lod: bool = job["lod"]
	var anim: bool = job["anim"]
	var fx2: bool = job["fx2"]
	var want_dust: bool = job["want_dust"]
	var fog: bool = job["fog"]
	var keep_units: bool = job["keep_units"]
	var vis: PackedByteArray = job["vis"]
	var vis_rect: Rect2i = job["vis_rect"]
	var seen_t: PackedByteArray = job["seen"]
	var cells: int = job["cells"]
	var explored: PackedByteArray = job["explored"]
	var last: Dictionary = job["last"]
	var hitd: Dictionary = job["hit"]
	var reps: Dictionary = job["reps"]
	var carry_order: Array = ["food", "wood", "clay", "metal"]
	var vcos: float = job["vcos"]
	var vsin: float = job["vsin"]
	var turned := vsin != 0.0 or vcos != 1.0
	var mid: float = job["mid"]
	var face_mul: int = job["face_mul"]
	var sface: Dictionary = job["sface"]     # (its own copy: the facings so far)
	var sizes: Dictionary = job["sizes"]
	var faced: Dictionary = {}               # ...and the ones seen now, for the main thread's table
	var vcell: int = 4                       # (vision.gd's CELL)
	var new_last := {}
	var hits: Array = []                     # [id, where its sparks go] of the plain units hit since the last fill
	var missing_k: Dictionary = {}           # "owner:type" -> a unit of it (for the main thread to look up)
	var missing_a: Dictionary = {}           # "k:type[:a]" -> a target of it
	var special: Array = []
	var seen := {}
	var ubuf := PackedFloat32Array()         # (as _gu_build)
	var keys := PackedInt64Array()
	var btab: Dictionary = job["btab"]
	var shadow := PackedFloat32Array()
	var dust := PackedFloat32Array()         # walking dust (fx High), drawn after the shadows
	var bars := PackedFloat32Array()
	var fills := PackedFloat32Array()
	var inst := PackedFloat32Array()
	inst.resize(GU_FLOATS)
	var m := float(Sim.M)
	var mi: int = Sim.M
	var n_plain := 0
	for gy in range(int(job["gy0"]), int(job["gy1"]) + 1):
		for gx in range(int(job["gx0"]), int(job["gx1"]) + 1):
			var ul = grid.get(Vector2i(gx, gy))
			if not ul:
				continue
			for id in ul:
				if seen.has(id):
					continue
				seen[id] = true
				var e = ents.get(id)
				if e == null or e["k"] != "u":
					continue
				var o: int = e["owner"]
				var kkey := "%d:%s" % [o, e["type"]]
				var kind = kinds.get(kkey)
				if kind == null:
					missing_k[kkey] = id
					special.append(id)
					continue
				reps[kkey] = id
				if kind.is_empty() or kind[13].x < 0 or keys.size() * 2 >= GU_K_MAXI:
					special.append(id)
					continue
				# (as _gu_plain)
				var st: String = e["st"]
				var hp: int = e["hp"]
				var mhp: int = int(kind[9])
				if st == "drown" or st == "feast" or st == "cannibal" or st == "craft" or st == "retire" \
						or e.get("cold", false) or e.get("awol", false) or (hp < mhp and sel.has(id)) \
						or int(e.get("bloody_until", 0)) > tick or (o >= 0 and starving[o]) \
						or (st == "idle" and o == my_slot and kind[8] and not e.get("arms", false)):
					special.append(id)
					continue
				var act := ""
				if anim and st != "idle" and st != "move" and tick - e["act_tick"] <= 3:
					if st == "build":
						act = "build"
					elif st == "gather":
						var t = ents.get(e["tgt"])
						if t != null:
							var akey: String = t["k"] + ":" + str(t["type"]) + (":a" if t.get("alive", false) else "")
							var a = acts.get(akey)
							if a == null:
								missing_a[akey] = e["tgt"]
								special.append(id)
								continue
							act = a
					if act == "fish" or (act != "" and not kind[5].has(act)):
						special.append(id)
						continue
				if fog and not (o >= 0 and friends[o]):
					var ttx: int = int(e["x"]) / mi
					var tty: int = int(e["y"]) / mi
					var shown := false
					if ttx >= 0 and tty >= 0 and ttx < N and tty < N:
						if keep_units:
							shown = explored[tty * N + ttx] == 1
						elif vis_rect.has_point(Vector2i(ttx, tty)):
							shown = vis[tty * N + ttx] == 1
						else:
							shown = seen_t[(tty / vcell) * cells + ttx / vcell] == 1
					if not shown:
						continue
				var ex: float = e["x"]
				var ey: float = e["y"]
				if stepping:
					var ab = at_begin.get(id)
					if ab != null:
						ex = ab.x
						ey = ab.y
				var tx := ex / m
				var ty := ey / m
				var px := tx
				var py := ty
				var pp = prev.get(id)
				if pp != null:
					px = pp.x / m
					py = pp.y / m
				var fc: int = e.get("face", 1)
				if turned:
					# (as _gu_build: turned about the map's middle; the facing by its move on screen)
					var dx := tx - mid
					var dy := ty - mid
					tx = mid + dx * vcos - dy * vsin
					ty = mid + dx * vsin + dy * vcos
					dx = px - mid
					dy = py - mid
					px = mid + dx * vcos - dy * vsin
					py = mid + dx * vsin + dy * vcos
					var sdx := ((tx - ty) - (px - py)) * HALF_W
					var tdx := 0.0
					if AT_TARGET.has(st) and e["path"].is_empty():
						tdx = _target_dx(e, ents, sizes, vcos, vsin)
					if absf(tdx) > TARGET_DX:
						fc = 1 if tdx > 0 else -1
						sface[id] = fc
						faced[id] = fc
					elif pp != null and absf(sdx) > 0.05:
						fc = 1 if sdx > 0 else -1
						sface[id] = fc
						faced[id] = fc
					else:
						fc = int(sface.get(id, fc * face_mul))
				var p := Vector2((tx - ty) * HALF_W, (tx + ty) * HALF_H)
				if not area.has_point(p):
					continue
				n_plain += 1
				var fw: int = kind[2]
				var fh: int = kind[3]
				# hit since the last fill: its flash, and (on the main thread) its sparks
				var rem := 0
				if fx2:
					var lh = last.get(id)
					if lh != null and hp < int(lh):
						hitd[id] = now + 140
						if view.has_point(p):
							hits.append([id, p + Vector2(0, -float(fh) * 0.45)])
					var hu = hitd.get(id)
					if hu != null:
						rem = int(hu) - now
						if rem <= 0:
							hitd.erase(id)
							rem = 0
				new_last[id] = hp
				var ddx := (px - py) * HALF_W - p.x
				var ddy := (px + py) * HALF_H - p.y
				var has_path: bool = not e["path"].is_empty()
				var f := 0
				if st == "move":
					f = 1 + int((tick / 2 + id) % 2)
				elif st != "idle":
					var since: int = tick - e["act_tick"]
					if st == "attack":
						if since < 3:
							f = 3
						elif has_path:
							f = 1 + int((tick / 2 + id) % 2)
					elif st == "gather" or st == "build":
						if since < 2:
							f = 4 if (tick / 3 + id) % 2 == 0 else 0
						elif has_path:
							f = 1 + int((tick / 2 + id) % 2)
					elif st == "return":
						if has_path:
							f = 1 + int((tick / 2 + id) % 2)
				var frames: int = kind[1]
				f = mini(f, frames - 1)
				var slot: Vector2i = kind[13]
				var row := 0
				var code := 0
				if act != "":
					row = int(kind[5][act])
					var nf: int = kind[6]
					f = 0
					code = mini(nf, 15) * 16 + ((id * 3) % nf) % 16
				inst[0] = fw
				inst[3] = p.x - fw / 2.0
				inst[5] = fh
				inst[7] = p.y - fh + float(kind[4])
				inst[2] = ddx                 # (how far back it stood, px: the transform's two spare floats, full 32-bit)
				inst[8] = float(f * 2 + (1 if e.has("slave") else 0)) / 255.0
				inst[6] = ddy
				inst[9] = code / 255.0         # (a job row: frames * 16 + phase, a whole number of 255ths)
				inst[10] = clampf(float(rem), 0.0, 255.0) / 255.0
				inst[11] = 1.0                # (kind 8 of 8: a unit's frame; see the shader)
				inst[12] = float(slot.x)      # (whole texels in the atlas: its row's top left, +-frame width (< 0: mirrored), height)
				inst[13] = float(slot.y + row * fh)
				inst[14] = (-1.0 if fc < 0 else 1.0) * fw
				inst[15] = fh
				var band := int(floor(tx + ty))
				# (a building of the same row that stands in front of this unit and may overlap it: the unit
				# goes with the row behind, drawn before that building, as the sorted pass would have it)
				var brow = btab.get(band)
				if brow != null:
					var ukey: float = floor((tx + ty) * 256.0)
					var uacross: float = tx - ty
					for q in range(0, brow.size(), 4):
						if (brow[q] > ukey or (brow[q] == ukey and brow[q + 1] > id)) and absf(brow[q + 2] - uacross) < brow[q + 3]:
							band -= 1
							break
				var at := ubuf.size() / GU_FLOATS
				ubuf.append_array(inst)
				var carried := false
				var cslot: Vector2i = kind[14]
				if code == 0 and e["carry_n"] > 0 and kind[7] != null and not lod and cslot.x >= 0:
					var ci: int = carry_order.find(e["carry_t"])
					if ci >= 0:
						var cs: float = kind[11]
						var sg := -1.0 if fc < 0 else 1.0
						inst[0] = cs
						inst[3] = p.x - cs / 2.0 - 4.0 * sg
						inst[5] = cs
						inst[7] = p.y - fh * 0.78
						inst[2] = ddx
						inst[8] = 0.0
						inst[6] = ddy
						inst[9] = 1.0 if (st == "move" or st == "return") else 0.0     # (bobs as it walks)
						inst[10] = 0.0
						inst[11] = 0.75               # (kind 6: a load from the atlas)
						inst[12] = float(cslot.x) + ci * cs
						inst[13] = float(cslot.y)
						inst[14] = cs * sg
						inst[15] = fh * 0.78
						ubuf.append_array(inst)
						carried = true
				keys.append(_gu_key(band, floor((tx + ty) * 256.0), id, carried, at))
				if hp < mhp:
					var col: Color = cols[o + 1] if o + 1 < cols.size() else Color(0.9, 0.3, 0.3)
					var bx := p.x - 8.0
					var by := p.y - UNIT_H - 4.0
					var bw := maxf(15.0 * clampf(float(hp) / maxf(1.0, float(mhp)), 0.0, 1.0), 0.01)
					inst[0] = 16.0
					inst[3] = bx
					inst[5] = 3.0
					inst[7] = by
					inst[2] = ddx
					inst[8] = 0.0
					inst[6] = ddy
					inst[9] = 0.0
					inst[10] = 0.0
					inst[11] = 0.5                # (kind 4: a flat bar in the colour; custom = alpha, its anchor (the unit's feet) in px, 1)
					inst[12] = 0.7
					inst[13] = 8.0
					inst[14] = UNIT_H + 4.0
					inst[15] = 1.0
					bars.append_array(inst)
					inst[0] = bw
					inst[3] = bx + 0.5
					inst[5] = 2.0
					inst[7] = by + 0.5
					inst[2] = ddx
					inst[8] = col.r
					inst[6] = ddy
					inst[9] = col.g
					inst[10] = col.b
					inst[11] = 0.5
					inst[12] = 1.0
					inst[13] = 7.5
					inst[14] = UNIT_H + 3.5
					inst[15] = 1.0
					fills.append_array(inst)
				inst[0] = 24.0
				inst[3] = p.x - 12.0
				inst[5] = 10.0
				inst[7] = p.y - 5.0
				inst[2] = ddx
				inst[8] = 0.0
				inst[6] = ddy
				inst[9] = 0.0
				inst[10] = 0.0
				inst[11] = 0.875
				inst[12] = 0.0
				inst[13] = 0.5               # (anchor: its middle)
				inst[14] = 1.0
				inst[15] = 0.5
				shadow.append_array(inst)
				if want_dust and e["pi"] < e["path"].size() and (st == "move" or st == "attack" or st == "return" or st == "gather" or st == "build"):
					# walking: two dust puffs behind its feet (kind 3: the shader grows, lifts and fades them by the clock)
					inst[0] = 1.0
					inst[3] = p.x
					inst[5] = 1.0
					inst[7] = p.y
					inst[11] = 0.375
					inst[12] = 0.0
					inst[13] = 0.0
					inst[14] = float(fc)
					inst[15] = 1.0
					dust.append_array(inst)
					inst[12] = 1.0
					dust.append_array(inst)
	bars.append_array(fills)
	job["bands"] = _gu_order(ubuf, keys)         # (sorted and cut here, off the main thread)
	job["shadow"] = shadow
	job["dust"] = dust
	job["bars"] = bars
	job["special"] = special
	job["hits"] = hits
	job["missing_k"] = missing_k
	job["missing_a"] = missing_a
	job["new_last"] = new_last
	job["faced"] = faced
	job["n_plain"] = n_plain


## The kinds and targets a filling met that weren't in the tables yet, looked up.
func _gu_learn(job: Dictionary) -> void:
	if _gu_lead_task >= 0:        # (another core is reading these very tables: new ones)
		_gu_wkind = _gu_wkind.duplicate()
		_gu_acts = _gu_acts.duplicate()
		job["kinds"] = _gu_wkind
		job["acts"] = _gu_acts
	for key in job["missing_k"]:
		var e = sim.ents.get(job["missing_k"][key])
		if e != null:
			_gu_wkind_of(e)
	for key in job["missing_a"]:
		var t = sim.ents.get(job["missing_a"][key])
		if t == null:
			continue
		var a := ""
		if t["k"] == "b":
			a = str(sim.bdef(t).get("gather_action", "farm"))
		else:
			var rd: Dictionary = Mods.data.resources.get(t["type"], {})
			if rd.get("huntable", false):
				a = "hunt" if t.get("alive", false) else "butcher"
			else:
				a = str(rd.get("action", "pick"))
		_gu_acts[key] = a


## A filling's arrays into the meshes.
func _gu_put(job: Dictionary) -> void:
	_gu_special = job["special"]
	_gu_put_bands(job["bands"])
	if _gu_shadow_mm == null:
		_gu_shadow_mm = _gu_new_mm()
	var sh: PackedFloat32Array = job["shadow"]
	_gu_fill(_gu_shadow_mm, sh)
	_gu_shadow_n = sh.size() / GU_FLOATS
	_gu_dust_take(job["dust"])
	if _gu_bar_mm == null:
		_gu_bar_mm = _gu_new_mm()
	var bs: PackedFloat32Array = job["bars"]
	_gu_fill(_gu_bar_mm, bs)
	_gu_bar_n = bs.size() / GU_FLOATS


## Back on the main thread: the worker's arrays into the meshes, its sparks, its gaps in the tables filled.
func _gu_take(job: Dictionary) -> void:
	if not job.has("bands"):
		return
	var old_last := _gu_wlast
	_gu_wlast = job["new_last"]
	if float(job["va"]) == view_angle:       # (turned since: those facings were for another view)
		_sface.merge(job["faced"], true)
	for h in job["hits"]:
		_hit_until[h[0]] = int(job["now"]) + 140
		_last_hp[h[0]] = -1                      # (so the old path, should it draw this unit, doesn't flash it again... nor spark)
		_spawn_sparks(h[1], 5 if _fx == 2 else 9, Color(1.0, 0.85, 0.5))
	_gu_learn(job)
	_gu_put(job)
	_gu_ms = int(job["now"])
	_gu_shown = int(job["tick"])
	_gu_va = float(job["va"])
	_gu_ready = true
	if not (job["missing_k"] as Dictionary).is_empty() or not (job["missing_a"] as Dictionary).is_empty():
		_gu_tick = -1             # (filled again at once, now that the tables know them)
	if _gu_stats and _gu_shown % Sim.TPS == 0:
		print("gpu_units (thread): tick %d plain %d special %d kinds missed %d turned %s" % [_gu_shown, int(job["n_plain"]), _gu_special.size(),
			(job["missing_k"] as Dictionary).size() + (job["missing_a"] as Dictionary).size(), str(_gu_va != view_angle)])
	# the job may hold the last references to a step's tables the game has since replaced (thousands of
	# entries: clearing them away takes ms), so it goes to the game's second core to drop, like those
	_gu_reps = job["reps"]
	_gu_job = {}
	_drop_later([job, old_last])
