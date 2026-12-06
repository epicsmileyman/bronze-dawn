extends "res://scripts/game/game_draw.gd"
## Part 6: effects: famine, disasters, scenery and life, shadows and sparks.
## One class split over files (each extends the one before; scripts/game.gd is the end): any function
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
	if e.st == "cannibal":
		_feast_seen.erase(e.id)
		var t: Dictionary = sim.ents.get(int(e.tgt), {})
		# each blow: a spray of blood off the victim, and drops on the ground under them
		if not t.is_empty() and sim.tick - e.act_tick <= 1 and int(_bite_seen.get(e.id, -1)) != e.act_tick:
			_bite_seen[e.id] = e.act_tick
			var tp := unit_screen(t)
			_spawn_blood(tp + Vector2(0, -fh * 0.5), 10, 1.3)
			_hit_until[t.id] = now + 160
			for k in 3:
				_drops.append([tp + Vector2(randf_range(-8, 8), randf_range(-3, 3)), now])
		return
	# the kill: a burst as the body drops
	var bd: Dictionary = e.get("body", {})
	if bd.is_empty():
		return
	var bp := iso(float(bd.x) / Sim.M, float(bd.y) / Sim.M)
	if not _feast_seen.has(e.id):
		_feast_seen[e.id] = true
		_spawn_blood(bp + Vector2(0, -6), 26, 1.8)
	# eating: bits of blood flung up as they tear at it, every so often
	if now >= int(_gore_t.get(e.id, 0)):
		_gore_t[e.id] = now + 260 + randi() % 260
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
	if e.st == "feast":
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




## Which job animation a unit should show right now ("" = none).
func _work_action(e: Dictionary) -> String:
	if e.st == "feast":
		return "butcher"     # crouched over the body, tearing at it
	if e.st == "cannibal" and e.path.is_empty() and sim.tick - e.act_tick < 15:
		return "chop"        # clubbing the victim, blow after blow
	if not (e.st in ["gather", "build"]) or sim.tick - e.act_tick > 3:
		return ""
	if e.st == "build":
		return "build"
	var t: Dictionary = sim.ents.get(e.tgt, {})
	if t.is_empty():
		return ""
	if t.k == "b":
		return str(sim.bdef(t).get("gather_action", "farm"))
	var rd: Dictionary = Mods.data.resources.get(t.type, {})
	if rd.get("huntable", false):
		return "hunt" if t.get("alive", false) else "butcher"
	return str(rd.get("action", "pick"))




## Fishing: a rod held out over the water, the line sagging down to a bobber that dips now and then.
func _draw_fishing_line(e: Dictionary, p: Vector2, fh: float) -> void:
	var t: Dictionary = sim.ents.get(e.tgt, {})
	if t.is_empty():
		return
	var tip := p + Vector2(14 * _face(e), -fh * 0.72)
	var hand := p + Vector2(4 * _face(e), -fh * 0.42)
	draw_line(hand, tip, Color(0.42, 0.3, 0.18), 1.5)
	var tt: float = Time.get_ticks_msec() / 1000.0 + e.id * 0.9
	var c := iso(float(t.tx) + 0.5, float(t.ty) + 0.5)
	var bob := c + Vector2(sin(e.id * 1.3) * 8.0, cos(e.id * 0.7) * 4.0)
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




