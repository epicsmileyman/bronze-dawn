extends Control
## The lower left corner of the screen: the small map (minimap.gd) set into a corner of cut stone, with the tablets
## for zooming the view and for the full map. The stone catches the mouse; beside it the game is played as ever.
## The picture and where things lie in it: tools/art/gen_map_corner.py.

const SIZE := Vector2(278, 144)
const MAP := Rect2(8, 10, 256, 128)
const TABLET := 26

var minimap: Control
var zoom_out: Button
var zoom_in: Button
var full_map: Button
var _stone: BitMap             # where there is stone, a bit a pixel


func _init(map: Control) -> void:
	minimap = map
	custom_minimum_size = SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	minimap.position = MAP.position
	minimap.custom_minimum_size = MAP.size
	minimap.size = MAP.size
	add_child(minimap)
	var tex: Texture2D = load(StoneWindow.UI + "map_corner.png")
	var img := tex.get_image()
	if img != null:
		_stone = BitMap.new()
		_stone.create_from_image_alpha(img, 0.5)
	# (over the map: its jagged edge lies under the rim)
	var stone := TextureRect.new()
	stone.texture = tex
	stone.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	stone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stone)
	zoom_out = _tablet("zoom_out", Vector2(5, SIZE.y - TABLET - 4))
	zoom_in = _tablet("zoom_in", Vector2(5 + TABLET + 3, SIZE.y - TABLET - 4))
	full_map = _tablet("map", Vector2(SIZE.x - TABLET - 5, SIZE.y - TABLET - 4))


func _tablet(sign_name: String, at: Vector2) -> Button:
	var b := UITheme.tablet_button(StoneWindow.sign_tex(sign_name), TABLET)
	b.position = at
	b.size = Vector2(TABLET, TABLET)
	add_child(b)
	return b


## Stone (and the map in it) only. The outermost pixels let a resting mouse through, so that pushing it into the
## corner of the screen still scrolls the view; a click there is the stone's like everywhere else.
func _has_point(p: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return false
	if (p.x < 2.0 or p.y >= size.y - 2.0) and Input.get_mouse_button_mask() == 0:
		return false
	return _stone == null or _stone.get_bitv(Vector2i(p)) or minimap._has_point(p - minimap.position)
