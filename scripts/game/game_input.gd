extends "res://scripts/game/game_view.gd"
## Part 4: mouse and keys, commands, sounds and alerts, cursor, placing buildings and walls.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.



# ================================================================ input


func _input(ev: InputEvent) -> void:
	if Settings.benchmarking:
		return      # (the benchmark plays by itself: a key or click must not pause it, open a menu or give orders)
	if ev is InputEventKey and (ev.keycode == KEY_SHIFT or ev.physical_keycode == KEY_SHIFT):
		shift_down = ev.pressed
	# menus get the mouse first; if it reaches _unhandled_input it's over the map
	if ev is InputEventMouseMotion:
		_over_world = false
	# the scoreboard key (Tab) is caught here, before the menus' own use of Tab (moving between buttons),
	# but not while typing (chat) or setting keys in Settings
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.is_action("scoreboard") \
			and not (get_viewport().gui_get_focus_owner() is LineEdit) and not hud.settings_open():
		hud.toggle_scoreboard()
		get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	if Sfx.world == self:
		Sfx.world = null
	_stop_step_thread()      # (waits for a step still under way on the second core)
	if rec and sim and sim.tick > 0:
		rec.save("", true)
	Cursors.set_cursor("arrow")
	Mods.set_slot_colors([])


func _unhandled_input(ev: InputEvent) -> void:
	if sim == null or Settings.benchmarking:
		return
	if ev is InputEventMouseMotion:
		_over_world = true
		# hold the middle mouse button and drag: grab the map and move it, 1:1 with the mouse (CAM-3)
		if _pan_drag and cam:
			cam.position -= (ev as InputEventMouseMotion).relative / cam.zoom
			_clamp_camera()
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_MIDDLE:
		_pan_drag = (ev as InputEventMouseButton).pressed
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		# Shift + mouse wheel while placing turns the building (instead of zooming)
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and mb.pressed and mb.shift_pressed \
				and placing != "" and can_rotate(placing):
			_turn_placing()
			get_viewport().set_input_as_handled()
			return
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and mb.pressed:
			var zin := mb.button_index == MOUSE_BUTTON_WHEEL_UP
			if Settings.get_v("invert_zoom"):
				zin = not zin
			var f := 1.0 + 0.12 * float(Settings.get_v("zoom_speed"))
			zoom_at(clampf(zoom_level * (f if zin else 1.0 / f), 0.6, 4.0), get_viewport().get_mouse_position())
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and not rally_ids.is_empty():
				_place_rally(mb.shift_pressed)
			elif mb.pressed:
				if placing != "":
					if Mods.data.buildings.get(placing, {}).get("line", false):
						_place_wall(mb.shift_pressed)
					elif Mods.data.buildings.get(placing, {}).get("drag_row", false):
						row_anchor = _placement_tile()      # placed when the button comes up (a row if dragged)
					else:
						_place_building(mb.shift_pressed)
				else:
					dragging = true
					_dbl = mb.double_click
					drag_start = mouse_world()
			elif row_anchor.x >= 0 and placing != "":
				var spots: Array = row_plan()[0]
				if spots.size() <= 1:
					row_anchor = Vector2i(-1, -1)
					_place_building(mb.shift_pressed)
				else:
					_place_row(mb.shift_pressed)
			elif dragging:
				dragging = false
				_finish_select(mb.shift_pressed or mb.ctrl_pressed)    # Shift or Ctrl: add to the group
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if not _cancel_placing():
				_context_command()
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.keycode == KEY_ESCAPE:
			if hud.settings_open():
				return
			if hud.score_panel.visible:
				hud.score_panel.visible = false
			elif hud.big_map.visible:
				hud.close_big_map()
			elif hud.market.visible:
				hud.market.visible = false
			elif hud.tree.visible:
				hud.tree.visible = false
			elif not _cancel_placing():
				hud.toggle_menu()
		elif ev.is_action("rotate_building") and placing != "":
			_turn_placing()
		elif ev.is_action("view_left"):
			turn_view(-1)
		elif ev.is_action("view_right"):
			turn_view(1)
		elif ev.is_action("open_upgrades"):
			hud.toggle_tree()
		elif ev.is_action("delete_selected"):
			var mine := selected.filter(func(id): return sim.ents.has(id) and sim.ents[id].owner == my_slot)
			if mine.size() > 0:
				send({"t": "delete", "ids": mine})
		elif ev.is_action("select_capital"):
			_go_capital()
		elif ev.is_action("toggle_map"):
			hud.toggle_big_map()
		elif ev.is_action("call_to_arms"):
			call_to_arms()
		elif ev.is_action("back_to_work"):
			back_to_work()
		elif ev.is_action("idle_villager"):
			if next_idle_villager():
				Sfx.play("ui_select")
		elif ev.is_action("jump_alert"):
			if last_alert_pos != null:
				cam.position = last_alert_pos
		elif ev.is_action("toggle_pause"):
			if not Net.online:
				paused = not paused
		elif ev.is_action("bug_note"):
			open_bug_note()
		elif ev.is_action("bug_report"):
			save_bug_report()
		elif ev.is_action("debug_view"):
			debug_view = not debug_view


## Right-click or Esc while placing something: one step back. False if nothing was being placed.
func _cancel_placing() -> bool:
	if not rally_ids.is_empty():
		rally_ids = []
	elif placing == "":
		return false
	elif wall_anchor.x >= 0:
		wall_anchor = Vector2i(-1, -1)
	elif row_anchor.x >= 0:
		row_anchor = Vector2i(-1, -1)
	else:
		placing = ""
	return true


## Villagers fight: the selected ones, or every villager if none are selected.
func call_to_arms() -> void:
	var vils := _my_selected_units().filter(func(id): return "civilian" in sim.udef(sim.ents[id]).get("tags", []))
	if vils.is_empty():
		send({"t": "to_arms", "all": true})
	else:
		send({"t": "to_arms", "ids": vils})
	Sfx.play("ui_command")


func back_to_work(all := false) -> void:
	if all:
		send({"t": "back_to_work", "all": true})
	else:
		send({"t": "back_to_work", "ids": _my_selected_units()})
	Sfx.play("ui_command")


## Select the next villager with nothing to do (cycling through them) and look at them.
func next_idle_villager() -> bool:
	var idle := []
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e["k"] == "u" and e["owner"] == my_slot and e["st"] == "idle" and int(sim.udef(e).get("carry", 0)) > 0:
			idle.append(id)
	if idle.is_empty():
		return false
	var at := -1
	if selected.size() == 1:
		at = idle.find(selected[0])
	var id: int = idle[(at + 1) % idle.size()]
	selected = [id]
	cam.position = unit_screen(sim.ents[id])
	return true


