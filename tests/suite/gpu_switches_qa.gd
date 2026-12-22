extends Node
const Kit = preload("res://tests/kit.gd")     # (a pointer of the test's own: the real mouse brings up names and descriptions)
## The experimental drawing switches must not change the picture. A small game with buildings, a wall,
## trees and walking units is held still and the screen is compared with each switch off and on (and all
## on together): a pixel "differs" when a colour channel is more than CH apart (of 255), and a pair fails
## when more than its limit of the pixels differ. The idle animations, tree sway and snow run on the wall
## clock, so two pictures with nothing switched differ a little too: that is measured first (the "same"
## lines) and the limits sit well above it.
##   part 1  held still, units mid-walk: gpu_units, gpu_units+gpu_statics, gpu_static, all
##   part 2  the clock running, everyone standing: fog_spread, gpu_minimap_fog (both only work with the clock)
##   part 3  winter, held still: gpu_static (snow tint), gpu_weather (falling snow), all
## Messages are kept off the screen. Something else may still come or go between two pictures (a panel, a notice): so
## when a picture differs, one with nothing switched is taken straight after it. If that one differs too, it is the
## scene that changed and not the switch: new references and the picture again, three times at most, but only when
## something is known to have come or gone (_scene(): panels, view, season). If the plain one doesn't differ, or nothing
## came or went (a switch that leaves something behind when it is off again), it is the failure this test is for.
## BREAK=draw / panel: does the test see it? (gpu_units and fog_spread draw everything 3 pixels aside: must fail;
## a panel comes up in the middle of part 2 and stays: must pass)
## OUT=<folder> saves every picture as a PNG. Does not use multi_core.

const SWITCHES := ["gpu_units", "gpu_statics", "gpu_static", "gpu_minimap_fog", "gpu_weather", "fog_spread"]
const REFS := 4              # pictures with nothing switched that each switched picture is held against
const CH := 48                # a channel this much apart: a different pixel
const LIMIT := 0.006          # share of the pixels allowed to be unlike every reference, held still (measured with nothing switched: 0.006-0.05%; with switches 0.008-0.07%)
const LIMIT_RUN := 0.006      # ... with the clock running (animals and villagers go about: 0.04-0.17% with nothing switched)
const LIMIT_SNOW := 0.01      # ... with snow falling (every flake is somewhere else a moment later: 0.22-0.25% with nothing switched)

var passes := 0
var fails := 0
var g
var out := ""
var _n := 0
var _refs_scene := {}         # what was on the screen when the references were taken


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


## n frames that were really drawn. A minimised window draws nothing (every picture is the last one, no mesh is
## filled): something else on the PC may minimise it, so it is put back, and said.
func _frames(n: int) -> void:
	var t0 := Engine.get_frames_drawn()
	for i in n:
		await get_tree().process_frame
	var tries := 0
	while Engine.get_frames_drawn() - t0 < n and tries < 300:
		if tries % 100 == 0:
			print("  (the window was not drawing, mode %d: put back)" % DisplayServer.window_get_mode())
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		tries += 1
		await get_tree().process_frame


func _switch(on_keys: Array) -> void:
	for k in SWITCHES:
		if bool(Settings.get_v(k)) != (k in on_keys):
			Settings.set_v(k, k in on_keys)


## The screen with these switches on (the rest off), a few frames after switching.
func _shot(on_keys: Array, tag: String, run_clock: bool = false) -> Image:
	_switch(on_keys)
	if run_clock:
		Engine.time_scale = 1.0
		await get_tree().create_timer(1.2).timeout
		await _frames(4)
	else:
		g.queue_redraw()
		g.hud.minimap.queue_redraw()
		await _frames(6)
	var brk := OS.get_environment("BREAK")
	if brk == "draw" and (on_keys == ["gpu_units"] or on_keys == ["fog_spread"]):
		g.cam.position.x += 3.0
		await _frames(3)
	if brk == "panel" and on_keys == ["gpu_minimap_fog"] and get_node_or_null("Broken") == null:
		var pan := ColorRect.new()
		pan.name = "Broken"
		pan.size = Vector2(300, 200)
		pan.color = Color.MAGENTA
		add_child(pan)               # (this one only marks that it was done)
		pan.visible = false
		var on_it := pan.duplicate()
		on_it.visible = true
		on_it.position = Vector2(500, 300)
		g.hud.add_child(on_it)
		await _frames(3)
	var img: Image = Kit.stage.get_texture().get_image()
	if brk == "draw" and (on_keys == ["gpu_units"] or on_keys == ["fog_spread"]):
		g.cam.position.x -= 3.0
	img.convert(Image.FORMAT_RGB8)
	_n += 1
	if out != "":
		img.save_png(out + "%02d_%s.png" % [_n, tag])
	return img


