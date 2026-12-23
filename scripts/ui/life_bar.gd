class_name LifeBar
extends Control
## A life bar in a bronze frame (UITheme.life_bar): green, yellow under two thirds, red under one third.

static var _frame: StyleBox
static var _fill: StyleBoxTexture

var numbers := false
var _now := 1.0
var _full := 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_life(now: float, full: float) -> void:
	if now == _now and full == _full:
		return
	_now = now
	_full = full
	queue_redraw()


func _draw() -> void:
	if _frame == null:
		_frame = UITheme.tex_box("bar_frame", 4)
		_fill = UITheme.tex_box("bar_fill", 2)
		_fill.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	draw_style_box(_frame, Rect2(Vector2.ZERO, size))
	var part := clampf(_now / maxf(_full, 1.0), 0.0, 1.0)
	var wide := roundf((size.x - 8.0) * part)
	if _now > 0.0:
		_fill.modulate_color = UITheme.LIFE_GOOD if part > 0.66 else (UITheme.LIFE_HALF if part > 0.33 else UITheme.LIFE_LOW)
		draw_style_box(_fill, Rect2(4, 4, maxf(wide, 4.0), size.y - 8.0))
	if numbers:
		var text := "%d / %d" % [ceili(_now), roundi(_full)]
		var f := UITheme.bold_font()
		var y := roundf((size.y + f.get_ascent(14) - f.get_descent(14)) / 2.0)
		draw_string_outline(f, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 14, 5, Color8(30, 20, 14))
		draw_string(f, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 14, UITheme.TEXT)
