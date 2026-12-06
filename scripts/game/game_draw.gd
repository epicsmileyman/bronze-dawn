extends "res://scripts/game/game_input.gd"
## Part 5: drawing the world (ground, units, buildings, walls, gates, bridges).
## One class split over files (each extends the one before; scripts/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.


func _perf(key: String, t0: int) -> void:
	perf_us[key] = perf_us.get(key, 0) + Time.get_ticks_usec() - t0



func _draw() -> void:
	_f_ground = Settings.get_v("ground_details")
	_ground_min_zoom = [1.2, 0.8, 0.45][clampi(int(Settings.get_v("detail_level")), 0, 2)]
	# winter: a layer of snow over the land (and ice on the water), easing in and out with the season
	var snow := snow_amount()
	if snow > 0.0:
		draw_rect(_view_rect().grow(300), Color(0.94, 0.97, 1.0, 0.34 * snow))
	var _tg := Time.get_ticks_usec()
	_draw_ground_details()
	_draw_stains(_view_rect().grow(60))
	if sim == null:
		return
	_draw_scorch(_view_rect().grow(60))
	_draw_drops()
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
		var col := Color(0.4, 1, 0.4) if e.owner == my_slot else (Color(1, 1, 0.6) if e.owner < 0 \
			else (Color(1, 0.4, 0.4) if sim.is_enemy(my_slot, e.owner) else Color(0.45, 0.75, 1.0)))
		if e.k == "u":
			_ellipse(unit_screen(e), 9, col)
		else:
			var n := sim.size_of(e)
			var pts := PackedVector2Array([iso(e.tx, e.ty), iso(e.tx + n, e.ty), iso(e.tx + n, e.ty + n), iso(e.tx, e.ty + n), iso(e.tx, e.ty)])
			draw_polyline(pts, col, 1.0)

	# looked up once a frame rather than once per unit
	_f_anim = Settings.get_v("unit_animations")
	# (the tiled "classic" ground can't turn: with the view turned the natural ground stands in)
	var natural := int(Settings.get_v("ground_style")) == 0 or view_angle != 0.0
	if ground != null:
		ground.visible = natural
		if natural and Engine.get_frames_drawn() % 30 == 0:
			ground.update_worn()
	if terrain_layer != null:
		terrain_layer.visible = not natural
	if water_layer != null:
		water_layer.visible = view_angle == 0.0
	_f_shadows = int(Settings.get_v("shadow_quality"))
	_fx = int(Settings.get_v("fx_quality"))
	_fxm = [0.0, 0.4, 1.0, 1.6][clampi(_fx, 0, 3)]
	_bakes_left = 3            # building/tree shadows still to be made: a few a frame, never a hitch
	if (_f_shadows >= 3) != (_cast_soft == 1):
		_cast.clear()
		_cast_soft = 1 if _f_shadows >= 3 else 0
	var tf := CanvasItem.TEXTURE_FILTER_LINEAR if int(Settings.get_v("pixel_filter")) == 1 else CanvasItem.TEXTURE_FILTER_NEAREST
	if texture_filter != tf:
		texture_filter = tf
	# zoomed out: leave out details too small to notice (how far out depends on the "Small details" option)
	_lod = zoom_level < [1.5, 0.9, 0.0][clampi(int(Settings.get_v("detail_level")), 0, 2)]
	_f_blood = Settings.get_v("blood")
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
					cand.append_array(rl)
			var ul = sim._grid.get(key)
			if ul:
				cand.append_array(ul)
	var fog := vision != null and not vision.reveal_all
	for id in cand:
		if not sim.ents.has(id):
			continue
		var e: Dictionary = sim.ents[id]
		# enemies you can't see right now (in the fog) aren't drawn
		if fog and e.k != "r" and not vision.can_see(e):
			continue
		var depth: float
		if e.k == "u":
			if not big.has_point(iso(e.x / float(Sim.M), e.y / float(Sim.M))):
				continue
			depth = dsum(e.x / float(Sim.M), e.y / float(Sim.M))
		else:
			var n := sim.size_of(e)
			if not big.has_point(iso(e.tx + n * 0.5, e.ty + n * 0.5)):
				continue
			depth = dsum(e.tx + n * 0.5, e.ty + n * 0.5)
			if e.has("ax"):
				depth = dsum(float(e.ax) / Sim.M, float(e.ay) / Sim.M)   # a charging animal: where it is now
			elif e.k == "b" and sim.bdef(e).get("bridge", false):
				depth = dsum(e.tx + 0.5, e.ty + 0.5) - 1.5      # a bridge is walked on: drawn under whoever's crossing
		# depth and id packed into one number (depth in 1/256 tile steps, then id): sorted natively,
		# with no little arrays made and no script comparisons, every frame
		keys.append(((int(floor(depth * 256.0)) + 0x40000000) << 32) | int(id))
	_perf("ent:find", _t0)
	var _ts := Time.get_ticks_usec()
	keys.sort()
	_perf("ent:sort", _ts)
	_ts = Time.get_ticks_usec()
	# shadows first, so no shadow ever falls across a sprite drawn before it
	if _f_shadows >= 2 and not _lod:
		for kk in keys:
			var e: Dictionary = sim.ents[kk & 0xffffffff]
			if e.k != "u":
				_draw_static(e, view, true)
	for kk in keys:
		var e: Dictionary = sim.ents[kk & 0xffffffff]
		if e.k == "u":
			_draw_unit(e, view)
		else:
			_draw_static(e, view)
	_draw_sparks()
	_perf("ent:draw", _ts)
	_perf("entities", _t0)
	_t0 = Time.get_ticks_usec()
	# arrows / stones
	for s in sim.shots:
		var age: float = (sim.tick - s[2] + acc * Sim.TPS) / 4.0
		if age > 1.0:
			continue
		var a := iso(s[0].x / float(Sim.M), s[0].y / float(Sim.M)) + Vector2(0, -14)
		var b := iso(s[1].x / float(Sim.M), s[1].y / float(Sim.M)) + Vector2(0, -10)
		var p := a.lerp(b, age) + Vector2(0, -sin(age * PI) * 14)
		var dir := (b - a).normalized() * 4
		if _fx >= 3:
			draw_line(p - dir * 4.0, p - dir, Color(1, 1, 1, 0.25), 1.0)
		draw_line(p - dir, p + dir, Color(0.25, 0.18, 0.12), 1.0)

	_draw_disaster_world(view)
	_draw_life(view)

	# fog of war: drawn by its own child node on top of all this (scripts/fog_layer.gd), so it can be
	# smoothed without smoothing the pixel art

	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k == "b" and e.done and sim.stat(e, "attack", 0) > 0 and selected.size() <= 12:
			var n := sim.size_of(e)
			_range_ring(Vector2(e.tx + n / 2.0, e.ty + n / 2.0), sim.stat(e, "range", 5), Mods.team_color(e.owner))
	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k != "r" and e.owner >= 0:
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
		if tex and gt.size() < 2:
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
	var g: Array = e.garrison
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
		var tex := Mods.team_tex_slot(civ_art(u.owner, d.get("sprite", "")), u.owner)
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
		draw_texture(front_tex, img_pos, team_mod(e.owner))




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
	var t: float = Time.get_ticks_msec() / 1000.0 + float(e.id) * 0.61
	var puffs: int = [0, 2, 4, 6][clampi(_fx, 0, 3)]
	for k in puffs:
		var ph := fmod(t * 0.45 + k / float(puffs), 1.0)
		var p := top + Vector2(sin(ph * 5.0 + e.id) * 3.0 + ph * 8.0, -ph * 26.0)
		draw_circle(p, 2.0 + ph * 4.0, Color(0.78, 0.78, 0.8, 0.5 * (1.0 - ph)))




