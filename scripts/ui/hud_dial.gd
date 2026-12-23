class_name HudDial
extends Control
## The big round dial in the middle of the resource bar: a stone ring (sprites/ui/hud_dial.png, made by
## tools/art/gen_hud_top.py) with a groove that fills up with colour: how long the food lasts.
## The coloured part is made of whole art pixels and drawn again only when one more of them fills or empties.

const ART := 58                 # the picture's size in art pixels (2 screen pixels each), and its groove
const GROOVE_OUT := 24.0
const GROOVE_IN := 20.5

static var _ring_px: Array = []  # [angle 0..1 clockwise from the top, pixel, on the lit outer edge?], in that order

var _ring := Image.create(ART, ART, false, Image.FORMAT_RGBA8)
var _ring_tex: ImageTexture
var _filled := -1
var _colour := Color.WHITE


func _init() -> void:
	custom_minimum_size = Vector2(ART, ART) * 2.0
	size = custom_minimum_size
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _ring_px.is_empty():
		var c := (ART - 1) / 2.0
		for y in ART:
			for x in ART:
				var d := Vector2(x - c, y - c)
				if d.length() <= GROOVE_OUT and d.length() > GROOVE_IN:
					_ring_px.append([fposmod(d.angle() + PI / 2.0, TAU) / TAU, Vector2i(x, y), d.length() > GROOVE_OUT - 1.2])
		_ring_px.sort_custom(func(a, b): return a[0] < b[0])
	_ring_tex = ImageTexture.create_from_image(_ring)


## part: 0 empty .. 1 full.
func set_ring(part: float, colour: Color) -> void:
	var n := int(round(clampf(part, 0.0, 1.0) * _ring_px.size()))
	if n == _filled and colour == _colour:
		return
	_filled = n
	_colour = colour
	_ring.fill(Color.TRANSPARENT)
	for i in n:
		_ring.set_pixelv(_ring_px[i][1], colour.lightened(0.3) if _ring_px[i][2] else colour)
	_ring_tex.update(_ring)
	queue_redraw()


func _draw() -> void:
	var all := Rect2(Vector2.ZERO, size)
	draw_texture_rect(preload("res://mods/core/sprites/ui/hud_dial.png"), all, false)
	draw_texture_rect(_ring_tex, all, false)


## Only the round part is the dial: beside it the mouse is on the map.
func _has_point(p: Vector2) -> bool:
	return p.distance_to(size / 2.0) <= size.x / 2.0
