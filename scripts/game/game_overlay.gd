extends "res://scripts/game/game_fx.gd"
## Part 9: the screen overlay over the world: progress and health bars, hover cards, labels while placing,
## the turn card, the F10 debug view.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.


## Called by the screen overlay: progress bars above buildings.
func draw_overlay(ci: CanvasItem) -> void:
	var _t0 := Time.get_ticks_usec()
	_draw_weather(ci)
	_draw_overlay_inner(ci)
	_perf("overlay", _t0)


func _draw_overlay_inner(ci: CanvasItem) -> void:
	_draw_loot(ci)
	_draw_hover_card(ci)
	_draw_worker_slots(ci)
	_draw_soil_label(ci)
	_draw_wall_label(ci)
	_draw_row_label(ci)
	_draw_splashes(ci)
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
	_overlay_lists()
	for id in _ov_bars:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty():
			continue
		# a wall is many little pieces: only show their bars when they're selected
		if sim.bdef(e).get("line", false) and not (id in selected):
			continue
		if vision != null and not vision.reveal_all and not vision.can_see(e):
			continue
		if not view.has_point(to_screen(iso(e["tx"], e["ty"]))):
			continue
		var n := sim.size_of(e)
		var top := to_screen(_building_top(e))
		if not view.has_point(top):
			continue
		if not e["done"]:
			var total := sim.stat(e, "build_time", 20) * Sim.TPS * 1000
			var frac := clampf(float(e["prog"]) / maxf(total, 1.0), 0.0, 1.0)
			_progress_bar(ci, top + Vector2(0, -16), 64.0 + n * 16.0, frac, Color8(240, 196, 100), "%d%%" % int(frac * 100), null)
		elif e["owner"] == my_slot and e["queue"].size() > 0:
			var q: Dictionary = e["queue"][0]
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
			var frac2 := clampf(float(e["qprog"]) / maxf(need, 1.0), 0.0, 1.0)
			var label := "+%d" % (e["queue"].size() - 1) if e["queue"].size() > 1 else ""
			_progress_bar(ci, top + Vector2(10, -14), 48.0 + n * 12.0, frac2, Color8(110, 190, 210), label,
				Mods.team_tex(icon_path, Mods.team_color(my_slot)) if icon_path != "" else null)


## The buildings that might carry a bar, picked out once per game step (what decides it only changes
## with a step) instead of going through every building on the map every frame. Only ids are kept,
## in the order the buildings come (so the bars overlap as before); the tables are re-read each frame.
## _ov_bars: being built, or mine with something queued. _ov_hurt: built and hit lately or damaged
## (whether it's selected, and the "always show health" setting, are still checked every frame).
var _ov_key := []
var _ov_bars: Array = []
var _ov_hurt: Array = []
func _overlay_lists() -> void:
	var key := [sim.tick, sim.get_instance_id(), my_slot, sim.ents.size()]
	if key == _ov_key:
		return
	var known: bool = not _ov_key.is_empty() and _ov_key[1] == key[1] and _ov_key[2] == my_slot      # (the last lists are of this game)
	var aside := aside_state("bars")
	if aside == 1:
		var done := _ov_job
		_ov_job = {}
		if done.get("ok", false) == true and known:
			_ov_bars = done["bars"]
			_ov_hurt = done["hurts"]
		_drop_later([done])
	if known and (just_landed() or aside == 0):
		return                    # (the frame a step is taken over in has enough to do: next frame)
	if known and can_read_aside():
		_ov_key = key
		_ov_job = _ov_job_of()
		read_aside("bars", _ov_run.bind(_ov_job, vision._nv_aside))
		return
	if known and not may_run("bars"):
		return
	var _t0 := Time.get_ticks_usec()
	_ov_key = key
	_ov_bars = []
	_ov_hurt = []
	var recent := 15 * Sim.TPS
	var ents: Dictionary = sim.ents
	if vision != null and vision._nv != null:
		var job := _ov_job_of()
		if vision._nv.bar_lists(job) == true:
			_ov_bars = job["bars"]
			_ov_hurt = job["hurts"]
			_perf("overlay:lists", _t0)
			return
	for p in sim.players:
		for id in sim.buildings_of(p.slot):
			var e: Dictionary = ents.get(id, {})
			if e.is_empty():
				continue
			if not e["done"] or (e["owner"] == my_slot and not e["queue"].is_empty()):
				_ov_bars.append(id)
			if e["done"] and (sim.tick - int(e.get("hurt", -100000)) < recent or e["hp"] < sim.max_hp(e)):
				_ov_hurt.append(id)
	_perf("overlay:lists", _t0)