func _draw_static(e: Dictionary, view: Rect2, shadow_only := false) -> void:
	var n := sim.size_of(e)
	# (the top corner of its footprint, as it would be unturned: from the footprint's middle, so a
	# turned view still stands it in the right place)
	var anchor := iso(e.tx + n * 0.5, e.ty + n * 0.5) - Vector2(0, n * HALF_H)
	if not view.grow(120).has_point(anchor):
		return
	var tex: Texture2D
	_draw_vflip = -1
	_draw_team = Color.WHITE
	_draw_like = ""
	_draw_over = null
	_draw_over_t = 0.0
	if e.k == "b":
		var d: Dictionary = sim.bdef(e)
		var stage := 2
		if not e.done:
			var total := sim.stat(e, "build_time", 20) * Sim.TPS * 1000
			stage = 1 if e.prog * 2 >= total else 0
		var sprites: Array = d.get("sprites", [])
		if sprites.is_empty():
			return
		var spath: String = sprites[mini(stage, sprites.size() - 1)]
		# a two-tile gate: the front half draws the whole thing, the back half nothing
		if e.has("pair") and d.has("wide_sprites"):
			var mate: Dictionary = sim.ents.get(int(e.pair), {})
			# the half nearer the bottom of the screen draws the whole gate (so it sorts in front)
			var front: bool = e.get("gfront", false) if mate.is_empty() else (dsum(e.tx, e.ty) > dsum(mate.tx, mate.ty) or (dsum(e.tx, e.ty) == dsum(mate.tx, mate.ty) and e.get("gfront", false)))
			if not front or shadow_only:
				return
			if not mate.is_empty():
				var ws: Array = d.wide_sprites
				# a picture from 128 angles about the gate's middle (_c, _c_a1 .. _c_a127): it turns with the view
				var cpath := civ_art(e.owner, str(ws[mini(stage, ws.size() - 1)]).replace("%d", "c"))
				if _art_exists(cpath):
					var gax := int(e.get("gaxis", 0))
					var gp := blend_pair(cpath, gax * (VIEW_ANGLES / 4))
					var vv: Array = gp[0]
					var gt := Mods.tex(vv[0])
					if gt:
						var gmid := Vector2(e.tx + mate.tx + 1, e.ty + mate.ty + 1) / 2.0
						var gat := iso(gmid.x, gmid.y) - Vector2(gt.get_width() / 2.0, gt.get_height() - 2 * HALF_H)
						if shadow_only:
							_draw_cast_shadow(gt, gat, 2, cpath)
						else:
							_blend_draw(gt, Mods.tex(gp[1][0]), gp[2], gat, false, team_mod(e.owner))
					return
				# which way the gate runs on screen picks the picture; it sits over the middle of its two tiles
				var axis := int(e.get("gaxis", 0))
				var adir := iso(e.tx + 0.5 + (1 if axis == 0 else 0), e.ty + 0.5 + (0 if axis == 0 else 1)) - iso(e.tx + 0.5, e.ty + 0.5)
				var art := 0 if adir.x * adir.y > 0 else 1
				var wt := Mods.team_tex_slot(civ_art(e.owner, str(ws[mini(stage, ws.size() - 1)]) % art), e.owner)
				if wt:
					var mid := (iso(e.tx + 0.5, e.ty + 0.5) + iso(mate.tx + 0.5, mate.ty + 0.5)) / 2.0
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
				spath = ss[clampi(int(e.soil) * ss.size() / 101, 0, ss.size() - 1)]
		var bpath := civ_art(e.owner, spath)
		if d.get("bridge", false) and _has_turns(bpath):
			# bridge pieces: drawn running along x, turned a quarter for pieces along y, plus the view
			var bb := blend_pair(bpath, int(e.get("rot", 0)) * (VIEW_ANGLES / 4))
			var bv: Array = bb[0]
			_draw_team = team_mod(e.owner)
			_draw_over = Mods.tex(bb[1][0])
			_draw_over_t = bb[2]
			bpath = bv[0]
			_draw_vflip = 1 if bv[1] else 0
		if not d.has("connect_sprites") and not e.has("soil") and not d.get("flat", false) and not d.get("bridge", false):
			# each building has a picture from 128 angles (_a1-_a127.png): the one for the way it faces on screen
			_draw_like = bpath
			var bp := blend_pair(bpath, int(e.get("rot", 0)) * (VIEW_ANGLES / 4))
			var vv: Array = bp[0] if float(bp[2]) < 0.5 else bp[1]
			if bp[0][1] or bp[1][1]:
				vv = view_art(bpath, int(e.get("rot", 0)) * (VIEW_ANGLES / 4) + _va)     # (mirrored art: no blending)
			else:
				vv = bp[0]
				_draw_over = Mods.tex(bp[1][0])
				_draw_over_t = bp[2]
			bpath = vv[0]
			_draw_vflip = 1 if vv[1] else 0
			tex = Mods.tex(bpath)
			_draw_team = team_mod(e.owner)
		else:
			tex = Mods.team_tex_slot(bpath, e.owner)
	else:
		var rd: Dictionary = Mods.data.resources[e.type]
		if rd.has("sheet"):
			# animated resource (animals): grazing frames, last frame = dead
			var st := Mods.tex(rd.sheet)
			if st == null:
				return
			var nf := maxi(1, int(rd.get("sheet_frames", 1)))
			var fw := st.get_width() / nf
			var fi := nf - 1
			if e.get("alive", false):
				fi = _graze_frame(e.id, nf - 1)
			var h := st.get_height()
			# a wild animal out of its spot (charging, or walking back): drawn where it is, smoothed
			var face := _face(e)
			if e.has("ax"):
				var want := iso(float(e.ax) / Sim.M, float(e.ay) / Sim.M) - Vector2(0, HALF_H)
				var cur: Vector2 = _beast_px.get(e.id, anchor)
				cur = cur.lerp(want, 0.25)
				_beast_px[e.id] = cur
				anchor = cur
				fi = 0                                   # head up, charging
				if sim.tick - int(e.get("gored", -99)) < 4:
					anchor += Vector2(4 * face, -2)      # the lunge
				elif int(Time.get_ticks_msec() / 120) % 2 == 0:
					anchor.y -= 1.5                      # galloping
			elif _beast_px.has(e.id):
				_beast_px.erase(e.id)
			if shadow_only:
				draw_texture(_shadow_tex(), anchor + Vector2(-12, 2 * HALF_H - 7))
				return
			var lhp = _last_hp.get(e.id)
			if lhp != null and int(e.hp) < int(lhp) and _fx >= 1:
				_spawn_blood(anchor + Vector2(0, HALF_H), 6)
			_last_hp[e.id] = int(e.hp)
			var dst := Rect2(anchor.x - fw / 2.0, anchor.y - (h - 2 * HALF_H), fw, h)
			if face < 0:
				dst = Rect2(dst.position.x + fw, dst.position.y, -fw, h)
			var tint := Color.WHITE
			if e.has("ax") and e.get("alive", false):
				tint = Color(1.25, 0.9, 0.85)             # enraged
			draw_texture_rect_region(st, dst, Rect2(fi * fw, 0, fw, h), tint)
			# wounded big game: a small health bar
			var mhp := int(rd.get("hp", 1))
			if e.get("alive", false) and mhp > 1 and int(e.hp) < mhp:
				var bw := 22.0
				var by := anchor.y - (h - 2 * HALF_H) + 10
				draw_rect(Rect2(anchor.x - bw / 2, by, bw, 3), Color(0, 0, 0, 0.6))
				draw_rect(Rect2(anchor.x - bw / 2, by, bw * float(e.hp) / mhp, 3), Color(0.85, 0.3, 0.2))
			return
		if rd.get("water", false):
			# fish: a shoal drifting under the surface, now and then breaking it
			if shadow_only:
				return
			var sp2: Array = rd.get("sprites", [])
			var ft := Mods.tex(sp2[int(e.get("var", 0)) % sp2.size()]) if sp2.size() > 0 else null
			if ft == null:
				return
			var tt: float = Time.get_ticks_msec() / 1000.0 + e.id * 1.7
			var off := Vector2(sin(tt * 0.8) * 5.0, cos(tt * 0.6) * 2.0)
			var fa := clampf(float(e.amount) / maxf(1.0, float(rd.get("amount", 40))), 0.35, 1.0)
			draw_texture(ft, anchor - Vector2(ft.get_width() / 2.0, ft.get_height() - 2 * HALF_H) + off, Color(1, 1, 1, fa))
			var ph := fmod(tt * 0.45, 1.0)
			if ph < 0.3:
				var c := anchor + Vector2(0, HALF_H) + off
				draw_arc(c, 3.0 + ph * 22.0, 0, TAU, 16, Color(0.9, 0.96, 1.0, 0.5 * (1.0 - ph / 0.3)), 1.0)
			return
		var sp: Array = rd.get("sprites", [])
		if sp.is_empty():
			return
		tex = Mods.tex(sp[e.get("var", 0) % sp.size()])
	if tex:
		var at := sprite_pos(e.tx, e.ty, n, tex) if e.k == "b" else anchor - Vector2(n * HALF_W, tex.get_height() - n * 2 * HALF_H)
		var flip := _flip_of(e) if _draw_vflip < 0 else _draw_vflip == 1
		if shadow_only:
			# things lying flat on the ground (fields, clay pits: "flat" in the data) cast no shadow:
			# one made them look like they float
			if not (bdef_or_res(e).get("flat", false)):
				_draw_cast_shadow(tex if not flip else _flipped(tex), at, n, _draw_like)
			return
		# a building being hit: puffs of dust and grit
		if e.k == "b" and _fx >= 2 and e.owner >= 0:
			var lh = _last_hp.get(e.id)
			if lh != null and e.hp < int(lh):
				_spawn_sparks(anchor + Vector2(0, -tex.get_height() * 0.4), 3 if _fx == 2 else 6, Color(0.75, 0.66, 0.52))
			_last_hp[e.id] = e.hp
		if view_angle != 0.0 and bdef_or_res(e).get("flat", false) and not bdef_or_res(e).get("bridge", false):
			# flat on the ground (fields, clay pits): turned with the ground itself, so the rows and the
			# edges stay on their tiles at any angle
			var c := iso(e.tx + n * 0.5, e.ty + n * 0.5)
			var pj := Transform2D(Vector2(HALF_W, HALF_H), Vector2(-HALF_W, HALF_H), Vector2.ZERO)
			var m := pj * Transform2D(view_angle, Vector2.ZERO) * pj.affine_inverse()
			draw_set_transform_matrix(Transform2D(m.x, m.y, c - m.basis_xform(c)))
			draw_texture(tex, at)
			draw_set_transform_matrix(Transform2D.IDENTITY)
		else:
			_blend_draw(tex, _draw_over, _draw_over_t, at, flip, _draw_team)
		if e.k == "b" and e.done and sim.bdef(e).has("gate_sprites"):
			_draw_bridge_gates(e, at, flip)
		if e.k == "b" and int(e.get("claim", -1)) >= 0:
			_draw_claim_flag(e)
		if e.k == "b" and e.done and e.owner >= 0 and sim.bdef(e).has("firewood_per_min") and sim.season_def().get("cold", false) \
				and not sim.players[e.owner].get("no_firewood", false):
			if Settings.get_v("chimney_smoke") and _fx >= 1:
				_draw_smoke(e)
		if e.k == "b" and e.get("garrison", []).size() > 0 and "tower" in sim.bdef(e).get("tags", []):
			_draw_garrison(e, tex, at)




