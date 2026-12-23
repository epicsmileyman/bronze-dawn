class_name StoneWindow
extends RefCounted
## What the windows over the game (market, scoreboard, full map, bug note) have in common, made of UITheme's pieces:
## the head with its painted band and the red close button, icons, small texts, words on dark fields.

const UI := "res://mods/core/sprites/ui/"


## One of the small pressed-in signs (tools/art/gen_map_corner.py): zoom_in, zoom_out, map, close, arrow, sun.
static func sign_tex(name: String) -> Texture2D:
	return load(UI + "sign_" + name + ".png")


## The top of a window: the band in the player's colour, the heading in the middle, the close button at the right end.
static func head(text: String, slot: int, on_close: Callable) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(UITheme.trim(Mods.team_color(slot)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	var x := close_button(on_close)
	var pad := Control.new()             # (as wide as the button: the heading stands in the very middle)
	pad.custom_minimum_size = x.custom_minimum_size
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(pad)
	var h := UITheme.heading(text, 22)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(h)
	row.add_child(x)
	return v


## The red tablet that closes a window.
static func close_button(on_close: Callable) -> Button:
	var b := UITheme.tablet_button(sign_tex("close"), 32)
	b.tooltip_text = "Close (Esc)"
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var s := StyleBoxFlat.new()
		s.bg_color = Color8(158, 52, 38) if st == "normal" else (Color8(196, 74, 52) if st == "hover" else Color8(116, 34, 28))
		s.border_color = Color8(74, 24, 20)
		s.set_border_width_all(2)
		s.set_content_margin_all(5)
		b.add_theme_stylebox_override(st, s)
	b.pressed.connect(on_close)
	return b


## A picture at a fixed size, its pixels kept sharp.
static func icon(t: Texture2D, px: float) -> TextureRect:
	var r := TextureRect.new()
	r.texture = t
	r.custom_minimum_size = Vector2(px, px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func label(text: String, size := 15, color := UITheme.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## A dark field (UITheme.inset) with a row inside: returns the row; its parent is the field.
static func field(sep := 8) -> HBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.inset())
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", sep)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)
	return row


## A tablet with words on it: a choice that stays pressed (toggle) or a plain button.
static func word_tablet(text: String, min_size: Vector2, toggle := false) -> Button:
	var b := UITheme.tablet_button(null, 28)
	b.text = text
	b.custom_minimum_size = min_size
	b.toggle_mode = toggle
	return b
