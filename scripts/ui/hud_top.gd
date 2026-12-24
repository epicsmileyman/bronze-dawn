extends "res://scripts/ui/hud_panels.gd"
## The interface, part 3: the top of the screen: the resource bar with the food dial, its hover cards and the
## tags hanging under it, the match clock and its buttons, messages, disaster warnings, idle villagers.
## One class split over files (each extends the one before; scripts/ui/hud.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to hud_base.gd for ones defined further down.


const GOOD := Color8(150, 220, 120)
const WARN := Color8(255, 186, 84)
const BAD := Color8(255, 112, 84)
const COLD := Color8(176, 214, 255)
const RING_MINUTES := 10.0       # food for this long, or longer: the ring round the food is full
const PANEL_ROOM := 172.0        # kept free at the bottom for the panels: on a narrow screen they reach under the strip
var _tags := {}                  # place under the bar -> its column of tags, see _tag()
var _had := {}                   # the materials you have had some of: from then on they're no longer dimmed


## The resource bar at the top centre, the food dial in its middle, and the match clock with its buttons at the
## top right. The bar hangs from the edge of the screen: its upper frame lies outside.
func _make_top_bar(root: Control) -> void:
	top_bar = PanelContainer.new()
	top_bar.add_theme_stylebox_override("panel", _snug(UITheme.stone_panel_thin(), Vector4(14, 14, 14, 12)))
	top_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top_bar.offset_top = -10
	root.add_child(top_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	top_bar.add_child(row)
	food_panel = HudDial.new()
	food_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	var wide := food_panel.custom_minimum_size.x
	food_panel.offset_left = -wide / 2.0
	food_panel.offset_right = wide / 2.0
	food_panel.offset_top = -4
	food_panel.offset_bottom = wide - 4
	root.add_child(food_panel)
	var sides: Array[HBoxContainer] = []
	for i in 2:
		var side := HBoxContainer.new()
		side.add_theme_constant_override("separation", 4)
		side.alignment = BoxContainer.ALIGNMENT_END if i == 0 else BoxContainer.ALIGNMENT_BEGIN
		row.add_child(side)
		sides.append(side)
		if i == 0:
			var gap := Control.new()           # (the dial lies over it)
			gap.custom_minimum_size.x = wide + 6
			gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(gap)
	# (both sides are as wide as the wider one, so the gap stays under the dial)
	for side in sides:
		side.minimum_size_changed.connect(_even_sides.bind(sides))
	# people: how many of how many, villagers and soldiers under it
	var people := _bar_field(sides[0], UIIcons.ui_icon("stat_people"), 42)
	pop_panel = people[0]
	_tipped(pop_panel, people[3])
	pop_label = people[1]
	for picture in ["stat_workers", "stat_soldiers"]:
		pop_split.append(_small_count(people[2], picture))
	_tag_place("people", pop_panel)
	# the materials: three left of the dial, the others right of it
	var stuff: Array = game.sim.resources().filter(func(r): return r != "food" and r != "research")
	for i in stuff.size():
		var r: String = stuff[i]
		var f := _bar_field(sides[0] if i < 3 else sides[1], _res_icon(r), 34)
		res_panels[r] = f[0]
		_tipped(f[0], f[3])
		f[0].modulate.a = 0.55
		res_labels[r] = f[1]
		res_hands[r] = _small_count(f[2], "stat_workers")
	if res_panels.has("wood"):
		_tag_place("wood", res_panels.wood)
	_fill_dial()
	# the season and how long it has left
	var sf := _bar_field(sides[1], null, 78)
	season_panel = sf[0]
	season_icon = sf[3]
	season_label = sf[1]
	season_label.add_theme_font_size_override("font_size", 13)
	_tipped(season_panel, season_icon)
	season_bar = HudStrip.Bar.new()
	season_bar.custom_minimum_size = Vector2(78, 8)
	season_bar.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	sf[2].add_child(season_bar)
	season_panel.visible = game.sim.season_ticks > 0
	_tag_place("season", season_panel)
	_make_research_button(sides[1])
	_make_clock(root)


func _even_sides(sides: Array[HBoxContainer]) -> void:
	var widest := 0.0
	for side in sides:
		var w := 0.0
		for c in side.get_children():
			if c.visible:
				w += c.get_combined_minimum_size().x + 4.0
		widest = maxf(widest, w - 4.0)
	for side in sides:
		side.custom_minimum_size.x = widest


## The food's number, its gatherers and the tags under the dial.
func _fill_dial() -> void:
	res_panels["food"] = food_panel
	var across := food_panel.custom_minimum_size.x
	var ic := _picture(food_panel, _res_icon("food"), 48)
	ic.position = Vector2(across / 2.0 - 24.0, 13)
	_tipped(food_panel, ic)
	var l := _hud_label(19)
	l.add_theme_font_override("font", UITheme.bold_font())
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position = Vector2(0, 53)
	l.size.x = across
	food_panel.add_child(l)
	res_labels["food"] = l
	var low := HBoxContainer.new()
	low.alignment = BoxContainer.ALIGNMENT_CENTER
	low.mouse_filter = Control.MOUSE_FILTER_IGNORE
	low.position = Vector2(0, 76)
	low.size.x = across
	food_panel.add_child(low)
	res_hands["food"] = _small_count(low, "stat_workers")
	_tag_place("food", food_panel)
	food_rate = _tag("food", "rate", "...", UITheme.MUTED)


## The research points on a clay tablet: a click opens the Upgrades window.
func _make_research_button(parent: Control) -> void:
	var b := Button.new()
	b.theme_type_variation = "TabletButton"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(62, 38)
	b.pressed.connect(toggle_tree)
	parent.add_child(b)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	_tipped(b, _picture(row, _res_icon("research"), 24))
	var l := Label.new()
	l.add_theme_font_override("font", UITheme.bold_font())
	l.add_theme_font_size_override("font_size", 19)
	l.add_theme_color_override("font_color", UITheme.TEXT_DARK)
	l.add_theme_color_override("font_shadow_color", Color8(255, 236, 196, 150))
	row.add_child(l)
	res_panels["research"] = b
	res_labels["research"] = l
	_tag_place("research", b)
	research_rate = _tag("research", "rate", "+0/m", COLD)


## The match clock with the menu button, and the small buttons in a column under it.
func _make_clock(root: Control) -> void:
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", _snug(UITheme.stone_panel_thin(), Vector4(13, 14, 14, 12)))
	frame.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	frame.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	frame.offset_top = -10
	frame.offset_right = 6
	clock_corner.append(frame)
	root.add_child(frame)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	frame.add_child(row)
	var field := PanelContainer.new()
	field.add_theme_stylebox_override("panel", _snug(UITheme.inset(), Vector4(7, 2, 7, 2)))
	field.tooltip_text = "How long this match has been going."
	row.add_child(field)
	clock_label = _hud_label(17)
	clock_label.custom_minimum_size.x = 46
	clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.add_child(clock_label)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	col.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	col.offset_top = 56
	col.offset_right = -6
	clock_corner.append(col)
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(col)
	for it in [["menu", "Menu (Esc)", "", toggle_menu], ["scoreboard", "Scoreboard (%s)", "scoreboard", func(): toggle_scoreboard()],
			["map", "Full map (%s)", "toggle_map", func(): toggle_big_map()],
			["bug", "Bug note (%s): a picture of the game and a line about what's wrong", "bug_note", func(): game.open_bug_note()]]:
		var b := UITheme.tablet_button(UIIcons.ui_icon(it[0]), 32)
		var say := func(): b.tooltip_text = UITheme.tip(it[1] % Settings.key_name(it[2]) if it[2] != "" else it[1])
		say.call()
		_on_settings(say)
		b.pressed.connect(it[3])
		(row if it[0] == "menu" else col).add_child(b)


## The strip down the left edge (scripts/ui/hud_strip.gd).
func _make_strip(root: Control) -> void:
	strip = HudStrip.new()
	strip.game = game
	strip.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	strip.offset_left = 6
	strip.offset_top = 60
	strip.offset_bottom = -PANEL_ROOM
	root.add_child(strip)


## The last messages, quiet, at the bottom left; and the big one under the food dial (paused, waiting, won...).
func _make_messages(root: Control) -> void:
	msg_frame = PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(UITheme.STONE_DARKER, 0.78)
	st.border_color = Mods.team_color(game.my_slot)
	st.border_width_left = 4
	st.content_margin_left = 12
	st.content_margin_right = 12
	st.content_margin_top = 5
	st.content_margin_bottom = 5
	msg_frame.add_theme_stylebox_override("panel", st)
	msg_frame.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	msg_frame.grow_vertical = Control.GROW_DIRECTION_BEGIN
	msg_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	msg_frame.visible = false
	root.add_child(msg_frame)
	msg_box = VBoxContainer.new()
	msg_box.add_theme_constant_override("separation", 1)
	msg_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	msg_frame.add_child(msg_box)
	center_frame = PanelContainer.new()
	center_frame.add_theme_stylebox_override("panel", _snug(UITheme.plaque(), Vector4(22, 6, 22, 8)))
	center_frame.set_anchors_preset(Control.PRESET_CENTER_TOP)
	center_frame.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center_frame.offset_top = 176
	center_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_frame.visible = false
	root.add_child(center_frame)
	center_label = UITheme.title("", 26)
	center_frame.add_child(center_label)
	_make_housing_note(root)


# ---- the bar's pieces
## The same frame with other room inside (the pieces of UITheme are made for windows).
func _snug(st: StyleBox, room: Vector4) -> StyleBox:
	var s: StyleBox = st.duplicate()
	s.content_margin_left = room.x
	s.content_margin_top = room.y
	s.content_margin_right = room.z
	s.content_margin_bottom = room.w
	return s


## The interface's own picture of a material; one that a mod adds has only its own icon.
func _res_icon(r: String) -> Texture2D:
	if ResourceLoader.exists(UIIcons.DIR + "res_" + r + ".png"):
		return UIIcons.ui_icon("res_" + r)
	return Mods.tex(Mods.data.game.get("resource_icons", {}).get(r, ""))


func _picture(parent: Control, picture: Texture2D, side: int) -> TextureRect:
	var ic := TextureRect.new()
	ic.texture = picture
	ic.custom_minimum_size = Vector2(side, side)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(ic)
	return ic


## One dark field of the bar: [the field, its number, the row under the number, its icon].
func _bar_field(parent: Control, picture: Texture2D, width: int) -> Array:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _snug(UITheme.inset(), Vector4(3, 1, 4, 2)))
	parent.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)
	var ic := _picture(row, picture, 24 if picture == null or picture.get_width() == 24 else 32)     # (whole multiples of the picture)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	var l := _hud_label(16)
	l.custom_minimum_size.x = width
	v.add_child(l)
	var low := HBoxContainer.new()
	low.add_theme_constant_override("separation", 4)
	low.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(low)
	return [p, l, low, ic]


