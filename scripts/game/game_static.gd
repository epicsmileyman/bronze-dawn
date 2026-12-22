extends "res://scripts/game/game_draw.gd"
## Part 6: drawing buildings, trees and other things that stand still: their pictures from every angle,
## the sheet they are packed into, and the shadows they cast.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.


func _draw_static(e: Dictionary, view: Rect2, shadow_only := false) -> void:
	var n := sim.size_of(e)
	# (the top corner of its footprint, as it would be unturned: from the footprint's middle, so a
	# turned view still stands it in the right place)
	var anchor := iso(e["tx"] + n * 0.5, e["ty"] + n * 0.5) - Vector2(0, n * HALF_H)
	if not view.grow(120).has_point(anchor):
		return
	var tex: Texture2D
	_draw_vflip = -1
	_draw_team = Color.WHITE
	_draw_like = ""
	_draw_over = null
	_draw_over_t = 0.0
	if e["k"] == "b":
		var d: Dictionary = sim.bdef(e)
		var stage := 2
		if not e["done"]:
			var total := sim.stat(e, "build_time", 20) * Sim.TPS * 1000
			stage = 1 if e["prog"] * 2 >= total else 0
		var sprites: Array = d.get("sprites", [])
		if sprites.is_empty():
			return
		var spath: String = sprites[mini(stage, sprites.size() - 1)]
		# a two-tile gate: the front half draws the whole thing, the back half nothing
		if e.has("pair") and d.has("wide_sprites"):
			var mate: Dictionary = sim.ents.get(int(e["pair"]), {})
			# the half nearer the bottom of the screen draws the whole gate (so it sorts in front)
			var front: bool = e.get("gfront", false) if mate.is_empty() else (dsum(e["tx"], e["ty"]) > dsum(mate.tx, mate.ty) or (dsum(e["tx"], e["ty"]) == dsum(mate.tx, mate.ty) and e.get("gfront", false)))
			if not front or shadow_only:
				return
			if not mate.is_empty():
				var ws: Array = d.wide_sprites
				# a picture from every angle about the gate's middle (_c, _c_turn): it turns with the view
				var cpath := civ_art(e["owner"], str(ws[mini(stage, ws.size() - 1)]).replace("%d", "c"))
				if _art_exists(cpath):
					var gax := int(e.get("gaxis", 0))
					var gp := blend_pair(cpath, gax * (VIEW_ANGLES / 4))
					var gt: Texture2D = gp[0][0]
					if gt:
						var gmid := Vector2(e["tx"] + mate.tx + 1, e["ty"] + mate.ty + 1) / 2.0
						var gat := iso(gmid.x, gmid.y) - Vector2(gt.get_width() / 2.0, gt.get_height() - 2 * HALF_H)
						if shadow_only:
							_draw_cast_shadow(gt, gat, 2, cpath)
						else:
							_blend_draw(gt, gp[1][0], gp[2], gat, false, team_mod(e["owner"]))
					return
				# which way the gate runs on screen picks the picture; it sits over the middle of its two tiles
				var axis := int(e.get("gaxis", 0))
				var adir := iso(e["tx"] + 0.5 + (1 if axis == 0 else 0), e["ty"] + 0.5 + (0 if axis == 0 else 1)) - iso(e["tx"] + 0.5, e["ty"] + 0.5)
				var art := 0 if adir.x * adir.y > 0 else 1
				var wt := Mods.team_tex_slot(civ_art(e["owner"], str(ws[mini(stage, ws.size() - 1)]) % art), e["owner"])
				if wt:
					var mid := (iso(e["tx"] + 0.5, e["ty"] + 0.5) + iso(mate.tx + 0.5, mate.ty + 0.5)) / 2.0
					var off := Vector2(-HALF_W / 2.0, HALF_H / 2.0) if art == 0 else Vector2(HALF_W / 2.0, HALF_H / 2.0)
					var nimg := wt.get_width() / (2.0 * HALF_W)
					draw_texture(wt, mid + off - Vector2(wt.get_width() / 2.0, wt.get_height() - nimg * HALF_H))
				return
		if d.has("connect_sprites"):
			var cs: Array = d.connect_sprites
			if _draw_wall_turned(e, str(cs[mini(stage, cs.size() - 1)]), shadow_only):
				return
			spath = str(cs[mini(stage, cs.size() - 1)]) % _wall_mask_of(e)
		# farms: the field's colour shows its soil
		if e.has("soil") and stage >= 1:
			var ss: Array = d.get("soil_sprites" if stage == 2 else "soil_sprites_building", [])
			if ss.size() > 0:
				spath = ss[clampi(int(e["soil"]) * ss.size() / 101, 0, ss.size() - 1)]
		var bpath := civ_art(e["owner"], spath)
		if d.get("bridge", false) and _has_turns(bpath):
			# bridge pieces: drawn running along x, turned a quarter for pieces along y, plus the view
			var bb := blend_pair(bpath, int(e.get("rot", 0)) * (VIEW_ANGLES / 4))
			_draw_team = team_mod(e["owner"])
			_draw_over = bb[1][0]
			_draw_over_t = bb[2]
			tex = bb[0][0]
			_draw_vflip = 1 if bb[0][1] else 0
		if not d.has("connect_sprites") and not e.has("soil") and not d.get("flat", false) and not d.get("bridge", false):
			# each building has a picture from every angle (its _turn.png): the one for the way it faces on screen
			_draw_like = bpath
			var base_a := int(e.get("rot", 0)) * (VIEW_ANGLES / 4)
			var vv: Array
			if shadow_only:
				# shadows from SHADOW_ANGLES angles only: each picture's shadow is baked once, and
				# while turning new ones would be baked every frame
				vv = view_tex(bpath, base_a + _shadow_step() * (VIEW_ANGLES / SHADOW_ANGLES))
			else:
				var bp := blend_pair(bpath, base_a)
				vv = bp[0]
				if bp[0][1] or bp[1][1]:
					vv = view_tex(bpath, base_a + _va)     # (mirrored art: no blending)
				else:
					_draw_over = bp[1][0]
					_draw_over_t = bp[2]
			tex = vv[0]
			_draw_vflip = 1 if vv[1] else 0
			_draw_team = team_mod(e["owner"])
		elif tex == null:
			tex = Mods.team_tex_slot(bpath, e["owner"])
			if d.get("flat", false) and not d.get("bridge", false):
				_draw_like = bpath        # (a field: _draw_field looks for its parts)
	else:
		var rd: Dictionary = Mods.data.resources[e["type"]]
		if rd.has("sheet"):
			# animated resource (animals): grazing frames, last frame = dead
			var st := Mods.tex(rd.sheet)
			if st == null:
				return
			var nf := maxi(1, int(rd.get("sheet_frames", 1)))
			var fw := st.get_width() / nf
			var fi := nf - 1
			if e.get("alive", false):
				fi = _graze_frame(e["id"], nf - 1)
			var h := st.get_height()
			# a wild animal out of its spot (charging, or walking back): drawn where it is, smoothed
			var face := _face(e)
			if e.has("ax"):
				# (smoothed on the map, not on screen: the view may turn meanwhile)
				var want := Vector2(e["ax"], e["ay"]) / float(Sim.M)
				var cur: Vector2 = _beast_px.get(e["id"], Vector2(e["tx"] + 0.5, e["ty"] + 0.5))
				face = _beast_face(e, want - cur)
				cur = cur.lerp(want, 0.25)
				_beast_px[e["id"]] = cur
				anchor = iso(cur.x, cur.y) - Vector2(0, HALF_H)
				fi = 0                                   # head up, charging
				if sim.tick - int(e.get("gored", -99)) < 4:
					anchor += Vector2(4 * face, -2)      # the lunge
				elif int(Time.get_ticks_msec() / 120) % 2 == 0:
					anchor.y -= 1.5                      # galloping
			elif _beast_px.has(e["id"]):
				_beast_px.erase(e["id"])
			if shadow_only:
				draw_texture(_shadow_tex(), anchor + Vector2(-12, 2 * HALF_H - 7))
				return
			var lhp = _last_hp.get(e["id"])
			if lhp != null and int(e["hp"]) < int(lhp) and _fx >= 1:
				_spawn_blood(anchor + Vector2(0, HALF_H), 6)
			_last_hp[e["id"]] = int(e["hp"])
			var dst := Rect2(anchor.x - fw / 2.0, anchor.y - (h - 2 * HALF_H), fw, h)
			if face < 0:
				dst.size.x = -fw          # (mirrored where it is: a negative width doesn't move the left edge)
			var tint := Color.WHITE
			if e.has("ax") and e.get("alive", false):
				tint = Color(1.25, 0.9, 0.85)             # enraged
			draw_texture_rect_region(st, dst, Rect2(fi * fw, 0, fw, h), tint)
			# wounded big game: a small health bar
			var mhp := int(rd.get("hp", 1))
			if e.get("alive", false) and mhp > 1 and int(e["hp"]) < mhp:
				var bw := 22.0
				var by := anchor.y - (h - 2 * HALF_H) + 10
				draw_rect(Rect2(anchor.x - bw / 2, by, bw, 3), Color(0, 0, 0, 0.6))
				draw_rect(Rect2(anchor.x - bw / 2, by, bw * float(e["hp"]) / mhp, 3), Color(0.85, 0.3, 0.2))
			return
		if rd.get("water", false):
			return               # (fish: drawn with the water, under everything: _draw_fish)
		var sp: Array = rd.get("sprites", [])
		if sp.is_empty():
			return
		tex = Mods.tex(sp[e.get("var", 0) % sp.size()])
	if tex:
		var at := sprite_pos(e["tx"], e["ty"], n, tex) if e["k"] == "b" else anchor - Vector2(n * HALF_W, tex.get_height() - n * 2 * HALF_H)
		var flip := _flip_of(e) if _draw_vflip < 0 else _draw_vflip == 1
		if shadow_only:
			# things lying flat on the ground (fields, clay pits: "flat" in the data) cast no shadow:
			# one made them look like they float
			if not (bdef_or_res(e).get("flat", false)):
				_draw_cast_shadow(tex if not flip else _flipped(tex), at, n, _draw_like)
			return
		# a building being hit: puffs of dust and grit
		if e["k"] == "b" and _fx >= 2 and e["owner"] >= 0:
			var lh = _last_hp.get(e["id"])
			if lh != null and e["hp"] < int(lh):
				_spawn_sparks(anchor + Vector2(0, -tex.get_height() * 0.4), 3 if _fx == 2 else 6, Color(0.75, 0.66, 0.52))
			_last_hp[e["id"]] = e["hp"]
		if view_angle != 0.0 and bdef_or_res(e).get("flat", false) and not bdef_or_res(e).get("bridge", false):
			_draw_field(_draw_like, tex, at, iso(e["tx"] + n * 0.5, e["ty"] + n * 0.5), flip, int(e.get("owner", -1)))
		else:
			_blend_draw(tex, _draw_over, _draw_over_t, at, flip, _draw_team)
		if e["k"] == "b" and e["done"] and sim.bdef(e).has("gate_sprites"):
			_draw_bridge_gates(e, at, flip)
		if e["k"] == "b" and int(e.get("claim", -1)) >= 0:
			_draw_claim_flag(e)
		if e["k"] == "b" and e["done"] and e["owner"] >= 0 and sim.bdef(e).has("firewood_per_min") and sim.season_def().get("cold", false) \
				and not sim.players[e["owner"]].get("no_firewood", false):
			if Settings.get_v("chimney_smoke") and _fx >= 1:
				_draw_smoke(e)
		if e["k"] == "b" and e["done"] and _fx >= 1 and sim.tick - int(e.get("ctick", -100)) <= 5:
			_draw_kiln_fire(e, at, tex)
		if e["k"] == "b" and e.get("garrison", []).size() > 0 and "tower" in sim.bdef(e).get("tags", []):
			_draw_garrison(e, tex, at)


