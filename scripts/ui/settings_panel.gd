class_name SettingsPanel
extends PanelContainer
## The tabbed settings window: Graphics, Audio, Controls, Gameplay, Updates.
## Used on the main menu and from the in-game menu. Changes wait until Apply (Settings.pending); leaving
## with changes not applied asks whether to apply or discard them.

signal closed

const TABS := ["Graphics", "Audio", "Controls", "Gameplay", "Updates", "Benchmark"]
signal benchmark_requested(which: String, full: bool)
const TAB_KEYS := {
	"Graphics": ["window_mode", "resolution", "vsync", "multi_core", "fps_cap", "ui_scale", "ui_auto", "brightness", "show_fps", "unit_animations", "blood",
		"quality", "weather", "ground_details", "chimney_smoke", "detail_level", "minimap_rate", "bg_fps",
		"shadow_quality", "post_quality", "fx_quality", "ground_style", "scenery", "pixel_filter", "smooth_fog", "season_colors", "contrast", "saturation", "vignette"],
	"Audio": ["vol_master", "vol_music", "vol_effects", "vol_ui", "mute_unfocused", "combat_sounds", "work_sounds"],
	"Controls": ["scroll_speed", "edge_scroll", "zoom_speed", "invert_zoom", "default_zoom", "keys"],
	"Gameplay": ["always_show_health", "show_progress_bars", "show_hints", "hover_info", "view_rotation", "attack_alerts", "idle_alerts",
		"message_time", "game_speed", "pause_in_menu", "confirm_resign", "shortage_alerts"],
	"Updates": ["update_repo", "update_check"],
}

var in_game := false
var tab_buttons: Dictionary = {}
var pages: Dictionary = {}
var current := "Graphics"
var _capturing := ""            # action waiting for a key press
var _key_buttons: Dictionary = {}
var _page_box: Control
var apply_btn: Button
var _pending_label: Label
var _bottom: HBoxContainer
var _leave_row: HBoxContainer
# the Updates tab's live parts (rebuilt with the pages; refreshed whenever the updater moves on)
var _up := {}
var _reset_btn: Button
var bench_go: Button           # the Benchmark tab's Run button and level picker
var bench_pick: OptionButton
var bench_kind: OptionButton       # Quick / Full


func _init(from_game := false) -> void:
	in_game = from_game


func _ready() -> void:
	add_theme_stylebox_override("panel", UITheme.panel_style())
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size = Vector2(640, 0)
	add_child(v)
	v.add_child(UITheme.title("SETTINGS", 30))
	v.add_child(UITheme.band())

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	v.add_child(tabs)
	for name in TABS:
		var b := Button.new()
		b.text = name
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(show_tab.bind(name))
		tabs.add_child(b)
		tab_buttons[name] = b

	_page_box = PanelContainer.new()
	var inner := StyleBoxFlat.new()
	inner.bg_color = Color8(40, 27, 18, 150)     # a shade darker than the marble round it
	inner.border_color = Color8(196, 150, 62)
	inner.set_border_width_all(2)
	inner.set_content_margin_all(14)
	_page_box.add_theme_stylebox_override("panel", inner)
	_page_box.custom_minimum_size = Vector2(0, 410)
	v.add_child(_page_box)
	_build_pages()

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	v.add_child(bottom)
	_bottom = bottom
	var reset := Button.new()
	reset.text = "Reset this tab"
	reset.tooltip_text = "Puts this tab back to how the game came (press Apply to keep it)."
	reset.pressed.connect(func():
		Settings.stage_reset(TAB_KEYS.get(current, []))
		_build_pages()
		show_tab(current))
	bottom.add_child(reset)
	_reset_btn = reset
	_pending_label = _muted("")
	_pending_label.custom_minimum_size = Vector2(0, 0)
	_pending_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pending_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bottom.add_child(_pending_label)
	apply_btn = Button.new()
	apply_btn.text = "Apply"
	apply_btn.custom_minimum_size = Vector2(120, 0)
	apply_btn.pressed.connect(apply_changes)
	bottom.add_child(apply_btn)
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(120, 0)
	back.pressed.connect(close)
	bottom.add_child(back)
	# leaving with changes not applied: apply them, throw them away, or stay
	_leave_row = HBoxContainer.new()
	_leave_row.add_theme_constant_override("separation", 8)
	_leave_row.visible = false
	v.add_child(_leave_row)
	var q := Label.new()
	q.text = "Apply your changes before leaving?"
	q.add_theme_color_override("font_color", UITheme.GOLD)
	q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_leave_row.add_child(q)
	for pair in [["Apply", func(): apply_changes(); close()], ["Discard", func(): discard_changes(); close()],
			["Keep editing", func(): _show_leave(false)]]:
		var b := Button.new()
		b.text = pair[0]
		b.custom_minimum_size = Vector2(110, 0)
		b.pressed.connect(pair[1])
		_leave_row.add_child(b)
	Settings.pending_changed.connect(_refresh_apply)
	_refresh_apply()
	show_tab(current)
	Updater.changed.connect(_refresh_updates)
	# options can also change elsewhere (name box, pause key), so rebuild whenever the window opens
	visibility_changed.connect(func():
		if visible:
			_build_pages()
			show_tab(current))


