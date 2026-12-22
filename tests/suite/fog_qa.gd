extends Node
const Kit = preload("res://tests/kit.gd")     # real(g), pause(g, s), frame(g): both multi_core modes
## Lobby "Fog of war": with "Explored areas stay visible", an enemy base and its troops stay in view
## after your scout leaves; with "Enemies only seen in sight", the troops vanish (the base stays).
var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func run(mode: String, main: Node, shot: String) -> void:
	Net.set_setting("fog", mode)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	if g.back != null:
		g._set_multi_core(false)      # (units are put into the game below: not into a copy for drawing)
	var s: Sim = g.sim
	var me: int = g.my_slot
	var foe := 1 - me
	var et: Vector2i = s.start_tiles[foe]
	# the enemy has founded their town
	for dy in range(-8, 9):
		var placed := false
		for dx in range(-8, 9):
			if s.area_free(et.x + dx - 1, et.y + dy - 1, 6):
				s.spawn_building(foe, "town_center", et.x + dx, et.y + dy, true)
				placed = true
				break
		if placed:
			break
	# a scout walks up to the enemy start, looks, and is taken away again
	var sc := s.spawn_unit(me, "villager", et.x + 2, et.y + 3)
	for k in 8:
		g.vision.update(1.0)
		await get_tree().process_frame
	var home: Vector2i = s.start_tiles[me]
	sc.x = home.x * Sim.M
	sc.y = home.y * Sim.M
	g.prev_pos.erase(sc.id)
	for k in 8:
		g.vision.update(1.0)
		await get_tree().process_frame
	var units := 0
	var shown := 0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.owner == foe and e.k == "u" and g.vision.is_explored(s.tile_of(e).x, s.tile_of(e).y):
			units += 1
			if g.vision.can_see(e):
				shown += 1
	var base_seen := false
	for id in s.buildings_of(foe):
		if g.vision.can_see(s.ents[id]):
			base_seen = true
	ok(units > 0, "%s: enemy troops in the explored area (%d)" % [mode, units])
	ok(base_seen, "%s: the enemy base stays on the map" % mode)
	if mode == "explored":
		ok(shown == units, "explored: their troops stay visible after the scout left (%d/%d)" % [shown, units])
	else:
		ok(shown == 0, "sight: their troops are hidden once nothing of mine sees them (%d shown)" % shown)
	g.cam.position = g.iso(et.x + 2, et.y + 2)
	await get_tree().create_timer(0.6).timeout
	Kit.save_shot(get_viewport().get_texture().get_image(), shot)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("map", "plains")
	Net.set_setting("size", "small")
	Net.set_setting("seed", 4242)
	ok(str(Net.settings.get("fog")) == "explored", "explored areas stay visible by default")
	await run("explored", main, "fog_explored")
	await run("sight", main, "fog_sight")
	print("FOG QA ", "PASS" if fails == 0 else "FAIL")
	get_tree().quit()
