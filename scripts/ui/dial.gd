class_name Dial
extends TextureProgressBar
## The big round dial (96x96): a stone ring with a groove that fills clockwise from the top. `value` 0..1 is how full it
## is, `colour` what it is filled with. What it is about (icon, number) goes on its dark face: FACE is the room there.

const FACE := Rect2(23, 23, 50, 50)

var colour := UITheme.LIFE_GOOD:
	set(c):
		colour = c
		tint_progress = c


func _init() -> void:
	texture_under = preload("res://mods/core/sprites/ui/dial.png")
	texture_progress = preload("res://mods/core/sprites/ui/dial_fill.png")
	fill_mode = TextureProgressBar.FILL_CLOCKWISE
	min_value = 0.0
	max_value = 1.0
	step = 0.0
	tint_progress = colour
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
