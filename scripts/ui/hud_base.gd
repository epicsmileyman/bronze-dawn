extends CanvasLayer
## The interface, part 1: everything it keeps track of, building the widgets, and small helpers.
## One class split over files (each extends the one before; scripts/ui/hud.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to this file for ones defined further down.

var game  # game.gd

var res_labels: Dictionary = {}
var res_panels: Dictionary = {}  # resource -> its field on the top bar (for the hover popup)
var res_hands: Dictionary = {}   # resource -> how many gather it, small under the number
var top_bar: PanelContainer
var pop_panel: Control
var pop_split: Array = []      # the villager and the soldier count under People
var food_rate: Label           # "+42/min" next to the food count
var research_rate: Label       # "+1/m" next to research
var food_panel: HudDial        # the food dial (its tooltip has the full breakdown)
var _food_hist: Array = []     # [tick, food_in, food_spent] samples for per-minute rates
var _food_t := 0.0
var pop_label: Label
var idle_panel: Control        # (made with the map's corner stone: a click there is _on_idle_click)
var season_panel: Control
var season_icon: TextureRect
var season_label: Label
var season_bar: HudStrip.Bar   # how much of the season is left
var _season_shown := ""
var clock_label: Label
var clock_corner: Array = []   # top right: the clock with the menu button, the small buttons under it
var _clock_shown := -1
var strip: HudStrip            # the left edge: leader, champion, control groups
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
var map_corner: Control         # the stone it is set into, with its tablets
var big_map: PanelContainer
var big_minimap: Control
var command_panel: HBoxContainer      # the two panels at the bottom:
var selection_panel: PanelContainer   # what is selected, and
var commands_panel: PanelContainer    # its commands
var hint_label: Label
const LEFT_WIDTH := 256.0             # inside the left one (7 small tablets)
const RIGHT_WIDTH := 350.0            # inside the right one (8 tablets and a gap; hud.gd's description is as wide: under 400)
var player_rows: VBoxContainer
var _menu_accum := 0.0
var tree
var msg_box: VBoxContainer
var msg_frame: PanelContainer
var center_label: Label
var center_frame: PanelContainer
var menu_panel: StoneWindow
var settings_panel: SettingsPanel
var market: MarketWindow
var fps_label: Label
var menu_pages: Array = []       # the menu's buttons; players, map and keys
var leave_window: ColorRect        # "Leave this match?"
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

	_make_top_bar(root)
	_make_strip(root)

	_make_command_panels(root)

	_make_minimap(root)

	_make_messages(root)

	# ---- upgrade tree window
	tree = preload("res://scripts/ui/techtree.gd").new()
	tree.game = game
	root.add_child(tree)
	WindowParts.veil(tree, tree)

	_make_pause_menu(root)

	# ---- market window
	var mc := _centered(root)
	market = MarketWindow.new(game)
	mc.add_child(market)
	WindowParts.veil(market, mc)

	_make_big_map(root)
	_make_scoreboard(root)
	_make_bug_note(root)

	# ---- natural disaster pop-up (top middle; the game keeps going)
	_build_disaster_box(root)

	# ---- FPS counter
	fps_label = _hud_label(14)
	fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	fps_label.position = Vector2(-210, 6)      # (left of the match clock)
	fps_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(fps_label)