func view_art(path: String, v: int) -> Array:
	v = posmod(v, VIEW_ANGLES)
	if v == 0:
		return [path, false]
	var key := path + "|" + str(v)
	if not _view_cache.has(key):
		var res: Array = [path, false]
		var ap := path.get_basename() + "_a%d.png" % v
		if _art_exists(path.get_basename() + "_turn.png"):
			res = [path.get_basename() + "_turn.png#%d" % v, false]      # (a frame of the sheet: Mods.tex)
		elif _art_exists(ap):
			res = [ap, false]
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




## Has this picture its turned versions (a sheet, or loose _a1.. files)?
func _has_turns(p: String) -> bool:
	return _art_exists(p.get_basename() + "_turn.png") or _art_exists(p.get_basename() + "_a1.png")




## A texture's pixels at its drawn size (sheet frames can't use get_image()).
func _img_of(t: Texture2D) -> Image:
	return t.full_image().duplicate() if t is ScaledFrame else t.get_image()




func _art_exists(p: String) -> bool:
	return ResourceLoader.exists(p) if p.begins_with("res://") else FileAccess.file_exists(ProjectSettings.globalize_path(p))




## How many ways a building can be turned while placing it: gates 2 (across or along), others 4.
func rot_steps(type: String) -> int:
	return 2 if int(Mods.data.buildings.get(type, {}).get("span", 1)) > 1 else 4




## Is this building drawn mirrored? Its own turn (placed turned), flipped again on odd quarter turns of
## the view; bridges by which way their span runs on screen.
func _flip_of(e: Dictionary) -> bool:
	if e.k != "b":
		return false
	var d: Dictionary = sim.bdef(e)
	if d.get("bridge", false):
		return _span_dir(e)[1]
	if d.has("connect_sprites"):
		return false          # wall pieces: their joins already point the right way
	if d.get("flat", false) and view_angle != 0.0:
		return false          # (fields turn with the ground instead)
	var own := int(e.get("rot", 0)) == 1
	return own != (_vq % 2 == 1)




## A bridge's span on screen: [the step along the map that points down the screen, mirrored?]
func _span_dir(e: Dictionary) -> Array:
	var step := Vector2i(1, 0) if int(e.get("rot", 0)) == 0 else Vector2i(0, 1)
	var c := Vector2(e.tx + 0.5, e.ty + 0.5)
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
		# pictures from 128 angles: "a" is the gatehouse at the -x end of a piece running along x (-y
		# for one along y), "b" the +x end; turned like the deck
		var step := Vector2i(1, 0) if int(e.get("rot", 0)) == 0 else Vector2i(0, 1)
		var stt := "closed" if e.get("locked", false) else "open"
		for end in ["a", "b"]:
			var t: Vector2i = Vector2i(e.tx, e.ty) + (step if end == "b" else -step)
			if sim.inb(t.x, t.y):
				var n: Dictionary = sim.ents.get(sim.occ[sim.idx(t.x, t.y)], {})
				if not n.is_empty() and n.k == "b" and n.type == e.type and n.owner == e.owner:
					continue
			var bp := blend_pair(str(gs.get(end + "_" + stt, "")), int(e.get("rot", 0)) * (VIEW_ANGLES / 4))
			var gt := Mods.tex(bp[0][0])
			if gt:
				_blend_draw(gt, Mods.tex(bp[1][0]), bp[2], at, false, team_mod(e.owner))
		return
	var step: Vector2i = _span_dir(e)[0]          # (points to the "b" end: the one lower on screen)
	var st := "closed" if e.get("locked", false) else "open"
	for end in ["a", "b"]:
		var t: Vector2i = Vector2i(e.tx, e.ty) + (step if end == "b" else -step)
		var more := false
		if sim.inb(t.x, t.y):
			var n: Dictionary = sim.ents.get(sim.occ[sim.idx(t.x, t.y)], {})
			more = not n.is_empty() and n.k == "b" and n.type == e.type and n.owner == e.owner
		if more:
			continue
		var gt := Mods.tex(str(gs.get(end + "_" + st, "")))
		if gt:
			_draw_tex(gt, at, flip)




## A picture at a spot, mirrored (a building turned the other way) if asked.
func _draw_tex(tex: Texture2D, at: Vector2, flip: bool, mod := Color.WHITE) -> void:
	if not flip:
		draw_texture(tex, at, mod)
		return
	# a mirrored copy of the picture (made once): no transform switch, so the sprites stay batched
	draw_texture(_flipped(tex), at, mod)




func can_rotate(type: String) -> bool:
	var d: Dictionary = Mods.data.buildings.get(type, {})
	if int(d.get("span", 1)) > 1:
		return true      # a gate on open ground: across or along (on a wall it follows the wall)
	return not d.is_empty() and not d.get("line", false) and not d.has("connect_sprites")




## Where to draw a building's picture: centred on its footprint, bottom corner on the footprint's
## bottom corner. A picture can be wider than the footprint (the towers are drawn 1.5x as big as
## their one tile, so they stand astride a wall).
func sprite_pos(tx: float, ty: float, n: int, tex: Texture2D) -> Vector2:
	var nimg := tex.get_width() / (2.0 * HALF_W)
	return iso(tx + n / 2.0, ty + n / 2.0) - Vector2(tex.get_width() / 2.0, tex.get_height() - nimg * HALF_H)




## Called by the screen overlay: progress bars above buildings.
func draw_overlay(ci: CanvasItem) -> void:
	var _t0 := Time.get_ticks_usec()
	_draw_weather(ci)
	_draw_overlay_inner(ci)
	_perf("overlay", _t0)




