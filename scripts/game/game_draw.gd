extends "res://scripts/game/game_input.gd"
## Part 5: drawing the world (ground, units, buildings, walls, gates, bridges), their pictures and shadows.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.

# (declared here, not with the code that owns them: a file earlier in the chain reads them)
var _rc: Dictionary = {}
var _rc_angle := -1.0
var _ratlas: ImageTexture
var _u_pos := PackedVector2Array()           # per unit among this frame's sorted things: its feet on screen (x = INF: skip)
var _u_face := PackedByteArray()             # ...and facing + 1 (0 = left, 2 = right)
var _gu_special: Array = []                   # ids of the units in that area that take the old path
var _gu_bands: Array = []                     # [depth threshold (1/256 tiles), screen y, [[MultiMesh, sheet], ...]], back to front
var _gu_shadow_mm: MultiMesh
var _gu_shadow_n := 0
var _gu_bar_mm: MultiMesh
var _gu_bar_n := 0
var _gu_dust_mm: MultiMesh                  # ("gpu_units") the plain walkers' dust puffs (fx High)
var _gu_dust_n := 0
var _gu_white_tex: Texture2D
var _gu_turned := false                        # the band meshes are moved by the shader to a newer view angle (GU_TURN_CODE)
var _gs_bands: Array = []                     # ("gpu_statics") [depth threshold (1/256 tiles), top y, bottom y, MultiMesh], back to front
var _gs_shadows: Array = []                   # [[MultiMesh, shadow texture], ...]
var _gs_special: Array = []                   # ids of the resources in the area that take the old path (animals, fish, flat)
var _gs_area := Rect2()
var _gs_cell: Dictionary = {}                 # ("gpu_statics") bucket -> [signature, rows it has things in, shadow pictures, special ids, ...]
var _gs_oldb: Dictionary = {}                 # this frame: buildings of buckets not filled yet (their shadows the old way)


func _perf(key: String, t0: int) -> void:
	perf_us[key] = perf_us.get(key, 0) + Time.get_ticks_usec() - t0


## The cached bands (units' and statics') standing no nearer than a depth, drawn in their order: as the sorted
## pass does it before each thing. Returns how far both lists got.
func _bands_to(kd: int, bi: int, si: int, nb: int, ns: int, view: Rect2) -> Vector2i:
	while true:
		var ub: bool = bi < nb and _gu_bands[bi][0] <= kd
		var sb: bool = si < ns and _gs_bands[si][0] <= kd
		if ub and (not sb or _gu_bands[bi][0] <= _gs_bands[si][0]):
			_gu_emit(bi, view)
			bi += 1
		elif sb:
			_gs_emit(si, view)
			si += 1
		else:
			break
	return Vector2i(bi, si)


