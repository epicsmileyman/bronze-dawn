extends "res://scripts/game/game_input.gd"
## Part 5: drawing the world (ground, units, buildings, walls, gates, bridges), their pictures and shadows.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.


func _perf(key: String, t0: int) -> void:
	perf_us[key] = perf_us.get(key, 0) + Time.get_ticks_usec() - t0


func _draw() -> void:
	_f_ground = Settings.get_v("ground_details")
	_ground_min_zoom = [1.2, 0.8, 0.45][clampi(int(Settings.get_v("detail_level")), 0, 2)]
	# winter: a layer of snow over the land (and ice on the water), easing in and out with the season
	var snow := snow_amount()
	# ("gpu_static": snow tint, roads and scenery come from cached layers under the world, unless turning
	# or while the chunks on screen are still being redrawn after a change of season, zoom or angle)
	var _tg := Time.get_ticks_usec()
	var cached: bool = Settings.get_v("gpu_static") and sim != null and not is_turning()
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
	if not cached:
		_draw_roads(_view_rect().grow(80))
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
	# selection rings under everything standing
	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty():
			continue
		var col := Color(0.4, 1, 0.4) if e["owner"] == my_slot else (Color(1, 1, 0.6) if e["owner"] < 0 \
			else (Color(1, 0.4, 0.4) if sim.is_enemy(my_slot, e["owner"]) else Color(0.45, 0.75, 1.0)))
		if e["k"] == "u":
			if not in_kiln(e):
				_ellipse(unit_screen(e), 9, col)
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
		if natural and Engine.get_frames_drawn() % 30 == 0:
			ground.update_worn()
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
	_mhp_cache.clear()
	_sel_set.clear()
	for sid in selected:
		_sel_set[sid] = true
	var keys := PackedInt64Array()
	var big := view.grow(200)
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
			var bl = sim._bgrid.get(key)
			if bl:
				cand.append_array(bl)
			for rg in rgrids:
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
	var fog := vision != null and not vision.reveal_all
	var all_ents: Dictionary = sim.ents
	var mf := float(Sim.M)
	var f_turned := _vsin != 0.0 or _vcos != 1.0
	var f_mid := sim.N * 0.5
	var friends: Array = []
	if fog:
		for pl in sim.players:
			friends.append(vision.is_friend(pl.slot))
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
			depth = dsum(e["tx"] + n * 0.5, e["ty"] + n * 0.5)
			if e.has("ax"):
				depth = dsum(float(e["ax"]) / Sim.M, float(e["ay"]) / Sim.M)   # a charging animal: where it is now
			elif e["k"] == "b" and sim.bdef(e).get("bridge", false):
				depth = dsum(e["tx"] + 0.5, e["ty"] + 0.5) - 1.5      # a bridge is walked on: drawn under whoever's crossing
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
		for kk in keys:
			if kk == last:
				continue
			last = kk
			var e: Dictionary = sim.ents[kk & 0xffffffff]
			if e["k"] != "u":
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
	_tu = Time.get_ticks_usec() - _t1
	var bi := 0
	var nb := _gu_bands.size() if gpu else 0
	var ui := -1
	last = -1
	for kk in keys:
		if kk == last:
			continue
		last = kk
		var id := kk & 0xffffffff
		var e: Dictionary = sim.ents[id]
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
	while bi < nb:
		_gu_emit(bi, view)
		bi += 1
	perf_us["draw:units"] = perf_us.get("draw:units", 0) + _tu
	perf_us["draw:static"] = perf_us.get("draw:static", 0) + Time.get_ticks_usec() - _t1 - _tu
	_draw_sparks()
	_perf("ent:draw", _ts)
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
			if spin < 1.0:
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
		if _face(u) < 0:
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
var _u_pos := PackedVector2Array()           # per unit among this frame's sorted things: its feet on screen (x = INF: skip)
var _u_face := PackedByteArray()             # ...and facing + 1 (0 = left, 2 = right)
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
			if pp != null:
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
		if act == "fish" and rows.has("hunt"):
			row = int(rows["hunt"])         # holding the rod out (the spear-raised pose)
			f = 0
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