## Back / Esc. With changes not applied yet, asks first.
func close() -> void:
	_capturing = ""
	if Settings.has_pending() and not _leave_row.visible:
		_show_leave(true)
		return
	Settings.discard_pending()        # (only picked-and-put-back ones can be left by now)
	_show_leave(false)
	visible = false
	closed.emit()


func apply_changes() -> void:
	var count := Settings.pending_count()
	Settings.apply_pending()
	_build_pages()
	show_tab(current)
	if count > 0:
		Sfx.play("ui_select")
		_pending_label.text = "Applied."


func discard_changes() -> void:
	Settings.discard_pending()
	_build_pages()
	show_tab(current)


func _show_leave(on: bool) -> void:
	_leave_row.visible = on
	_bottom.visible = not on


func _refresh_apply() -> void:
	if apply_btn == null:
		return
	var n := Settings.pending_count()
	apply_btn.disabled = n == 0
	apply_btn.text = "Apply (%d)" % n if n > 0 else "Apply"
	_pending_label.text = ("%d change%s not applied yet" % [n, "" if n == 1 else "s"]) if n > 0 else ""
	if n == 0 and _leave_row.visible:
		_show_leave(false)


func show_tab(name: String) -> void:
	current = name
	if _reset_btn:
		_reset_btn.visible = TAB_KEYS.has(name)       # (the Benchmark tab has no settings to put back)
	for n in pages:
		pages[n].visible = n == name
	for n in tab_buttons:
		var b: Button = tab_buttons[n]
		# the open tab is lit, the others are dimmed
		b.self_modulate = Color.WHITE if n == name else Color(0.62, 0.55, 0.48)
		b.add_theme_color_override("font_color", Color8(30, 16, 8) if n == name else Color8(70, 52, 36))


func _build_pages() -> void:
	for c in _page_box.get_children():
		c.queue_free()
	pages.clear()
	_key_buttons.clear()
	for name in TABS:
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var g := GridContainer.new()
		g.columns = 2
		g.add_theme_constant_override("h_separation", 24)
		g.add_theme_constant_override("v_separation", 9)
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var m := MarginContainer.new()
		m.add_theme_constant_override("margin_right", 16)
		m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m.add_child(g)
		sc.add_child(m)
		_page_box.add_child(sc)
		pages[name] = sc
		call("_page_" + name.to_lower(), g)