## Something lying flat on the ground (a field, a clay pit) on a turned view: the ground part is turned with
## the ground itself, so the rows and the edges stay on their tiles at any angle; what grows or stands on it
## (crops, posts, the flag) comes from its own pictures and stays upright. The two parts are <name>_flat.png
## and <name>_up.png with its sheet of angles (tools/art/gen_farms.py); art without them is turned whole.
## at: where the whole picture goes on an unturned view, c: the middle of its footprint, both on screen.
func _draw_field(path: String, whole: Texture2D, at: Vector2, c: Vector2, flip: bool, owner_slot: int, ghost := Color.TRANSPARENT) -> void:
	var up := path.get_basename() + "_up.png"
	var split := path != "" and _has_turns(up)
	var flat := Mods.tex(path.get_basename() + "_flat.png") if split else whole
	if flat == null:
		return
	var placed := ghost == Color.TRANSPARENT          # (else: the see-through one being placed, in this colour)
	# (mirrored about the middle of its footprint, which is the middle of its picture)
	var mir := Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2(2.0 * c.x, 0)) if flip else Transform2D.IDENTITY
	var pj := Transform2D(Vector2(HALF_W, HALF_H), Vector2(-HALF_W, HALF_H), Vector2.ZERO)
	var m := pj * Transform2D(view_angle, Vector2.ZERO) * pj.affine_inverse()
	draw_set_transform_matrix(Transform2D(m.x, m.y, c - m.basis_xform(c)) * mir)
	draw_texture(flat, at, Color.WHITE if placed else ghost)
	if split:
		# (a mirrored field turned one way is the mirror of the field turned the other way)
		draw_set_transform_matrix(mir)
		var f := (-view_angle if flip else view_angle) / (TAU / VIEW_ANGLES)
		if placed and blend_angles:
			var lo := floori(f)
			_blend_draw(view_tex(up, lo)[0], view_tex(up, lo + 1)[0], f - lo, at, false, team_mod(owner_slot))
		elif placed:
			draw_texture(view_tex(up, roundi(f))[0], at, team_mod(owner_slot))
		else:
			draw_texture(Mods.team_tex(view_art(up, roundi(f))[0], Mods.team_color(owner_slot)), at, ghost)
	draw_set_transform_matrix(Transform2D.IDENTITY)


## view_art's picture itself: [Texture2D, mirror?], kept per picture in an array of VIEW_ANGLES (no string
## building or dictionary lookups per draw: this runs for every building every frame while turning).
## Pictures of a sheet are cut straight from it (no names kept for each angle of each building), and angles
## the art has no picture of its own for share the nearest one's.
var _vtex: Dictionary = {}


func view_tex(path: String, v: int) -> Array:
	var arr = _vtex.get(path)
	if arr == null:
		arr = []
		arr.resize(VIEW_ANGLES)
		_vtex[path] = arr
	v = posmod(v, VIEW_ANGLES)
	var r = arr[v]
	if r == null:
		var n := _angles_of(path)
		var k := _nearest_angle(v, n)
		var own: int = k * VIEW_ANGLES / maxi(1, n)          # (the angle that picture was made for)
		if k > 0 and own != v:
			r = view_tex(path, own)
		elif k > 0 and _art_exists(path.get_basename() + "_turn.png"):
			r = [Mods.sheet_frame(path.get_basename() + "_turn.png", k), false]
		else:
			var va := view_art(path, v)
			r = [Mods.tex(va[0]), va[1]]
		arr[v] = r
	return r


func view_art(path: String, v: int) -> Array:
	v = posmod(v, VIEW_ANGLES)
	if v == 0:
		return [path, false]
	var key := path + "|" + str(v)
	if not _view_cache.has(key):
		var res: Array = [path, false]
		var n := _angles_of(path)
		var k := _nearest_angle(v, n)
		if n > 0:
			if k > 0 and _art_exists(path.get_basename() + "_turn.png"):
				res = [path.get_basename() + "_turn.png#%d" % k, false]      # (a picture of the sheet: Mods.tex)
			elif k > 0:
				res = [path.get_basename() + "_a%d.png" % k, false]
		else:
			var q := posmod(int(round(v * 4.0 / VIEW_ANGLES)), 4)
			var vp := path.get_basename() + "_v%d.png" % q
			if q == 0:
				res = [path, false]
			elif _art_exists(vp):
				res = [vp, false]
			else:
				res = [path, q % 2 == 1]
		_view_cache[key] = res
	return _view_cache[key]


## From how many angles has this picture been drawn (evenly round the turn)? As many as its sheet holds, or
## as there are loose _a1.. files (mods: 128, or any halving or doubling of it); 0: it has neither.
var _angles_n: Dictionary = {}


func _angles_of(path: String) -> int:
	if _angles_n.has(path):
		var known: int = _angles_n[path]
		return known
	var n := 0
	var base := path.get_basename()
	if _art_exists(base + "_turn.png"):
		var lay: Vector2i = Mods.sheet_layout(base + "_turn.png")
		n = lay.x * lay.y
	elif _art_exists(base + "_a1.png"):
		n = VIEW_ANGLES
		while n > 2 and not _art_exists(base + "_a%d.png" % (n - 1)):
			n /= 2
	_angles_n[path] = n
	return n


## Which of n pictures is nearest to angle v of VIEW_ANGLES (halfway: the later one, as in the shader's gs_frame).
func _nearest_angle(v: int, n: int) -> int:
	return posmod((v * n * 2 + VIEW_ANGLES) / (2 * VIEW_ANGLES), n) if n > 0 else 0


## Has this picture its turned versions (a sheet, or loose _a1.. files)?
func _has_turns(p: String) -> bool:
	return _art_exists(p.get_basename() + "_turn.png") or _art_exists(p.get_basename() + "_a1.png")


## A texture's pixels at its drawn size (sheet frames can't use get_image()).
func _img_of(t: Texture2D) -> Image:
	return t.full_image().duplicate() if t is ScaledFrame else t.get_image()


func _art_exists(p: String) -> bool:
	return ResourceLoader.exists(p) if p.begins_with("res://") else FileAccess.file_exists(ProjectSettings.globalize_path(p))


## Fish: a shoal drifting under the surface, now and then breaking it. Drawn into the fish layer
## (scripts/game/fish_layer.gd), right over the water and under everything that stands or lies on the land.
func _draw_fish(e: Dictionary) -> void:
	var rd: Dictionary = Mods.data.resources[e["type"]]
	var sp: Array = rd.get("sprites", [])
	var ft := Mods.tex(sp[int(e.get("var", 0)) % sp.size()]) if sp.size() > 0 else null
	if ft == null:
		return
	var ci: RID = _fish_layer.get_canvas_item()
	var tt: float = Time.get_ticks_msec() / 1000.0 + e["id"] * 1.7
	var off := Vector2(sin(tt * 0.8) * 5.0, cos(tt * 0.6) * 2.0)
	var fa := clampf(float(e["amount"]) / maxf(1.0, float(rd.get("amount", 40))), 0.35, 1.0)
	var mid := iso(e["tx"] + 0.5, e["ty"] + 0.5)
	ft.draw(ci, mid - Vector2(ft.get_width() / 2.0, ft.get_height() - HALF_H) + off, Color(1, 1, 1, fa))
	var ph := fmod(tt * 0.45, 1.0)
	if ph < 0.3:
		var c := mid + off
		var pts := PackedVector2Array()
		for k in 16:
			pts.append(c + Vector2.from_angle(k * TAU / 15.0) * (3.0 + ph * 22.0))
		RenderingServer.canvas_item_add_polyline(ci, pts, PackedColorArray([Color(0.9, 0.96, 1.0, 0.5 * (1.0 - ph / 0.3))]), 1.0)