## A unit's full health: the same for every unit of a type and owner, so worked out once a frame.
func _max_hp_of(e: Dictionary) -> int:
	var k: int = e["owner"] * 1000003 + hash(e["type"])
	var v = _mhp_cache.get(k)
	if v == null:
		v = sim.max_hp(e)
		_mhp_cache[k] = v
	return v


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
	var sz := clampf(snappedf(size, 0.1), 0.3, 2.0)
	var key := Vector2i(posmod(seed, 8), int(round(sz * 10)))
	var t: Texture2D = _pool_cache.get(key)
	if t == null:
		t = _bake_pool(key.x, sz)
		_pool_cache[key] = t
	var cc := Vector2(floorf(c.x / 2.0) * 2.0, floorf(c.y / 2.0) * 2.0)
	draw_texture(t, cc - t.get_size() / 2.0, Color(1, 1, 1, alpha))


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
				# a picture from 128 angles about the gate's middle (_c, _c_a1 .. _c_a127): it turns with the view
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
			# each building has a picture from 128 angles (_a1-_a127.png): the one for the way it faces on screen
			_draw_like = bpath
			var base_a := int(e.get("rot", 0)) * (VIEW_ANGLES / 4)
			var vv: Array
			if shadow_only:
				# shadows from every 16th angle only (8 a turn): each picture's shadow is baked once, and
				# while turning new ones would be baked every frame
				vv = view_tex(bpath, base_a + (_va + 8) / 16 * 16)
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
				var want := iso(float(e["ax"]) / Sim.M, float(e["ay"]) / Sim.M) - Vector2(0, HALF_H)
				var cur: Vector2 = _beast_px.get(e["id"], anchor)
				cur = cur.lerp(want, 0.25)
				_beast_px[e["id"]] = cur
				anchor = cur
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
				dst = Rect2(dst.position.x + fw, dst.position.y, -fw, h)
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
			# fish: a shoal drifting under the surface, now and then breaking it
			if shadow_only:
				return
			var sp2: Array = rd.get("sprites", [])
			var ft := Mods.tex(sp2[int(e.get("var", 0)) % sp2.size()]) if sp2.size() > 0 else null
			if ft == null:
				return
			var tt: float = Time.get_ticks_msec() / 1000.0 + e["id"] * 1.7
			var off := Vector2(sin(tt * 0.8) * 5.0, cos(tt * 0.6) * 2.0)
			var fa := clampf(float(e["amount"]) / maxf(1.0, float(rd.get("amount", 40))), 0.35, 1.0)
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
			# flat on the ground (fields, clay pits): turned with the ground itself, so the rows and the
			# edges stay on their tiles at any angle
			var c := iso(e["tx"] + n * 0.5, e["ty"] + n * 0.5)
			var pj := Transform2D(Vector2(HALF_W, HALF_H), Vector2(-HALF_W, HALF_H), Vector2.ZERO)
			var m := pj * Transform2D(view_angle, Vector2.ZERO) * pj.affine_inverse()
			draw_set_transform_matrix(Transform2D(m.x, m.y, c - m.basis_xform(c)))
			draw_texture(tex, at)
			draw_set_transform_matrix(Transform2D.IDENTITY)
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


## view_art's picture itself: [Texture2D, mirror?], kept per picture in an array of VIEW_ANGLES (no string
## building or dictionary lookups per draw: this runs for every building every frame while turning).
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
	if d.get("flat", false) and view_angle != 0.0:
		return false          # (fields turn with the ground instead)
	var own := int(e.get("rot", 0)) == 1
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
		# pictures from 128 angles: "a" is the gatehouse at the -x end of a piece running along x (-y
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
				_blend_draw(gt, bp[1][0], bp[2], at, false, team_mod(e["owner"]))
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
			_draw_tex(gt, at, flip)