## Snow falling in winter, a few leaves drifting down in autumn (screen space, purely for looks).
func _draw_weather(ci: CanvasItem) -> void:
	if sim == null or sim.season_ticks <= 0:
		return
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
		for i in int(300 * _fxm):
			var sx := fposmod(i * 97.13 + sin(t * 0.7 + i) * 18.0 + t * (12.0 + gust), vp.x)
			var sy := fposmod(i * 53.71 + t * (30.0 + (i % 5) * 11.0), vp.y)
			var r := 1.0 + (i % 4) * 0.55
			ci.draw_circle(Vector2(sx, sy), r, Color(1, 1, 1, 0.5 + (i % 3) * 0.15))
	elif sn == "autumn":
		var cols := [Color8(204, 112, 40), Color8(222, 160, 60), Color8(170, 74, 36)]
		for i in int(45 * _fxm):
			var sx := fmod(i * 211.7 + t * 22.0 + sin(t * 1.3 + i) * 30.0, vp.x)
			var sy := fmod(i * 131.3 + t * (34.0 + (i % 4) * 8.0), vp.y)
			var a := t * 2.0 + i
			var d := Vector2(cos(a), sin(a) * 0.5) * 3.0
			ci.draw_colored_polygon(PackedVector2Array([Vector2(sx, sy) - d, Vector2(sx, sy) + Vector2(-d.y, d.x) * 0.6, Vector2(sx, sy) + d,
				Vector2(sx, sy) - Vector2(-d.y, d.x) * 0.6]), cols[i % 3])




# ---------------------------------------------------------------- natural disasters (drawing)
## 0 -> 1 over the first 5 s of a disaster, back to 0 over the last 5 s.
func disaster_strength() -> float:
	var d: Dictionary = sim.disaster
	if not d.get("active", false):
		return 0.0
	var t := float(sim.tick) + acc * Sim.TPS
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
		var c := iso(e.tx + n * 0.5, e.ty + n * 0.5)
		if not view.has_point(c):
			continue
		var pts := PackedVector2Array([iso(e.tx, e.ty), iso(e.tx + n, e.ty), iso(e.tx + n, e.ty + n), iso(e.tx, e.ty + n)])
		draw_colored_polygon(pts, Color(0.27, 0.56, 0.70, 0.82 * f))
		if _lod:
			continue
		for k in 9:
			var p := iso(e.tx + 0.4 + (k % 3) * (n - 0.8) / 2.0, e.ty + 0.4 + (k / 3) * (n - 0.8) / 2.0)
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
	for k in data:
		var arr := []
		for r in data[k]:
			arr.append(Rect2(r[0], r[1], r[2], r[3]))
		_decor_rects[k] = arr
	_decor_names = data.keys()
	var idx_of := {}
	for i in _decor_names.size():
		idx_of[_decor_names[i]] = i
	var n: int = sim.N
	_decor.resize(n * n)
	_decor.fill(-1)
	var pick := func(prefix: String, h: int, count: int) -> int:
		return int(idx_of.get("%s_%d" % [prefix, h % count], -1))
	for y in n:
		for x in n:
			var i := y * n + x
			var tr: int = sim.terrain[i]
			var h := ((x * 73856093) ^ (y * 19349663) ^ (sim.map_seed * 83492791)) & 0x7fffffff
			var roll := h % 1000
			var h2 := h / 1000
			var shore := false
			if tr != 3:
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var xx: int = x + d.x
					var yy: int = y + d.y
					if xx >= 0 and yy >= 0 and xx < n and yy < n and sim.terrain[yy * n + xx] == 3:
						shore = true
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
			_decor[i] = d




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
	for ty in range(box[2], box[3] + 1):
		var row := ty * n
		for tx in range(box[0], box[1] + 1):
			var di: int = _decor[row + tx]
			if di < 0:
				continue
			var i := row + tx
			if sim.occ[i] != 0:
				continue
			var name: String = _decor_names[di]
			if name.begins_with("flowers") and (sn == "winter" or (sn == "autumn" and (tx + ty) % 3 != 0)):
				continue
			if dry:
				if name.begins_with("tuft_") and not name.begins_with("tuft_dry"):
					name = "tuft_dry_" + name.substr(5)
				elif name.begins_with("bush_") and not name.begins_with("bush_dry"):
					name = "bush_dry_" + name.substr(5)
			var small := name.begins_with("tuft") or name.begins_with("flowers") or name.begins_with("lily")
			if small and not small_ok:
				continue
			if not worn.is_empty() and worn[i] != 0:
				continue      # (the packed ground round buildings is kept clear)
			var frames: Array = _decor_rects[name]
			var fr := 0
			if frames.size() > 1:
				# a gust of wind rolling across the land
				fr = 1 if sin(t * 1.6 - (tx + ty) * 0.45) > 0.35 else 0
			var r: Rect2 = frames[fr]
			var h := ((tx * 2654435761) ^ (ty * 40503)) & 0xffff
			var c := iso(tx + 0.5, ty + 0.5) + Vector2(float(h % 17) - 8.0, float((h >> 5) % 9) - 4.0)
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
		var base := iso(e.tx + 0.5, e.ty + 0.5)
		if not view.has_point(base):
			continue
		if vision != null and not vision.reveal_all and not vision.is_explored(e.tx, e.ty):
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
				draw_circle(p, 4 + s * 9, Color(0.22, 0.2, 0.19, 0.45 * (1.0 - s)))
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
	for i in n:
		var spd := 260.0 + (i % 6) * 70.0
		var sx := fposmod(i * 97.13 + t * spd * (1.0 + gust), vp.x + 100) - 50
		var sy := fposmod(i * 53.71 + t * spd * 0.42, vp.y)
		var ln := 4.0 + (i % 4) * 2.5 + gust * 4.0
		var dirv := Vector2(ln, ln * 0.42)
		ci.draw_line(Vector2(sx, sy) + Vector2(0, 1), Vector2(sx, sy) + dirv + Vector2(0, 1), Color(0.45, 0.52, 0.62, f * 0.35), 1.5)
		ci.draw_line(Vector2(sx, sy), Vector2(sx, sy) + dirv, Color(1, 1, 1, f * (0.7 + (i % 3) * 0.1)), 1.5)
	for i in 14:
		var y := fposmod(i * 61.3 + t * 40.0, vp.y)
		var x := fposmod(i * 211.7 + t * (600.0 + i * 20.0), vp.x + 400) - 200
		ci.draw_line(Vector2(x, y), Vector2(x + 140, y + 20), Color(1, 1, 1, f * 0.25 * gust), 2.0)





# ---------------------------------------------------------------- shadows and effects
func bdef_or_res(e: Dictionary) -> Dictionary:
	return sim.bdef(e) if e.k == "b" else sim.D.resources.get(e.type, {})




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
	# forget HP of things long gone (once in a while)
	if Engine.get_frames_drawn() % 600 == 0:
		for id in _last_hp.keys():
			if not sim.ents.has(id):
				_last_hp.erase(id)




