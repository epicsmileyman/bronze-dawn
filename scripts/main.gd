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
var backdrop: Control            # the town behind the menus (menu_bg.gd)
var preview: TextureRect
var preview_note: Label
var reroll_btn: Button
var seed_edit: LineEdit
var menu_scroll: ScrollContainer
var settings_scroll: ScrollContainer
var _preview_key := ""
var civ_pick: OptionButton
var civ_desc: Label
var start_btn: Button
var status_label: Label
var civ_ids: Array = []
var ai_button: Button
var code_box: VBoxContainer
var main_panel: PanelContainer
var players_scroll: ScrollContainer
var home_box: MarginContainer
var join_window: PanelContainer   # Multiplayer: host or join
var multi_btn: Button
var version_line: Label
var lobby_frame: CenterContainer
var lobby_window: PanelContainer
var lobby_titles: Array = []      # its heading in single player, and online
var lobby_foot: HBoxContainer
var civ_row: Control
var status_home: MarginContainer
var mods_label: Label
var mods_home: Node
var mods_lobby: Node
var settings_panel: SettingsPanel
var update_btn: Button
var version_notice: PanelContainer
var version_text: Label
var version_update: Button

const COLUMN := 360               # width of the home screen's column of buttons
const SIDE := 440                 # ... and of the lobby's map and rules
const SEAT_HIGH := 44             # a player's row in the lobby
const SEAT_COLUMNS := [["", 60], ["Player", 90], ["Civilization", 128], ["Team", 104], ["Level", 144]]   # name, width


func _ready() -> void:
	get_window().title = "Bronze Dawn v%s" % Updater.current()
	get_tree().root.theme = UITheme.get_theme()
	UITheme.apply_cursor()
	Net.game_started.connect(_on_game_started)
	Net.lobby_changed.connect(_refresh_lobby)
	Net.status.connect(func(m): if status_label and is_instance_valid(status_label): _say(m))
	Net.codes_changed.connect(_refresh_codes)
	Net.version_mismatch.connect(_on_version_mismatch)
	Net.connection_lost.connect(func(reason):
		if game:
			_back_to_menu()
			_say(reason))
	_build_menu()
	if "--bench-client" in OS.get_cmdline_user_args():
		_bench_client()
	_auto_bench()


func _build_menu() -> void:
	menu = Control.new()
	menu.theme = UITheme.get_theme()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(menu)
	backdrop = preload("res://scripts/ui/menu_bg.gd").new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(backdrop)
	# everything sits in a scroll box: on a short or narrow screen it can still be scrolled to, instead of
	# its buttons being cut off at the edges
	menu_scroll = _full_scroll()
	main_panel = PanelContainer.new()
	main_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	menu_scroll.add_child(main_panel)
	_build_home()
	_build_lobby()

	settings_scroll = _full_scroll()
	settings_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	settings_panel = SettingsPanel.new()
	settings_panel.benchmark_requested.connect(run_benchmark)
	settings_panel.visible = false
	settings_panel.closed.connect(func(): show_settings(false))
	_centre_in(settings_scroll).add_child(settings_panel)

	# what's going on (joining, a wrong code...): along the bottom of the home screen, or in the lobby's last row
	status_home = MarginContainer.new()
	status_home.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	status_home.grow_vertical = Control.GROW_DIRECTION_BEGIN
	status_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_home.add_theme_constant_override("margin_left", 48 + COLUMN + 40)
	status_home.add_theme_constant_override("margin_right", 48)
	status_home.add_theme_constant_override("margin_bottom", 28)
	menu.add_child(status_home)
	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_label.add_theme_stylebox_override("normal", UITheme.plaque())
	status_home.add_child(status_label)
	_say("")
	_build_version_notice()
	menu.resized.connect(_fit_lobby)
	_refresh_lobby()


func _full_scroll() -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.set_anchors_preset(Control.PRESET_FULL_RECT)
	sc.name = "MenuScroll"
	menu.add_child(sc)
	return sc


## A box that keeps what's put in it in the middle of `parent`.
func _centre_in(parent: Control) -> CenterContainer:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


## The line that says what's going on; without a text its strip is gone too.
func _say(text: String) -> void:
	status_label.text = text
	status_label.visible = text != ""