## A tiny figure and how many: returns the number.
func _small_count(parent: Control, picture: String) -> Label:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 1)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(h)
	_picture(h, UIIcons.ui_icon(picture), 16)
	var l := _hud_label(12)
	l.add_theme_color_override("font_color", UITheme.MUTED)
	h.add_child(l)
	return l


## Under this field (or the dial) tags can hang.
func _tag_place(place: String, under: Control) -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.get_parent().add_child(col)
	_tags[place] = {"col": col, "labels": {}}
	var put := func():
		col.reset_size()
		var r := under.get_global_rect()
		var y := r.end.y - 4.0 if under == food_panel else top_bar.get_global_rect().end.y - 2.0
		col.position = Vector2(roundf(r.get_center().x - col.size.x / 2.0), y)
	under.item_rect_changed.connect(put)
	top_bar.item_rect_changed.connect(put)
	col.minimum_size_changed.connect(put)


## A tag hanging under the bar: a rate or a warning ("" takes it away). Returns its label.
func _tag(place: String, what: String, text: String, colour: Color) -> Label:
	var labels: Dictionary = _tags[place].labels
	var l: Label = labels.get(what)
	if l == null:
		if text == "":
			return null
		var p := PanelContainer.new()
		var st := StyleBoxFlat.new()
		st.bg_color = Color(UITheme.STONE_DARKER, 0.92)
		st.border_color = Color8(28, 22, 20)
		st.set_border_width_all(2)
		st.content_margin_left = 7
		st.content_margin_right = 7
		st.content_margin_top = 0
		st.content_margin_bottom = 1
		p.add_theme_stylebox_override("panel", st)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_tags[place].col.add_child(p)
		l = _hud_label(13)
		p.add_child(l)
		labels[what] = l
	var field: Control = l.get_parent()
	if field.visible != (text != ""):
		field.visible = text != ""
	_say(l, text)
	_paint(l, colour)
	return l


