extends Node
## Main menu and lobby. Starts a match when the host presses Start.

var menu: Control
var game: Node2D

var name_edit: LineEdit
var ip_edit: LineEdit
var lobby_box: VBoxContainer
var players_box: VBoxContainer
var setting_pickers: Dictionary = {}
var hidden_rows: Array = []      # the hidden Slavery option (Ctrl+Shift+H in the lobby; shown to all once on)
var hidden_open := false
var preview: TextureRect
var preview_note: Label
var reroll_btn: Button
var seed_edit: LineEdit
var center: CenterContainer
var menu_scroll: ScrollContainer
var settings_scroll: ScrollContainer
var _preview_key := ""
var civ_pick: OptionButton
var civ_desc: Label
var start_btn: Button
var status_label: Label
var civ_ids: Array = []
var ai_buttons: Array = []
var code_box: VBoxContainer
var main_panel: PanelContainer
var players_scroll: ScrollContainer
var home_box: VBoxContainer
var home_only: Array = []
var mods_label: Label
var mods_home: Node
var mods_lobby: Node
var settings_panel: SettingsPanel
var update_btn: Button
var version_notice: PanelContainer
var version_text: Label
var version_update: Button


## The game's version (project.godot application/config/version): raised with every build Matt gets,
## shown in the window title and under the menu title.
static func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "?"))


func _ready() -> void:
	get_window().title = "Bronze Dawn v%s" % version()
	get_tree().root.theme = UITheme.get_theme()
	UITheme.apply_cursor()
	Net.game_started.connect(_on_game_started)
	Net.lobby_changed.connect(_refresh_lobby)
	Net.status.connect(func(m): if status_label and is_instance_valid(status_label): status_label.text = m)
	Net.codes_changed.connect(_refresh_codes)
	Net.version_mismatch.connect(_on_version_mismatch)
	Net.connection_lost.connect(func(reason):
		if game:
			_back_to_menu()
			status_label.text = reason)
	_build_menu()
	if "--bench-client" in OS.get_cmdline_user_args():
		_bench_client()
	_auto_bench()


