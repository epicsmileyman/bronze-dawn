extends CanvasLayer
## Resource bar, selection panel with build/train/research buttons, messages.

var game  # game.gd

var res_labels: Dictionary = {}
var res_panels: Dictionary = {}  # resource -> its plate on the top bar (for the hover popup)
var pop_panel: Control
var food_rate: Label           # "+42/min" next to the food count
var research_rate: Label       # "+1/m" next to research
var civ_panel: Control
var civ_bar: ProgressBar       # civilization points towards founding a civilization
var civ_pts: Label
var food_panel: Control        # the food plate (its tooltip has the full breakdown)
var _food_hist: Array = []     # [tick, food_in, food_spent] samples for per-minute rates
var _food_t := 0.0
var pop_label: Label
var idle_panel: Control
var season_panel: Control
var season_icon: TextureRect
var season_label: Label
var _season_shown := ""
var idle_label: Label
var _idle_ids: Array = []
var _census_t := 1.0
var _shown_starving := false
var _shown_full := false
var civ_label: Label
var info_icon: TextureRect
var info_portrait: PanelContainer
var info_name: Label
var info_detail: Label
var buttons: GridContainer
var queue_box: HBoxContainer
var minimap: Control
var big_map: PanelContainer
var big_minimap: Control
var command_panel: PanelContainer
var player_rows: VBoxContainer
var _menu_accum := 0.0
var tree
var msg_box: VBoxContainer
var msg_frame: PanelContainer
var center_label: Label
var menu_panel: PanelContainer
var settings_panel: SettingsPanel
var market: MarketWindow
var fps_label: Label
var resign_btn: Button
var _resign_armed_ms := -100000
var _sig := ""
var _demolish_at := -100000      # when Demolish was clicked once (a second click within 3 s confirms)
var _demolish_ids := []
var _accum := 0.0
var score_panel: PanelContainer
var _score_ms := 0            # when the open scoreboard was last refreshed
var score_box: VBoxContainer
var _score_shown := false



func _ready() -> void:
	var root := Control.new()
	root.theme = UITheme.get_theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# ---- top bar: no background, just small see-through chips floating over the map
	var top := MarginContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top"]:
		top.add_theme_constant_override("margin_" + side, 6)
	root.add_child(top)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 5)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(hb)
	for r in game.sim.resources():
		var plate := _plate(hb)
		res_panels[r] = plate.get_parent()
		plate.get_parent().tooltip_text = _res_name(r)
		var ic := TextureRect.new()
		ic.texture = Mods.tex(Mods.data.game.get("resource_icons", {}).get(r, ""))
		ic.custom_minimum_size = Vector2(22, 22)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.add_child(ic)
		var l := _hud_label(17)
		l.custom_minimum_size = Vector2(32, 0)
		l.add_theme_color_override("font_color", UITheme.GOLD)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.add_child(l)
		res_labels[r] = l
		if r == "research":
			# research stands out: a blue-ish number and how fast it's coming in
			l.add_theme_color_override("font_color", Color8(170, 210, 255))
			research_rate = _hud_label(12)
			research_rate.mouse_filter = Control.MOUSE_FILTER_IGNORE
			research_rate.add_theme_color_override("font_color", Color8(170, 210, 255))
			plate.add_child(research_rate)
		if r == "food":
			l.custom_minimum_size = Vector2(34, 0)
			food_rate = _hud_label(12)
			food_rate.mouse_filter = Control.MOUSE_FILTER_IGNORE
			food_rate.custom_minimum_size = Vector2(44, 0)
			plate.add_child(food_rate)
			food_panel = plate.get_parent()
			food_panel.tooltip_text = "Food"
	var pplate := _plate(hb)
	pop_panel = pplate.get_parent()
	pop_panel.tooltip_text = "People"
	var pic := TextureRect.new()
	pic.texture = Mods.tex(Mods.data.units.get("villager", {}).get("icon", ""))
	pic.custom_minimum_size = Vector2(22, 22)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pplate.add_child(pic)
	pop_label = _hud_label(17)
	pop_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pplate.add_child(pop_label)
	# villagers with nothing to do: a little box right beside People. Click to jump to one.
	var iplate := _plate(hb)
	idle_panel = iplate.get_parent()
	idle_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	idle_panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	idle_panel.gui_input.connect(_on_idle_click)
	var iic := TextureRect.new()
	iic.texture = Mods.tex(Mods.data.units.get("villager", {}).get("icon", ""))
	iic.custom_minimum_size = Vector2(22, 22)
	iic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	iic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	iic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	iplate.add_child(iic)
	var zz := _hud_label(11)
	zz.text = "zz"
	zz.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zz.add_theme_color_override("font_color", Color8(200, 200, 230))
	zz.position = Vector2(14, -2)
	iic.add_child(zz)
	idle_label = _hud_label(17)
	idle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	idle_label.custom_minimum_size = Vector2(12, 0)
	iplate.add_child(idle_label)
	# the season and how long it has left
	var splate := _plate(hb)
	season_panel = splate.get_parent()
	season_icon = TextureRect.new()
	season_icon.custom_minimum_size = Vector2(22, 22)
	season_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	season_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	season_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	splate.add_child(season_icon)
	season_label = _hud_label(15)
	season_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	splate.add_child(season_label)
	season_panel.visible = game.sim.season_ticks > 0
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(spacer)
	var cplate := _plate(hb)
	civ_panel = cplate.get_parent()
	civ_panel.visible = false     # (removed from the top bar: civilization and points are in the Upgrades window)
	civ_label = _hud_label(15)
	civ_label.add_theme_color_override("font_color", Mods.team_color(game.my_slot).lightened(0.45))
	civ_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cplate.add_child(civ_label)
	# progress towards founding a civilization (Wanderers only)
	civ_bar = ProgressBar.new()
	civ_bar.custom_minimum_size = Vector2(70, 8)
	civ_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	civ_bar.show_percentage = false
	civ_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color8(20, 12, 8, 200)
	bg.set_corner_radius_all(2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UITheme.GOLD
	fill.set_corner_radius_all(2)
	civ_bar.add_theme_stylebox_override("background", bg)
	civ_bar.add_theme_stylebox_override("fill", fill)
	cplate.add_child(civ_bar)
	civ_pts = _hud_label(12)
	civ_pts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cplate.add_child(civ_pts)
	var tbtn := Button.new()
	tbtn.text = "Upgrades (%s)" % Settings.key_name("open_upgrades")
	_on_settings(func(): tbtn.text = "Upgrades (%s)" % Settings.key_name("open_upgrades"))
	tbtn.pressed.connect(toggle_tree)
	_compact_button(tbtn)
	hb.add_child(tbtn)
	var mbtn := Button.new()
	_compact_button(mbtn)
	mbtn.text = "Menu"
	mbtn.pressed.connect(toggle_menu)
	hb.add_child(mbtn)

	# ---- command panel (bottom left): only as wide and tall as what's selected needs
	var bottom := PanelContainer.new()
	bottom.add_theme_stylebox_override("panel", _box())
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = 6
	bottom.offset_bottom = -6
	root.add_child(bottom)
	command_panel = bottom
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 10)
	bottom.add_child(bh)
	var portrait := PanelContainer.new()
	info_portrait = portrait
	portrait.mouse_filter = Control.MOUSE_FILTER_STOP     # (so it can show what the selection is and does)
	portrait.add_theme_stylebox_override("panel", UITheme.slot_style())
	portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	bh.add_child(portrait)
	info_icon = TextureRect.new()
	info_icon.custom_minimum_size = Vector2(76, 76)
	info_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	info_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	info_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.add_child(info_icon)
	var iv := VBoxContainer.new()
	iv.custom_minimum_size = Vector2(210, 0)
	iv.add_theme_constant_override("separation", 2)
	bh.add_child(iv)
	info_name = UITheme.title("", 16)
	info_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	iv.add_child(info_name)
	info_detail = Label.new()
	info_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_detail.custom_minimum_size = Vector2(210, 0)
	info_detail.add_theme_font_size_override("font_size", 14)
	iv.add_child(info_detail)
	# training / research queue sits under the description
	queue_box = HBoxContainer.new()
	queue_box.add_theme_constant_override("separation", 3)
	iv.add_child(queue_box)
	buttons = GridContainer.new()
	buttons.columns = 8
	buttons.add_theme_constant_override("h_separation", 3)
	buttons.add_theme_constant_override("v_separation", 3)
	buttons.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	bh.add_child(buttons)

	# ---- minimap (bottom right), in its own frame
	var mpanel := PanelContainer.new()
	mpanel.add_theme_stylebox_override("panel", _box())
	mpanel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	mpanel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	mpanel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	mpanel.offset_right = -6
	mpanel.offset_bottom = -6
	root.add_child(mpanel)
	var mframe := PanelContainer.new()
	mframe.add_theme_stylebox_override("panel", UITheme.slot_style())
	mpanel.add_child(mframe)
	minimap = preload("res://scripts/ui/minimap.gd").new()
	minimap.game = game
	minimap.custom_minimum_size = Vector2(256, 128)
	mframe.add_child(minimap)
	minimap.want_big.connect(open_big_map)

	# ---- messages + center text
	msg_frame = PanelContainer.new()
	var mst := StyleBoxFlat.new()
	mst.bg_color = Color(0.11, 0.10, 0.09, 0.74)
	mst.border_color = Color(0.72, 0.56, 0.24, 0.9)
	mst.set_border_width_all(2)
	mst.set_content_margin_all(8)
	msg_frame.add_theme_stylebox_override("panel", mst)
	msg_frame.position = Vector2(8, 42)
	msg_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(msg_frame)
	msg_box = VBoxContainer.new()
	msg_box.add_theme_constant_override("separation", 2)
	msg_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	msg_frame.add_child(msg_box)
	center_label = UITheme.title("", 28)
	center_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	center_label.position.y = 70
	center_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	root.add_child(center_label)

	# ---- upgrade tree window
	tree = preload("res://scripts/ui/techtree.gd").new()
	tree.game = game
	root.add_child(tree)

	# ---- in-game menu
	menu_panel = PanelContainer.new()
	menu_panel.add_theme_stylebox_override("panel", _box())
	menu_panel.set_anchors_preset(Control.PRESET_CENTER)
	menu_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	menu_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	menu_panel.visible = false
	root.add_child(menu_panel)
	var mv := VBoxContainer.new()
	menu_panel.add_child(mv)
	mv.add_theme_constant_override("separation", 8)
	mv.custom_minimum_size = Vector2(560, 0)
	mv.add_child(UITheme.title("MENU", 24))
	mv.add_child(UITheme.band())
	var ph := UITheme.title("PLAYERS", 14)
	ph.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	mv.add_child(ph)
	player_rows = VBoxContainer.new()
	player_rows.add_theme_constant_override("separation", 4)
	mv.add_child(player_rows)
	if not Net.online:
		var note := Label.new()
		note.text = "Single player: the game is paused while this menu is open." if Settings.get_v("pause_in_menu") \
			else "Single player: the game keeps running while this menu is open."
		note.add_theme_color_override("font_color", UITheme.MUTED)
		mv.add_child(note)
	# this map's seed, to play it again later (type it into the lobby's Seed box)
	var sr := HBoxContainer.new()
	mv.add_child(sr)
	var seed_lbl := Label.new()
	seed_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_lbl.add_theme_color_override("font_color", UITheme.MUTED)
	sr.add_child(seed_lbl)
	var cs := Button.new()
	cs.text = "Copy seed"
	cs.tooltip_text = "Type it into the lobby's Seed box (same environment, size and number of players) to play this map again."
	cs.pressed.connect(func(): DisplayServer.clipboard_set(str(game.sim.map_seed)); cs.text = "Copied!")
	sr.add_child(cs)
	menu_panel.visibility_changed.connect(func():
		if menu_panel.visible and game != null and game.sim != null:
			seed_lbl.text = "Map: %s, %dx%d, seed %d" % [Sim.MAP_TYPES.get(game.sim.map_type, game.sim.map_type), game.sim.N, game.sim.N, game.sim.map_seed]
			cs.text = "Copy seed")
	mv.add_child(UITheme.band())
	var help := Label.new()
	help.text = _help_text()
	_on_settings(func(): help.text = _help_text())
	mv.add_child(help)
	var setb := Button.new()
	setb.text = "Settings"
	setb.pressed.connect(func(): menu_panel.visible = false; settings_panel.visible = true)
	mv.add_child(setb)
	resign_btn = Button.new()
	resign_btn.text = "Resign"
	resign_btn.pressed.connect(_on_resign)
	mv.add_child(resign_btn)
	var quit := Button.new()
	quit.text = "Leave to main menu"
	quit.pressed.connect(func(): game.quit_requested.emit())
	mv.add_child(quit)
	var scb := Button.new()
	scb.text = "Scoreboard"
	scb.pressed.connect(func(): menu_panel.visible = false; show_scoreboard())
	mv.add_child(scb)
	var close := Button.new()
	close.text = "Back to game"
	close.pressed.connect(func(): menu_panel.visible = false)
	mv.add_child(close)

	# ---- settings (same window as on the main menu)
	var sc := CenterContainer.new()
	sc.set_anchors_preset(Control.PRESET_FULL_RECT)
	sc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sc)
	settings_panel = SettingsPanel.new(true)
	settings_panel.visible = false
	settings_panel.closed.connect(func(): menu_panel.visible = true; _refresh_players())
	sc.add_child(settings_panel)

	# ---- market window
	var mc := CenterContainer.new()
	mc.set_anchors_preset(Control.PRESET_FULL_RECT)
	mc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(mc)
	market = MarketWindow.new(game)
	mc.add_child(market)

	# ---- the full map: the whole world on one screen, like its own tab
	big_map = PanelContainer.new()
	big_map.add_theme_stylebox_override("panel", _box())
	big_map.set_anchors_preset(Control.PRESET_FULL_RECT)
	big_map.offset_left = 30
	big_map.offset_top = 44
	big_map.offset_right = -30
	big_map.offset_bottom = -30
	big_map.visible = false
	root.add_child(big_map)
	var bv := VBoxContainer.new()
	big_map.add_child(bv)
	var bt := HBoxContainer.new()
	bv.add_child(bt)
	var bl := UITheme.title("Map", 22)
	bl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	bt.add_child(bl)
	var bx := Button.new()
	bx.text = "Close"
	bx.focus_mode = Control.FOCUS_NONE
	bx.pressed.connect(close_big_map)
	bt.add_child(bx)
	var bframe := PanelContainer.new()
	bframe.add_theme_stylebox_override("panel", UITheme.slot_style())
	bframe.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bv.add_child(bframe)
	big_minimap = preload("res://scripts/ui/minimap.gd").new()
	big_minimap.game = game
	big_minimap.big = true
	big_minimap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bframe.add_child(big_minimap)
	big_minimap.want_close.connect(close_big_map)

	# ---- the scoreboard: comes up when the game is won (and from the menu any time)
	var scc := CenterContainer.new()
	scc.set_anchors_preset(Control.PRESET_FULL_RECT)
	scc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(scc)
	score_panel = PanelContainer.new()
	score_panel.add_theme_stylebox_override("panel", _box())
	score_panel.visible = false
	scc.add_child(score_panel)
	score_box = VBoxContainer.new()
	score_box.add_theme_constant_override("separation", 10)
	score_panel.add_child(score_box)

	# ---- natural disaster pop-up (top middle; the game keeps going)
	_build_disaster_box(root)

	# ---- FPS counter
	fps_label = _hud_label(14)
	fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	fps_label.position = Vector2(-90, 40)
	fps_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(fps_label)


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
	return "Left-drag: select   Right-click: move / gather / attack / build\n%s%s%s%s / arrows / screen edge: scroll   Wheel: zoom\n%s: village center / leader   %s: upgrades   %s: idle villager   %s: delete\n%s: call villagers to arms   %s: full map   %s: last alert   %s: pause   %s: scoreboard   Esc: menu\nWhile placing: %s rotates, Shift-click places several" % [
		k.call("cam_up"), k.call("cam_left"), k.call("cam_down"), k.call("cam_right"),
		k.call("select_capital"), k.call("open_upgrades"), k.call("idle_villager"), k.call("delete_selected"),
		k.call("call_to_arms"), k.call("toggle_map"), k.call("jump_alert"), k.call("toggle_pause"), k.call("scoreboard"), k.call("rotate_building")]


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