## A claimed ruin flies a small flag in its holder's colour.
func _draw_claim_flag(e: Dictionary) -> void:
	var base := iso(e.tx + 0.35, e.ty + 0.35)
	var col := Mods.team_color(int(e.claim))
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
		if b.is_empty() or b.k != "b" or b.owner != my_slot or not sim.bdef(b).has("trains"):
			continue
		var r: Vector2i = b.get("rally", Vector2i(-1, -1))
		if r.x < 0 or shown >= 12:
			continue
		shown += 1
		var n := sim.size_of(b)
		_dotted(iso(b.tx + n / 2.0, b.ty + n / 2.0), iso(r.x + 0.5, r.y + 0.5), Color(1, 1, 0.85, 0.75))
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




func _draw_unit(e: Dictionary, view: Rect2) -> void:
	var p := unit_screen(e)
	if not view.has_point(p):
		return
	var d: Dictionary = sim.udef(e)
	var tex := Mods.team_tex_slot(civ_art(e.owner, d.get("sprite", "")), e.owner)
	if tex == null:
		draw_circle(p + Vector2(0, -6), 5, Mods.team_color(e.owner))
		return
	var frames := maxi(1, int(d.get("frames", 5)))
	var fw := tex.get_width() / frames
	var fh := tex.get_height() / maxi(1, int(d.get("rows", 1)))
	var foot := fh / 10.0   # feet sit just above the bottom of the frame
	var f := 0
	var since: int = sim.tick - e.act_tick
	match e.st:
		"move":
			f = 1 + int((sim.tick / 2 + e.id) % 2)
		"attack":
			if since < 3:
				f = 3
			elif not e.path.is_empty():
				f = 1 + int((sim.tick / 2 + e.id) % 2)
		"gather", "build":
			if since < 2:
				f = 4 if (sim.tick / 3 + e.id) % 2 == 0 else 0
			elif not e.path.is_empty():
				f = 1 + int((sim.tick / 2 + e.id) % 2)
		"return":
			if not e.path.is_empty():   # standing still while waiting for a drop-off
				f = 1 + int((sim.tick / 2 + e.id) % 2)
	f = mini(f, frames - 1)
	var row := 0
	# job animations: farming, chopping, mining, digging, building, picking, hunting, butchering
	var act := _work_action(e) if _f_anim else ""
	var rows: Dictionary = d.get("anim_rows", {})
	if act == "fish" and rows.has("hunt"):
		row = int(rows["hunt"])         # holding the rod out (the spear-raised pose)
		f = 0
	elif act != "" and rows.has(act):
		row = int(rows[act])
		f = int(Time.get_ticks_msec() / 140 + e.id * 3) % maxi(1, int(d.get("anim_frames", 4)))
	var region := Rect2(f * fw, row * fh, fw, fh)
	if _f_shadows >= 1:
		draw_texture(_shadow_tex(), p + Vector2(-12, -5))
	# effects: a flash and sparks when hit, dust underfoot when walking
	if _fx >= 2:
		var lh = _last_hp.get(e.id)
		if lh != null and e.hp < int(lh):
			_hit_until[e.id] = Time.get_ticks_msec() + 140
			_spawn_sparks(p + Vector2(0, -fh * 0.45), 5 if _fx == 2 else 9, Color(1.0, 0.85, 0.5))
		_last_hp[e.id] = e.hp
	if _fx >= 3 and e.st in ["move", "attack", "return", "gather", "build"] and not e.path.is_empty() and e.pi < e.path.size():
		var tt: float = Time.get_ticks_msec() / 1000.0 + e.id * 0.37
		for k in 2:
			var ph := fmod(tt * 2.2 + k * 0.5, 1.0)
			draw_circle(p + Vector2(-_face(e) * (4 + ph * 7), -1 - ph * 3), 1.5 + ph * 2.5, Color(0.62, 0.52, 0.38, 0.32 * (1.0 - ph)))
	var cold: bool = e.get("cold", false)      # (below this also means "tinted": mad or just hit)
	var breath := cold                          # breath clouds only in the real cold
	var mad: bool = e.st == "cannibal" or e.st == "feast" or e.get("awol", false)
	if e.st == "feast" and not e.get("body", {}).is_empty():
		if Settings.get_v("blood"):
			var span := maxf(1.0, float(int(e.get("feast_until", 0)) - int(e.get("feast_from", 0))))
			var grow := clampf(float(sim.tick - int(e.get("feast_from", sim.tick))) / span, 0.0, 1.0)
			_draw_blood_pool(iso(float(e.body.x) / Sim.M, float(e.body.y) / Sim.M) + Vector2(0, 5), e.id, 0.8 + 0.4 * grow, 1.0)
		var bd: Dictionary = e.body.duplicate()      # (a copy: drawing never writes into the game state)
		bd["eaten"] = _feast_progress(e)
		_draw_body(bd, e.owner)
	if mad:
		cold = true
		# wild-eyed and flushed while hunting; only faintly while eating (so the blood shows)
		cold_tint = Color(1.3, 0.72, 0.68) if e.st == "cannibal" else Color(1.1, 0.92, 0.9)
	else:
		cold_tint = Color(0.72, 0.86, 1.25)
	# facing left: drawn from a mirrored copy of the sheet (made once), so there's no transform switch
	# between sprites and they stay batched; in the mirrored sheet frame f sits at the other end
	if _hit_until.has(e.id):
		if Time.get_ticks_msec() < int(_hit_until[e.id]):
			cold = true
			cold_tint = Color(1.9, 1.5, 1.4)
		else:
			_hit_until.erase(e.id)
	if _face(e) < 0:
		var ftex := _flipped(tex)
		var mregion := Rect2(tex.get_width() - (f + 1) * fw, row * fh, fw, fh)
		draw_texture_rect_region(ftex, Rect2(p.x - fw / 2.0, p.y - fh + foot, fw, fh), mregion, cold_tint if cold else Color.WHITE)
	else:
		draw_texture_rect_region(tex, Rect2(p.x - fw / 2.0, p.y - fh + foot, fw, fh), region, cold_tint if cold else Color.WHITE)
	if _f_blood and (int(e.get("bloody_until", 0)) > sim.tick or e.st == "feast"):
		_draw_bloodied(e, p, fh, foot)
	if act == "fish":
		_draw_fishing_line(e, p, fh)
	if e.st == "cannibal" or e.st == "feast":
		_cannibal_fx(e, p, fh)
	if breath and not _lod:
		# breath clouds puffing in the cold
		var ph := fmod(Time.get_ticks_msec() / 900.0 + e.id * 0.37, 1.0)
		if ph < 0.6:
			var bp := p + Vector2(5 * _face(e) + ph * 6 * _face(e), -fh * 0.8 - ph * 5)
			draw_circle(bp, 1.5 + ph * 2.0, Color(1, 1, 1, 0.55 * (1.0 - ph / 0.6)))
	# carrying a load home: show it on the shoulder
	if e.carry_n > 0 and act == "" and not _lod and d.has("carry_sprite"):
		var ct := Mods.tex(d.carry_sprite)
		var ci: int = ["food", "wood", "clay", "metal"].find(e.carry_t)
		if ct and ci >= 0:
			var cs := ct.get_height()
			var bob := 1.0 if (e.st in ["move", "return", "retire"] and int(Time.get_ticks_msec() / 200) % 2 == 0) else 0.0
			draw_texture_rect_region(ct, Rect2(p.x - cs / 2.0 - 4.0 * _face(e), p.y - fh * 0.78 + bob, cs, cs), Rect2(ci * cs, 0, cs, cs))
	if (Settings.always_show_health or e.hp < _max_hp_of(e)) and not _sel_set.has(e.id):
		_hp_bar(e)
	var starving: bool = e.owner >= 0 and sim.players[e.owner].get("starving", false)
	if starving:
		_draw_hunger(e, p + Vector2(0, -fh + foot - 9), mad)
	# my villagers with nothing to do: a "?" over their heads until they get an order
	if e.owner == my_slot and e.st == "idle" and d.get("can_build", false) and not e.get("arms", false):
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
	var k: int = e.owner * 1000003 + hash(e.type)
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
	var pl: Dictionary = sim.players[e.owner]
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
