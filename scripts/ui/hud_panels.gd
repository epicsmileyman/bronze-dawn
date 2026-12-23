extends "res://scripts/ui/hud_base.gd"
## The interface, part 2: the windows opened from the top bar: scoreboard, menu, player list, the big map,
## the Upgrades window.
## One class split over files (each extends the one before; scripts/ui/hud.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to hud_base.gd for ones defined further down.


## Tab: the scoreboard on or off. While it's up during a match it keeps itself up to date.
func toggle_scoreboard() -> void:
	if score_panel.visible:
		score_panel.visible = false
	else:
		show_scoreboard()
		_score_ms = Time.get_ticks_msec()


## The table's columns, in groups: [heading, [[key, picture (UIIcons), word under it, description], ...]].
const SCORE_COLS := [
	["GATHERED", [["food", "res_food_s", "Food", "Food gathered"], ["wood", "res_wood_s", "Wood", "Wood gathered"],
		["clay", "res_clay_s", "Clay", "Clay gathered"], ["metal", "res_metal_s", "Metal", "Metal gathered"],
		["made", "res_bricks_s", "Made", "Goods made: bricks, leather..."]]],
	["USED", [["research", "res_research_s", "Research", "Research points earned"], ["eaten", "stat_food", "Eaten", "Food eaten"]]],
	["TRAINED", [["villagers_trained", "stat_workers", "Villagers", "Villagers trained"], ["troops_trained", "stat_soldiers", "Troops", "Troops trained"]]],
	["KILLED", [["villagers_killed", "stat_workers", "Villagers", "Villagers killed"], ["troops_killed", "stat_attack", "Troops", "Troops killed"]]],
	["BUILDINGS", [["buildings_built", "stat_house", "Built", "Buildings built"], ["buildings_destroyed", "stat_warmth", "Destroyed", "Enemy buildings destroyed"]]],
	["LOST", [["units_lost", "stat_people", "Units", "Units lost"]]],
]
const SCORE_W := 56.0          # a column's width
const SCORE_GAP := 8.0         # before each group
const SCORE_NAME_W := 178.0
const SCORE_MANY := 5          # more players than this: low lines, "Winner" beside the name and not under it (1280x720)
var _score_for: Array = []     # what the table was built for (the match won or not, how many players)
var _score_rows: Array = []    # per line: its pieces, filled by _fill_scoreboard
var _score_say: Dictionary = {}


## Everyone's totals for the match, side by side. Built once; opened again or kept open, only its numbers are filled in.
func show_scoreboard() -> void:
	var sim: Sim = game.sim
	var now := [sim.winner, sim.players.size()]
	if now != _score_for:
		_score_for = now
		_build_scoreboard()
	_fill_scoreboard()
	score_panel.visible = true


func _build_scoreboard() -> void:
	var sim: Sim = game.sim
	for c in score_box.get_children():
		score_box.remove_child(c)
		c.queue_free()
	_score_rows = []
	_score_say = {}
	var over := sim.winner != -2
	var hide_it := func(): score_panel.visible = false
	if over:
		score_box.add_child(_end_banner(sim))
	# the match in three numbers
	var facts := HBoxContainer.new()
	facts.alignment = BoxContainer.ALIGNMENT_CENTER
	facts.add_theme_constant_override("separation", 12)
	score_box.add_child(facts)
	for f in [["time", "Game time"], ["place", "Rank by score"], ["score", "Your score"]]:
		var row := WindowParts.field(10)
		row.get_parent().custom_minimum_size = Vector2(170, 0)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(WindowParts.label(f[1], 14, UITheme.MUTED))
		var l := WindowParts.label("", 18, UITheme.GOLD_TEXT)
		row.add_child(l)
		_score_say[f[0]] = l
		facts.add_child(row.get_parent())

	var table := VBoxContainer.new()
	table.add_theme_constant_override("separation", 3)
	score_box.add_child(table)
	table.add_child(_score_header())
	for i in sim.players.size():
		table.add_child(_score_row())
	# plunder, and what hard winters took: only shown when there is something to tell
	for key in ["plunder", "winter"]:
		var l := WindowParts.label("", 14, UITheme.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		score_box.add_child(l)
		_score_say[key] = l
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 16)
	score_box.add_child(btns)
	var keep := Button.new()
	keep.text = "Keep watching" if over else "Back to game (%s)" % Settings.key_name("scoreboard")
	keep.pressed.connect(hide_it)
	btns.add_child(keep)
	var leave := Button.new()
	leave.text = "Leave to main menu"
	leave.pressed.connect(func(): game.quit_requested.emit())
	btns.add_child(leave)