## Is this building drawn mirrored? Its own turn (placed turned), flipped again on odd quarter turns of
## the view; bridges by which way their span runs on screen.
func _flip_of(e: Dictionary) -> bool:
	if e["k"] != "b":
		return false
	var d: Dictionary = sim.bdef(e)
	if d.get("bridge", false):
		return _span_dir(e)[1]
	if d.has("connect_sprites"):
		return false          # wall pieces: their joins already point the right way
	var own := int(e.get("rot", 0)) == 1
	if d.get("flat", false):
		return own            # (a field turns with the ground, _draw_field: mirrored or not at every angle)
	return own != (_vq % 2 == 1)


## A bridge's span on screen: [the step along the map that points down the screen, mirrored?]
func _span_dir(e: Dictionary) -> Array:
	var step := Vector2i(1, 0) if int(e.get("rot", 0)) == 0 else Vector2i(0, 1)
	var c := Vector2(e["tx"] + 0.5, e["ty"] + 0.5)
	var d := iso(c.x + step.x, c.y + step.y) - iso(c.x, c.y)
	if d.y < 0 or (d.y == 0 and d.x < 0):
		step = -step
		d = -d
	return [step, d.x < 0]


## A gated bridge: a gatehouse over each end of the span (the pieces with no more bridge beyond them),
## doors open or shut.
func _draw_bridge_gates(e: Dictionary, at: Vector2, flip: bool) -> void:
	var gs: Dictionary = sim.bdef(e).gate_sprites
	if _has_turns(str(gs.get("a_open", ""))):
		# pictures from every angle: "a" is the gatehouse at the -x end of a piece running along x (-y
		# for one along y), "b" the +x end; turned like the deck
		var step := Vector2i(1, 0) if int(e.get("rot", 0)) == 0 else Vector2i(0, 1)
		var stt := "closed" if e.get("locked", false) else "open"
		for end in ["a", "b"]:
			var t: Vector2i = Vector2i(e["tx"], e["ty"]) + (step if end == "b" else -step)
			if sim.inb(t.x, t.y):
				var n: Dictionary = sim.ents.get(sim.occ[sim.idx(t.x, t.y)], {})
				if not n.is_empty() and n.k == "b" and n.type == e["type"] and n.owner == e["owner"]:
					continue
			var bp := blend_pair(str(gs.get(end + "_" + stt, "")), int(e.get("rot", 0)) * (VIEW_ANGLES / 4))
			var gt: Texture2D = bp[0][0]
			if gt:
				# (the roof reaches past the tile: its picture is wider than the deck's)
				_blend_draw(gt, bp[1][0], bp[2], sprite_pos(e["tx"], e["ty"], 1, gt), false, team_mod(e["owner"]))
		return
	var step: Vector2i = _span_dir(e)[0]          # (points to the "b" end: the one lower on screen)
	var st := "closed" if e.get("locked", false) else "open"
	for end in ["a", "b"]:
		var t: Vector2i = Vector2i(e["tx"], e["ty"]) + (step if end == "b" else -step)
		var more := false
		if sim.inb(t.x, t.y):
			var n: Dictionary = sim.ents.get(sim.occ[sim.idx(t.x, t.y)], {})
			more = not n.is_empty() and n.k == "b" and n.type == e["type"] and n.owner == e["owner"]
		if more:
			continue
		var gt := Mods.tex(str(gs.get(end + "_" + st, "")))
		if gt:
			_draw_tex(gt, sprite_pos(e["tx"], e["ty"], 1, gt), flip)


## A picture at a spot, mirrored (a building turned the other way) if asked.
## Plain resources (trees, rocks, bushes, mountains: one fixed picture, never moving) are drawn from this:
## id -> [sort key, middle on screen, its part of the sheet, where to draw it]; [] for the others (animals,
## fish, things lying flat), which go through _draw_static. Emptied when the view turns. Ids are never
## reused, and a felled tree leaves the game's buckets at once, so a stale entry is never looked up.
## Their pictures are packed into one sheet (_ratlas), so a stretch of forest is one batch for the
## graphics card instead of a draw call per tree (neighbouring trees rarely share a picture).
var _ratlas_at: Dictionary = {}       # picture path -> Rect2 in the sheet


func _build_ratlas() -> void:
	const W := 1024
	const PAD := 2
	var imgs := []
	for rt in Mods.data.resources:
		var rd: Dictionary = Mods.data.resources[rt]
		if rd.has("sheet") or rd.get("water", false) or rd.get("flat", false):
			continue
		for path in rd.get("sprites", []):
			var t := Mods.tex(path)
			if t == null or _ratlas_at.has(path) or t.get_width() + 2 * PAD > W:
				continue
			var im := t.get_image()
			if im.is_compressed():
				im.decompress()
			im.convert(Image.FORMAT_RGBA8)
			_ratlas_at[path] = Rect2()
			imgs.append([path, im])
	# rows of pictures, tallest first, each with a clear border (nothing bleeds in when smoothed)
	imgs.sort_custom(func(a, b): return a[1].get_height() > b[1].get_height())
	var x := PAD
	var y := PAD
	var row_h := 0
	for it in imgs:
		var im: Image = it[1]
		if x + im.get_width() + PAD > W:
			x = PAD
			y += row_h + PAD
			row_h = 0
		_ratlas_at[it[0]] = Rect2(x, y, im.get_width(), im.get_height())
		x += im.get_width() + PAD
		row_h = maxi(row_h, im.get_height())
	# (a power of two high, as it is wide: a picture's place as a part of the sheet is then exact in the
	# 16-bit floats "gpu_statics" instances carry it in; off by a part of a texel, a tree could sit a pixel
	# out at view angles where the old drawing put it almost on a pixel's edge)
	var sheet := Image.create(W, nearest_po2(maxi(4, y + row_h + PAD)), false, Image.FORMAT_RGBA8)
	for it in imgs:
		var im: Image = it[1]
		sheet.blit_rect(im, Rect2i(0, 0, im.get_width(), im.get_height()), Vector2i(_ratlas_at[it[0]].position))
	_ratlas = ImageTexture.create_from_image(sheet)


func _rc_make(id: int) -> Array:
	if _ratlas == null:
		_build_ratlas()
	var out := []
	var e: Dictionary = sim.ents.get(id, {})
	if not e.is_empty():
		var rd: Dictionary = Mods.data.resources.get(e["type"], {})
		var sp: Array = rd.get("sprites", [])
		if not (rd.has("sheet") or rd.get("water", false) or rd.get("flat", false) or sp.is_empty()):
			var spath: String = sp[e.get("var", 0) % sp.size()]
			var reg: Rect2 = _ratlas_at.get(spath, Rect2())
			if reg.size.x > 0:
				var n := sim.size_of(e)
				var mid := iso(e["tx"] + n * 0.5, e["ty"] + n * 0.5)
				var anchor := mid - Vector2(0, n * HALF_H)
				var key := ((int(floor(dsum(e["tx"] + n * 0.5, e["ty"] + n * 0.5) * 256.0)) + 0x40000000) << 32) | id
				out = [key, mid, reg, Rect2(anchor - Vector2(n * HALF_W, reg.size.y - n * 2 * HALF_H), reg.size), Vector2(e["tx"] + n * 0.5, e["ty"] + n * 0.5)]
	_rc[id] = out
	return out


func _draw_tex(tex: Texture2D, at: Vector2, flip: bool, mod := Color.WHITE) -> void:
	if _gs_bcap != null:
		_gs_bcap.append([tex, at, flip, mod])     # ("gpu_statics": a plain building's picture kept for its row's mesh)
		return
	if not flip:
		draw_texture(tex, at, mod)
		return
	# a mirrored copy of the picture (made once): no transform switch, so the sprites stay batched
	draw_texture(_flipped(tex), at, mod)


## Where to draw a building's picture: centred on its footprint, bottom corner on the footprint's
## bottom corner. A picture can be wider than the footprint (the towers are drawn 1.5x as big as
## their one tile, so they stand astride a wall).
func sprite_pos(tx: float, ty: float, n: int, tex: Texture2D) -> Vector2:
	var nimg := tex.get_width() / (2.0 * HALF_W)
	return iso(tx + n / 2.0, ty + n / 2.0) - Vector2(tex.get_width() / 2.0, tex.get_height() - nimg * HALF_H)


func civ_art(slot: int, path: String) -> String:
	if slot < 0 or slot >= sim.players.size():
		return path
	var civ: String = sim.players[slot].get("civ", "")
	var c: Array = _art_cache.get(slot, [])
	if c.is_empty() or c[0] != civ:
		c = [civ, {}]
		_art_cache[slot] = c
	var m: Dictionary = c[1]
	var out = m.get(path)
	if out == null:
		out = Mods.civ_sprite(path, civ)
		m[path] = out
	return out


# ---------------------------------------------------------------- shadows and effects
func bdef_or_res(e: Dictionary) -> Dictionary:
	return sim.bdef(e) if e["k"] == "b" else sim.D.resources.get(e["type"], {})


