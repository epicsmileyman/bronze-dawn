extends CanvasLayer
## The interface, part 1: everything it keeps track of, building the widgets, and small helpers.
## One class split over files (each extends the one before; scripts/ui/hud.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to this file for ones defined further down.

var game  # game.gd

var res_labels: Dictionary = {}
var res_panels: Dictionary = {}  # resource -> its plate on the top bar (for the hover popup)
var pop_panel: Control
var food_rate: Label           # "+42/min" next to the food count
var research_rate: Label       # "+1/m" next to research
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
var info_icon: TextureRect
var info_portrait: PanelContainer
var info_name: Label
var info_detail: Label
var life_card: Control          # the life bar under the name, and
var info_card: Control          # the other bars and the small numbers (both stat_card.gd)
var buttons: Container          # the commands, in groups (command_grid.gd)
var queue_box: Container        # in the left panel: the queue, who is inside, the kinds selected (command_grid.gd)
var minimap: Control
var big_map: PanelContainer
var big_minimap: Control
var command_panel: HBoxContainer      # the two panels at the bottom:
var selection_panel: PanelContainer   # what is selected, and
var commands_panel: PanelContainer    # its commands
var hint_label: Label
const LEFT_WIDTH := 256.0             # inside the left one (7 small tablets)
const RIGHT_WIDTH := 370.0            # inside the right one (8 tablets and a gap; hud.gd's description is as wide: under 400)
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
var note: PanelContainer        # the F1 bug note window (scripts/ui/bug_note.gd)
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
		_bar_icon(plate, Mods.tex(Mods.data.game.get("resource_icons", {}).get(r, "")))
		var l := _hud_label(17)
		l.custom_minimum_size = Vector2(32, 0)
		l.add_theme_color_override("font_color", UITheme.GOLD)
		plate.add_child(l)
		res_labels[r] = l
		if r == "research":
			# research stands out: a blue-ish number and how fast it's coming in
			l.add_theme_color_override("font_color", Color8(170, 210, 255))
			research_rate = _hud_label(12)
			research_rate.add_theme_color_override("font_color", Color8(170, 210, 255))
			plate.add_child(research_rate)
		if r == "food":
			l.custom_minimum_size = Vector2(34, 0)
			food_rate = _hud_label(12)
			food_rate.custom_minimum_size = Vector2(44, 0)
			plate.add_child(food_rate)
			food_panel = plate.get_parent()
			food_panel.tooltip_text = "Food"
	var villager_icon := Mods.tex(Mods.data.units.get("villager", {}).get("icon", ""))
	var pplate := _plate(hb)
	pop_panel = pplate.get_parent()
	pop_panel.tooltip_text = "People"
	_bar_icon(pplate, villager_icon)
	pop_label = _hud_label(17)
	pplate.add_child(pop_label)
	# villagers with nothing to do: a little box right beside People. Click to jump to one.
	var iplate := _plate(hb)
	idle_panel = iplate.get_parent()
	idle_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	idle_panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	idle_panel.gui_input.connect(_on_idle_click)
	var iic := _bar_icon(iplate, villager_icon)
	var zz := _hud_label(11)
	zz.text = "zz"
	zz.add_theme_color_override("font_color", Color8(200, 200, 230))
	zz.position = Vector2(14, -2)
	iic.add_child(zz)
	idle_label = _hud_label(17)
	idle_label.custom_minimum_size = Vector2(12, 0)
	iplate.add_child(idle_label)
	# the season and how long it has left
	var splate := _plate(hb)
	season_panel = splate.get_parent()
	season_icon = _bar_icon(splate, null)
	season_label = _hud_label(15)
	splate.add_child(season_label)
	season_panel.visible = game.sim.season_ticks > 0
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(spacer)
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

	_make_command_panels(root)

	# ---- minimap (bottom right), in its own frame
	var mpanel := PanelContainer.new()
	mpanel.add_theme_stylebox_override("panel", UITheme.panel_style())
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
	menu_panel.add_theme_stylebox_override("panel", UITheme.panel_style())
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
	cs.tooltip_text = UITheme.tip("Type it into the lobby's Seed box (same environment, size and number of players) to play this map again.")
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
	var sc := _centered(root)
	settings_panel = SettingsPanel.new(true)
	settings_panel.visible = false
	settings_panel.closed.connect(func(): menu_panel.visible = true; _refresh_players())
	sc.add_child(settings_panel)

	# ---- market window
	var mc := _centered(root)
	market = MarketWindow.new(game)
	mc.add_child(market)

	# ---- the full map: the whole world on one screen, like its own tab
	big_map = PanelContainer.new()
	big_map.add_theme_stylebox_override("panel", UITheme.panel_style())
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
	var scc := _centered(root)
	score_panel = PanelContainer.new()
	score_panel.add_theme_stylebox_override("panel", UITheme.panel_style())
	score_panel.visible = false
	scc.add_child(score_panel)
	score_box = VBoxContainer.new()
	score_box.add_theme_constant_override("separation", 10)
	score_panel.add_child(score_box)

	# ---- the F1 bug note: a picture of the game as it was, a line to type, Send
	var ncc := _centered(root)
	note = preload("res://scripts/ui/bug_note.gd").new()
	note.add_theme_stylebox_override("panel", UITheme.panel_style())
	ncc.add_child(note)
	note.sent.connect(func(text, shot): game.save_bug_note(text, shot, note.info))

	# ---- natural disaster pop-up (top middle; the game keeps going)
	_build_disaster_box(root)

	# ---- FPS counter
	fps_label = _hud_label(14)
	fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	fps_label.position = Vector2(-90, 40)
	fps_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(fps_label)


