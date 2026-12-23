class_name MenuKit
extends RefCounted
## What the menus (main menu, lobby, settings, pause menu) share on top of UITheme's pieces: wide clay
## tablets with a carved name, the signs on them, and the dark strips that hold one option each.
## Pictures: tools/art/gen_menu_ui.py.

const ICONS := ["one", "many", "wheel", "gate", "back", "column", "flag", "picture", "horn", "hand", "sword", "renew",
	"glass", "land", "size", "ore", "jar", "seasons", "storm", "eye", "people", "chain", "seed"]     # (the sheet's order)
const CELL := 32
const INK := Color8(44, 24, 14)

static var _signs := {}
static var _slabs := {}


## A sign from the menus' sheet: pressed into clay, or in bronze for dark ground.
static func sign_tex(name: String, bronze := false) -> Texture2D:
	var key := name + ("+" if bronze else "")
	if not _signs.has(key):
		var a := AtlasTexture.new()
		a.atlas = load(UITheme.UI + "menu_icons.png")
		a.region = Rect2(ICONS.find(name) * CELL, CELL if bronze else 0, CELL, CELL)
		_signs[key] = a
	return _signs[key]


static func sign(name: String, bronze := false) -> TextureRect:
	return picture(sign_tex(name, bronze), Vector2(CELL, CELL))


## A pixel-art picture at a fixed size.
static func picture(tex: Texture2D, size: Vector2) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.custom_minimum_size = size
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## A clay tablet's face: "normal", "hover", "pressed" (gold: also the open tab) or "disabled".
static func slab(state: String) -> StyleBoxTexture:
	if not _slabs.has(state):
		var s := UITheme.tex_box("slab_" + state, 16, Vector4(14, 5, 14, 7) if state != "pressed" else Vector4(14, 7, 14, 5))
		s.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
		_slabs[state] = s
	return _slabs[state]


## A wide clay tablet with a sign and a carved name.
static func slab_button(text: String, icon := "", height := 48, font_size := 19) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, height)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if icon != "":
		b.icon = sign_tex(icon)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_constant_override("h_separation", 12)
	b.add_theme_font_override("font", UITheme.title_font())
	b.add_theme_font_size_override("font_size", font_size)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, INK)
	b.add_theme_color_override("font_disabled_color", Color8(74, 66, 60))
	# (reached with the keyboard: a bright line round it)
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = UITheme.GOLD
	ring.set_border_width_all(2)
	ring.set_corner_radius_all(6)
	ring.set_expand_margin_all(2)
	b.add_theme_stylebox_override("focus", ring)
	light(b, false)
	return b


## Lights a tablet up in gold (the open tab, the Start button) or back to plain clay.
static func light(b: Button, on: bool) -> void:
	b.add_theme_stylebox_override("normal", slab("pressed" if on else "normal"))
	b.add_theme_stylebox_override("hover", slab("pressed" if on else "hover"))
	b.add_theme_stylebox_override("pressed", slab("pressed"))
	b.add_theme_stylebox_override("hover_pressed", slab("pressed"))
	b.add_theme_stylebox_override("disabled", slab("disabled"))


## A dark strip across the window; returns the row inside it. Its parent is the strip itself.
static func strip(parent: Control, height := 38) -> HBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.inset())
	p.custom_minimum_size = Vector2(0, height)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	p.add_child(row)
	return row


## A strip for one option: (sign,) name, and room for its control on the right.
static func option_row(parent: Control, text: String, icon := "", tip := "") -> HBoxContainer:
	var row := strip(parent)
	if icon != "":
		row.add_child(sign(icon, true))
	else:
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(2, 0)
		row.add_child(gap)
	var l := Label.new()
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = icon != ""
	l.tooltip_text = UITheme.tip(tip)
	l.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	return row


## Small quiet text.
static func small(text: String, size := 13, color := UITheme.MUTED) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