## A picture at a spot, mirrored (a building turned the other way) if asked.
## Plain resources (trees, rocks, bushes, mountains: one fixed picture, never moving) are drawn from this:
## id -> [sort key, middle on screen, its part of the sheet, where to draw it]; [] for the others (animals,
## fish, things lying flat), which go through _draw_static. Emptied when the view turns. Ids are never
## reused, and a felled tree leaves the game's buckets at once, so a stale entry is never looked up.
## Their pictures are packed into one sheet (_ratlas), so a stretch of forest is one batch for the
## graphics card instead of a draw call per tree (neighbouring trees rarely share a picture).
var _rc: Dictionary = {}
var _rc_angle := -1.0
var _ratlas: ImageTexture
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
	var sheet := Image.create(W, maxi(4, y + row_h + PAD), false, Image.FORMAT_RGBA8)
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
				out = [key, mid, reg, Rect2(anchor - Vector2(n * HALF_W, reg.size.y - n * 2 * HALF_H), reg.size)]
	_rc[id] = out
	return out


func _draw_tex(tex: Texture2D, at: Vector2, flip: bool, mod := Color.WHITE) -> void:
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
# a step ago (colour r, g, in quad units): the node's shader eases it by gu_k, set once a frame. Everything else
# (special units: see _gu_plain) stays on the old per-unit path, found and drawn each frame as before.
const GU_FLOATS := 16                         # per instance: 2D transform (8), colour (4), custom (4)
var _gu_tick := -1
var _gu_sim = null
var _gu_area := Rect2()                       # the part of the world the bands were filled for
var _gu_special: Array = []                   # ids of the units in that area that take the old path
var _gu_bands: Array = []                     # [depth threshold (1/256 tiles), screen y, [[MultiMesh, sheet], ...]], back to front
var _gu_pool: Array = []                      # MultiMeshes to reuse
var _gu_shadow_mm: MultiMesh
var _gu_shadow_n := 0
var _gu_quad: ArrayMesh
var _gu_mat: ShaderMaterial
var _gu_old_mat: Material
var _gu_on := false


func _gu_shader_code() -> String:
	return TEAM_SHADER.replace("varying vec4 vcol;", "varying vec4 vcol;\nuniform float gu_k = 1.0;").replace(
		"void vertex() {\n\tvcol = COLOR;\n}", """void vertex() {
	if (INSTANCE_CUSTOM.w > 0.0) {
		VERTEX += COLOR.rg * (1.0 - gu_k);
		vec2 uv = UV;
		if (INSTANCE_CUSTOM.z < 0.0) {
			uv.x = 1.0 - uv.x;
		}
		UV = INSTANCE_CUSTOM.xy + uv * abs(INSTANCE_CUSTOM.zw);
		vcol = COLOR.b > 0.5 ? vec4(0.74, 0.7, 0.66, 1.0) : vec4(1.0);
	} else {
		vcol = COLOR;
	}
}""")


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
	var want: bool = Settings.get_v("gpu_units") and not is_turning() and not Settings.always_show_health
	if want != _gu_on:
		_gu_on = want
		if want:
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
	if not want:
		return false
	var vp := get_viewport_rect().size / cam.zoom
	var view := Rect2(cam.position - vp / 2 - Vector2(140, 140), vp + Vector2(280, 280))
	if not sim.stepping and (sim.tick != _gu_tick or _gu_sim != sim or not _gu_area.encloses(view)):
		var _t := Time.get_ticks_usec()
		_gu_build(view.grow(maxf(300.0, vp.x * 0.25)))
		_perf("gpu:build", _t)
	if _gu_tick < 0:
		return false              # (nothing filled yet: a step under way)
	_gu_mat.set_shader_parameter("gu_k", clampf(_disp_acc * Sim.TPS, 0.0, 1.0))
	return true


## Whether this unit can be drawn by the band meshes: nothing about it the shader doesn't do.
func _gu_plain(e: Dictionary, kind: Array) -> bool:
	if kind[0] == null:
		return false
	var st: String = e["st"]
	if st == "drown" or st == "feast" or st == "cannibal" or st == "craft" or st == "retire":
		return false
	if e["hp"] < int(kind[9]) or e.get("cold", false) or e.get("awol", false):
		return false
	if e["carry_n"] > 0 and kind[7] != null:
		return false
	if int(e.get("bloody_until", 0)) > sim.tick:
		return false
	var o: int = e["owner"]
	if o >= 0 and _starving[o]:
		return false
	if st == "idle" and o == my_slot and kind[8] and not e.get("arms", false):
		return false              # (the "?" over its head)
	if _hit_until.has(e["id"]):
		return false
	if st != "idle" and st != "move" and _f_anim and sim.tick - e["act_tick"] <= 3 and _work_action(e) != "":
		return false              # (a job animation)
	return true