## Bottom centre: what is selected on the left, its commands on the right, touching (hud_selection.gd fills them,
## hud.gd _place_command_panel puts them beside the map). Nothing selected: both are gone.
func _make_command_panels(root: Control) -> void:
	command_panel = HBoxContainer.new()
	command_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	command_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN       # (it stands on the edge while it grows, too)
	command_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	command_panel.add_theme_constant_override("separation", 0)
	command_panel.custom_minimum_size.y = 156
	command_panel.visible = false
	root.add_child(command_panel)
	# ---- left: portrait, name and life, numbers, state, and a row for the queue, who is inside or the kinds selected
	selection_panel = PanelContainer.new()
	selection_panel.add_theme_stylebox_override("panel", UITheme.stone_panel())
	command_panel.add_child(selection_panel)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 5)
	selection_panel.add_child(lv)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	lv.add_child(row)
	info_portrait = PanelContainer.new()
	info_portrait.mouse_filter = Control.MOUSE_FILTER_STOP     # (so it can show what the selection is and does)
	info_portrait.add_theme_stylebox_override("panel", UITheme.inset())
	row.add_child(info_portrait)
	info_icon = TextureRect.new()
	info_icon.custom_minimum_size = Vector2(42, 42)
	info_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	info_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	info_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_portrait.add_child(info_icon)
	var nv := VBoxContainer.new()
	nv.add_theme_constant_override("separation", 3)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(nv)
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UITheme.inset())
	strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nv.add_child(strip)
	info_name = UITheme.title("", 14)
	info_name.clip_text = true
	info_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	strip.add_child(info_name)
	var card: GDScript = preload("res://scripts/ui/stat_card.gd")
	life_card = card.new()
	life_card.custom_minimum_size.x = LEFT_WIDTH - 55.0
	nv.add_child(life_card)
	info_card = card.new()
	info_card.custom_minimum_size.x = LEFT_WIDTH
	lv.add_child(info_card)
	info_detail = Label.new()
	info_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_detail.custom_minimum_size.x = LEFT_WIDTH
	info_detail.add_theme_font_size_override("font_size", 13)
	info_detail.add_theme_constant_override("line_spacing", 0)
	lv.add_child(info_detail)
	var grid: GDScript = preload("res://scripts/ui/command_grid.gd")
	queue_box = grid.new()
	queue_box.name = "Queue"
	queue_box.width = LEFT_WIDTH
	lv.add_child(queue_box)
	# ---- right: the commands
	commands_panel = PanelContainer.new()
	commands_panel.add_theme_stylebox_override("panel", UITheme.stone_panel())
	command_panel.add_child(commands_panel)
	buttons = grid.new()
	buttons.name = "Commands"
	buttons.width = RIGHT_WIDTH
	buttons.at_right = ["Stance"]
	buttons.at_bottom = "Demolish"
	commands_panel.add_child(buttons)
	# ---- how to begin, while nothing is selected
	var hint := PanelContainer.new()
	hint.add_theme_stylebox_override("panel", UITheme.plaque())
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint.offset_bottom = -10
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.visible = false
	root.add_child(hint)
	hint_label = _hud_label(15)
	hint.add_child(hint_label)


## A place in the middle of the screen for one window; clicks beside the window go through to the game.
func _centered(root: Control) -> CenterContainer:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(c)
	return c


func _bar_icon(plate: Control, picture: Texture2D) -> TextureRect:
	var ic := TextureRect.new()
	ic.texture = picture
	ic.custom_minimum_size = Vector2(22, 22)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(ic)
	return ic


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


## A small see-through chip on the top bar; returns the row inside it for its icon and text.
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


## Is the mouse on one of the tablets in this box (buttons or queue_box)?
func _over(box: Container) -> bool:
	var h := get_viewport().gui_get_hovered_control()
	return h != null and is_instance_valid(h) and box.is_ancestor_of(h) and not h.is_queued_for_deletion()


## A resource's own picture (24 high, small: 16), or for one a mod has added the one it brings.
var _res_pics := {}
func _res_pic(r: String, small := false) -> Texture2D:
	var name := "res_" + r + ("_s" if small else "")
	if not _res_pics.has(name):
		_res_pics[name] = UIIcons.ui_icon(name) if ResourceLoader.exists(UIIcons.DIR + name + ".png") \
			else Mods.tex(Mods.data.game.get("resource_icons", {}).get(r, ""))
	return _res_pics[name]


func _cost_text(cost: Dictionary) -> String:
	var parts := []
	for r in cost:
		parts.append("%d %s" % [int(cost[r]), ("research point" if int(cost[r]) == 1 else "research points") if r == "research" else r])
	return ", ".join(parts)


# ---- generated stubs (tools/sim_stubs.py) - real versions are further down the chain ----
func _help_text() -> String:   # -> hud_panels.gd
	return ""
func _on_resign() -> void:   # -> hud_panels.gd
	pass
func _refresh_players() -> void:   # -> hud_panels.gd
	pass
func close_big_map() -> void:   # -> hud_panels.gd
	pass
func open_big_map() -> void:   # -> hud_panels.gd
	pass
func show_scoreboard() -> void:   # -> hud_panels.gd
	pass
func toggle_menu() -> void:   # -> hud_panels.gd
	pass
func toggle_tree() -> void:   # -> hud_panels.gd
	pass
func _build_disaster_box(root: Control) -> void:   # -> hud_top.gd
	pass
func _on_idle_click(ev: InputEvent) -> void:   # -> hud_top.gd
	pass
func _res_name(r: String) -> String:   # -> hud_top.gd
	return ""
# ---- end of generated stubs ----