func _box() -> StyleBox:
	return UITheme.panel_style()


var _hud_acc := 0.0


## Runs f when a setting changes, for as long as this HUD exists (a plain lambda stayed connected
## after leaving the match, and then poked at freed labels).
var _settings_hooks: Array = []


func _on_settings(f: Callable) -> void:
	Settings.changed.connect(f)
	_settings_hooks.append(f)


func _exit_tree() -> void:
	for f in _settings_hooks:
		if Settings.changed.is_connected(f):
			Settings.changed.disconnect(f)
	_settings_hooks.clear()


func _process(delta: float) -> void:
	if game == null or game.sim == null:
		return
	_update_hover_tip(delta)
	# the top bar and panel are text: 15 updates a second look instant and cost a quarter of
	# updating every frame (they count things across the whole map)
	_hud_acc += delta
	if _hud_acc < 1.0 / 15.0:
		return
	var _t0 := Time.get_ticks_usec()
	_process_inner(_hud_acc)
	_hud_acc = 0.0
	game._perf("hud", _t0)


func _process_inner(delta: float) -> void:
	var sim: Sim = game.sim
	var p: Dictionary = sim.players[game.my_slot]
	for r in res_labels:
		var txt := str(p.res.get(r, 0))
		if res_labels[r].text != txt:
			res_labels[r].text = txt
	var starving: bool = p.get("starving", false)
	if starving != _shown_starving:
		_shown_starving = starving
		res_labels.food.add_theme_color_override("font_color", Color8(240, 90, 70) if starving else UITheme.GOLD)
	_food_t += delta
	if _food_t > 0.5:
		_food_t = 0.0
		_update_food(sim, p)
		_update_res_tips(sim, p)
	pop_label.text = "%d/%d" % [p.pop, p.pop_cap]
	civ_label.text = Mods.data.civs.get(p.civ, {}).get("name", p.civ)
	var wand: bool = sim.is_wanderer(game.my_slot)
	# civilization points: no limit, the real total is always shown
	civ_bar.visible = false     # (no progress bar: just the number)
	civ_pts.visible = true
	civ_pts.text = str(int(p.tech_points))
	if wand:
		var need: int = sim.civ_points_needed()
		civ_panel.tooltip_text = "%s - %s\nCivilization points: %d (no limit).\nEvery research point you spend on upgrades earns one. With %d or more, found a civilization at your Village Center or in the Upgrades window.\n(These are not research points: research is the blue clay-tablet count.)" % [
			p.name, civ_label.text, p.tech_points, need]
	else:
		civ_panel.tooltip_text = "%s - %s\nCivilization points: %d (no limit): every research point you spend on upgrades earns one." % [p.name, civ_label.text, p.tech_points]
	var full: bool = p.pop >= p.pop_cap
	if full != _shown_full:
		_shown_full = full
		pop_label.add_theme_color_override("font_color", Color(1, 0.5, 0.4) if full else Color.WHITE)
	# counting across the whole map (idle villagers, the cold): a few times a second is plenty
	_census_t += delta
	if _census_t > 0.3:
		_census_t = 0.0
		_update_idle(sim)
		_update_season(sim)
	_check_disaster(sim, delta)

	# messages fade after 6 s
	var now := Time.get_ticks_msec()
	var keep := int(float(Settings.get_v("message_time")) * 1000)
	game.messages = game.messages.filter(func(m): return now - m[1] < keep)
	while game.messages.size() > 6:
		game.messages.pop_front()
	var want: int = game.messages.size()
	while msg_box.get_child_count() < want:
		var l := _hud_label(16)
		l.add_theme_color_override("font_color", UITheme.TEXT_LIGHT)
		msg_box.add_child(l)
	for i in msg_box.get_child_count():
		var l: Label = msg_box.get_child(i)
		l.visible = i < want
		if i < want:
			l.text = game.messages[i][0]
	msg_frame.visible = want > 0
	msg_frame.reset_size()

	var ct := ""
	if sim.winner != -2:
		if sim.is_winner(game.my_slot):
			ct = "Victory!" if sim.winners.size() == 1 else "Your team wins!"
		elif sim.winner == -1:
			ct = "Draw."
		elif sim.winners.size() > 1:
			ct = "Team %d wins." % int(sim.players[sim.winner].team)
		else:
			ct = "%s wins." % sim.players[sim.winner].name
	elif not p.alive:
		ct = "You have been defeated."
	elif game.desync:
		ct = "Out of sync! Make sure everyone has the same mods."
	elif game.show_waiting and sim.tick > 3:
		ct = "Waiting for other players..."
	elif game.is_paused() and not menu_open():
		ct = "Paused (%s to continue)" % Settings.key_name("toggle_pause")
	center_label.text = ct if not score_panel.visible else ""
	# an open scoreboard during the match: fresh numbers once a second
	if score_panel.visible and sim.winner == -2 and Time.get_ticks_msec() - _score_ms > 1000:
		_score_ms = Time.get_ticks_msec()
		show_scoreboard()
	if sim.winner != -2 and not _score_shown:
		_score_shown = true
		show_scoreboard()

	# the command panel hugs its contents: shrink it back when a smaller selection needs less room
	if command_panel.size != command_panel.get_combined_minimum_size():
		command_panel.reset_size()
		command_panel.offset_bottom = -6
		command_panel.offset_top = -6 - command_panel.size.y
	fps_label.visible = Settings.get_v("show_fps")
	if fps_label.visible:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if resign_btn.text != "Resign" and Time.get_ticks_msec() - _resign_armed_ms > 3000:
		resign_btn.text = "Resign"
	if menu_panel.visible:
		_menu_accum += delta
		if _menu_accum > 0.5:
			_menu_accum = 0.0
			_refresh_players()
	_accum += delta
	# a big selection (a whole army) is a lot to look over: refresh it less often
	if _accum > (0.15 if game.selected.size() <= 25 else 0.5):
		_accum = 0
		_refresh_selection()


