class_name StoneWindow
extends RefCounted
## What the windows over the game (market, scoreboard, full map, bug note) have in common, made of UITheme's pieces:
## the stone round them with its band, name and close button, the veil behind, icons, small texts, dark fields.

const UI := "res://mods/core/sprites/ui/"


## Makes `w` a stone window and returns the box its contents go into. From the top: a raised step on the stone, the band
## in the player's colour with the red close button at its end, the dark strip with the name on a rule; the band again
## at the foot.
static func dress(w: PanelContainer, text: String, slot: int, on_close: Callable) -> VBoxContainer:
	w.add_theme_stylebox_override("panel", UITheme.stone_panel())
	var step: Texture2D = load(UI + "window_step.png")
	w.draw.connect(func(): w.draw_texture(step, Vector2(floorf((w.size.x - step.get_width()) / 2.0), -14)))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	w.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	v.add_child(top)
	var band := UITheme.trim(Mods.team_color(slot))
	band.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(band)
	var x := UITheme.close_button()
	x.tooltip_text = "Close (Esc)"
	x.pressed.connect(on_close)
	top.add_child(x)
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UITheme.inset())
	v.add_child(strip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	strip.add_child(row)
	row.add_child(_rule())
	var name := UITheme.label(text, "HeadingLabel")
	name.add_theme_font_size_override("font_size", 20)
	row.add_child(name)
	row.add_child(_rule())
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	v.add_child(UITheme.trim(Mods.team_color(slot)))
	return body


static func _rule() -> HSeparator:
	var r := HSeparator.new()
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return r


## The dark veil over the game and the rest of the interface while the window `w`, standing in `place`, is open.
static func veil(w: Control, place: Control) -> void:
	var c := ColorRect.new()
	c.color = Color(0.05, 0.03, 0.02, 0.62)
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE       # (clicks beside a window reach the game, as ever)
	c.visible = w.visible
	place.get_parent().add_child(c)
	place.get_parent().move_child(c, place.get_index())
	w.visibility_changed.connect(func(): c.visible = w.visible)


## A resource's picture for a dark ground: the interface's own, or the one its mod brings. small: 16 pixels, not 24.
static func res_icon(r: String, small := false) -> Texture2D:
	var name := "res_" + r + ("_s" if small else "")
	if ResourceLoader.exists(UIIcons.DIR + name + ".png"):
		return UIIcons.ui_icon(name)
	return Mods.tex(Mods.data.game.get("resource_icons", {}).get(r, ""))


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