func _draw_cast_shadow(tex: Texture2D, at: Vector2, n := 1, like := "") -> void:
	var sh = _cast.get(tex)
	if sh == null:
		if _bakes_left <= 0:
			sh = _cast_like.get(like) if like != "" else null
			if sh == null:
				return
		else:
			_bakes_left -= 1
			sh = _bake_shadow(tex, _f_shadows >= 3, n)
			_cast[tex] = sh
			if like != "" and sh is Texture2D:
				_cast_like[like] = sh
	if sh is Texture2D:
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
	var a := PackedFloat32Array()
	a.resize(ow * h)
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a <= 0.5:
				continue
			var ground_y := top_y + minf(absf(float(x) - w / 2.0), half_w) * 0.5
			var hgt := ground_y - y
			if hgt <= 0.0:
				continue
			var sx := int(round(x + hgt * run_x))
			var sy := int(round(ground_y - hgt * run_y))
			for dy in 2:
				for dx in 2:
					var xx := sx + dx
					var yy := sy + dy
					if xx >= 0 and xx < ow and yy >= 0 and yy < h:
						a[yy * ow + xx] = 1.0
	if soft:
		for pass_i in 2:
			var b := PackedFloat32Array()
			b.resize(ow * h)
			for y in h:
				for x in ow:
					var sum := 0.0
					var cnt := 0
					for dy in range(-1, 2):
						var yy := y + dy
						if yy < 0 or yy >= h:
							continue
						for dx in range(-1, 2):
							var xx := x + dx
							if xx >= 0 and xx < ow:
								sum += a[yy * ow + xx]
								cnt += 1
					b[y * ow + x] = sum / cnt
			a = b
	var out := Image.create(ow, h, false, Image.FORMAT_RGBA8)
	var strength := 0.46 if soft else 0.42
	var col := Color(0.06, 0.05, 0.03, 0)
	for y in h:
		for x in ow:
			var v := a[y * ow + x]
			if v > 0.0:
				col.a = v * strength
				out.set_pixel(x, y, col)
	return ImageTexture.create_from_image(out)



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