func _column(sep: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


## The first screen: our title and a column of clay tablets on the left, the town on the right; Multiplayer
## opens its window beside the column.
func _build_home() -> void:
	home_box = MarginContainer.new()
	home_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home_box.add_theme_constant_override("margin_left", 48)
	for side in ["top", "bottom", "right"]:
		home_box.add_theme_constant_override("margin_" + side, 14)
	main_panel.add_child(home_box)
	var across := HBoxContainer.new()
	across.add_theme_constant_override("separation", 40)
	across.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home_box.add_child(across)
	var v := _column(8)
	v.custom_minimum_size = Vector2(COLUMN, 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	across.add_child(v)
	v.add_child(MenuKit.picture(load(UITheme.UI + "menu_logo.png"), Vector2(COLUMN, 216)))
	var sub := MenuKit.small("a moddable Bronze Age RTS", 14)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)

	var named := MenuKit.option_row(v, "Your name", "one")
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Your name"
	name_edit.text = Settings.player_name if Settings.player_name != "" else "Player%d" % (randi() % 100)
	name_edit.custom_minimum_size = Vector2(190, 0)
	name_edit.text_changed.connect(func(t): Settings.player_name = t; Settings.save_settings())
	named.add_child(name_edit)
	# shown when the startup check finds a newer version on GitHub
	update_btn = MenuKit.slab_button("", "renew", 48, 14)
	MenuKit.light(update_btn, true)
	update_btn.visible = false
	update_btn.pressed.connect(func():
		show_settings(true)
		settings_panel.show_tab("Updates"))
	v.add_child(update_btn)
	if not Updater.changed.is_connected(_on_updater):     # (the menu is rebuilt when the interface size changes)
		Updater.changed.connect(_on_updater)
	if bool(Settings.get_v("update_check")) and not Updater.checked_once and Updater.repo() != "" \
			and OS.get_environment("BD_TEST") == "" and not OS.has_feature("editor"):
		Updater.check()
	for entry in [["Single Player", "one", func(): Net.single_player(name_edit.text)],
			["Multiplayer", "many", func(): _show_join(not join_window.visible)],
			["Settings", "wheel", func(): show_settings(true)], ["Quit", "gate", func(): get_tree().quit()]]:
		var b := MenuKit.slab_button(entry[0], entry[1])
		b.pressed.connect(entry[2])
		v.add_child(b)
		if entry[0] == "Multiplayer":
			multi_btn = b
	version_line = MenuKit.small("Version %s" % Updater.current(), 13, UITheme.TEXT)
	v.add_child(version_line)
	mods_label = MenuKit.small(_mods_text(), 12)
	mods_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mods_label.custom_minimum_size = Vector2(COLUMN, 0)
	v.add_child(mods_label)
	mods_home = v
	_build_join(across)


func _mods_text() -> String:
	var names := []
	for m in Mods.loaded_mods:
		names.append("%s %s" % [m.name, m.version])
	var text := "Mods: %s\nMod hash: %s  (must match your friends')" % [", ".join(names), Mods.content_hash]
	if Mods.errors.size() > 0:
		text += "\nMod errors: " + "; ".join(Mods.errors)
	return text


## The Multiplayer window: open a lobby of your own, or join one with its code.
func _build_join(across: Control) -> void:
	join_window = PanelContainer.new()
	join_window.add_theme_stylebox_override("panel", UITheme.stone_panel())
	join_window.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	join_window.visible = false
	across.add_child(join_window)
	var v := _column(10)
	v.custom_minimum_size = Vector2(470, 0)
	join_window.add_child(v)
	v.add_child(UITheme.trim())
	v.add_child(UITheme.heading("MULTIPLAYER", 22))
	v.add_child(_section("Host a game"))
	v.add_child(_wrapped("Opens a lobby on this PC and gives you a code to send to your friends."))
	var hostb := MenuKit.slab_button("Open Lobby", "gate")
	hostb.pressed.connect(func(): Net.host(name_edit.text))
	v.add_child(hostb)
	v.add_child(_section("Join a game"))
	v.add_child(_wrapped("Paste the code the host sent you."))
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "Paste a lobby code (e.g. K7QM-3XPA-9TRD)"
	ip_edit.text = Settings.last_code
	ip_edit.text_submitted.connect(func(_t): _join())
	v.add_child(ip_edit)
	var joinb := MenuKit.slab_button("Join Lobby", "many")
	joinb.pressed.connect(_join)
	v.add_child(joinb)


func _show_join(on: bool) -> void:
	join_window.visible = on
	MenuKit.light(multi_btn, on)


func _wrapped(text: String) -> Label:
	var l := MenuKit.small(text, 14)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## The lobby: who plays on the left, the map and the match's rules on the right, Start at the bottom right.
func _build_lobby() -> void:
	lobby_frame = _centre_in(main_panel)
	var window := PanelContainer.new()
	window.add_theme_stylebox_override("panel", UITheme.stone_panel())
	lobby_frame.add_child(window)
	lobby_window = window
	lobby_box = _column(8)
	window.add_child(lobby_box)
	lobby_box.add_child(UITheme.trim())
	lobby_titles = [UITheme.heading("SINGLE PLAYER", 22), UITheme.heading("MULTIPLAYER LOBBY", 22)]
	for t in lobby_titles:
		lobby_box.add_child(t)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lobby_box.add_child(cols)
	var left := _column(6)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)
	_build_seats(left)
	# (on the smallest screens the rules scroll)
	var side := ScrollContainer.new()
	side.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.custom_minimum_size = Vector2(SIDE, 0)
	cols.add_child(side)
	var right := _column(5)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_child(right)
	_build_rules(right)

	lobby_foot = HBoxContainer.new()
	lobby_foot.add_theme_constant_override("separation", 16)
	lobby_box.add_child(lobby_foot)
	var leaveb := MenuKit.slab_button("Leave Lobby", "back", 52, 16)
	leaveb.size_flags_horizontal = Control.SIZE_FILL
	leaveb.pressed.connect(func(): Net.leave())
	lobby_foot.add_child(leaveb)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_foot.add_child(gap)
	start_btn = MenuKit.slab_button("Start Game", "sword", 52, 24)
	MenuKit.light(start_btn, true)
	start_btn.size_flags_horizontal = Control.SIZE_FILL
	start_btn.custom_minimum_size.x = SIDE
	start_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	start_btn.pressed.connect(func(): Net.start_game())
	lobby_foot.add_child(start_btn)