## Food per minute: what came in, what everyone eats, and the difference.
func food_rates(sim: Sim, p: Dictionary) -> Dictionary:
	_food_hist.append([sim.tick, int(p.food_in), int(p.food_spent)])
	# keep one minute of samples (game time)
	while _food_hist.size() > 2 and sim.tick - int(_food_hist[1][0]) >= 60 * Sim.TPS:
		_food_hist.pop_front()
	var first: Array = _food_hist[0]
	var secs := float(sim.tick - int(first[0])) / Sim.TPS
	var per_min := 60.0 / maxf(secs, 1.0)
	var eat := float(p.get("upkeep_rate", 0.0))
	if sim.tick < Sim.UPKEEP_SECONDS * Sim.TPS:
		eat = _upkeep_now(sim, p.slot)
	var income := (int(p.food_in) - int(first[1])) * per_min
	return {"income": income, "eaten": eat, "net": income - eat,
		"spent": (int(p.food_spent) - int(first[2])) * per_min, "measured": secs >= 15.0}


func _upkeep_now(sim: Sim, slot: int) -> float:
	var t := 0.0
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e.k == "u" and e.owner == slot:
			t += sim.stat(e, "upkeep", 0)
	return t


func _res_name(r: String) -> String:
	return str(Mods.data.game.get("resource_info", {}).get(r, {}).get("name", r.capitalize()))


func _res_text(r: String) -> String:
	return str(Mods.data.game.get("resource_info", {}).get(r, {}).get("text", ""))


## Hover popups for wood, clay, metal and People (food has its own, with the eating breakdown).
## Everything the top bar counts across your people, in ONE pass over the game's units (there were five,
## each walking all 8,000 at the population cap, landing together as a 40-60 ms pause twice a second):
## how many of each kind, villagers and what they're gathering, soldiers, idle villagers, the cold.
var _cs := {}
func _census(sim: Sim) -> void:
	var mine: int = game.my_slot
	var groups := {}
	var on := {}
	var idle := []
	var vills := 0
	var soldiers := 0
	var cold := 0
	var kinds := {}          # unit type -> [carries things (a villager)?, a soldier?]
	var ents: Dictionary = sim.ents
	# only my own things: the game's list of them (remade every second after a step, and added to as
	# new ones appear), not every unit on the map; the whole map only before that list is made
	var ids: Array = sim.active
	var own_list: bool = game._mine_at >= 0 and game._mine_at <= sim.tick and sim.tick - game._mine_at < 10
	if own_list:
		ids = game._mine
	for id in ids:
		var e = ents.get(id)
		if e == null or e["owner"] != mine or e["k"] != "u":
			continue
		var ty: String = e["type"]
		groups[ty] = groups.get(ty, 0) + 1
		var kind = kinds.get(ty)
		if kind == null:
			kind = [int(sim.udef(e).get("carry", 0)) > 0, sim.is_military(e)]
			kinds[ty] = kind
		if kind[0]:
			vills += 1
			var st: String = e["st"]
			if st == "idle":
				idle.append(id)
			elif st == "gather" or st == "return":
				var t := sim.ent(e["tgt"])
				var rt: String = sim._rtype(t) if not t.is_empty() else str(e["carry_t"])
				on[rt] = on.get(rt, 0) + 1
		if kind[1]:
			soldiers += 1
		if e.get("cold", false):
			cold += 1
	if own_list:
		idle.sort()        # (in the order the whole map would give them: idle villagers are visited in turn)
	_cs = {"groups": groups, "on": on, "idle": idle, "vills": vills, "soldiers": soldiers, "cold": cold}


func _update_res_tips(sim: Sim, p: Dictionary) -> void:
	if _cs.is_empty():
		_census(sim)
	var on: Dictionary = _cs.on
	var vills: int = _cs.vills
	for r in res_panels:
		if r == "food":
			continue
		if r == "research":
			var scholars := 0
			for id in sim.buildings_of(game.my_slot):
				if sim.bdef(sim.ents[id]).has("research_per_worker"):
					scholars += sim.ents[id].get("garrison", []).size()
			var rpm := sim.research_per_min(game.my_slot)
			res_panels[r].tooltip_text = "RESEARCH:  %d\n\n%s\n\nWriting %s a minute (%d scholar%s in your Palace)%s" % [
				int(p.res.get(r, 0)), _res_text(r), _num(rpm), scholars, "" if scholars == 1 else "s",
				"" if rpm > 0 else "\nNothing is writing research yet: build a Village Center."]
			if research_rate:
				research_rate.text = "+%s/m" % _num(rpm)
			continue
		res_panels[r].tooltip_text = "%s:  %d\n\n%s\n\nVillagers gathering it:  %d" % [
			_res_name(r).to_upper(), int(p.res.get(r, 0)), _res_text(r), on.get(r, 0)]
		if r == "wood" and sim.season_def().get("cold", false):
			res_panels[r].tooltip_text += "\nFirewood for your homes: %s a minute%s" % [_num(sim.firewood_per_min(game.my_slot)),
				"  - OUT! Your homes are cold." if p.get("no_firewood", false) else ""]
	_food_gatherers = on.get("food", 0)
	var soldiers: int = _cs.soldiers
	var inside := 0
	for id in sim.buildings_of(game.my_slot):
		for u in sim.ents[id].get("garrison", []):
			inside += 1
			if sim.is_military(u):
				soldiers += 1
			elif sim.udef(u).get("carry", 0) > 0:
				vills += 1
	var room: int = p.pop_cap - p.pop
	var tip := "PEOPLE:  %d / %d\n\nHow many people you have, out of how many your houses\nand Village Centers can shelter.\n\nVillagers:  %d   (%d not gathering)\nSoldiers:  %d\n%s" % [
		p.pop, p.pop_cap, vills, vills - on.values().reduce(func(a, b): return a + b, 0), soldiers,
		("Inside towers and the Palace:  %d\n" % inside) if inside > 0 else ""]
	tip += "\nNo room for more: build a House." if room <= 0 else "\nRoom for %d more." % room
	pop_panel.tooltip_text = tip


var _food_gatherers := 0


func _update_food(sim: Sim, p: Dictionary) -> void:
	var r := food_rates(sim, p)
	var net: float = r.net
	if not r.measured:
		food_rate.text = "-%d/m" % int(round(r.eaten))
		food_rate.add_theme_color_override("font_color", UITheme.MUTED)
	else:
		food_rate.text = ("+%d/m" if net >= 0 else "%d/m") % int(round(net))
		food_rate.add_theme_color_override("font_color", Color8(150, 220, 120) if net >= 0 else Color8(240, 110, 80))
	# who eats what
	if _cs.is_empty():
		_census(sim)
	var groups: Dictionary = (_cs.groups as Dictionary).duplicate()   # unit type -> count
	# (those inside towers and the Palace eat too)
	for id in sim.buildings_of(game.my_slot):
		for u in sim.ents[id].get("garrison", []):
			groups[u.type] = groups.get(u.type, 0) + 1
	var lines := ["%s:  %d" % [_res_name("food").to_upper(), int(p.res.get("food", 0))], "", _res_text("food"), "",
		"Villagers gathering it:  %d" % _food_gatherers]
	lines.append(("Gathered:  %d / min" % int(round(r.income))) if r.measured else "Gathered:  measuring...")
	lines.append("Eaten:  %d / min" % int(round(r.eaten)))
	var keys := groups.keys()
	keys.sort_custom(func(a, b): return groups[a] > groups[b])
	for t in keys:
		var each := sim.pstat(game.my_slot, "unit:" + t, "upkeep", 0)
		if each > 0:
			var nm: String = Mods.data.units.get(t, {}).get("name", t)
			lines.append("    %d %s x %s = %s" % [groups[t], nm, _num(each), _num(each * groups[t])])
	if r.measured:
		lines.append("Net (gathered - eaten):  %s / min" % (("+%d" if net >= 0 else "%d") % int(round(net))))
		if r.spent > 0:
			lines.append("Spent on training and building:  %d / min" % int(round(r.spent)))
		if net < 0 and p.res.get("food", 0) > 0:
			lines.append("")
			lines.append("Food runs out in about %d min." % maxi(1, int(p.res.food / -net)))
	if p.get("starving", false):
		lines.append("")
		lines.append("STARVING: units work, walk and fight slower, lose health and die until there's food.")
	if int(p.get("despair_until", 0)) > game.sim.tick:
		lines.append("Your people are shaken by the famine: villagers work 15%% slower (%d s)." % ((int(p.despair_until) - game.sim.tick) / Sim.TPS))
	food_panel.tooltip_text = "\n".join(lines)


func _num(x: float) -> String:
	return str(int(x)) if absf(x - round(x)) < 0.05 else "%.1f" % x


