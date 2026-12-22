extends "res://tests/kit.gd"
## Lobby "Fog of war": with "Explored areas stay visible", an enemy base and its troops stay in view
## after your scout leaves; with "Enemies only seen in sight", the troops vanish (the base stays).


func _look(mode: String) -> void:
	if g.back != null:
		g._set_multi_core(false)      # (units are put into the game below: not into a copy for drawing)
	s = real(g)
	var foe := 1 - me
	var et: Vector2i = s.start_tiles[foe]
	# the enemy has founded their town
	var at := find_spot(s, foe, "town_center", et, 1, 0)
	s.spawn_building(foe, "town_center", at.x, at.y, true)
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
	var visible_n := 0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.owner == foe and e.k == "u" and g.vision.is_explored(s.tile_of(e).x, s.tile_of(e).y):
			units += 1
			if g.vision.can_see(e):
				visible_n += 1
	var base_seen := false
	for id in s.buildings_of(foe):
		if g.vision.can_see(s.ents[id]):
			base_seen = true
	check(units > 0, "%s: enemy troops in the explored area (%d)" % [mode, units])
	check(base_seen, "%s: the enemy base stays on the map" % mode)
	if mode == "explored":
		check(visible_n == units, "explored: their troops stay visible after the scout left (%d/%d)" % [visible_n, units])
	else:
		check(visible_n == 0, "sight: their troops are hidden once nothing of mine sees them (%d visible_n)" % visible_n)
	g.cam.position = g.iso(et.x + 2, et.y + 2)
	await pause(g, 0.6)
	await picture("fog_" + mode, 0)


func _ready() -> void:
	await start({"map": "plains", "size": "small"}, 1)
	check(str(Net.settings.get("fog")) == "explored", "explored areas stay visible by default")
	await _look("explored")
	Net.set_setting("fog", "sight")
	Net.start_game()
	await get_tree().process_frame
	g = main.game
	await _look("sight")
	finish("fog_qa")