## Won, lost or drawn: in big carved letters between two suns, on gold or on dark red.
func _end_banner(sim: Sim) -> Control:
	var title := "Defeat"
	var tcol := Color8(240, 132, 104)
	var ground := Color8(92, 34, 28)
	if sim.is_winner(game.my_slot):
		title = "Victory!" if sim.winners.size() == 1 else "Your team wins!"
		tcol = UITheme.GOLD
		ground = Color8(122, 82, 30)
	elif sim.winner == -1:
		title = "Draw"
		tcol = UITheme.TEXT
		ground = Color8(84, 72, 60)
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = ground
	st.border_color = tcol.darkened(0.25)
	st.border_width_top = 2
	st.border_width_bottom = 2
	st.set_content_margin_all(8)
	p.add_theme_stylebox_override("panel", st)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	p.add_child(v)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	v.add_child(row)
	row.add_child(UITheme.ornament())
	row.add_child(UITheme.title(title.to_upper(), 44, tcol))
	row.add_child(UITheme.ornament())
	if title == "Defeat":          # (the sun is setting)
		for i in [0, 2]:
			row.get_child(i).modulate = Color(0.85, 0.5, 0.42)
	if sim.winner >= 0:
		var names := sim.winners.map(func(s): return sim.players[s].name)
		var how := WindowParts.label("%s held the last Village Center%s." % [" & ".join(names), "s" if names.size() > 1 else ""], 16)
		how.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(how)
	return p


## The headings: a word for each group, and under it a picture and a word for each column.
func _score_header() -> Control:
	var p := PanelContainer.new()
	var st := StyleBoxEmpty.new()
	st.content_margin_left = UITheme.inset().get_margin(SIDE_LEFT)       # (over the lines' own columns)
	st.content_margin_right = UITheme.inset().get_margin(SIDE_RIGHT)
	p.add_theme_stylebox_override("panel", st)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	p.add_child(row)
	var who := WindowParts.label("Player", 14, UITheme.GOLD_TEXT)
	who.custom_minimum_size = Vector2(_score_name_w(), 0)
	who.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	who.size_flags_vertical = Control.SIZE_FILL
	row.add_child(who)
	for grp in SCORE_COLS + [["SCORE", [["score", "", "Total", "Everything gathered, made, researched, trained, built and beaten, in one number"]]]]:
		row.add_child(_gap(SCORE_GAP))
		var gv := VBoxContainer.new()
		gv.add_theme_constant_override("separation", 2)
		row.add_child(gv)
		var gl := UITheme.title(grp[0], 12, UITheme.GOLD_TEXT if grp[0] == "SCORE" else UITheme.STONE_LINE)
		gl.add_theme_constant_override("outline_size", 0)
		gl.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
		gv.add_child(gl)
		var rule := ColorRect.new()
		rule.color = UITheme.STONE_LINE
		rule.custom_minimum_size = Vector2(0, 1)
		gv.add_child(rule)
		var gr := HBoxContainer.new()
		gr.add_theme_constant_override("separation", 0)
		gv.add_child(gr)
		for c in grp[1]:
			var cv := VBoxContainer.new()
			cv.custom_minimum_size = Vector2(SCORE_W, 0)
			cv.add_theme_constant_override("separation", 0)
			cv.tooltip_text = UITheme.tip(c[3])
			var ic := WindowParts.icon(UIIcons.ui_icon(c[1]), 32) if c[1] != "" else UITheme.ornament(true)
			ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			cv.add_child(ic)
			ic.custom_minimum_size.y = 32
			var l := WindowParts.label(c[2], 11, UITheme.MUTED)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cv.add_child(l)
			gr.add_child(cv)
	return p