func _draw_cast_shadow(tex: Texture2D, at: Vector2, n := 1, like := "") -> void:
	var sh = _cast.get(tex)
	if sh == null:
		if _bakes_left <= 0:
			sh = _cast_like.get(like) if like != "" else null
			if _gs_cap != null:
				_gs_missed += 1               # (not made yet: "gpu_statics" fills its meshes again next frame)
			if sh == null:
				return
		else:
			_bakes_left -= 1
			sh = _bake_shadow(tex, _f_shadows >= 3, n)
			_cast[tex] = sh
			if like != "" and sh is Texture2D:
				_cast_like[like] = sh
	if sh is Texture2D:
		if _gs_cap != null:
			# ("gpu_statics": kept for the shadow meshes instead of drawn)
			var si := PackedFloat32Array([sh.get_width() * 2, 0, _gs_gp.x, at.x - _gs_gs.x, 0, sh.get_height() * 2, _gs_gp.y, at.y - _gs_gs.y, 0, 0, 0, 0.625, 0, 0, 1, 1])
			var sb = _gs_cap.get(sh)
			if sb == null:
				_gs_cap[sh] = si
			else:
				var ps: PackedFloat32Array = sb
				_gs_cap[sh] = PackedFloat32Array()
				ps.append_array(si)
				_gs_cap[sh] = ps
			return
		draw_texture_rect(sh, Rect2(at, Vector2(sh.get_width() * 2, sh.get_height() * 2)), false)


func _bake_shadow(tex: Texture2D, soft: bool, n := 1):
	var img := _img_of(tex)
	if img == null:
		return false
	if img.is_compressed():
		img.decompress()
	img = img.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	var w := maxi(1, img.get_width() / 2)
	var h := maxi(1, img.get_height() / 2)
	img.resize(w, h, Image.INTERPOLATE_NEAREST)
	# Only what stands up above the footprint casts a shadow: the footprint is a diamond (n tiles, its
	# bottom corner at the bottom middle of the picture), and anything painted inside it is ground (the
	# dirt pad, the floor) or hidden by the building anyway. A pixel above the diamond's back edge stands
	# that high over the back edge, and its shadow starts there and falls back and to the right (low
	# sun from the front left): always joined to the building's back, never a band under its front.
	var top_y := float(h - 1) - n * 16.0       # the diamond's top corner (half-size picture)
	var half_w := n * 16.0
	var run_x := 0.85     # shadow length to the right, per pixel of height
	var run_y := 0.38     # and up (away from the viewer)
	var ow := w + int(h * run_x) + 2
	# (made straight in the picture's bytes, and softened by the engine shrinking the picture and
	# growing it back: some thirty times quicker than going pixel by pixel, which showed as a stutter
	# whenever the view turned and every building needed a new shadow)
	var src := img.get_data()
	var out := Image.create(ow, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.06, 0.05, 0.03, 0))
	var dst := out.get_data()
	var dark := int(255.0 * (0.5 if soft else 0.42))
	var half := w / 2.0
	for x in w:
		var ground_y := top_y + minf(absf(float(x) - half), half_w) * 0.5
		var y_end := mini(h, int(ceil(ground_y)))
		var si := x * 4 + 3
		for y in y_end:
			if src[si + y * w * 4] <= 127:
				continue
			var hgt := ground_y - y
			var sx := int(round(x + hgt * run_x))
			var sy := int(round(ground_y - hgt * run_y))
			if sx < 0 or sy < 0 or sx + 1 >= ow or sy + 1 >= h:
				continue
			var di := (sy * ow + sx) * 4 + 3
			dst[di] = dark
			dst[di + 4] = dark
			dst[di + ow * 4] = dark
			dst[di + ow * 4 + 4] = dark
	out = Image.create_from_data(ow, h, false, Image.FORMAT_RGBA8, dst)
	if soft and ow >= 4 and h >= 4:
		out.resize(ow / 2, h / 2, Image.INTERPOLATE_BILINEAR)
		out.resize(ow, h, Image.INTERPOLATE_CUBIC)
	return ImageTexture.create_from_image(out)


# ---- "gpu_statics" (with gpu_units): trees, rocks and bushes (the plain resources of _rc: one fixed
# picture from the _ratlas sheet) drawn from cached MultiMeshes, one per depth row (floor(depth)), and the
# cast shadows of those and of every building, wall and gate from one mesh per shadow picture, drawn under
# everything. The sorted pass in _draw() draws a statics row just before the units' band of the same row,
# so the order against plain units is the old one. Kept per game bucket (8x8 tiles): once a game step each
# bucket's signature is checked (_gs_sig: its resource and building lists, plus the stage / owner / being
# seen of its buildings that can still change) and only changed buckets are filled again; only the rows
# and shadow pictures they touch go back into their meshes. Everything is filled again when the view
# turned, the shadow quality or detail level changed; buckets are added and dropped as the view moves.
# Animals, fish and flat clay pits are kept in _gs_special and found each frame as before; building, wall
# and gate pictures (flags, smoke, fire, garrison) stay on the old per-thing path in the sorted pass.
var _gs_tick := -1
var _gs_sim = null
var _gs_key: Array = []
var _gs_pool: Array = []                      # MultiMeshes to reuse
var _gs_cap = null                            # while filling a bucket: shadow picture -> instances
var _gs_missed := 0                           # shadows not made yet during the fill
var _gs_redo := false
# kept per game bucket (8x8 tiles), so a change refills only the rows and shadow pictures it touches:
var _gs_rowd: Dictionary = {}                 # row -> {bucket -> [instances, top y, bottom y]}
var _gs_rowmm: Dictionary = {}                # row -> [MultiMesh, top y, bottom y]
var _gs_shd: Dictionary = {}                  # shadow picture -> {bucket -> instances}
var _gs_shmm: Dictionary = {}                 # shadow picture -> MultiMesh
var _gs_dirty_rows: Dictionary = {}
var _gs_brow: Dictionary = {}                 # row -> {bucket -> [[order key, texture, instance], ...]} (building pictures)
var _gs_browmm: Dictionary = {}               # row -> [[MultiMesh, texture, top y, bottom y], ...] in drawing order
var _gs_dirty_brows: Dictionary = {}
var _gs_bcap = null                           # while filling a bucket: a plain building's pictures, [texture, at, flip, colour]
var _gs_nplain := 0                           # plain / special buildings in the area (GS_STATS, the shot)
var _gs_nspecial := 0
var _gs_dirty_sh: Dictionary = {}
var _gs_nbuilt := 0                           # buckets filled again (GS_STATS)
var _gs_stats := OS.get_environment("GS_STATS") != ""
const GS_PUT_OFF_S := 0.02                   # making again what a step changed waits this long at most (s)
const GS_BUDGET_US := 1200                    # most time a frame spends filling buckets (the rest wait)
var _gs_count := OS.get_environment("GS_COUNT") != ""
# The view turning: every instance is placed relative to a point on the ground (the middle of its thing's
# footprint, in tiles, in the two spare floats of its transform); the shader puts that point where the
# view angle of the moment has it (gs_o, gs_tx, gs_ty: iso() of a tile), so the meshes stay right at any
# angle. What does depend on the angle (a building's picture and shadow, which row a thing is in) is
# brought up to date bucket by bucket within the frame's budget, the buckets with buildings first: each
# bucket keeps the angle it was filled at.
var _gu_mat: ShaderMaterial                   # (game_units.gd's: declared here, _gs_prepare sets its uniforms)
var _gs_gp := Vector2.ZERO                    # while filling: the ground point (tiles) of the thing being added
var _gs_gs := Vector2.ZERO                    # ...and where it is on screen
var _gs_va := INF                             # the view angle at the last _gs_prepare
var _gs_pending: Dictionary = {}              # buckets to fill (new, or changed in the game)
var _gs_mixed := false                        # some buckets are of another angle (their rows' heights can't be trusted)
# While the view turns nothing is filled again for every angle: trees, rocks, shadows and the buildings with
# a sheet of turned pictures (nearly all: _gs_sheet_item) stay in the meshes as they are, the shader moves
# them and picks the buildings' pictures (gs_pic); their rows are a little stale until the turn ends. Only
# buildings turned some other way (loose pictures or mirrored ones: _gs_turn_cell) get new pictures in
# place, when they would look different (_gs_pic_key). Walls are the shader's too: their post and arms are
# pictures from sheets like the rest (_gs_wall_items), and only which of the parts stands in front changes, at
# every eighth of a turn. So a bucket is filled in full during a turn only when its buildings' shadows are due
# another picture (SHADOW_ANGLES a turn), its walls' parts change places (8 a turn), or it holds buildings whose
# pictures can't be worked out this way (a mod's walls without parts: at most FULL_FILLS times a turn, however
# many picture angles there are). When the turn ends every bucket is filled once.
const FULL_FILLS := 128
var _gs_walls := false                        # while filling a bucket: whether it has walls the shader turns
var _gs_bcells: Dictionary = {}               # the buckets in _gs_cell with buildings
var _gs_cb: Array = []                        # the buckets under the area at the last look (_gs_cells)
var _gs_sheets: Dictionary = {}               # picture path -> [its sheet of turned pictures, one picture's size], [] = none
var _gs_blend := true                         # (blend_angles when gs_pic was set)
var _gs_trec = null                           # while filling a bucket: its buildings whose picture comes straight from a turn sheet
var _gs_noquick := false                      # ...and whether it holds one that needs the full fill as the view turns (FULL_FILLS)
var _gs_nquick := 0                           # buckets whose building pictures were turned in place (GS_STATS)