## A dark recessed plate on the top bar; returns the row to put icon + text in.
## A small see-through chip on the top bar.
func _update_season(sim: Sim) -> void:
	if sim.season_ticks <= 0:
		return
	var sn := sim.season()
	var sd: Dictionary = sim.season_def()
	if sn != _season_shown:
		_season_shown = sn
		season_icon.texture = Mods.tex(sd.get("icon", ""))
		var cols := {"spring": Color8(170, 230, 140), "summer": Color8(255, 220, 110), "autumn": Color8(240, 160, 80), "winter": Color8(190, 220, 255)}
		season_label.add_theme_color_override("font_color", cols.get(sn, Color.WHITE))
	var left := sim.season_left() / Sim.TPS
	season_label.text = "%s %d:%02d" % [sd.get("name", sn), left / 60, left % 60]
	# a disaster going on: it takes over the season box
	var dis: bool = sim.disaster.get("active", false)
	if dis:
		var dd := sim.disaster_def()
		var dl := maxi(0, (int(sim.disaster.end) - sim.tick) / Sim.TPS)
		season_label.text = "%s! %d:%02d" % [dd.get("name", ""), dl / 60, dl % 60]
		season_icon.texture = Mods.tex(str(dd.get("icon", "")).replace(".png", "_small.png"))
		season_label.add_theme_color_override("font_color", Color8(255, 130, 80))
		_season_shown = ""          # put the season back when it's over
		season_panel.tooltip_text = "%s\n\n%s" % [str(dd.get("name", "")).to_upper(), dd.get("text", "")]
		return
	var order_s: Array = Mods.data.game.seasons.order
	var nxt: String = order_s[(order_s.find(sn) + 1) % order_s.size()]
	var cold_n: int = _cs.get("cold", 0)
	season_panel.tooltip_text = "%s\n\n%s\n\n%s in %d:%02d%s" % [str(sd.get("name", sn)).to_upper(), sd.get("text", ""),
		Mods.data.game.seasons.list[nxt].get("name", nxt), left / 60, left % 60,
		("\n\nCold villagers right now: %d" % cold_n) if sd.get("cold", false) else ""]


# ---------------------------------------------------------------- natural disasters
var disaster_box: PanelContainer
var _dis_pic: TextureRect
var _dis_title: Label
var _dis_text: Label
var _dis_season: Label
var _dis_shown := 0          # the number of the last disaster we popped up
var _dis_left := 0.0


func _build_disaster_box(root: Control) -> void:
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_CENTER_TOP)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	disaster_box = PanelContainer.new()
	disaster_box.add_theme_stylebox_override("panel", _box())
	disaster_box.visible = false
	disaster_box.custom_minimum_size = Vector2(560, 0)
	disaster_box.position = Vector2(-280, 78)
	holder.add_child(disaster_box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	disaster_box.add_child(v)
	_dis_season = Label.new()
	_dis_season.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dis_season.add_theme_color_override("font_color", Color8(255, 150, 100))
	_dis_season.add_theme_font_size_override("font_size", 14)
	v.add_child(_dis_season)
	_dis_title = UITheme.title("", 30)
	_dis_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_dis_title)
	v.add_child(UITheme.ornament())
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.slot_style())
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(frame)
	_dis_pic = TextureRect.new()
	_dis_pic.custom_minimum_size = Vector2(192, 132)
	_dis_pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_dis_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_dis_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.add_child(_dis_pic)
	_dis_text = Label.new()
	_dis_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dis_text.custom_minimum_size = Vector2(320, 0)
	_dis_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dis_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dis_text.add_theme_color_override("font_color", UITheme.TEXT)
	_dis_text.add_theme_font_size_override("font_size", 15)
	h.add_child(_dis_text)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 12)
	v.add_child(btns)
	var show_me := Button.new()
	show_me.text = "Show me"
	show_me.custom_minimum_size = Vector2(130, 0)
	show_me.focus_mode = Control.FOCUS_NONE
	show_me.pressed.connect(_disaster_show_me)
	btns.add_child(show_me)
	var okb := Button.new()
	okb.text = "OK"
	okb.custom_minimum_size = Vector2(130, 0)
	okb.focus_mode = Control.FOCUS_NONE
	okb.pressed.connect(func(): disaster_box.visible = false)
	btns.add_child(okb)


func _check_disaster(sim: Sim, delta: float) -> void:
	var d: Dictionary = sim.disaster
	var n := int(d.get("n", 0))
	if d.get("active", false) and n != _dis_shown:
		_dis_shown = n
		var dd := sim.disaster_def()
		_dis_title.text = str(dd.get("name", "")).to_upper()
		_dis_season.text = "NATURAL DISASTER  -  %s" % str(Mods.data.game.seasons.list.get(str(d.season), {}).get("name", "")).to_upper()
		_dis_text.text = str(dd.get("text", "")).replace("\n", " ")
		_dis_pic.texture = Mods.tex(str(dd.get("icon", "")))
		disaster_box.visible = true
		disaster_box.modulate.a = 0.0
		disaster_box.scale = Vector2(0.85, 0.85)
		disaster_box.pivot_offset = Vector2(280, 0)
		var tw: Tween = create_tween().set_parallel()
		tw.set_speed_scale(1.0 / maxf(Engine.time_scale, 0.01))     # same speed at any game speed
		tw.tween_property(disaster_box, "modulate:a", 1.0, 0.35)
		tw.tween_property(disaster_box, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_dis_left = 20.0
		Sfx.play("alert")
		_update_season(sim)
	if disaster_box.visible:
		_dis_left -= delta
		if _dis_left <= 0.0 and not disaster_box.get_global_rect().has_point(get_viewport().get_mouse_position()):
			disaster_box.visible = false     # goes away on its own after 20 s


## Move the camera to the disaster (the flood: the flooded ground nearest your Village Center).
func _disaster_show_me() -> void:
	var sim: Sim = game.sim
	var d: Dictionary = sim.disaster
	if d.is_empty():
		return
	var at := Vector2(float(d.get("x", 0)) / Sim.M, float(d.get("y", 0)) / Sim.M)
	if d.id == "flood" and not sim.flood_mask.is_empty():
		var home: Vector2 = game.world_to_tile(game.cam.position)
		var best := 1 << 30
		for i in range(0, sim.N * sim.N, 3):
			if sim.flood_mask[i] != 0:
				var dd: int = absi(i % sim.N - int(home.x)) + absi(i / sim.N - int(home.y))
				if dd < best:
					best = dd
					at = Vector2(i % sim.N, i / sim.N)
	elif d.id == "wildfire" and not d.burning.is_empty():
		var e = sim.ents.get(d.burning.keys()[d.burning.size() / 2])
		if e != null:
			at = Vector2(e.tx, e.ty)
	if d.id != "blizzard":
		game.cam.position = game.iso(at.x + 0.5, at.y + 0.5)
	disaster_box.visible = false



## Count the villagers with no job and light the box up when there are any.
func _update_idle(sim: Sim) -> void:
	_census(sim)
	_idle_ids = _cs.idle
	var n := _idle_ids.size()
	if idle_label.text == str(n) and idle_panel.tooltip_text != "":
		return
	idle_label.text = str(n)
	idle_label.add_theme_color_override("font_color", Color8(255, 170, 70) if n > 0 else Color8(150, 140, 125))
	idle_panel.modulate = Color(1, 1, 1, 1.0 if n > 0 else 0.6)
	var st: StyleBoxFlat = idle_panel.get_theme_stylebox("panel")
	st.border_color = Color8(255, 190, 70, 240) if n > 0 else Color8(214, 166, 70, 210)
	idle_panel.tooltip_text = "Villagers without a job: %d\nClick: select them all\nShift-click (or %s): jump to them one at a time" % [n, Settings.key_name("idle_villager")] if n > 0 \
		else "Villagers without a job: none - everyone's busy"


func _on_idle_click(ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT):
		return
	if _idle_ids.is_empty():
		return
	if ev.shift_pressed or game.shift_down:
		game.next_idle_villager()
	else:
		# every villager without a job, and the camera on the nearest bunch of them
		var ids := _idle_ids.filter(func(id): return game.sim.ents.has(id))
		if ids.is_empty():
			return
		game.selected = ids
		game.cam.position = game.unit_screen(game.sim.ents[ids[0]])
	Sfx.play("ui_select")
	idle_panel.accept_event()


func _plate(parent: Control) -> HBoxContainer:
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color8(34, 31, 29, 215)      # dark marble, gold edge
	st.border_color = Color8(214, 166, 70, 210)
	st.set_border_width_all(1)
	st.set_corner_radius_all(4)
	st.content_margin_left = 5
	st.content_margin_right = 7
	st.content_margin_top = 0
	st.content_margin_bottom = 0
	p.add_theme_stylebox_override("panel", st)
	parent.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)
	return row


## Top bar buttons: same see-through chip look, smaller text.
func _compact_button(b: Button) -> void:
	b.add_theme_font_size_override("font_size", 14)
	for state in ["normal", "hover", "pressed", "focus"]:
		var st := StyleBoxFlat.new()
		st.bg_color = Color8(34, 31, 29, 215) if state == "normal" else (Color8(62, 56, 50, 225) if state == "hover" else Color8(24, 22, 20, 235))
		st.border_color = Color8(214, 166, 70, 210) if state != "hover" else Color8(250, 214, 120)
		st.set_border_width_all(1)
		st.set_corner_radius_all(4)
		st.content_margin_left = 8
		st.content_margin_right = 8
		st.content_margin_top = 2
		st.content_margin_bottom = 2
		b.add_theme_stylebox_override(state, st)
	b.add_theme_color_override("font_color", UITheme.GOLD)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	# (once clicked, a button keeps the keyboard's attention, and the theme's text colour for that is
	# dark: on these dark buttons the label vanished until something else was clicked)
	b.add_theme_color_override("font_focus_color", UITheme.GOLD)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_color_override("font_outline_color", Color8(30, 20, 14))
	b.add_theme_constant_override("outline_size", 4)


func _hud_label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", UITheme.TEXT_LIGHT)
	l.add_theme_color_override("font_outline_color", Color8(30, 20, 14))
	l.add_theme_constant_override("outline_size", 5)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	return l


