extends Node
## Villagers selected: one button per job with counts; clicking one keeps only those.

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = g.sim
	g.ais.clear()
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	Engine.time_scale = 6.0
	while s.tick < 3000:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	g.ais.clear()
	var vils := []
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == g.my_slot and e.type == "villager":
			vils.append(id)
	# a couple idle ones
	for id in vils.slice(0, 2):
		s.ents[id].st = "idle"
	_go(g)
	g.selected = vils
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/select_jobs.png")
	var jb: Array = g.hud.queue_box.get_children().filter(func(b): return b is Button and not b.is_queued_for_deletion())
	print("jobs: ", g.hud.info_detail.text.split("\n")[-1], "  buttons ", jb.size())
	ok(jb.size() >= 2, "job buttons shown")
	ok(g.hud.buttons.get_child_count() >= 8, "build menu still there")
	var wood: Button = null
	for b in jb:
		if str(b.get_meta("tip", "")).contains("cutting wood"):   # (the HUD keeps its own hover text, not tooltip_text)
			wood = b
	ok(wood != null, "a wood button")
	if wood:
		wood.pressed.emit()
		await get_tree().create_timer(0.3).timeout
		ok(g.selected.size() > 0 and g.selected.all(func(id): return g.hud.villager_job(s, s.ents[id]) == "wood"), "only woodcutters selected (%d)" % g.selected.size())
	print("job_shot: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails else 0)


func _go(g) -> void:
	g._go_capital()
	g.selected = g.selected  # keep
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(1000, 150)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
