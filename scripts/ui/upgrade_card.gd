extends Button
## One card of the Upgrades window (techtree.gd): a clay tablet with a picture and a strip at its side with what it
## costs, the name under it. The window says what state it is in; the card draws itself.

const PIC := Vector2(56, 48)       # a picture's size in art pixels
const EDGE := 2.0
const STRIP := 38.0                # the strip at the side
const GREEN := Color8(84, 128, 62)
const NAME_SIZE := 13
const NAME_LINE := 15.0

# the strip's colour, by state
const STRIP_COL := {"available": Color8(226, 194, 142), "poor": Color8(214, 158, 122), "done": GREEN,
	"queued": Color8(112, 152, 176), "locked": Color8(122, 117, 112)}
const INK := Color8(34, 24, 18)
const INK_TEXT := Color8(58, 34, 18)
const RED := Color8(170, 26, 18)
const CLAY: Texture2D = preload("res://mods/core/sprites/ui/card_clay.png")
const DAWN: Texture2D = preload("res://mods/core/sprites/ui/card_done.png")
const SUN: Texture2D = preload("res://mods/core/sprites/ui/card_sun.png")

static var _grey := {}             # texture -> the same without its colours
static var _made := {}             # icons of the mods' resources, see res_icon

var title := ""
var cost := {}                     # resource -> amount
var short := {}                    # the resources there isn't enough of
var state := ""                    # available, poor (too few points), done, queued, locked
var mark := ""                     # "need" / "have": the card pointed at needs this one
var lit := false                   # clicked on, or its civilization is the one shown
var zoom := 1.0                    # screen units per art pixel
var pic := PIC                     # the picture's size in art pixels (a civilization's is wider)
var strip := STRIP                 # (a civilization has no price: 0)
var picture := ""                  # its files: <picture>.png and <picture>_relief.png
var icon_path := ""                # shown on a bare tablet while there is no picture
var team := Color.WHITE
var _lines: PackedStringArray = []


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(st, StyleBoxEmpty.new())
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)


static func has_file(path: String) -> bool:
	return ResourceLoader.exists(path) or FileAccess.file_exists(path)      # (a mod's folder isn't imported)


## The tablet itself, without the name.
func tablet_size(z := zoom) -> Vector2:
	return pic * z + Vector2(EDGE * 2 + (strip + EDGE if strip > 0 else 0.0), EDGE * 2)


## Its place in the window: `width` wide with the tablet in the middle, the name below. `name_lines`: how many lines
## the row's longest name takes.
func place(pos: Vector2, width: float, z: float, name_lines: int) -> void:
	zoom = z
	position = pos
	size = Vector2(maxf(width, tablet_size().x), tablet_size().y + _name_gap() + name_lines * NAME_LINE)
	_lines = name_in(width)
	queue_redraw()


func _name_gap() -> float:
	return 2.0 if strip > 0 else 9.0      # (a civilization's "i" reaches below its picture)


## The name broken into lines for this width.
func name_in(width: float) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := ""
	for word in title.split(" "):
		var more := word if cur == "" else cur + " " + word
		if cur != "" and _text_w(more, NAME_SIZE) > width:
			out.append(cur)
			more = word
		cur = more
	out.append(cur)
	return out


func _text_w(text: String, px: int) -> float:
	return UITheme.bold_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


func set_state(st: String, missing: Dictionary, marked: String, is_lit: bool) -> void:
	if st == state and missing == short and marked == mark and is_lit == lit:
		return
	state = st
	short = missing
	mark = marked
	lit = is_lit
	queue_redraw()


## Where the tablet lies in the card.
func tablet() -> Rect2:
	var t := tablet_size()
	return Rect2(Vector2(floorf((size.x - t.x) / 2), 0), t)


func _draw() -> void:
	var r := tablet()
	var over := is_hovered()
	var down := button_pressed
	# the frame: needed by the card pointed at > clicked on > pointed at > can be bought now
	var glow := Color.TRANSPARENT
	if mark == "need":
		glow = Color8(255, 140, 50)
	elif mark == "have":
		glow = Color8(130, 214, 96)
	elif lit or over:
		glow = Color8(255, 246, 210)
	elif state == "available":
		glow = Color8(250, 204, 90)
	draw_rect(Rect2(r.position + Vector2(2, 3), r.size), Color(0, 0, 0, 0.4))
	if glow.a > 0:
		draw_rect(r.grow(2), glow)
	draw_rect(r, INK)
	# the picture, on whole pixels of the screen (at 150% a unit is one and a half of them)
	var px: float = get_tree().root.content_scale_factor
	var at0 := ((global_position + r.position + Vector2(EDGE, EDGE)) * px).round() / px - global_position
	var pr := Rect2(at0, pic * zoom)
	_draw_picture(pr)
	if over and state != "locked":
		draw_rect(pr, Color(1, 1, 0.9, 0.0 if down else 0.12))
	if strip > 0:
		var sr := Rect2(pr.end.x + EDGE, pr.position.y, strip, pr.size.y)
		_slab(sr, STRIP_COL.get(state, STRIP_COL.locked))
		_draw_strip(sr)
	elif state == "done":
		var corner := Rect2(pr.end - Vector2(40, 30), Vector2(40, 30))
		draw_rect(corner.grow_individual(EDGE, EDGE, 0, 0), INK)
		_slab(corner, GREEN)
		_draw_strip(corner)
	if strip <= 0:
		# a small round "i" on the lower edge: its details are a click away
		var at := Vector2(floorf(r.get_center().x), r.end.y - 3)
		draw_circle(at, 11, INK)
		draw_circle(at, 9, Color8(250, 226, 170) if over else Color8(214, 178, 120))
		draw_string(UITheme.bold_font(), at + Vector2(-_text_w("i", 15) / 2, 5), "i", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK_TEXT)
	# the name
	var font := UITheme.bold_font()
	var tc := UITheme.MUTED if state == "locked" else (UITheme.GOLD_TEXT if lit else UITheme.TEXT)
	for i in _lines.size():
		var at := Vector2(floorf((size.x - _text_w(_lines[i], NAME_SIZE)) / 2), r.end.y + _name_gap() - 3 + (i + 1) * NAME_LINE)
		draw_string_outline(font, at, _lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, 4, Color8(30, 22, 18))
		draw_string(font, at, _lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, tc)