func _build_menu() -> void:
	menu = Control.new()
	menu.theme = UITheme.get_theme()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(menu)
	var bg := preload("res://scripts/menu_bg.gd").new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(bg)
	# the menu sits centred in a scroll box: on a short or narrow screen (or a big UI scale) it can
	# still be scrolled to, instead of its buttons being cut off at the edges
	menu_scroll = ScrollContainer.new()
	menu_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_scroll.anchor_right = 0.5      # menu on the left, town scene on the right
	menu_scroll.offset_left = 40
	menu_scroll.name = "MenuScroll"
	menu.add_child(menu_scroll)
	center = CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	menu_scroll.add_child(center)
	var panel := PanelContainer.new()
	var sb := UITheme.panel_style()
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	main_panel = panel
	var sscroll := ScrollContainer.new()
	sscroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	sscroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sscroll.name = "MenuScroll"
	menu.add_child(sscroll)
	var sc := CenterContainer.new()
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sscroll.add_child(sc)
	settings_scroll = sscroll
	settings_panel = SettingsPanel.new()
	settings_panel.benchmark_requested.connect(run_benchmark)
	settings_panel.visible = false
	settings_panel.closed.connect(func(): show_settings(false))
	sc.add_child(settings_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size = Vector2(460, 0)
	panel.add_child(v)

	var orn := UITheme.ornament()
	v.add_child(orn)
	v.add_child(UITheme.title("BRONZE DAWN", 44))
	var sub := Label.new()
	sub.text = "~ a moddable Bronze Age RTS ~   v%s" % version()
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", UITheme.MUTED)
	v.add_child(sub)
	home_only = [orn, sub]
	v.add_child(UITheme.band())

	_build_version_notice(v)
	home_box = VBoxContainer.new()
	home_box.add_theme_constant_override("separation", 10)
	v.add_child(home_box)
	v = home_box
	# shown when the startup check finds a newer version on GitHub
	update_btn = Button.new()
	update_btn.visible = false
	update_btn.add_theme_color_override("font_color", UITheme.TEXT_DARK)
	update_btn.pressed.connect(func():
		show_settings(true)
		settings_panel.show_tab("Updates"))
	v.add_child(update_btn)
	Updater.changed.connect(_on_updater)
	if bool(Settings.get_v("update_check")) and not Updater.checked_once and Updater.repo() != "" \
			and OS.get_environment("BD_TEST") == "" and not OS.has_feature("editor"):
		Updater.check()
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Your name"
	name_edit.text = Settings.player_name if Settings.player_name != "" else "Player%d" % (randi() % 100)
	name_edit.text_changed.connect(func(t): Settings.player_name = t; Settings.save_settings())
	v.add_child(name_edit)
	var h1 := HBoxContainer.new()
	v.add_child(h1)
	var sp := Button.new()
	sp.text = "Single Player"
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.pressed.connect(func(): Net.single_player(name_edit.text))
	h1.add_child(sp)
	var hostb := Button.new()
	hostb.text = "Open Lobby"
	hostb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hostb.pressed.connect(func(): Net.host(name_edit.text))
	h1.add_child(hostb)
	var h2 := HBoxContainer.new()
	v.add_child(h2)
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "Paste a lobby code (e.g. K7QM-3XPA-9TRD)"
	ip_edit.text = Settings.last_code
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h2.add_child(ip_edit)
	var joinb := Button.new()
	joinb.text = "Join Lobby"
	joinb.pressed.connect(_join)
	ip_edit.text_submitted.connect(func(_t): _join())
	var h5 := HBoxContainer.new()
	v.add_child(h5)
	var setb := Button.new()
	setb.text = "Settings"
	setb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	setb.pressed.connect(func(): show_settings(true))
	h5.add_child(setb)
	var quitb := Button.new()
	quitb.text = "Quit"
	quitb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quitb.pressed.connect(func(): get_tree().quit())
	h5.add_child(quitb)
	h2.add_child(joinb)

	v = home_box.get_parent()
	lobby_box = VBoxContainer.new()
	lobby_box.visible = false
	lobby_box.add_theme_constant_override("separation", 8)
	v.add_child(lobby_box)
	lobby_box.add_child(UITheme.title("LOBBY", 22))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 22)
	lobby_box.add_child(cols)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(400, 0)
	left.add_theme_constant_override("separation", 8)
	cols.add_child(left)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(300, 0)
	right.add_theme_constant_override("separation", 8)
	cols.add_child(right)

	code_box = VBoxContainer.new()
	left.add_child(code_box)
	left.add_child(_section("Players"))
	players_box = VBoxContainer.new()
	players_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	players_scroll = ScrollContainer.new()
	players_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	players_scroll.add_child(players_box)
	left.add_child(players_scroll)
	var aib := Button.new()
	aib.text = "+ Add Computer Opponent"
	aib.pressed.connect(func(): Net.add_ai())
	left.add_child(aib)
	ai_buttons = [aib]
	var h3 := HBoxContainer.new()
	left.add_child(h3)
	var cl := Label.new()
	cl.text = "Your civilization:"
	h3.add_child(cl)
	civ_pick = OptionButton.new()
	civ_ids = Mods.data.civs.keys()
	for c in civ_ids:
		civ_pick.add_item(Mods.data.civs[c].get("name", c))
	civ_pick.item_selected.connect(func(i): Net.set_civ(civ_ids[i]))
	h3.add_child(civ_pick)
	civ_desc = Label.new()
	civ_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	civ_desc.custom_minimum_size = Vector2(400, 0)
	left.add_child(civ_desc)

	# ---- map maker
	right.add_child(_section("Map"))
	var grid := GridContainer.new()
	grid.columns = 4      # two settings a row, so the list stays short enough for the buttons below
	grid.add_theme_constant_override("h_separation", 8)
	right.add_child(grid)
	setting_pickers = {}
	_setting_row(grid, "Environment", "map", Sim.MAP_TYPES)
	_setting_row(grid, "Map size", "size", {"small": "Small (2)", "medium": "Medium (2-4)", "large": "Large (4-6)", "huge": "Huge (6-8)"})
	_setting_row(grid, "Resources", "resources", {"scarce": "Scarce", "normal": "Normal", "rich": "Rich", "very_rich": "Very rich"})
	_setting_row(grid, "Stockpile", "start_res", {"low": "Low", "standard": "Standard", "high": "High", "very_high": "Very high"})
	_setting_row(grid, "Seasons", "seasons", {"1": "Every 1 min", "5": "Every 5 min", "10": "Every 10 min", "20": "Every 20 min", "off": "Off"})
	_setting_row(grid, "Disasters", "disasters", {"off": "Off", "on": "On (10% a season)"})
	_setting_row(grid, "Fog of war", "fog", {"explored": "Explored stays visible", "sight": "Enemies only in sight"})
	_setting_row(grid, "Population", "pop_limit", {"150": "150 each", "300": "300 each", "500": "500 each", "1000": "1000 each"})
	_setting_row(grid, "Slavery", "slavery", {"off": "Off", "on": "On: Slavers capture villagers"})
	hidden_rows = [grid.get_child(grid.get_child_count() - 2), grid.get_child(grid.get_child_count() - 1)]
	hidden_rows[1].tooltip_text = "Barracks train Slavers. A villager a Slaver beats below 40% health becomes its slave:\nworks like a villager, needs no house or food (walks 20% slower), can't fight, and dies in a blizzard."
	for nd in hidden_rows:
		nd.visible = false
	preview = TextureRect.new()
	preview.custom_minimum_size = Vector2(300, 120)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var pframe := PanelContainer.new()
	pframe.add_theme_stylebox_override("panel", UITheme.slot_style())
	pframe.add_child(preview)
	right.add_child(pframe)
	preview_note = Label.new()
	preview_note.add_theme_color_override("font_color", UITheme.MUTED)
	preview_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right.add_child(preview_note)
	# the map's seed: shown so a map you like can be played again (type it back in: same seed, same
	# environment, size and number of players = the same map). Only the host can change it.
	var seedrow := HBoxContainer.new()
	seedrow.add_theme_constant_override("separation", 6)
	right.add_child(seedrow)
	var sl := Label.new()
	sl.text = "Seed"
	seedrow.add_child(sl)
	seed_edit = LineEdit.new()
	seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_edit.custom_minimum_size = Vector2(110, 0)
	seed_edit.max_length = 10
	seed_edit.tooltip_text = "This map's seed. The same seed with the same environment, map size and number of players makes the same map: type one in and press Enter to play a map again."
	seed_edit.text_submitted.connect(func(_t): _apply_seed())
	seed_edit.focus_exited.connect(_apply_seed)
	seedrow.add_child(seed_edit)
	var copyb := Button.new()
	copyb.text = "Copy"
	copyb.tooltip_text = "Copy the seed"
	copyb.pressed.connect(func():
		DisplayServer.clipboard_set(str(Net.settings.get("seed", "")))
		status_label.text = "Seed %s copied." % str(Net.settings.get("seed", "")))
	seedrow.add_child(copyb)
	reroll_btn = Button.new()
	reroll_btn.text = "New Map"
	reroll_btn.tooltip_text = "Reroll: a new random seed, same environment"
	reroll_btn.pressed.connect(func(): Net.reroll_map())
	seedrow.add_child(reroll_btn)

	var h4 := HBoxContainer.new()
	lobby_box.add_child(h4)
	start_btn = Button.new()
	start_btn.text = "Start Game"
	start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_btn.pressed.connect(func(): Net.start_game())
	h4.add_child(start_btn)
	var leaveb := Button.new()
	leaveb.text = "Leave Lobby"
	leaveb.pressed.connect(func(): Net.leave())
	h4.add_child(leaveb)

	var mods := Label.new()
	var names := []
	for m in Mods.loaded_mods:
		names.append("%s %s" % [m.name, m.version])
	mods.text = "Mods: %s\nMod hash: %s  (must match your friends')" % [", ".join(names), Mods.content_hash]
	if Mods.errors.size() > 0:
		mods.text += "\nMod errors: " + "; ".join(Mods.errors)
	mods.add_theme_color_override("font_color", UITheme.MUTED)
	mods.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mods.custom_minimum_size = Vector2(400, 0)
	v.add_child(mods)
	mods_label = mods
	mods_home = v
	mods_lobby = left
	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(status_label)
	_refresh_lobby()