func _draw() -> void:
	_f_ground = Settings.get_v("ground_details")
	_ground_min_zoom = [1.2, 0.8, 0.45][clampi(int(Settings.get_v("detail_level")), 0, 2)]
	# winter: a layer of snow over the land (and ice on the water), easing in and out with the season
	var snow := snow_amount()
	# ("gpu_static": snow tint, roads and scenery come from cached layers under the world (also while the
	# view turns: their shader places them for the angle of the moment), unless the chunks on screen are
	# still being redrawn after a change of season or zoom)
	var _tg := Time.get_ticks_usec()
	# roads and trodden ground: one shader layer under the world (scripts/game/road_layer.gd), either way
	if _road_layer == null:
		_road_layer = preload("res://scripts/game/road_layer.gd").new()
		_road_layer.setup(self)
		add_child(_road_layer)
		if _static_layer != null:
			move_child(_road_layer, _static_layer.get_index())
	_road_layer.refresh()
	if sim != null and not _decor.is_empty():
		_stand_update()
	var cached: bool = Settings.get_v("gpu_static") and sim != null
	if cached:
		if _static_layer == null:
			_static_layer = preload("res://scripts/game/static_layer.gd").new()
			_static_layer.setup(self)
			add_child(_static_layer)
		cached = _static_layer.refresh(0.34 * snow)
	if _static_layer != null:
		_static_layer.show_layer(cached)
	if snow > 0.0 and not cached:
		draw_rect(_view_rect().grow(300), Color(0.94, 0.97, 1.0, 0.34 * snow))
	_draw_ground_details()
	_draw_stains(_view_rect().grow(60))
	if sim == null:
		return
	_draw_scorch(_view_rect().grow(60))
	_draw_drops()
	if not cached:
		_draw_decor(_view_rect())
	_draw_flood()
	_perf("ground", _tg)
	var _t0 := Time.get_ticks_usec()
	var vp := get_viewport_rect().size / cam.zoom
	var view := Rect2(cam.position - vp / 2 - Vector2(140, 140), vp + Vector2(280, 280))
	_perf("tiles", _t0)
	_t0 = Time.get_ticks_usec()
	# selection rings under everything standing (a big army is often half off screen: those are left out, and
	# their health bars below)
	var sel_off := {}
	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty():
			continue
		var col := Color(0.4, 1, 0.4) if e["owner"] == my_slot else (Color(1, 1, 0.6) if e["owner"] < 0 \
			else (Color(1, 0.4, 0.4) if sim.is_enemy(my_slot, e["owner"]) else Color(0.45, 0.75, 1.0)))
		if e["k"] == "u":
			var up := unit_screen(e)
			if not view.has_point(up):
				sel_off[id] = true
			elif not in_kiln(e):
				_ellipse(up, 9, col)
		else:
			var n := sim.size_of(e)
			var pts := PackedVector2Array([iso(e["tx"], e["ty"]), iso(e["tx"] + n, e["ty"]), iso(e["tx"] + n, e["ty"] + n), iso(e["tx"], e["ty"] + n), iso(e["tx"], e["ty"])])
			draw_polyline(pts, col, 1.0)

	# hover highlight (SEL-1): what a click would select; while dragging a box, the units it will take
	if dragging and placing == "":
		var br := Rect2(drag_start, mouse_world() - drag_start).abs()
		if br.size.length() >= 6:
			for id in box_units(br):
				if not id in selected:
					_ellipse(unit_screen(sim.ents[id]), 9, Color(1, 1, 1, 0.75))
	elif hover_id != 0 and not hover_id in selected and sim.ents.has(hover_id):
		var he: Dictionary = sim.ents[hover_id]
		var hc := Color(1, 1, 1, 0.8) if he.owner == my_slot else Color(1, 1, 1, 0.45)
		if he.k == "u":
			_ellipse(unit_screen(he), 9, hc)
			_ellipse(unit_screen(he), 10.5, Color(hc.r, hc.g, hc.b, hc.a * 0.4))
		elif he.k == "b":
			var n := sim.size_of(he)
			draw_polyline(PackedVector2Array([iso(he.tx, he.ty), iso(he.tx + n, he.ty), iso(he.tx + n, he.ty + n), iso(he.tx, he.ty + n), iso(he.tx, he.ty)]), hc, 1.0)

	# looked up once a frame rather than once per unit
	_f_anim = Settings.get_v("unit_animations")
	# (the tiled "classic" ground can't turn: with the view turned the natural ground stands in)
	var natural := int(Settings.get_v("ground_style")) == 0 or view_angle != 0.0
	if ground != null:
		ground.visible = natural
		ground.set_turning(is_turning())
		if natural:
			ground.update_worn()      # (does nothing until a building comes or goes)
	if terrain_layer != null:
		terrain_layer.visible = not natural
	if water_layer != null:
		water_layer.visible = view_angle == 0.0
	_f_shadows = int(Settings.get_v("shadow_quality"))
	_fx = int(Settings.get_v("fx_quality"))
	_fxm = [0.0, 0.4, 1.0, 1.6][clampi(_fx, 0, 3)]
	# building/tree shadows still to be made: a few a frame, never a hitch (one a frame while the view
	# turns: each angle shows other pictures, and until its own shadow is made a thing borrows one)
	_bakes_left = 1 if is_turning() else 3
	if warming:
		_bakes_left = 20            # (behind the cover: scripts/game/warm_up.gd)
	if (_f_shadows >= 3) != (_cast_soft == 1):
		_cast.clear()
		_cast_soft = 1 if _f_shadows >= 3 else 0
	var tf := CanvasItem.TEXTURE_FILTER_LINEAR if int(Settings.get_v("pixel_filter")) == 1 else CanvasItem.TEXTURE_FILTER_NEAREST
	if texture_filter != tf:
		texture_filter = tf
	# zoomed out: leave out details too small to notice (how far out depends on the "Small details" option)
	_lod = zoom_level < [1.5, 0.9, 0.0][clampi(int(Settings.get_v("detail_level")), 0, 2)]
	if _rc_angle != view_angle:
		_rc.clear()                 # (the view turned: everything sits somewhere else on screen)
		_rc_angle = view_angle
	_f_blood = Settings.get_v("blood")
	var gpu := _gu_prepare()
	_sel_set.clear()
	for sid in selected:
		_sel_set[sid] = true
	var keys := PackedInt64Array()
	var big := view.grow(200)
	# ("gpu_statics": trees, rocks and bushes come from cached band meshes; only the others are looked up)
	# (also while the view turns: the shader places them for the angle of the moment, see game_static.gd)
	var gs: bool = gpu and Settings.get_v("gpu_statics") and _gs_prepare(big)
	_gs_oldb.clear()
	_perf("find:prep", _t0)      # (diagnostic: ent:find up to here, the band meshes' upkeep included)
	# what's on screen: on a big map it's cheaper to look up the tiles in view than to check every tree
	var cand: Array = sim.order
	var c0: Vector2 = world_to_tile(big.position)
	var c1: Vector2 = world_to_tile(big.position + Vector2(big.size.x, 0))
	var c2: Vector2 = world_to_tile(big.end)
	var c3: Vector2 = world_to_tile(big.position + Vector2(0, big.size.y))
	var x0 := clampi(floori(minf(minf(c0.x, c1.x), minf(c2.x, c3.x))) - 2, 0, sim.N - 1)
	var x1 := clampi(ceili(maxf(maxf(c0.x, c1.x), maxf(c2.x, c3.x))) + 2, 0, sim.N - 1)
	var y0 := clampi(floori(minf(minf(c0.y, c1.y), minf(c2.y, c3.y))) - 2, 0, sim.N - 1)
	var y1 := clampi(ceili(maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y))) + 2, 0, sim.N - 1)
	# buildings, resources and units straight from the game's 8x8-tile buckets for the area in view:
	# a couple of hundred buckets instead of reading every tile (which cost a lot when zoomed out)
	cand = []
	var cellf := float(Sim.CELL)
	var gx0 := floori(x0 / cellf) - 1
	var gx1 := floori(x1 / cellf) + 1
	var gy0 := floori(y0 / cellf) - 1
	var gy1 := floori(y1 / cellf) + 1
	var rgrids: Array = sim._rgrid.values()
	for gy in range(gy0, gy1 + 1):
		for gx in range(gx0, gx1 + 1):
			var key := Vector2i(gx, gy)
			# ("gpu_statics": the special ones come in _gs_special; a bucket not filled yet, the old way)
			var old: bool = not gs or not _gs_cell.has(key)
			var bl = sim._bgrid.get(key) if old else null
			if bl:
				cand.append_array(bl)
				if gs:
					for bid in bl:
						_gs_oldb[bid] = true
			for rg in (rgrids if old else []):
				var rl = rg.get(key)
				if rl:
					# trees, rocks and bushes never move or change: where each goes on screen is kept
					# (until the view turns), so finding them is one lookup and a point test each
					for rid in rl:
						var rc = _rc.get(rid)
						if rc == null:
							rc = _rc_make(rid)
						if rc.is_empty():
							cand.append(rid)          # (animals, fish, clay pits: the full way)
						elif big.has_point(rc[1]):
							keys.append(rc[0])
			if not gpu:
				var ul = sim._grid.get(key)
				if ul:
					cand.append_array(ul)
	if gpu:
		cand.append_array(_gu_special)      # ("gpu_units": the plain ones are in the band meshes)
	if gs:
		cand.append_array(_gs_special)      # ("gpu_statics": the cached ones are in the band meshes)
	var fog := vision != null and not vision.reveal_all
	var all_ents: Dictionary = sim.ents
	var mf := float(Sim.M)
	var f_turned := _vsin != 0.0 or _vcos != 1.0
	var f_mid := sim.N * 0.5
	var friends: Array = []
	if fog:
		for pl in sim.players:
			friends.append(vision.is_friend(pl.slot))
	_fish_layer.clear(view_angle)
	for id in cand:
		var e = all_ents.get(id)
		if e == null:
			continue
		if e["k"] == "u":
			# (units are most of what there is to find: their sums are done here, not through helpers)
			if fog and not (e["owner"] >= 0 and friends[e["owner"]]) and not vision.can_see(e):
				continue
			var ux: float = e["x"] / mf
			var uy: float = e["y"] / mf
			if f_turned:
				var dx := ux - f_mid
				var dy := uy - f_mid
				ux = f_mid + dx * _vcos - dy * _vsin
				uy = f_mid + dx * _vsin + dy * _vcos
			if not big.has_point(Vector2((ux - uy) * HALF_W, (ux + uy) * HALF_H)):
				continue
			keys.append(((int(floor((ux + uy) * 256.0)) + 0x40000000) << 32) | int(id))
			continue
		# enemies you can't see right now (in the fog) aren't drawn
		if fog and e["k"] != "r" and not vision.can_see(e):
			continue
		var depth: float
		if e["k"] == "u":
			pass
		else:
			var n := sim.size_of(e)
			if not big.has_point(iso(e["tx"] + n * 0.5, e["ty"] + n * 0.5)):
				continue
			if e["k"] == "r" and _fish_types.has(e["type"]):
				_draw_fish(e)         # (with the water, under everything)
				continue
			depth = dsum(e["tx"] + n * 0.5, e["ty"] + n * 0.5)
			if e.has("ax"):
				depth = dsum(float(e["ax"]) / Sim.M, float(e["ay"]) / Sim.M)   # a charging animal: where it is now
			elif e["k"] == "b" and sim.bdef(e).get("bridge", false):
				depth = dsum(e["tx"] + 0.5, e["ty"] + 0.5) - BRIDGE_BACK      # a bridge is walked on: drawn under whoever's crossing
		# depth and id packed into one number (depth in 1/256 tile steps, then id): sorted natively,
		# with no little arrays made and no script comparisons, every frame
		keys.append(((int(floor(depth * 256.0)) + 0x40000000) << 32) | int(id))
	_perf("ent:find", _t0)
	var _ts := Time.get_ticks_usec()
	keys.sort()
	_perf("ent:sort", _ts)
	_ts = Time.get_ticks_usec()
	# shadows first, so no shadow ever falls across a sprite drawn before it
	# (a thing can sit in two of the grid's buckets for a moment: after sorting the two are side by
	# side, and the second is skipped)
	var last := -1
	if _f_shadows >= 2 and not _lod:
		if gs:
			for mt in _gs_shadows:
				draw_multimesh(mt[0], mt[1])
		for kk in keys:
			if kk == last:
				continue
			last = kk
			var e: Dictionary = sim.ents[kk & 0xffffffff]
			if e["k"] != "u" and not (gs and e["k"] == "b" and not _gs_oldb.has(kk & 0xffffffff)):     # ("gpu_statics": buildings' are in the meshes)
				_draw_static(e, view, true)
	_perf("draw:shadows", _ts)
	var _t1 := Time.get_ticks_usec()
	var _tu := 0
	# units: where each stands on screen and which way it faces is worked out once, here, and their
	# ground shadows and dust go down now, all together (one batch each for the graphics card, instead
	# of a shadow, two dust puffs and a sprite taking turns unit after unit)
	_units_under(keys, view)
	if gpu and _f_shadows >= 1 and _gu_shadow_n > 0:
		draw_multimesh(_gu_shadow_mm, _shadow_tex())
	if gpu and _gu_dust_n > 0 and _fx >= 3:
		draw_multimesh(_gu_dust_mm, _dot_tex())
	_tu = Time.get_ticks_usec() - _t1
	var bi := 0
	var nb := _gu_bands.size() if gpu else 0
	var si := 0
	var ns := _gs_bands.size() if gs else 0
	var ui := -1
	last = -1
	# the scenery standing near walls and bridges (nearly always none): taken in turn with the sorted things
	var stk := _stand_list(x0, x1, y0, y1)
	var sti := 0
	var nst := stk.size()
	for kk in keys:
		if kk == last:
			continue
		last = kk
		while sti < nst and stk[sti] < kk:
			var bs := _bands_to((stk[sti] >> 32) - 0x40000000, bi, si, nb, ns, view)
			bi = bs.x
			si = bs.y
			_draw_standing(stk[sti] & 0xffffffff)
			sti += 1
		var id := kk & 0xffffffff
		var e: Dictionary = sim.ents[id]
		if gs:
			# the cached bands (units' and statics') standing further back than this thing, in their order
			# (a band of units before the statics' band at the same threshold)
			var kd0 := (kk >> 32) - 0x40000000
			while true:
				var ub: bool = bi < nb and _gu_bands[bi][0] <= kd0
				var sb: bool = si < ns and _gs_bands[si][0] <= kd0
				if ub and (not sb or _gu_bands[bi][0] <= _gs_bands[si][0]):
					_gu_emit(bi, view)
					bi += 1
				elif sb:
					_gs_emit(si, view)
					si += 1
				else:
					break
		if e["k"] == "u":
			ui += 1
			var up: Vector2 = _u_pos[ui]
			if up.x == INF:
				continue          # (off screen, or inside a kiln)
			var _t2 := Time.get_ticks_usec()
			_draw_unit(e, up, _u_face[ui] - 1)
			_tu += Time.get_ticks_usec() - _t2
			continue
		if bi < nb:
			# the band meshes of plain units standing further back than this thing
			var kd := (kk >> 32) - 0x40000000
			while bi < nb and _gu_bands[bi][0] <= kd:
				_gu_emit(bi, view)
				bi += 1
		if e["k"] == "r":
			var rc = _rc.get(id)
			if rc != null and not rc.is_empty():
				draw_texture_rect_region(_ratlas, rc[3], rc[2])     # a tree, rock or bush: straight from the cache
			else:
				_draw_static(e, view)
		else:
			_draw_static(e, view)
	while sti < nst:
		var bs := _bands_to((stk[sti] >> 32) - 0x40000000, bi, si, nb, ns, view)
		bi = bs.x
		si = bs.y
		_draw_standing(stk[sti] & 0xffffffff)
		sti += 1
	while bi < nb or si < ns:
		if bi < nb and (si >= ns or _gu_bands[bi][0] <= _gs_bands[si][0]):
			_gu_emit(bi, view)
			bi += 1
		else:
			_gs_emit(si, view)
			si += 1
	perf_us["draw:units"] = perf_us.get("draw:units", 0) + _tu
	perf_us["draw:static"] = perf_us.get("draw:static", 0) + Time.get_ticks_usec() - _t1 - _tu
	_draw_sparks()
	_perf("ent:draw", _ts)
	if gpu and _gu_bar_n > 0:
		draw_multimesh(_gu_bar_mm, _gu_white())     # ("gpu_units": the hurt plain units' health bars)
	_units_over()
	_perf("entities", _t0)
	_t0 = Time.get_ticks_usec()
	# arrows / stones (all in one go: a line drawn on its own is an order of its own to the graphics
	# card, and a battle has hundreds in the air)
	var shot_pts := PackedVector2Array()
	var shot_cols := PackedColorArray()
	var now_f := tick_f()
	var trail := Color(1, 1, 1, 0.25)
	var shaft := Color(0.25, 0.18, 0.12)
	for s in sim.shots:
		var age: float = (now_f - s[2]) / 4.0
		if age > 1.0:
			continue
		var a := iso(s[0].x / float(Sim.M), s[0].y / float(Sim.M)) + Vector2(0, -14)
		var b := iso(s[1].x / float(Sim.M), s[1].y / float(Sim.M)) + Vector2(0, -10)
		var p := a.lerp(b, age) + Vector2(0, -sin(age * PI) * 14)
		if not view.has_point(p):
			continue
		var dir := (b - a).normalized() * 4
		if _fx >= 3:
			shot_pts.append(p - dir * 4.0)
			shot_pts.append(p - dir)
			shot_cols.append(trail)
		shot_pts.append(p - dir)
		shot_pts.append(p + dir)
		shot_cols.append(shaft)
	if not shot_pts.is_empty():
		_thick_lines(self, shot_pts, shot_cols, 1.0)

	_draw_disaster_world(view)
	_draw_life(view)

	# fog of war: drawn by its own child node on top of all this (scripts/game/fog_layer.gd), so it can be
	# smoothed without smoothing the pixel art

	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e["k"] == "b" and e["done"] and sim.stat(e, "attack", 0) > 0 and selected.size() <= 12:
			var n := sim.size_of(e)
			_range_ring(Vector2(e["tx"] + n / 2.0, e["ty"] + n / 2.0), sim.stat(e, "range", 5), Mods.team_color(e["owner"]))
	for id in selected:
		if sel_off.has(id):
			continue
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e["k"] != "r" and e["owner"] >= 0:
			_hp_bar(e)
	_draw_spawn_points()

	# placement ghost
	if placing != "" and Mods.data.buildings[placing].get("line", false):
		_draw_wall_ghost()
	elif placing != "":
		var d: Dictionary = Mods.data.buildings[placing]
		var n := int(d.get("size", 1))
		var pt := _placement_tile()
		var ok := sim.can_place(my_slot, placing, pt.x, pt.y)
		var farm := d.has("resource")
		var here := sim.soil_of_area(pt.x, pt.y, n) if farm else 0
		var ppath: String = d.sprites[2]
		var gt: Array = []
		if int(d.get("span", 1)) > 1:
			gt = sim.gate_tiles(my_slot, placing, pt.x, pt.y, place_rot & 1)
			if gt.size() < 2:
				gt = sim.gate_tiles(my_slot, placing, pt.x, pt.y, 1 - (place_rot & 1))
		if gt.size() == 2:
			var gtex := Mods.team_tex(civ_art(my_slot, str(d.wide_sprites[2]) % (0 if gt[1].x != gt[0].x else 1)), Mods.team_color(my_slot))
			if gtex:
				draw_texture(gtex, sprite_pos(gt[0].x, gt[0].y, 2, gtex), Color(1, 1, 1, 0.6))
			for t in gt:
				var cell := PackedVector2Array([iso(t.x, t.y), iso(t.x + 1, t.y), iso(t.x + 1, t.y + 1), iso(t.x, t.y + 1)])
				draw_colored_polygon(cell, Color(0.2, 1, 0.2, 0.25))
		elif d.has("connect_sprites"):
			ppath = str(d.connect_sprites[2]) % wall_mask(pt.x, pt.y, my_slot)
		if farm and d.has("soil_sprites"):
			var ss: Array = d.soil_sprites
			ppath = ss[clampi(here * ss.size() / 101, 0, ss.size() - 1)]
		var pflip := false
		ppath = civ_art(my_slot, ppath)
		if not d.has("connect_sprites") and not farm and not d.get("flat", false) and not d.get("bridge", false):
			var pv := view_art(ppath, (place_rot if can_rotate(placing) else 0) * (VIEW_ANGLES / 4) + _va)
			ppath = pv[0]
			pflip = pv[1]
		elif farm and d.get("flat", false):
			pflip = place_rot == 1 and can_rotate(placing)      # (as it will lie: _flip_of)
		var tex := Mods.team_tex(ppath, Mods.team_color(my_slot))
		if tex and row_anchor.x >= 0 and d.get("drag_row", false):
			# dragging out a row: a see-through house on every spot (red where it can't go or can't be paid for)
			var plan := row_plan()
			for i in plan[0].size():
				var rt: Vector2i = plan[0][i]
				var good: bool = plan[2][i]
				var foot := PackedVector2Array([iso(rt.x, rt.y), iso(rt.x + n, rt.y), iso(rt.x + n, rt.y + n), iso(rt.x, rt.y + n)])
				draw_colored_polygon(foot, Color(0.2, 1, 0.2, 0.25) if good else Color(1, 0.2, 0.2, 0.3))
				_draw_tex(tex, sprite_pos(rt.x, rt.y, n, tex), pflip, Color(1, 1, 1, 0.6) if good else Color(1, 0.3, 0.3, 0.5))
		elif tex and gt.size() < 2:
			var gcol := Color(1, 1, 1, 0.6) if ok else Color(1, 0.3, 0.3, 0.6)
			var flip := pflip
			var spin := clampf((Time.get_ticks_msec() / 1000.0 - _rot_t) / 0.22, 0.0, 1.0)
			if farm and view_angle != 0.0 and d.get("flat", false):
				_draw_field(ppath, tex, sprite_pos(pt.x, pt.y, n, tex), iso(pt.x + n * 0.5, pt.y + n * 0.5), flip, my_slot, gcol)
			elif spin < 1.0:
				# just turned: the ghost swings round (narrows to an edge, then opens out the other way)
				var sx := absf(cos(spin * PI))
				var sp := sprite_pos(pt.x, pt.y, n, tex)
				var mid := sp + Vector2(tex.get_width() / 2.0, 0)
				draw_set_transform(mid, 0, Vector2(maxf(sx, 0.05), 1))
				_draw_tex(tex, Vector2(-tex.get_width() / 2.0, 0), flip, gcol)
				draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
			else:
				_draw_tex(tex, sprite_pos(pt.x, pt.y, n, tex), flip, gcol)
		# tile grid around the cursor, only while placing
		var gr := 9 if farm else 7
		for gy in range(pt.y - gr, pt.y + n + gr):
			for gx in range(pt.x - gr, pt.x + n + gr):
				if not sim.inb(gx, gy):
					continue
				var dd := maxi(maxi(pt.x - gx, gx - (pt.x + n - 1)), maxi(pt.y - gy, gy - (pt.y + n - 1)))
				var a := clampf(0.35 - dd * 0.045, 0.0, 0.35)
				if a <= 0.0:
					continue
				var blocked: bool = sim.terrain[sim.idx(gx, gy)] == 3 or sim.occ[sim.idx(gx, gy)] != 0
				var cell := PackedVector2Array([iso(gx, gy), iso(gx + 1, gy), iso(gx + 1, gy + 1), iso(gx, gy + 1), iso(gx, gy)])
				if farm and not blocked:
					# soil map: red = poor, yellow = average, green = rich
					draw_colored_polygon(cell, soil_color(sim.soil[sim.idx(gx, gy)], a * 1.4))
				if blocked:
					draw_colored_polygon(cell, Color(1, 0.3, 0.2, a * 0.5))
				draw_polyline(cell, Color(1, 1, 1, a), 1.0)
		var pts := PackedVector2Array([iso(pt.x, pt.y), iso(pt.x + n, pt.y), iso(pt.x + n, pt.y + n), iso(pt.x, pt.y + n)])
		draw_colored_polygon(pts, Color(0.2, 1, 0.2, 0.25) if ok else Color(1, 0.2, 0.2, 0.3))
		if d.get("needs_ruin", false):
			_draw_ruin_targets(pt)
		if float(d.get("attack", 0)) > 0:
			_range_ring(Vector2(pt.x + n / 2.0, pt.y + n / 2.0), sim.pstat(my_slot, "building:" + placing, "range", float(d.get("range", 5))), Mods.team_color(my_slot))

	var now := Time.get_ticks_msec()
	click_marks = click_marks.filter(func(c): return now - c[1] < 500)
	for c in click_marks:
		var k: float = 1.0 - (now - c[1]) / 500.0
		_ellipse(c[0], 4 + 6 * k, Color(1, 1, 0.5, k))

	_perf("rest", _t0)
	if dragging:
		var r := Rect2(drag_start, mouse_world() - drag_start).abs()
		if r.size.length() > 6:
			draw_rect(r, Color(1, 1, 1, 0.12), true)
			draw_rect(r, Color(1, 1, 1, 0.7), false, 1.0)