## Is the mouse on one of the selection panel's buttons?
func _over_buttons() -> bool:
	var h := get_viewport().gui_get_hovered_control()
	# (the training queue's cancel buttons and the "pick a job" buttons live under the description)
	return h != null and is_instance_valid(h) and (buttons.is_ancestor_of(h) or queue_box.is_ancestor_of(h)) \
		and not h.is_queued_for_deletion()


func _cost_text(cost: Dictionary) -> String:
	var parts := []
	for r in cost:
		parts.append("%d %s" % [int(cost[r]), ("research point" if int(cost[r]) == 1 else "research points") if r == "research" else r])
	return ", ".join(parts)


func _refresh_selection() -> void:
	var sim: Sim = game.sim
	var sel: Array = game.selected
	var p: Dictionary = sim.players[game.my_slot]
	# while the mouse rests on one of the buttons, leave the panel as it is: rebuilding it would
	# close (or never open) that button's description. It catches up when the mouse moves off.
	if str(sel) == _page_sel and _over_buttons():
		return
	if str(sel) != _page_sel:
		_page_sel = str(sel)
		build_page = ""
	var sig: String = build_page + str(sel) + "|" + str(p.res) + "|" + str(p.techs.keys()) + "|" + str(p.pop) + p.civ + str(p.tech_points)
	for id in (sel if sel.size() <= 25 else sel.slice(0, 1)):
		var e: Dictionary = sim.ents.get(id, {})
		if e.has("queue"):
			sig += str(e.queue.size()) + str(e.done) + str(e.qprog) + str(e.get("rally", "")) + str(e.get("auto", "")) + str(e.get("auto_wait", "")) + str(e.get("cprog", "")) + str(e.get("cwait", ""))
		sig += str(e.get("hp", 0)) + str(e.get("amount", 0)) + "g" + str(e.get("garrison", []).size()) + ("L" if e.get("locked", false) else "") + str(e.get("stance", ""))
		if e.get("k", "") == "u":
			sig += villager_job(sim, e) + ("!" if not e.get("prev", {}).is_empty() else "")
	var fighting_all := 0
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e.k == "u" and e.owner == game.my_slot and not e.get("prev", {}).is_empty():
			fighting_all += 1
	sig += "f%d" % fighting_all
	if sig == _sig:
		return
	# the same selection and page, only numbers moved (resources, health, training progress): rebuilt
	# at most 4 times a second, not on every change (several a second while villagers are working)
	var shape: String = build_page + str(sel) + str(p.techs.keys()) + p.civ
	var now := Time.get_ticks_msec()
	if shape == _sig_shape and now - _sig_at < 250:
		return
	_sig_shape = shape
	_sig_at = now
	_sig = sig
	for c in buttons.get_children():
		c.queue_free()
	for c in queue_box.get_children():
		c.queue_free()
	info_icon.texture = null
	info_portrait.tooltip_text = ""
	info_name.text = ""
	info_detail.text = ""
	if sel.is_empty():
		info_detail.text = "Select villagers with a left-drag."
		if not sim.has_capital(game.my_slot) and Settings.get_v("show_hints"):
			info_detail.text = "Select your Leader (robe and staff) and found a Village Center. Your first one is free!"
		return
	var first: Dictionary = sim.ents.get(sel[0], {})
	if first.is_empty():
		return
	var mine: bool = first.owner == game.my_slot
	if first.k == "u":
		var d: Dictionary = sim.udef(first)
		info_icon.texture = Mods.team_tex(d.get("icon", ""), Mods.team_color(first.owner if first.owner >= 0 else 0))
		info_portrait.tooltip_text = "%s\n%s" % [d.get("name", first.type), d.get("description", "")]
		if sel.size() > 1:
			info_name.text = "%d units" % sel.size()
		else:
			info_name.text = d.get("name", first.type)
			if first.get("slave", false):
				info_name.text = "Slave"
		info_detail.text = "HP %d/%d   Atk %d   Armour %d" % [first.hp, sim.max_hp(first), 0 if first.get("slave", false) else int(sim.stat(first, "attack")), int(sim.stat(first, "armor"))]
		if first.get("slave", false) and sel.size() == 1:
			info_detail.text += "\nNo house room, no food: walks 20% slower. Can't fight. Freezes in a blizzard."
		var up := 0.0
		for id in sel:
			var u: Dictionary = sim.ents.get(id, {})
			if not u.is_empty() and u.k == "u" and not u.get("slave", false):
				up += sim.stat(u, "upkeep", 0)
		if up > 0:
			info_detail.text += "\nEats %s food / min%s" % [_num(up), " (together)" if sel.size() > 1 else ""]
		if first.st == "cannibal":
			info_detail.text += "\nMad with hunger: hunting another villager! Give them an order to stop them."
		elif first.st == "feast":
			info_detail.text += "\nEating..."
		if first.get("cold", false):
			info_detail.text += "\nCold! Working and walking slower - bring them near a house or Village Center"
		if sim.regen_active(first):
			info_detail.text += "\nFed: recovering health"
		elif first.hp < sim.max_hp(first) and sim.players[first.owner].get("starving", false):
			info_detail.text += "\nStarving: can't recover health until there's food"
		if first.carry_n > 0 and sel.size() == 1:
			var w: Dictionary = Mods.data.game.get("carry_weights", {})
			var load: float = first.carry_n * float(w.get(first.carry_t, 1)) + int(first.get("hides", 0)) * float(w.get("hide", 0))
			var most: float = game.sim.stat(first, "carry", 20)
			info_detail.text += "\nCarrying %d %s%s  (%s/%s weight%s)" % [first.carry_n, first.carry_t,
				(" + %d hides" % first.hides) if int(first.get("hides", 0)) > 0 else "",
				str(snapped(load, 0.5)).trim_suffix(".0"), str(int(most)), ", full" if load + float(w.get(first.carry_t, 1)) > most else ""]
		if not mine:
			info_detail.text += "\n(" + sim.players[first.owner].name + ")"
			return
		# a mixed group: one button per kind of unit, with how many. Click = keep only those,
		# Shift-click = drop those from the selection.
		var by_type := {}
		for id in sel:
			var u: Dictionary = sim.ents.get(id, {})
			if not u.is_empty() and u.k == "u" and u.owner == game.my_slot:
				if not by_type.has(u.type):
					by_type[u.type] = []
				by_type[u.type].append(id)
		# (a group of builders only, like villagers with the Leader, keeps its build menu)
		var all_builders := true
		for ut in by_type:
			if not Mods.data.units[ut].get("can_build", false):
				all_builders = false
		if by_type.size() > 1 and not all_builders:
			var kinds := []
			for ut in Mods.data.units:
				if by_type.has(ut):
					kinds.append(ut)
			info_name.text = "%d units" % sel.size()
			info_detail.text = ", ".join(kinds.map(func(ut): return "%d %s" % [by_type[ut].size(), _plural(Mods.data.units[ut].get("name", ut), by_type[ut].size())]))
			if up > 0:
				info_detail.text += "\nEats %s food / min (together)" % _num(up)
			for ut in kinds:
				var ids: Array = by_type[ut]
				var ud: Dictionary = Mods.data.units[ut]
				var nm := _plural(ud.get("name", ut), ids.size())
				var b := _add_button(ud.get("icon", ""), "%d %s\nClick: select only these\nShift-click: leave these out" % [ids.size(), nm], true,
					func(): _pick_type(ids))
				_count_badge(b, ids.size())
			_arms_buttons(sim, sel, false)
			_stance_buttons(sim, sel)
			_job_row(sim, sel)
			return
		# villagers: what they're all doing, one small button per job (click = just those)
		_job_row(sim, sel)
		_stance_buttons(sim, sel)
		if build_page == "":
			_arms_buttons(sim, sel, false)
		# walls, gates and towers live on their own page behind a "Defenses" button
		if build_page != "":
			var back := _add_button("", "Back to buildings", true, func(): _set_page(""))
			back.text = "<"
			back.add_theme_font_size_override("font_size", 22)
		var has_group := false
		for bt in Mods.data.buildings:
			var bd: Dictionary = Mods.data.buildings[bt]
			if bd.get("hidden", false):
				continue
			var someone := false
			for id in sel:
				var e: Dictionary = sim.ents.get(id, {})
				if not e.is_empty() and e.k == "u" and sim.can_unit_build(e, bt):
					someone = true
			if str(bd.get("group", "")) != build_page:
				if someone and build_page == "" and bd.get("group", "") == "defense":
					has_group = true
				continue
			if someone:
				var cost: Dictionary = sim.build_cost(game.my_slot, bt)
				var ok: bool = sim.has_reqs(game.my_slot, bd.get("requires", []))
				var afford: bool = sim.can_afford(game.my_slot, cost)
				var tip := "%s\nCost: %s\n%s" % [bd.get("name", bt), _cost_text(cost) if cost.size() > 0 else "FREE (your first one)", bd.get("description", "")]
				if not ok:
					tip += "\nRequires: " + ", ".join(bd.get("requires", []).map(func(r): return Mods.data.techs.get(r, {}).get("name", r)))
				if bd.has("limit") and sim.count_of(game.my_slot, bt) >= int(bd.limit):
					ok = false
					tip += "\nYou already have %s." % ("one" if int(bd.limit) == 1 else "%d" % int(bd.limit))
				if bd.get("line", false):
					tip += "\nClick the start, then the end: the wall fills in between. Shift-click to keep going (corners). Right-click to start over."
				if bd.get("on_wall", false):
					tip += "\nCan be built onto one of your walls."
				if bd.has("upgrade") and Mods.data.buildings.has(bd.upgrade.get("to", "")):
					tip += "\nUpgrade to %s later for %s each." % [Mods.data.buildings[bd.upgrade.to].get("name", ""), _cost_text(bd.upgrade.get("cost", {}))]
				_add_button(bd.get("icon", ""), tip, ok and afford, func(): game.start_placing(bt))
		if has_group and build_page == "":
			_add_button(Mods.data.buildings.get("brick_wall", {}).get("icon", ""), "Defenses\nWalls, gates and watchtowers, in wood or brick.", true, func(): _set_page("defense"))
	elif first.k == "b":
		var d: Dictionary = sim.bdef(first)
		info_icon.texture = Mods.team_tex(d.get("icon", ""), Mods.team_color(first.owner if first.owner >= 0 else 0))
		info_portrait.tooltip_text = "%s\n%s" % [d.get("name", first.type), d.get("description", "")]
		info_name.text = d.get("name", first.type)
		# an abandoned building: what it gives, and who holds it
		if d.has("ruin"):
			var cl := int(first.get("claim", -1))
			info_detail.text = "Abandoned.  Bonus: %s\n%s" % [d.ruin.get("bonus", ""),
				("Held by %s (their Outpost is beside it)." % sim.players[cl].name) if cl >= 0 else
				"Unclaimed: build an Outpost right beside it to get the bonus."]
			if cl == game.my_slot:
				info_detail.text = "Abandoned.  Bonus: %s\nYours, while your Outpost beside it stands." % d.ruin.get("bonus", "")
			return
		info_detail.text = "HP %d/%d" % [first.hp, sim.max_hp(first)]
		# a workshop (the kiln): who's working it and what it's doing (JOB-1)
		if d.has("crafts") and first.done and first.owner == game.my_slot:
			var what: String = str(d.crafts.keys()[0])
			var cdef: Dictionary = d.crafts[what]
			var ws: Array = sim.claims.get(first.id, [])
			var working := ws.any(func(id): return sim.ents.has(id) and sim.ents[id].st == "craft" and sim.dist_to(sim.ents[id], first) <= Sim.REACH)
			if ws.is_empty():
				info_detail.text += "\nNo worker: right-click it with a villager to make %s" % _res_name(what).to_lower()
			elif first.get("cbatch", false):
				info_detail.text += "\nMaking %d %s: %d%%" % [int(cdef.get("amount", 10)), _res_name(what).to_lower(),
					int(100.0 * int(first.get("cprog", 0)) / maxf(float(cdef.get("time", 6)) * Sim.TPS, 1.0))]
			elif working and first.get("cwait", false):
				info_detail.text += "\nWaiting for %s" % _cost_text(cdef.get("cost", {}))
			else:
				info_detail.text += "\nWorker on the way"
			info_detail.text += "\n%s -> %d %s every %d s while worked" % [_cost_text(cdef.get("cost", {})), int(cdef.get("amount", 10)), _res_name(what).to_lower(), int(cdef.get("time", 6))]
		if d.has("research_per_min") and mine and first.done:
			info_detail.text += "\nWrites %s research a minute (all yours: %s)" % [_num(sim.research_rate(first)), _num(sim.research_per_min(game.my_slot))]
			if d.has("research_per_worker"):
				info_detail.text += "\nEach villager inside: +%s a minute" % _num(float(d.research_per_worker))
		var held := sim.ent(int(first.get("ruin", 0)))
		if not held.is_empty() and first.done:
			info_detail.text += "\nHolds the %s: %s" % [sim.bdef(held).get("name", ""), sim.bdef(held).ruin.get("bonus", "")]
		if sel.size() > 1 and d.get("wall", false):
			_wall_panel(sim, sel, mine)
			return
		if not first.done:
			var total := sim.stat(first, "build_time", 20) * Sim.TPS * 1000
			info_detail.text += "\nUnder construction: %d%%" % int(100.0 * first.prog / total)
		if d.has("resource") and first.done:
			if d.resource.get("infinite", false):
				var fr := sim.stat(first, "farm_rate", 1.0)
				info_detail.text += "\nNever runs out"
				if first.has("soil"):
					var sm := sim.soil_mul(int(first.soil))
					info_detail.text += "\nSoil %d%%: farm output %d%%" % [int(first.soil), int(round(sm * fr * 100))]
			else:
				info_detail.text += "\nFood left: %d" % first.amount
		if not mine:
			info_detail.text += "\n(" + sim.players[first.owner].name + ")"
			return
		if not first.done:
			_demolish_button(sim, [first])
			return
		for u0 in d.get("trains", []):
			if not Mods.data.units.has(u0) or not sim.rule_allows(Mods.data.units[u0]):
				continue
			var u: String = sim.unit_for(game.my_slot, u0)    # the Elite version once upgraded
			var ud: Dictionary = Mods.data.units[u]
			var ok: bool = sim.has_reqs(game.my_slot, ud.get("requires", []))
			var ucost: Dictionary = sim.unit_cost(game.my_slot, u)
			var afford: bool = sim.can_afford(game.my_slot, ucost)
			var tip := "Train %s\nCost: %s\nEats %s food / min\n%s" % [ud.get("name", u), _cost_text(ucost),
				_num(sim.pstat(game.my_slot, "unit:" + u, "upkeep", 0)), ud.get("description", "")]
			if not ok:
				tip += "\nRequires: " + ", ".join(ud.get("requires", []).map(func(r): return Mods.data.techs.get(r, {}).get("name", r)))
			var bid: int = first.id
			var on_auto: bool = str(first.get("auto", "")) == u0
			tip += "\nRight-click: %s" % ("stop auto-training" if on_auto else "keep training these (auto)")
			var tb := _add_button(ud.get("icon", ""), tip, ok and afford, func(): game.send({"t": "train", "b": bid, "u": u}))
			var base_u: String = u0
			tb.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
					_set_auto(sim, base_u if not on_auto else ""))
			if on_auto:
				_badge(tb, "AUTO")
		# auto-train (AUTO-1/2): one button to switch it on or off
		if not d.get("trains", []).is_empty():
			var cur := str(first.get("auto", ""))
			var first_u := str(d.trains[0])
			var unm := str(Mods.data.units.get(cur if cur != "" else first_u, {}).get("name", cur if cur != "" else first_u))
			var why := {"housing": "paused: your houses are full", "locked": "paused: not unlocked yet", "max": "paused: you have as many as you can"}
			var wait := str(first.get("auto_wait", ""))
			var state := "on: %s" % unm if cur != "" else "off"
			if cur != "" and wait != "":
				state += " (%s)" % (why[wait] if why.has(wait) else "paused: needs more %s" % _res_name(wait).to_lower())
			var ab := _add_button("res://mods/core/sprites/icons/cmd_auto.png", "Auto-train: %s\nKeeps training %s here, one after another. Waits by itself while the houses are full or something runs short, and carries on when it can.\nRight-click a unit's button to auto-train that one instead." % [state, _plural(unm, 2) if cur != "" else _plural(unm, 2) + " (or right-click another unit)"],
				true, func(): _set_auto(sim, "" if cur != "" else first_u))
			ab.name = "AutoTrain"
			ab.set_meta("auto_train", true)
			if cur != "":
				_badge(ab, "ON")
				info_detail.text += "\nAuto-training %s%s" % [_plural(unm, 2), "" if wait == "" else " - " + (why[wait] if why.has(wait) else "needs more %s" % _res_name(wait).to_lower())]
		# spawn point: where new units from this building (and others like it that are selected) go
		if not d.get("trains", []).is_empty():
			var trainers: Array = sel.filter(func(id): return sim.ents.has(id) and sim.ents[id].owner == game.my_slot \
				and sim.ents[id].done and sim.bdef(sim.ents[id]).has("trains"))
			var has_flag: bool = first.get("rally", Vector2i(-1, -1)).x >= 0
			var sb := _add_button("res://mods/core/sprites/icons/spawn_point.png", "Spawn point%s\nClick, then click on the map to plant a flag:\nnew units from %s walk there.\nClick the building itself to remove the flag.\nShift-click: keep placing.  Right-click / Esc: cancel." % [
				" (set: dotted line to the flag)" if has_flag else "", "these buildings" if trainers.size() > 1 else "this building"],
				true, func(): game.start_rally(trainers))
			sb.name = "SpawnPoint"
		if d.get("is_capital", false):
			_arms_buttons(sim, [], true)
		# (founding a civilization is done in the Upgrades window)
		for t in d.get("researches", []):
			if not Mods.data.techs.has(t) or p.techs.has(t) or sim._tech_queued(game.my_slot, t):
				continue
			if not sim.tech_allowed(game.my_slot, t):
				continue
			var td: Dictionary = Mods.data.techs[t]
			var ok: bool = sim.has_reqs(game.my_slot, td.get("requires", []))
			var afford: bool = sim.can_afford(game.my_slot, td.get("cost", {}))
			var tip := "Research %s  (takes effect at once)\nCost: %s\n%s" % [td.get("name", t), _cost_text(td.get("cost", {})), td.get("description", "")]
			if not ok:
				tip += "\nRequires: " + ", ".join(td.get("requires", []).map(func(r): return Mods.data.techs.get(r, {}).get("name", r)))
			var bid: int = first.id
			_add_button(td.get("icon", ""), tip, ok and afford, func(): game.send({"t": "research", "b": bid, "tech": t}))
		# wooden defenses: upgrade to brick
		if d.has("upgrade") and first.queue.is_empty():
			_upgrade_button(sim, [first])
		# gates (and gated bridges): open or close them
		if d.get("gate", false):
			_gate_button(sim, [first])
			info_detail.text += "\nGates %s" % ("closed: nobody crosses" if first.get("locked", false) else "open: your side and allies cross, enemies can't")
		# towers: who's inside (click one to let them out), and everyone out
		var cap := int(d.get("garrison", 0))
		if cap > 0:
			var inside: Array = first.get("garrison", [])
			var who := str(d.get("garrison_label", "Archers"))
			if sim.stat(first, "attack") > 0:
				info_detail.text += "\nAtk %d   Range %d" % [int(sim.stat(first, "attack")), int(sim.stat(first, "range"))]
			var hint := "  (right-click it with %s selected)" % ("villagers" if d.get("garrison_tag", "") == "villager" else "archers or slingers")
			info_detail.text += "\n%s inside: %d/%d%s" % [who, inside.size(), cap, "" if inside.size() else hint]
			var bid: int = first.id
			for u in inside:
				var uid: int = u.id
				var ud: Dictionary = sim.udef(u)
				_add_button(ud.get("icon", ""), "%s inside, %s\nClick to let them out" % [ud.get("name", u.type),
					"writing research" if d.has("research_per_worker") else "shooting from the tower"], true,
					func(): game.send({"t": "ungarrison", "b": bid, "u": uid}))
			if inside.size() > 1:
				var out_b := _add_button("", "Let everyone out", true, func(): game.send({"t": "ungarrison", "b": bid}))
				out_b.text = "Out"
				out_b.add_theme_font_size_override("font_size", 15)
		# workshops: make goods (bricks at the kiln)
		var prods: Dictionary = d.get("produces", {})
		for what in prods:
			var pd: Dictionary = prods[what]
			var bid: int = first.id
			var rname: String = _res_name(what)
			var tip := "Fire %d %s\nCost: %s\nTakes %d s" % [int(pd.get("amount", 10)), rname.to_lower(), _cost_text(pd.get("cost", {})), int(pd.get("time", 6))]
			_add_button(Mods.data.game.get("resource_icons", {}).get(what, ""), tip, sim.can_afford(game.my_slot, pd.get("cost", {})),
				func(): game.send({"t": "produce", "b": bid, "what": what}))
		if d.get("market", false):
			_add_button(d.get("icon", ""), "Open the Market\nTrade materials and send them to other players.", true, func(): market.open())
		_demolish_button(sim, [first])
		for i in first.queue.size():
			var q: Dictionary = first.queue[i]
			var icon_path: String = Mods.data.game.get("resource_icons", {}).get(q.id, "") if q.k == "p" \
				else (Mods.data.units if q.k == "u" else (Mods.data.buildings if q.k == "g" else Mods.data.techs)).get(q.id, {}).get("icon", "")
			var bid: int = first.id
			var qi: int = i
			var b := _add_button(icon_path, "Click to cancel", true, func(): game.send({"t": "cancel", "b": bid, "i": qi}), queue_box)
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			if i == 0:
				var need := 1.0
				if q.k == "u":
					need = sim.pstat(game.my_slot, "unit:" + q.id, "train_time", 10) * Sim.TPS
				elif q.k == "p":
					need = float(d.get("produces", {}).get(q.id, {}).get("time", 6)) * Sim.TPS
				elif q.k == "g":
					need = float(d.get("upgrade", {}).get("time", 10)) * Sim.TPS
				else:
					need = float(Mods.data.techs[q.id].get("time", 20)) * Sim.TPS
				b.text = "%d%%" % int(100.0 * first.qprog / maxf(need, 1))
	else:
		var rd: Dictionary = Mods.data.resources.get(first.type, {})
		info_name.text = rd.get("name", first.type)
		info_detail.text = "%d %s left" % [first.amount, first.rtype]
		var sp: Array = rd.get("sprites", [])
		if sp.size() > 0:
			info_icon.texture = Mods.tex(sp[0])
		info_portrait.tooltip_text = "%s\n%s" % [rd.get("name", first.type), rd.get("desc", "")]


