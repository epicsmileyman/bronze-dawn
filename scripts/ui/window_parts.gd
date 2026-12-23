class_name WindowParts
extends RefCounted
## What the windows over the game (market, scoreboard, full map, bug note) have in common besides their stone frame
## (StoneWindow): the veil behind, icons, small texts, dark fields.

const UI := "res://mods/core/sprites/ui/"


## Makes `w` a stone window (StoneWindow) and returns the box its contents go into.
static func dress(w: PanelContainer, text: String, slot: int, on_close: Callable) -> VBoxContainer:
	w.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var stone := UITheme.window(text, on_close)
	stone.color = Mods.team_color(slot)
	stone.close.tooltip_text = "Close (Esc)"
	w.add_child(stone)
	return stone.content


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