## (texts and colours are only handed to a label when they change: each makes Godot lay it out again)
func _say(l: Label, text: String) -> void:
	if l.text != text:
		l.text = text


func _paint(l: Label, colour: Color) -> void:
	if l.get_theme_color("font_color") != colour:
		l.add_theme_color_override("font_color", colour)


# ---- the bar's descriptions: always at the same place, under the dial
var _tip_icons := {}             # what has a description -> its icon (the text is its meta "tip")
var bar_tip: PanelContainer
var _bar_tip_icon: TextureRect
var _bar_tip_title: Label
var _bar_tip_text: Label
var _bar_tip_t := 0.0


func _tipped(c: Control, icon: TextureRect) -> void:
	_tip_icons[c] = icon


## The first line is the heading.
func _tip(c: Control, text: String) -> void:
	c.set_meta("tip", text)


func _make_bar_tip() -> void:
	bar_tip = PanelContainer.new()
	bar_tip.theme_type_variation = "TooltipPanel"
	bar_tip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	bar_tip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_tip.z_index = 90
	bar_tip.visible = false
	top_bar.get_parent().add_child(bar_tip)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	bar_tip.add_child(v)
	var head := PanelContainer.new()
	head.add_theme_stylebox_override("panel", UITheme.tip_title())
	v.add_child(head)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	head.add_child(row)
	_bar_tip_icon = _picture(row, null, 24)
	_bar_tip_title = UITheme.title("", 16)
	row.add_child(_bar_tip_title)
	_bar_tip_text = Label.new()
	_bar_tip_text.theme_type_variation = "TooltipLabel"
	v.add_child(_bar_tip_text)
	for c in bar_tip.find_children("*", "Control", true, false):
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE


## Every frame: is the mouse on something of the bar?
func _update_bar_tip(delta: float) -> void:
	var c := get_viewport().gui_get_hovered_control()
	if c == null or not _tip_icons.has(c) or not c.has_meta("tip"):
		_bar_tip_t = 0.0
		if bar_tip != null:
			bar_tip.visible = false
		return
	_bar_tip_t += delta
	if _bar_tip_t < 0.15:
		return
	if bar_tip == null:
		_make_bar_tip()
	var text: String = c.get_meta("tip")
	var cut := text.find("\n")
	_say(_bar_tip_title, text.left(cut))
	_say(_bar_tip_text, UITheme.tip(text.substr(cut).strip_edges()))
	_bar_tip_icon.texture = _tip_icons[c].texture
	bar_tip.visible = true
	bar_tip.offset_top = _tags.food.col.get_global_rect().end.y + 6.0
	bar_tip.reset_size()


# ---- kept up to date
## The numbers of the bar, with every update of the interface.
func _update_amounts(p: Dictionary) -> void:
	for r in res_labels:
		var n: int = p.res.get(r, 0)
		_say(res_labels[r], str(n))
		if n > 0 and not _had.has(r):
			_had[r] = true
			res_panels[r].modulate.a = 1.0
	var starving: bool = p.get("starving", false)
	if starving != _shown_starving:
		_shown_starving = starving
		_paint(res_labels.food, BAD if starving else UITheme.TEXT_LIGHT)
	_say(pop_label, "%d/%d" % [p["pop"], p["pop_cap"]])
	var full: bool = p.pop >= p.pop_cap
	if full != _shown_full:
		_shown_full = full
		_paint(pop_label, BAD if full else UITheme.TEXT_LIGHT)