const JOBS := ["food", "wood", "clay", "metal", "build", "idle"]
const JOB_NAMES := {"food": "gathering food", "wood": "cutting wood", "clay": "digging clay", "metal": "mining metal",
	"build": "building", "idle": "idle or walking"}


## What a villager is busy with: a resource, "build", "idle" ("" for units that don't gather).
func villager_job(sim: Sim, e: Dictionary) -> String:
	if int(sim.udef(e).get("carry", 0)) <= 0:
		return ""
	if e.st == "gather" or e.st == "return":
		if e.carry_n > 0 and e.carry_t != "":
			return e.carry_t
		var t := sim.ent(e.tgt)
		if not t.is_empty() and (t.k == "r" or sim.bdef(t).has("resource")):
			return sim._rtype(t)
		return e.carry_t if e.carry_t != "" else "idle"
	if e.st == "build":
		return "build"
	if e.st == "craft":
		var k := sim.ent(e.tgt)
		return str(sim.bdef(k).get("crafts", {}).keys()[0]) if not k.is_empty() and sim.bdef(k).has("crafts") else "build"
	return "idle"


func _job_row(sim: Sim, sel: Array) -> void:
	var by_job := {}
	var n := 0
	for id in sel:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty() or e.k != "u" or e.owner != game.my_slot:
			continue
		var j := villager_job(sim, e)
		if j == "":
			continue
		n += 1
		if not by_job.has(j):
			by_job[j] = []
		by_job[j].append(id)
	if n < 2:
		return
	var parts := []
	for j in JOBS:
		if not by_job.has(j):
			continue
		var ids: Array = by_job[j]
		parts.append("%s %d" % [_job_label(j), ids.size()])
		var icon: String = Mods.data.game.get("resource_icons", {}).get(j, "")
		if j == "build":
			icon = Mods.data.buildings.get("house", {}).get("icon", "")
		elif j == "idle":
			icon = Mods.data.units.get("villager", {}).get("icon", "")
		var b := _add_button(icon, "%d %s %s\nClick: select only these\nShift-click: leave these out" % [ids.size(),
			"villager" if ids.size() == 1 else "villagers", JOB_NAMES.get(j, j)], true, func(): _pick_type(ids), queue_box)
		b.custom_minimum_size = Vector2(40, 40)
		_count_badge(b, ids.size(), 13)
		if j == "idle":
			b.modulate = Color(1.0, 0.85, 0.75)
	info_detail.text += "\nVillagers: " + ", ".join(parts)


