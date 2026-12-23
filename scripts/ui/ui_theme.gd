class_name UITheme
extends RefCounted
## The game's look, "carved stone at dawn" (docs/UI_STYLE.md), built from the pixel-art pieces in sprites/ui (made by
## tools/art/gen_stone_ui.py): sandstone blocks round a dark inside, clay tablets for buttons, a painted band of rising
## suns. Every window and HUD piece is made of the functions here; only this file knows which picture and margins they
## use. tests/shots/kit_shot.tscn shows every piece in every state.

const UI := "res://mods/core/sprites/ui/"
const TEXT := Color8(244, 232, 204)        # cream: text on the dark inside of panels
const TEXT_LIGHT := Color8(244, 232, 204)  # text over the map (always with a dark outline)
const TEXT_DARK := Color8(48, 27, 14)      # ink on clay tablets and on bare stone
const GOLD := Color8(248, 206, 108)        # bright gold: titles and outlined HUD numbers
const GOLD_TEXT := Color8(248, 206, 108)   # gold for plain text on a panel
const MUTED := Color8(200, 182, 150)
const STONE_DARK := Color8(68, 55, 47)     # inside of a panel
const STONE_DARKER := Color8(43, 34, 30)   # inset fields: numbers, stats
const STONE_LINE := Color8(206, 184, 144)  # thin rules
const BAND := Color8(186, 84, 46)          # the painted band where it is nobody's colour: baked red
const LIFE_GOOD := Color8(108, 190, 74)
const LIFE_HALF := Color8(236, 188, 62)
const LIFE_LOW := Color8(214, 70, 48)

static var _font: Font
static var _title_font: Font
static var _bold_font: Font
static var _theme: Theme


static func get_theme() -> Theme:
	if _theme == null:
		_theme = build()
	return _theme


## Body text: Fira Sans, a clean sans-serif that stays readable at small sizes.
static func font() -> Font:
	if _font == null:
		_font = _load_font("res://fonts/FiraSans-Medium.ttf")
	return _font


static func bold_font() -> Font:
	if _bold_font == null:
		_bold_font = _load_font("res://fonts/FiraSans-SemiBold.ttf")
	return _bold_font


## Titles: Cinzel, carved Roman-style capitals.
static func title_font() -> Font:
	if _title_font == null:
		var base := _load_font("res://fonts/Cinzel.ttf")
		var v := FontVariation.new()
		v.base_font = base
		v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 800}
		_title_font = v
	return _title_font


static func _load_font(path: String) -> FontFile:
	var f: FontFile = load(path)
	if f:
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		f.hinting = TextServer.HINTING_LIGHT
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		f.generate_mipmaps = false
	return f


## A piece cut in nine: `margin` screen pixels at each side stay as they are, the rest repeats. content: the room kept
## free inside (left, top, right, bottom).
static func tex_box(name: String, margin: int, content: Vector4 = Vector4(-1, -1, -1, -1), tint := Color.WHITE) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = load(UI + name + ".png")
	s.set_texture_margin_all(margin)
	s.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	s.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	if content.x >= 0:
		s.content_margin_left = content.x
		s.content_margin_top = content.y
		s.content_margin_right = content.z
		s.content_margin_bottom = content.w
	s.modulate_color = tint
	return s


const FRAME := 18.0             # how thick a panel's stone frame is
static func panel_style(pad := 5.0) -> StyleBoxTexture:
	return tex_box("panel", 28, Vector4.ONE * (FRAME + pad))


static func slot_style(tint := Color.WHITE) -> StyleBoxTexture:
	return tex_box("inset", 4, Vector4(4, 4, 4, 4), tint)


## The colouring of a bar, lying inside its frame.
static func _bar_fill(color: Color) -> StyleBoxTexture:
	var s := tex_box("bar_fill", 2, Vector4(0, 0, 0, 0), color)
	s.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	s.set_expand_margin_all(-4)
	return s


## The five looks of a clay button: `pad` is the room round its text or icon (pressed: it sinks a pixel).
static func _clay(t: Theme, cls: String, pad: Vector4, looks: Array, margin := 8) -> void:
	var low := pad + Vector4(0, 2, 0, -2)
	for i in 5:
		var name: String = looks[i]
		t.set_stylebox(["normal", "hover", "pressed", "hover_pressed", "disabled"][i], cls,
			tex_box(name, margin, low if name.ends_with("pressed") or name.ends_with("open") else pad))
	t.set_stylebox("focus", cls, StyleBoxEmpty.new())