# ------------------------------------------------------------------ pages
func _page_graphics(g: GridContainer) -> void:
	_label(g, "Graphics quality", "Low is for slow PCs and older laptops: it turns off the purely-for-looks effects and draws less when zoomed out.")
	var q := OptionButton.new()
	for l in ["Low (fastest)", "Medium", "High", "Custom"]:
		q.add_item(l)
	q.select(clampi(int(Settings.peek("quality")), 0, 3))
	q.set_item_disabled(3, true)
	q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	q.tooltip_text = "Sets the options below in one go. Changing one of them yourself makes it Custom."
	q.item_selected.connect(func(i):
		Settings.stage_quality(i)
		(func():
			_build_pages()
			show_tab(current)).call_deferred())
	g.add_child(q)
	_option(g, "Shadows", "shadow_quality", ["Off", "Low", "Medium", "High"],
		"Off: none (fastest).  Low: soft shadows under people and animals.  Medium: buildings and trees cast shadows too.  High: soft, blurred shadows.")
	_option(g, "Post-processing", "post_quality", ["Off", "Low", "Medium", "High"],
		"Effects laid over the whole picture.  Off: none (fastest).  Low: film-style colour grading.  Medium: + a glow around bright things (fire, snow, water).  High: + a tilt-shift blur at the top and bottom of the screen, like a miniature model.  (Costs the most on slow graphics cards.)")
	_option(g, "Effects", "fx_quality", ["Off", "Low", "Medium", "High"],
		"How much is going on: weather, smoke, fire, disaster animations.  Off: only what you need to play.  Low: fewer particles.  Medium: + sparks and a flash when something is hit.  High: + dust kicked up by walking units, arrow trails, more particles everywhere.")
	_option(g, "Window mode", "window_mode", ["Windowed", "Fullscreen", "Borderless fullscreen"])
	var res := []
	for r in Settings.RESOLUTIONS:
		res.append("%d x %d" % [r.x, r.y])
	_option(g, "Window size", "resolution", res, "Used in windowed mode.")
	_check(g, "V-Sync", "vsync", "Locks the frame rate to your monitor to stop tearing.")
	_check(g, "Multi-core (experimental)", "multi_core", "The game's own work (units gathering, moving, fighting, the computer players) runs on a second processor core while this one draws.\nHelps most with thousands of units. The game plays exactly the same; you can turn it on or off at any time, and it is safe in multiplayer whatever the others use.")
	var caps := []
	for c in Settings.FPS_CAPS:
		caps.append("Unlimited" if c == 0 else "%d FPS" % c)
	_option(g, "Frame rate limit", "fps_cap", caps)
	_check(g, "Auto UI scale (fit window)", "ui_auto", "Sizes menus and the HUD to your window: 100% at 720p, 150% at 1080p, 200% at 1440p.")
	var row := _slider(g, "UI scale", "ui_scale", 0.5, 2.5, 0.05, "%d%%", 100.0, "", false)
	var sl: HSlider = row.get_child(0)
	var lbl: Label = row.get_child(1)
	var sync := func():
		if not is_instance_valid(sl):
			return
		var auto: bool = Settings.peek("ui_auto")
		sl.editable = not auto
		sl.modulate = Color(1, 1, 1, 0.45) if auto else Color.WHITE
		if auto:
			sl.set_value_no_signal(Settings.effective_ui_scale())
		lbl.text = "%d%%" % int(round((Settings.effective_ui_scale() if auto else sl.value) * 100))
	sync.call()
	Settings.ui_scale_changed.connect(sync)
	Settings.changed.connect(sync)
	Settings.pending_changed.connect(sync)
	row.tree_exiting.connect(func():
		Settings.ui_scale_changed.disconnect(sync)
		Settings.changed.disconnect(sync)
		Settings.pending_changed.disconnect(sync))
	_slider(g, "Brightness", "brightness", 0.6, 1.4, 0.05, "%d%%", 100.0)
	_check(g, "Show FPS counter", "show_fps")
	_check(g, "Villager work animations", "unit_animations", "Chopping, mining, building and farming animations.")
	_check(g, "Show blood", "blood", "Blood in famines, when the starving turn on each other.")
	_check(g, "Weather (falling snow, leaves)", "weather", "Snow falling in winter and leaves drifting down in autumn.")
	_check(g, "Seasonal ground details", "ground_details", "Flowers in spring, dry grass in summer, fallen leaves in autumn, snow drifts in winter.")
	_check(g, "Chimney smoke", "chimney_smoke", "Smoke curling up from heated homes in winter.")
	_option(g, "Small details", "detail_level", ["Only close up", "Normal", "Always"],
		"Carried goods, frost on cold villagers and the seasonal ground: how far out you can zoom and still see them. Fewer = faster when zoomed out.")
	_option(g, "Minimap updates", "minimap_rate", ["Once a second", "3 times a second", "10 times a second"])
	_check(g, "Slow down in background", "bg_fps", "Draws only 10 frames a second while another window is in front (saves power and heat; the game keeps playing).")
	_option(g, "Ground", "ground_style", ["Natural (blended)", "Classic tiles"],
		"Natural: grass, sand and dirt run into each other in ragged patches, lush by the water, dry far from it, worn to bare earth round buildings. Classic: the old diamond tiles (a little faster on very old graphics cards).")
	_check(g, "Scenery and wildlife", "scenery", "Rocks, bushes, grass tufts, flowers, reeds and lily pads all over the land, plus birds flying over, butterflies and fish rising. Only for looks.")
	_option(g, "Pixel look", "pixel_filter", ["Sharp pixels", "Smoothed"], "Sharp keeps the pixel art crisp; Smoothed blurs it slightly, which some find easier on the eyes at odd zoom levels.")
	_check(g, "Smooth fog edges", "smooth_fog", "Soft edges where the fog of war starts, instead of stepped diamonds.")
	_check(g, "Season colours", "season_colors", "Tints the world for the season: warm in summer, golden in autumn, cold blue in winter.")
	_slider(g, "Contrast", "contrast", 0.7, 1.4, 0.05, "%d%%", 100.0)
	_slider(g, "Colour saturation", "saturation", 0.0, 1.6, 0.05, "%d%%", 100.0)
	_check(g, "Vignette", "vignette", "Darkens the corners of the screen a little, like an old photograph.")