func _job_label(j: String) -> String:
	return {"food": "Food", "wood": "Wood", "clay": "Clay", "metal": "Metal", "build": "Building", "idle": "Idle"}.get(j, j)


## "To arms" and "back to work" buttons: for the selected villagers, or (from the Village Center) for all.
func _arms_buttons(sim: Sim, sel: Array, everyone: bool) -> void:
	var vils := []
	var fighting := 0
	if everyone:
		for id in sim.active:
			var e: Dictionary = sim.ents[id]
			if e.k == "u" and e.owner == game.my_slot and "civilian" in sim.udef(e).get("tags", []):
				vils.append(id)
				if not e.get("prev", {}).is_empty():
					fighting += 1
	else:
		for id in sel:
			var e: Dictionary = sim.ents.get(id, {})
			if not e.is_empty() and e.k == "u" and e.owner == game.my_slot and "civilian" in sim.udef(e).get("tags", []):
				vils.append(id)
				if not e.get("prev", {}).is_empty():
					fighting += 1
	if vils.is_empty():
		return
	var key := Settings.key_name("call_to_arms")
	var tip := ("Ring the bell: every villager near an enemy drops their work and fights" if everyone else
		"To arms! %s fight the nearest enemies" % ("this villager will" if vils.size() == 1 else "these %d villagers" % vils.size())) + \
		"\nWhen it's clear they go back to the job they were doing.\nHotkey: %s (with nobody selected: every villager)" % key
	var b := _add_button(Mods.data.units.get("spearman", {}).get("icon", ""), tip, true,
		func(): game.send({"t": "to_arms", "all": true} if everyone else {"t": "to_arms", "ids": vils}))
	b.modulate = Color(1.15, 0.9, 0.85)
	if fighting > 0:
		var w := _add_button(Mods.data.units.get("villager", {}).get("icon", ""),
			"Back to work: %d villager%s stop fighting and go back to their jobs" % [fighting, "" if fighting == 1 else "s"], true,
			func(): game.send({"t": "back_to_work", "all": true} if everyone else {"t": "back_to_work", "ids": vils}))
		_count_badge(w, fighting)


## Narrow the selection to one kind of unit (or, with Shift held, take that kind out).
func _pick_type(ids: Array) -> void:
	if Input.is_key_pressed(KEY_SHIFT) or game.shift_down:
		game.selected = game.selected.filter(func(id): return not id in ids)
	else:
		game.selected = ids.duplicate()
	Sfx.play("ui_select")


func _plural(name: String, n: int) -> String:
	if n == 1:
		return name
	if name.ends_with("man"):
		return name.substr(0, name.length() - 3) + "men"
	return name + "s"


## A small number in the corner of a button.
func _count_badge(b: Button, n: int, size := 15) -> void:
	var l := Label.new()
	l.text = str(n)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color8(255, 240, 200))
	l.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	l.add_theme_constant_override("outline_size", 5)
	l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	l.offset_left = -30
	l.offset_top = -22
	l.offset_right = -4
	l.offset_bottom = -1
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)


var build_page := ""      # "" = normal buildings, "defense" = walls, gates and towers
var _page_sel := ""


func _set_page(pg: String) -> void:
	build_page = pg
	_sig = ""


## Several wall pieces selected (double-click a wall): totals and one button to upgrade them all.
func _wall_panel(sim: Sim, sel: Array, mine: bool) -> void:
	var counts := {}
	var hp := 0
	var mhp := 0
	var parts := []
	for id in sel:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty() or e.k != "b":
			continue
		parts.append(e)
		# a two-piece gate is one gate (count it on the half with the lower id)
		if not (e.has("pair") and int(e.pair) < int(e.id) and sel.has(int(e.pair))):
			counts[e.type] = counts.get(e.type, 0) + 1
		hp += int(e.hp)
		mhp += sim.max_hp(e)
	var all_bridge := parts.all(func(e): return sim.bdef(e).get("bridge", false))
	info_name.text = ("Bridge (%d pieces)" if all_bridge else "Wall (%d pieces)") % parts.size()
	# short summary: "15 wood, 13 brick, 2 gates, 2 towers"
	var wood_n := 0
	var brick_n := 0
	var gates := 0
	var towers := 0
	for t in counts:
		var bd: Dictionary = Mods.data.buildings[t]
		if bd.get("gate", false):
			gates += counts[t]
		elif "tower" in bd.get("tags", []):
			towers += counts[t]
		elif bd.has("upgrade"):
			wood_n += counts[t]
		else:
			brick_n += counts[t]
	var lines := []
	if wood_n:
		lines.append("%d wooden" % wood_n)
	if brick_n:
		lines.append("%d brick" % brick_n)
	if gates:
		lines.append("%d gate%s" % [gates, "" if gates == 1 else "s"])
	if towers:
		lines.append("%d tower%s" % [towers, "" if towers == 1 else "s"])
	info_detail.text = "HP %d/%d\n%s" % [hp, mhp, ", ".join(lines)]
	var upgrading := parts.filter(func(e): return e.queue.size() > 0).size()
	if upgrading > 0:
		info_detail.text += "\nUpgrading %d..." % upgrading
	if mine:
		_upgrade_button(sim, parts)
		_gate_button(sim, parts)
		_demolish_button(sim, parts)


