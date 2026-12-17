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


## Everyone's totals for the match, side by side.
func show_scoreboard() -> void:
	var sim: Sim = game.sim
	for c in score_box.get_children():
		c.queue_free()
	var title := "Scoreboard"
	var tcol := UITheme.GOLD
	if sim.winner != -2:
		if sim.is_winner(game.my_slot):
			title = "Victory!" if sim.winners.size() == 1 else "Your team wins!"
		elif sim.winner == -1:
			title = "Draw"
		else:
			title = "Defeat"
			tcol = Color8(220, 100, 80)
	score_box.add_child(UITheme.title(title, 34, tcol))
	var secs := sim.tick / Sim.TPS
	var sub := Label.new()
	var how := ""
	if sim.winner >= 0:
		var names := sim.winners.map(func(s): return sim.players[s].name)
		how = "%s held the last Village Center%s.  " % [" & ".join(names), "s" if names.size() > 1 else ""]
	sub.text = "%sGame time %d:%02d" % [how, secs / 60, secs % 60]
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", UITheme.MUTED)
	score_box.add_child(sub)
	score_box.add_child(UITheme.band())

	var res_list := ["food", "wood", "clay", "metal"]
	var cols := [["Player", ""]]
	for r in res_list:
		cols.append([_res_name(r), "Gathered"])
	cols.append_array([["Made", "bricks, leather..."], ["Research", "points"], ["Food", "eaten"],
		["Villagers", "trained"], ["Troops", "trained"], ["Villagers", "killed"], ["Troops", "killed"],
		["Buildings", "built"], ["Buildings", "destroyed"], ["Units", "lost"], ["Score", ""]])
	var grid := GridContainer.new()
	grid.columns = cols.size()
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 6)
	score_box.add_child(grid)
	for c in cols:
		var l := Label.new()
		l.text = c[0] + ("\n" + c[1] if c[1] != "" else "\n")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if c[0] != "Player" else HORIZONTAL_ALIGNMENT_LEFT
		l.add_theme_color_override("font_color", UITheme.GOLD_TEXT)
		l.add_theme_font_size_override("font_size", 14)
		grid.add_child(l)
	# best score first
	var order: Array = sim.players.duplicate()
	order.sort_custom(func(a, b): return score_of(a) > score_of(b))
	for p in order:
		var st: Dictionary = p.get("stats", Sim.new_stats())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var sw := ColorRect.new()
		sw.color = Mods.team_color(p.slot)
		sw.custom_minimum_size = Vector2(14, 14)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sw)
		var nm := Label.new()
		var tag := ""
		if sim.is_winner(p.slot):
			tag = "  (winner)"
		elif not p.alive:
			tag = "  (defeated)"
		nm.text = p.name + tag
		nm.add_theme_color_override("font_color", Mods.team_color(p.slot).lightened(0.35))
		row.add_child(nm)
		grid.add_child(row)
		var made := 0
		for r in st.get("made", {}):
			made += int(st.made[r])
		var vals := []
		for r in res_list:
			vals.append(int(st.get("gathered", {}).get(r, 0)))
		vals.append_array([made, int(st.get("research", 0)), int(p.get("food_eaten", 0)),
			int(st.get("villagers_trained", 0)), int(st.get("troops_trained", 0)),
			int(st.get("villagers_killed", 0)), int(st.get("troops_killed", 0)),
			int(st.get("buildings_built", 0)), int(st.get("buildings_destroyed", 0)),
			int(st.get("units_lost", 0)), score_of(p)])
		for i in vals.size():
			var l := Label.new()
			l.text = _num_full(vals[i])
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			if i == vals.size() - 1:
				l.add_theme_color_override("font_color", UITheme.GOLD_TEXT)
			grid.add_child(l)
	# plunder: what each player carried off from enemy storehouses and Village Centers
	var pbits := []
	for p in sim.players:
		var pl: Dictionary = p.get("stats", {}).get("plundered", {})
		if not pl.is_empty():
			pbits.append("%s took %s" % [p.name, ", ".join(pl.keys().map(func(r): return "%d %s" % [int(pl[r]), r]))])
	if not pbits.is_empty():
		var pn := Label.new()
		pn.text = "Plunder - " + ";  ".join(pbits)
		pn.add_theme_color_override("font_color", UITheme.MUTED)
		pn.add_theme_font_size_override("font_size", 14)
		pn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		score_box.add_child(pn)
	if sim.players.any(func(p): return int(p.get("stats", {}).get("starved", 0)) + int(p.get("stats", {}).get("eaten", 0)) > 0):
		var note := Label.new()
		var bits := []
		for p in sim.players:
			var sv := int(p.stats.get("starved", 0))
			var et := int(p.stats.get("eaten", 0))
			if sv + et > 0:
				bits.append("%s: %d starved, %d eaten in the famine" % [p.name, sv, et])
		note.text = "Hard winters - " + ";  ".join(bits)
		note.add_theme_color_override("font_color", UITheme.MUTED)
		note.add_theme_font_size_override("font_size", 14)
		score_box.add_child(note)
	score_box.add_child(UITheme.band())
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 16)
	score_box.add_child(btns)
	var keep := Button.new()
	keep.text = "Keep watching" if sim.winner != -2 else "Back to game (%s)" % Settings.key_name("scoreboard")
	keep.pressed.connect(func(): score_panel.visible = false)
	btns.add_child(keep)
	var leave := Button.new()
	leave.text = "Leave to main menu"
	leave.pressed.connect(func(): game.quit_requested.emit())
	btns.add_child(leave)
	score_panel.visible = true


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
	return "Left-drag: select   Right-click: move / gather / attack / build\n%s%s%s%s / arrows / screen edge: scroll   Wheel: zoom\n%s: village center / leader   %s: upgrades   %s: idle villager   %s: delete\n%s: call villagers to arms   %s: full map   %s: last alert   %s: pause   %s: scoreboard   Esc: menu\nWhile placing: %s rotates, Shift-click places several\n%s: bug note (picture + what's wrong)   %s: full bug report" % [
		k.call("cam_up"), k.call("cam_left"), k.call("cam_down"), k.call("cam_right"),
		k.call("select_capital"), k.call("open_upgrades"), k.call("idle_villager"), k.call("delete_selected"),
		k.call("call_to_arms"), k.call("toggle_map"), k.call("jump_alert"), k.call("toggle_pause"), k.call("scoreboard"), k.call("rotate_building"), k.call("bug_note"), k.call("bug_report")]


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
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		player_rows.add_child(row)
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
		nm.custom_minimum_size = Vector2(190, 0)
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
		elif not Net.online:
			pg.text = ""
		elif p.peer == 1 and Net.is_host():
			pg.text = "host"
			pg.add_theme_color_override("font_color", UITheme.MUTED)
		else:
			var ms := Net.ping_of(p.peer)
			if p.peer == 1:
				ms = 0
			if ms < 0:
				pg.text = "... ms"
			elif p.peer == 1:
				pg.text = "host"
			else:
				pg.text = "%d ms" % ms
				pg.add_theme_color_override("font_color",
					Color8(150, 220, 120) if ms < 80 else (Color8(240, 200, 90) if ms < 160 else Color8(230, 90, 70)))
		row.add_child(pg)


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
