extends Control
## The numbers of what is selected: bars (life, building, making something) with their text on them, and under
## them small stats, a picture and a number each, on a dark field. All drawn by this one control.

const BAR_H := 18.0
const ROW_H := 23.0
const ICON := 22.0
const COLS := 3
const SIZE := 14

var _bars: Array = []       # [part 0..1, Color, text]
var _stats: Array = []      # {"icon": Texture2D or null, "swatch": Color, "text", "tip", "color"}
var _cells: Array = []      # Rect2 of each stat
var _box: StyleBox
var _text_box := Rect2()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box = UITheme.inset()


## What to show from now on. Set custom_minimum_size.x first: it is the width to fill.
func show_numbers(bars: Array, stats: Array) -> void:
	_bars = bars
	_stats = stats
	_cells.clear()
	var font := UITheme.font()
	var width := custom_minimum_size.x
	var cell := floorf((width - 6.0) / COLS)
	var y := bars.size() * (BAR_H + 3.0)
	_text_box = Rect2(0.0, y, width, 0.0)
	var col := 0
	var row := 0
	for s in stats:
		# (a long one takes two or three places)
		var need: float = ICON + 5.0 + font.get_string_size(s["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x
		var span := clampi(ceili(need / cell), 1, COLS)
		if col + span > COLS:
			col = 0
			row += 1
		_cells.append(Rect2(3.0 + col * cell, y + 2.0 + row * ROW_H, span * cell, ROW_H))
		col += span
	if not stats.is_empty():
		_text_box.size.y = (row + 1) * ROW_H + 4.0
	custom_minimum_size.y = _text_box.end.y
	queue_redraw()


## The stat under this place on the screen: [its number, its description], or [] when there is none.
func tip_at(p: Vector2) -> Array:
	var here := p - global_position
	for i in _cells.size():
		if _cells[i].has_point(here) and _stats[i].get("tip", "") != "":
			return [i, _stats[i]["tip"]]
	return []


func _draw() -> void:
	var font := UITheme.font()
	for i in _bars.size():
		var bar := Rect2(0.0, i * (BAR_H + 3.0), size.x, BAR_H)
		draw_style_box(_box, bar)
		var fill := bar.grow(-3.0)
		fill.size.x = floorf(fill.size.x * clampf(_bars[i][0], 0.0, 1.0))
		var c: Color = _bars[i][1]
		draw_rect(fill, c)
		draw_rect(Rect2(fill.position, Vector2(fill.size.x, 2.0)), c.lightened(0.3))
		draw_rect(Rect2(fill.position + Vector2(0.0, fill.size.y - 2.0), Vector2(fill.size.x, 2.0)), c.darkened(0.3))
		var at := Vector2(0.0, bar.position.y + 14.0)
		draw_string_outline(font, at, _bars[i][2], HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, 4, Color8(30, 20, 14))
		draw_string(font, at, _bars[i][2], HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, Color.WHITE)
	if _stats.is_empty():
		return
	draw_style_box(_box, _text_box)
	for i in _stats.size():
		var s: Dictionary = _stats[i]
		var r: Rect2 = _cells[i]
		var x := r.position.x
		if s.has("swatch"):
			draw_rect(Rect2(x + 5.0, r.position.y + 6.0, 12.0, 12.0), Color8(28, 22, 20))
			draw_rect(Rect2(x + 7.0, r.position.y + 8.0, 8.0, 8.0), s["swatch"])
		elif s["icon"] != null:
			# (our small pictures are drawn at 2x, other icons as big as fits)
			var pic: Vector2 = s["icon"].get_size()
			pic *= 2.0 if pic.y <= 11.0 else (ICON - 2.0) / maxf(pic.x, pic.y)
			draw_texture_rect(s["icon"], Rect2(Vector2(x, r.position.y) + ((Vector2(ICON, ROW_H) - pic) / 2.0).floor(), pic), false)
		draw_string(font, Vector2(x + ICON + 3.0, r.position.y + 17.0), s["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE, s.get("color", UITheme.TEXT))