## The host typed a seed: use it (digits only; anything else puts the current one back).
func _apply_seed() -> void:
	if seed_edit == null or not Net.is_host():
		return
	var t := seed_edit.text.strip_edges()
	if t.is_valid_int() and int(t) >= 0 and int(t) != int(Net.settings.get("seed", -1)):
		Net.set_setting("seed", int(t) % 2147483647)
		status_label.text = "Map seed set to %d." % int(t)
	seed_edit.text = str(Net.settings.get("seed", ""))


func _section(text: String) -> Label:
	var l := UITheme.title(text.to_upper(), 16)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return l


## The red notice for a player whose game is out of date (shown in the lobby or on the menu).
func _build_version_notice(v: Container) -> void:
	version_notice = PanelContainer.new()
	version_notice.visible = false
	var st := StyleBoxFlat.new()
	st.bg_color = Color8(110, 28, 20, 235)
	st.border_color = Color8(240, 196, 100)
	st.set_border_width_all(2)
	st.set_corner_radius_all(3)
	st.set_content_margin_all(10)
	version_notice.add_theme_stylebox_override("panel", st)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	version_notice.add_child(col)
	var head := Label.new()
	head.text = "Your game version doesn't match"
	head.add_theme_color_override("font_color", UITheme.GOLD)
	head.add_theme_font_size_override("font_size", 20)
	col.add_child(head)
	version_text = Label.new()
	version_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	version_text.custom_minimum_size = Vector2(400, 0)
	version_text.add_theme_color_override("font_color", UITheme.TEXT)
	col.add_child(version_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	version_update = Button.new()
	version_update.text = "Update the game"
	version_update.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	version_update.pressed.connect(func():
		version_notice.visible = false
		show_settings(true)
		settings_panel.show_tab("Updates")
		if not Updater.busy() and Updater.state != Updater.DOWNLOADED:
			Updater.check())
	row.add_child(version_update)
	var ok := Button.new()
	ok.text = "Dismiss"
	ok.pressed.connect(func(): version_notice.visible = false)
	row.add_child(ok)
	v.add_child(version_notice)


func _on_version_mismatch(mine: String, theirs: String, out_of_date: bool, other: String) -> void:
	if not out_of_date or version_notice == null:
		return
	version_text.text = "You have v%s, but %s has v%s. Please update the game to play together." % [mine, other, theirs]
	version_notice.visible = true


func _on_updater() -> void:
	if update_btn == null or not is_instance_valid(update_btn):
		return
	var st: int = Updater.state
	update_btn.visible = st in [Updater.AVAILABLE, Updater.DOWNLOADING, Updater.DOWNLOADED]
	update_btn.text = "Update available: v%s  -  open Settings > Updates" % Updater.latest


func _join() -> void:
	Settings.last_code = ip_edit.text.strip_edges()
	Settings.save_settings()
	Net.join(ip_edit.text.strip_edges(), name_edit.text)


func show_settings(on: bool) -> void:
	main_panel.visible = not on
	settings_panel.visible = on
	settings_scroll.mouse_filter = Control.MOUSE_FILTER_PASS if on else Control.MOUSE_FILTER_IGNORE
	menu_scroll.visible = not on
	if not on and name_edit and Settings.player_name != "":
		name_edit.text = Settings.player_name


## Lobby colour of the player in this slot (slots follow the lobby's player order).
func _slot_color(slot: int) -> Color:
	var ids: Array = Net.players.keys()
	ids.sort_custom(Net.play_order)
	return Net.color_of(ids[slot]) if slot >= 0 and slot < ids.size() else Mods.palette_color(slot)


## Team dropdown in a lobby row: "-" (no team) or Team 1-4. Teammates are allies and win together.
func _team_picker(pid: int, host: bool) -> Control:
	var editable := pid == Net.my_id() or (host and pid < 0)
	var ob := OptionButton.new()
	ob.add_item("No team", 0)
	for t in range(1, Net.MAX_TEAMS + 1):
		ob.add_item("Team %d" % t, t)
	ob.select(Net.team_of(pid))
	ob.disabled = not editable
	ob.custom_minimum_size = Vector2(96, 0)
	ob.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ob.tooltip_text = "Players on the same team are allies: they can't attack each other and win together."
	ob.item_selected.connect(func(i): Net.set_team(pid, i))
	return ob


## The "Color" button at the start of a lobby row: framed like the team picker, filled with the player's colour.
## Click your own (or, as host, a computer's) to change it.
var _grey_btn := {}


## The theme's button frame turned grey, so tinting it gives any colour while keeping its bevel and rim.
func _grey_button_tex(name: String) -> Texture2D:
	if _grey_btn.has(name):
		return _grey_btn[name]
	var img: Image = (load(UITheme.UI + name + ".png") as Texture2D).get_image()
	img.convert(Image.FORMAT_RGBA8)
	var mid: Color = img.get_pixel(img.get_width() / 2, img.get_height() / 2)
	var ml := maxf(mid.get_luminance(), 0.05)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var v := clampf(c.get_luminance() / ml * 0.8, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v, v, c.a))
	var tex := ImageTexture.create_from_image(img)
	_grey_btn[name] = tex
	return tex


