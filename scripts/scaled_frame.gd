class_name ScaledFrame
extends Texture2D
## One picture out of a sheet of small (native pixel size) pictures, drawn twice as big: the art is
## pixel art made of 2x2 blocks, so the sheets keep each art pixel once (a quarter of the memory and
## file size) and the drawing doubles it back. Behaves like a normal texture of the full size for
## drawing; for reading pixels use full_image() (Texture2D.get_image() can't be overridden).
## Made by Mods.tex() for paths like ".../tc_2_turn.png#37" (frame 37 of a 16-wide sheet).

var sheet: Texture2D
var region: Rect2
var _img: Image = null


func _init(s: Texture2D = null, r: Rect2 = Rect2()) -> void:
	sheet = s
	region = r


func _get_width() -> int:
	return int(region.size.x) * 2


func _get_height() -> int:
	return int(region.size.y) * 2


func _has_alpha() -> bool:
	return true


func _is_pixel_opaque(x: int, y: int) -> bool:
	var img := full_image()
	return img != null and x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height() and img.get_pixel(x, y).a > 0.5


func _draw(ci: RID, pos: Vector2, modulate: Color, transpose: bool) -> void:
	RenderingServer.canvas_item_add_texture_rect_region(ci, Rect2(pos, region.size * 2.0), sheet.get_rid(), region, modulate, transpose)


func _draw_rect(ci: RID, rect: Rect2, _tile: bool, modulate: Color, transpose: bool) -> void:
	RenderingServer.canvas_item_add_texture_rect_region(ci, rect, sheet.get_rid(), region, modulate, transpose)


func _draw_rect_region(ci: RID, rect: Rect2, src: Rect2, modulate: Color, transpose: bool, _clip_uv: bool) -> void:
	var r := Rect2(region.position + src.position / 2.0, src.size / 2.0)
	RenderingServer.canvas_item_add_texture_rect_region(ci, rect, sheet.get_rid(), r, modulate, transpose)


## The picture at full size, as an image (made once).
func full_image() -> Image:
	if _img == null:
		var s := sheet.get_image()
		if s == null:
			return null
		if s.is_compressed():
			s.decompress()
		_img = s.get_region(Rect2i(region))
		_img.convert(Image.FORMAT_RGBA8)
		_img.resize(int(region.size.x) * 2, int(region.size.y) * 2, Image.INTERPOLATE_NEAREST)
	return _img