static func _ink(t: Theme, cls: String, color: Color, off: Color) -> void:
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(k, cls, color)
	t.set_color("font_disabled_color", cls, off)


static func _label_style(t: Theme, name: String, f: Font, size: int, color: Color, outline := 0) -> void:
	t.set_type_variation(name, "Label")
	t.set_font("font", name, f)
	t.set_font_size("font_size", name, size)
	t.set_color("font_color", name, color)
	if outline > 0:
		t.set_color("font_outline_color", name, Color8(30, 20, 14))
		t.set_constant("outline_size", name, outline)


static func build() -> Theme:
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 16

	t.set_stylebox("panel", "PanelContainer", panel_style())
	t.set_stylebox("panel", "Panel", panel_style())

	# ---- buttons: clay tablets with dark ink, gold-yellow when pressed or switched on
	const CLAY := ["button_normal", "button_hover", "button_pressed", "button_pressed", "button_disabled"]
	const CLAY_ON := ["button_active", "button_active", "button_pressed", "button_pressed", "button_disabled"]
	const RED := ["button_red_normal", "button_red_hover", "button_red_pressed", "button_red_pressed", "button_disabled"]
	var off_ink := Color8(62, 54, 48)
	for cls in ["Button", "OptionButton", "ButtonOn", "RedButton"]:
		if cls in ["ButtonOn", "RedButton"]:
			t.set_type_variation(cls, "Button")
		_clay(t, cls, Vector4(14, 6, 14, 8), {"ButtonOn": CLAY_ON, "RedButton": RED}.get(cls, CLAY))
		_ink(t, cls, TEXT_DARK if cls != "RedButton" else Color8(255, 238, 214), off_ink)
	t.set_icon("arrow", "OptionButton", load(UI + "arrow.png"))
	t.set_constant("arrow_margin", "OptionButton", 12)
	# square ones with a picture (tablet_button); IconButton: the same with light, outlined text over the picture
	for cls in ["TabletButton", "TabletButtonOn", "IconButton", "CloseButton"]:
		t.set_type_variation(cls, "Button")
		_clay(t, cls, Vector4(2, 1, 2, 3) if cls != "IconButton" else Vector4(4, 3, 4, 5), {"TabletButtonOn": CLAY_ON, "CloseButton": RED}.get(cls, CLAY))
		_ink(t, cls, TEXT_DARK, off_ink)
		t.set_color("icon_disabled_color", cls, Color(0.62, 0.6, 0.58, 0.75))
	_ink(t, "IconButton", TEXT_LIGHT, Color8(206, 196, 180))
	t.set_color("font_outline_color", "IconButton", Color8(30, 20, 14))
	t.set_constant("outline_size", "IconButton", 5)
	# the menus' big buttons (menu_button)
	t.set_type_variation("WideButton", "Button")
	_clay(t, "WideButton", Vector4(18, 9, 18, 11), ["wide_normal", "wide_hover", "wide_pressed", "wide_pressed", "wide_disabled"], 16)
	_ink(t, "WideButton", TEXT_DARK, off_ink)
	t.set_font("font", "WideButton", title_font())
	t.set_font_size("font_size", "WideButton", 17)
	# a window's pages beside it (side_tab): the open one lies deep and grey
	t.set_type_variation("SideTab", "Button")
	_clay(t, "SideTab", Vector4(14, 6, 14, 8), ["button_normal", "button_hover", "button_open", "button_open", "button_disabled"])
	_ink(t, "SideTab", TEXT_DARK, off_ink)
	t.set_color("font_pressed_color", "SideTab", TEXT)
	t.set_color("font_hover_pressed_color", "SideTab", TEXT)
	# tabs: tablets standing on the page under them (toggle buttons in a group, or a TabBar)
	t.set_type_variation("TabButton", "Button")
	_clay(t, "TabButton", Vector4(14, 6, 14, 8), ["tab_normal", "tab_hover", "tab_active", "tab_active", "tab_normal"])
	_ink(t, "TabButton", TEXT_DARK, off_ink)
	for cls in ["TabBar", "TabContainer"]:
		for k in [["tab_unselected", "tab_normal"], ["tab_hovered", "tab_hover"], ["tab_selected", "tab_active"], ["tab_disabled", "tab_normal"]]:
			t.set_stylebox(k[0], cls, tex_box(k[1], 8, Vector4(14, 6, 14, 8)))
		t.set_stylebox("tab_focus", cls, StyleBoxEmpty.new())
		for k in ["font_selected_color", "font_unselected_color", "font_hovered_color"]:
			t.set_color(k, cls, TEXT_DARK)
		t.set_color("font_disabled_color", cls, off_ink)
	t.set_stylebox("panel", "TabContainer", tex_box("inset", 4, Vector4(12, 12, 12, 12)))

	# ---- text fields
	for cls in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", cls, tex_box("field", 6, Vector4(10, 6, 10, 6)))
		t.set_stylebox("focus", cls, tex_box("field_focus", 6, Vector4(10, 6, 10, 6)))
		t.set_stylebox("read_only", cls, tex_box("field", 6, Vector4(10, 6, 10, 6), Color(0.85, 0.85, 0.85)))
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_placeholder_color", cls, Color8(168, 148, 118))
		t.set_color("caret_color", cls, GOLD_TEXT)
		t.set_color("selection_color", cls, Color8(170, 110, 44, 170))

	# ---- drop-down lists
	t.set_stylebox("panel", "PopupMenu", tex_box("panel_thin", 18, Vector4(14, 14, 14, 14)))
	t.set_stylebox("hover", "PopupMenu", tex_box("button_hover", 8, Vector4(6, 2, 6, 2)))
	t.set_stylebox("separator", "PopupMenu", tex_box("rule", 6))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", TEXT_DARK)
	t.set_color("font_disabled_color", "PopupMenu", Color8(150, 136, 118))
	t.set_color("font_separator_color", "PopupMenu", MUTED)
	t.set_constant("v_separation", "PopupMenu", 8)
	for k in [["checked", "check_on"], ["unchecked", "check_off"], ["radio_checked", "radio_on"], ["radio_unchecked", "radio_off"],
			["checked_disabled", "check_on_disabled"], ["unchecked_disabled", "check_off_disabled"]]:
		t.set_icon(k[0], "PopupMenu", load(UI + k[1] + ".png"))
		t.set_icon(k[0], "CheckBox", load(UI + k[1] + ".png"))

	# ---- descriptions
	t.set_stylebox("panel", "TooltipPanel", tex_box("tip_box", 8, Vector4(12, 9, 12, 10)))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_color("font_shadow_color", "TooltipLabel", Color(0, 0, 0, 0))

	# ---- text
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.55))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_color("default_color", "RichTextLabel", TEXT)
	_label_style(t, "HeadingLabel", title_font(), 18, GOLD)
	_label_style(t, "NumberLabel", bold_font(), 17, TEXT, 4)
	_label_style(t, "SmallLabel", font(), 13, TEXT)
	_label_style(t, "MutedLabel", font(), 14, MUTED)
	_label_style(t, "InkLabel", bold_font(), 15, TEXT_DARK)
	t.set_color("font_shadow_color", "InkLabel", Color(1, 0.94, 0.8, 0.35))

	# ---- switches and boxes to tick
	for cls in ["CheckButton", "CheckBox"]:
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, GOLD_TEXT)
		t.set_color("font_pressed_color", cls, TEXT)
		t.set_color("font_hover_pressed_color", cls, GOLD_TEXT)
		t.set_color("font_focus_color", cls, TEXT)
		t.set_color("font_disabled_color", cls, Color8(150, 136, 118))
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			t.set_stylebox(st, cls, StyleBoxEmpty.new())
	t.set_icon("checked", "CheckButton", load(UI + "toggle_on.png"))
	t.set_icon("unchecked", "CheckButton", load(UI + "toggle_off.png"))
	t.set_icon("checked_disabled", "CheckButton", load(UI + "toggle_on_disabled.png"))
	t.set_icon("unchecked_disabled", "CheckButton", load(UI + "toggle_off_disabled.png"))

	# ---- sliders, bars, scroll bars, rules
	t.set_stylebox("slider", "HSlider", tex_box("bar_frame", 4, Vector4(4, 7, 4, 7)))
	t.set_stylebox("grabber_area", "HSlider", _bar_fill(Color8(224, 160, 66)))
	t.set_stylebox("grabber_area_highlight", "HSlider", _bar_fill(Color8(246, 190, 84)))
	t.set_icon("grabber", "HSlider", load(UI + "grabber.png"))
	t.set_icon("grabber_highlight", "HSlider", load(UI + "grabber_hover.png"))
	t.set_icon("grabber_disabled", "HSlider", load(UI + "grabber.png"))
	t.set_stylebox("background", "ProgressBar", tex_box("bar_frame", 4, Vector4(4, 4, 4, 4)))
	t.set_stylebox("fill", "ProgressBar", _bar_fill(Color8(224, 160, 66)))
	t.set_color("font_color", "ProgressBar", TEXT)
	t.set_color("font_outline_color", "ProgressBar", Color8(30, 20, 14))
	t.set_constant("outline_size", "ProgressBar", 5)
	for cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", cls, tex_box("scroll_track", 4, Vector4(6, 6, 6, 6)))
		t.set_stylebox("scroll_focus", cls, StyleBoxEmpty.new())
		t.set_stylebox("grabber", cls, tex_box("scroll_normal", 4))
		t.set_stylebox("grabber_highlight", cls, tex_box("scroll_hover", 4))
		t.set_stylebox("grabber_pressed", cls, tex_box("scroll_hover", 4))
	t.set_stylebox("separator", "HSeparator", tex_box("rule", 6))
	return t