## The share of pixels (every second one each way) that are unlike every one of the reference pictures
## (a channel more than CH apart from each). Several references taken at different moments: a pixel of
## an idle animation or a swaying tree matches one of them, a thing missing or out of place matches none.
func _differ(a: Image, refs: Array) -> float:
	var da := a.get_data()
	var dbs: Array[PackedByteArray] = []
	for r in refs:
		if (r as Image).get_size() != a.get_size():
			return 1.0
		dbs.append((r as Image).get_data())
	var w := a.get_width()
	var h := a.get_height()
	var bad := 0
	var seen := 0
	for y in range(0, h, 2):
		var i := y * w * 3
		for x in range(0, w, 2):
			var unlike := true
			for db in dbs:
				if absi(da[i] - db[i]) <= CH and absi(da[i + 1] - db[i + 1]) <= CH and absi(da[i + 2] - db[i + 2]) <= CH:
					unlike = false
					break
			if unlike:
				bad += 1
			seen += 1
			i += 6
	return float(bad) / float(maxi(1, seen))


## What is on the screen besides the world: every panel of the interface with its place, the view, the season.
func _scene() -> Dictionary:
	var d := {"view %s %s" % [g.cam.position, g.cam.zoom]: true, "season " + str(g.sim.season()): true}
	for c in g.hud.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and (c is Panel or c is PanelContainer or c is ColorRect or c is TextureRect) \
				and not g.hud.buttons.is_ancestor_of(c) and c.size.x * c.size.y > 4000.0 and c != g.hud.msg_frame:
			d["%s %s" % [c.get_class(), Rect2i(c.get_global_rect())]] = true
	return d


## What came and what went, in words ("" = nothing).
func _changed(a: Dictionary, b: Dictionary) -> String:
	return ", ".join(b.keys().filter(func(k): return not a.has(k)).map(func(k): return "+ " + k) \
		+ a.keys().filter(func(k): return not b.has(k)).map(func(k): return "- " + k))


## The picture with these switches on against refs (replaced by new ones if the scene itself has changed: see the top).
func _compare(on_keys: Array, tag: String, refs: Array, what: String, limit: float, run_clock: bool = false) -> void:
	var f := _differ(await _shot(on_keys, tag, run_clock), refs)
	for again in 3:
		if f <= limit:
			break
		var control := _differ(await _shot([], tag + "_control", run_clock), refs)
		print("  (%s: %.4f%% differ; with nothing switched straight after: %.4f%%)" % [what, f * 100.0, control * 100.0])
		var what_changed := _changed(_refs_scene, _scene())
		print("  (came or went since the references: %s)" % (what_changed if what_changed != "" else "nothing"))
		if what_changed == "" or (control <= limit and not on_keys.is_empty()):
			break                    # (the switch it is)
		refs.assign(await _refs(tag + "_again%d" % again, run_clock))
		f = _differ(await _shot(on_keys, tag + "_again%d" % again, run_clock), refs)
	print("%-40s %.4f%% of the pixels differ (limit %.2f%%)" % [what, f * 100.0, limit * 100.0])
	check(f <= limit, "%s: %.3f%% of the pixels differ, more than %.2f%%" % [what, f * 100.0, limit * 100.0])


## REFS pictures with nothing switched on, a moment apart.
func _refs(tag: String, run_clock: bool = false) -> Array:
	var r := []
	for i in REFS:
		r.append(await _shot([], "%s_ref%d" % [tag, i], run_clock))
	_refs_scene = _scene()
	return r


func _freeze() -> void:
	Engine.time_scale = 0.0
	var same := 0
	var t0: int = g.sim.tick
	for i in 120:
		await get_tree().process_frame
		same = same + 1 if g.sim.tick == t0 else 0
		t0 = g.sim.tick
		if same >= 8:
			break