## Which pictures the buildings show at this angle: the turn sheet's step, and how far the blend to the
## next one is (16 steps of it; none in the quarter of a step either side of a picture).
func _gs_pic_key() -> int:
	if not blend_angles:
		return _va * 16
	var f := view_angle / (TAU / VIEW_ANGLES)
	var lo := floori(f)
	var q := floori((f - lo) * 16.0)
	if q < 4:
		return lo * 16
	if q >= 12:
		return (lo + 1) * 16
	return lo * 16 + q


## A turn-sheet building's pictures at the view angle of the moment, as _draw_static draws them (the
## nearer angle's picture, the other faded over it): [[texture, mirrored, alpha], ...], or null.
func _gs_turn_pics(bpath: String, base_a: int):
	var bp := blend_pair(bpath, base_a)
	if bp[0][1] or bp[1][1]:
		var vv := view_tex(bpath, base_a + _va)
		return [[vv[0], vv[1], 1.0]] if vv[0] != null else null
	var tex: Texture2D = bp[0][0]
	var over: Texture2D = bp[1][0]
	var t: float = bp[2]
	if tex == null:
		return null
	if over == null or t <= 0.01 or t >= 0.99 or over == tex:
		return [[over if (over != null and t >= 0.99) else tex, false, 1.0]]
	t = clampf((t - 0.25) / 0.5, 0.0, 1.0)
	if t <= 0.0 or t >= 1.0:
		return [[over if t >= 1.0 else tex, false, 1.0]]
	if t < 0.5:
		return [[tex, false, 1.0], [over, false, t]]
	return [[over, false, 1.0], [tex, false, 1.0 - t]]


## Those pictures as a row's items (see _gs_add_building), or null if one can't go into a mesh.
## rec: [id, picture path, own turn, team colour, row, order in the row, ground point, footprint].
## Whether a picture's place in its sheet, in texels, is carried exactly by an instance's custom data
## (16-bit floats: whole numbers below 2048; see _gu_shader_code).
func _gs_texels_ok(reg: Rect2) -> bool:
	for v in [reg.position.x + 1.0, reg.position.y + 1.0, reg.size.x, reg.size.y]:
		if v != floorf(v) or v >= 2048.0 or v < 1.0:
			return false
	return true


func _gs_turn_items(rec: Array):
	var pics = _gs_turn_pics(rec[1], rec[2])
	if pics == null:
		return null
	var gp: Vector2 = rec[6]
	var gs := iso(gp.x, gp.y)
	# (both pictures stand where _draw_static puts the lower angle's: sprite_pos of blend_pair's first)
	var lower: Texture2D = blend_pair(rec[1], rec[2])[0][0] if pics.size() > 1 or not pics[0][1] else pics[0][0]
	if lower == null:
		return null
	var nimg := lower.get_width() / (2.0 * HALF_W)
	var off := -Vector2(lower.get_width() / 2.0, lower.get_height() - nimg * HALF_H)
	var mod: Color = rec[3]
	var items := []
	for i in pics.size():
		var t: Texture2D = pics[i][0]
		var sheet: Texture2D
		var reg: Rect2
		var size: Vector2
		if t is ScaledFrame:
			sheet = t.sheet
			reg = t.region
			size = reg.size * 2.0
		elif t is ImageTexture or t is CompressedTexture2D:
			sheet = t
			reg = Rect2(Vector2.ZERO, t.get_size())
			size = reg.size
		else:
			return null
		if sheet == null:
			return null
		var team := mod.r > 1.5
		var at := gs + off
		var inst := PackedFloat32Array([size.x, 0, gp.x, off.x, 0, size.y, gp.y, off.y,
			mod.r - 2.0 if team else mod.r, mod.g - 2.0 if team else mod.g, mod.b - 2.0 if team else mod.b, mod.a * float(pics[i][2]),
			(reg.position.x + 1.0) * (-1.0 if team else 1.0), -(reg.position.y + 1.0),
			(-1.0 if pics[i][1] else 1.0) * reg.size.x, reg.size.y])
		if not _gs_texels_ok(reg):
			return null
		items.append([(int(rec[5]) << 40) | (int(rec[0]) << 4) | i, sheet, inst, at.y, at.y + size.y, at.x, at.x + size.x])
	return items


## Which pictures buildings with a turn sheet show at this angle, for the shader (as _blend_draw picks them):
## the one drawn in full, the one mixed over it (counted from the building's own turn), how much of it.
func _gs_pic_now() -> Vector3:
	if not blend_angles:
		return Vector3(_va, _va, 0.0)
	var f := view_angle / (TAU / VIEW_ANGLES)
	var lo := floori(f)
	var t := clampf((f - lo - 0.25) / 0.5, 0.0, 1.0)
	if t < 0.5:
		return Vector3(lo, lo + 1, t)
	return Vector3(lo + 1, lo, 1.0 - t)


## Which of the SHADOW_ANGLES shadows the buildings cast at this angle (counted from their own turn's).
func _shadow_step() -> int:
	var each := VIEW_ANGLES / SHADOW_ANGLES
	return (_va + each / 2) / each % SHADOW_ANGLES


## Which eighth of a turn the view is in: within one, a wall's parts and the pieces beside each other keep
## their order (_draw_wall_turned sorts by depth, and two of the 4 directions pass each other only at eighths).
func _wall_step() -> int:
	return floori(view_angle / (TAU / 8.0)) % 8


## The step the buckets that need the full fill as the view turns were filled at.
func _full_step() -> int:
	var each := maxi(1, VIEW_ANGLES / FULL_FILLS)
	return (_va + each - 1) / each % FULL_FILLS


## A picture's sheet for the shader to pick from: [the sheet, one picture's size in it], [] if it can't.
func _gs_sheet_of(path: String) -> Array:
	var known = _gs_sheets.get(path)
	if known != null:
		return known
	var sh: Array = []
	var sp := path.get_basename() + "_turn.png"
	var base: Texture2D = Mods.tex(path) if _art_exists(path) and _art_exists(sp) else null
	if base != null:
		# (the sheet's first picture is the unturned one: the same picture as the file of its own)
		var one: ScaledFrame = Mods.sheet_frame(sp, 0)
		if one != null and one.sheet != null and one.get_size() == base.get_size() \
				and one.region.size.x < 2048 and one.region.size.y < 2048:
			sh = [one.sheet, one.region.size]
	_gs_sheets[path] = sh
	return sh


## A wall piece as one instance for each of its parts (post and arms, in _draw_wall_turned's order), its pictures
## picked by the shader: false if its art has no parts or no sheets.
func _gs_wall_items(e: Dictionary, row: int, sub: int, brows: Dictionary) -> bool:
	var d: Dictionary = sim.bdef(e)
	if not d.has("connect_sprites"):
		return false
	var cs: Array = d.connect_sprites
	var parts := _wall_parts(e, str(cs[mini(2, cs.size() - 1)]))
	if parts.is_empty():
		return false
	var mod := team_mod(e["owner"])
	var items := []
	for i in parts.size():
		var sh := _gs_sheet_of(str(parts[i][1]))
		if sh.is_empty():
			return false
		# (-8192, not -4096: the nearest picture alone, nothing mixed over it, as _draw_wall_turned)
		items.append(_gs_pick_item(e, sub, i, sh, int(parts[i][2]), mod, -8192.0))
	if brows.has(row):
		brows[row].append_array(items)
	else:
		brows[row] = items
	_gs_walls = true
	return true


## An instance whose picture the shader picks from a sheet, as a row's item (see _gs_add_building).
func _gs_pick_item(e: Dictionary, sub: int, part: int, sh: Array, turn: int, mod: Color, mark: float) -> Array:
	var px: Vector2 = sh[1]
	var size := px * 2.0
	var off := -Vector2(size.x / 2.0, size.y - size.x / (2.0 * HALF_W) * HALF_H)      # (as sprite_pos)
	var at := _gs_gs + off
	return [(sub << 40) | (int(e["id"]) << 4) | part, sh[0], PackedFloat32Array([size.x, 0, _gs_gp.x, off.x, 0, size.y, _gs_gp.y, off.y,
		mod.r - 2.0, mod.g - 2.0, mod.b - 2.0, 1.0,
		posmod(turn, VIEW_ANGLES) + 1.0, mark, px.x, px.y]), at.y, at.y + size.y, at.x, at.x + size.x]


## A plain building with a sheet of turned pictures as one instance that needs no filling again when the view
## turns: its row's item (see _gs_add_building), or [] if it is drawn some other way.
func _gs_sheet_item(e: Dictionary, sub: int) -> Array:
	var d: Dictionary = sim.bdef(e)
	var sprites: Array = d.get("sprites", [])
	if d.has("connect_sprites") or e.has("soil") or d.get("flat", false) or d.get("bridge", false) or sprites.is_empty():
		return []
	var path := civ_art(e["owner"], str(sprites[mini(2, sprites.size() - 1)]))
	var sh := _gs_sheet_of(path)
	if sh.is_empty():
		return []
	return _gs_pick_item(e, sub, 0, sh, int(e.get("rot", 0)) * (VIEW_ANGLES / 4), team_mod(e["owner"]), -4096.0)