## A big title in the carved display font with a dark outline.
static func title(text: String, size := 40, color := GOLD) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", title_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color8(40, 26, 18))
	l.add_theme_constant_override("outline_size", maxi(6, size / 5))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 3)
	l.add_theme_constant_override("shadow_offset_y", 3)
	return l


static func apply_cursor() -> void:
	Cursors.set_cursor("arrow", true)
	if not Settings.ui_scale_changed.is_connected(Cursors.refresh):
		Settings.ui_scale_changed.connect(Cursors.refresh)


## A description broken into lines no wider than TIP_WIDTH (Godot's tooltips, and the command buttons' box, never
## break a line themselves: a long one went right across the screen). Lines after a bullet keep its indent.
const TIP_WIDTH := 340.0
static var _tips := {}           # text -> broken text (the top bar sets the same ones several times a second)
static func tip(text: String) -> String:
	if text.length() < 40:
		return text
	if _tips.has(text):
		return _tips[text]
	var theme := get_theme()
	var font: Font = theme.get_font("font", "TooltipLabel")
	var size: int = theme.get_font_size("font_size", "TooltipLabel")
	var out := PackedStringArray()
	for line in text.split("\n"):
		if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= TIP_WIDTH:
			out.append(line)
			continue
		var body: String = line.strip_edges(true, false)
		var lead: String = line.substr(0, line.length() - body.length())
		var indent := lead
		if body.begins_with("•"):
			indent += "     "
		var cur := lead
		var empty := true
		for word in body.split(" "):
			var more: String = cur + ("" if empty else " ") + word
			if not empty and font.get_string_size(more, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > TIP_WIDTH:
				out.append(cur)
				more = indent + word
			cur = more
			empty = false
		out.append(cur)
	if _tips.size() > 300:
		_tips.clear()
	_tips[text] = "\n".join(out)
	return _tips[text]


# ---------------------------------------------------------------- the shared pieces
## A HUD piece or window: cut sandstone blocks (18 thick) round a dark inside. pad: the room kept free inside the frame
## (0: for a title strip or a band that reaches from side to side).
static func stone_panel(pad := 5.0) -> StyleBox:
	return panel_style(pad)


## The same with a slim frame (10 thick), for small things: a strip, a tag, a list.
static func stone_panel_thin() -> StyleBox:
	return tex_box("panel_thin", 18, Vector4(14, 13, 14, 13))


## A dark inset field on a stone panel (a number, a stat, the portrait).
static func inset() -> StyleBox:
	return slot_style()


## The small dark plaque a heading stands on.
static func plaque() -> StyleBox:
	return tex_box("plaque", 8, Vector4(14, 4, 14, 5))


## The strip a description's title stands on, inside a "TooltipPanel" box.
static func tip_title() -> StyleBox:
	return tex_box("tip_title", 4, Vector4(8, 3, 8, 6))


## The narrow painted band along the top of a panel, in a player's colour: rising half suns (24 high). A TeamTrim:
## set its `color` to paint it again.
static func trim(color := Color8(60, 100, 200)) -> TeamTrim:
	var t := TeamTrim.new()
	t.color = color
	return t


## The band where it stands for nobody (menus, under titles).
static func band() -> TeamTrim:
	return trim(BAND)


## The game's sign, a sun rising over the horizon; small: for the corner of a card (researched).
static func ornament(small := false) -> TextureRect:
	var r := TextureRect.new()
	r.texture = load(UI + ("emblem_small.png" if small else "emblem.png"))
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## A clay-tablet button with a pressed-in icon. Sizes: 40 (commands), 28 (small). Theme variation "TabletButton".
## The icon is shown at a whole multiple of its size, so its pixels stay sharp: 24 up to size 51, 48 from 52 on.
static func tablet_button(icon: Texture2D, size := 40) -> Button:
	var b := Button.new()
	b.theme_type_variation = "TabletButton"
	b.icon = icon
	b.expand_icon = true
	if icon != null:
		b.add_theme_constant_override("icon_max_width", icon.get_width() * maxi(1, (size - 4) / icon.get_width()))
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(size, size)
	b.focus_mode = Control.FOCUS_NONE
	return b


## Shows that what a button stands for is on (gold-yellow), for buttons that aren't toggles. Tablets and text buttons.
static func set_active(b: Button, on: bool) -> void:
	var tablet := str(b.theme_type_variation).begins_with("Tablet")
	b.theme_type_variation = ("TabletButton" if tablet else "Button") + ("On" if on else "")


## The red tablet with a cross at a window's top right corner.
static func close_button(size := 28) -> Button:
	var b := tablet_button(load(UI + "cross.png"), size)
	b.theme_type_variation = "CloseButton"
	b.expand_icon = false
	return b


## A whole window: stone with a raised step on its top edge, painted bands, the title strip, the red close tablet on the
## corner. What's in it goes into its `content` (a VBoxContainer); `title`, `color` (the bands) can be changed.
static func window(title: String, on_close: Callable) -> StoneWindow:
	var w := StoneWindow.new()
	w.title = title
	w.closed.connect(on_close)
	return w


## The dark strip along the top of a panel with a name on a thin rule; its `text` can be changed. In a panel with
## stone_panel(0) it reaches from side to side.
static func title_strip(text: String, size := 17) -> TitleStrip:
	var s := TitleStrip.new()
	s.text = text
	s.label.add_theme_font_size_override("font_size", size)
	return s


## A big button of a menu, with carved letters.
static func menu_button(text: String) -> Button:
	var b := Button.new()
	b.theme_type_variation = "WideButton"
	b.text = text
	b.custom_minimum_size = Vector2(140, 42)
	return b


## The button of one page of a window (a toggle: give them all the same group); the open page's is grey.
static func side_tab(text: String, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.theme_type_variation = "SideTab"
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	return b


## One part of a price: the icon over the number. ground: "ok" (green: there's enough), "short" (red) or "plain" (a time).
static func cost_box(icon: Texture2D, text: String, ground := "ok") -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", tex_box("cost_" + ground, 6, Vector4(6, 5, 6, 3)))
	p.custom_minimum_size = Vector2(44, 0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(v)
	var r := TextureRect.new()
	r.texture = icon
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(r)
	var l := label(text, "NumberLabel")
	l.add_theme_font_size_override("font_size", 15)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	return p


## A choice between two words: No [ ] Yes. Its `switch` is the CheckButton (toggled, button_pressed, disabled).
static func word_switch(off_word: String, on_word: String, on := false) -> WordSwitch:
	var w := WordSwitch.new()
	w.set_words(off_word, on_word)
	w.switch.button_pressed = on
	return w


## A life bar: set_life(now, full); green, yellow, red by itself. `numbers`: writes "35 / 60" on it.
static func life_bar(numbers := false) -> LifeBar:
	var b := LifeBar.new()
	b.numbers = numbers
	b.custom_minimum_size = Vector2(60, 20 if numbers else 12)
	return b


## The stone the small map lies in, for the bottom left corner of the screen. MAP_HOLE: where the diamond goes on it.
## MAP_BUTTONS: places for small (28) buttons on its foot: two at the left, two at the right.
const MAP_HOLE := Rect2(4, 8, 240, 120)
const MAP_BUTTONS := [Vector2(6, 114), Vector2(37, 114), Vector2(187, 114), Vector2(218, 114)]
static func map_stone() -> TextureRect:
	var r := TextureRect.new()
	r.texture = load(UI + "map_stone.png")
	r.stretch_mode = TextureRect.STRETCH_KEEP
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## A text in one of the styles: "HeadingLabel" (carved gold capitals), "NumberLabel" (bold, outlined), "SmallLabel",
## "MutedLabel", "InkLabel" (dark, on clay or bare stone), or "" for plain text.
static func label(text: String, style := "") -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = style
	return l


## A heading on its plaque with a thin rule running out to both sides.
static func heading(text: String, size := 18) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", plaque())
	var l := label(text, "HeadingLabel")
	l.add_theme_font_size_override("font_size", size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	row.add_child(rule())
	row.add_child(p)
	row.add_child(rule())
	return row


## A thin line with a bead at both ends, as long as there's room.
static func rule() -> Control:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", tex_box("rule", 6))
	p.custom_minimum_size = Vector2(16, 10)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p
