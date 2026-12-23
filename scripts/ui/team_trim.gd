class_name TeamTrim
extends Control
## The painted band of rising half suns in a player's colour (UITheme.trim). Two pictures that repeat along it: the
## paint, tinted, and over it the lines and suns, which are always the same. A sun stands in the middle.

const HIGH := 24.0
const PAINT: Texture2D = preload("res://mods/core/sprites/ui/trim_paint.png")
const LINES: Texture2D = preload("res://mods/core/sprites/ui/trim_lines.png")

var color := Color.WHITE:
	set(c):
		if c != color:
			color = c
			queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(0, HIGH)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED


func _draw() -> void:
	var from := roundf((PAINT.get_width() - size.x) / 4.0) * 2.0      # (whole art pixels)
	var src := Rect2(from, 0, size.x, HIGH)
	draw_texture_rect_region(PAINT, Rect2(0, 0, size.x, HIGH), src, color)
	draw_texture_rect_region(LINES, Rect2(0, 0, size.x, HIGH), src)