func _update_clock(sim: Sim) -> void:
	var secs := sim.tick / Sim.TPS
	if secs != _clock_shown:
		_clock_shown = secs
		clock_label.text = "%d:%02d" % [secs / 60, secs % 60] if secs < 3600 else "%d:%02d:%02d" % [secs / 3600, secs / 60 % 60, secs % 60]


func _update_messages() -> void:
	var now := Time.get_ticks_msec()
	var keep := int(float(Settings.get_v("message_time")) * 1000)
	game.messages = game.messages.filter(func(m): return now - m[1] < keep)
	while game.messages.size() > 6:
		game.messages.pop_front()
	var want: int = game.messages.size()
	while msg_box.get_child_count() < want:
		msg_box.add_child(_hud_label(15))
	for i in msg_box.get_child_count():
		var l: Label = msg_box.get_child(i)
		l.visible = i < want
		if i < want:
			_say(l, UITheme.tip(game.messages[i][0]))
	msg_frame.visible = want > 0
	# (it hugs its lines, right of the strip, at the foot of the screen or just above the panels)
	var sz := msg_frame.get_combined_minimum_size()
	var x := strip.offset_left + strip.size.x + 8.0
	var foot := -8.0 - (command_panel.size.y + 6.0 if command_panel.visible else 0.0)
	if msg_frame.size != sz or msg_frame.offset_left != x or msg_frame.offset_bottom != foot:
		msg_frame.offset_left = x
		msg_frame.offset_right = x + sz.x
		msg_frame.offset_bottom = foot
		msg_frame.offset_top = msg_frame.offset_bottom - sz.y


## "Out of housing": a plaque with a house on it under the food dial, for as long as messages stay.
var housing_frame: PanelContainer
var housing_title: Label
var housing_line: Label


func _make_housing_note(root: Control) -> void:
	housing_frame = PanelContainer.new()
	housing_frame.add_theme_stylebox_override("panel", _snug(UITheme.plaque(), Vector4(20, 8, 24, 10)))
	housing_frame.set_anchors_preset(Control.PRESET_CENTER_TOP)
	housing_frame.grow_horizontal = Control.GROW_DIRECTION_BOTH
	housing_frame.offset_top = 176
	housing_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	housing_frame.visible = false
	root.add_child(housing_frame)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	housing_frame.add_child(row)
	var pic := WindowParts.icon(Mods.team_tex(str(Mods.data.buildings.get("house", {}).get("icon", "")), Mods.team_color(game.my_slot)), 48.0)
	pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pic)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 0)
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lines)
	housing_title = UITheme.title("", 22)
	lines.add_child(housing_title)
	housing_line = _hud_label(15)
	housing_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lines.add_child(housing_line)


func _update_housing_note(sim: Sim, p: Dictionary) -> void:
	var keep := int(float(Settings.get_v("message_time")) * 1000)
	# (gone at once when there's room again; the bigger notices in the same place come first)
	var on: bool = Time.get_ticks_msec() - game.housing_note < keep and p.pop >= p.pop_cap \
		and not center_frame.visible and not disaster_box.visible
	if on:
		var most: bool = p.pop_cap >= sim.max_pop
		_say(housing_title, "Population limit reached (%d/%d)" % [p.pop, p.pop_cap] if most else "Out of housing (%d/%d)" % [p.pop, p.pop_cap])
		_say(housing_line, "This match allows no more people." if most else "Build a House to train more.")
	if on != housing_frame.visible:
		housing_frame.visible = on
		housing_frame.reset_size()


func _say_center(text: String) -> void:
	if center_label.text != text:
		center_label.text = text
		center_frame.visible = text != ""
		center_frame.reset_size()