## Wall preview: every piece of the line from the first click to the cursor, joined up,
## green where it can go and red where it can't.
func _draw_wall_ghost() -> void:
	var d: Dictionary = Mods.data.buildings[placing]
	var plan := wall_plan()
	var tiles: Array = plan[0]
	var extra := {}
	for t in tiles:
		extra[t] = true
	var cost: Dictionary = sim.build_cost(my_slot, placing)
	var res: Dictionary = sim.players[my_slot].res
	var can_n := 1 << 30
	for r in cost:
		if int(cost[r]) > 0:
			can_n = mini(can_n, int(res.get(r, 0)) / int(cost[r]))
	var order := tiles.duplicate()
	order.sort_custom(func(a, b): return a.x + a.y < b.x + b.y if a.x + a.y != b.x + b.y else a.x < b.x)
	var ok_set := {}
	var k := 0
	for t in plan[1]:
		ok_set[t] = k < can_n     # pieces past what you can pay for show red too
		k += 1
	for t in order:
		if not sim.inb(t.x, t.y):
			continue
		var ok: bool = ok_set.get(t, false)
		if d.get("bridge", false) and not ok and sim.terrain[sim.idx(t.x, t.y)] != 3:
			continue      # the banks at either end: nothing to build there
		var mine_already := not sim.wall_piece_at(my_slot, t.x, t.y).is_empty()
		var pts := PackedVector2Array([iso(t.x, t.y), iso(t.x + 1, t.y), iso(t.x + 1, t.y + 1), iso(t.x, t.y + 1)])
		draw_colored_polygon(pts, Color(0.2, 1, 0.2, 0.3) if ok or mine_already else Color(1, 0.2, 0.2, 0.35))
		if mine_already:
			continue
		if d.get("bridge", false):
			# a bridge piece, turned the way the span runs; only the water part gets built
			if not ok:
				continue
			var btex := Mods.tex(str(d.sprites[2]))
			var along_y: bool = tiles.size() > 1 and (tiles[0] as Vector2i).x == (tiles[tiles.size() - 1] as Vector2i).x
			var gflip: bool = _span_dir({"k": "b", "tx": t.x, "ty": t.y, "rot": 1 if along_y else 0})[1]
			if btex:
				_draw_tex(btex, iso(t.x + 0.5, t.y + 0.5) - Vector2(HALF_W, btex.get_height() - HALF_H), gflip, Color(0.75, 1, 0.75, 0.75))
			continue
		var tex := Mods.team_tex(civ_art(my_slot, str(d.connect_sprites[2]) % wall_mask(t.x, t.y, my_slot, extra)), Mods.team_color(my_slot))
		if tex:
			draw_texture(tex, iso(t.x + 0.5, t.y + 0.5) - Vector2(HALF_W, tex.get_height() - HALF_H),
				Color(0.75, 1, 0.75, 0.7) if ok else Color(1, 0.35, 0.3, 0.6))
	if wall_anchor.x >= 0:
		_ellipse(iso(wall_anchor.x + 0.5, wall_anchor.y + 0.5), 10, Color(1, 1, 0.5, 0.9))


