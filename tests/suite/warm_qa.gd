extends Node
const WarmUp := preload("res://scripts/game/warm_up.gd")
## The warm-up behind the cover at game start (scripts/game/warm_up.gd; off in the other tests): it ends by
## itself, leaves the view as it was (also one the player had zoomed), and nothing of it stays behind.
## OUT=<folder> saves the cover's picture.

var fails := 0
var passes := 0


func ok(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _covers(g) -> int:
	return g.get_children().filter(func(c): return c is WarmUp or c is WarmUp.Probe).size()


func _ready() -> void:
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	for round_ in 2:                   # (a second game straight after the first)
		OS.set_environment("BD_WARM", "1")
		Net.single_player("Matt")
		Net.add_ai()
		Net.set_setting("seed", 7)
		Net.start_game()
		var g = main.game
		ok(g.warming and _covers(g) == 1, "the cover is up when the game starts")
		var cam: Vector2 = g.cam.position
		var zoom: float = g.zoom_level
		var turned := false
		var t0 := Time.get_ticks_msec()
		var n := 0
		while g.warming and Time.get_ticks_msec() - t0 < 20000:
			await get_tree().process_frame
			n += 1
			turned = turned or g.view_angle != 0.0
			if n == 2 and OS.get_environment("OUT") != "":
				get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT") + "cover.png")
		print("round %d: warm-up %d frames, %d ms" % [round_ + 1, n, Time.get_ticks_msec() - t0])
		ok(not g.warming, "it ends by itself")
		ok(turned, "the turned view was drawn")
		for i in 3:
			await get_tree().process_frame
		ok(_covers(g) == 0, "nothing of it stays behind")
		ok(g.view_angle == 0.0 and g.view_target == 0.0 and not g.is_turning(), "the view is as it was, not turning")
		ok(g.zoom_level == zoom and g.cam.position.distance_to(cam) < 1.0, "zoom and place too (%s, %s)" % [g.zoom_level, g.cam.position - cam])
		ok(g.sim.tick > 0, "the game ran on meanwhile")
	OS.set_environment("BD_WARM", "")
	Net.single_player("Matt")
	Net.start_game()
	ok(not main.game.warming, "off in tests unless asked for")
	print("===== WARM QA: %d passed, %d failed =====" % [passes, fails])
	get_tree().quit()