## The view turned a little: a bucket's building pictures made again in place (nothing else of it is
## touched). False: it needs the full fill (see above).
func _gs_turn_cell(ck: Vector2i) -> bool:
	var old: Array = _gs_cell[ck]
	if old[11] == null or old[10] != _shadow_step():
		return false
	# (the ones with a turn sheet are kept as they are: the shader picks their pictures)
	var by_row := {}
	for row in old[5]:
		by_row[row] = _gs_brow[row][ck].filter(func(it): return it[2][13] < -3000.0) if _gs_brow.has(row) and _gs_brow[row].has(ck) else []
	for rec in old[11]:
		var items = _gs_turn_items(rec)
		if items == null:
			return false
		var g = by_row.get(rec[4])
		if g == null:
			by_row[rec[4]] = items
		else:
			g.append_array(items)
	for row in old[5]:
		var d = _gs_brow.get(row)
		if d == null:
			d = {}
			_gs_brow[row] = d
		d[ck] = by_row.get(row, [])
		_gs_dirty_brows[row] = true
	old[9] = _gs_pic_key()
	return true


## Called once a frame from _draw() (with gpu_units on and the view still): brings the bands up to date.
func _gs_prepare(big: Rect2) -> bool:
	var key := [_f_shadows >= 2 and not _lod, _cast_soft, sim.N, _fx, Settings.get_v("chimney_smoke"),
		sim.season_def().get("cold", false)]
	if key != _gs_key:
		_gs_reset()
		_gs_key = key
	var turned := view_angle != _gs_va
	if turned or _gs_blend != blend_angles:
		_gs_blend = blend_angles
		_gu_mat.set_shader_parameter("gs_pic", _gs_pic_now())
	if turned:
		_gs_va = view_angle
		# (iso() of a tile, about the map's middle: worked out here in full precision, not from two of
		# iso()'s rounded results, whose difference times a tile number was off by parts of a pixel)
		var mid := sim.N * 0.5
		_gu_mat.set_shader_parameter("gs_o", Vector3(mid, mid, 2.0 * mid * HALF_H))
		_gu_mat.set_shader_parameter("gs_tx", Vector2((_vcos - _vsin) * HALF_W, (_vcos + _vsin) * HALF_H))
		_gu_mat.set_shader_parameter("gs_ty", Vector2(-(_vsin + _vcos) * HALF_W, (_vcos - _vsin) * HALF_H))
	var left := not _gs_area.encloses(big)
	if left:
		var vp := get_viewport_rect().size / cam.zoom
		_gs_area = big.grow(maxf(300.0, vp.x * 0.25))
	var step: bool = sim.tick != _gs_tick or _gs_sim != sim
	_gs_owe_moved = _gs_owe_moved or turned
	_gs_first = true
	if just_landed() and not left and _gs_sim == sim and not _gs_cell.is_empty():
		return true               # (a step was taken over this frame: what it changed among the still things, next frame,
		                          # which is kept free for it: see may_run)
	if step:
		_heavy_ran("statics")
	if left or step or _gs_owe_moved or _gs_redo:
		_gs_tick = sim.tick
		_gs_sim = sim
		var moved := left or _gs_owe_moved
		_gs_owe_moved = false
		_gs_update(moved, left or step)
	return true


var _gs_put_off := 0              # frames running the making of what a step changed has waited
var _gs_owe_moved := false        # the view turned since the last _gs_update


func _gs_reset() -> void:
	_gs_first = false
	for row in _gs_rowmm:
		_gs_pool.append(_gs_rowmm[row][0])
	for sh in _gs_shmm:
		_gs_pool.append(_gs_shmm[sh])
	_gs_cell.clear()
	_gs_bcells.clear()
	_gs_rowd.clear()
	_gs_rowmm.clear()
	_gs_shd.clear()
	_gs_shmm.clear()
	for row in _gs_browmm:
		for m in _gs_browmm[row]:
			_gs_pool.append(m[0])
	_gs_brow.clear()
	_gs_browmm.clear()
	_gs_bands.clear()
	_gs_shadows.clear()
	_gs_special.clear()
	_gs_pending.clear()
	_gs_va = INF
	_gs_area = Rect2()
	_gs_cb = []


## The game's resource buckets under an area: [gx0, gx1, gy0, gy1].
func _gs_cells(area: Rect2) -> Array:
	var c0: Vector2 = world_to_tile(area.position)
	var c1: Vector2 = world_to_tile(area.position + Vector2(area.size.x, 0))
	var c2: Vector2 = world_to_tile(area.end)
	var c3: Vector2 = world_to_tile(area.position + Vector2(0, area.size.y))
	var cellf := float(Sim.CELL)
	return [floori(clampf(minf(minf(c0.x, c1.x), minf(c2.x, c3.x)) - 2, 0, sim.N - 1) / cellf) - 1,
		floori(clampf(maxf(maxf(c0.x, c1.x), maxf(c2.x, c3.x)) + 2, 0, sim.N - 1) / cellf) + 1,
		floori(clampf(minf(minf(c0.y, c1.y), minf(c2.y, c3.y)) - 2, 0, sim.N - 1) / cellf) - 1,
		floori(clampf(maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y)) + 2, 0, sim.N - 1) / cellf) + 1]


## The buckets under the area brought up to date. moved: the area or the view angle changed (buckets that
## left are dropped, new ones noted); check (once a game step): each bucket's signature (a resource appeared
## or left; a building's picture stage, turn, owner or being seen changed) against the one it was filled
## with. New and changed buckets are filled first, then the ones filled at another view angle (those with
## buildings first, the longest waiting first), as far as the frame's budget goes; only the rows and
## shadow pictures they touch go back into their meshes.
func _gs_update(moved: bool, check: bool) -> void:
	var _tc := Time.get_ticks_usec()
	_gs_redo = false
	var changed := false
	var fog := vision != null and not vision.reveal_all
	var rgs: Array = sim._rgrid.values()
	var bgrid: Dictionary = sim._bgrid
	var ents: Dictionary = sim.ents
	var cb := _gs_cells(_gs_area) if moved or _gs_cb.is_empty() else _gs_cb
	if cb != _gs_cb or check:
		if cb != _gs_cb:
			_gs_cb = cb
			# buckets that left the area: their part taken out
			for ck in _gs_cell.keys():
				if ck.x < cb[0] or ck.x > cb[1] or ck.y < cb[2] or ck.y > cb[3]:
					_gs_drop(ck)
					changed = true
			for ck in _gs_pending.keys():
				if ck.x < cb[0] or ck.x > cb[1] or ck.y < cb[2] or ck.y > cb[3]:
					_gs_pending.erase(ck)
		for gy in range(cb[2], cb[3] + 1):
			for gx in range(cb[0], cb[1] + 1):
				var ck := Vector2i(gx, gy)
				var old = _gs_cell.get(ck)
				if old == null:
					_gs_pending[ck] = true
				elif check and old[0] != _gs_sig(ck, old[4], rgs, bgrid, ents, fog):
					_gs_pending[ck] = true
	var todo: Array = _gs_pending.keys()
	# (of another angle: _gs_cell keeps the order they were filled in, so the longest waiting come first)
	var later: Array = []
	var va := view_angle
	var turning := is_turning()
	var pk := _gs_pic_key()
	var stale := false            # (while turning: buckets left at an earlier angle until the turn ends)
	if turning:
		# (trees and rocks alone: the shader moves them, so only the buckets with buildings are looked at)
		stale = true
		var sk := _shadow_step()
		var wk := _wall_step()
		var fk := _full_step()
		for ck in _gs_bcells:
			var old: Array = _gs_cell[ck]
			if old[6] == va or _gs_pending.has(ck):
				continue
			if old[11] == null:
				if old[12] != fk:
					todo.append(ck)       # (a mod's walls without parts: filled in full)
			elif old[10] != sk:
				todo.append(ck)           # (its shadows are due another picture)
			elif old[13] >= 0 and old[13] != wk:
				todo.append(ck)           # (its walls' parts are due to change places)
			elif not old[11].is_empty() and old[9] != pk:
				if _gs_turn_cell(ck):
					changed = true
					_gs_nquick += 1
				else:
					todo.append(ck)
	else:
		for ck in _gs_cell:
			var old: Array = _gs_cell[ck]
			if old[6] != va and not _gs_pending.has(ck):
				if old[8]:
					old[6] = va               # (nothing of its own in the meshes)
				elif old[7]:
					todo.append(ck)
				else:
					later.append(ck)
	todo.append_array(later)
	_perf("gs:check", _tc)
	# (looking what a step changed and making it again are a millisecond or two each: where frames are short, the
	# making waits for the next frame that has nothing else to do. Not while the view moves: then every frame counts)
	if not moved and not turning and not warming and not changed and not todo.is_empty() and _frame_base < 0.03 \
			and _gs_put_off < 4 and (_gs_put_off + 1) * _frame_base < GS_PUT_OFF_S and (check or not may_run("still things")):
		_gs_put_off += 1          # (a few SHORT frames at most, however fast the steps come: four of 25 ms, and a new
		                          # house or a felled tree showed 0.15 s late at 40 frames a second)
		_gs_redo = true
		return
	_gs_put_off = 0
	if stale:
		_gs_redo = true               # (looked at again every frame: filled in full once the turn is over)
	if todo.is_empty():
		if changed:
			var _tq := Time.get_ticks_usec()
			_gs_commit()
			_perf("gs:build", _tq)
		_gs_mixed = stale
		return
	var _tb := Time.get_ticks_usec()
	# (a time budget a frame: after a full reset (zoom, shadow option), a camera jump or a turn of the view
	# the buckets are filled over a few frames; until its turn a new bucket's things take the old path:
	# see _draw())
	var n := 0
	for ck in todo:
		if n > 0 and Time.get_ticks_usec() - _tb > (GS_BUDGET_US if not warming else 30000):
			_gs_redo = true
			break
		_gs_pending.erase(ck)
		_gs_fill_cell(ck, fog, rgs, bgrid, ents)
		n += 1
	_gs_mixed = n < todo.size() or stale
	_gs_nbuilt += n
	_gs_commit()
	if _gs_stats and sim.tick % Sim.TPS == 0:
		print("gpu_statics: tick %d buckets %d refilled %d (pictures turned in place %d) rows %d buildings plain %d special %d" % [sim.tick, _gs_cell.size(), _gs_nbuilt, _gs_nquick, _gs_rowmm.size(), _gs_nplain, _gs_nspecial])
		_gs_nbuilt = 0
		_gs_nquick = 0
	_perf("gs:build", _tb)