## My food per minute: what came in, what everyone eats, and the difference.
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
		eat = _upkeep_now(sim)
	var income := (int(p.food_in) - int(first[1])) * per_min
	return {"income": income, "eaten": eat, "net": income - eat,
		"spent": (int(p.food_spent) - int(first[2])) * per_min, "measured": secs >= 15.0}


func _upkeep_now(sim: Sim) -> float:
	# (how many of each kind are out on the map is counted already, a few times a second)
	if _cs.is_empty():
		_census(sim)
	var t := 0.0
	for ty in _cs.groups:
		t += float(_cs.groups[ty]) * sim.pstat(game.my_slot, "unit:" + ty, "upkeep", 0)
	return t


func _res_name(r: String) -> String:
	return str(Mods.data.game.get("resource_info", {}).get(r, {}).get("name", r.capitalize()))


func _res_text(r: String) -> String:
	return str(Mods.data.game.get("resource_info", {}).get(r, {}).get("text", ""))


## Everything the top bar counts across your people, in ONE pass over the game's units (there were five,
## each walking all 8,000 at the population cap, landing together as a 40-60 ms pause twice a second):
## how many of each kind, villagers and what they're gathering, soldiers, idle villagers, the cold.
var _cs := {}
var _cs_kinds := {}      # (for the library, native/bd_sim/src/view.rs) unit type -> 1 a villager + 2 a soldier
var _cs_gives := {}      # building type -> the material worked there
var _cs_job := {}
static func _census_run(job: Dictionary, nat) -> void:
	job["ok"] = nat.census(job)


func _census_take(job: Dictionary) -> void:
	_cs = {}
	for k in ["groups", "on", "idle", "vills", "soldiers", "cold"]:
		_cs[k] = job[k]
	if job["own_list"]:
		_cs.idle.sort()


## `aside`: only begun, on a helper core (game_base.gd read_aside); _census_take has the answer.
func _census(sim: Sim, aside := false) -> void:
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
	if game.vision != null and game.vision._nv != null:
		if _cs_kinds.is_empty():
			for ty in sim.D["units"]:
				var one := {"k": "u", "type": ty}
				_cs_kinds[ty] = (1 if int(sim.udef(one).get("carry", 0)) > 0 else 0) + (2 if sim.is_military(one) else 0)
			for ty in sim.D["buildings"]:
				_cs_gives[ty] = str(sim.D["buildings"][ty].get("resource", {}).get("type", "food"))
		var job := {"ents": ents, "ids": ids, "mine": mine, "kinds": _cs_kinds, "gives": _cs_gives, "own_list": own_list}
		if aside:
			_cs_job = job
			game.read_aside("census", _census_run.bind(job, game.vision._nv_aside))
			return
		if game.vision._nv.census(job) == true:
			_census_take(job)
			return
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