## Where a tower's roof is in its image: [row of the roof's left/right corners, half its width, how far
## the archers stand sunk behind the parapet]. Worked out from the picture unless the building says.
func _roof_of(t: Texture2D, d: Dictionary) -> Array:
	if d.has("lookout"):
		return [float(d.lookout.side_row), float(d.lookout.half_w), float(d.lookout.get("sink", 12))]
	if _roof_cache.has(t):
		return _roof_cache[t]
	var out := [30.0, 18.0, 12.0]
	var img := _img_of(t)
	if img:
		var w := img.get_width()
		var cx := w / 2
		# half the width of the tower's shaft, measured a little above the ground
		var y0 := int(img.get_height() - w / (2.0 * HALF_W) * 2 * HALF_H - 10)   # just above the ground apron
		var hw := 0
		while cx + hw + 1 < w and img.get_pixel(cx + hw + 1, y0).a > 0.5:
			hw += 1
		var side := img.get_height()
		for x in [cx - hw + 2, cx + hw - 2]:
			for y in img.get_height():
				if img.get_pixel(x, y).a > 0.5:
					side = mini(side, y)
					break
		out = [float(side) + 2.0, float(hw), 12.0]
	_roof_cache[t] = out
	return out


func _draw_garrison(e: Dictionary, tower_tex: Texture2D, img_pos: Vector2) -> void:
	var g: Array = e["garrison"]
	var roof := _roof_of(tower_tex, sim.bdef(e))
	var side_row: float = roof[0]
	var hw: float = roof[1]
	var sink: float = roof[2]
	var cx := tower_tex.get_width() / 2.0
	# the front edge of the roof: a V, lowest in the middle (iso slope 1/2)
	var front := func(dx: float) -> float: return side_row + (hw - absf(dx)) * 0.5
	# two at the back, two at the front, back ones drawn first
	var spots := [[-0.62, -0.05], [0.62, -0.05], [-0.22, 0.18], [0.22, 0.18]]
	for i in g.size():
		var u: Dictionary = g[i]
		var sp: Array = spots[i % spots.size()]
		var d: Dictionary = sim.udef(u)
		var tex := Mods.team_tex_slot(civ_art(u["owner"], d.get("sprite", "")), u["owner"])
		if tex == null:
			continue
		var frames := maxi(1, int(d.get("frames", 5)))
		var fw := tex.get_width() / frames
		var fh := tex.get_height() / maxi(1, int(d.get("rows", 1)))
		var f := 3 if sim.tick - int(u.get("act_tick", -100)) < 4 else 0
		f = mini(f, frames - 1)
		var dx: float = sp[0] * hw
		var feet := Vector2(img_pos.x + cx + dx, img_pos.y + side_row + sp[1] * hw + sink)
		var region := Rect2(f * fw, 0, fw, fh)
		if _tower_face(g, i) < 0:
			# from the mirrored sheet (no transform switch, which breaks up the sprite batch)
			var mregion := Rect2(tex.get_width() - (f + 1) * fw, 0, fw, fh)
			draw_texture_rect_region(_flipped(tex), Rect2(feet.x - fw / 2.0, feet.y - fh, fw, fh), mregion)
		else:
			draw_texture_rect_region(tex, Rect2(feet.x - fw / 2.0, feet.y - fh, fw, fh), region)
	# the lookout's roof and the front battlements, drawn back over the archers (their heads under the
	# eave, their legs behind the parapet): one picture cut from the tower once, then a single draw
	var front_tex := _tower_front(tower_tex, sim.bdef(e), front, cx, hw, sink)
	if front_tex:
		draw_texture(front_tex, img_pos, team_mod(e["owner"]))


