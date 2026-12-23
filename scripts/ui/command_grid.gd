extends Container
## Tablets in groups, each under a small title with a thin rule: the commands of what is selected, and in the
## left panel its queue, its people inside, or what its kinds are. The groups stand side by side as long as
## there is room, then on the next row. A child says which group it is in with its meta "group"; the groups
## come in the order they were first used. The titles are drawn, not nodes: this is made again several times a second.

const GAP := 3.0        # between two tablets
const BETWEEN := 12.0   # between two groups
const HEAD := 16.0      # the title over a group
const ROW_GAP := 5.0
const FONT_SIZE := 11

var width := 370.0              # it is always this wide
var at_right: Array = []        # groups that stand at the right end of their row
var at_bottom := ""             # the one that stands in the bottom right corner, always at the same place
var _titles: Array = []         # [title, Rect2 of its line], as laid out
var _progress := {}             # title -> 0..1: a bar in place of the rule


## Shows how far a group's first thing has got, in the group's title (cleared by clear()).
func set_progress(title: String, part: float) -> void:
	_progress[title] = clampf(part, 0.0, 1.0)
	queue_redraw()


## Everything out. (Freed at the end of the frame: this may be called by one of the buttons.)
func clear() -> void:
	_progress.clear()
	for c in get_children():
		c.queue_free()
	update_minimum_size()
	queue_sort()


func _get_minimum_size() -> Vector2:
	return Vector2(width, _lay_out(false))


func is_filled() -> bool:
	return get_children().any(func(c): return not c.is_queued_for_deletion())


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		_lay_out(true)
		queue_redraw()


## Puts every tablet in its place (or only measures); returns how high it all is.
func _lay_out(place: bool) -> float:
	var groups := {}
	for c in get_children():
		if c is Control and not c.is_queued_for_deletion():
			var title: String = c.get_meta("group", "")
			if not groups.has(title):
				groups[title] = []
			groups[title].append(c)
	if place:
		_titles.clear()
	var font := UITheme.font()
	var at := Vector2.ZERO
	var row_h := 0.0
	for title: String in groups:
		var list: Array = groups[title]
		var cell: Vector2 = list[0].custom_minimum_size
		var cols := clampi(int((width + GAP) / (cell.x + GAP)), 1, list.size())
		var rows := ceili(list.size() / float(cols))
		var words := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		if _progress.has(title):
			words += 90.0
		var w := maxf(cols * (cell.x + GAP) - GAP, minf(words, width))
		if at.x > 0.0 and at.x + BETWEEN + w > width:
			at = Vector2(0.0, at.y + row_h + ROW_GAP)
			row_h = 0.0
		if at.x > 0.0:
			at.x += BETWEEN
		if title in at_right or title == at_bottom:
			at.x = width - w
		if title == at_bottom and place:
			at.y = maxf(at.y, size.y - HEAD - cell.y)
		if place:
			_titles.append([title, Rect2(at, Vector2(w, HEAD))])
			for i in list.size():
				fit_child_in_rect(list[i], Rect2(at + Vector2((i % cols) * (cell.x + GAP), HEAD + (i / cols) * (cell.y + GAP)), cell))
		at.x += w
		row_h = maxf(row_h, HEAD + rows * (cell.y + GAP) - GAP)
	return at.y + row_h


func _draw() -> void:
	var font := UITheme.font()
	for t in _titles:
		var title: String = t[0]
		var r: Rect2 = t[1]
		draw_string(font, r.position + Vector2(1.0, 11.0), title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, FONT_SIZE, UITheme.MUTED)
		var x := r.position.x + font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x + 6.0
		if _progress.has(title):
			var bar := Rect2(x, r.position.y + 2.0, maxf(84.0, r.end.x - x), 10.0)
			draw_rect(bar, UITheme.STONE_DARKER)
			draw_rect(Rect2(bar.position + Vector2(2, 2), Vector2(floorf((bar.size.x - 4.0) * _progress[title]), 6.0)), UITheme.GOLD)
		elif x < r.end.x:
			draw_rect(Rect2(x, r.position.y + 7.0, r.end.x - x, 1.0), Color(UITheme.STONE_LINE, 0.35))