## The lobby window fills the screen, up to a size where the rows would only get longer.
func _fit_lobby() -> void:
	if lobby_window != null and is_instance_valid(lobby_window):
		lobby_window.custom_minimum_size = Vector2(minf(menu.size.x - 24, 1380), minf(menu.size.y - 20, 800))


## Left part of the lobby: the players' rows, adding computers, the codes for friends.
func _build_seats(left: VBoxContainer) -> void:
	left.add_child(_section("Players"))
	var heads := HBoxContainer.new()
	heads.add_theme_constant_override("separation", 8)
	left.add_child(heads)
	for h in SEAT_COLUMNS:
		var l := MenuKit.small(h[0], 12)
		l.custom_minimum_size = Vector2(h[1], 0)
		if h[0] == "Player":
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		heads.add_child(l)
	players_box = _column(4)
	players_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	players_scroll = ScrollContainer.new()
	players_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	players_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	players_scroll.custom_minimum_size = Vector2(0, 3 * SEAT_HIGH)
	players_scroll.add_child(players_box)
	left.add_child(players_scroll)
	ai_button = Button.new()
	ai_button.text = "+ Add Computer Opponent"
	ai_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	ai_button.pressed.connect(func(): Net.add_ai())
	left.add_child(ai_button)
	var h3 := MenuKit.option_row(left, "Your civilization", "column")
	civ_row = h3.get_parent()
	civ_pick = OptionButton.new()
	civ_ids = Mods.data.civs.keys()
	for c in civ_ids:
		civ_pick.add_item(Mods.data.civs[c].get("name", c))
	civ_pick.item_selected.connect(func(i): Net.set_civ(civ_ids[i]))
	h3.add_child(civ_pick)
	code_box = _column(4)
	left.add_child(code_box)
	civ_desc = _wrapped("")
	civ_desc.add_theme_color_override("font_color", UITheme.TEXT)
	left.add_child(civ_desc)
	mods_lobby = left