func _color_button(pid: int, host: bool) -> Control:
	var b := Button.new()
	b.text = "Color"
	b.custom_minimum_size = Vector2(96, 0)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var col := Net.color_of(pid)
	var editable := pid == Net.my_id() or (host and pid < 0)
	var bpad := Vector4(12, 6, 12, 8)
	var looks := {"normal": ["button_normal", col, bpad], "hover": ["button_hover", col.lightened(0.15), bpad],
		"pressed": ["button_pressed", col.darkened(0.1), Vector4(12, 8, 12, 6)],
		"hover_pressed": ["button_pressed", col.darkened(0.1), Vector4(12, 8, 12, 6)],
		"disabled": ["button_normal", col.darkened(0.15), bpad]}
	for st in looks:
		var sb := StyleBoxTexture.new()
		sb.texture = _grey_button_tex(looks[st][0])
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			sb.set_texture_margin(side, 8)
		var pad: Vector4 = looks[st][2]
		sb.content_margin_left = pad.x; sb.content_margin_top = pad.y
		sb.content_margin_right = pad.z + 14; sb.content_margin_bottom = pad.w
		var c: Color = looks[st][1]
		sb.modulate_color = Color(c.r * 1.25, c.g * 1.25, c.b * 1.25)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var ink := Color8(30, 18, 10) if col.get_luminance() > 0.55 else Color8(252, 244, 228)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
		b.add_theme_color_override(k, ink)
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55) if ink.get_luminance() > 0.5 else Color(1, 1, 1, 0))
	b.add_theme_constant_override("outline_size", 3 if ink.get_luminance() > 0.5 else 0)
	# the same little drop-down arrow as the team picker
	var th := UITheme.get_theme()
	var arrow: Texture2D = th.get_icon("arrow", "OptionButton") if th.has_icon("arrow", "OptionButton") else ThemeDB.get_default_theme().get_icon("arrow", "OptionButton")
	if arrow != null and editable:
		var tr := TextureRect.new()
		tr.texture = arrow
		tr.modulate = ink
		tr.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		tr.offset_left = -20; tr.offset_right = -6
		b.add_child(tr)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.tooltip_text = Mods.palette_name(Net.color_index(pid)) + ("  -  click to change colour" if editable else "")
	b.disabled = not editable
	if editable:
		b.pressed.connect(func(): _open_colors(b, pid))
	return b


