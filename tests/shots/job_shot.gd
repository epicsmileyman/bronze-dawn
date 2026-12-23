extends "res://tests/kit.gd"
## Villagers selected: one button per job with counts; clicking one keeps only those. OUT=<folder>.


func _ready() -> void:
	await start({}, 1)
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
	save_shot(get_viewport().get_texture().get_image(), "select_jobs")
	var jb: Array = g.hud.queue_box.get_children().filter(func(b): return b is Button and not b.is_queued_for_deletion())
	print("jobs: ", jb.map(func(b): return str(b.get_meta("tip", "")).split("\n")[0]))
	check(jb.size() >= 2, "job buttons shown")
	check(g.hud.buttons.get_child_count() >= 8, "build menu still there")
	var wood: Button = null
	for b in jb:
		if str(b.get_meta("tip", "")).contains("cutting wood"):   # (the HUD keeps its own hover text, not tooltip_text)
			wood = b
	check(wood != null, "a wood button")
	if wood:
		wood.pressed.emit()
		await get_tree().create_timer(0.3).timeout
		check(g.selected.size() > 0 and g.selected.all(func(id): return g.hud.villager_job(s, s.ents[id]) == "wood"), "only woodcutters selected (%d)" % g.selected.size())
	finish("job_shot")


func _go(g) -> void:
	g._go_capital()
	g.selected = g.selected  # keep
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(1000, 150)
	Input.warp_mouse(mm.position)
	Input.parse_input_event(mm)