func _go_capital() -> void:
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e["k"] == "b" and e["owner"] == my_slot and sim.bdef(e).get("is_capital", false):
			selected = [id]
			cam.position = iso(e["tx"] + 1.5, e["ty"] + 1.5)
			return
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e["k"] == "u" and e["owner"] == my_slot and "leader" in sim.udef(e).get("tags", []):
			selected = [id]
			cam.position = unit_screen(e)
			return


# ================================================================ sounds and alerts
func _event_sound(ev: Dictionary) -> void:
	var m: String = ev["msg"]
	if ev["slot"] != my_slot and not m.contains("founded"):
		return
	if m.ends_with(" finished."):
		Sfx.play("build_done")
	elif m.begins_with("Researched") or m.contains("founded"):
		Sfx.play("research_done")
	elif m.contains("was destroyed"):
		Sfx.play("destroyed")
	elif m.begins_with("Your people are starving"):
		Sfx.play("alert")


func _update_cursor() -> void:
	var want := "arrow"
	hover_id = 0
	if not rally_ids.is_empty() and _over_world and not hud.menu_open():
		Cursors.set_cursor("flag")
		return
	if _over_world and placing == "" and not dragging and not hud.menu_open() and not hud.tree.visible:
		var tg := pick(mouse_world())
		if not tg.is_empty():
			hover_id = tg["id"]
			var units := _my_selected_units()
			if units.size() > 0:
				want = cursor_for(units, tg)
	Cursors.set_cursor(want)


## Which tool cursor to show for these units over this target.
func cursor_for(units: Array, tg: Dictionary) -> String:
	var ud := units.map(func(id): return sim.udef(sim.ents[id]))
	if tg["owner"] >= 0 and sim.is_enemy(my_slot, tg["owner"]):
		return "sword" if ud.any(func(d): return float(d.get("attack", 0)) > 0) else "arrow"
	var can_gather: bool = ud.any(func(d): return int(d.get("carry", 0)) > 0)
	var can_build: bool = ud.any(func(d): return d.get("can_build", false))
	if tg["k"] == "r" and can_gather:
		var rd: Dictionary = Mods.data.resources.get(tg["type"], {})
		if rd.get("huntable", false):
			return "spear"
		return TOOL_CURSORS.get(str(rd.get("action", "pick")), "sickle")
	if tg["k"] == "b" and tg["owner"] == my_slot:
		var bd: Dictionary = sim.bdef(tg)
		if not tg["done"] and can_build:
			return "hammer"
		if tg["done"] and bd.has("resource") and can_gather:
			return TOOL_CURSORS.get(str(bd.get("gather_action", "farm")), "sickle")
	return "arrow"


## Two little villager figures made from the villager sprite: one filled in, one just an outline.
func _make_slot_icons() -> void:
	var d: Dictionary = Mods.data.units.get("villager", {})
	var tex := Mods.tex(d.get("sprite", ""))
	if tex == null:
		return
	var src := tex.get_image()
	src.convert(Image.FORMAT_RGBA8)
	var fw := src.get_width() / maxi(1, int(d.get("frames", 5)))
	var fh := src.get_height() / maxi(1, int(d.get("rows", 1)))
	var frame := src.get_region(Rect2i(0, 0, fw, fh))
	var used := frame.get_used_rect()
	frame = frame.get_region(used.grow(2).intersection(Rect2i(0, 0, fw, fh)))
	var w := frame.get_width()
	var h := frame.get_height()
	var full := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var empty := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var solid := func(x: int, y: int) -> bool:
		return x >= 0 and y >= 0 and x < w and y < h and frame.get_pixel(x, y).a > 0.5
	for y in h:
		for x in w:
			if solid.call(x, y):
				full.set_pixel(x, y, Color8(246, 206, 112))
				empty.set_pixel(x, y, Color(0.55, 0.53, 0.5, 0.22))
			elif solid.call(x + 1, y) or solid.call(x - 1, y) or solid.call(x, y + 1) or solid.call(x, y - 1):
				full.set_pixel(x, y, Color8(46, 28, 16))
				empty.set_pixel(x, y, Color8(168, 164, 156))
	_slot_full = ImageTexture.create_from_image(full)
	_slot_empty = ImageTexture.create_from_image(empty)


## How many villager spots to show over a building: a farm's worker limit, or for a
## building site a sensible crew size (more builders can still help; they show as extra figures).
func worker_slots(b: Dictionary) -> Array:
	var bd: Dictionary = sim.bdef(b)
	if b["done"]:
		var mw := int(bd.get("max_workers", 0))
		if mw > 0 and bd.has("crafts"):
			return [mw, sim.workers_at(b).size(), "Workers"]       # the kiln
		if mw <= 0 or not bd.has("resource"):
			return []
		return [mw, sim.workers_at(b).size(), "Farmers"]
	var n := sim.workers_at(b).size()
	return [maxi(n, clampi(sim.size_of(b) * 2, 2, 6)), n, "Builders"]


func _draw_worker_slots(ci: CanvasItem) -> void:
	var b: Dictionary = sim.ents.get(hover_id, {})
	if b.is_empty() or b["k"] != "b" or b["owner"] != my_slot or _slot_full == null:
		return
	var info := worker_slots(b)
	if info.is_empty():
		return
	var slots: int = info[0]
	var filled: int = info[1]
	var top := to_screen(_building_top(b)) + Vector2(0, -44 if not b["done"] or b["queue"].size() > 0 else -14)
	var iw := float(_slot_full.get_width())
	var ih := float(_slot_full.get_height())
	var gap := 2.0
	var total := slots * iw + (slots - 1) * gap
	var x0 := top.x - total / 2.0
	var y0 := top.y - ih
	var f := UITheme.font()
	var label := "%s %d / %d" % [info[2], filled, slots] if b["done"] else "%s: %d" % [info[2], filled]
	if b.has("soil"):
		label += "   Soil %d%%" % int(b["soil"])
	# a workshop (the kiln): how far the batch has got, or what it's waiting for
	var bar := -1.0
	var bd: Dictionary = sim.bdef(b)
	if b["done"] and bd.has("crafts"):
		var what: String = str(bd.crafts.keys()[0])
		var cd: Dictionary = bd.crafts[what]
		var nm := str(Mods.data.game.get("resource_info", {}).get(what, {}).get("name", what))
		if b.get("cbatch", false):
			bar = clampf(float(b.get("cprog", 0)) / maxf(float(cd.get("time", 6)) * Sim.TPS, 1.0), 0.0, 1.0)
			label += "   %s %d%%" % [nm, int(bar * 100)]
		elif filled > 0 and b.get("cwait", false):
			var short := []
			for r in cd.get("cost", {}):
				if int(sim.players[my_slot].res.get(r, 0)) < int(cd.cost[r]):
					short.append(_res_label(r))
			label += "   Needs %s" % " and ".join(short)
		elif filled == 0:
			label += "   Idle"
	var tw := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var pw := maxf(total, tw) + 14
	var plate := Rect2(top.x - pw / 2.0, y0 - 4, pw, ih + 22 + (10 if bar >= 0.0 else 0))
	ci.draw_rect(plate, Color(0.12, 0.08, 0.05, 0.82))
	ci.draw_rect(plate, Color8(150, 104, 52), false, 1.0)
	for i in slots:
		ci.draw_texture(_slot_full if i < filled else _slot_empty, Vector2(x0 + i * (iw + gap), y0))
	if bar >= 0.0:
		var br := Rect2(top.x - pw / 2.0 + 6, y0 + ih + 20, pw - 12, 5)
		ci.draw_rect(br, Color(0.05, 0.03, 0.02, 0.9))
		ci.draw_rect(Rect2(br.position, Vector2(br.size.x * bar, br.size.y)), Color8(214, 120, 70))
	ci.draw_string(f, Vector2(top.x - tw / 2.0, y0 + ih + 14), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
		UITheme.GOLD if filled > 0 else UITheme.MUTED)


