class_name StoneWindow
extends PanelContainer
## A window (UITheme.window): a stone frame with a raised step in the middle of its top edge, a painted band and the
## title strip under it, the red close tablet on the top right corner, a second band at the bottom. Fill `content`.

signal closed

const STEP_UP := 10.0          # how far the step stands above the top edge
static var _step: StyleBoxTexture

var content := VBoxContainer.new()
var close: Button
var title: String:
	set(t):
		_strip.text = t
	get:
		return _strip.text
var color := UITheme.BAND:
	set(c):
		color = c
		for b in _bands:
			b.color = c

var _strip := UITheme.title_strip("", 18)
var _bands: Array[TeamTrim] = [UITheme.band(), UITheme.band()]


func _init() -> void:
	theme = UITheme.get_theme()
	add_theme_stylebox_override("panel", UITheme.stone_panel(0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	add_child(v)
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 12)
	m.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	m.add_child(content)
	for c in [_bands[0], _strip, m, _bands[1]]:
		v.add_child(c)
	# (over everything, at the frame's own corner: the panel lays its children out inside the frame)
	var over := Control.new()
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(over)
	close = UITheme.close_button(32)
	close.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	close.offset_right = UITheme.FRAME + 6.0
	close.offset_left = close.offset_right - 32.0
	close.offset_top = -UITheme.FRAME - 6.0
	close.offset_bottom = close.offset_top + 32.0
	close.pressed.connect(func(): closed.emit())
	over.add_child(close)


func _draw() -> void:
	if _step == null:
		_step = UITheme.tex_box("step", 48)
		_step.texture_margin_top = 0
		_step.texture_margin_bottom = 0
	var wide := maxf(roundf(size.x * 0.2) * 2.0, 144.0)
	draw_style_box(_step, Rect2(roundf((size.x - wide) / 4.0) * 2.0, -STEP_UP, wide, 22))