func _page_audio(g: GridContainer) -> void:
	_slider(g, "Master volume", "vol_master", 0.0, 1.0, 0.05, "%d%%", 100.0)
	_slider(g, "Music", "vol_music", 0.0, 1.0, 0.05, "%d%%", 100.0)
	_slider(g, "Sound effects", "vol_effects", 0.0, 1.0, 0.05, "%d%%", 100.0, "build_done")
	_slider(g, "Interface sounds", "vol_ui", 0.0, 1.0, 0.05, "%d%%", 100.0, "ui_select")
	_check(g, "Mute when the game is in the background", "mute_unfocused")
	_check(g, "Battle sounds", "combat_sounds", "Swords, arrows and falling soldiers on screen.")
	_check(g, "Work sounds", "work_sounds", "Chopping, mining and hammering on screen.")


func _page_controls(g: GridContainer) -> void:
	_slider(g, "Camera scroll speed", "scroll_speed", 0.4, 2.5, 0.1, "%.1fx")
	_check(g, "Scroll at screen edge", "edge_scroll")
	_slider(g, "Zoom speed", "zoom_speed", 0.5, 2.0, 0.1, "%.1fx")
	_check(g, "Invert mouse wheel zoom", "invert_zoom")
	_slider(g, "Starting zoom", "default_zoom", 1.0, 4.0, 0.25, "%.2fx")
	var h := UITheme.title("KEYS", 14)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	g.add_child(h)
	var hint := _muted("Click, then press the new key.")
	g.add_child(hint)
	for a in Settings.KEY_ACTIONS:
		var l := Label.new()
		l.text = Settings.KEY_ACTIONS[a][0]
		g.add_child(l)
		var b := Button.new()
		b.custom_minimum_size = Vector2(200, 0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): _start_capture(a))
		g.add_child(b)
		_key_buttons[a] = b
	_refresh_keys()
	for fixed in [["Select / command", "Left-drag / right-click"], ["Place several buildings", "Shift + click"],
			["Menu / cancel", "Esc"], ["Scroll (always)", "Arrow keys"]]:
		var l := Label.new()
		l.text = fixed[0]
		g.add_child(l)
		g.add_child(_muted(fixed[1]))