## A bucket's things taken out of the rows and shadow pictures they were in.
func _gs_drop(ck: Vector2i) -> void:
	var old = _gs_cell.get(ck)
	if old == null:
		return
	for row in old[1]:
		var d = _gs_rowd.get(row)
		if d != null:
			d.erase(ck)
		_gs_dirty_rows[row] = true
	for row in old[5]:
		var d = _gs_brow.get(row)
		if d != null:
			d.erase(ck)
		_gs_dirty_brows[row] = true
	for sh in old[2]:
		var d = _gs_shd.get(sh)
		if d != null:
			d.erase(ck)
		_gs_dirty_sh[sh] = true
	_gs_cell.erase(ck)
	_gs_bcells.erase(ck)


## A bucket's signature: its resource lists (how many, first and last id), its building list likewise, and
## for the buildings whose picture or visibility can still change (under construction; not ours, with
## fog) their stage, turn, owner and being seen. (A finished building of ours changes only by leaving.)
func _gs_sig(ck: Vector2i, watch: Array, rgs: Array, bgrid: Dictionary, ents: Dictionary, fog: bool) -> int:
	var sig := 0
	for rg in rgs:
		var rl = rg.get(ck)
		if rl:
			sig = (sig * 1000003 + rl.size() * 7919 + int(rl[0]) * 31 + int(rl[rl.size() - 1])) & 0xfffffffffffff
	var bl = bgrid.get(ck)
	if bl:
		sig = (sig * 1000003 + bl.size() * 7919 + int(bl[0]) * 31 + int(bl[bl.size() - 1]) + 5) & 0xfffffffffffff
	for bid in watch:
		var e = ents.get(bid)
		if e == null:
			continue
		var h: int = int(e.get("rot", 0)) * 2 + (1 if e["done"] else 0)
		if not e["done"]:
			h += 4 if e["prog"] * 2 >= sim.stat(e, "build_time", 20) * Sim.TPS * 1000 else 0
		else:
			# (what makes a finished building plain or special: see _gs_plain)
			h += int(e["hp"]) * 8 + int(e.get("claim", -1)) * 104729 + e.get("garrison", []).size() * 7 \
				+ (16411 if sim.tick - int(e.get("ctick", -100)) <= 5 else 0) + int(e.get("soil", 0)) * 263
		if fog and not vision.can_see(e):
			h += 977
		# (the owner mixed in on its own, not added to the rest: a change of owner can't be cancelled out by
		# a change of hp or garrison in the same step)
		sig = ((sig * 1000003 + h) * 31 + int(e["owner"]) + 2) & 0xfffffffffffff
	return sig


func _gs_fill_cell(ck: Vector2i, fog: bool, rgs: Array, bgrid: Dictionary, ents: Dictionary) -> void:
	if _ratlas == null:
		_build_ratlas()
	_gs_drop(ck)
	var asz := Vector2(_ratlas.get_size())
	var want_sh: bool = _f_shadows >= 2 and not _lod
	var everywhere := Rect2(-1e9, -1e9, 2e9, 2e9)
	var rows := {}                # row -> [instances, top y, bottom y]
	var special: Array = []
	_gs_cap = {}
	_gs_missed = 0
	var inst := PackedFloat32Array()
	inst.resize(16)
	inst[11] = 0.625              # (colour a = 5/8: a thing standing still, see the shader in game_units.gd)
	for rg in sim._rgrid.values():
		var rl = rg.get(ck)
		if not rl:
			continue
		for rid in rl:
			var rc = _rc.get(rid)
			if rc == null:
				rc = _rc_make(rid)
			if rc.is_empty():
				special.append(rid)           # (animals, fish, clay pits: the old path, every frame)
				continue
			var row := floori(float((int(rc[0]) >> 32) - 0x40000000) / 256.0)
			var dst: Rect2 = rc[3]
			var reg: Rect2 = rc[2]
			var gs: Vector2 = rc[1]
			var gp: Vector2 = rc[4]
			inst[0] = dst.size.x
			inst[2] = gp.x
			inst[3] = dst.position.x - gs.x
			inst[5] = dst.size.y
			inst[6] = gp.y
			inst[7] = dst.position.y - gs.y
			inst[12] = reg.position.x / asz.x
			inst[13] = reg.position.y / asz.y
			inst[14] = reg.size.x / asz.x
			inst[15] = reg.size.y / asz.y
			var g = rows.get(row)
			if g == null:
				rows[row] = [inst.duplicate(), dst.position.y, dst.end.y]
			else:
				var pb: PackedFloat32Array = g[0]
				g[0] = PackedFloat32Array()
				pb.append_array(inst)
				g[0] = pb
				g[1] = minf(g[1], dst.position.y)
				g[2] = maxf(g[2], dst.end.y)
			if want_sh:
				_gs_gp = gp
				_gs_gs = gs
				_draw_static(sim.ents[rid], everywhere, true)      # (its cast shadow: into _gs_cap)
	# buildings: their shadows, and the pictures of the plain ones (the others take the old path in the
	# sorted pass); ones in the fog are left out (as the per-frame pass does)
	var brows := {}               # row -> [[order key, texture, instance], ...]
	var bl = sim._bgrid.get(ck)
	_gs_trec = []
	_gs_noquick = false
	_gs_walls = false
	if bl:
		for bid in bl:
			var e = sim.ents.get(bid)
			if e == null or (fog and not vision.can_see(e)):
				continue
			if view_angle == 0.0 and sim.bdef(e).get("flat", false):
				_gs_noquick = true        # (cached on an unturned view only: see _gs_plain; on a turned one it is special)
			var bn := sim.size_of(e)
			_gs_gp = Vector2(e["tx"] + bn * 0.5, e["ty"] + bn * 0.5)
			_gs_gs = iso(_gs_gp.x, _gs_gp.y)
			if want_sh:
				_draw_static(e, everywhere, true)
			if not _gs_plain(e) or not _gs_add_building(e, brows):
				special.append(bid)
	var cap: Dictionary = _gs_cap
	_gs_cap = null
	for row in brows:
		var d = _gs_brow.get(row)
		if d == null:
			d = {}
			_gs_brow[row] = d
		d[ck] = brows[row]
		_gs_dirty_brows[row] = true
	for row in rows:
		var d = _gs_rowd.get(row)
		if d == null:
			d = {}
			_gs_rowd[row] = d
		d[ck] = rows[row]
		_gs_dirty_rows[row] = true
	for sh in cap:
		var d = _gs_shd.get(sh)
		if d == null:
			d = {}
			_gs_shd[sh] = d
		d[ck] = cap[sh]
		_gs_dirty_sh[sh] = true
	var watch: Array = []
	var bl2 = bgrid.get(ck)
	if bl2:
		for bid in bl2:
			var e = ents.get(bid)
			if e != null:
				watch.append(bid)     # (all of them: a finished one's hp, flag, garrison, fire too)
	var sig := _gs_sig(ck, watch, rgs, bgrid, ents, fog)
	if _gs_missed > 0:
		sig = -1                      # (a shadow not made yet: this bucket again next frame)
		_gs_redo = true
		_gs_pending[ck] = true
	_gs_cell[ck] = [sig, rows.keys(), cap.keys(), special, watch, brows.keys(), view_angle, not watch.is_empty(),
		rows.is_empty() and cap.is_empty() and brows.is_empty() and watch.is_empty(),
		_gs_pic_key(), _shadow_step(), null if _gs_noquick else _gs_trec, _full_step(), _wall_step() if _gs_walls else -1]
	if not watch.is_empty():
		_gs_bcells[ck] = true
	_gs_trec = null