## Placing a farm: show the soil under it and what that means for output.
func _draw_outpost_label(ci: CanvasItem) -> void:
	if placing == "" or not Mods.data.buildings.get(placing, {}).get("needs_ruin", false):
		return
	var pt := _placement_tile()
	var r := sim.ruin_for_outpost(pt.x, pt.y)
	var txt := "Build right beside a ruin (yellow) to claim it"
	var col := Color8(240, 200, 110)
	if not r.is_empty():
		var rd: Dictionary = sim.bdef(r)
		txt = "Claims the %s: %s" % [rd.get("name", ""), rd.get("ruin", {}).get("bonus", "")]
		col = Color8(150, 230, 120)
	var c := to_screen(iso(pt.x + 0.5, pt.y + 0.5)) + Vector2(0, 30)
	var f := UITheme.font()
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var rr := Rect2(c.x - tw / 2.0 - 8, c.y - 15, tw + 16, 22)
	ci.draw_rect(rr, Color(0.12, 0.08, 0.05, 0.85))
	ci.draw_rect(rr, col, false, 2.0)
	ci.draw_string(f, Vector2(c.x - tw / 2.0, c.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col.lightened(0.3))




func _draw_wall_label(ci: CanvasItem) -> void:
	if placing == "" or not Mods.data.buildings.get(placing, {}).get("line", false):
		return
	var pt := _placement_tile()
	var plan := wall_plan()
	var n: int = plan[1].size()
	var cost: Dictionary = sim.build_cost(my_slot, placing)
	var total := {}
	for r in cost:
		total[r] = int(cost[r]) * n
	var afford := sim.can_afford(my_slot, total)
	var txt := "Click where the wall starts" if wall_anchor.x < 0 else \
		"%d piece%s  -  %s%s" % [n, "" if n == 1 else "s", ", ".join(total.keys().map(func(r): return "%d %s" % [total[r], r])),
		"" if afford else "  (not enough)"]
	var c := to_screen(iso(pt.x + 0.5, pt.y + 0.5)) + Vector2(0, 30)
	var f := UITheme.font()
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var r := Rect2(c.x - tw / 2.0 - 8, c.y - 15, tw + 16, 22)
	var col := Color8(150, 230, 120) if afford or wall_anchor.x < 0 else Color8(240, 120, 100)
	ci.draw_rect(r, Color(0.12, 0.08, 0.05, 0.85))
	ci.draw_rect(r, col, false, 2.0)
	ci.draw_string(f, Vector2(c.x - tw / 2.0, c.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col.lightened(0.3))




func _draw_soil_label(ci: CanvasItem) -> void:
	if placing == "" or not Mods.data.buildings.get(placing, {}).has("resource"):
		return
	var n := int(Mods.data.buildings[placing].get("size", 1))
	var pt := _placement_tile()
	if not sim.inb(pt.x, pt.y):
		return
	var s := sim.soil_of_area(pt.x, pt.y, n)
	var c := to_screen(iso(pt.x + n / 2.0, pt.y + n / 2.0)) + Vector2(0, 26)
	var f := UITheme.font()
	var txt := "Soil %d%%  -  farm output %d%%" % [s, int(round(sim.soil_mul(s) * 100))]
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var r := Rect2(c.x - tw / 2.0 - 8, c.y - 15, tw + 16, 22)
	ci.draw_rect(r, Color(0.12, 0.08, 0.05, 0.85))
	ci.draw_rect(r, soil_color(s, 1.0), false, 2.0)
	ci.draw_string(f, Vector2(c.x - tw / 2.0, c.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, soil_color(s, 1.0).lightened(0.35))




## Plunder from a fallen storehouse or Village Center: the haul rises off the ruins for a few
## seconds, gold "+120 wood..." for whoever took it, red "-120 wood..." for whoever lost it.
func _draw_loot(ci: CanvasItem) -> void:
	if sim.loot_fx.is_empty():
		return
	var f := UITheme.font()
	for lf in sim.loot_fx:
		var age := float(sim.tick - int(lf.tick) + acc * Sim.TPS) / Sim.TPS
		if age > 4.0 or age < 0.0:
			continue
		var mine: bool = int(lf.slot) == my_slot
		var theirs: bool = int(lf.from) == my_slot
		if not mine and not theirs and vision != null and not vision.reveal_all \
				and not vision.is_explored(int(lf.x) / Sim.M, int(lf.y) / Sim.M):
			continue
		var txt: String = str(lf.lost) if theirs else str(lf.text)
		var col := Color8(240, 90, 70) if theirs else Color8(250, 214, 90)
		var p := to_screen(iso(float(lf.x) / Sim.M, float(lf.y) / Sim.M)) + Vector2(0, -40 - age * 18.0)
		var a := clampf(4.0 - age, 0.0, 1.0)
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		var r := Rect2(p.x - tw / 2.0 - 8, p.y - 17, tw + 16, 24)
		ci.draw_rect(r, Color(0.12, 0.08, 0.05, 0.8 * a))
		ci.draw_rect(r, Color(col, a), false, 2.0)
		ci.draw_string(f, Vector2(p.x - tw / 2.0, p.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(col.lightened(0.25), a))




## What's under the mouse, explained: after resting on a unit, building, animal or resource for half a
## second, a card by the cursor gives its name, whose it is, its health or what's left, and what it does.
func _draw_hover_card(ci: CanvasItem) -> void:
	if hover_id == 0 or not Settings.get_v("hover_info") or not _over_world:
		_hover_since = {"id": 0, "ms": 0}
		return
	var now := Time.get_ticks_msec()
	if int(_hover_since.id) != hover_id:
		_hover_since = {"id": hover_id, "ms": now}
		return
	if now - int(_hover_since.ms) < 500:
		return
	var e: Dictionary = sim.ents.get(hover_id, {})
	if e.is_empty():
		return
	var title := ""
	var sub := ""
	var stat := ""
	var desc := ""
	var col := UITheme.TEXT
	if e.k == "r":
		var rd: Dictionary = sim.D.resources.get(e.type, {})
		title = str(rd.get("name", e.type))
		desc = str(rd.get("desc", ""))
		if rd.get("obstacle", false):
			sub = "Impassable"
		elif rd.get("huntable", false) and e.get("alive", false):
			sub = "Wild animal" + ("  -  fights back when hurt" if rd.has("aggressive") else "")
			stat = "%d food  -  takes %d spear%s" % [int(e.amount), int(rd.get("hp", 1)), "" if int(rd.get("hp", 1)) == 1 else "s"]
		else:
			stat = "%d %s left" % [int(e.amount), str(rd.get("type", ""))]
	else:
		var d: Dictionary = sim.udef(e) if e.k == "u" else sim.bdef(e)
		title = str(d.get("name", e.type))
		desc = str(d.get("description", ""))
		if e.owner >= 0 and e.owner < sim.players.size():
			var p: Dictionary = sim.players[e.owner]
			sub = "Yours" if e.owner == my_slot else (str(p.name) + ("  (ally)" if not sim.is_enemy(my_slot, e.owner) else "  (enemy)"))
			col = Mods.team_color(e.owner).lightened(0.35)
		stat = "HP %d/%d" % [int(e.hp), int(sim.max_hp(e))]
		if e.k == "b" and not e.done:
			stat += "  -  being built"
		if e.k == "b" and e.get("locked", false):
			stat += "  -  gates closed"
	var f := UITheme.font()
	var w := 330.0
	var lines := []
	if desc != "":
		var words := desc.split(" ")
		var line := ""
		for wd in words:
			var t := wd if line == "" else line + " " + wd
			if f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x > w - 20:
				lines.append(line)
				line = wd
			else:
				line = t
		if line != "":
			lines.append(line)
		if lines.size() > 6:
			lines = lines.slice(0, 6)
			lines[5] = str(lines[5]) + " ..."
	var h := 32.0 + (20.0 if sub != "" else 0.0) + (20.0 if stat != "" else 0.0) + lines.size() * 19.0 + (6.0 if lines.size() > 0 else 0.0)
	var vp := ci.get_viewport_rect().size
	# below-right of the cursor; flipped above / to the left where it would cover the bottom panels
	var cur := ci.get_local_mouse_position()
	var mp := cur + Vector2(22, 22)
	if mp.x + w > vp.x - 6:
		mp.x = cur.x - w - 14
	if mp.y + h > vp.y - 140:
		mp.y = cur.y - h - 14
	mp.x = clampf(mp.x, 6, vp.x - w - 6)
	mp.y = clampf(mp.y, 40, vp.y - h - 6)
	var r := Rect2(mp, Vector2(w, h))
	ci.draw_rect(r, Color(0.13, 0.09, 0.06, 0.93))
	ci.draw_rect(r, UITheme.GOLD, false, 2.0)
	var y := mp.y + 23
	ci.draw_string(f, Vector2(mp.x + 10, y), title, HORIZONTAL_ALIGNMENT_LEFT, w - 20, 19, UITheme.GOLD_TEXT)
	if sub != "":
		y += 20
		ci.draw_string(f, Vector2(mp.x + 10, y), sub, HORIZONTAL_ALIGNMENT_LEFT, w - 20, 15, col)
	if stat != "":
		y += 20
		ci.draw_string(f, Vector2(mp.x + 10, y), stat, HORIZONTAL_ALIGNMENT_LEFT, w - 20, 15, UITheme.TEXT)
	if lines.size() > 0:
		y += 6
		for l in lines:
			y += 19
			ci.draw_string(f, Vector2(mp.x + 10, y), str(l), HORIZONTAL_ALIGNMENT_LEFT, w - 20, 15, UITheme.TEXT_LIGHT)




func _draw_overlay_inner(ci: CanvasItem) -> void:
	_draw_loot(ci)
	_draw_hover_card(ci)
	_draw_worker_slots(ci)
	_draw_soil_label(ci)
	_draw_wall_label(ci)
	_draw_outpost_label(ci)
	_draw_build_lists(ci)
	_draw_building_health(ci)
	_draw_rotate_hint(ci)
	if debug_view:
		_draw_debug(ci)
	if not Settings.get_v("show_progress_bars"):
		return
	var vp := get_viewport_rect().size
	var view := Rect2(Vector2(-150, -150), vp + Vector2(300, 300))
	var bids := []
	for p in sim.players:
		bids.append_array(sim.buildings_of(p.slot))
	for id in bids:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty():
			continue
		# a wall is many little pieces: only show their bars when they're selected
		if sim.bdef(e).get("line", false) and not (id in selected):
			continue
		# nothing to show, or nowhere near the screen: skip before the costlier work
		if e.done and (e.owner != my_slot or e.queue.is_empty()):
			continue
		if vision != null and not vision.reveal_all and not vision.can_see(e):
			continue
		if not view.has_point(to_screen(iso(e.tx, e.ty))):
			continue
		var n := sim.size_of(e)
		var top := to_screen(_building_top(e))
		if not view.has_point(top):
			continue
		if not e.done:
			var total := sim.stat(e, "build_time", 20) * Sim.TPS * 1000
			var frac := clampf(float(e.prog) / maxf(total, 1.0), 0.0, 1.0)
			_progress_bar(ci, top + Vector2(0, -16), 64.0 + n * 16.0, frac, Color8(240, 196, 100), "%d%%" % int(frac * 100), null)
		elif e.owner == my_slot and e.queue.size() > 0:
			var q: Dictionary = e.queue[0]
			var need := 1.0
			var icon_path := ""
			if q.k == "u":
				need = sim.pstat(my_slot, "unit:" + q.id, "train_time", 10) * Sim.TPS
				icon_path = Mods.data.units.get(q.id, {}).get("icon", "")
			elif q.k == "g":
				need = float(sim.bdef(e).get("upgrade", {}).get("time", 10)) * Sim.TPS
				icon_path = Mods.data.buildings.get(q.id, {}).get("icon", "")
			elif q.k == "p":
				need = float(sim.bdef(e).get("produces", {}).get(q.id, {}).get("time", 6)) * Sim.TPS
				icon_path = Mods.data.game.get("resource_icons", {}).get(q.id, "")
			else:
				need = float(Mods.data.techs.get(q.id, {}).get("time", 20)) * Sim.TPS
				icon_path = Mods.data.techs.get(q.id, {}).get("icon", "")
			var frac2 := clampf(float(e.qprog) / maxf(need, 1.0), 0.0, 1.0)
			var label := "+%d" % (e.queue.size() - 1) if e.queue.size() > 1 else ""
			_progress_bar(ci, top + Vector2(10, -14), 48.0 + n * 12.0, frac2, Color8(110, 190, 210), label,
				Mods.team_tex(icon_path, Mods.team_color(my_slot)) if icon_path != "" else null)




## F10 debug view: "#id state" over everything on screen (what the game thinks each thing is doing),
## and the full data of the one thing selected in a box at the left. Purely visual.
func _draw_debug(ci: CanvasItem) -> void:
	var f := UITheme.font()
	var vp := get_viewport_rect().size
	var view := Rect2(Vector2(-40, -40), vp + Vector2(80, 80))
	var shown := 0
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if vision != null and not vision.reveal_all and not vision.can_see(e):
			continue
		var at: Vector2 = to_screen(unit_screen(e)) + Vector2(0, 16) if e.k == "u" else to_screen(_building_top(e)) + Vector2(0, -30)
		if not view.has_point(at):
			continue
		var txt := "#%d %s" % [id, _debug_line(e)]
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		ci.draw_rect(Rect2(at.x - tw / 2 - 2, at.y - 10, tw + 4, 13), Color(0, 0, 0, 0.6))
		ci.draw_string(f, Vector2(at.x - tw / 2, at.y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
			Color(1, 0.9, 0.5) if id in selected else Color(0.85, 0.95, 1.0))
		shown += 1
		if shown >= 400:
			break
	var lines := ["DEBUG VIEW (F10)  tick %d  %d:%02d  entities %d" % [sim.tick, sim.tick / 600, (sim.tick / 10) % 60, sim.ents.size()]]
	if selected.size() == 1 and sim.ents.has(selected[0]):
		var e: Dictionary = sim.ents[selected[0]]
		var keys := e.keys()
		keys.sort()
		for k in keys:
			var v := str(e[k])
			lines.append("%s: %s" % [k, v.left(70) + ("..." if v.length() > 70 else "")])
	var y := 70.0
	var w := 0.0
	for l in lines:
		w = maxf(w, f.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
	ci.draw_rect(Rect2(8, y - 14, w + 12, lines.size() * 15 + 6), Color(0, 0, 0, 0.7))
	for l in lines:
		ci.draw_string(f, Vector2(14, y), l, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.9, 1, 0.8))
		y += 15




func _debug_line(e: Dictionary) -> String:
	if e.k == "u":
		var s := "%s %s" % [e.type, e.st]
		if int(e.get("tgt", 0)) != 0:
			s += ">%d" % int(e.tgt)
		if int(e.get("carry_n", 0)) > 0:
			s += " %d%s" % [int(e.carry_n), str(e.carry_t).left(1)]
		if int(e.get("claim", -1)) >= 0:
			s += " c%d" % int(e.claim)
		return s
	var b := "%s %d/%d" % [e.type, int(e.hp), int(sim.max_hp(e))]
	if not e.get("done", true):
		b += " building"
	if e.get("queue", []).size() > 0:
		b += " q%d" % e.queue.size()
	return b




## Health bars over buildings that are under attack (hit in the last 15 seconds), and over every
## damaged building with "always show health" on. Drawn on top, so the picture can't hide them.
func _draw_building_health(ci: CanvasItem) -> void:
	var vp := get_viewport_rect().size
	var view := Rect2(Vector2(-100, -100), vp + Vector2(200, 200))
	var recent := 15 * Sim.TPS
	var always: bool = Settings.always_show_health
	var fog := vision != null and not vision.reveal_all
	for p in sim.players:
		for id in sim.buildings_of(p.slot):
			var e: Dictionary = sim.ents.get(id, {})
			if e.is_empty() or not e.done:
				continue
			var mx := sim.max_hp(e)
			var hit: bool = sim.tick - int(e.get("hurt", -100000)) < recent
			if not (hit or (always and e.hp < mx) or (id in selected and e.hp < mx)):
				continue
			if not view.has_point(to_screen(iso(e.tx, e.ty))):
				continue
			if fog and not vision.can_see(e):
				continue
			var n := sim.size_of(e)
			var wall: bool = sim.bdef(e).get("line", false)
			var top := to_screen(_building_top(e)) + Vector2(0, -34 if not e.queue.is_empty() and e.owner == my_slot else -16)
			var frac := clampf(float(e.hp) / maxf(1.0, mx), 0.0, 1.0)
			var col := Color8(90, 200, 80) if frac > 0.6 else (Color8(230, 190, 60) if frac > 0.3 else Color8(220, 70, 50))
			var w := (30.0 if wall else 56.0 + n * 14.0) * cam.zoom.x / 1.5
			w = clampf(w, 24.0, 160.0)
			var h := 7.0
			var r := Rect2(top.x - w / 2.0, top.y - h / 2.0, w, h)
			# a flash around it at the moment it's hit
			var since := sim.tick - int(e.get("hurt", -100000))
			var edge := Color8(240, 90, 60) if since < 4 else Color8(36, 22, 14)
			ci.draw_rect(r.grow(2), edge)
			ci.draw_rect(r, Color8(40, 28, 20))
			ci.draw_rect(Rect2(r.position, Vector2(w * frac, h)), col)
			ci.draw_rect(Rect2(r.position, Vector2(w * frac, 2)), col.lightened(0.3))
			if not wall and w >= 60.0:
				var f := UITheme.font()
				var txt := "%d / %d" % [maxi(e.hp, 0), int(mx)]
				var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				ci.draw_string_outline(f, Vector2(top.x - tw / 2.0, r.position.y - 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color8(30, 20, 14))
				ci.draw_string(f, Vector2(top.x - tw / 2.0, r.position.y - 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color8(250, 236, 200))




func _turn_placing() -> void:
	if placing == "" or not can_rotate(placing):
		return
	place_rot = (place_rot + 1) % rot_steps(placing)
	_rot_t = Time.get_ticks_msec() / 1000.0
	Sfx.play("ui_click")




## While placing a building that can turn: a little card by the cursor with both ways it can face,
## the one it will be built facing framed in gold, and how to turn it.
func _draw_rotate_hint(ci: CanvasItem) -> void:
	if placing == "" or not can_rotate(placing) or not _over_world:
		return
	var f := UITheme.font()
	var d: Dictionary = Mods.data.buildings.get(placing, {})
	var sprites: Array = d.get("sprites", [])
	var path := ""
	if sprites.size() > 0 and int(d.get("span", 1)) <= 1:
		path = civ_art(my_slot, sprites[sprites.size() - 1])
	var m := get_viewport().get_mouse_position() + Vector2(22, 26)
	var txt := "%s or Shift+wheel: turn" % Settings.key_name("rotate_building")
	var tex: Texture2D = Mods.team_tex(path, Mods.team_color(my_slot)) if path != "" else null
	if tex == null:
		ci.draw_string_outline(f, m + Vector2(0, 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color8(30, 20, 14))
		ci.draw_string(f, m + Vector2(0, 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color8(250, 236, 200))
		return
	# the card: a thumbnail for each way it can face (as it will look from here), then the hint
	var steps := rot_steps(placing)
	var tw := 96.0 if steps == 2 else 72.0
	var th := tw * tex.get_height() / tex.get_width()
	th = clampf(th, 48.0, 96.0)
	var box := Rect2(m, Vector2(maxf(tw * steps + 10 * (steps + 1), 230.0), th + 44))
	var vp := get_viewport_rect().size
	if box.end.x > vp.x - 6:
		box.position.x = vp.x - 6 - box.size.x
	if box.end.y > vp.y - 6:
		box.position.y = get_viewport().get_mouse_position().y - box.size.y - 12
	ci.draw_rect(box, Color8(236, 222, 190, 240))          # light, so dark buildings show up
	ci.draw_rect(box, Color8(150, 104, 40), false, 2.0)
	for k in steps:
		var cell := Rect2(box.position + Vector2(10 + k * (tw + 10), 8), Vector2(tw, th))
		var pv := view_art(path, k * (VIEW_ANGLES / 4) + _va)
		var t2: Texture2D = Mods.team_tex(pv[0], Mods.team_color(my_slot))
		if t2 == null:
			continue
		if pv[1]:
			t2 = _flipped(t2)
		var cur := k == place_rot
		ci.draw_rect(cell.grow(2), Color8(214, 196, 158) if cur else Color8(224, 210, 180))
		var sc := minf(tw / t2.get_width(), th / t2.get_height())
		var sz := Vector2(t2.get_width(), t2.get_height()) * sc
		ci.draw_texture_rect(t2, Rect2(cell.position + (cell.size - sz) / 2.0, sz), false, Color(1, 1, 1, 1.0 if cur else 0.4))
		if cur:
			ci.draw_rect(cell.grow(3), Color8(200, 140, 30), false, 3.0)
			ci.draw_string(f, cell.position + Vector2(4, cell.size.y - 4), "will face", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color8(110, 60, 14))
	var tp := box.position + Vector2(10, th + 30)
	ci.draw_string(f, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 16, 14, Color8(52, 34, 20))




func to_screen(world: Vector2) -> Vector2:
	return (world - cam.position) * cam.zoom + get_viewport_rect().size / 2.0




## World point just above the top of a building's sprite.
func _building_top(e: Dictionary) -> Vector2:
	var n := sim.size_of(e)
	var d: Dictionary = sim.bdef(e)
	var sprites: Array = d.get("sprites", [])
	var h := 40.0
	if sprites.size() > 0:
		var stage := 2
		if not e.done:
			var total := sim.stat(e, "build_time", 20) * Sim.TPS * 1000
			stage = 1 if e.prog * 2 >= total else 0
		var t := Mods.tex(civ_art(e.owner, sprites[mini(stage, sprites.size() - 1)]))
		if t == null:
			t = Mods.tex(sprites[mini(stage, sprites.size() - 1)])
		if t:
			# from the footprint's top corner up to the first painted row of the picture
			var nimg := t.get_width() / (2.0 * HALF_W)
			h = t.get_height() - nimg * HALF_H - n * HALF_H - _opaque_top(t)
	return iso(e.tx, e.ty) - Vector2(0, h)



## First non-transparent row of a sprite (so bars sit right on the roof, not on empty space).
func _opaque_top(t: Texture2D) -> int:
	if _top_cache.has(t):
		return _top_cache[t]
	var v := 0
	var img := _img_of(t)
	if img:
		v = img.get_used_rect().position.y
	_top_cache[t] = v
	return v




## A bronze-framed bar with optional text and a small icon on its left.
func _progress_bar(ci: CanvasItem, center: Vector2, w: float, frac: float, fill: Color, text: String, icon: Texture2D) -> void:
	var h := 16.0
	var r := Rect2(center.x - w / 2.0, center.y - h / 2.0, w, h)
	ci.draw_rect(r.grow(2), Color8(36, 22, 14))
	ci.draw_rect(r.grow(1), Color8(176, 122, 54))
	ci.draw_rect(r, Color8(40, 28, 20))
	if frac > 0.0:
		var fr := Rect2(r.position, Vector2(r.size.x * frac, h))
		ci.draw_rect(fr, fill)
		ci.draw_rect(Rect2(fr.position, Vector2(fr.size.x, 2)), fill.lightened(0.35))
		ci.draw_rect(Rect2(fr.position + Vector2(0, h - 2), Vector2(fr.size.x, 2)), fill.darkened(0.25))
	if icon:
		var s := 28.0
		var ir := Rect2(r.position.x - s - 4, center.y - s / 2.0, s, s)
		ci.draw_rect(ir.grow(2), Color8(36, 22, 14))
		ci.draw_rect(ir.grow(1), Color8(176, 122, 54))
		ci.draw_texture_rect(icon, ir, false)
	if text != "":
		var f := UITheme.font()
		var fs := 22
		center = center.round()
		var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var pos := Vector2(round(center.x - tw / 2.0), center.y + 6)
		if icon:
			pos = Vector2(r.end.x + 6, center.y + 6)
		ci.draw_string_outline(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color8(30, 20, 14))
		ci.draw_string(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color8(250, 236, 200))




func _hp_bar(e: Dictionary) -> void:
	var mx := sim.max_hp(e)
	var frac := clampf(float(e.hp) / maxf(1.0, mx), 0, 1)
	var p: Vector2
	var w := 16.0
	if e.k == "u":
		p = unit_screen(e) + Vector2(-8, -UNIT_H - 4)
	else:
		var n := sim.size_of(e)
		p = iso(e.tx, e.ty) + Vector2(-n * 10, -18)
		w = n * 20.0
	draw_rect(Rect2(p, Vector2(w, 3)), Color(0, 0, 0, 0.7))
	var col := Color(0.3, 0.9, 0.3) if e.owner == my_slot else (Color(0.9, 0.3, 0.3) if e.owner < 0 or sim.is_enemy(my_slot, e.owner) \
		else Color(0.35, 0.65, 0.95))   # allies blue
	draw_rect(Rect2(p + Vector2(0.5, 0.5), Vector2((w - 1) * frac, 2)), col)