func _page_gameplay(g: GridContainer) -> void:
	var nl := Label.new()
	nl.text = "Player name"
	g.add_child(nl)
	var ne := LineEdit.new()
	ne.text = Settings.pending_name if Settings.pending_name != null else Settings.player_name
	ne.max_length = 20
	ne.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ne.text_changed.connect(func(t): Settings.stage_name(t))
	g.add_child(ne)
	_check(g, "Always show health bars", "always_show_health", "Otherwise only damaged or selected things show one.")
	_check(g, "Show construction and training bars", "show_progress_bars")
	_check(g, "Show tips for new players", "show_hints")
	_option(g, "View rotation", "view_rotation", ["Off", "Quarter turns", "Free"],
		"Turn the map to see it from another side. Quarter turns: tap %s / %s to turn it 90 degrees. Free: hold %s / %s to turn it smoothly to any angle. Off: always the usual view." % [Settings.key_name("view_left"), Settings.key_name("view_right"), Settings.key_name("view_left"), Settings.key_name("view_right")])
	_check(g, "Info card when hovering", "hover_info", "Rest the mouse on a unit, building, animal or resource in the world to see what it is and what it does.")
	_check(g, "Warn me when I'm attacked", "attack_alerts", "A horn and a message. Press the alert key to jump there.")
	_check(g, "Tell me when a villager goes idle", "idle_alerts")
	_check(g, "Tell me when the houses are full or something runs out", "shortage_alerts")
	_choice(g, "Messages stay for", "message_time", [4.0, 6.0, 10.0, 15.0], ["4 seconds", "6 seconds", "10 seconds", "15 seconds"])
	_choice(g, "Game speed (single player)", "game_speed", [0.5, 1.0, 1.5, 2.0], ["Slow", "Normal", "Fast", "Very fast"],
		"Online games always run at normal speed.")
	_check(g, "Pause while the menu is open (single player)", "pause_in_menu")
	_check(g, "Ask before resigning", "confirm_resign")


## The benchmark: mock games of growing size, played by the game itself, with a report of where the
## time goes (scripts/bench/benchmark.gd). From the title screen only.
func _page_benchmark(g: GridContainer) -> void:
	g.columns = 1
	var about := _muted("Plays mock games by itself (buildings, villagers at work, armies on the march) at four sizes, from 400 units up to the population cap of 8,000, watching each close up, at normal zoom, zoomed out and while the view turns.\n\nIt writes a report of frames a second, what each part of a frame costs and where the game's own time goes: send that file along when something runs slowly. Your graphics settings are used as they are; the frame cap and vsync are off while it runs. All four levels take about three minutes (Esc stops it).\n\nFull adds two to three minutes of extra scenes: the camera moving across the map, the full map open, every graphics setting tried in turn, a battle, a winter storm, and a two-computer game (a second copy of the game joins this one in the background; Windows may ask once to allow it on the network). Each report ends by comparing with the run before it.")
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size = Vector2(560, 0)
	g.add_child(about)
	if in_game:
		g.add_child(_muted("Run it from the title screen (not during a match)."))
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var pick := OptionButton.new()
	pick.add_item("All four levels")
	for lv in Benchmark.LEVELS:
		pick.add_item("%s only: %d units" % [lv.name, int(lv.players) * (int(lv.villagers) + int(lv.soldiers))])
	row.add_child(pick)
	var kind := OptionButton.new()
	kind.add_item("Quick")
	kind.add_item("Full (extra scenes, 2-3 minutes more)")
	kind.tooltip_text = "Full adds: the camera moving across the map, the full map open, every graphics setting tried in turn,\na battle, a winter storm, and a two-computer game (a second copy of the game joins this one in the background)."
	row.add_child(kind)
	bench_kind = kind
	var go := Button.new()
	go.text = "Run benchmark"
	go.pressed.connect(func(): benchmark_requested.emit("all" if pick.selected <= 0 else str(Benchmark.LEVELS[pick.selected - 1].id), kind.selected == 1))
	row.add_child(go)
	var folder := Button.new()
	folder.text = "Open reports folder"
	folder.pressed.connect(func():
		DirAccess.make_dir_recursive_absolute("user://benchmarks")
		OS.shell_open(ProjectSettings.globalize_path("user://benchmarks")))
	row.add_child(folder)
	g.add_child(row)
	bench_go = go
	bench_pick = pick