## One player's line, empty: a dark field with the colour, the place, the name and a number for each column.
func _score_row() -> Control:
	var row := WindowParts.field(0)
	var d := {"cells": {}}
	var who := HBoxContainer.new()
	var many: bool = game.sim.players.size() > SCORE_MANY
	who.custom_minimum_size = Vector2(_score_name_w(), 24 if many else 34)
	who.add_theme_constant_override("separation", 6)
	row.add_child(who)
	var sw := ColorRect.new()
	sw.custom_minimum_size = Vector2(6, 0)
	who.add_child(sw)
	d["colour"] = sw
	d["place"] = WindowParts.label("", 14, UITheme.MUTED)
	d["place"].size_flags_vertical = Control.SIZE_SHRINK_CENTER
	who.add_child(d["place"])
	d["civ"] = WindowParts.icon(null, 24 if many else 28)
	who.add_child(d["civ"])
	var nv := BoxContainer.new()
	nv.vertical = not many
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nv.add_theme_constant_override("separation", 6 if many else -4)
	who.add_child(nv)
	d["name"] = WindowParts.label("", 15)
	d["name"].clip_text = true
	d["name"].text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	d["name"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nv.add_child(d["name"])
	d["tag"] = WindowParts.label("", 11)
	nv.add_child(d["tag"])
	for grp in SCORE_COLS + [["", [["score"]]]]:
		row.add_child(_gap(SCORE_GAP))
		for c in grp[1]:
			var l := WindowParts.label("", 14, UITheme.GOLD_TEXT if c[0] == "score" else UITheme.TEXT)
			l.custom_minimum_size = Vector2(SCORE_W, 0)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			row.add_child(l)
			d["cells"][c[0]] = l
	_score_rows.append(d)
	return row.get_parent()


func _score_name_w() -> float:
	return SCORE_NAME_W + (52.0 if game.sim.players.size() > SCORE_MANY else 0.0)


func _gap(w: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, 0)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _fill_scoreboard() -> void:
	var sim: Sim = game.sim
	var secs := sim.tick / Sim.TPS
	_score_say["time"].text = "%d:%02d" % [secs / 60, secs % 60]
	# best score first
	var order: Array = sim.players.duplicate()
	order.sort_custom(func(a, b): return score_of(a) > score_of(b))
	var plunder: Array = []
	var winter: Array = []
	for i in order.size():
		var p: Dictionary = order[i]
		var st: Dictionary = p.get("stats", Sim.new_stats())
		var d: Dictionary = _score_rows[i]
		d["colour"].color = Mods.team_color(p.slot)
		d["place"].text = str(i + 1)
		d["civ"].texture = Mods.tex(Mods.data.civs.get(p.civ, {}).get("icon", ""))
		d["name"].text = p.name
		d["name"].add_theme_color_override("font_color", Mods.team_color(p.slot).lightened(0.35))
		var won: bool = sim.is_winner(p.slot)
		d["tag"].text = "Winner" if won else ("Defeated" if not p.alive else "")
		d["tag"].visible = d["tag"].text != ""
		d["tag"].add_theme_color_override("font_color", UITheme.GOLD if won else Color8(230, 110, 86))
		var vals := {"research": int(st.get("research", 0)), "eaten": int(p.get("food_eaten", 0)), "score": score_of(p), "made": 0}
		for r in st.get("made", {}):
			vals["made"] += int(st.made[r])
		for r in ["food", "wood", "clay", "metal"]:
			vals[r] = int(st.get("gathered", {}).get(r, 0))
		for key in d["cells"]:
			d["cells"][key].text = _num_full(vals[key] if vals.has(key) else int(st.get(key, 0)))
		if p.slot == game.my_slot:
			_score_say["place"].text = "%d of %d" % [i + 1, order.size()]
			_score_say["score"].text = _num_full(vals["score"])
		# what this player carried off from enemy storehouses and Village Centers
		var pl: Dictionary = st.get("plundered", {})
		if not pl.is_empty():
			plunder.append("%s took %s" % [p.name, ", ".join(pl.keys().map(func(r): return "%d %s" % [int(pl[r]), r]))])
		var sv := int(st.get("starved", 0))
		var et := int(st.get("eaten", 0))
		if sv + et > 0:
			winter.append("%s: %d starved, %d eaten in the famine" % [p.name, sv, et])
	_score_say["plunder"].text = "Plunder - " + ";  ".join(plunder)
	_score_say["plunder"].visible = not plunder.is_empty()
	_score_say["winter"].text = "Hard winters - " + ";  ".join(winter)
	_score_say["winter"].visible = not winter.is_empty()


## One number to rank by: what you built up, what you broke, what you learned.
func score_of(p: Dictionary) -> int:
	var st: Dictionary = p.get("stats", {})
	var got := 0
	for r in st.get("gathered", {}):
		got += int(st.gathered[r])
	for r in st.get("made", {}):
		got += int(st.made[r]) * 2
	return got / 10 + int(st.get("research", 0)) * 5 + int(st.get("villagers_trained", 0)) * 2 \
		+ int(st.get("troops_trained", 0)) * 3 + int(st.get("villagers_killed", 0)) * 4 \
		+ int(st.get("troops_killed", 0)) * 6 + int(st.get("buildings_built", 0)) * 5 \
		+ int(st.get("buildings_destroyed", 0)) * 20


func _num_full(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


func toggle_menu() -> void:
	menu_panel.visible = not menu_panel.visible
	if menu_panel.visible:
		_refresh_players()
		resign_btn.text = "Resign"


func menu_open() -> bool:
	return menu_panel.visible or settings_panel.visible


func settings_open() -> bool:
	return settings_panel.visible


func _help_text() -> String:
	var k := func(a): return Settings.key_name(a)
	return "Left-drag: select   Right-click: move / gather / attack / build\n%s%s%s%s / arrows / screen edge: scroll   Wheel: zoom\n%s: village center / leader   %s: upgrades   %s: idle villager   %s: delete\n%s: call villagers to arms   %s: villagers gather last resource\n%s: full map   %s: last alert   %s: pause   %s: scoreboard   Esc: menu\nWhile placing: %s rotates, Shift-click places several\nCtrl+1-9: make the selection a group   1-9: select it, twice: go there\n%s: bug note (picture + what's wrong)   %s: full bug report" % [
		k.call("cam_up"), k.call("cam_left"), k.call("cam_down"), k.call("cam_right"),
		k.call("select_capital"), k.call("open_upgrades"), k.call("idle_villager"), k.call("delete_selected"),
		k.call("call_to_arms"), k.call("back_to_work"), k.call("toggle_map"), k.call("jump_alert"), k.call("toggle_pause"), k.call("scoreboard"), k.call("rotate_building"), k.call("bug_note"), k.call("bug_report")]


func _on_resign() -> void:
	var now := Time.get_ticks_msec()
	if Settings.get_v("confirm_resign") and now - _resign_armed_ms > 3000:
		_resign_armed_ms = now
		resign_btn.text = "Click again to resign"
		return
	game.send({"t": "resign"})
	menu_panel.visible = false


## Rows in the menu: colour, name, civilization, status, ping.
func _refresh_players() -> void:
	for c in player_rows.get_children():
		c.queue_free()
	var sim: Sim = game.sim
	for p in sim.players:
		var row := MenuKit.strip(player_rows, 26)
		var sw := ColorRect.new()
		sw.color = Mods.team_color(p.slot)
		sw.custom_minimum_size = Vector2(16, 16)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sw)
		var nm := Label.new()
		var tag := ""
		if p.peer == Net.my_id():
			tag = "  (you)"
		elif p.peer == 1 and Net.online:
			tag = "  (host)"
		nm.text = p.name + tag
		nm.custom_minimum_size = Vector2(150, 0)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		nm.add_theme_color_override("font_color", Mods.team_color(p.slot).lightened(0.35))
		row.add_child(nm)
		var cv := Label.new()
		cv.text = Mods.data.civs.get(p.civ, {}).get("name", p.civ)
		cv.custom_minimum_size = Vector2(110, 0)
		row.add_child(cv)
		var tm := Label.new()
		tm.text = "Team %d" % int(p.team) if int(p.team) > 0 else "No team"
		tm.custom_minimum_size = Vector2(70, 0)
		tm.add_theme_color_override("font_color", UITheme.MUTED if int(p.team) == 0 else Color8(240, 220, 160))
		row.add_child(tm)
		var stl := Label.new()
		stl.custom_minimum_size = Vector2(90, 0)
		if not p.alive:
			stl.text = "Defeated"
			stl.add_theme_color_override("font_color", Color8(220, 90, 70))
		elif p.peer > 0 and Net.online and not (p.peer in game.expected) and p.peer != Net.my_id():
			stl.text = "Left"
			stl.add_theme_color_override("font_color", UITheme.MUTED)
		else:
			stl.text = "Playing"
			stl.add_theme_color_override("font_color", Color8(150, 220, 120))
		row.add_child(stl)
		var pg := Label.new()
		pg.custom_minimum_size = Vector2(90, 0)
		pg.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if p.peer < 0:
			var diff: String = str(Net.players.get(p.peer, {}).get("difficulty", "normal"))
			pg.text = "AI - " + diff.capitalize()
			pg.add_theme_color_override("font_color", UITheme.MUTED)
		elif Net.online and p.peer == 1:
			pg.text = "host"
			if Net.is_host():
				pg.add_theme_color_override("font_color", UITheme.MUTED)
		elif Net.online:
			var ms := Net.ping_of(p.peer)
			if ms < 0:
				pg.text = "... ms"
			else:
				pg.text = "%d ms" % ms
				pg.add_theme_color_override("font_color",
					Color8(150, 220, 120) if ms < 80 else (Color8(240, 200, 90) if ms < 160 else Color8(230, 90, 70)))
		row.add_child(pg)


var _map_seen: Label           # how much of the world is explored
var _map_keys: Label


## The four corners beside the big map's diamond: who is who, how much is explored, what the signs mean, what the
## mouse does there.
func _fill_map_corners(field: Control) -> void:
	var over := Control.new()
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	field.add_child(over)
	var boxes := []
	for i in 4:
		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 3)
		over.add_child(v)
		v.set_anchors_and_offsets_preset([Control.PRESET_TOP_LEFT, Control.PRESET_TOP_RIGHT, Control.PRESET_BOTTOM_LEFT, Control.PRESET_BOTTOM_RIGHT][i],
			Control.PRESET_MODE_MINSIZE, 10)
		v.grow_horizontal = Control.GROW_DIRECTION_BEGIN if i % 2 == 1 else Control.GROW_DIRECTION_END
		v.grow_vertical = Control.GROW_DIRECTION_BEGIN if i > 1 else Control.GROW_DIRECTION_END
		boxes.append(v)
	var sim: Sim = game.sim
	boxes[0].add_child(_map_heading("PLAYERS"))
	for p in sim.players:
		var side := "  (you)" if p.slot == game.my_slot else ("  (ally)" if not sim.is_enemy(game.my_slot, p.slot) else "")
		boxes[0].add_child(_map_sign(Mods.team_color(p.slot), Vector2(14, 10), str(p.name).left(18) + side))
	boxes[1].add_child(_map_heading("EXPLORED"))
	_map_seen = WindowParts.label("", 26, UITheme.GOLD_TEXT)
	_map_seen.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boxes[1].add_child(_map_seen)
	boxes[2].add_child(_map_heading("SIGNS"))
	boxes[2].add_child(_map_sign(UITheme.TEXT, Vector2(16, 9), "Building"))
	boxes[2].add_child(_map_sign(UITheme.TEXT, Vector2(6, 6), "Unit"))
	boxes[2].add_child(_map_sign(Color8(220, 212, 190), Vector2(14, 14), "Ruin (its edge: who holds it)", true))
	boxes[3].add_child(_map_heading("MOUSE"))
	_map_keys = WindowParts.label("", 14)
	_map_keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	boxes[3].add_child(_map_keys)
	# (counting what is explored goes over the whole map: twice a second while it is open is plenty)
	var t := Timer.new()
	t.wait_time = 0.5
	t.timeout.connect(_say_explored)
	big_map.add_child(t)
	big_map.visibility_changed.connect(func():
		if big_map.visible:
			_say_explored()
			t.start()
		else:
			t.stop())


