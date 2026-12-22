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


## While dragging out a row of houses: how many will be placed and what they cost altogether.
func _draw_row_label(ci: CanvasItem) -> void:
	if placing == "" or row_anchor.x < 0 or not Mods.data.buildings.get(placing, {}).get("drag_row", false):
		return
	var plan := row_plan()
	var n: int = plan[2].filter(func(b): return b).size()
	var skipped: int = plan[0].size() - n
	var cost: Dictionary = sim.build_cost(my_slot, placing)
	var nm := str(Mods.data.buildings[placing].get("name", placing)).to_lower()
	var txt := "%d %s%s  -  %s" % [n, nm, "" if n == 1 else "s", ", ".join(cost.keys().map(func(r): return "%d %s" % [int(cost[r]) * n, r]))]
	if skipped > 0:
		txt += "  (%d can't be placed)" % skipped
	# above the middle of the row (the card for turning it sits by the mouse)
	var sp: Array = plan[0]
	var mid: Vector2 = (Vector2(sp[0]) + Vector2(sp[sp.size() - 1])) / 2.0 + Vector2(1, 1)
	var c := to_screen(iso(mid.x, mid.y)) - Vector2(0, 64)
	var f := UITheme.font()
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var r := Rect2(c.x - tw / 2.0 - 8, c.y - 15, tw + 16, 22)
	var col := Color8(150, 230, 120) if skipped == 0 else Color8(240, 190, 100)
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