## Stances for the soldiers selected (CMB-1): Guard Area and Aggressive, each a toggle (off = normal).
func _stance_buttons(sim: Sim, sel: Array) -> void:
	var ids := sel.filter(func(id): return sim.ents.has(id) and sim.ents[id].k == "u" and sim.ents[id].owner == game.my_slot \
		and sim.is_military(sim.ents[id]) and not sim.udef(sim.ents[id]).get("can_build", false))     # (not the Leader)
	if ids.is_empty():
		return
	var stances := {}
	for id in ids:
		stances[str(sim.ents[id].get("stance", ""))] = true
	var cur := str(stances.keys()[0]) if stances.size() == 1 else "mixed"
	var names := {"": "Normal", "guard": "Guard Area", "aggressive": "Aggressive", "mixed": "mixed"}
	info_detail.text += "\nStance: %s" % names[cur]
	for pair in [["guard", "res://mods/core/sprites/icons/cmd_guard.png",
				"Guard Area\nStay by this spot (or where you send them next) and take on any enemy that comes within %d tiles, then come back." % Sim.GUARD_RADIUS],
			["aggressive", "res://mods/core/sprites/icons/cmd_aggressive.png",
				"Aggressive\nGo after the closest enemy unit, soldier or villager, up to %d tiles away, and the next one after it." % Sim.AGGRO_RADIUS]]:
		var st: String = pair[0]
		var on := cur == st
		var tip: String = pair[2] + ("\nClick again: back to normal." if on else "")
		var b := _add_button(pair[1], tip, true, func(): game.send({"t": "stance", "ids": ids, "s": "" if on else st}))
		b.name = "Stance_" + st
		b.set_meta("stance", st)
		if on:
			_badge(b, "ON")


## A little label in the bottom corner of a button (AUTO, ON), over its picture.
func _badge(b: Button, txt: String) -> void:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color8(255, 230, 130))
	l.add_theme_color_override("font_outline_color", Color8(30, 18, 8))
	l.add_theme_constant_override("outline_size", 4)
	l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	l.grow_vertical = Control.GROW_DIRECTION_BEGIN
	l.offset_right = -3
	l.offset_bottom = -1
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)


## Auto-train on (a unit) or off (""), for every selected building of mine that can train it.
func _set_auto(sim: Sim, u: String) -> void:
	for id in game.selected:
		var b: Dictionary = sim.ents.get(id, {})
		if b.is_empty() or b.k != "b" or b.owner != game.my_slot or not b.done:
			continue
		if u == "" or u in sim.bdef(b).get("trains", []):
			game.send({"t": "auto_train", "b": id, "u": u})
	Sfx.play("ui_click")
	_sig = ""


## Demolish: pulls down these buildings of mine (built or still going up) for half of what they cost.
## It takes two clicks, the first one asks "Sure?", so a stray click doesn't flatten a house.
## The Delete key does the same without asking.
func _demolish_button(sim: Sim, parts: Array) -> void:
	var back := {}
	var taken := {}
	var ids := []
	for e in parts:
		if taken.has(int(e.id)) or sim.bdef(e).has("ruin"):
			continue
		if e.has("pair"):
			taken[int(e.pair)] = true      # (a gate's halves are paid for, and refunded, once)
		ids.append(e.id)
		var r: Dictionary = sim.demolish_refund(e)
		for k in r:
			back[k] = int(back.get(k, 0)) + int(r[k])
	if ids.is_empty():
		return
	var what := "this building" if ids.size() == 1 else "these %d buildings" % ids.size()
	var tip := "Demolish %s\nYou get back half of what %s cost: %s\nClick twice to confirm (the Delete key doesn't ask)." % [
		what, "it" if ids.size() == 1 else "they", _cost_text(back) if not back.is_empty() else "nothing"]
	var btn := _add_button("res://mods/core/sprites/icons/cmd_demolish.png", tip, true, func(): pass)
	btn.name = "Demolish"
	btn.add_theme_font_size_override("font_size", 14)
	var armed := Time.get_ticks_msec() - _demolish_at < 3000 and _demolish_ids == ids
	if armed:
		btn.text = "Sure?"
		btn.modulate = Color(1.0, 0.55, 0.45)
	btn.pressed.connect(func():
		if Time.get_ticks_msec() - _demolish_at < 3000 and _demolish_ids == ids:
			_demolish_at = -100000
			game.send({"t": "delete", "ids": ids})
		else:
			_demolish_at = Time.get_ticks_msec()
			_demolish_ids = ids
			btn.text = "Sure?"
			btn.modulate = Color(1.0, 0.55, 0.45))


## Open / close gates: one button that does the opposite of what the (first) gate is now.
func _gate_button(sim: Sim, parts: Array) -> void:
	var gates := parts.filter(func(e): return e.done and sim.bdef(e).get("gate", false))
	if gates.is_empty():
		return
	var closed: bool = gates[0].get("locked", false)
	var gids: Array = gates.map(func(e): return e.id)
	var tip := "Open the gates\nYour people and your allies can cross again (enemies still can't)." if closed \
		else "Close the gates\nNobody gets through, not even your own people, until you open them again."
	_add_button("res://mods/core/sprites/icons/cmd_gate_open.png" if closed else "res://mods/core/sprites/icons/cmd_gate_closed.png", tip, true,
		func(): game.send({"t": "lock", "ids": gids, "on": not closed}))


func _upgrade_button(sim: Sim, parts: Array) -> void:
	# group what can be upgraded by what it becomes
	var by_to := {}
	var taken := {}
	for e in parts:
		# a gate is upgraded (and paid for) once, both halves together
		if taken.has(int(e.id)):
			continue
		if e.has("pair"):
			taken[int(e.pair)] = true
		var up: Dictionary = sim.bdef(e).get("upgrade", {})
		if up.is_empty() or not e.done or e.queue.size() > 0 or not Mods.data.buildings.has(up.get("to", "")):
			continue
		if up.get("one_at_a_time", false) and by_to.has(up.to):
			continue          # (houses: one at a time)
		if not by_to.has(up.to):
			by_to[up.to] = {"ids": [], "cost": {}, "needs": str(up.get("requires", ""))}
		by_to[up.to].ids.append(e.id)
		for r in up.get("cost", {}):
			by_to[up.to].cost[r] = by_to[up.to].cost.get(r, 0) + int(up.cost[r])
	for to in by_to:
		var td: Dictionary = Mods.data.buildings[to]
		var ids: Array = by_to[to].ids
		var cost: Dictionary = by_to[to].cost
		var tip := "Upgrade %s to %s\nCost: %s\n%d HP, armour %d" % [
			"this" if ids.size() == 1 else "all %d" % ids.size(), td.get("name", to), _cost_text(cost),
			int(td.get("hp", 0)), int(td.get("armor", 0))]
		if ids.size() == 1 and int(td.get("pop_provided", 0)) > 0:
			tip += "\nHouses %d people" % int(td.pop_provided)
		var needs: String = by_to[to].needs
		var known: bool = needs == "" or sim.players[game.my_slot].techs.has(needs)
		if not known:
			tip += "\nRequires: %s (Upgrades window)" % Mods.data.techs.get(needs, {}).get("name", needs)
		elif not game.sim.can_afford(game.my_slot, cost):
			tip += "\nNot enough for all of them: as many as you can afford get upgraded." if ids.size() > 1 else "\nNot enough resources."
		var b := _add_button(td.get("icon", ""), tip, known, func(): game.send({"t": "upgrade", "ids": ids}))
		b.modulate = Color(1.1, 1.05, 0.9)


## Tooltips for the command buttons. Godot's own tooltip waits for the mouse to rest on one
## button, but the panel rebuilds its buttons whenever resources, health or a queue change (many
## times a second while villagers work), which restarted that wait, so the tooltip hardly ever
## showed. This one goes by which slot the mouse is over, so it survives the rebuilds, and it shows
## on greyed-out buttons too.
var hover_tip: PanelContainer
var _sig_shape := ""      # the selection/page part of the panel's signature
var _sig_at := 0          # when the panel was last rebuilt (ms)
var _hover_tip_label: Label
var _tip_key := ""
var _tip_t := 0.0
const TIP_DELAY := 0.15


func _make_hover_tip() -> void:
	hover_tip = PanelContainer.new()
	hover_tip.theme_type_variation = "TooltipPanel"
	hover_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_tip.z_index = 100
	hover_tip.visible = false
	_hover_tip_label = Label.new()
	_hover_tip_label.theme_type_variation = "TooltipLabel"
	_hover_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_tip.add_child(_hover_tip_label)
	add_child(hover_tip)


func _update_hover_tip(delta: float) -> void:
	if hover_tip == null:
		_make_hover_tip()
	var mp := get_viewport().get_mouse_position()
	var tip := ""
	var key := ""
	for box in [buttons, queue_box]:
		if box == null or not box.is_visible_in_tree():
			continue
		var k := 0
		for c in box.get_children():
			k += 1
			if not (c is Control) or c.is_queued_for_deletion() or not c.visible:
				continue
			# buttons made anywhere in the panel: move Godot's tooltip text over to ours
			if c.tooltip_text != "":
				c.set_meta("tip", c.tooltip_text)
				c.tooltip_text = ""
			if c.get_global_rect().has_point(mp) and c.has_meta("tip"):
				tip = str(c.get_meta("tip"))
				key = "%s/%d" % [box.name, k]
				break
		if tip != "":
			break
	if tip == "":
		_tip_key = ""
		_tip_t = 0.0
		hover_tip.visible = false
		return
	if key != _tip_key:
		_tip_key = key
		_tip_t = 0.0
	_tip_t += delta
	if _tip_t < TIP_DELAY:
		return
	if _hover_tip_label.text != tip:
		_hover_tip_label.text = tip
		hover_tip.reset_size()
	hover_tip.visible = true
	# above the cursor, kept on screen
	var vr := get_viewport().get_visible_rect().size
	var sz := hover_tip.get_combined_minimum_size()
	var pos := mp + Vector2(14, -sz.y - 10)
	pos.x = clampf(pos.x, 4.0, vr.x - sz.x - 4.0)
	pos.y = clampf(pos.y, 4.0, vr.y - sz.y - 4.0)
	hover_tip.position = pos


func _add_button(icon_path: String, tip: String, enabled: bool, cb: Callable, parent: Node = null) -> Button:
	var b := Button.new()
	b.theme_type_variation = "IconButton"
	b.custom_minimum_size = Vector2(52, 52) if parent == null else Vector2(34, 34)
	b.icon = Mods.team_tex(icon_path, Mods.team_color(game.my_slot))
	b.expand_icon = true
	b.set_meta("tip", tip)       # shown by _update_hover_tip (Godot's own tooltip can't survive the rebuilds)
	b.disabled = not enabled
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	(parent if parent else buttons).add_child(b)
	return b