## Hover popups for wood, clay, metal, research and People (food has its own, with the eating breakdown).
func _update_res_tips(sim: Sim, p: Dictionary) -> void:
	if _cs.is_empty():
		_census(sim)
	var on: Dictionary = (_cs.on as Dictionary).duplicate()
	var vills: int = _cs.vills
	var gathering := 0
	for r in on:
		gathering += on[r]
	var scholars := 0
	var soldiers: int = _cs.soldiers
	var inside := 0
	for id in sim.buildings_of(game.my_slot):
		var b: Dictionary = sim.ents[id]
		var bd: Dictionary = sim.bdef(b)
		if bd.has("research_per_worker"):
			scholars += b.get("garrison", []).size()
		if bd.has("crafts") and b.get("done", false):
			var what: String = bd.crafts.keys()[0]
			on[what] = on.get(what, 0) + sim.workers_at(b).size()       # (those at the kiln)
		for u in b.get("garrison", []):
			inside += 1
			if sim.is_military(u):
				soldiers += 1
			elif sim.udef(u).get("carry", 0) > 0:
				vills += 1
	for r in res_hands:
		var n: int = on.get(r, 0)
		_say(res_hands[r], str(n))
		res_hands[r].get_parent().modulate.a = 1.0 if n > 0 else 0.45
	var cold: bool = sim.season_def().get("cold", false)
	var no_wood: bool = p.get("no_firewood", false)
	for r in res_panels:
		if r == "food":
			continue
		if r == "research":
			var rpm := sim.research_per_min(game.my_slot)
			_tip(res_panels[r], "RESEARCH:  %d\n\n%s\n\nWriting %s a minute (%d scholar%s in your Palace)%s\n\nClick (or %s): the Upgrades window" % [
				int(p.res.get(r, 0)), UITheme.tip(_res_text(r)), _num(rpm), scholars, "" if scholars == 1 else "s",
				"" if rpm > 0 else "\nNothing is writing research yet: build a Village Center.", Settings.key_name("open_upgrades")])
			_say(research_rate, "+%s/m" % _num(rpm))
			continue
		var tip_r := "%s:  %d\n\n%s\n\nVillagers gathering it:  %d" % [
			_res_name(r).to_upper(), int(p.res.get(r, 0)), UITheme.tip(_res_text(r)), on.get(r, 0)]
		if r == "wood" and cold:
			tip_r += "\nFirewood for your homes: %s a minute%s" % [_num(sim.firewood_per_min(game.my_slot)),
				"  - OUT! Your homes are cold." if no_wood else ""]
		_tip(res_panels[r], tip_r)
	if res_panels.has("wood"):
		_tag("wood", "fire", "" if not cold else ("Homes cold!" if no_wood else "-%s/m" % _num(sim.firewood_per_min(game.my_slot))), BAD if no_wood else COLD)
	_food_gatherers = on.get("food", 0)
	var room: int = p.pop_cap - p.pop
	var tip := "PEOPLE:  %d / %d\n\nHow many people you have, out of how many your houses\nand Village Centers can shelter.\n\nVillagers:  %d   (%d not gathering)\nSoldiers:  %d\n%s" % [
		p.pop, p.pop_cap, vills, vills - gathering, soldiers,
		("Inside towers and the Palace:  %d\n" % inside) if inside > 0 else ""]
	tip += "\nNo room for more: build a House." if room <= 0 else "\nRoom for %d more." % room
	_tip(pop_panel, tip)
	_say(pop_split[0], str(vills))
	_say(pop_split[1], str(soldiers))
	_tag("people", "full", "No room" if room <= 0 else "", BAD)


var _food_gatherers := 0


func _update_food(sim: Sim, p: Dictionary) -> void:
	var r := food_rates(sim, p)
	var net: float = r.net
	var store := float(p.res.get("food", 0))
	var lasts: float = store / -net if net < 0 and r.measured else INF       # minutes until there's none
	if not r.measured:
		_say(food_rate, "-%d/m" % int(round(r.eaten)))
		_paint(food_rate, UITheme.MUTED)
	else:
		_say(food_rate, ("+%d/m" if net >= 0 else "%d/m") % int(round(net)))
		_paint(food_rate, GOOD if net >= 0 else BAD)
	food_panel.set_ring(store / maxf(float(r.eaten), 1.0) / RING_MINUTES,
		Color8(112, 178, 72) if lasts == INF else (Color8(226, 150, 52) if lasts > 3.0 else Color8(206, 62, 44)))
	var starving: bool = p.get("starving", false)
	var shaken := (int(p.get("despair_until", 0)) - sim.tick) / Sim.TPS
	_tag("food", "low", "STARVING" if starving else ("Gone in %d min" % maxi(1, int(lasts)) if lasts <= 3.0 and store > 0 else ""), BAD)
	_tag("food", "shaken", "Shaken %d:%02d" % [shaken / 60, shaken % 60] if shaken > 0 else "", WARN)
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
	lines.append("The ring: how long your store would feed everyone (full: %d minutes or more). Green: it grows, orange: it shrinks, red: soon empty." % int(RING_MINUTES))
	if p.get("starving", false):
		lines.append("")
		lines.append("STARVING: units work, walk and fight slower, lose health and die until there's food.")
	if int(p.get("despair_until", 0)) > game.sim.tick:
		lines.append("Your people are shaken by the famine: villagers work 15%% slower (%d s)." % ((int(p.despair_until) - game.sim.tick) / Sim.TPS))
	_tip(food_panel, "\n".join(lines))


