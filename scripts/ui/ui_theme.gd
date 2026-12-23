class_name UITheme
extends RefCounted
## Builds the game's look from the pixel-art pieces in sprites/ui (made by tools/art/gen_art.py):
## white marble panels with gold trim, gold-leaf buttons, dark marble icon slots, an egg-and-dart band
## (made by tools/art/gen_marble_ui.py).

const UI := "res://mods/core/sprites/ui/"
const TEXT := Color8(240, 226, 190)        # cream: text on the dark marble
const TEXT_LIGHT := Color8(240, 226, 190)  # text over the map or on dark marble (always with a dark outline)
const TEXT_DARK := Color8(40, 26, 16)      # ink on gold
const GOLD := Color8(240, 196, 100)        # bright gold: titles and outlined HUD numbers
const GOLD_TEXT := Color8(240, 196, 100)   # gold for plain text on the marble
const MUTED := Color8(190, 168, 130)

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


static func tex_box(name: String, margin: int, content: Vector4 = Vector4(-1, -1, -1, -1), tint := Color.WHITE) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = load(UI + name + ".png")
	s.set_texture_margin_all(margin)
	if content.x >= 0:
		s.content_margin_left = content.x
		s.content_margin_top = content.y
		s.content_margin_right = content.z
		s.content_margin_bottom = content.w
	s.modulate_color = tint
	return s


static func panel_style() -> StyleBoxTexture:
	var s := tex_box("panel", 16, Vector4(20, 18, 20, 18))
	s.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	s.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	return s


static func slot_style(tint := Color.WHITE) -> StyleBoxTexture:
	return tex_box("slot", 8, Vector4(4, 4, 4, 4), tint)