func _open_colors(anchor: Control, pid: int) -> void:
	var pm := PopupMenu.new()
	pm.theme = UITheme.get_theme()
	for i in Mods.palette_size():
		var img := Image.create(18, 18, false, Image.FORMAT_RGBA8)
		img.fill(Color8(46, 28, 16))
		img.fill_rect(Rect2i(2, 2, 14, 14), Mods.palette_color(i))
		var taken := Net.color_taken(i, pid)
		pm.add_icon_item(ImageTexture.create_from_image(img), Mods.palette_name(i) + ("  (taken)" if taken else ""), i)
		pm.set_item_disabled(pm.get_item_count() - 1, taken)
		if i == Net.color_index(pid):
			pm.set_item_as_radio_checkable(pm.get_item_count() - 1, true)
			pm.set_item_checked(pm.get_item_count() - 1, true)
	pm.id_pressed.connect(func(i): Net.set_color(pid, i))
	pm.popup_hide.connect(pm.queue_free)
	add_child(pm)
	var r := anchor.get_global_rect()
	pm.popup(Rect2i(Vector2i(r.position + Vector2(0, r.size.y)), Vector2i(160, 0)))


func _refresh_codes() -> void:
	if code_box == null or not is_instance_valid(code_box):
		return
	for c in code_box.get_children():
		c.queue_free()
	if not (Net.online and Net.is_host()):
		return
	var rows := []
	if Net.invite_code != "":
		rows.append(["Invite code (internet)", Net.invite_code])
	if Net.vpn_code != "":
		rows.append(["Tailscale / VPN code", Net.vpn_code])
	if Net.lan_code != "":
		rows.append(["Same Wi-Fi code" + (" (only people on your Wi-Fi)" if Net.invite_code == "" else ""), Net.lan_code])
	for r in rows:
		var h := HBoxContainer.new()
		code_box.add_child(h)
		var l := Label.new()
		l.text = r[0] + ":"
		l.custom_minimum_size = Vector2(170, 0)
		h.add_child(l)
		var c := Label.new()
		c.text = r[1]
		c.add_theme_font_size_override("font_size", 20)
		c.add_theme_color_override("font_color", UITheme.GOLD_TEXT)
		c.add_theme_font_override("font", UITheme.title_font())
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(c)
		var b := Button.new()
		b.text = "Copy"
		var code: String = r[1]
		b.pressed.connect(func(): DisplayServer.clipboard_set(code); status_label.text = "Copied " + code)
		h.add_child(b)
	var note := Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", UITheme.MUTED)
	if Net.upnp_state == "working":
		note.text = "Opening a port on your router for internet play..."
	elif Net.upnp_state == "ok":
		note.text = "Your PC is the server. Keep the game open while friends play."
	elif Net.upnp_state == "tunnel":
		note.text = "Using your tunnel. Your PC is still the server; keep playit running."
	else:
		note.text = Net.upnp_state
	code_box.add_child(note)
	if Net.blocked:
		# the three ways around it, each with a button
		var ways := [
			["1. Use a free playit.gg tunnel (only you install it): make a Custom UDP tunnel to local port %d, then paste the address it gives you below. Friends get a normal invite code." % Net.PORT, "Open playit.gg", "https://playit.gg"],
			["2. Or everyone installs Tailscale (free) and joins your tailnet; then share the Tailscale code.", "Get Tailscale", "https://tailscale.com/download"],
			["3. Or let a friend with regular home internet host. Joining from your connection works fine.", "", ""],
		]
		for w in ways:
			var wh := HBoxContainer.new()
			code_box.add_child(wh)
			var wl := Label.new()
			wl.text = w[0]
			wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			wl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			wl.custom_minimum_size = Vector2(300, 0)
			wh.add_child(wl)
			if w[1] != "":
				var wb := Button.new()
				wb.text = w[1]
				var url: String = w[2]
				wb.pressed.connect(func(): OS.shell_open(url))
				wb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				wh.add_child(wb)
	if Net.upnp_state != "ok":
		var th := HBoxContainer.new()
		code_box.add_child(th)
		var te := LineEdit.new()
		te.placeholder_text = "playit.gg address, e.g. name.at.ply.gg:12345"
		te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		th.add_child(te)
		var tb := Button.new()
		tb.text = "Use tunnel"
		tb.pressed.connect(func(): Net.set_tunnel_address(te.text))
		te.text_submitted.connect(func(_t): Net.set_tunnel_address(te.text))
		th.add_child(tb)