func _tower_front(tower_tex: Texture2D, bd: Dictionary, front: Callable, cx: float, hw: float, sink: float) -> Texture2D:
	var key := tower_tex.get_instance_id()
	if _front_cache.has(key):
		return _front_cache[key]
	var src := _img_of(tower_tex)
	if src == null:
		_front_cache[key] = null
		return null
	if src.is_compressed():
		src.decompress()
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var copy := func(x: int, y0: float, hgt: float) -> void:
		if x < 0 or x >= w:
			return
		var a := maxi(0, int(floor(y0)))
		var b := mini(h, int(floor(y0 + hgt)))
		if b > a:
			out.blit_rect(src, Rect2i(x, a, 1, b - a), Vector2i(x, a))
	var look: Dictionary = bd.get("lookout", {})
	if look.has("eave_row"):
		var er := float(look.eave_row)
		var ehw := float(look.eave_half_w)
		for x in range(int(cx - ehw - 1), int(cx + ehw + 2)):
			copy.call(x, er + (ehw - absf(x + 0.5 - cx)) * 0.5 - 16.0, 18.0)
	for x in range(int(cx - hw - 1), int(cx + hw + 1) + 1):
		copy.call(x, float(front.call(x + 0.5 - cx)) - 4.0, sink + 26.0)
	var t := ImageTexture.create_from_image(out)
	_front_cache[key] = t
	return t