## The changed rows and shadow pictures back into their meshes; the band list and special list made again.
func _gs_commit() -> void:
	var _tcm := Time.get_ticks_usec()
	for row in _gs_dirty_rows:
		var d = _gs_rowd.get(row)
		var cur = _gs_rowmm.get(row)
		if d == null or d.is_empty():
			_gs_rowd.erase(row)
			if cur != null:
				_gu_fill(cur[0], PackedFloat32Array())
				_gs_pool.append(cur[0])
				_gs_rowmm.erase(row)
			continue
		var buf := PackedFloat32Array()
		var top := INF
		var bot := -INF
		for ck in d:
			var p: Array = d[ck]
			buf.append_array(p[0])
			top = minf(top, p[1])
			bot = maxf(bot, p[2])
		if cur == null:
			cur = [_gs_pool.pop_back() if not _gs_pool.is_empty() else _gu_new_mm(), top, bot]
			_gs_rowmm[row] = cur
		cur[1] = top
		cur[2] = bot
		_gu_fill(cur[0], buf)
	for sh in _gs_dirty_sh:
		var d = _gs_shd.get(sh)
		var mm = _gs_shmm.get(sh)
		if d == null or d.is_empty():
			_gs_shd.erase(sh)
			if mm != null:
				_gu_fill(mm, PackedFloat32Array())
				_gs_pool.append(mm)
				_gs_shmm.erase(sh)
			continue
		var buf := PackedFloat32Array()
		for ck in d:
			buf.append_array(d[ck])
		if mm == null:
			mm = _gs_pool.pop_back() if not _gs_pool.is_empty() else _gu_new_mm()
			_gs_shmm[sh] = mm
		_gu_fill(mm, buf)
	for row in _gs_dirty_brows:
		_gs_commit_brow(row)
	_gs_dirty_rows.clear()
	_gs_dirty_sh.clear()
	_gs_dirty_brows.clear()
	var order := _gs_rowmm.keys()
	for row in _gs_browmm:
		if not _gs_rowmm.has(row):
			order.append(row)
	order.sort()
	_gs_bands.clear()
	for row in order:
		var r = _gs_rowmm.get(row)
		if r != null:
			_gs_bands.append([int(row) * 256, r[1], r[2], r[0], _ratlas])
		for m in _gs_browmm.get(row, []):
			_gs_bands.append([int(row) * 256, m[2], m[3], m[0], m[1]])
	_gs_shadows.clear()
	for sh in _gs_shmm:
		_gs_shadows.append([_gs_shmm[sh], sh])
	_gs_special.clear()
	for ck in _gs_cell:
		_gs_special.append_array(_gs_cell[ck][3])
	_perf("gs:commit", _tcm)      # (a part of gs:build)
	if _gs_stats or _gs_count:
		_gs_nspecial = 0
		_gs_nplain = 0
		for ck in _gs_cell:
			for id in _gs_cell[ck][3]:
				if sim.ents.has(id) and sim.ents[id]["k"] == "b":
					_gs_nspecial += 1
		for row in _gs_brow:
			for ck in _gs_brow[row]:
				for it in _gs_brow[row][ck]:
					if int(it[0]) & 15 == 0:
						_gs_nplain += 1


## Draws one statics band (unless it is off screen).
func _gs_emit(si: int, view: Rect2) -> void:
	var b: Array = _gs_bands[si]
	if not _gs_mixed and (b[2] < view.position.y or b[1] > view.end.y):
		return                    # (rows are level strips on screen; their heights are known once every bucket is of this angle)
	draw_multimesh(b[3], b[4])


## A building whose picture can go into the cached row meshes: finished, unhurt, nothing drawn over it
## (claim flag, garrison mark, chimney smoke, kiln fire), not a gate or bridge, and not lying flat on a
## turned view. Everything that can change this is in _gs_sig (hp, claim, garrison, kiln fire) or in
## _gs_prepare's key (effects level, smoke option, cold season, view angle).
func _gs_plain(e: Dictionary) -> bool:
	if e["k"] != "b" or not e["done"] or e.has("pair"):
		return false
	var d: Dictionary = sim.bdef(e)
	if d.has("wide_sprites") or d.has("gate_sprites") or d.get("bridge", false):
		return false
	if int(e["hp"]) < sim.max_hp(e) or int(e.get("claim", -1)) >= 0 or e.get("garrison", []).size() > 0:
		return false
	if d.get("flat", false) and view_angle != 0.0:
		return false
	if _fx >= 1 and sim.tick - int(e.get("ctick", -100)) <= 5:
		return false
	if d.has("firewood_per_min") and _fx >= 1 and Settings.get_v("chimney_smoke") and sim.season_def().get("cold", false):
		return false
	return true


## A plain building's pictures (as _draw_static draws them, caught from _draw_tex) into its row: false if one
## of them can't go into a mesh (then it stays special).
func _gs_add_building(e: Dictionary, brows: Dictionary) -> bool:
	var n := sim.size_of(e)
	var depth := dsum(e["tx"] + n * 0.5, e["ty"] + n * 0.5)
	var row := floori(depth)
	var sub := clampi(int(floor(depth * 256.0)) - row * 256, 0, 255)
	var one := _gs_sheet_item(e, sub)
	if not one.is_empty():
		if brows.has(row):
			brows[row].append(one)
		else:
			brows[row] = [one]
		_last_hp[e["id"]] = e["hp"]      # (a hit from now on shows its sparks: it turns special, see _gs_sig)
		return true
	if _gs_wall_items(e, row, sub, brows):
		_last_hp[e["id"]] = e["hp"]
		return true
	_gs_bcap = []
	_draw_static(e, Rect2(-1e9, -1e9, 2e9, 2e9))
	var caps: Array = _gs_bcap
	_gs_bcap = null
	if caps.is_empty() or caps.size() > 15:
		return caps.is_empty()        # (nothing to draw: nothing to keep)
	var items := []
	for i in caps.size():
		var c: Array = caps[i]
		var t: Texture2D = c[0]
		var sheet: Texture2D
		var reg: Rect2
		var size: Vector2
		if t is ScaledFrame:
			sheet = t.sheet
			reg = t.region
			size = reg.size * 2.0
		elif t is ImageTexture or t is CompressedTexture2D:
			sheet = t
			reg = Rect2(Vector2.ZERO, t.get_size())
			size = reg.size
		else:
			return false
		if sheet == null:
			return false
		var at: Vector2 = c[1]
		var mod: Color = c[3]
		var team := mod.r > 1.5
		var inst := PackedFloat32Array([size.x, 0, _gs_gp.x, at.x - _gs_gs.x, 0, size.y, _gs_gp.y, at.y - _gs_gs.y,
			mod.r - 2.0 if team else mod.r, mod.g - 2.0 if team else mod.g, mod.b - 2.0 if team else mod.b, mod.a,
			(reg.position.x + 1.0) * (-1.0 if team else 1.0), -(reg.position.y + 1.0),
			(-1.0 if c[2] else 1.0) * reg.size.x, reg.size.y])
		if not _gs_texels_ok(reg):
			return false          # (the old path draws it)
		items.append([(sub << 40) | (int(e["id"]) << 4) | i, sheet, inst, at.y, at.y + size.y, at.x, at.x + size.x])
	var g = brows.get(row)
	if g == null:
		g = []
		brows[row] = g
	g.append_array(items)
	if _gs_trec != null and not _gs_noquick:
		# (can its pictures be made again straight from the turn sheet while the view turns? Only if that
		# gives exactly what was caught just now)
		var d: Dictionary = sim.bdef(e)
		var rec = null
		var sprites: Array = d.get("sprites", [])
		if not (d.has("connect_sprites") or e.has("soil") or d.get("flat", false) or d.get("bridge", false) or sprites.is_empty()):
			rec = [e["id"], civ_art(e["owner"], str(sprites[mini(2, sprites.size() - 1)])), int(e.get("rot", 0)) * (VIEW_ANGLES / 4),
				team_mod(e["owner"]), row, sub, _gs_gp, n]
			var mine = _gs_turn_items(rec)
			if mine == null or mine.size() != items.size():
				rec = null
			else:
				for i in items.size():
					if mine[i][0] != items[i][0] or mine[i][1] != items[i][1]:
						rec = null
						break
					var ma: PackedFloat32Array = mine[i][2]
					var mb: PackedFloat32Array = items[i][2]
					for j in 16:
						if absf(ma[j] - mb[j]) > 0.01:
							rec = null
							break
		if rec == null:
			_gs_noquick = true
		else:
			_gs_trec.append(rec)
	_last_hp[e["id"]] = e["hp"]      # (a hit from now on shows its sparks: it turns special, see _gs_sig)
	return true


## A row's building pictures back into their meshes: in the old drawing order (depth, then id, then part),
## one mesh per picture sheet, the meshes in the order their first picture comes.
func _gs_commit_brow(row) -> void:
	for m in _gs_browmm.get(row, []):
		_gu_fill(m[0], PackedFloat32Array())
		_gs_pool.append(m[0])
	_gs_browmm.erase(row)
	var d = _gs_brow.get(row)
	if d == null or d.is_empty():
		_gs_brow.erase(row)
		return
	var all := []
	for ck in d:
		all.append_array(d[ck])
	if all.is_empty():
		return
	all.sort_custom(func(a, b): return a[0] < b[0])
	# (a picture joins the last mesh of its sheet unless a picture of a mesh after that one overlaps it:
	# then it starts a new mesh, so what was drawn over what stays as it was, e.g. along a wall whose
	# posts and arms are on different sheets)
	var groups := []              # [sheet, buffer, top, bottom, [x0, x1, y0, y1, ...]]
	for it in all:
		var inst: PackedFloat32Array = it[2]
		var gi := -1
		for k in range(groups.size() - 1, -1, -1):
			if groups[k][0] == it[1]:
				gi = k
				break
			var rr: PackedFloat32Array = groups[k][4]
			var hit := false
			for q in range(0, rr.size(), 4):
				if rr[q] < it[6] and rr[q + 1] > it[5] and rr[q + 2] < it[4] and rr[q + 3] > it[3]:
					hit = true
					break
			if hit:
				break
		if gi < 0:
			groups.append([it[1], PackedFloat32Array(), INF, -INF, PackedFloat32Array()])
			gi = groups.size() - 1
		var g: Array = groups[gi]
		var pb: PackedFloat32Array = g[1]
		g[1] = PackedFloat32Array()
		pb.append_array(inst)
		g[1] = pb
		g[2] = minf(g[2], it[3])
		g[3] = maxf(g[3], it[4])
		var pr: PackedFloat32Array = g[4]
		g[4] = PackedFloat32Array()
		pr.append_array(PackedFloat32Array([it[5], it[6], it[3], it[4]]))
		g[4] = pr
	var out := []
	for g in groups:
		var mm: MultiMesh = _gs_pool.pop_back() if not _gs_pool.is_empty() else _gu_new_mm()
		_gu_fill(mm, g[1])
		out.append([mm, g[0], g[2], g[3]])
	_gs_browmm[row] = out