func _gu_build(area: Rect2) -> void:
	_gu_tick = sim.tick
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
	var bands := {}               # diagonal row -> {sheet -> PackedFloat32Array}
	var shadow := PackedFloat32Array()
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
				if not _gu_plain(e, kind):
					_gu_special.append(id)
					continue
				if fog and not (e["owner"] >= 0 and friends[e["owner"]]) and not vision.can_see(e):
					continue
				var ex: float = e["x"]
				var ey: float = e["y"]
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
					if pp != null:
						var mx: float = (ex - pp.x) / m
						var my: float = (ey - pp.y) / m
						var sdx := ((mx * _vcos - my * _vsin) - (mx * _vsin + my * _vcos)) * HALF_W
						if absf(sdx) > 0.05:
							_sface[id] = 1 if sdx > 0 else -1
					fc = int(_sface.get(id, fc * _face_mul))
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
				var tex: Texture2D = kind[0]
				var fw: int = kind[2]
				var fh: int = kind[3]
				var rows := float(tex.get_height()) / float(fh)
				inst[0] = fw
				inst[3] = p.x - fw / 2.0
				inst[5] = fh
				inst[7] = p.y - fh + float(kind[4])
				inst[8] = ddx / fw            # (in the quad's own units: the instance's scale is applied after the shader)
				inst[9] = ddy / fh
				inst[10] = 1.0 if e.has("slave") else 0.0
				inst[11] = 1.0
				inst[12] = float(f) / frames
				inst[13] = 0.0
				inst[14] = (-1.0 if fc < 0 else 1.0) / frames
				inst[15] = 1.0 / rows
				var band := int(floor(tx + ty))
				var per = bands.get(band)
				if per == null:
					per = {}
					bands[band] = per
				var buf = per.get(tex)
				if buf == null:
					per[tex] = inst.duplicate()
				else:
					# (packed arrays are copied on write: take it out of the dictionary, grow it, put it back)
					per[tex] = PackedFloat32Array()
					var pb: PackedFloat32Array = buf
					buf = null
					pb.append_array(inst)
					per[tex] = pb
				# its ground shadow (24 x 10, under its feet)
				inst[0] = 24.0
				inst[3] = p.x - 12.0
				inst[5] = 10.0
				inst[7] = p.y - 5.0
				inst[8] = ddx / 24.0
				inst[9] = ddy / 10.0
				inst[10] = 0.0
				inst[12] = 0.0
				inst[14] = 1.0
				inst[15] = 1.0
				shadow.append_array(inst)
	# into the meshes, back to front
	var order := bands.keys()
	order.sort()
	var used := 0
	_gu_bands.clear()
	for band in order:
		var list: Array = []
		var per: Dictionary = bands[band]
		for tex in per:
			if used >= _gu_pool.size():
				_gu_pool.append(_gu_new_mm())
			var mm: MultiMesh = _gu_pool[used]
			used += 1
			_gu_fill(mm, per[tex])
			list.append([mm, tex])
		_gu_bands.append([(int(band) + 1) * 256, (int(band) + 1) * HALF_H, list])
	for i in range(used, _gu_pool.size()):
		_gu_fill(_gu_pool[i], PackedFloat32Array())
	if _gu_shadow_mm == null:
		_gu_shadow_mm = _gu_new_mm()
	_gu_fill(_gu_shadow_mm, shadow)
	_gu_shadow_n = shadow.size() / GU_FLOATS


## Draws one band's meshes (unless the whole row is off screen: rows are level strips on screen).
func _gu_emit(bi: int, view: Rect2) -> void:
	var b: Array = _gu_bands[bi]
	var y: float = b[1]
	if y < view.position.y - HALF_H * 2.0 or y - 120.0 > view.end.y:
		return
	for mt in b[2]:
		draw_multimesh(mt[0], mt[1])
