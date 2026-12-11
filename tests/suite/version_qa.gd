extends Node
## Two games with different versions try to play together (two processes on one machine):
##   ROLE=host   [BD_FAKE_VERSION=1.1]  godot --path . res://tests/suite/version_qa.tscn
##   ROLE=client [BD_FAKE_VERSION=1.1]  godot --path . res://tests/suite/version_qa.tscn
## Whichever game is older must show the "doesn't match, please update" notice; the newer one only a
## line of text. OUT=<png> saves a screenshot of this side at the end.
var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	var role := OS.get_environment("ROLE")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var got := []
	Net.version_mismatch.connect(func(a, b, old, who): got.append([a, b, old, who]))
	if role == "host":
		Net.host("Host")
	else:
		await get_tree().create_timer(1.5).timeout
		Net.join(Net.encode_code("127.0.0.1", 7777), "Client")
	var t0 := Time.get_ticks_msec()
	while got.is_empty() and not ("out of date" in main.status_label.text) and Time.get_ticks_msec() - t0 < 12000:
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	ok(got.size() <= 1, "%s: told about the version mismatch at most once (%d)" % [role, got.size()])
	ok(Net.players.size() <= 1, "%s: the other game didn't get into the lobby" % role)
	var old := not got.is_empty() and bool(got[0][2])
	var mine := Net.VERSION
	print("%s: v%s, out of date: %s, notice shown: %s, status: %s" % [role, mine, old, main.version_notice.visible, main.status_label.text])
	ok(main.version_notice.visible == old, "%s: the notice shows only on the older game" % role)
	if old:
		ok("Please update" in main.version_text.text, "%s: the notice asks to update" % role)
		ok(role == "host" or not main.lobby_box.visible, "client: back on the menu")
	else:
		ok("out of date" in main.status_label.text, "%s: the newer game says the other one is out of date" % role)
	if OS.get_environment("OUT") != "":
		await get_tree().create_timer(0.3).timeout
		get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT"))
	if role == "host":
		await get_tree().create_timer(1.0).timeout
	print("===== version_qa %s: %s =====" % [role, "all passed" if fails == 0 else "%d failed" % fails])
	get_tree().quit(1 if fails > 0 else 0)