func _page_updates(g: GridContainer) -> void:
	_up = {}
	_label(g, "Game version")
	var ver := Label.new()
	ver.text = "v%s" % Updater.current()
	ver.add_theme_color_override("font_color", UITheme.GOLD_TEXT)
	g.add_child(ver)
	_label(g, "GitHub repository", "Where new versions come from: the owner and name of the game's GitHub page, like matt/bronze-dawn. New versions are that page's Releases.")
	var re := LineEdit.new()
	re.text = str(Settings.peek("update_repo"))
	var built_in := str(ProjectSettings.get_setting("application/config/update_repo", ""))
	re.placeholder_text = built_in if built_in != "" else "owner/name"
	re.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	re.text_changed.connect(func(t): Settings.stage("update_repo", t.strip_edges()))
	g.add_child(re)
	_check(g, "Check for updates when the game starts", "update_check")
	var chk := Button.new()
	chk.text = "Check for updates"
	chk.pressed.connect(Updater.check)
	g.add_child(chk)
	var status := _muted("")
	g.add_child(status)
	_label(g, "Download")
	var dl := _bar()
	g.add_child(dl)
	_label(g, "Install")
	var inst := _bar()
	g.add_child(inst)
	var act := Button.new()
	act.pressed.connect(func():
		if Updater.state == Updater.AVAILABLE or Updater.state == Updater.FAILED and Updater.asset_url != "":
			Updater.download()
		elif Updater.state == Updater.DOWNLOADED:
			Updater.install())
	g.add_child(act)
	var hint := _muted("")
	g.add_child(hint)
	var notes := _muted("")
	notes.custom_minimum_size = Vector2(0, 0)
	g.add_child(Control.new())
	g.add_child(notes)
	_up = {"check": chk, "status": status, "dl": dl, "inst": inst, "act": act, "hint": hint, "notes": notes}
	_refresh_updates()


func _bar() -> ProgressBar:
	var b := ProgressBar.new()
	b.min_value = 0.0
	b.max_value = 100.0
	b.custom_minimum_size = Vector2(240, 22)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color8(28, 18, 12)
	bg.border_color = Color8(196, 150, 62)
	bg.set_border_width_all(1)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color8(214, 160, 66)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_color_override("font_color", UITheme.TEXT)
	b.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	b.add_theme_constant_override("outline_size", 4)
	return b


func _refresh_updates() -> void:
	if _up.is_empty() or not is_instance_valid(_up.status):
		return
	var u = Updater
	_up.status.text = u.message if u.message != "" else "Not checked yet."
	_up.check.disabled = u.busy()
	_up.dl.value = u.dl_frac * 100.0
	_up.inst.value = u.inst_frac * 100.0
	var act: Button = _up.act
	var hint := ""
	act.visible = true
	act.disabled = false
	var st: int = u.state
	if st == u.AVAILABLE:
		act.text = "Download v%s" % u.latest
	elif st == u.FAILED:
		act.visible = u.asset_url != "" and u.latest != "" and u.newer(u.latest, u.current())
		act.text = "Try again"
	elif st == u.DOWNLOADING:
		act.text = "Downloading..."
		act.disabled = true
	elif st == u.DOWNLOADED:
		act.text = "Install and restart"
		if in_game:
			act.disabled = true
			hint = "Leave the match to install: the game restarts."
		elif not u.can_install():
			act.disabled = true
			hint = "Only the downloaded game can install updates (not the editor)."
		else:
			hint = "The game closes and opens again on the new version."
	elif st == u.INSTALLING or st == u.RESTARTING:
		act.text = "Installing..."
		act.disabled = true
	else:
		act.visible = false
	_up.hint.text = hint
	_up.notes.text = ("What's new in v%s:\n%s" % [u.latest, u.notes.strip_edges()]) if u.notes.strip_edges() != "" and u.state in [u.AVAILABLE, u.DOWNLOADING, u.DOWNLOADED] else ""