## While placing an Outpost: every free ruin gets a yellow ring of ground where an outpost can go;
## the one this spot would claim is outlined brighter.
func _draw_ruin_targets(pt: Vector2i) -> void:
	var reach := int(Mods.data.game.get("ruins", {}).get("claim_range", 2))
	var target := sim.ruin_for_outpost(pt.x, pt.y)
	for id in sim.ruins:
		var r: Dictionary = sim.ents.get(id, {})
		if r.is_empty() or not sim.ent(int(r.get("site", 0))).is_empty():
			continue
		var n := sim.size_of(r)
		var a := Vector2(r.tx - reach, r.ty - reach)
		var b := Vector2(r.tx + n + reach, r.ty + n + reach)
		var pts := PackedVector2Array([iso(a.x, a.y), iso(b.x, a.y), iso(b.x, b.y), iso(a.x, b.y), iso(a.x, a.y)])
		var hot: bool = not target.is_empty() and target.id == r.id
		draw_colored_polygon(pts.slice(0, 4), Color(1, 0.9, 0.3, 0.16 if hot else 0.07))
		draw_polyline(pts, Color(1, 0.9, 0.3, 0.95 if hot else 0.45), 2.0 if hot else 1.0)


## Smoke curling up from a heated home in winter.
func _draw_smoke(e: Dictionary) -> void:
	var top := _building_top(e) + Vector2(6, 4)
	var t: float = Time.get_ticks_msec() / 1000.0 + float(e["id"]) * 0.61
	var puffs: int = [0, 2, 4, 6][clampi(_fx, 0, 3)]
	for k in puffs:
		var ph := fmod(t * 0.45 + k / float(puffs), 1.0)
		var p := top + Vector2(sin(ph * 5.0 + e["id"]) * 3.0 + ph * 8.0, -ph * 26.0)
		_disc(p, 2.0 + ph * 4.0, Color(0.78, 0.78, 0.8, 0.5 * (1.0 - ph)))