## Selected villagers with several buildings to put up: a dotted path through the sites, numbered in order.
func _draw_build_lists(ci: CanvasItem) -> void:
	var done := {}
	var f := UITheme.font()
	for id in selected:
		var u: Dictionary = sim.ents.get(id, {})
		if u.is_empty() or u["k"] != "u" or u["owner"] != my_slot or u["st"] != "build":
			continue
		var chain := [u["tgt"]]
		chain.append_array(u.get("bq", []))
		if chain.size() < 2:
			continue
		var key := str(chain)
		if done.has(key):
			continue
		done[key] = true
		var prev := to_screen(unit_screen(u))
		var n := 0
		for bid in chain:
			var b: Dictionary = sim.ents.get(bid, {})
			if b.is_empty() or b["done"]:
				continue
			n += 1
			var s := sim.size_of(b)
			var c := to_screen(iso(b["tx"] + s / 2.0, b["ty"] + s / 2.0))
			ci.draw_dashed_line(prev, c, Color(1, 0.86, 0.45, 0.85), 2.0, 8.0)
			ci.draw_circle(c, 11, Color8(46, 28, 16))
			ci.draw_circle(c, 9, Color8(240, 196, 100))
			var txt := str(n)
			var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			ci.draw_string(f, c + Vector2(-tw / 2.0, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color8(40, 24, 14))
			prev = c


## The tiles on screen (a rectangle in tile coordinates around the screen's diamond).
func _view_tiles() -> Rect2i:
	return _tile_box(_view_rect().grow(80))


func _view_rect() -> Rect2:
	var vp := get_viewport_rect().size / cam.zoom
	return Rect2(cam.position - vp / 2, vp)


var _heard_tick := -1         # the last step _after_tick ran for
var _snd_tick := -1           # the last step _screen_sounds ran for

## Runs after a step, only on this computer: sounds, attack and idle warnings. With multi-core once
## for the steps taken over together (up to STEPS_A_FRAME): whatever asks "did this happen in this
## step?" asks "since the last time this ran?" (`last`), so nothing made by the first of them is missed.
## It only reads the simulation, so it can't cause a desync.
func _after_tick() -> void:
	var last: int = _heard_tick if _heard_tick >= 0 and _heard_tick < sim.tick else sim.tick - 1
	_heard_tick = sim.tick
	var view := _view_rect().grow(40)
	var now := Time.get_ticks_msec()
	var combat: bool = Settings.get_v("combat_sounds")
	var work: bool = Settings.get_v("work_sounds")
	if _screen_due:
		_screen_sounds(view, combat, work)     # (still owed from the last step)
	# units that were on screen and are gone have fallen
	if combat:
		for id in _on_screen:
			if not sim.ents.has(id) and not sim.quiet_gone.has(id):
				Sfx.play_at("death", Vector2(Sfx.rng.randf_range(-0.5, 0.5), 0.0), cam.zoom.x)
				break
	_on_screen.clear()
	# someone fell in the water (a bridge went down) where we can see
	for sf in sim.splash_fx:
		if int(sf.tick) > last and view.has_point(iso(float(sf.x) / Sim.M, float(sf.y) / Sim.M)) \
				and Sfx.has("splash"):
			Sfx.play_at("splash", _on_view(iso(float(sf.x) / Sim.M, float(sf.y) / Sim.M)), cam.zoom.x)
			break
	var attacked_at = null
	var went_idle := false
	var new_units := 0
	# my own units and buildings (hit? gone idle?): from a list of them, made afresh every second and
	# added to as new things appear, not by going through everyone on the map after every step
	var all: Dictionary = sim.ents
	var act: Array = sim.active
	var fresh := _snap_owned == null and (_mine_at < 0 or sim.tick - _mine_at >= 10 or sim.tick < _mine_at)
	var i := act.size() - 1
	while i >= 0 and act[i] > _seen_id:       # (the newest things are at the end: ids only go up)
		var ne: Dictionary = all[act[i]]
		if ne["owner"] == my_slot:
			if ne["k"] == "u" and sim.tick > 5:
				new_units += 1
			if not fresh and _snap_owned == null:
				_mine.append(act[i])
		i -= 1
	if not act.is_empty():
		_seen_id = maxi(_seen_id, act[-1])
	if fresh:
		_mine_at = sim.tick
		_mine = []
		_builder_types.clear()
		for id in act:
			if all[id]["owner"] == my_slot:
				_mine.append(id)
	var owned = _snap_owned
	_snap_owned = null
	if owned != null:
		# multi-core: the core that steps has already listed my things and who was hurt or went idle
		# since the last step (the same as comparing with what each had after the last step, below)
		_mine = owned.get(my_slot, [])
		if vision != null:
			vision.owned = owned
		_mine_at = sim.tick
		if sim.tick / 10 != last / 10:
			_builder_types.clear()
		_my_hp.clear()
		_my_st.clear()
		var tick_now: int = sim.tick
		for id in _snap_hurt:
			var e = all.get(id)
			if e != null and e["owner"] == my_slot and int(e.get("hurt", -100)) >= tick_now - 2:
				attacked_at = unit_screen(e) if e["k"] == "u" else iso(e["tx"] + 1, e["ty"] + 1)
				break
		for id in _snap_idled:
			var e = all.get(id)
			if e == null or e["owner"] != my_slot:
				continue
			var builds = _builder_types.get(e["type"])
			if builds == null:
				builds = bool(sim.udef(e).get("can_build", false))
				_builder_types[e["type"]] = builds
			if builds:
				went_idle = true
				break
	else:
		var tick_now: int = sim.tick
		for id in _mine:
			var e = all.get(id)
			if e == null or e["owner"] != my_slot:
				continue
			var hp: int = e["hp"]
			var old = _my_hp.get(id)
			# (only written when it changed: most of my things are not hurt in a given step)
			if old == null or old != hp:
				# (only blows from someone: hunger, fire and floods have their own messages)
				if old != null and hp < old and attacked_at == null and int(e.get("hurt", -100)) >= tick_now - 2:
					attacked_at = unit_screen(e) if e["k"] == "u" else iso(e["tx"] + 1, e["ty"] + 1)
				_my_hp[id] = hp
			if e["k"] == "u":
				var builds = _builder_types.get(e["type"])
				if builds == null:
					builds = bool(sim.udef(e).get("can_build", false))
					_builder_types[e["type"]] = builds
				if builds:
					var st: String = e["st"]
					var was = _my_st.get(id)
					if was == null or was != st:
						if was != null and st == "idle" and (was == "gather" or was == "build" or was == "return"):
							went_idle = true
						_my_st[id] = st
	# the units on screen (sounds; and who to miss when they fall): with multi-core, in the frame after
	# the one the step arrives in (the slowest frame there is), a frame late makes no odds to the ear
	if back != null:
		_screen_due = true
	else:
		_screen_sounds(view, combat, work)
	_watch_fight()
	if new_units > 0:
		Sfx.play("trained", -4.0)
	if attacked_at != null and Settings.get_v("attack_alerts"):
		if not _view_rect().has_point(attacked_at) and now - _last_alert_ms > 20000:
			_last_alert_ms = now
			last_alert_pos = attacked_at
			messages.append(["You are under attack! (%s to look)" % Settings.key_name("jump_alert"), now])
			Sfx.play("alert")
	if sim.tick / 10 != last / 10:        # (once a second, whichever steps came together)
		if back != null:
			_short_due = true         # (multi-core: with the sounds, in the frame after the step arrives)
		else:
			_shortage_alerts(now)
	if went_idle and Settings.get_v("idle_alerts") and now - _last_idle_ms > 10000:
		_last_idle_ms = now
		messages.append(["A villager is idle. (%s to find)" % Settings.key_name("idle_villager"), now])
	# forget entities that are gone
	if sim.tick / 50 != last / 50:
		for id in _my_hp.keys():
			if not sim.ents.has(id):
				_my_hp.erase(id)
				_my_st.erase(id)
	# (once a minute: what is kept for drawing of everyone ever seen. _sface is copied for every fill of the units'
	# bands while the view is turned, so it must not grow. An archer in a tower is on no list: those are in _aim, and stay.)
	if sim.tick / 600 != last / 600:
		for id in _last_hp.keys():
			if not sim.ents.has(id):
				_last_hp.erase(id)
		for id in _sface.keys():
			if not sim.ents.has(id) and not _aim.has(id):
				_sface.erase(id)


## Units on screen after a step: their sounds of work and fighting, and who is there (_on_screen, to
## notice who fell by the next step). Looked up in the game's 8x8-tile buckets under the view, not by
## asking every unit on the map where it is.
func _screen_sounds(view: Rect2, combat: bool, work: bool) -> void:
	_screen_due = false
	var vt := _view_tiles()
	var cl: int = Sim.CELL
	var tick: int = sim.tick
	# (who struck or worked in any of the steps since this last ran: one step, or those taken over together)
	var last: int = _snd_tick if _snd_tick >= 0 and _snd_tick < tick else tick - 1
	var near := _near
	_near = {}
	if near.get("tick", -1) != tick and vision != null and vision._nv != null:
		near = _near_job(sim.ents, sim._grid)
		if vision._nv.near(near) == true:
			near["tick"] = tick
	_snd_tick = tick               # (only now: _near_job looks for who worked since the last time)
	if near.get("tick", -1) == tick:
		# (the library went through them, on another core when the step was made there)
		for id in near["on"]:
			_on_screen[id] = true
		_play_acts(near["acts"], combat, work)
		return
	var acts := PackedInt64Array()
	for gy in range(floori(float(vt.position.y - 2) / cl), floori(float(vt.end.y + 2) / cl) + 1):
		for gx in range(floori(float(vt.position.x - 2) / cl), floori(float(vt.end.x + 2) / cl) + 1):
			var ul = sim._grid.get(Vector2i(gx, gy))
			if ul == null:
				continue
			for id in ul:
				var e = sim.ents.get(id)
				if e == null or e["k"] != "u":
					continue
				if not view.has_point(unit_screen(e)):
					continue
				_on_screen[id] = true
				if e["act_tick"] > last:
					acts.append(id)
					acts.append(1 if e["st"] == "attack" else 2)
	_play_acts(acts, combat, work)


var _near := {}                # who is on screen after a step, found by the library: see _near_job


## What the library's `near` is handed: it adds `on`, the units on screen, and `acts`, [id, 1 struck / 2 worked, ...]
## of those who did something since the sounds were last seen to.
func _near_job(ents: Dictionary, grid: Dictionary) -> Dictionary:
	var vt := _view_tiles()
	var cl: int = Sim.CELL
	return {"ents": ents, "grid": grid, "view": _view_rect().grow(40), "last": _snd_tick if _snd_tick >= 0 and _snd_tick < sim.tick + 1 else sim.tick - 1,
		"vcos": _vcos, "vsin": _vsin, "mid": sim.N * 0.5,
		"gx0": floori(float(vt.position.x - 2) / cl), "gx1": floori(float(vt.end.x + 2) / cl),
		"gy0": floori(float(vt.position.y - 2) / cl), "gy1": floori(float(vt.end.y + 2) / cl)}


const ACTS_ASKED := 40         # of all who struck or worked on screen in a step, how many are looked at
const FIGHT_SOUNDS := ["melee", "arrow"]
const WORK_SOUNDS := ["chop", "mine", "hammer", "farm"]

## The sounds of those on screen who struck or worked: [id, 1 struck / 2 worked, ...]. Sfx lets through a few at most;
## who gets heard is picked from all over the view (some of them, evenly spread from a random one on, however many there are).
func _play_acts(acts: PackedInt64Array, combat: bool, work: bool) -> void:
	var n := acts.size() / 2
	if n == 0:
		return
	combat = combat and FIGHT_SOUNDS.any(Sfx.ready_for)
	work = work and WORK_SOUNDS.any(Sfx.ready_for)
	if not combat and not work:
		return
	var by := maxi(1, n / ACTS_ASKED)
	var from: int = Sfx.rng.randi_range(0, n - 1)
	var tried := {}
	for k in mini(n, ACTS_ASKED):
		var i := (from + k * by) % n * 2
		if not (combat if acts[i + 1] == 1 else work):
			continue
		var e = sim.ents.get(acts[i])
		if e == null:
			continue
		var kind := _unit_sound(e)
		if kind != "" and not tried.has(kind):
			tried[kind] = true
			Sfx.play_at(kind, _on_view(unit_screen(e)), cam.zoom.x)


## The sound of one unit that struck or worked ("" for none).
func _unit_sound(e: Dictionary) -> String:
	var st: String = e["st"]
	if st == "attack":
		return "arrow" if sim.stat(e, "range", 1) > 2.0 else "melee"
	if st == "gather" or st == "build" or st == "craft":
		match _work_action(e):
			"chop", "butcher": return "chop"
			"mine", "dig": return "mine"
			"build": return "hammer"
			"farm", "pick": return "farm"
	return ""


## Where a point of the world is in the view: (0, 0) the middle, -1 and 1 the edges.
func _on_view(p: Vector2) -> Vector2:
	return (p - cam.position) / (get_viewport_rect().size / cam.zoom * 0.5)


var _fight_turn := 0
var _fight_count := 0

## For the music: how many of my units and buildings are in a fight (striking someone's, or struck in the last
## 2.5 s; a building counts for two). A tenth of them is looked at after each step, so Sfx hears about once a second.
func _watch_fight() -> void:
	if Sfx.silent:
		return
	var all: Dictionary = sim.ents
	var since: int = sim.tick - 25
	for i in range(_fight_turn, _mine.size(), 10):
		if _fight_count >= 12:
			break                    # (a battle, no doubt about it)
		var e = all.get(_mine[i])
		if e == null:
			continue
		if int(e.get("hurt", -100)) > since:
			_fight_count += 1 if e["k"] == "u" else 2
		elif e["k"] == "u" and e["st"] == "attack" and int(e["act_tick"]) > since:
			var foe = all.get(e["tgt"])
			if foe != null and int(foe.get("owner", -1)) >= 0:       # (hunting is no battle)
				_fight_count += 1
	_fight_turn += 1
	if _fight_turn == 10:
		_fight_turn = 0
		Sfx.fighting(_fight_count)
		_fight_count = 0


## What the land in view sounds like, for Sfx (see its amb_levels): asked for about once a second.
func sound_scene() -> Dictionary:
	if sim == null or cam == null:
		return {}
	var view := _view_rect()
	var wet := 0
	for y in 6:
		for x in 8:
			var t := world_to_tile(view.position + view.size * Vector2((x + 0.5) / 8.0, (y + 0.5) / 6.0))
			var tx := floori(t.x)
			var ty := floori(t.y)
			if sim.inb(tx, ty) and sim.terrain[sim.idx(tx, ty)] == 3:
				wet += 1
	return {"winter": bool(sim.season_def().get("cold", false)), "desert": sim.map_type == "desert", "water": wet / 48.0, "zoom": cam.zoom.x}


## What a click at this world point means (SEL-1): the unit nearest the mouse wins over any building or
## resource, measured to the unit's whole body (feet to head), with a catch radius that never gets
## smaller than about 12 screen pixels however far the view is zoomed out.
func pick(world: Vector2) -> Dictionary:
	var best := {}
	var best_d := pick_radius()
	var fog := vision != null and not vision.reveal_all
	# only the units near the mouse: the game's 8x8-tile buckets around it (not every unit on the map)
	var t := world_to_tile(world)
	var cl := float(Sim.CELL)
	for gy in range(floori((t.y - 3) / cl), floori((t.y + 3) / cl) + 1):
		for gx in range(floori((t.x - 3) / cl), floori((t.x + 3) / cl) + 1):
			var ul = sim._grid.get(Vector2i(gx, gy))
			if not ul:
				continue
			for id in ul:
				var e: Dictionary = sim.ents.get(id, {})
				if e.is_empty() or e["k"] != "u" or in_kiln(e):
					continue
				if fog and not vision.can_see(e):
					continue
				var d := unit_hit_distance(e, world)
				if d < best_d or (d == best_d and not best.is_empty() and id < best.id):
					best_d = d
					best = e
	if not best.is_empty():
		return best
	var ti := Vector2i(floori(t.x), floori(t.y))
	if sim.inb(ti.x, ti.y):
		var id: int = sim.occ[sim.idx(ti.x, ti.y)]
		if id != 0 and sim.ents.has(id):
			if fog and not vision.is_explored(ti.x, ti.y):
				return {}
			var pe: Dictionary = sim.ents[id]
			if pe.k == "r" and Mods.data.resources.get(pe.type, {}).get("obstacle", false):
				return {}         # mountains: nothing to select or work (a right-click there just walks)
			return pe
	return {}


func _finish_select(add: bool) -> void:
	var a := drag_start
	var b := mouse_world()
	var r := Rect2(a, b - a).abs()
	var picked := []
	if r.size.length() < 6:
		var e := pick(b)
		if not e.is_empty():
			picked = [e["id"]]
			if _dbl and e["k"] == "b" and e["owner"] == my_slot and sim.bdef(e).get("wall", false):
				picked = connected_wall(e)
			# double-click a unit: every one of that kind on screen
			elif _dbl and e["k"] == "u" and e["owner"] == my_slot:
				var view := _view_rect()
				picked = []
				for id in sim.active:
					var u: Dictionary = sim.ents[id]
					if u["k"] == "u" and u["owner"] == my_slot and u["type"] == e["type"] and view.has_point(unit_screen(u)):
						picked.append(id)
	else:
		picked = box_units(r)
	if add:
		for id in picked:
			if not id in selected:
				selected.append(id)
	else:
		selected = picked
	if picked.size() > 0 and sim.ents[picked[0]].owner == my_slot:
		Sfx.play("ui_select")


## How far (in world units) a click may be from a unit's body and still pick it.
func pick_radius() -> float:
	return maxf(UNIT_H * 0.42, 12.0 / (cam.zoom.x if cam else 1.0))


## Distance from a world point to a unit's body: the line from its feet up to its head.
func unit_hit_distance(e: Dictionary, world: Vector2) -> float:
	var feet := unit_screen(e)
	var head := feet + Vector2(0, -UNIT_H * 0.85)
	var y := clampf(world.y, head.y, feet.y)
	return world.distance_to(Vector2(feet.x, y))


## A villager at work inside a kiln: not drawn, and not picked by clicking or dragging (the kiln's
## worker badge selects it). It steps back out the moment it stops.
func in_kiln(e: Dictionary) -> bool:
	return e["st"] == "craft" and sim.tick - e["act_tick"] <= 3


## The screen box a unit's picture takes up.
func unit_rect(e: Dictionary) -> Rect2:
	var feet := unit_screen(e)
	return Rect2(feet + Vector2(-7, -UNIT_H * 0.85), Vector2(14, UNIT_H * 0.85 + 2))


## Box select: every unit of mine whose picture the box touches (not just its middle), so units right on
## the box's edge are caught too.
func box_units(r: Rect2) -> Array:
	var out := []
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e["k"] == "u" and e["owner"] == my_slot and not in_kiln(e) and r.intersects(unit_rect(e)):
			out.append(id)
	return out


## Every wall piece, gate and tower joined to this one (4-way neighbours, same owner).
func connected_wall(start: Dictionary) -> Array:
	var seen := {start.id: true}
	var todo := [start]
	var out := [start.id]
	while todo.size() > 0 and out.size() < 800:
		var e: Dictionary = todo.pop_back()
		for o in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
			var x: int = e["tx"] + o.x
			var y: int = e["ty"] + o.y
			if not sim.inb(x, y):
				continue
			var n: Dictionary = sim.ents.get(sim.occ[sim.idx(x, y)], {})
			if n.is_empty() or seen.has(n.id) or n.k != "b" or n.owner != start.owner or not sim.bdef(n).get("wall", false):
				continue
			seen[n.id] = true
			out.append(n.id)
			todo.append(n)
	return out


func _my_selected_units() -> Array:
	return selected.filter(func(id): return sim.ents.has(id) and sim.ents[id].k == "u" and sim.ents[id].owner == my_slot)


func _context_command() -> void:
	var w := mouse_world()
	var t := world_to_tile(w)
	var ti := Vector2i(floori(t.x), floori(t.y))
	var units := _my_selected_units()
	if units.is_empty():
		# a selected own building: set rally point
		for id in selected:
			var b: Dictionary = sim.ents.get(id, {})
			if not b.is_empty() and b["k"] == "b" and b["owner"] == my_slot and sim.bdef(b).has("trains"):
				send({"t": "rally", "b": id, "x": ti.x, "y": ti.y})
				click_marks.append([w, Time.get_ticks_msec()])
		return
	var tg := pick(w)
	click_marks.append([w, Time.get_ticks_msec()])
	Sfx.play("ui_command")
	if not tg.is_empty():
		if tg["owner"] >= 0 and sim.is_enemy(my_slot, tg["owner"]):
			send({"t": "attack", "ids": units, "tgt": tg["id"]})
			return
		var gatherers := units.filter(func(id): return sim.udef(sim.ents[id]).get("carry", 0) > 0)
		var builders := units.filter(func(id): return sim.udef(sim.ents[id]).get("can_build", false))
		var others := units.filter(func(id): return not id in gatherers)
		if tg["k"] == "r" or (tg["k"] == "b" and tg["owner"] == my_slot and tg["done"] and sim.bdef(tg).has("resource")):
			var mw := int(sim.bdef(tg).get("max_workers", 0)) if tg["k"] == "b" else 0
			if mw > 0 and gatherers.size() > 0:
				var there: Array = sim.claims.get(tg["id"], [])
				var room := mw - there.filter(func(id): return not id in gatherers).size()
				if room <= 0:
					_refuse("This %s is full (%s)." % [sim.bdef(tg).get("name", "farm").to_lower(),
						"one villager works it" if mw == 1 else "%d villagers max" % mw])
					return      # don't pull anyone off what they were doing
				elif gatherers.size() > room:
					messages.append(["Only %d more can work this %s." % [room, sim.bdef(tg).get("name", "farm").to_lower()], Time.get_ticks_msec()])
					# the ones who don't fit carry on with what they were doing
					var nf: Array = gatherers.filter(func(id): return not id in there)
					gatherers = gatherers.filter(func(id): return id in there) + nf.slice(0, room)
					others = others.filter(func(id): return not id in nf.slice(room))
			if gatherers.size() > 0:
				send({"t": "gather", "ids": gatherers, "tgt": tg["id"]})
			if others.size() > 0:
				send({"t": "move", "ids": others, "x": ti.x, "y": ti.y})
			return
		# archers into a tower (into the Village Center, which villagers otherwise drop goods off at: only with Alt held)
		if tg["k"] == "b" and tg["owner"] == my_slot and tg["done"] and int(sim.bdef(tg).get("garrison", 0)) > 0 \
				and (not sim.bdef(tg).get("attack_needs_garrison", false) or Input.is_key_pressed(KEY_ALT)):
			var fits := units.filter(func(id): return sim.unit_fits(tg, sim.ents[id]))
			if fits.size() > 0:
				var room: int = int(sim.bdef(tg).get("garrison", 0)) - tg.get("garrison", []).size()
				if room <= 0:
					_refuse("This %s is full (%d inside)." % [str(sim.bdef(tg).get("name", "tower")).to_lower(), int(sim.bdef(tg).garrison)])
					return
				send({"t": "garrison", "ids": fits.slice(0, room), "tgt": tg["id"]})
				if fits.size() > room:
					messages.append(["Only %d more fit in this %s." % [room, str(sim.bdef(tg).get("name", "tower")).to_lower()], Time.get_ticks_msec()])
				var rest := units.filter(func(id): return not id in fits.slice(0, room))
				if rest.size() > 0:
					send({"t": "move", "ids": rest, "x": ti.x, "y": ti.y})
				return
		# a finished workshop of ours (the kiln): villagers go and work it (JOB-1)
		if tg["k"] == "b" and tg["owner"] == my_slot and tg["done"] and sim.bdef(tg).has("crafts") and gatherers.size() > 0:
			var mw := int(sim.bdef(tg).get("max_workers", 1))
			var there: Array = sim.claims.get(tg["id"], [])
			if there.filter(func(id): return not id in gatherers).size() >= mw:
				_refuse("The %s already has its worker." % str(sim.bdef(tg).get("name", "kiln")).to_lower())
				return
			send({"t": "work", "ids": gatherers, "tgt": tg["id"]})
			return
		if tg["k"] == "b" and tg["owner"] == my_slot and not tg["done"] and builders.size() > 0:
			send({"t": "work", "ids": builders, "tgt": tg["id"]})
			var rest := units.filter(func(id): return not id in builders)
			if rest.size() > 0:
				send({"t": "move", "ids": rest, "x": ti.x, "y": ti.y})
			return
	send({"t": "move", "ids": units, "x": ti.x, "y": ti.y})


## Why an order wasn't given: a message and the error sound.
func _refuse(msg: String) -> void:
	messages.append([msg, Time.get_ticks_msec()])
	Sfx.play("ui_error")


func start_placing(type: String) -> void:
	placing = type
	_rot_t = -10.0      # (the card with the ways it can face: not before it is turned)
	rally_ids = []
	wall_anchor = Vector2i(-1, -1)


## The "Spawn point" button: the cursor becomes a flag; a click on the map sets where new troops
## from these buildings go. Clicking one of the buildings itself removes it. Right-click / Esc: cancel.
func start_rally(ids: Array) -> void:
	placing = ""
	rally_ids = ids.filter(func(id): return sim.ents.has(id) and sim.ents[id].owner == my_slot)


func _place_rally(keep: bool) -> void:
	var w := mouse_world()
	var t := world_to_tile(w)
	var ti := Vector2i(floori(t.x), floori(t.y))
	var on := pick(w)
	var clear: bool = not on.is_empty() and on.id in rally_ids
	for id in rally_ids:
		if sim.ents.has(id):
			if clear:
				send({"t": "rally", "b": id, "x": -1, "y": -1})
			else:
				send({"t": "rally", "b": id, "x": ti.x, "y": ti.y})
	click_marks.append([w, Time.get_ticks_msec()])
	Sfx.play("ui_place")
	if not keep:
		rally_ids = []


## Which neighbours of a tile are wall pieces of this player (bits: 1 N, 2 E, 4 S, 8 W).
## extra: tiles of a wall being previewed, counted as walls too.
func wall_mask(x: int, y: int, slot: int, extra := {}) -> int:
	var m := 0
	var bit := 1
	for o in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var t := Vector2i(x + o.x, y + o.y)
		if extra.has(t):
			m |= bit
		elif sim.inb(t.x, t.y):
			var n: Dictionary = sim.ents.get(sim.occ[sim.idx(t.x, t.y)], {})
			if not n.is_empty() and n.k == "b" and n.owner == slot and sim.bdef(n).get("wall", false):
				m |= bit
		bit <<= 1
	# turned view: the pieces join up in the directions they now point on screen
	if _vq != 0:
		m = ((m << _vq) | (m >> (4 - _vq))) & 15
	return m


## A wall piece drawn from parts, so it turns smoothly with the view: its post (the middle of the tile)
## and an arm toward each neighbouring wall, each a picture from every angle (<kind>_<stage>_post.png,
## _arm.png and their _turn.png; the arm picture runs toward +x). Arms behind the post first.
## False if the art has no parts (older mods): then the 16 joined pieces are used.
func _draw_wall_turned(e: Dictionary, pattern: String, shadow_only: bool) -> bool:
	var parts := _wall_parts(e, pattern)
	if parts.is_empty():
		return false
	if shadow_only:
		return true          # (thin walls: their parts' shadows made a row of dark teeth)
	var col := team_mod(e["owner"])
	for pt in parts:
		var vv := view_tex(str(pt[1]), int(pt[2]) + _va)
		var t: Texture2D = vv[0]
		if t != null:
			_draw_tex(t, sprite_pos(e["tx"], e["ty"], 1, t), vv[1], col)
	return true


## A wall piece's post and arms, those behind first: [[depth, picture, its own turn in VIEW_ANGLES], ...];
## [] if its art has no parts.
func _wall_parts(e: Dictionary, pattern: String) -> Array:
	if not pattern.contains("%d"):
		return []
	var post := civ_art(e["owner"], pattern.replace("%d", "post"))
	if not _art_exists(post):
		return []
	var arm := civ_art(e["owner"], pattern.replace("%d", "arm"))
	var m := _wall_mask_of(e)
	if _vq != 0:
		m = ((m >> _vq) | (m << (4 - _vq))) & 15      # (back to the map's own directions)
	var parts := []
	for k in 4:
		if m & (1 << k):
			var dv: Vector2 = _WALL_DIRS[k]
			var depth := (dv.x * _vcos - dv.y * _vsin) + (dv.x * _vsin + dv.y * _vcos)
			parts.append([depth, arm, (k - 1) * (VIEW_ANGLES / 4)])
	parts.append([0.0, post, 0])
	parts.sort_custom(func(a, b): return a[0] < b[0])
	return parts


func _wall_mask_of(e: Dictionary) -> int:
	var key: int = (sim.next_id * 1000003 + sim.ents.size()) * 4 + _vq
	if key != _wmask_key:
		_wmask_key = key
		_wmask.clear()
	var m = _wmask.get(e["id"])
	if m == null:
		m = wall_mask(e["tx"], e["ty"], e["owner"])
		_wmask[e["id"]] = m
	return m


## The wall pieces a click right now would place: the line from the first click to the cursor,
## minus tiles where it can't go. Returns [tiles in the line, tiles that can be built].
func wall_plan() -> Array:
	var pt := _placement_tile()
	var a := wall_anchor if wall_anchor.x >= 0 else pt
	if Mods.data.buildings.get(placing, {}).get("bridge", false):
		# bridges run straight across: along x or along y, whichever way the mouse has gone further
		if absi(pt.x - a.x) >= absi(pt.y - a.y):
			pt.y = a.y
		else:
			pt.x = a.x
	var tiles := line_tiles(a, pt)
	var ok := tiles.filter(func(t): return sim.can_place(my_slot, placing, t.x, t.y))
	return [tiles, ok]


func _place_wall(keep: bool) -> void:
	var pt := _placement_tile()
	var builders := _my_selected_units().filter(func(id): return sim.can_unit_build(sim.ents[id], placing))
	if builders.is_empty():
		placing = ""
		return
	if wall_anchor.x < 0:
		# first click: start of the wall
		if not sim.inb(pt.x, pt.y):
			return
		wall_anchor = pt
		Sfx.play("ui_place")
		return
	var plan := wall_plan()
	var ok: Array = plan[1]
	if ok.is_empty():
		var is_br: bool = Mods.data.buildings.get(placing, {}).get("bridge", false)
		_refuse("Bridges go across water: click on one bank, then the other." if is_br else "Can't build a wall there.")
		return
	if not sim.can_afford(my_slot, sim.build_cost(my_slot, placing)):
		_refuse(shortage_text(sim.build_cost(my_slot, placing)))
		return
	send({"t": "wall", "ids": builders, "b": placing, "pts": ok.map(func(t): return [t.x, t.y]), "q": keep})
	Sfx.play("ui_place")
	if keep:
		wall_anchor = pt      # shift: carry on from here (for corners)
	else:
		placing = ""
		wall_anchor = Vector2i(-1, -1)


func _placement_tile() -> Vector2i:
	var n := int(Mods.data.buildings[placing].get("size", 1))
	var t := world_to_tile(mouse_world())
	return Vector2i(floori(t.x - n / 2.0 + 0.5), floori(t.y - n / 2.0 + 0.5))


func _place_building(keep: bool) -> void:
	var pt := _placement_tile()
	var builders := _my_selected_units().filter(func(id): return sim.can_unit_build(sim.ents[id], placing))
	if builders.is_empty():
		placing = ""
		return
	var cost: Dictionary = sim.build_cost(my_slot, placing)
	if not sim.can_place(my_slot, placing, pt.x, pt.y):
		_refuse(_why_not_there(pt))
		return
	if not sim.can_afford(my_slot, cost):
		_refuse(shortage_text(cost))
		return
	# shift: queue it after what they're already building
	send({"t": "build", "ids": builders, "b": placing, "x": pt.x, "y": pt.y, "q": keep, "r": place_rot if can_rotate(placing) else 0})
	Sfx.play("ui_place")
	if not keep:
		placing = ""


## Why the building in hand can't go on this tile.
func _why_not_there(pt: Vector2i) -> String:
	var d: Dictionary = Mods.data.buildings[placing]
	var n := int(d.get("size", 1))
	if not d.get("line", false) and not d.get("wall", false) and sim.animal_near(pt.x, pt.y, n):
		return "An animal is in the way: hunt it, or build a tile further off."
	return "Can't build there."


## A row of houses from where the drag started to the mouse (CON-4): along whichever way the drag
## mostly went, one free tile between them. [spots, which can be placed, which can be paid for].
func row_plan() -> Array:
	var n := int(Mods.data.buildings[placing].get("size", 1))
	var cur := _placement_tile()
	var d := cur - row_anchor
	var along_x := absi(d.x) >= absi(d.y)
	var len: int = absi(d.x) if along_x else absi(d.y)
	var step := n + 1
	var count := mini(len / step + 1, 20)
	var dir := Vector2i(signi(d.x) if d.x != 0 else 1, 0) if along_x else Vector2i(0, signi(d.y) if d.y != 0 else 1)
	var spots := []
	var ok := []
	var paid := []
	var cost: Dictionary = sim.build_cost(my_slot, placing)
	var left: Dictionary = sim.players[my_slot].res.duplicate()
	for i in count:
		var t: Vector2i = row_anchor + dir * step * i
		spots.append(t)
		var can := sim.can_place(my_slot, placing, t.x, t.y)
		ok.append(can)
		var afford := true
		for r in cost:
			if int(left.get(r, 0)) < int(cost[r]):
				afford = false
		if can and afford:
			for r in cost:
				left[r] = int(left.get(r, 0)) - int(cost[r])
		paid.append(can and afford)
	return [spots, ok, paid]


func _place_row(keep: bool) -> void:
	var plan := row_plan()
	row_anchor = Vector2i(-1, -1)
	var builders := _my_selected_units().filter(func(id): return sim.can_unit_build(sim.ents[id], placing))
	if builders.is_empty():
		placing = ""
		return
	var spots := []
	for i in plan[0].size():
		if plan[2][i]:
			spots.append([plan[0][i].x, plan[0][i].y])
	if spots.is_empty():
		_refuse(_why_not_there(plan[0][0]) if not plan[1].has(true) else shortage_text(sim.build_cost(my_slot, placing)))
		return
	send({"t": "build_many", "ids": builders, "b": placing, "spots": spots, "q": keep, "r": place_rot if can_rotate(placing) else 0})
	Sfx.play("ui_place")
	if not keep:
		placing = ""


## "Not enough wood (20 more)": which materials are short for this cost, and by how much (UI-1).
func shortage_text(cost: Dictionary) -> String:
	var res: Dictionary = sim.players[my_slot].res
	var parts := []
	for r in cost:
		var miss := int(cost[r]) - int(res.get(r, 0))
		if miss > 0:
			parts.append("%s (%d more)" % [_res_label(r), miss])
	return "Not enough " + " or ".join(parts) + "." if parts.size() > 0 else "Not enough resources."


func _res_label(r: String) -> String:
	return str(Mods.data.game.get("resource_info", {}).get(r, {}).get("name", r)).to_lower()


## Out-of-material and housing alerts (UI-1): once when it happens, not again until it has cleared
## (and at most every 30 s for the same thing). Only reads the game, so it can't cause a desync.
func _shortage_alerts(now: int) -> void:
	if not Settings.get_v("shortage_alerts"):
		return
	var p: Dictionary = sim.players[my_slot]
	var have := {}
	# the houses are full
	if int(p.pop_cap) > 0 and int(p.pop) >= int(p.pop_cap):
		have["housing"] = ""
		# (told again every minute while someone is waiting to be trained)
		if not _alerting.has("housing") or (now - _housing_ms > 60000 and _training_waits()):
			tell_housing(now)
	# something stalled for want of a material: auto-training, or a kiln with its worker standing idle
	for id in sim.buildings_of(my_slot):
		var b: Dictionary = sim.ents[id]
		var w := str(b.get("auto_wait", ""))
		if str(b.get("auto", "")) != "" and w != "" and Mods.data.game.get("resource_info", {}).has(w):
			have["auto:" + w] = "%s can't auto-train: out of %s." % [sim.bdef(b).get("name", b["type"]), _res_label(w)]
		if b.get("cwait", false) and not sim.claims.get(id, []).is_empty() and sim.bdef(b).has("crafts"):
			var cost: Dictionary = sim.bdef(b).crafts.values()[0].get("cost", {})
			for r in cost:
				if int(p.res.get(r, 0)) < int(cost[r]):
					have["craft:" + r] = "The %s has run out of %s." % [str(sim.bdef(b).get("name", b["type"])).to_lower(), _res_label(r)]
	for k in have:
		if k != "housing" and not _alerting.has(k) and now - int(_alert_ms.get(k, -100000)) > 30000:
			_alert_ms[k] = now
			messages.append([have[k], now])
			Sfx.play("ui_error", -6.0)
	_alerting = have


## The big "Out of housing" notice under the food dial (hud_top.gd shows it while housing_note is set).
func tell_housing(now: int) -> void:
	if not Settings.get_v("shortage_alerts"):
		return
	_housing_ms = now
	housing_note = now
	if Sfx.has("housing"):
		Sfx.play("housing")
	else:
		Sfx.play("alert", -4.0)


## Is any of my buildings holding a unit back (in its queue, or on auto-train) with the houses full?
func _training_waits() -> bool:
	for id in sim.buildings_of(my_slot):
		var b: Dictionary = sim.ents[id]
		if str(b.get("auto_wait", "")) == "housing" and str(b.get("auto", "")) != "":
			return true
		if not b["queue"].is_empty() and b["queue"][0]["k"] == "u":
			return true
	return false


## How many ways a building can be turned while placing it: gates 2 (across or along), others 4.
func rot_steps(type: String) -> int:
	return 2 if int(Mods.data.buildings.get(type, {}).get("span", 1)) > 1 else 4


func can_rotate(type: String) -> bool:
	var d: Dictionary = Mods.data.buildings.get(type, {})
	if int(d.get("span", 1)) > 1:
		return true      # a gate on open ground: across or along (on a wall it follows the wall)
	return not d.is_empty() and not d.get("line", false) and not d.has("connect_sprites")


func _turn_placing() -> void:
	if placing == "" or not can_rotate(placing):
		return
	place_rot = (place_rot + 1) % rot_steps(placing)
	_rot_t = Time.get_ticks_msec() / 1000.0
	Sfx.play("ui_click")