## Right part of the lobby: the map with its preview, then one strip for each rule of the match.
func _build_rules(right: VBoxContainer) -> void:
	right.add_child(_section("Map"))
	setting_pickers = {}
	var map_row := HBoxContainer.new()
	map_row.add_theme_constant_override("separation", 8)
	right.add_child(map_row)
	var pframe := PanelContainer.new()
	pframe.add_theme_stylebox_override("panel", UITheme.inset())
	map_row.add_child(pframe)
	preview = TextureRect.new()
	preview.custom_minimum_size = Vector2(208, 104)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS     # (a big map made small)
	pframe.add_child(preview)
	var kind := _column(4)
	kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kind.alignment = BoxContainer.ALIGNMENT_CENTER
	map_row.add_child(kind)
	_picker(_sign_row(kind, "land", "Environment"), "map", Sim.MAP_TYPES)
	_picker(_sign_row(kind, "size", "Map size"), "size", {"small": "Small (2)", "medium": "Medium (2-4)", "large": "Large (4-6)", "huge": "Huge (6-8)"})
	preview_note = MenuKit.small("", 12)
	preview_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kind.add_child(preview_note)
	# the map's seed: shown so a map you like can be played again (type it back in: same seed, same
	# environment, size and number of players = the same map). Only the host can change it.
	var seedrow := MenuKit.option_row(right, "Seed", "seed")
	seed_edit = LineEdit.new()
	seed_edit.custom_minimum_size = Vector2(118, 0)
	seed_edit.max_length = 10
	seed_edit.tooltip_text = UITheme.tip("This map's seed. The same seed with the same environment, map size and number of players makes the same map: type one in and press Enter to play a map again.")
	seed_edit.text_submitted.connect(func(_t): _apply_seed())
	seed_edit.focus_exited.connect(_apply_seed)
	seedrow.add_child(seed_edit)
	var copyb := Button.new()
	copyb.text = "Copy"
	copyb.tooltip_text = "Copy the seed"
	copyb.pressed.connect(func():
		DisplayServer.clipboard_set(str(Net.settings.get("seed", "")))
		_say("Seed %s copied." % str(Net.settings.get("seed", ""))))
	seedrow.add_child(copyb)
	reroll_btn = Button.new()
	reroll_btn.text = "New Map"
	reroll_btn.tooltip_text = "Reroll: a new random seed, same environment"
	reroll_btn.pressed.connect(func(): Net.reroll_map())
	seedrow.add_child(reroll_btn)

	right.add_child(_section("Match rules"))
	for r in [["Resources", "ore", "resources", {"scarce": "Scarce", "normal": "Normal", "rich": "Rich", "very_rich": "Very rich"}],
			["Stockpile", "jar", "start_res", {"low": "Low", "standard": "Standard", "high": "High", "very_high": "Very high"}],
			["Seasons", "seasons", "seasons", {"1": "Every 1 min", "5": "Every 5 min", "10": "Every 10 min", "20": "Every 20 min", "off": "Off"}],
			["Disasters", "storm", "disasters", {"off": "Off", "on": "On (%d%% a season)" % int(Mods.data.game.disasters.chance)}],
			["Fog of war", "eye", "fog", {"explored": "Explored stays visible", "sight": "Enemies only in sight"}],
			["Population", "people", "pop_limit", {"150": "150 each", "300": "300 each", "500": "500 each", "1000": "1000 each"}],
			["Slavery", "chain", "slavery", {"off": "Off", "on": "On: Slavers capture villagers"}]]:
		_picker(MenuKit.option_row(right, r[0], r[1]), r[2], r[3])
	var slavery: OptionButton = setting_pickers["slavery"]
	hidden_rows = [slavery.get_parent().get_parent(), slavery]      # (its strip and its picker)
	slavery.tooltip_text = UITheme.tip("Barracks train Slavers. A villager a Slaver beats below 40% health becomes its slave:\nworks like a villager, needs no house or food (walks 20% slower), can't fight, and dies in a blizzard.")
	for nd in hidden_rows:
		nd.visible = false