## A kiln firing bricks: flames flickering in its mouth and licking out of the chimney, sparks, and thick
## smoke rolling up. (The mouth is only where the picture has it with the view unturned.)
func _draw_kiln_fire(e: Dictionary, at: Vector2, tex: Texture2D) -> void:
	var t: float = Time.get_ticks_msec() / 1000.0 + float(e["id"]) * 0.37
	var w := float(tex.get_width())
	var h := float(tex.get_height())
	var top := at + Vector2(w * 0.515, h * 0.33)
	if view_angle == 0.0:
		var mouth := at + Vector2(w * 0.365, h * 0.8)
		var fl := 0.75 + 0.25 * sin(t * 13.0) * sin(t * 7.3)
		_disc(mouth, 9.0, Color(1.0, 0.55, 0.15, 0.16 * fl))
		_disc(mouth, 5.0 * fl, Color(1.0, 0.5, 0.1, 0.8))
		_disc(mouth + Vector2(sin(t * 9.0) * 1.2, -1.0), 3.0 * fl, Color(1.0, 0.85, 0.3, 0.9))
		for k in 3:
			var ph := fmod(t * 1.7 + k * 0.33, 1.0)
			_disc(mouth + Vector2(sin(k * 2.1 + t * 5.0) * 3.0, -2.0 - ph * 9.0), 2.2 * (1.0 - ph), Color(1.0, 0.6 + 0.3 * ph, 0.15, 0.85 * (1.0 - ph)))
	# smoke, darker and thicker than a hearth's, drifting off to one side
	var puffs: int = [0, 4, 7, 10][clampi(_fx, 0, 3)]
	for k in puffs:
		var ph := fmod(t * 0.38 + k / float(puffs), 1.0)
		var p := top + Vector2(sin(ph * 6.0 + k) * 3.0 + ph * ph * 16.0, -ph * 38.0)
		var g := 0.32 + 0.3 * ph
		_disc(p, 2.5 + ph * 6.5, Color(g, g, g * 1.03, 0.62 * (1.0 - ph)))
	# flames out of the chimney, and sparks
	for k in 3:
		var ph := fmod(t * 2.3 + k * 0.37, 1.0)
		_disc(top + Vector2(sin(k * 1.9 + t * 6.0) * 2.0, 1.0 - ph * 8.0), 2.6 * (1.0 - ph), Color(1.0, 0.55 + 0.35 * ph, 0.12, 0.9 * (1.0 - ph)))
	if _fx >= 2:
		for k in 4:
			var ph := fmod(t * 0.9 + k * 0.25, 1.0)
			_disc(top + Vector2(sin(k * 3.3 + ph * 5.0) * 7.0 * ph, -4.0 - ph * 24.0), 0.8, Color(1.0, 0.8, 0.35, 1.0 - ph))