var _ov_job := {}


func _ov_job_of() -> Dictionary:
	return {"ents": sim.ents, "tick": sim.tick, "recent": 15 * Sim.TPS, "my_slot": my_slot, "owned": sim._owned_b, "players": sim.players}


static func _ov_run(job: Dictionary, nat) -> void:
	job["ok"] = nat.bar_lists(job)


## A line of text on a dark plate edged in `col`, its text the same colour lightened, centred on c.
func _label(ci: CanvasItem, c: Vector2, txt: String, col: Color, lighten := 0.3) -> void:
	var f := UITheme.font()
	var r := _label_rect(c, txt)
	ci.draw_rect(r, Color(0.12, 0.08, 0.05, 0.85))
	ci.draw_rect(r, col, false, 2.0)
	ci.draw_string(f, Vector2(r.position.x + 8, c.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col.lightened(lighten))


func _label_rect(c: Vector2, txt: String) -> Rect2:
	var tw := UITheme.font().get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	return Rect2(c.x - tw / 2.0 - 8, c.y - 15, tw + 16, 22)


func _draw_outpost_label(ci: CanvasItem) -> void:
	var l := _outpost_label()
	if not l.is_empty():
		_label(ci, l[0], l[1], l[2])


## Placing an outpost: which ruin it would claim, and what that gives. [middle, text, colour], [] for none.
func _outpost_label() -> Array:
	if placing == "" or not Mods.data.buildings.get(placing, {}).get("needs_ruin", false):
		return []
	var pt := _placement_tile()
	var r := sim.ruin_for_outpost(pt.x, pt.y)
	var txt := "Build right beside a ruin (yellow) to claim it"
	var col := Color8(240, 200, 110)
	if not r.is_empty():
		var rd: Dictionary = sim.bdef(r)
		txt = "Claims the %s: %s" % [rd.get("name", ""), rd.get("ruin", {}).get("bonus", "")]
		col = Color8(150, 230, 120)
	return [to_screen(iso(pt.x + 0.5, pt.y + 0.5)) + Vector2(0, 30), txt, col]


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
	var col := Color8(150, 230, 120) if afford or wall_anchor.x < 0 else Color8(240, 120, 100)
	_label(ci, c, txt, col)


func _draw_row_label(ci: CanvasItem) -> void:
	var l := _row_label()
	if not l.is_empty():
		_label(ci, l[0], l[1], l[2])


## While dragging out a row of houses: how many will be placed and what they cost altogether.
func _row_label() -> Array:
	if placing == "" or row_anchor.x < 0 or not Mods.data.buildings.get(placing, {}).get("drag_row", false):
		return []
	var plan := row_plan()
	var n: int = plan[2].filter(func(b): return b).size()
	var skipped: int = plan[0].size() - n
	var cost: Dictionary = sim.build_cost(my_slot, placing)
	var nm := str(Mods.data.buildings[placing].get("name", placing)).to_lower()
	var txt := "%d %s%s  -  %s" % [n, nm, "" if n == 1 else "s", ", ".join(cost.keys().map(func(r): return "%d %s" % [int(cost[r]) * n, r]))]
	if skipped > 0:
		txt += "  (%d can't be placed)" % skipped
	# above the middle of the row
	var sp: Array = plan[0]
	var mid: Vector2 = (Vector2(sp[0]) + Vector2(sp[sp.size() - 1])) / 2.0 + Vector2(1, 1)
	var c := to_screen(iso(mid.x, mid.y)) - Vector2(0, 64)
	var col := Color8(150, 230, 120) if skipped == 0 else Color8(240, 190, 100)
	return [c, txt, col]


func _draw_soil_label(ci: CanvasItem) -> void:
	var l := _soil_label()
	if not l.is_empty():
		_label(ci, l[0], l[1], l[2], 0.35)


## Placing a farm: the soil under it and what that means for output.
func _soil_label() -> Array:
	if placing == "" or not Mods.data.buildings.get(placing, {}).has("resource"):
		return []
	var n := int(Mods.data.buildings[placing].get("size", 1))
	var pt := _placement_tile()
	if not sim.inb(pt.x, pt.y):
		return []
	var s := sim.soil_of_area(pt.x, pt.y, n)
	var c := to_screen(iso(pt.x + n / 2.0, pt.y + n / 2.0)) + Vector2(0, 26)
	var txt := "Soil %d%%  -  farm output %d%%" % [s, int(round(sim.soil_mul(s) * 100))]
	return [c, txt, soil_color(s, 1.0)]


## Someone fell in when a bridge went down: rings spreading on the water and a few drops thrown up.
func _draw_splashes(ci: CanvasItem) -> void:
	for sf in sim.splash_fx:
		var age := (tick_f() - int(sf.tick)) / Sim.TPS
		if age > 1.6 or age < 0.0:
			continue
		if vision != null and not vision.reveal_all and not vision.is_explored(int(sf.x) / Sim.M, int(sf.y) / Sim.M):
			continue
		var p := to_screen(iso(float(sf.x) / Sim.M, float(sf.y) / Sim.M))
		var z: float = cam.zoom.x * get_tree().root.content_scale_factor
		for k in 3:
			var t := age - k * 0.25
			if t < 0.0:
				continue
			var r := (4.0 + t * 26.0) * z
			var a := clampf(1.0 - t / 1.2, 0.0, 1.0) * 0.85
			ci.draw_set_transform(p, 0, Vector2(1, 0.5))
			ci.draw_arc(Vector2.ZERO, r, 0, TAU, 28, Color(0.92, 0.97, 1.0, a), 1.5 * z)
			ci.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		if age < 0.6:
			for k in 6:
				var ang := TAU * k / 6.0 + 0.4
				var h := sin(age / 0.6 * PI) * 16.0 * z
				var d := (3.0 + age * 18.0) * z
				ci.draw_circle(p + Vector2(cos(ang) * d, sin(ang) * d * 0.5 - h), 1.6 * z, Color(0.9, 0.96, 1.0, 1.0 - age / 0.6))


## Plunder from a fallen storehouse or Village Center: the haul rises off the ruins for a few
## seconds, gold "+120 wood..." for whoever took it, red "-120 wood..." for whoever lost it.
func _draw_loot(ci: CanvasItem) -> void:
	if sim.loot_fx.is_empty():
		return
	var f := UITheme.font()
	for lf in sim.loot_fx:
		var age := (tick_f() - int(lf.tick)) / Sim.TPS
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
	if e["k"] == "r":
		var rd: Dictionary = sim.D.resources.get(e["type"], {})
		title = str(rd.get("name", e["type"]))
		desc = str(rd.get("desc", ""))
		if rd.get("obstacle", false):
			sub = "Impassable"
		elif rd.get("huntable", false) and e.get("alive", false):
			sub = "Wild animal" + ("  -  fights back when hurt" if rd.has("aggressive") else "")
			stat = "%d food  -  takes %d spear%s" % [int(e["amount"]), int(rd.get("hp", 1)), "" if int(rd.get("hp", 1)) == 1 else "s"]
		else:
			stat = "%d %s left" % [int(e["amount"]), str(rd.get("type", ""))]
	else:
		var d: Dictionary = sim.udef(e) if e["k"] == "u" else sim.bdef(e)
		title = str(d.get("name", e["type"]))
		desc = str(d.get("description", ""))
		if e["owner"] >= 0 and e["owner"] < sim.players.size():
			var p: Dictionary = sim.players[e["owner"]]
			sub = "Yours" if e["owner"] == my_slot else (str(p.name) + ("  (ally)" if not sim.is_enemy(my_slot, e["owner"]) else "  (enemy)"))
			col = Mods.team_color(e["owner"]).lightened(0.35)
		stat = "HP %d/%d" % [int(e["hp"]), int(sim.max_hp(e))]
		if e["k"] == "b" and not e["done"]:
			stat += "  -  being built"
		if e["k"] == "b" and e.get("locked", false):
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
		var at: Vector2 = to_screen(unit_screen(e)) + Vector2(0, 16) if e["k"] == "u" else to_screen(_building_top(e)) + Vector2(0, -30)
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
	if e["k"] == "u":
		var s := "%s %s" % [e["type"], e["st"]]
		if int(e.get("tgt", 0)) != 0:
			s += ">%d" % int(e["tgt"])
		if int(e.get("carry_n", 0)) > 0:
			s += " %d%s" % [int(e["carry_n"]), str(e["carry_t"]).left(1)]
		if int(e.get("claim", -1)) >= 0:
			s += " c%d" % int(e["claim"])
		return s
	var b := "%s %d/%d" % [e["type"], int(e["hp"]), int(sim.max_hp(e))]
	if not e.get("done", true):
		b += " building"
	if e.get("queue", []).size() > 0:
		b += " q%d" % e["queue"].size()
	return b


## Health bars over buildings that are under attack (hit in the last 15 seconds), and over every
## damaged building with "always show health" on. Drawn on top, so the picture can't hide them.
func _draw_building_health(ci: CanvasItem) -> void:
	var vp := get_viewport_rect().size
	var view := Rect2(Vector2(-100, -100), vp + Vector2(200, 200))
	var recent := 15 * Sim.TPS
	var always: bool = Settings.always_show_health
	var fog := vision != null and not vision.reveal_all
	_overlay_lists()
	for id in _ov_hurt:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty() or not e["done"]:
			continue
		var mx := sim.max_hp(e)
		var hit: bool = sim.tick - int(e.get("hurt", -100000)) < recent
		if not (hit or (always and e["hp"] < mx) or (id in selected and e["hp"] < mx)):
			continue
		if not view.has_point(to_screen(iso(e["tx"], e["ty"]))):
			continue
		if fog and not vision.can_see(e):
			continue
		var n := sim.size_of(e)
		var wall: bool = sim.bdef(e).get("line", false)
		var top := to_screen(_building_top(e)) + Vector2(0, -34 if not e["queue"].is_empty() and e["owner"] == my_slot else -16)
		var frac := clampf(float(e["hp"]) / maxf(1.0, mx), 0.0, 1.0)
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
			var txt := "%d / %d" % [maxi(e["hp"], 0), int(mx)]
			var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			ci.draw_string_outline(f, Vector2(top.x - tw / 2.0, r.position.y - 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color8(30, 20, 14))
			ci.draw_string(f, Vector2(top.x - tw / 2.0, r.position.y - 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color8(250, 236, 200))


const CARD_SECS := 2.5       # how long the card with the ways to face stays after the last turn,
const CARD_FADE := 0.3       # and the part of that in which it fades out
const CARD_GAP := 24.0       # between it and the building in hand
const CARD_PAD := Vector2(14, 13)
const CARD_HEAD := 22.0      # its heading's line
var _card_panel: StyleBoxTexture
var _card_cell: StyleBoxTexture


## How much of the card is there: 1 just after a turn, 0 before the first one and some time after the last.
func _rotate_alpha() -> float:
	if placing == "" or not can_rotate(placing) or not _over_world:
		return 0.0
	return clampf((CARD_SECS - (Time.get_ticks_msec() / 1000.0 - _rot_t)) / CARD_FADE, 0.0, 1.0)


## Just turned the building in hand: a card beside it with every way it can face, the one it will be built facing
## framed in gold. A gate has only the words.
func _draw_rotate_hint(ci: CanvasItem) -> void:
	var alpha := _rotate_alpha()
	if alpha <= 0.0:
		return
	var card := _rotate_card()
	if card.is_empty():
		return
	if _card_panel == null:
		_card_panel = UITheme.stone_panel_thin()
		_card_cell = UITheme.inset()
	var fade := Color(1, 1, 1, alpha)
	_card_panel.modulate_color = fade
	_card_cell.modulate_color = fade
	var box: Rect2 = card.rect
	ci.draw_style_box(_card_panel, box)
	ci.draw_string(UITheme.bold_font(), box.position + CARD_PAD + Vector2(0, 14), _rotate_text(), HORIZONTAL_ALIGNMENT_CENTER,
		box.size.x - CARD_PAD.x * 2.0, 15, Color(UITheme.GOLD_TEXT, alpha))
	if card.path == "":
		return
	var cell: Vector2 = card.cell
	for k in rot_steps(placing):
		var at := box.position + CARD_PAD + Vector2(0, CARD_HEAD) + Vector2(k % int(card.cols), k / int(card.cols)) * (cell + Vector2(6, 6))
		var r := Rect2(at, cell)
		var cur := k == place_rot
		ci.draw_style_box(_card_cell, r)
		ci.draw_rect(r.grow(-3), Color(UITheme.STONE_LINE, (0.55 if cur else 0.2) * alpha))      # (lit, so a dark building shows up)
		var pv := view_art(card.path, k * (VIEW_ANGLES / 4) + _va)      # (as it will look from here)
		var tex := Mods.team_tex(pv[0], Mods.team_color(my_slot))
		if tex != null:
			if pv[1]:
				tex = _flipped(tex)
			var room := cell - Vector2(10, 10)
			var sz := tex.get_size() * minf(room.x / tex.get_width(), room.y / tex.get_height())
			ci.draw_texture_rect(tex, Rect2(at + (cell - sz) / 2.0, sz), false, Color(1, 1, 1, alpha * (1.0 if cur else 0.75)))
		if cur:
			ci.draw_rect(r.grow(1), Color(UITheme.GOLD, alpha), false, 3.0)


func _rotate_text() -> String:
	return "%s: turn" % Settings.key_name("rotate_building")


## The card's place and make: {rect, cols, cell (one picture's field), path (of the pictures, "" for only words)}.
## {}: the building fills so much of the screen that there's no room beside it.
func _rotate_card() -> Dictionary:
	var d: Dictionary = Mods.data.buildings[placing]
	var words := UITheme.bold_font().get_string_size(_rotate_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var path := ""
	if int(d.get("span", 1)) <= 1 and not d.get("sprites", []).is_empty():
		path = civ_art(my_slot, d.sprites[d.sprites.size() - 1])
	var tex: Texture2D = Mods.team_tex(path, Mods.team_color(my_slot)) if path != "" else null
	var cell := Vector2.ZERO
	var makes := [1]      # how many pictures in a row: all in one, or two by two where that has no room
	if tex != null:
		cell = Vector2(82, 10.0 + clampf(72.0 * tex.get_height() / tex.get_width(), 40.0, 96.0))
		makes = [4, 2]
	else:
		path = ""
	var ghost := _ghost_rect()
	var vp := get_viewport_rect().size
	for covered: Array in [hud.covered_rects(), []]:       # (over a panel only if there's no other way: it would lie under it)
		for cols: int in makes:
			var inside := Vector2(words, CARD_HEAD - 4.0)
			if path != "":
				var rows := ceili(rot_steps(placing) / float(cols))
				inside = Vector2(maxf(words, cols * (cell.x + 6.0) - 6.0), CARD_HEAD + rows * (cell.y + 6.0) - 6.0)
			var r := _place_beside(ghost, inside + CARD_PAD * 2.0, vp, covered)
			if r.has_area():
				return {"rect": r, "cols": cols, "cell": cell, "path": path}
	return {}


## Room for something of this size beside `what`, on the screen and clear of the `covered` places: right of it, else
## left, above or below; level with its middle, or moved along just past what is in the way. An empty Rect2: none.
static func _place_beside(what: Rect2, size: Vector2, vp: Vector2, covered: Array) -> Rect2:
	var screen := Rect2(Vector2.ZERO, vp).grow(-6)
	var mid := what.get_center() - size / 2.0
	for side in 4:
		var along := 1 if side < 2 else 0        # (the way it may be moved: up and down beside it, sideways above it)
		var at := mid
		at[1 - along] = what.end[1 - along] + CARD_GAP if side == 0 or side == 3 else what.position[1 - along] - CARD_GAP - size[1 - along]
		var tries := [mid[along]]
		for c: Rect2 in covered:
			tries.append(c.position[along] - size[along] - 6.0)
			tries.append(c.end[along] + 6.0)
		var best := Rect2()
		var off := INF
		for t: float in tries:
			at[along] = clampf(t, screen.position[along], maxf(screen.position[along], screen.end[along] - size[along]))
			var r := Rect2(at.round(), size)
			if absf(at[along] - mid[along]) < off and screen.encloses(r) and not covered.any(func(c: Rect2): return c.intersects(r)):
				best = r
				off = absf(at[along] - mid[along])
		if best.has_area():
			return best
	return Rect2()


## What the building in hand takes on the screen: its footprint, its picture (every house of a row being dragged out)
## and the label that goes with it.
func _ghost_rect() -> Rect2:
	var d: Dictionary = Mods.data.buildings[placing]
	var n := int(d.get("size", 1))
	var pt := _placement_tile()
	var spots: Array = [pt]
	var tex: Texture2D = null
	var gt := _ghost_gate(pt)
	if gt.size() == 2:
		tex = _ghost_gate_tex(gt)
	else:
		tex = Mods.team_tex(_ghost_pic(pt)[0], Mods.team_color(my_slot))
		if row_anchor.x >= 0 and d.get("drag_row", false):
			spots = row_plan()[0]
	var box := Rect2(iso(spots[0].x, spots[0].y), Vector2.ZERO)
	for t in spots + gt:
		for c in [Vector2i.ZERO, Vector2i(n, 0), Vector2i(n, n), Vector2i(0, n)]:
			box = box.expand(iso(t.x + c.x, t.y + c.y))
	if tex != null:
		for t in spots if gt.size() < 2 else [gt[0]]:
			box = box.merge(Rect2(sprite_pos(t.x, t.y, n if gt.size() < 2 else 2, tex), tex.get_size()))
	var r := Rect2(to_screen(box.position), box.size * cam.zoom)
	for l: Array in [_soil_label(), _outpost_label(), _row_label()]:
		if not l.is_empty():
			r = r.merge(_label_rect(l[0], l[1]))
	return r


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
		if not e["done"]:
			var total := sim.stat(e, "build_time", 20) * Sim.TPS * 1000
			stage = 1 if e["prog"] * 2 >= total else 0
		var t := Mods.tex(civ_art(e["owner"], sprites[mini(stage, sprites.size() - 1)]))
		if t == null:
			t = Mods.tex(sprites[mini(stage, sprites.size() - 1)])
		if t:
			# from the footprint's top corner up to the first painted row of the picture
			var nimg := t.get_width() / (2.0 * HALF_W)
			h = t.get_height() - nimg * HALF_H - n * HALF_H - _opaque_top(t)
	return iso(e["tx"], e["ty"]) - Vector2(0, h)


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
	var frac := clampf(float(e["hp"]) / maxf(1.0, mx), 0, 1)
	var p: Vector2
	var w := 16.0
	if e["k"] == "u":
		p = unit_screen(e) + Vector2(-8, -UNIT_H - 4)
	else:
		var n := sim.size_of(e)
		p = iso(e["tx"], e["ty"]) + Vector2(-n * 10, -18)
		w = n * 20.0
	draw_rect(Rect2(p, Vector2(w, 3)), Color(0, 0, 0, 0.7))
	var col := Color(0.3, 0.9, 0.3) if e["owner"] == my_slot else (Color(0.9, 0.3, 0.3) if e["owner"] < 0 or sim.is_enemy(my_slot, e["owner"]) \
		else Color(0.35, 0.65, 0.95))   # allies blue
	draw_rect(Rect2(p + Vector2(0.5, 0.5), Vector2((w - 1) * frac, 2)), col)
