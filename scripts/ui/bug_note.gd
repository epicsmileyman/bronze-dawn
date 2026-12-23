extends PanelContainer
## The F1 bug note: a small window over the game with the picture taken when F1 was pressed (before
## this window showed, so it isn't in the picture), a line to type what's wrong, and Send.
## Drag on the picture to mark the spot in red. The game saves the note (scripts/game/game_net.gd,
## save_bug_note): picture, note, replay and what was on screen, in a new folder under
## Downloads/BronzeDawn-notes, plus one line in notes.txt there.

signal sent(note: String, shot: Image)

const MARK := Color(1.0, 0.15, 0.1)
const PIC_W := 640.0
const HINT := "Drag on the picture to mark the spot. Enter sends, Esc cancels."

var shot: Image
var slot := 0                   # whose colours the window has
var info := ""                  # what was on screen when F1 was pressed (the game fills it in)
var strokes: Array = []         # each a PackedVector2Array of points, 0..1 across the picture
var _pic: TextureRect
var _marks: Control
var _edit: LineEdit
var _hint: Label
var _drawing := false


func _ready() -> void:
	visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	v.add_child(StoneWindow.head("BUG NOTE", slot, close))
	var frame := StoneWindow.field(0)
	v.add_child(frame.get_parent())
	_pic = TextureRect.new()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_pic.custom_minimum_size = Vector2(PIC_W, PIC_W * 9.0 / 16.0)
	_pic.mouse_filter = Control.MOUSE_FILTER_STOP
	_pic.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_pic.gui_input.connect(_on_pic_input)
	frame.add_child(_pic)
	_marks = Control.new()
	_marks.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	_pic.add_child(_marks)
	_hint = StoneWindow.label(HINT, 14, UITheme.MUTED)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_hint)
	_edit = LineEdit.new()
	_edit.placeholder_text = "What's wrong here?"
	_edit.max_length = 500
	_edit.text_submitted.connect(func(_t): _send())
	v.add_child(_edit)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var clear := Button.new()
	clear.text = "Clear marks"
	clear.pressed.connect(func():
		strokes.clear()
		_marks.queue_redraw())
	row.add_child(clear)
	var gap := Control.new()             # (what throws the marks away stands apart from what sends them)
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(close)
	row.add_child(cancel)
	var send := Button.new()
	send.text = "Send"
	send.custom_minimum_size = Vector2(130, 0)
	send.pressed.connect(_send)
	row.add_child(send)


## Show the window with the picture `img` (may be null: no picture could be taken).
func open(img: Image, on_screen := "") -> void:
	shot = img
	info = on_screen
	strokes.clear()
	_edit.text = ""
	_hint.text = HINT
	if img:
		_pic.texture = ImageTexture.create_from_image(img)
		_pic.custom_minimum_size = Vector2(PIC_W, PIC_W * img.get_height() / maxf(1.0, img.get_width()))
	else:
		_pic.texture = null
	_marks.queue_redraw()
	visible = true
	_edit.grab_focus()


func close() -> void:
	visible = false
	_drawing = false
	if _edit.has_focus():
		_edit.release_focus()


func _send() -> void:
	var note := _edit.text.strip_edges()
	if note == "" and strokes.is_empty():
		_hint.text = "Type a note or mark the picture first."
		return
	var img := shot
	if img and not strokes.is_empty():
		img = marked(shot, strokes)
	close()
	sent.emit(note, img)


func _input(ev: InputEvent) -> void:
	if visible and ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _on_pic_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_drawing = ev.pressed
		if ev.pressed:
			strokes.append(PackedVector2Array([_norm(ev.position)]))
			_marks.queue_redraw()
	elif ev is InputEventMouseMotion and _drawing and not strokes.is_empty():
		var st: PackedVector2Array = strokes[-1]
		st.append(_norm(ev.position))
		strokes[-1] = st
		_marks.queue_redraw()


func _norm(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x / maxf(1.0, _pic.size.x), 0.0, 1.0), clampf(p.y / maxf(1.0, _pic.size.y), 0.0, 1.0))


func _draw_marks() -> void:
	for st in strokes:
		var pts := PackedVector2Array()
		for p in st:
			pts.append(p * _marks.size)
		if pts.size() >= 2:
			_marks.draw_polyline(pts, MARK, 3.0, true)
		elif pts.size() == 1:
			_marks.draw_circle(pts[0], 3.0, MARK)


## A copy of `img` with the red marks drawn into it (the saved picture is full size, so the marks are
## scaled up from the small one in the window).
static func marked(img: Image, marks: Array) -> Image:
	var out: Image = img.duplicate()
	if out.is_compressed():
		out.decompress()
	var w := out.get_width()
	var h := out.get_height()
	var r := maxi(2, w / 400)
	for st in marks:
		for i in st.size():
			var a := Vector2(st[i].x * w, st[i].y * h)
			var b := Vector2(st[mini(i + 1, st.size() - 1)].x * w, st[mini(i + 1, st.size() - 1)].y * h)
			var n := maxi(1, int(a.distance_to(b) / r))
			for k in n + 1:
				var p := a.lerp(b, float(k) / n)
				out.fill_rect(Rect2i(int(p.x) - r, int(p.y) - r, r * 2, r * 2), MARK)
	return out