## The hidden menu: Ctrl+Shift+H in the lobby (host) shows or hides the Slavery option.
func _unhandled_key_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_H and ev.ctrl_pressed and ev.shift_pressed \
			and Net.players.size() > 0 and Net.is_host():
		hidden_open = not hidden_open
		_refresh_lobby()
		get_viewport().set_input_as_handled()


func _setting_row(grid: GridContainer, label: String, key: String, options: Dictionary) -> void:
	var l := Label.new()
	l.text = label
	grid.add_child(l)
	var ob := OptionButton.new()
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var keys: Array = options.keys()
	for k in keys:
		ob.add_item(options[k])
	ob.item_selected.connect(func(i): Net.set_setting(key, keys[i]))
	ob.set_meta("keys", keys)
	grid.add_child(ob)
	setting_pickers[key] = ob


func _refresh_lobby() -> void:
	if lobby_box == null or not is_instance_valid(lobby_box):
		return
	var in_lobby := Net.players.size() > 0
	lobby_box.visible = in_lobby
	home_box.visible = not in_lobby
	menu_scroll.anchor_right = 1.0 if in_lobby else 0.5
	menu_scroll.offset_left = 10 if in_lobby else 40
	for nd in home_only:
		nd.visible = not in_lobby
	var mods_parent: Node = mods_lobby if in_lobby else mods_home
	if mods_label.get_parent() != mods_parent:
		mods_label.reparent(mods_parent)
		if not in_lobby:
			mods_home.move_child(mods_label, mods_home.get_child_count() - 2)   # above the status line
	var host := Net.is_host()

	for c in players_box.get_children():
		c.queue_free()
	var ids: Array = Net.players.keys()
	ids.sort_custom(Net.slot_order)
	var start_civ: String = str(Mods.data.game.get("start_civ", ""))
	for i in ids.size():
		var pid: int = ids[i]
		var p: Dictionary = Net.players[pid]
		var row := HBoxContainer.new()
		players_box.add_child(row)
		row.add_child(_color_button(pid, host))
		row.add_child(_team_picker(pid, host))
		var nl := Label.new()
		var cn: String = Mods.data.civs.get(start_civ if Mods.data.civs.has(start_civ) else p.civ, {}).get("name", "")
		nl.text = "%s%s  -  %s" % [p.name, "  (host)" if pid == 1 else ("  (you)" if pid == Net.my_id() else ""), cn]
		nl.add_theme_color_override("font_color", Net.color_of(pid).lightened(0.3))
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)
		if pid < 0:
			var diffs := ["easy", "normal", "hard"]
			if host:
				var dob := OptionButton.new()
				for d in diffs:
					dob.add_item(d.capitalize())
				dob.select(maxi(0, diffs.find(str(p.get("difficulty", "normal")))))
				dob.item_selected.connect(func(k): Net.set_ai_difficulty(pid, diffs[k]))
				row.add_child(dob)
				var rm := Button.new()
				rm.text = "X"
				rm.tooltip_text = "Remove this computer player"
				rm.pressed.connect(func(): Net.remove_ai(pid))
				row.add_child(rm)
			else:
				var dl := Label.new()
				dl.text = "Computer - " + str(p.get("difficulty", "normal")).capitalize()
				row.add_child(dl)

	# the player list shows up to 5 rows; with more (up to 8) it scrolls
	players_scroll.custom_minimum_size = Vector2(0, 42 * mini(ids.size(), 5))
	for key in setting_pickers:
		var ob: OptionButton = setting_pickers[key]
		var keys: Array = ob.get_meta("keys")
		ob.select(maxi(0, keys.find(str(Net.settings.get(key, "")))))
		ob.disabled = not host
	var slavery_on := str(Net.settings.get("slavery", "off")) == "on"
	for nd in hidden_rows:
		if is_instance_valid(nd):
			nd.visible = slavery_on or (hidden_open and host)
	reroll_btn.visible = host
	seed_edit.editable = host
	if not seed_edit.has_focus():
		seed_edit.text = str(Net.settings.get("seed", ""))
	start_btn.visible = host and in_lobby
	for b in ai_buttons:
		b.visible = host
	_refresh_codes()
	_update_preview()

	if Mods.data.civs.has(start_civ):
		civ_pick.get_parent().visible = false
		var names := []
		for c in Mods.data.civs:
			if Mods.data.civs[c].get("selectable", true):
				names.append(Mods.data.civs[c].get("name", c))
		civ_desc.text = "Everyone starts as %s. Spend %d research points on upgrades, then found a civilization: %s." % [
			Mods.data.civs[start_civ].get("name", start_civ), int(Mods.data.game.get("civ_unlock_points", 500)), ", ".join(names)]
		return
	var me: Dictionary = Net.players.get(Net.my_id(), {})
	if me.has("civ"):
		var ci := civ_ids.find(me.civ)
		if ci >= 0:
			civ_pick.select(ci)
		civ_desc.text = Mods.data.civs.get(me.civ, {}).get("description", "")