## The menu in a match (Esc): a narrow window with five buttons, and a second page with who plays, the map's seed
## and the keys. Also the settings (the same window as on the main menu) and "Leave this match?".
func _make_pause_menu(root: Control) -> void:
	menu_panel = UITheme.window("MENU", func(): menu_panel.visible = false)
	menu_panel.color = Mods.team_color(game.my_slot)
	var mv := menu_panel.content
	menu_panel.visible = false
	var place := _centered(root)
	place.add_child(menu_panel)
	WindowParts.veil(menu_panel, place)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	list.custom_minimum_size = Vector2(300, 0)
	mv.add_child(list)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 5)
	info.custom_minimum_size = Vector2(620, 0)
	mv.add_child(info)
	menu_pages = [list, info]
	for entry in [["Back to game", "play", func(): menu_panel.visible = false],
			["Scoreboard", "scoreboard", func(): menu_panel.visible = false; show_scoreboard()],
			["Settings", "settings", func(): menu_panel.visible = false; settings_panel.visible = true],
			["Resign", "resign", _on_resign],
			["Leave to main menu", "quit", func(): leave_window.visible = true]]:
		var b := MenuKit.wide_button(entry[0], entry[1], 46, 16)
		b.pressed.connect(entry[2])
		list.add_child(b)
		if entry[0] == "Resign":
			resign_btn = b
	var more := MenuKit.wide_button("Players, map and keys", "list", 34, 13)
	more.pressed.connect(_menu_page.bind(1))
	list.add_child(more)
	if not Net.online:
		var paused := WindowParts.label("The game is paused while this menu is open." if Settings.get_v("pause_in_menu") \
			else "The game keeps running while this menu is open.", 13, UITheme.MUTED)
		paused.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(paused)

	player_rows = VBoxContainer.new()
	player_rows.add_theme_constant_override("separation", 2)
	info.add_child(player_rows)
	# this map's seed, to play it again later (type it into the lobby's Seed box)
	var sr := MenuKit.option_row(info, "", "map")
	var seed_lbl: Label = sr.get_child(1)
	var cs := Button.new()
	cs.text = "Copy seed"
	cs.tooltip_text = UITheme.tip("Type it into the lobby's Seed box (same environment, size and number of players) to play this map again.")
	cs.pressed.connect(func(): DisplayServer.clipboard_set(str(game.sim.map_seed)); cs.text = "Copied!")
	sr.add_child(cs)
	var back := Button.new()
	back.text = "Back"
	back.icon = UIIcons.ui_icon("back")
	back.pressed.connect(_menu_page.bind(0))
	sr.add_child(back)
	var help := WindowParts.label(_help_text(), 13, UITheme.TEXT)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_on_settings(func(): help.text = _help_text())
	MenuKit.strip(info).add_child(help)

	settings_panel = SettingsPanel.new(true)
	settings_panel.visible = false
	settings_panel.closed.connect(func(): menu_panel.visible = true; _refresh_players())
	place = _centered(root)
	place.add_child(settings_panel)
	WindowParts.veil(settings_panel, place)
	_make_leave_window(root)
	menu_panel.visibility_changed.connect(func():
		leave_window.visible = false
		_menu_page(0)
		if menu_panel.visible and game != null and game.sim != null:
			seed_lbl.text = "%s, %dx%d, seed %d" % [Sim.MAP_TYPES.get(game.sim.map_type, game.sim.map_type), game.sim.N, game.sim.N, game.sim.map_seed]
			cs.text = "Copy seed")


func _menu_page(which: int) -> void:
	for i in menu_pages.size():
		menu_pages[i].visible = i == which
	menu_panel.title = ["MENU", "PLAYERS, MAP AND KEYS"][which]


## A small Yes / No over the menu (closing the menu, with Esc too, closes it as well).
func _make_leave_window(root: Control) -> void:
	leave_window = ColorRect.new()
	leave_window.color = Color(0.05, 0.03, 0.02, 0.62)
	leave_window.set_anchors_preset(Control.PRESET_FULL_RECT)
	leave_window.visible = false
	root.add_child(leave_window)
	var window := UITheme.window("LEAVE THIS MATCH?", func(): leave_window.visible = false)
	window.color = Mods.team_color(game.my_slot)
	_centered(leave_window).add_child(window)
	var v := window.content
	var text := WindowParts.label("The match ends for everyone: you are the host." if Net.online and Net.is_host() \
		else "You go back to the main menu.")
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var yes := MenuKit.wide_button("Yes, leave", "tick", 44, 15)
	yes.pressed.connect(func(): game.quit_requested.emit())
	row.add_child(yes)
	var no := MenuKit.wide_button("No", "cross", 44, 15)
	no.pressed.connect(func(): leave_window.visible = false)
	row.add_child(no)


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