## The side strip: a slab with a light and a dark edge.
func _slab(sr: Rect2, col: Color) -> void:
	draw_rect(sr, col)
	draw_rect(Rect2(sr.position, Vector2(sr.size.x, 1)), col.lightened(0.35))
	draw_rect(Rect2(sr.position, Vector2(1, sr.size.y)), col.lightened(0.35))
	draw_rect(Rect2(sr.position.x, sr.end.y - 1, sr.size.x, 1), col.darkened(0.35))
	draw_rect(Rect2(sr.end.x - 1, sr.position.y, 1, sr.size.y), col.darkened(0.35))


func _draw_picture(pr: Rect2) -> void:
	var done := state == "done"
	var path := picture + (".png" if done else "_relief.png")
	var tex: Texture2D = Mods.tex(path) if has_file(path) else null
	if tex != null:
		draw_texture_rect(_greyed(tex) if state == "locked" else tex, pr, false)
		return
	# no picture (yet): its icon on a bare tablet
	var back := DAWN if done else CLAY
	draw_texture_rect(_greyed(back) if state == "locked" else back, pr, false)
	var ic := Mods.team_tex(icon_path, team)
	if ic != null:
		# (the icons are drawn with 2x2 blocks: whole steps of half their size keep them sharp)
		var half := ic.get_size() / 2.0
		var s := half * maxf(1.0, floorf(minf(pr.size.x / half.x, pr.size.y / half.y)))
		draw_texture_rect(_greyed(ic) if state == "locked" else ic, Rect2((pr.position + (pr.size - s) / 2).floor(), s), false)


func _draw_strip(sr: Rect2) -> void:
	var c := sr.get_center().floor()
	if state == "done":
		var s := SUN.get_size() * 2.0
		draw_texture_rect(SUN, Rect2(c - s / 2, s), false)
		return
	if state == "queued":
		for i in 3:
			draw_rect(Rect2(c + Vector2(-13 + i * 10, -3), Vector2(6, 6)), INK_TEXT)
		return
	var font := UITheme.bold_font()
	var ink := INK_TEXT if state != "locked" else Color8(52, 48, 46)
	if cost.size() == 1:
		# one price: its icon large, the number under it
		var r: String = cost.keys()[0]
		var ic := res_icon(r, 24)
		var y := c.y - 23
		if ic != null:
			draw_texture_rect(_greyed(ic) if state == "locked" else ic, Rect2(c.x - 12, y, 24, 24), false)
		var n := str(int(cost[r]))
		draw_string(font, Vector2(floorf(c.x - _text_w(n, 18) / 2), y + 42), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, RED if short.has(r) and state != "locked" else ink)
		return
	# several: one under the other
	var y := c.y - cost.size() * 8.0
	for r in cost:
		var ic := res_icon(r, 16)
		if ic != null:
			draw_texture_rect(_greyed(ic) if state == "locked" else ic, Rect2(sr.position.x, y, 16, 16), false)
		var n := str(int(cost[r]))
		draw_string(font, Vector2(sr.end.x - 1 - _text_w(n, 12), y + 12), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, RED if short.has(r) and state != "locked" else ink)
		y += 16


static func _greyed(t: Texture2D) -> Texture2D:
	if not _grey.has(t):
		var img: Image = t.get_image().duplicate()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		img.adjust_bcs(0.72, 0.85, 0.08)
		_grey[t] = ImageTexture.create_from_image(img)
	return _grey[t]


## A resource's icon in this size (24 or 16): from the interface's set, or a mod's own resource picture made smaller.
static func res_icon(r: String, px: int) -> Texture2D:
	var id := "res_" + r + ("_s" if px == 16 else "")
	if ResourceLoader.exists(UIIcons.DIR + id + ".png"):
		return UIIcons.ui_icon(id)
	if not _made.has(id):
		var t := Mods.tex(Mods.data.game.get("resource_icons", {}).get(r, ""))
		if t == null:
			return null
		var img: Image = t.get_image().duplicate()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(px, px, Image.INTERPOLATE_LANCZOS)
		_made[id] = ImageTexture.create_from_image(img)
	return _made[id]