# ------------------------------------------------------------------ widgets
func _label(g: GridContainer, text: String, tip := "") -> void:
	var l := Label.new()
	l.text = text
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_IGNORE
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_child(l)


func _muted(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 14)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(240, 0)
	return l


func _check(g: GridContainer, text: String, key: String, tip := "") -> void:
	_label(g, text, tip)
	var c := CheckButton.new()
	c.button_pressed = bool(Settings.peek(key))
	c.tooltip_text = tip
	c.toggled.connect(func(on): Settings.stage(key, on))
	g.add_child(c)


func _option(g: GridContainer, text: String, key: String, labels: Array, tip := "") -> void:
	_label(g, text, tip)
	var o := OptionButton.new()
	for l in labels:
		o.add_item(l)
	o.select(clampi(int(Settings.peek(key)), 0, labels.size() - 1))
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.item_selected.connect(func(i): Settings.stage(key, i))
	g.add_child(o)


## Like _option, but stores the value itself (e.g. 1.5) instead of the index.
func _choice(g: GridContainer, text: String, key: String, vals: Array, labels: Array, tip := "") -> void:
	_label(g, text, tip)
	var o := OptionButton.new()
	for l in labels:
		o.add_item(l)
	var cur := float(Settings.peek(key))
	var best := 0
	for i in vals.size():
		if absf(float(vals[i]) - cur) < absf(float(vals[best]) - cur):
			best = i
	o.select(best)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.item_selected.connect(func(i): Settings.stage(key, vals[i]))
	g.add_child(o)


func _slider(g: GridContainer, text: String, key: String, lo: float, hi: float, step: float, fmt: String,
		show_mul := 1.0, preview := "", live := true) -> HBoxContainer:
	_label(g, text)
	var h := HBoxContainer.new()
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(Settings.peek(key))
	s.custom_minimum_size = Vector2(200, 0)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(s)
	var l := Label.new()
	l.custom_minimum_size = Vector2(56, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var show := func(x: float) -> String:
		return fmt % (int(round(x * show_mul)) if fmt.contains("%d") else x)
	l.text = show.call(s.value)
	h.add_child(l)
	if live:
		s.value_changed.connect(func(x):
			l.text = show.call(x)
			Settings.stage(key, x))
	else:
		# resizing the whole UI under the mouse while dragging is jumpy: apply when released
		s.value_changed.connect(func(x): l.text = show.call(x))
		s.drag_ended.connect(func(_c): Settings.stage(key, s.value))
		s.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and not ev.pressed and absf(s.value - float(Settings.peek(key))) > 0.001:
				Settings.stage(key, s.value))
	if preview != "":
		s.drag_ended.connect(func(_c): Sfx.play(preview))
	g.add_child(h)
	return h


# ------------------------------------------------------------------ key binding
func _refresh_keys() -> void:
	for a in _key_buttons:
		_key_buttons[a].text = "Press a key..." if a == _capturing else Settings.staged_key_name(a)


func _start_capture(action: String) -> void:
	_capturing = action
	_refresh_keys()


func _input(ev: InputEvent) -> void:
	if _capturing == "" or not visible:
		return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		var k: int = (ev as InputEventKey).keycode
		get_viewport().set_input_as_handled()
		var action := _capturing
		_capturing = ""
		if k != KEY_ESCAPE and not (k in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]) and k != KEY_NONE:
			Settings.stage_key(action, k)
			Sfx.play("ui_select")
		_refresh_keys()
	elif ev is InputEventMouseButton and ev.pressed:
		_capturing = ""
		_refresh_keys()


func _unhandled_key_input(ev: InputEvent) -> void:
	if visible and ev.is_pressed() and (ev as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()