## The small map, set into the stone corner at the bottom right, with its tablets (map_corner.gd).
func _make_minimap(root: Control) -> void:
	minimap = preload("res://scripts/ui/minimap.gd").new()
	minimap.game = game
	minimap.want_big.connect(open_big_map)
	map_corner = preload("res://scripts/ui/map_corner.gd").new(minimap)
	map_corner.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	map_corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	map_corner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(map_corner)
	map_corner.zoom_out.tooltip_text = "Zoom the view out (mouse wheel)"
	map_corner.zoom_in.tooltip_text = "Zoom the view in (mouse wheel)"
	map_corner.zoom_out.pressed.connect(_zoom_step.bind(1.0 / 1.25))
	map_corner.zoom_in.pressed.connect(_zoom_step.bind(1.25))
	map_corner.next_idle.pressed.connect(func():
		if game.next_idle_villager():
			Sfx.play("ui_select"))
	var tip := func(): map_corner.next_idle.tooltip_text = "Next villager without a job (%s)" % Settings.key_name("idle_villager")
	tip.call()
	_on_settings(tip)
	# (counted and described by _update_idle in hud_top.gd)
	idle_panel = map_corner.all_idle
	idle_label = map_corner.idle_count
	idle_panel.gui_input.connect(_on_idle_click)


## The full map: the whole world on one screen, like its own tab (what stands round it: hud_panels.gd).
func _make_big_map(root: Control) -> void:
	big_map = PanelContainer.new()
	big_map.set_anchors_preset(Control.PRESET_FULL_RECT)
	big_map.offset_left = 24
	big_map.offset_top = 22
	big_map.offset_right = -24
	big_map.offset_bottom = -14
	big_map.visible = false
	root.add_child(big_map)
	WindowParts.veil(big_map, big_map)
	var v := WindowParts.dress(big_map, "MAP", game.my_slot, close_big_map)
	var field := PanelContainer.new()
	field.add_theme_stylebox_override("panel", UITheme.inset())
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(field)
	big_minimap = preload("res://scripts/ui/minimap.gd").new()
	big_minimap.game = game
	big_minimap.big = true
	field.add_child(big_minimap)
	big_minimap.want_close.connect(close_big_map)
	_fill_map_corners(field)


## The scoreboard: comes up when the game is won (and from the menu any time). Filled in hud_panels.gd.
func _make_scoreboard(root: Control) -> void:
	var c := _centered(root)
	score_panel = PanelContainer.new()
	score_panel.visible = false
	c.add_child(score_panel)
	WindowParts.veil(score_panel, c)
	score_box = WindowParts.dress(score_panel, "SCOREBOARD", game.my_slot, func(): score_panel.visible = false)


## The F1 bug note: a picture of the game as it was, a line to type, Send.
func _make_bug_note(root: Control) -> void:
	var c := _centered(root)
	note = preload("res://scripts/ui/bug_note.gd").new()
	note.slot = game.my_slot
	c.add_child(note)
	WindowParts.veil(note, c)
	note.sent.connect(func(text, shot): game.save_bug_note(text, shot, note.info))


## A place in the middle of the screen for one window; clicks beside the window go through to the game.
func _centered(root: Control) -> CenterContainer:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(c)
	return c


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


func _cost_text(cost: Dictionary) -> String:
	var parts := []
	for r in cost:
		parts.append("%d %s" % [int(cost[r]), ("research point" if int(cost[r]) == 1 else "research points") if r == "research" else r])
	return ", ".join(parts)


# ---- generated stubs (tools/sim_stubs.py) - real versions are further down the chain ----
func _fill_map_corners(field: Control) -> void:   # -> hud_panels.gd
	pass
func _help_text() -> String:   # -> hud_panels.gd
	return ""
func _on_resign() -> void:   # -> hud_panels.gd
	pass
func _refresh_players() -> void:   # -> hud_panels.gd
	pass
func _zoom_step(f: float) -> void:   # -> hud_panels.gd
	pass
func close_big_map() -> void:   # -> hud_panels.gd
	pass
func open_big_map() -> void:   # -> hud_panels.gd
	pass
func show_scoreboard() -> void:   # -> hud_panels.gd
	pass
func _build_disaster_box(root: Control) -> void:   # -> hud_top.gd
	pass
func _make_messages(root: Control) -> void:   # -> hud_top.gd
	pass
func _make_strip(root: Control) -> void:   # -> hud_top.gd
	pass
func _make_top_bar(root: Control) -> void:   # -> hud_top.gd
	pass
func _on_idle_click(ev: InputEvent) -> void:   # -> hud_top.gd
	pass
# ---- end of generated stubs ----
