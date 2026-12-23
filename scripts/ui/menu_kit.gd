class_name MenuKit
extends RefCounted
## What the menus (main menu, lobby, settings, pause menu) share on top of UITheme's pieces: wide clay buttons with
## an icon and a carved name, and the dark strips that hold one option each.


## A wide clay button with an icon and a carved name.
static func wide_button(text: String, icon := "", height := 46, font_size := 17) -> Button:
	var b := UITheme.menu_button(text)
	b.custom_minimum_size = Vector2(0, height)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if icon != "":
		b.icon = UIIcons.ui_icon(icon)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_constant_override("h_separation", 12)
	b.add_theme_font_override("font", UITheme.title_font())
	b.add_theme_font_size_override("font_size", font_size)
	# (reached with the keyboard: a bright line round it)
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = UITheme.GOLD
	ring.set_border_width_all(2)
	ring.set_expand_margin_all(2)
	b.add_theme_stylebox_override("focus", ring)
	return b


## Lights a wide button up in gold (the open window, Start) or back to plain clay.
static func light(b: Button, on: bool) -> void:
	b.theme_type_variation = "ButtonOn" if on else "WideButton"


## A dark strip across the window; returns the row inside it. Its parent is the strip itself.
static func strip(parent: Control, height := 38) -> HBoxContainer:
	var row := WindowParts.field()
	var p: PanelContainer = row.get_parent()
	var face := UITheme.inset()
	face.content_margin_left = 6
	face.content_margin_right = 8
	p.add_theme_stylebox_override("panel", face)
	p.custom_minimum_size = Vector2(0, height)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(p)
	return row


## A strip for one option: icon, name, and room for its control on the right.
static func option_row(parent: Control, text: String, icon: String, tip := "") -> HBoxContainer:
	var row := strip(parent)
	row.add_child(icon_box(icon))
	var l := Label.new()
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	l.tooltip_text = UITheme.tip(tip)
	l.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	return row


## An icon on dark ground: the coloured ones as they are, the pressed-in ones on a small clay tablet.
static func icon_box(name: String) -> Control:
	var tex := UIIcons.ui_icon(name)
	var pic := WindowParts.icon(tex, 32.0 if tex.get_width() == 16 else 24.0)
	pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var box := PanelContainer.new()
	var face: StyleBox = StyleBoxEmpty.new()
	if not (name.begins_with("stat_") or name.begins_with("res_") or name.begins_with("season_")):
		face = UITheme.tex_box("button_normal", 8, Vector4(3, 2, 3, 4))
	box.add_theme_stylebox_override("panel", face)
	box.custom_minimum_size = Vector2(32, 30)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(pic)
	return box


## BRONZE DAWN under the rising sun (tools/art/gen_menu_ui.py).
static func logo() -> TextureRect:
	var r := TextureRect.new()
	r.texture = load(UITheme.UI + "menu_logo.png")
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