## A claimed ruin flies a small flag in its holder's colour.
func _draw_claim_flag(e: Dictionary) -> void:
	var base := iso(e["tx"] + 0.35, e["ty"] + 0.35)
	var col := Mods.team_color(int(e["claim"]))
	draw_line(base, base + Vector2(0, -30), Color8(70, 48, 30), 2.0)
	draw_colored_polygon(PackedVector2Array([base + Vector2(1, -30), base + Vector2(14, -26), base + Vector2(1, -21)]), col)
	draw_polyline(PackedVector2Array([base + Vector2(1, -30), base + Vector2(14, -26), base + Vector2(1, -21)]), Color8(40, 26, 16), 1.0)


## The ground a tower can shoot over: a circle on the map (an ellipse on screen), lightly filled.
## Spawn points: the flag of each selected building of ours, with a dotted line from the building.
func _draw_spawn_points() -> void:
	var flag := Mods.team_tex("res://mods/core/sprites/ui/rally_flag.png", Mods.team_color(my_slot))
	var shown := 0
	for id in selected:
		var b: Dictionary = sim.ents.get(id, {})
		if b.is_empty() or b["k"] != "b" or b["owner"] != my_slot or not sim.bdef(b).has("trains"):
			continue
		var r: Vector2i = b.get("rally", Vector2i(-1, -1))
		if r.x < 0 or shown >= 12:
			continue
		shown += 1
		var n := sim.size_of(b)
		_dotted(iso(b["tx"] + n / 2.0, b["ty"] + n / 2.0), iso(r.x + 0.5, r.y + 0.5), Color(1, 1, 0.85, 0.75))
		_flag_at(flag, iso(r.x + 0.5, r.y + 0.5), 1.0)


func _flag_at(flag: Texture2D, foot: Vector2, alpha: float) -> void:
	if flag:
		draw_texture(flag, foot - Vector2(4, 28), Color(1, 1, 1, alpha))


func _dotted(a: Vector2, b: Vector2, col: Color) -> void:
	var len := a.distance_to(b)
	var steps := int(len / 6.0)
	for i in range(1, steps):
		var p := a.lerp(b, float(i) / steps)
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), col)


func _range_ring(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in 64:
		var a := TAU * k / 64.0
		pts.append(iso(c.x + cos(a) * r, c.y + sin(a) * r))
	draw_colored_polygon(pts, Color(col.r, col.g, col.b, 0.10))
	pts.append(pts[0])
	draw_polyline(pts, Color(1, 1, 1, 0.75), 2.0)
	draw_polyline(pts, Color(col.r, col.g, col.b, 0.9), 1.0)


func _ellipse(c: Vector2, r: float, col: Color) -> void:
	draw_set_transform(c, 0, Vector2(1, 0.5))
	draw_arc(Vector2.ZERO, r, 0, TAU, 24, col, 1.5)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