func _say_explored() -> void:
	if game.vision != null:
		_map_seen.text = "%d%%" % int(round(game.vision.explored_fraction() * 100))
	_map_keys.text = "Click: go there\nRight-click: send selected units\n%s / Esc: close" % Settings.key_name("toggle_map")


func _map_heading(text: String) -> Control:
	var h := UITheme.heading(text, 13)
	h.custom_minimum_size = Vector2(170, 0)
	return h


## A sign as the map draws it, and what it stands for.
func _map_sign(c: Color, px: Vector2, text: String, diamond := false) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	var box := Control.new()
	box.custom_minimum_size = Vector2(18, 16)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.draw.connect(func():
		var r := Rect2((box.size - px) / 2.0, px)
		if diamond:
			var m := r.get_center()
			box.draw_colored_polygon(PackedVector2Array([Vector2(m.x, r.position.y + 2), Vector2(r.end.x, m.y), Vector2(m.x, r.end.y - 2), Vector2(r.position.x, m.y)]), c)
		else:
			box.draw_rect(r.grow(1.0), Color8(30, 20, 14))
			box.draw_rect(r, c))
	row.add_child(box)
	row.add_child(WindowParts.label(text, 14))
	return row


## The tablets on the map's stone: the view nearer or farther, round the middle of the screen (the wheel's limits).
func _zoom_step(f: float) -> void:
	game.zoom_at(clampf(game.zoom_level * f, 0.6, 4.0), game.get_viewport().get_visible_rect().size / 2.0)


func open_big_map() -> void:
	big_map.visible = true
	Sfx.play("ui_select")


func close_big_map() -> void:
	big_map.visible = false


func toggle_big_map() -> void:
	if big_map.visible:
		close_big_map()
	else:
		open_big_map()


func toggle_tree() -> void:
	if tree.visible:
		tree.visible = false
	else:
		tree.open()