## Draws the actual map that will be played, from the same seed and settings.
func _update_preview() -> void:
	var ids: Array = Net.players.keys()
	ids.sort_custom(Net.play_order)
	# (colours too: changing one moves the spawn dots' colour on the preview)
	var key := str(Net.settings) + str(ids) + str(ids.map(func(i): return Net.players[i].get("color", 0)))
	if key == _preview_key or ids.is_empty():
		return
	_preview_key = key
	var plist := []
	for id in ids:
		plist.append({"peer": id, "name": "", "civ": ""})
	var sim := Sim.new(Mods.data, plist, int(Net.settings.get("seed", 1)), Net.settings)
	var n := sim.N
	var img := Image.create(n * 4, n * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cols := [Color8(170, 160, 92), Color8(222, 192, 134), Color8(176, 140, 100), Color8(66, 140, 168)]
	var rcol := {"wood": Color8(60, 100, 42), "food": Color8(176, 60, 50), "clay": Color8(150, 80, 54), "metal": Color8(150, 150, 150), "mountain": Color8(104, 84, 66)}
	for y in n:
		for x in n:
			var c: Color = cols[sim.terrain[sim.idx(x, y)]]
			var o: int = sim.occ[sim.idx(x, y)]
			if o != 0 and sim.ents.has(o):
				var e: Dictionary = sim.ents[o]
				c = rcol.get(e.get("rtype", ""), c) if e.k == "r" else _slot_color(e.owner)
			var px := (x - y) * 2 + n * 2 - 2
			var py := x + y
			img.fill_rect(Rect2i(px, py, 4, 1), c)
			img.fill_rect(Rect2i(px + 1, py + 1, 2, 1), c)
	# spawn points: a team-coloured marker for each player
	for i in sim.start_tiles.size():
		var st: Vector2i = sim.start_tiles[i]
		var px := (st.x - st.y) * 2 + n * 2
		var py := st.x + st.y
		img.fill_rect(Rect2i(px - 4, py - 3, 9, 7), Color(0.1, 0.07, 0.05))
		img.fill_rect(Rect2i(px - 3, py - 2, 7, 5), _slot_color(i))
	preview.texture = ImageTexture.create_from_image(img)
	preview_note.text = "%s, %dx%d tiles (%s)" % [Sim.MAP_TYPES.get(sim.map_type, sim.map_type), n, n,
		"random pick" if Net.settings.get("map") == "random" else "preview"]


func _on_game_started(seed_value: int) -> void:
	if menu != null:
		menu.queue_free()
	menu = null
	if game != null and is_instance_valid(game):
		game.queue_free()        # (a new game straight after another: the old one goes)
	lobby_box = null
	game = preload("res://scripts/game.gd").new()
	add_child(game)
	game.setup(seed_value)
	game.quit_requested.connect(_back_to_menu)
	# a benchmark's mock game: filled as it starts (on every computer in it), and not recorded
	var bench_level := str(Net.settings.get("bench", ""))
	if bench_level != "":
		game.rec = null
		Benchmark.fill(game.sim, bench_level)


## Watch a recorded match (Replay.load_file). Used by tests/replay.tscn.
func start_replay(rep: Dictionary) -> void:
	Net.settings = rep.settings.duplicate(true)
	Net.players = rep.players.duplicate(true)
	if menu:
		menu.queue_free()
		menu = null
	lobby_box = null
	game = preload("res://scripts/game.gd").new()
	add_child(game)
	game.setup(0, rep)
	game.quit_requested.connect(_back_to_menu)


## The second copy of the game in the benchmark's two-computer game (started by scripts/benchmark.gd
## with --bench-client, no window): joins the game hosted on this PC, plays along, and closes when the
## host leaves (or after ten minutes, whatever happens).
func _bench_client() -> void:
	AudioServer.set_bus_mute(0, true)
	Net.connection_lost.connect(func(_reason): get_tree().quit())
	Net.peer_left.connect(func(_peer): get_tree().quit())
	get_tree().create_timer(600.0).timeout.connect(func(): get_tree().quit())
	await get_tree().create_timer(0.3).timeout
	if Net.join("127.0.0.1", "Second copy") != OK:
		get_tree().quit()


## The benchmark run from the command line, with no one at the keyboard: the game starts, runs it,
## saves the report and closes. (For testing a build on a PC from afar.)
##   BronzeDawn.exe -- --bench=all|small|medium|large|extreme [--bench-full] [--bench-secs=5]
##       [--bench-out=<file to save the report to as well>] [--set=key=value,key=value]
## --set changes settings for this run only (nothing is saved): --set=multi_core=true
func _auto_bench() -> void:
	var which := ""
	var full := false
	var secs := 5.0
	var out := ""
	var changes := ""
	var pin := false
	var probe := false
	for a in OS.get_cmdline_user_args():
		if a == "--core-probe":
			probe = true
		elif a == "--affinity=fast":
			pin = true
		elif a.begins_with("--bench="):
			which = a.get_slice("=", 1)
		elif a == "--bench-full":
			full = true
		elif a.begins_with("--bench-secs="):
			secs = maxf(0.2, a.get_slice("=", 1).to_float())
		elif a.begins_with("--bench-out="):
			out = a.substr(12)
		elif a.begins_with("--set="):
			changes = a.substr(6)
		elif a.begins_with("--mc-own="):
			Sim.mc_own = a.get_slice("=", 1).to_int()       # (a test: what the two cores keep apart)
		elif a.begins_with("--priority=") and OS.get_name() == "Windows":
			# (a test: does Windows give the game's threads faster cores at a higher priority?)
			var cls := a.get_slice("=", 1)
			if cls in ["High", "AboveNormal", "Normal"]:
				OS.create_process("powershell.exe", PackedStringArray(["-NoProfile", "-NonInteractive", "-Command",
					"(Get-Process -Id %d).PriorityClass = '%s'" % [OS.get_process_id(), cls]]))
	if probe:                                               # (a test: how fast is each core?)
		await get_tree().create_timer(1.0).timeout
		var text := CoreProbe.report()
		print(text)
		if out != "":
			var pf := FileAccess.open(out, FileAccess.WRITE)
			if pf != null:
				pf.store_string(text)
				pf.close()
		get_tree().quit()
		return
	if which == "":
		return
	if pin:                                                 # (a test: the game kept to the fast cores)
		print("core probe: ", CoreProbe.pin_fast())
	for kv in changes.split(",", false):
		var k := kv.get_slice("=", 0)
		if Settings.DEFAULTS.has(k):
			Settings.values[k] = str_to_var(kv.get_slice("=", 1))
	await get_tree().create_timer(1.0).timeout
	run_benchmark(which, full, secs)
	if bench == null:
		get_tree().quit(1)
		return
	bench.finished.connect(func(report: String, _path: String):
		if out != "":
			var f := FileAccess.open(out, FileAccess.WRITE)
			if f != null:
				f.store_string(report)
				f.close()
		get_tree().quit())


## The benchmark (Settings > Benchmark): mock games played by the game itself, then its report.
var bench: Benchmark
func run_benchmark(which := "all", full := false, secs := 5.0) -> void:
	if bench != null and is_instance_valid(bench):
		return
	Settings.discard_pending()
	bench = Benchmark.new(self, which, full, secs)
	bench.finished.connect(_show_benchmark)
	add_child(bench)


var bench_report: Node
func _show_benchmark(report: String, path: String) -> void:
	bench = null
	var layer := CanvasLayer.new()
	layer.layer = 110
	add_child(layer)
	bench_report = layer
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(shade)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_style())
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 60
	panel.offset_right = -60
	panel.offset_top = 40
	panel.offset_bottom = -40
	panel.theme = UITheme.get_theme()
	layer.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(UITheme.title("BENCHMARK REPORT", 26))
	var where := Label.new()
	where.text = "Saved to " + path
	where.add_theme_font_size_override("font_size", 13)
	where.add_theme_color_override("font_color", UITheme.MUTED)
	where.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	v.add_child(where)
	var text := TextEdit.new()
	text.text = report
	text.editable = false
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("font_size", 13)
	v.add_child(text)
	(func(): text.scroll_vertical = text.get_line_count()).call_deferred()      # (the summary is at the end)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	var copy := Button.new()
	copy.text = "Copy report"
	copy.pressed.connect(func():
		DisplayServer.clipboard_set(report)
		copy.text = "Copied")
	row.add_child(copy)
	var open := Button.new()
	open.text = "Open folder"
	open.pressed.connect(func(): OS.shell_open(path.get_base_dir()))
	row.add_child(open)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(layer.queue_free)
	row.add_child(close)


func _back_to_menu() -> void:
	Net.leave()
	if game:
		game.queue_free()
		game = null
	_build_menu()