func _ready() -> void:
	out = OS.get_environment("OUT")
	if out != "":
		DirAccess.make_dir_recursive_absolute(out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	for k in SWITCHES + ["multi_core", "view_threads"]:
		Settings.set_v(k, false)           # (whatever BD_SET forced: this test does its own switching)
	Settings.set_v("minimap_rate", 2)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	Kit.make_stage(get_tree()).add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	g = main.game
	g.hud.msg_frame.modulate.a = 0.0           # (messages come and go: not in the pictures)
	g._over_world = false                      # (nor what the pointer is on)
	g._wildlife.off = true                     # (nor the ducks and butterflies: they go about on their own clock)
	var s: Sim = g.sim
	var me: int = g.my_slot
	var st: Vector2i = s.start_tiles[me]
	var c: Vector2i = st + Vector2i(7, 3)
	# buildings (one damaged, one half built), a wall, a road, walking soldiers, villagers with loads
	var built := []
	for want in [["house", Vector2i(0, 0), true], ["storehouse", Vector2i(4, 1), true], ["barracks", Vector2i(1, 5), true],
			["house", Vector2i(-4, 2), false]]:
		var at: Vector2i = c + want[1]
		var done := false
		for r in range(0, 6):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if not done and s.area_free(at.x + dx - 1, at.y + dy - 1, 5):
						built.append(s.spawn_building(me, want[0], at.x + dx, at.y + dy, want[2]))
						done = true
	check(built.size() == 4, "four buildings placed")
	if built.size() == 4:
		built[1]["hp"] = maxi(1, int(built[1]["hp"]) / 3)
		built[3]["prog"] = int(s.stat(built[3], "build_time", 20) * 10 * 1000 * 0.6)
	for k in 7:
		if s.area_free(c.x - 2 + k, c.y + 9, 1):
			s.spawn_building(me, "palisade", c.x - 2 + k, c.y + 9, true)
	for dx in range(-6, 10):
		var i: int = (c.y - 5) * s.N + c.x + dx
		if s.occ[i] == 0:
			s.roads[i] = true
	s.roads_ver += 1
	var ids := []
	for k in 18:
		var u: Dictionary = s.spawn_unit(me, "axeman" if k % 3 else "spearman", c.x - 3 + k % 6, c.y - 3 + k / 6)
		ids.append(u["id"])
		if k % 2 == 0:
			u["hp"] = maxi(1, int(u["hp"]) * (3 + k % 5) / 9)
	for k in 6:
		var v: Dictionary = s.spawn_unit(me, "villager", c.x + 8, c.y - 2 + k)
		v["carry_n"] = 5
		v["carry_t"] = ["food", "wood", "clay", "metal"][k % 4]
		ids.append(v["id"])
	for i in ids.size():
		var b: Dictionary = built[i % built.size()]
		g.send({"t": "move", "ids": [ids[i]], "x": int(b["tx"]) + (5 if i % 2 else -3), "y": int(b["ty"]) + (4 if i % 4 < 2 else -3)})
	var trees := 0
	for e in s.ents.values():
		if e["k"] == "r" and e.get("rtype", "") == "wood" and absi(int(e["tx"]) - c.x) < 14 and absi(int(e["ty"]) - c.y) < 14:
			trees += 1
	check(trees >= 3, "trees in the picture (%d)" % trees)
	g.cam.zoom = Vector2(1.0, 1.0)
	g.cam.position = g.iso(c.x + 2.5, c.y + 2.5)
	await get_tree().create_timer(2.2).timeout

	# ---- part 1: held still, units mid-walk
	await _freeze()
	var refs: Array = await _refs("still")
	await _compare(["gpu_units"], "gpu_units", refs, "gpu_units", LIMIT)
	Settings.values["gpu_units"] = true
	Settings.changed.emit()
	var plain := 0
	for i in 60:           # (the meshes are filled in one of the next frames, whichever that is on this PC)
		await _frames(1)
		plain = 0
		for b in g._gu_bands:
			for mt in b[2]:
				plain += (mt[0] as MultiMesh).instance_count
		if plain >= 6:
			break
	check(plain >= 6, "gpu_units drew units from its meshes (%d)" % plain)
	# one mesh per depth row, all drawn from the units' atlas (kept within 2048 x 2048)
	var one_each := true
	for b in g._gu_bands:
		one_each = one_each and b[2].size() == 1 and b[2][0][1] == g._gu_atlas
	check(one_each and g._gu_atlas != null, "gpu_units: one mesh per row, from the atlas (%d rows)" % g._gu_bands.size())
	var asz: Vector2 = g._gu_atlas.get_size() if g._gu_atlas != null else Vector2(99999, 0)
	check(asz.x <= 2048 and asz.y <= 2048, "gpu_units: atlas %dx%d" % [asz.x, asz.y])
	# the records of a row in the sorted pass's order (depth, then id), each unit's load right after it
	var ub := PackedFloat32Array()
	var ks := PackedInt64Array()
	for r in [[3, 800.0, 9, false], [3, 790.0, 50, true], [2, 600.0, 4, false], [3, 800.0, 7, false]]:
		var at: int = ub.size() / g.GU_FLOATS
		var one := PackedFloat32Array()
		one.resize(g.GU_FLOATS)
		one.fill(float(r[2]))
		ub.append_array(one)
		if r[3]:
			one.fill(-float(r[2]))
			ub.append_array(one)
		ks.append(g._gu_key(r[0], r[1], r[2], r[3], at))
	var ord: Array = g._gu_order(ub, ks)
	var seq: Array = []
	for ob in ord:
		var pb: PackedFloat32Array = ob[1]
		for i in range(0, pb.size(), g.GU_FLOATS):
			seq.append(int(pb[i]))
	check(ord.size() == 2 and int(ord[0][0]) == 2 and seq == [4, 50, -50, 7, 9], "gpu_units: band order %s" % str(seq))
	await _compare(["gpu_units", "gpu_statics"], "gpu_statics", refs, "gpu_units + gpu_statics", LIMIT)
	await _compare(["gpu_static"], "gpu_static", refs, "gpu_static", LIMIT)
	await _compare(["gpu_units", "gpu_statics", "gpu_static", "gpu_minimap_fog", "gpu_weather"], "all", refs, "all drawing switches (still)", LIMIT)
	await _compare([], "still_same", refs, "nothing switched (still)", LIMIT)

	# ---- a cached bucket's signature follows a building's owner; the units' table of buildings by row
	_switch(["gpu_units", "gpu_statics"])
	g.queue_redraw()
	await _frames(6)
	var sig_ok := false
	var sig_seen := false
	var fogged: bool = g.vision != null and not g.vision.reveal_all
	for ck in g._gs_cell:
		var cell: Array = g._gs_cell[ck]
		if cell[4].is_empty() or not g.sim.ents.has(cell[4][0]):
			continue
		sig_seen = true
		var be: Dictionary = g.sim.ents[cell[4][0]]
		var was: int = be["owner"]
		var s0: int = g._gs_sig(ck, cell[4], g.sim._rgrid.values(), g.sim._bgrid, g.sim.ents, fogged)
		be["owner"] = 1 - was
		var s1: int = g._gs_sig(ck, cell[4], g.sim._rgrid.values(), g.sim._bgrid, g.sim.ents, fogged)
		be["owner"] = was
		sig_ok = s0 == cell[0] and s1 != s0
		break
	check(sig_seen and sig_ok, "gpu_statics: a bucket's signature changes when a building in it changes owner")
	var cbs: Array = g._gs_cells(g._gs_area)
	var bt: Dictionary = g._gu_btab(cbs[0], cbs[1], cbs[2], cbs[3])
	var bt_ok := not bt.is_empty()
	for row in bt:
		var arr: PackedFloat64Array = bt[row]
		for q in range(0, arr.size(), 4):
			if floori(arr[q] / 256.0) != int(row) or not g.sim.ents.has(int(arr[q + 1])):
				bt_ok = false
	check(bt_ok, "gpu_units: the buildings in view are listed by depth row (for units standing behind one of their own row)")

	# ---- part 2: the clock running, everyone standing (fog and minimap only refresh with the clock)
	_switch([])
	Engine.time_scale = 1.0
	g.send({"t": "stop", "ids": ids})
	for i in 200:
		await get_tree().create_timer(0.2).timeout
		var moving := 0
		for id in ids:
			if s.ents.has(id) and str(s.ents[id].get("st", "idle")) != "idle":
				moving += 1
		if moving == 0:
			break
	refs = await _refs("run", true)
	await _compare(["fog_spread"], "fog_spread", refs, "fog_spread", LIMIT_RUN, true)
	await _compare(["gpu_minimap_fog"], "gpu_minimap_fog", refs, "gpu_minimap_fog", LIMIT_RUN, true)
	await _compare(SWITCHES, "run_all", refs, "all six switches (clock running)", LIMIT_RUN, true)
	await _compare([], "run_same", refs, "nothing switched (clock running)", LIMIT_RUN, true)

	# ---- part 3: winter, held still
	_switch([])
	s.season_ticks = s.tick + 50000
	var order_s: Array = s.D["game"]["seasons"].get("order", [])
	s.season_shift = posmod(order_s.find("winter") - (s.tick / s.season_ticks), maxi(1, order_s.size()))
	check(s.season() == "winter", "winter came")
	await _frames(30)
	await _freeze()
	refs = await _refs("winter")
	await _compare(["gpu_static"], "winter_gpu_static", refs, "gpu_static (winter)", LIMIT_SNOW)
	await _compare(["gpu_weather"], "winter_gpu_weather", refs, "gpu_weather (winter)", LIMIT_SNOW)
	await _compare(SWITCHES, "winter_all", refs, "all six switches (winter)", LIMIT_SNOW)
	await _compare([], "winter_same", refs, "nothing switched (winter)", LIMIT_SNOW)

	_switch([])
	Engine.time_scale = 1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("===== gpu_switches_qa: %d passed, %d failed =====" % [passes, fails])
	get_tree().quit(1 if fails else 0)
