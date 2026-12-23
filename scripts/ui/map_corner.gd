extends Control
## The lower right corner of the screen: the small map (minimap.gd) set into cut stone, with small tablets at its foot:
## zooming the view at the left, villagers without a job at the right. The stone catches the mouse; beside it the game
## is played as ever. The picture and where things lie in it: tools/art/gen_map_corner.py.

const SIZE := Vector2(240, 128)
const MAP := Rect2(8, 6, 224, 112)
const TABLET := 28.0
const ICON := 24.0

var minimap: Control
var zoom_out: Button
var zoom_in: Button
var next_idle: Button
var all_idle: Button
var idle_count: Label          # on the last one
var _stone: BitMap             # where there is stone, a bit a pixel


func _init(map: Control) -> void:
	minimap = map
	custom_minimum_size = SIZE
	pivot_offset = SIZE           # (hud.gd scales it: it grows out of the corner of the screen)
	mouse_filter = Control.MOUSE_FILTER_STOP
	minimap.position = MAP.position
	minimap.custom_minimum_size = MAP.size
	minimap.size = MAP.size
	add_child(minimap)
	var tex: Texture2D = load(WindowParts.UI + "map_corner.png")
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
	zoom_out = _tablet("zoom_out", 2.0)
	zoom_in = _tablet("zoom_in", 4.0 + TABLET)
	next_idle = _tablet("idle", SIZE.x - 6.0 - TABLET * 2.0)
	all_idle = _tablet("group", SIZE.x - 4.0 - TABLET)
	idle_count = UITheme.label("0", "NumberLabel")
	idle_count.add_theme_font_size_override("font_size", 14)
	idle_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	idle_count.position = Vector2(0, TABLET - 17)
	idle_count.size = Vector2(TABLET, 17)
	all_idle.add_child(idle_count)


func _tablet(sign_name: String, x: float) -> Button:
	var b := UITheme.tablet_button(null, int(TABLET))
	b.position = Vector2(x, SIZE.y - TABLET - 3.0)
	b.size = Vector2(TABLET, TABLET)
	# (the picture lies on the tablet by itself: inside the button's own margins it would be squeezed off its pixels)
	var ic := WindowParts.icon(UIIcons.ui_icon(sign_name), ICON)
	ic.position = Vector2(2, 1)
	ic.size = Vector2(ICON, ICON)
	b.add_child(ic)
	add_child(b)
	return b


## Stone (and the map in it) only. The outermost pixels let a resting mouse through, so that pushing it into the
## corner of the screen still scrolls the view; a click there is the stone's like everywhere else.
func _has_point(p: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return false
	if (p.x >= size.x - 2.0 or p.y >= size.y - 2.0) and Input.get_mouse_button_mask() == 0:
		return false
	return _stone == null or _stone.get_bitv(Vector2i(p)) or minimap._has_point(p - minimap.position)