static func build() -> Theme:
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 16

	t.set_stylebox("panel", "PanelContainer", panel_style())
	t.set_stylebox("panel", "Panel", panel_style())

	var bpad := Vector4(12, 6, 12, 8)
	for cls in ["Button", "OptionButton"]:
		t.set_stylebox("normal", cls, tex_box("button_normal", 8, bpad))
		t.set_stylebox("hover", cls, tex_box("button_hover", 8, bpad))
		t.set_stylebox("pressed", cls, tex_box("button_pressed", 8, Vector4(12, 8, 12, 6)))
		t.set_stylebox("disabled", cls, tex_box("button_disabled", 8, bpad))
		t.set_stylebox("focus", cls, StyleBoxEmpty.new())
		t.set_stylebox("hover_pressed", cls, tex_box("button_pressed", 8, Vector4(12, 8, 12, 6)))
		t.set_color("font_color", cls, TEXT_DARK)
		t.set_color("font_hover_color", cls, Color8(30, 16, 8))
		t.set_color("font_pressed_color", cls, Color8(30, 16, 8))
		t.set_color("font_hover_pressed_color", cls, Color8(30, 16, 8))
		t.set_color("font_focus_color", cls, TEXT_DARK)
		t.set_color("font_disabled_color", cls, Color8(70, 60, 50))

	# square icon buttons in the game HUD: recessed bronze-rimmed slots
	t.set_type_variation("IconButton", "Button")
	t.set_stylebox("normal", "IconButton", slot_style())
	t.set_stylebox("hover", "IconButton", slot_style(Color(1.35, 1.25, 1.05)))
	t.set_stylebox("pressed", "IconButton", slot_style(Color(0.8, 0.7, 0.6)))
	t.set_stylebox("hover_pressed", "IconButton", slot_style(Color(0.8, 0.7, 0.6)))
	t.set_stylebox("disabled", "IconButton", slot_style(Color(0.7, 0.62, 0.55)))
	t.set_color("font_color", "IconButton", TEXT_LIGHT)
	t.set_color("font_hover_color", "IconButton", GOLD)
	t.set_color("font_outline_color", "IconButton", Color.BLACK)
	t.set_constant("outline_size", "IconButton", 4)
	t.set_color("icon_disabled_color", "IconButton", Color(0.45, 0.4, 0.36))

	# clay tablets with a pressed-in icon (UITheme.tablet_button)
	t.set_type_variation("TabletButton", "Button")
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		t.set_stylebox(st, "TabletButton", _flat(Color8(206, 170, 118) if st == "normal" else (Color8(232, 200, 146) if st == "hover" else
			(Color8(214, 200, 96) if st != "disabled" else Color8(128, 122, 116))), Color8(92, 62, 40), 3))

	t.set_stylebox("normal", "LineEdit", tex_box("field", 6, Vector4(10, 6, 10, 6)))
	t.set_stylebox("focus", "LineEdit", tex_box("field", 6, Vector4(10, 6, 10, 6), Color(1.2, 1.1, 0.9)))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color8(150, 128, 100))
	t.set_color("caret_color", "LineEdit", GOLD_TEXT)
	t.set_color("selection_color", "LineEdit", Color8(150, 100, 40, 160))

	t.set_stylebox("panel", "PopupMenu", panel_style())
	t.set_stylebox("hover", "PopupMenu", tex_box("button_hover", 8, Vector4(6, 2, 6, 2)))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", TEXT_DARK)

	t.set_stylebox("panel", "TooltipPanel", tex_box("papyrus", 6, Vector4(10, 8, 10, 8)))
	t.set_color("font_color", "TooltipLabel", TEXT_DARK)
	t.set_color("font_shadow_color", "TooltipLabel", Color(0, 0, 0, 0))

	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.55))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)

	t.set_color("font_color", "CheckButton", TEXT)
	t.set_color("font_hover_color", "CheckButton", GOLD_TEXT)
	t.set_color("font_pressed_color", "CheckButton", TEXT)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		t.set_stylebox(st, "CheckButton", StyleBoxEmpty.new())
	# gold / grey switches (Godot's own are white: invisible on the marble)
	t.set_icon("checked", "CheckButton", load(UI + "toggle_on.png"))
	t.set_icon("unchecked", "CheckButton", load(UI + "toggle_off.png"))
	t.set_icon("checked_disabled", "CheckButton", load(UI + "toggle_on_disabled.png"))
	t.set_icon("unchecked_disabled", "CheckButton", load(UI + "toggle_off_disabled.png"))

	var track := tex_box("bar_bg", 4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", tex_box("bar_fill", 4))
	t.set_stylebox("grabber_area_highlight", "HSlider", tex_box("bar_fill", 4))
	t.set_icon("grabber", "HSlider", load(UI + "grabber.png"))
	t.set_icon("grabber_highlight", "HSlider", load(UI + "grabber.png"))

	t.set_stylebox("background", "ProgressBar", tex_box("bar_bg", 4))
	t.set_stylebox("fill", "ProgressBar", tex_box("bar_fill", 4))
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


static func ornament() -> TextureRect:
	var r := TextureRect.new()
	r.texture = load(UI + "sun.png")
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	return r


static func band() -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxTexture.new()
	s.texture = load(UI + "band.png")
	s.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	p.add_theme_stylebox_override("panel", s)
	p.custom_minimum_size = Vector2(0, 24)
	return p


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


# ---------------------------------------------------------------- the stone look (docs/UI_STYLE.md)
# Every window and HUD piece is made of these; only this file knows which pictures and margins they use.
const STONE_DARK := Color8(70, 58, 50)          # inside of a panel
const STONE_DARKER := Color8(46, 38, 34)        # inset fields: numbers, stats, plaques
const STONE_LINE := Color8(206, 190, 160)       # thin rules and plaque edges


static func _flat(bg: Color, edge: Color, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(2)
	s.set_content_margin_all(pad)
	return s


## A HUD piece or window: cut stone blocks round a dark inside.
static func stone_panel() -> StyleBox:
	return _flat(STONE_DARK, STONE_LINE, 12)


## A dark inset field on a stone panel (a number, a stat, the portrait).
static func inset() -> StyleBox:
	return _flat(STONE_DARKER, Color8(28, 22, 20), 4)


## The small dark plaque a heading stands on.
static func plaque() -> StyleBox:
	return _flat(STONE_DARKER, STONE_LINE, 6)


## The narrow painted band along the top of a panel, in a player's colour (24 high at most).
static func trim(_color := Color8(60, 100, 200)) -> Control:
	return band()


## A clay-tablet button with a pressed-in icon. Sizes: 40 (commands), 28 (small). Theme variation "TabletButton".
static func tablet_button(icon: Texture2D, size := 40) -> Button:
	var b := Button.new()
	b.theme_type_variation = "TabletButton"
	b.icon = icon
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(size, size)
	b.focus_mode = Control.FOCUS_NONE
	return b


## A heading on its plaque with a thin rule running out to both sides.
static func heading(text: String, size := 18) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 3:
		if i == 1:
			var p := PanelContainer.new()
			p.add_theme_stylebox_override("panel", plaque())
			var l := title(text, size)
			p.add_child(l)
			row.add_child(p)
		else:
			var r := ColorRect.new()
			r.color = STONE_LINE
			r.custom_minimum_size = Vector2(24, 1)
			r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(r)
	return row
