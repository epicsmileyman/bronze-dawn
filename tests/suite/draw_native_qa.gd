extends Node
## The filling of the units' meshes in Rust (native/bd_sim/src/draw.rs) must give exactly what the GDScript
## gives: the same game moment is filled by both, on the main thread's way (_gu_build) and the worker's
## (_gu_work), at several view angles, zooms and as different players (civs, fog), in the middle of a battle
## and of a day's work, and every number that goes to the graphics card is compared (bit for bit), as are the
## view's own tables. Then the screen itself, held still, with the one and with the other.

const ANGLES := [0.0, 0.3, PI / 2.0, 2.2, PI, 4.0, 5.9]
const ZOOMS := [2.0, 1.0, 0.6]

var passes := 0
var fails := 0
var g
var nat
var n_units := 0
var n_kinds := {}              # what the compared fills had in them


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		if fails < 30:
			print("FAIL: ", what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Numbers and tables alike, -0.0 and NaN included.
func _same(a, b) -> bool:
	return typeof(a) == typeof(b) and var_to_bytes(a) == var_to_bytes(b)


## What the GDScript or the Rust makes of this moment on the main thread, and what it leaves in the view's tables.
func _build(native: bool, area: Rect2, view: Rect2, keep: Array) -> Dictionary:
	g._last_hp = keep[0].duplicate()
	g._hit_until = keep[1].duplicate()
	g._sface = keep[2].duplicate()
	g._sparks.clear()
	seed(5)
	g._n_draw = nat if native else null
	var runs: int = g._gu_native_runs
	g._gu_build(area, view)
	check((g._gu_native_runs == runs + 1) == native, "the right one ran (native %s)" % native)
	var bands := []
	for b in g._gu_bands:
		bands.append([b[0], b[1], (b[2][0][0] as MultiMesh).buffer])
	return {"bands": bands, "special": g._gu_special.duplicate(), "sparks": g._sparks.map(func(sp): return [sp[0], sp[3]]),
		"shadow": g._gu_shadow_mm.buffer if g._gu_shadow_n > 0 else null, "bars": g._gu_bar_mm.buffer if g._gu_bar_n > 0 else null,
		"dust": g._gu_dust_mm.buffer if g._gu_dust_n > 0 else null, "sface": g._sface, "last_hp": g._last_hp, "hit": g._hit_until.keys()}


func _compare(tag: String) -> void:
	var vp: Vector2 = g.get_viewport_rect().size / g.cam.zoom
	var view := Rect2(g.cam.position - vp / 2 - Vector2(140, 140), vp + Vector2(280, 280))
	var area := view.grow(maxf(300.0, vp.x * 0.25))
	# (some units were hit a moment ago: their flashes, bars and sparks)
	# (times far off, so that the millisecond of the call doesn't matter: a full flash, or one long over)
	var keep := [g._last_hp.duplicate(), {}, g._sface.duplicate()]
	var k := 0
	for id in g.sim.active:
		var e: Dictionary = g.sim.ents[id]
		if e["k"] == "u":
			k += 1
			if k % 5 == 0:
				keep[0][id] = int(e["hp"]) + 3
			elif k % 5 == 1:
				keep[0][id] = int(e["hp"])
			if k % 7 == 0:
				keep[1][id] = 1 << 40 if k % 2 == 0 else 1
			if k % 11 == 0:
				keep[2][id] = -1 if k % 2 == 0 else 1
	var gd := _build(false, area, view, keep)
	var ru := _build(true, area, view, keep)
	for key in gd:
		check(_same(gd[key], ru[key]), "%s, main thread: %s differs" % [tag, key])
	_ahead(tag, area, view, keep, ru)
	for b in gd["bands"]:
		n_units += (b[2] as PackedFloat32Array).size() / 16
	for key in ["shadow", "bars", "dust", "special", "sparks", "sface"]:
		if gd[key] != null and not gd[key].is_empty():
			n_kinds[key] = true
	# the worker's way: the same job for both (the tables it writes to are its own)
	var jobs := []
	for native in [false, true]:
		g._gu_reps = {}
		g._gu_whit = {}
		g._gu_wlast = keep[0]
		g._sface = keep[2]
		var job: Dictionary = g._gu_job_of(area, view)
		job["now"] = 100000
		job["btab"] = _btab(native, job)
		if jobs.size() == 0 and tag.ends_with("*"):
			job["kinds"] = {}             # (nothing known yet: everything goes in the lists of what's missing)
			job["acts"] = {}
		elif tag.ends_with("*"):
			job["kinds"] = {}
			job["acts"] = {}
		if native:
			check(nat.gu_fill(job) == true, tag + ": the native filling ran")
		else:
			g._gu_work(job)
		jobs.append(job)
	for key in ["btab", "bands", "shadow", "dust", "bars", "special", "hits", "missing_k", "missing_a", "new_last", "faced", "n_plain", "hit", "reps"]:
		check(jobs[1].has(key) and _same(jobs[0][key], jobs[1][key]), "%s, worker: %s differs" % [tag, key])
	g._last_hp = keep[0]
	g._hit_until = {}
	g._sface = {}
	g._gu_reps = {}


## The same moment as a step not taken over yet: filled ahead, as another core does it (game_units.gd _gu_lead), it
## must come to what filling it here and now came to, in the meshes and in the view's tables.
func _ahead(tag: String, area: Rect2, view: Rect2, keep: Array, ru: Dictionary) -> void:
	if g.sim.stepping:
		return            # (a snapshot is never of the middle of a step)
	var s: Sim = g.sim
	g._last_hp = keep[0].duplicate()
	g._hit_until = keep[1].duplicate()
	g._sface = keep[2].duplicate()
	g._sparks.clear()
	seed(5)
	var own := [keep[0].duplicate(), keep[1].duplicate()]
	var job: Dictionary = g._gu_job_of(area, view, {"ents": s.ents, "_grid": s._grid, "_bgrid": s._bgrid, "players": s.players, "moved": g.prev_pos})
	job["near"] = g._near_job(s.ents, s._grid)
	job.merge({"now_main": true, "lead": true, "selh": 0, "tick": s.tick, "reps": {}, "last": own[0], "hit": own[1]}, true)
	check(nat.gu_lead(job) == true and job.has("bands"), tag + ": filled ahead")
	check(_same(g._last_hp, keep[0]) and _same(g._hit_until, keep[1]) and _same(g._sface, keep[2]), tag + ": filling ahead leaves the view's own tables alone")
	job["ok"] = true
	g._gu_lead_job = job
	g._gu_lead_take()
	var bands := []
	for b in g._gu_bands:
		bands.append([b[0], b[1], (b[2][0][0] as MultiMesh).buffer])
	var got := {"bands": bands, "special": g._gu_special, "sparks": g._sparks.map(func(sp): return [sp[0], sp[3]]),
		"shadow": g._gu_shadow_mm.buffer if g._gu_shadow_n > 0 else null, "bars": g._gu_bar_mm.buffer if g._gu_bar_n > 0 else null,
		"dust": g._gu_dust_mm.buffer if g._gu_dust_n > 0 else null, "sface": g._sface, "last_hp": g._last_hp, "hit": g._hit_until.keys()}
	for key in got:
		check(_same(got[key], ru[key]), "%s, ahead: %s differs" % [tag, key])
	for id in g._last_hp:
		if own[0].get(id) != g._last_hp[id] and not id in g._gu_special:
			check(false, "%s, ahead: its own hp of %d is another" % [tag, id])
			break


func _btab(native: bool, job: Dictionary) -> Dictionary:
	g._n_draw = nat if native else null
	return g._gu_btab(job["gx0"], job["gx1"], job["gy0"], job["gy1"])


func _shot() -> PackedByteArray:
	g._gu_tick = -1
	g.queue_redraw()
	await _frames(3)
	return get_viewport().get_texture().get_image().get_data()


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_quality(2)
	for k in ["gpu_units", "gpu_statics", "gpu_static"]:
		Settings.set_v(k, true)
	Settings.set_v("multi_core", false)
	Settings.set_v("view_threads", false)
	Settings.set_v("fx_quality", 3)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(3)
	Net.single_player("Matt")
	for i in 3:
		Net.add_ai()
	Net.set_setting("seed", 11)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	g = main.game
	if not ClassDB.class_exists("BdDraw"):
		check(g._n_draw == null, "without the library the GDScript draws")
		print("draw_native_qa: no native library, nothing to compare: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
		get_tree().quit(1 if fails > 0 else 0)
		return
	nat = ClassDB.instantiate("BdDraw")
	check(nat.abi() == g.DRAW_ABI, "the library's drawing part is this version's")
	check(nat.consts() == [g.HALF_W, g.HALF_H, g.UNIT_H, g.TARGET_DX, g.GU_FLOATS, preload("res://scripts/game/vision.gd").CELL, Sim.M], "the constants are the same: %s" % str(nat.consts()))
	if OS.get_environment("BD_NATIVE") in ["", "all"]:
		check(g._n_draw != null, "the native part is on by default")
	var s: Sim = g.sim
	# a camp of every kind of unit for each player, side by side round the middle: a battle, villagers at
	# work, buildings to stand behind
	var mid := Vector2i(s.N / 2, s.N / 2)
	for p in s.players:
		for r in s.resources():
			p.res[r] = 50000
		var c: Vector2i = mid + [Vector2i(-7, -7), Vector2i(7, -7), Vector2i(-7, 7), Vector2i(7, 7)][p.slot % 4]
		for bt in ["house", "barracks", "storehouse", "house", "farm"]:
			for q in 60:
				var at := c + Vector2i(q * 7 % 15 - 7, q * 11 % 15 - 7)
				if s.area_free(at.x - 1, at.y - 1, int(Mods.data.buildings[bt].get("size", 1)) + 2):
					s.spawn_building(p.slot, bt, at.x, at.y, true)
					break
		var ids := []
		for u in Mods.data.units:
			for q in 3:
				var t := s.nearest_free(c, 30)
				ids.append(s.spawn_unit(p.slot, u, t.x, t.y).id)
		for q in 24:
			var t := s.nearest_free(c + Vector2i(q % 5, q / 5), 30)
			var v := s.spawn_unit(p.slot, "villager", t.x, t.y)
			var res := s.nearest_resource(Vector2i(v.x, v.y), ["wood", "food", "clay", "metal"][q % 4], 60)
			if not res.is_empty():
				s.apply_cmd(p.peer, {"t": "gather", "ids": [v.id], "tgt": res.id})
		s.apply_cmd(p.peer, {"t": "move", "ids": ids, "x": mid.x, "y": mid.y})
	s._update_pop()
	g.paused = true
	g.set_process(false)
	var moment := 0
	for stage in [3, 25, 60, 120]:
		for i in stage:
			g._snapshot_positions()
			s.step()
		moment += 1
		g.vision.update(1.0)
		check(not g.vision.reveal_all, "there is fog")
		# (one moment as in the middle of a step, everyone drawn where the step found them; one with the fog
		# option that hides enemies out of sight)
		s.stepping = moment == 2
		g._at_begin = {}
		if s.stepping:
			for id in s.active:
				if s.ents[id]["k"] == "u" and id % 3 != 0:
					g._at_begin[id] = Vector2(s.ents[id]["x"] - 70, s.ents[id]["y"] + 40)
		g.vision.keep_units = moment != 3
		for slot in ([0, 1] if moment < 4 else [2, 3]):
			var home: Vector2i = mid if moment != 3 else s.start_tiles[slot]
			var was_slot: int = g.my_slot
			g.my_slot = slot
			for a in ANGLES:
				for z in ZOOMS:
					g.zoom_level = z
					g._apply_zoom()
					g.set_view_angle(a)
					g.cam.position = g.iso(home.x, home.y)
					g._lod = z < 0.9
					g._gu_sel = {}
					for id in s.active.slice(0, 400 if z == 1.0 else 0):
						g._gu_sel[id] = true
					_compare("moment %d, player %d, angle %.1f, zoom %.1f%s" % [moment, slot, a, z, "*" if z == 2.0 and a == 2.2 else ""])
			g.my_slot = was_slot
		s.stepping = false
	print("compared: %d instances, with %s" % [n_units, ", ".join(n_kinds.keys())])
	check(n_units > 5000, "enough units were on screen (%d)" % n_units)
	check(n_kinds.size() == 6, "bars, dust, sparks, special units and facings were all met: %s" % str(n_kinds.keys()))
	# the picture: a frozen clock, so that nothing but the filling can change it
	g._sface = {}
	for a in [0.0, 0.7, 2.2]:
		g.zoom_level = 1.0
		g._apply_zoom()
		g.set_view_angle(a)
		g.view_target = a
		g.cam.position = g.iso(mid.x, mid.y)
		await get_tree().create_timer(0.5).timeout
		await _frames(10)
		g._n_draw = null
		var shots := []
		var gd := []
		for i in 4:
			gd.append(await _shot())
		var n0: int = g._gu_native_runs
		g._n_draw = nat
		for i in 4:
			shots.append(await _shot())
		check(g._gu_native_runs > n0, "the screen came from the native filling")
		# (idle animals and sparks go by the wall clock: a pixel has to be found in one of the others)
		var bad := 0
		var noise := 0
		for i in range(0, gd[0].size(), 28):
			var hit := false
			for r in gd:
				hit = hit or absi(r[i] - shots[0][i]) <= 2
			bad += 0 if hit else 1
			noise += 0 if absi(gd[0][i] - gd[1][i]) <= 2 or absi(gd[0][i] - gd[2][i]) <= 2 or absi(gd[0][i] - gd[3][i]) <= 2 else 1
		var share: float = 28.0 * 100.0 / gd[0].size()
		print("picture at angle %.1f: %.3f%% differ (%.3f%% between pictures of the GDScript)" % [a, bad * share, noise * share])
		check(bad * share <= noise * share + 0.05, "the picture at angle %.1f is the same" % a)
	print("draw_native_qa: %d passed, %d failed" % [passes, fails])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails > 0 else 0)