## A sign beside its picker, without a name of its own (that's in the tooltip).
func _sign_row(parent: Control, icon: String, tip: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var s := MenuKit.sign(icon, true)
	s.mouse_filter = Control.MOUSE_FILTER_STOP
	s.tooltip_text = tip
	row.add_child(s)
	return row


## The host typed a seed: use it (digits only; anything else puts the current one back).
func _apply_seed() -> void:
	if seed_edit == null or not Net.is_host():
		return
	var t := seed_edit.text.strip_edges()
	if t.is_valid_int() and int(t) >= 0 and int(t) != int(Net.settings.get("seed", -1)):
		Net.set_setting("seed", int(t) % 2147483647)
		_say("Map seed set to %d." % int(t))
	seed_edit.text = str(Net.settings.get("seed", ""))


func _section(text: String) -> Label:
	var l := UITheme.title(text.to_upper(), 15)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return l


## The red notice for a player whose game is out of date (shown in the lobby or on the menu).
func _build_version_notice() -> void:
	version_notice = PanelContainer.new()
	version_notice.visible = false
	version_notice.add_theme_stylebox_override("panel", UITheme.stone_panel())
	var col := _column(10)
	version_notice.add_child(col)
	col.add_child(UITheme.trim(Color8(170, 44, 30)))
	col.add_child(UITheme.title("Your game version doesn't match", 20, Color8(244, 150, 120)))
	version_text = Label.new()
	version_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	version_text.custom_minimum_size = Vector2(440, 0)
	version_text.add_theme_color_override("font_color", UITheme.TEXT)
	col.add_child(version_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	version_update = MenuKit.slab_button("Update the game", "renew", 48, 16)
	version_update.pressed.connect(func():
		version_notice.visible = false
		show_settings(true)
		settings_panel.show_tab("Updates")
		if not Updater.busy() and Updater.state != Updater.DOWNLOADED:
			Updater.check())
	row.add_child(version_update)
	var ok := MenuKit.slab_button("Dismiss", "", 48, 16)
	ok.size_flags_horizontal = Control.SIZE_FILL
	ok.pressed.connect(func(): version_notice.visible = false)
	row.add_child(ok)
	_centre_in(menu).add_child(version_notice)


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
	update_btn.text = "Update to v%s is ready" % Updater.latest


func _join() -> void:
	Settings.last_code = ip_edit.text.strip_edges()
	Settings.save_settings()
	Net.join(ip_edit.text.strip_edges(), name_edit.text)


func show_settings(on: bool) -> void:
	main_panel.visible = not on
	settings_panel.visible = on
	settings_scroll.mouse_filter = Control.MOUSE_FILTER_PASS if on else Control.MOUSE_FILTER_IGNORE
	menu_scroll.visible = not on
	status_home.visible = not on
	backdrop.calm = on or Net.players.size() > 0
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
	ob.custom_minimum_size = Vector2(SEAT_COLUMNS[3][1], 0)
	ob.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ob.tooltip_text = UITheme.tip("Players on the same team are allies: they can't attack each other and win together.")
	ob.item_selected.connect(func(i): Net.set_team(pid, i))
	return ob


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


## The colour tablet at the start of a lobby row, in the player's colour.
## Click your own (or, as host, a computer's) to change it.
func _color_button(pid: int, host: bool) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(SEAT_COLUMNS[0][1], 34)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var col := Net.color_of(pid)
	var editable := pid == Net.my_id() or (host and pid < 0)
	var looks := {"normal": ["slab_normal", col], "hover": ["slab_hover", col.lightened(0.15)], "pressed": ["slab_pressed", col.darkened(0.1)],
		"hover_pressed": ["slab_pressed", col.darkened(0.1)], "disabled": ["slab_normal", col.darkened(0.15)]}
	for st in looks:
		var sb := StyleBoxTexture.new()
		sb.texture = _grey_button_tex(looks[st][0])
		sb.set_texture_margin_all(16)
		sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
		var c: Color = looks[st][1]
		sb.modulate_color = Color(c.r * 1.25, c.g * 1.25, c.b * 1.25)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	# the same little drop-down arrow as the team picker
	var th := UITheme.get_theme()
	var arrow: Texture2D = th.get_icon("arrow", "OptionButton") if th.has_icon("arrow", "OptionButton") else ThemeDB.get_default_theme().get_icon("arrow", "OptionButton")
	if arrow != null and editable:
		var tr := TextureRect.new()
		tr.texture = arrow
		tr.modulate = Color8(30, 18, 10) if col.get_luminance() > 0.55 else Color8(252, 244, 228)
		tr.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		b.add_child(tr)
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
	code_box.add_child(_section("Invite friends"))
	for r in rows:
		var h := MenuKit.strip(code_box)
		var l := Label.new()
		l.text = r[0] + ":"
		l.custom_minimum_size = Vector2(180, 0)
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
		b.pressed.connect(func(): DisplayServer.clipboard_set(code); _say("Copied " + code))
		h.add_child(b)
	var note := _wrapped("")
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
			var wl := _wrapped(w[0])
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


## The hidden menu: Ctrl+Shift+H in the lobby (host) shows or hides the Slavery option. Esc closes the Multiplayer window.
func _unhandled_key_input(ev: InputEvent) -> void:
	if menu != null and ev.is_action_pressed("ui_cancel") and home_box.is_visible_in_tree() and join_window.visible:
		_show_join(false)
		get_viewport().set_input_as_handled()
		return
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_H and ev.ctrl_pressed and ev.shift_pressed \
			and Net.players.size() > 0 and Net.is_host():
		hidden_open = not hidden_open
		_refresh_lobby()
		get_viewport().set_input_as_handled()


## The drop-down for one of the match's settings, at the end of its row.
func _picker(row: HBoxContainer, key: String, options: Dictionary) -> void:
	var ob := OptionButton.new()
	ob.clip_text = true
	ob.fit_to_longest_item = false
	ob.custom_minimum_size = Vector2(232, 0) if row.get_parent() is PanelContainer else Vector2(150, 0)
	ob.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not row.get_parent() is PanelContainer:
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var keys: Array = options.keys()
	for k in keys:
		ob.add_item(options[k])
	ob.item_selected.connect(func(i): Net.set_setting(key, keys[i]))
	ob.set_meta("keys", keys)
	row.add_child(ob)
	setting_pickers[key] = ob


func _refresh_lobby() -> void:
	if lobby_box == null or not is_instance_valid(lobby_box):
		return
	var in_lobby := Net.players.size() > 0
	lobby_box.visible = in_lobby
	lobby_frame.visible = in_lobby
	home_box.visible = not in_lobby
	lobby_titles[0].visible = not Net.online
	lobby_titles[1].visible = Net.online
	backdrop.calm = in_lobby or settings_panel.visible
	_fit_lobby()
	# the mods line and the status line are on whichever of the two screens is up
	var mods_parent: Node = mods_lobby if in_lobby else mods_home
	if mods_label.get_parent() != mods_parent:
		mods_label.reparent(mods_parent)
	var status_parent: Node = lobby_foot if in_lobby else status_home
	if status_label.get_parent() != status_parent:
		status_label.reparent(status_parent)
		if in_lobby:
			lobby_foot.move_child(status_label, 1)       # (between Leave and Start)
	var host := Net.is_host()

	for c in players_box.get_children():
		c.queue_free()
	var ids: Array = Net.players.keys()
	ids.sort_custom(Net.slot_order)
	for pid in ids:
		_seat(pid, host)
	# a few empty places, so it shows that more can join
	for i in range(ids.size(), 4 if Net.online else 6):
		var row := MenuKit.strip(players_box, SEAT_HIGH - 4)
		row.get_parent().modulate.a = 0.55
		var l := MenuKit.small("Empty place", 14)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(l)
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
	ai_button.visible = host
	_refresh_codes()
	_update_preview()

	var start_civ: String = str(Mods.data.game.get("start_civ", ""))
	if Mods.data.civs.has(start_civ):
		civ_row.visible = false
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


## One player's row in the lobby: colour, name, civilization, team, and a computer's level.
func _seat(pid: int, host: bool) -> void:
	var p: Dictionary = Net.players[pid]
	var row := MenuKit.strip(players_box, SEAT_HIGH - 4)
	row.add_child(_color_button(pid, host))
	var nl := Label.new()
	nl.text = "%s%s" % [p.name, "  (host)" if pid == 1 and Net.online else ("  (you)" if pid == Net.my_id() else "")]
	nl.add_theme_color_override("font_color", Net.color_of(pid).lightened(0.3))
	nl.add_theme_font_override("font", UITheme.bold_font())
	nl.custom_minimum_size = Vector2(SEAT_COLUMNS[1][1], 0)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.clip_text = true
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(nl)
	var start_civ: String = str(Mods.data.game.get("start_civ", ""))
	var civ: Dictionary = Mods.data.civs.get(start_civ if Mods.data.civs.has(start_civ) else p.civ, {})
	var cb := HBoxContainer.new()
	cb.custom_minimum_size = Vector2(SEAT_COLUMNS[2][1], 0)
	row.add_child(cb)
	if civ.has("icon"):
		cb.add_child(MenuKit.picture(Mods.tex(civ.icon), Vector2(28, 28)))
	cb.add_child(MenuKit.small(civ.get("name", ""), 15, UITheme.TEXT))
	row.add_child(_team_picker(pid, host))
	var last := HBoxContainer.new()
	last.custom_minimum_size = Vector2(SEAT_COLUMNS[4][1], 0)
	row.add_child(last)
	if pid > 0:
		last.add_child(MenuKit.small("Player", 15, UITheme.TEXT))
		return
	var diffs := ["easy", "normal", "hard"]
	if not host:
		last.add_child(MenuKit.small("Computer - " + str(p.get("difficulty", "normal")).capitalize(), 15, UITheme.TEXT))
		return
	var dob := OptionButton.new()
	for d in diffs:
		dob.add_item(d.capitalize())
	dob.select(maxi(0, diffs.find(str(p.get("difficulty", "normal")))))
	dob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dob.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dob.item_selected.connect(func(k): Net.set_ai_difficulty(pid, diffs[k]))
	last.add_child(dob)
	var rm := Button.new()
	rm.text = "X"
	rm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rm.tooltip_text = "Remove this computer player"
	rm.pressed.connect(func(): Net.remove_ai(pid))
	last.add_child(rm)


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
	for k in 4:
		cols[k] = preload("res://scripts/game/land_look.gd").map_tone(sim.map_type, k, cols[k])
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
	img.generate_mipmaps()
	preview.texture = ImageTexture.create_from_image(img)
	preview_note.text = "%dx%d tiles" % [n, n]
	if Net.settings.get("map") == "random":
		preview_note.text = "%s, %s" % [Sim.MAP_TYPES.get(sim.map_type, sim.map_type), preview_note.text]


func _on_game_started(seed_value: int) -> void:
	_open_game(seed_value)
	# a benchmark's mock game: filled as it starts (on every computer in it), and not recorded
	var bench_level := str(Net.settings.get("bench", ""))
	if bench_level != "":
		game.rec = null
		Benchmark.fill(game.sim, bench_level)


## Watch a recorded match (Replay.load_file). Used by tests/manual/replay.tscn.
func start_replay(rep: Dictionary) -> void:
	Net.settings = rep.settings.duplicate(true)
	Net.players = rep.players.duplicate(true)
	_open_game(0, rep)


## From the menu into a game (`rep`: a recording to play back).
func _open_game(seed_value: int, rep := {}) -> void:
	if menu != null:
		menu.queue_free()
	menu = null
	if game != null and is_instance_valid(game):
		game.queue_free()        # (a new game straight after another: the old one goes)
	lobby_box = null
	game = preload("res://scripts/game/game.gd").new()
	add_child(game)
	game.setup(seed_value, rep)
	game.quit_requested.connect(_back_to_menu)


## The second copy of the game in the benchmark's two-computer game (started by scripts/bench/benchmark.gd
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
##       [--bench-shots=<folder for a picture of each view>] [--bench-back (window not kept on top and focused)]
## --set changes settings for this run only (nothing is saved): --set=multi_core=true
func _auto_bench() -> void:
	var which := ""
	var full := false
	var secs := 5.0
	var out := ""
	var changes := ""
	var probe := false
	for a in OS.get_cmdline_user_args():
		if a == "--core-probe":
			probe = true
		elif a.begins_with("--bench="):
			which = a.get_slice("=", 1)
		elif a == "--bench-full":
			full = true
		elif a.begins_with("--bench-secs="):
			secs = maxf(0.2, a.get_slice("=", 1).to_float())
		elif a.begins_with("--bench-shots="):
			Benchmark.shots_dir = a.substr(14)
		elif a == "--bench-back":
			Benchmark.front = false
		elif a.begins_with("--bench-out="):
			out = a.substr(12)
		elif a.begins_with("--set="):
			changes = a.substr(6)
	if probe:                                               # (a test: how fast is each core?)
		await get_tree().create_timer(1.0).timeout
		var text := CoreProbe.report()
		print(text)
		_save_text(out, text)
		get_tree().quit()
		return
	if which == "":
		return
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
		_save_text(out, report)
		get_tree().quit())


func _save_text(path: String, text: String) -> void:
	if path == "":
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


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
	panel.add_theme_stylebox_override("panel", UITheme.stone_panel())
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
	v.add_child(UITheme.trim())
	v.add_child(UITheme.heading("BENCHMARK REPORT", 22))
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
