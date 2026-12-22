extends "res://tests/kit.gd"
## The F1 bug note: F1 takes the picture before the note window shows, single player pauses while it
## is open, Send saves a folder (picture with the red marks drawn in, note, replay, what was on
## screen) and adds a line to notes.txt; Esc and an empty note save nothing; the game is never changed.
## OUT=<dir>: also saves a picture of the note window.
func _ready() -> void:
	# (a folder of this run's own: the test kit keeps its settings folders, with the notes of earlier runs in them)
	var own := "user://note_qa_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	OS.set_environment("BD_NOTES_DIR", own)
	await start({"seed": 77, "map": "plains", "size": "small"}, 1)
	run(300)
	for i in 6:
		await frame(g)
	s = real(g)
	var note = g.hud.note
	check(InputMap.has_action("bug_note"), "F1 is a key that can be rebound")
	check(not note.visible, "note window starts hidden")

	# F1: picture first, then the window; the game stands still behind it
	var sum0: int = s.checksum()
	var tick0: int = s.tick
	var shown0: int = g.sim.tick     # (multi-core: the tick on screen, a step behind the real game; the note records what was on screen)
	g.open_bug_note()
	check(note.visible, "F1 opens the note window")
	check(note.shot != null, "a picture was taken")
	check(note.info.contains("note taken at tick %d" % shown0), "what was on screen is kept from the moment F1 was pressed")
	check(g.is_paused(), "single player pauses while the note is open")
	for i in 20:
		g._process(0.1)
	s = real(g)
	check(s.tick == tick0, "no ticks pass while the note is open (%d -> %d)" % [tick0, s.tick])
	g.open_bug_note()
	check(note.strokes.is_empty() and note.visible, "F1 again while open does nothing")

	# the picture must not show the note window: the window's own area looks the same as before F1
	for i in 4:
		await frame(g)
	var with_win: Image = get_viewport().get_texture().get_image()
	var mid := Vector2i(with_win.get_width() / 2, int(note.global_position.y) + 14)
	check(note.shot.get_pixelv(mid) != with_win.get_pixelv(mid) or note.shot.get_pixelv(mid + Vector2i(60, 0)) != with_win.get_pixelv(mid + Vector2i(60, 0)),
		"the picture was taken before the window showed")

	# an empty note isn't sent
	note._send()
	check(note.visible and g.notes_sent == 0, "an empty note with no marks is not sent")

	# type, mark, send
	note._edit.text = "the top-left button's text overflows"
	note.strokes.append(PackedVector2Array([Vector2(0.2, 0.2), Vector2(0.4, 0.2), Vector2(0.4, 0.4)]))
	note._marks.queue_redraw()
	for i in 4:
		await frame(g)
	var out := OS.get_environment("OUT")
	if out != "":
		get_viewport().get_texture().get_image().save_png(out + "/bug_note_window.png")
	var before: Image = note.shot
	note._send()
	check(not note.visible, "Send closes the window")
	check(not g.is_paused(), "the game goes on after Send")
	check(g.notes_sent == 1, "one note sent")
	var base: String = g.notes_dir()
	check(base == own, "notes go to the test's own folder")
	var dirs := DirAccess.get_directories_at(base)
	check(dirs.size() == 1 and dirs[0].begins_with("note_"), "one note folder (%s)" % str(dirs))
	var d := base.path_join(dirs[0])
	for f in ["note.txt", "info.txt", "screenshot.png", "replay.bdreplay", "log.txt"]:
		check(FileAccess.file_exists(d.path_join(f)), "note folder has " + f)
	check(FileAccess.get_file_as_string(d.path_join("note.txt")).strip_edges() == "the top-left button's text overflows", "note.txt is the note")
	var info := FileAccess.get_file_as_string(d.path_join("info.txt"))
	check(info.begins_with("NOTE: the top-left") and info.contains("note taken at tick %d" % shown0) and info.contains("camera at tile"), "info.txt: note, tick, camera")
	var saved := Image.load_from_file(ProjectSettings.globalize_path(d.path_join("screenshot.png")))
	var at := Vector2i(int(0.3 * saved.get_width()), int(0.2 * saved.get_height()))
	check(saved.get_pixelv(at).r > 0.9 and saved.get_pixelv(at).g < 0.3, "the red mark is drawn into the saved picture")
	check(before.get_pixelv(at) != saved.get_pixelv(at) or before.get_pixelv(at).r < 0.9, "the mark wasn't in the picture before")
	var far := Vector2i(int(0.8 * saved.get_width()), int(0.8 * saved.get_height()))
	check(saved.get_pixelv(far).is_equal_approx(before.get_pixelv(far)), "the rest of the picture is untouched")
	var lines := FileAccess.get_file_as_string(base.path_join("notes.txt")).strip_edges().split("\n")
	check(lines.size() == 1 and lines[0].contains(dirs[0]) and lines[0].ends_with("text overflows"), "notes.txt lists the note")
	check(g.messages.size() > 0 and str(g.messages[-1][0]).begins_with("Note saved"), "the player is told it was saved")

	# Esc cancels; a second note in the same second gets its own folder and line
	g.open_bug_note()
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	note._input(esc)
	check(not note.visible and g.notes_sent == 1, "Esc closes without saving")
	g.open_bug_note()
	note._edit.text = "enemy gets stuck here"
	note._send()
	check(DirAccess.get_directories_at(base).size() == 2, "second note: its own folder")
	check(FileAccess.get_file_as_string(base.path_join("notes.txt")).strip_edges().split("\n").size() == 2, "second note: a second line in notes.txt")

	# never changes the game
	s = real(g)
	check(s.tick == tick0 and s.checksum() == sum0, "notes change nothing in the game")
	run(50)
	check(real(g).tick == tick0 + 50, "the game runs on afterwards")
	_clean(own)
	finish("note_qa")


## Takes away what this test made, and nothing else: only its own folder, and in it only the kinds of files a note has.
func _clean(own: String) -> void:
	if not own.begins_with("user://note_qa_"):
		return
	for d in DirAccess.get_directories_at(own):
		if d.begins_with("note_"):
			for f in ["note.txt", "info.txt", "screenshot.png", "replay.bdreplay", "log.txt"]:
				if FileAccess.file_exists(own.path_join(d).path_join(f)):
					DirAccess.remove_absolute(own.path_join(d).path_join(f))
			DirAccess.remove_absolute(own.path_join(d))
	DirAccess.remove_absolute(own.path_join("notes.txt"))
	DirAccess.remove_absolute(own)
	check(not DirAccess.dir_exists_absolute(own), "the test's own folder is cleaned up")