func _num(x: float) -> String:
	return str(int(x)) if absf(x - round(x)) < 0.05 else "%.1f" % x


## The season's field: its name, the time left and the bar; under it who's cold, and the disaster going on.
func _update_season(sim: Sim) -> void:
	if sim.season_ticks <= 0:
		return
	var sn := sim.season()
	var sd: Dictionary = sim.season_def()
	if sn != _season_shown:
		_season_shown = sn
		season_icon.texture = UIIcons.ui_icon("season_" + sn) if ResourceLoader.exists(UIIcons.DIR + "season_" + sn + ".png") else Mods.tex(sd.get("icon", ""))
		var cols := {"spring": Color8(170, 230, 140), "summer": Color8(255, 220, 110), "autumn": Color8(240, 160, 80), "winter": Color8(190, 220, 255)}
		season_label.add_theme_color_override("font_color", cols.get(sn, Color.WHITE))
		season_bar.colour = cols.get(sn, Color.WHITE).darkened(0.15)
	var left := sim.season_left() / Sim.TPS
	_say(season_label, "%s %d:%02d" % [sd.get("name", sn), left / 60, left % 60])
	season_bar.part = float(sim.season_left()) / sim.season_ticks
	var order_s: Array = Mods.data.game.seasons.order
	var nxt: String = order_s[(order_s.find(sn) + 1) % order_s.size()]
	var cold_n: int = _cs.get("cold", 0)
	var tip := "%s\n\n%s\n\n%s in %d:%02d%s" % [str(sd.get("name", sn)).to_upper(), UITheme.tip(sd.get("text", "")),
		Mods.data.game.seasons.list[nxt].get("name", nxt), left / 60, left % 60,
		("\n\nCold villagers right now: %d" % cold_n) if sd.get("cold", false) else ""]
	_tag("season", "cold", "%d cold" % cold_n if cold_n > 0 and sd.get("cold", false) else "", COLD)
	var said := ""
	if sim.disaster.get("active", false):
		var dd := sim.disaster_def()
		var dl := maxi(0, (int(sim.disaster.end) - sim.tick) / Sim.TPS)
		said = "%s! %d:%02d" % [dd.get("name", ""), dl / 60, dl % 60]
		tip = UITheme.tip("%s\n\n%s" % [str(dd.get("name", "")).to_upper(), dd.get("text", "")]) + "\n\n" + tip
	_tag("season", "disaster", said, BAD)
	_tip(season_panel, tip)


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
	disaster_box.add_theme_stylebox_override("panel", UITheme.stone_panel())
	disaster_box.visible = false
	disaster_box.custom_minimum_size = Vector2(560, 0)
	disaster_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	disaster_box.offset_top = 176      # (under the food dial and its tags)
	holder.add_child(disaster_box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	disaster_box.add_child(v)
	v.add_child(UITheme.trim(Mods.team_color(game.my_slot)))
	_dis_season = Label.new()
	_dis_season.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dis_season.add_theme_color_override("font_color", Color8(255, 150, 100))
	_dis_season.add_theme_font_size_override("font_size", 14)
	v.add_child(_dis_season)
	_dis_title = UITheme.title("", 30)
	_dis_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_dis_title)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.inset())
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
		disaster_box.pivot_offset = Vector2(disaster_box.size.x / 2.0, 0)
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
## (idle_panel and idle_label are the "all idle villagers" button on the map's corner stone.)
func _update_idle(sim: Sim, counted := false) -> void:
	if not counted:
		_census(sim)
	_idle_ids = _cs.idle
	if idle_panel == null:
		return
	var n := _idle_ids.size()
	if idle_label.text == str(n) and idle_panel.tooltip_text != "":
		return
	idle_label.text = str(n)
	idle_label.add_theme_color_override("font_color", WARN if n > 0 else UITheme.MUTED)
	idle_panel.modulate.a = 1.0 if n > 0 else 0.6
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
