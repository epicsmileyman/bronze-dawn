extends "res://tests/kit.gd"
## Screenshot of every building of one civilization (CIV=, "" = Wanderers), some turned, a short wall
## with a gate, a building going up, and villagers for scale. OUT=<png>  VIEW=0-3 (turned view)
func _ready() -> void:
	checks = false
	await start({"seed": 8, "map": "plains"}, 0)
	g.vision.reveal_all = true
	var civ := OS.get_environment("CIV")
	if civ != "":
		s.players[me].civ = civ
		s.recompute(me)
		g._art_cache.clear()
	var o := start_tile() + Vector2i(6, 2)
	for id in s.order.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty() or e.get("owner", -1) == me and e.k == "u":
			continue
		var t := Vector2i(int(e.get("tx", int(e.get("x", 0)) / Sim.M)), int(e.get("ty", int(e.get("y", 0)) / Sim.M)))
		if t.x >= o.x - 3 and t.x < o.x + 22 and t.y >= o.y - 3 and t.y < o.y + 18:
			s.kill(e)
	var layout := [["town_center", 0, 0, 0], ["barracks", 4, 0, 1], ["archery_range", 8, 0, 0], ["palace", 12, 0, 0],
		["house", 0, 4, 0], ["house", 3, 4, 1], ["storehouse", 6, 4, 0], ["smithy", 9, 4, 1], ["kiln", 17, 0, 0],
		["temple", 0, 7, 0], ["market", 4, 7, 1], ["watchtower", 8, 7, 0], ["watchtower", 9, 7, 1], ["wood_tower", 11, 7, 0],
		["barracks", 13, 5, 0]]
	for b in layout:
		var e := s.spawn_building(me, b[0], o.x + b[1], o.y + b[2], b[0] != "barracks" or b[1] != 13)
		if not e.is_empty() and b[3] == 1:
			e.rot = 2
		if not e.is_empty() and b[0] == "barracks" and b[1] == 13:
			e.prog = 1    # just started
	for i in 4:
		s._spawn_wall(me, "brick_wall", o.x + 13 + i, o.y + 9, true) if s.has_method("_spawn_wall") else s.spawn_building(me, "brick_wall", o.x + 13 + i, o.y + 9, true)
	for i in 3:
		s.spawn_unit(me, "villager", o.x + 4 + i, o.y + 11)
	run(2)
	g.zoom_level = 1.25
	g._apply_zoom()
	var vr := int(OS.get_environment("VIEW")) if OS.get_environment("VIEW") != "" else 0
	for i in vr:
		g.turn_view(1)
	g.set_view_angle(vr * PI / 2.0)
	g.view_target = g.view_angle
	g.cam.position = g.iso(o.x + 9, o.y + 6)
	for i in 25:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT"))
	finish("buildings_all_shot")
