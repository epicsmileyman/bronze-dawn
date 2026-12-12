extends Node
## Screenshot pairs: the same frozen moment with "gpu_units" on and "gpu_statics" off, then on, at normal
## zoom, zoomed out and with the view turned a quarter: finished, half-built and damaged buildings, a
## wall, trees and units walking among them. Then a building is destroyed and a tree felled, a couple of
## steps run, and one more pair shows the cached meshes followed. OUT=<prefix> for the PNGs.

func _snap(g, out: String, tag: String) -> void:
	for on in [false, true]:
		Settings.set_v("gpu_statics", on)
		for i in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out + "gs_%s_%s.png" % [tag, str(on)])
	var inst := 0
	for b in g._gs_bands:
		inst += (b[3] as MultiMesh).instance_count
	var shn := 0
	for mt in g._gs_shadows:
		shn += (mt[0] as MultiMesh).instance_count
	print("%s: tick %d static bands %d sprites %d shadow meshes %d shadows %d special %d buildings plain %d special %d" % [tag, g.sim.tick, g._gs_bands.size(), inst,
		g._gs_shadows.size(), shn, g._gs_special.size(), g._gs_nplain, g._gs_nspecial])


func _freeze(g) -> void:
	Engine.time_scale = 0.0
	var same := 0
	var t0: int = g.sim.tick
	for i in 120:
		await get_tree().process_frame
		same = same + 1 if g.sim.tick == t0 else 0
		t0 = g.sim.tick
		if same >= 8:
			break


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("multi_core", OS.get_environment("MC") == "1")
	Settings.set_v("view_threads", OS.get_environment("VT") == "1")
	Settings.set_v("gpu_units", true)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	g._gs_count = true
	var s = g.authority()
	g.vision.reveal_all = true
	var me: int = g.my_slot
	var st: Vector2i = s.start_tiles[me]
	var c: Vector2i = st + Vector2i(7, 3)
	var built := []
	for want in [["house", Vector2i(0, 0), true], ["storehouse", Vector2i(4, 1), true], ["barracks", Vector2i(1, 5), true],
			["house", Vector2i(-4, 2), false]]:
		var at: Vector2i = c + want[1]
		var done := false
		for r in range(0, 6):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if not done and s.area_free(at.x + dx - 1, at.y + dy - 1, 5):
						built.append(s.spawn_building(me, want[0], at.x + dx, at.y + dy, want[2]))
						done = true
	built[1]["hp"] = maxi(1, int(built[1]["hp"]) / 3)          # damaged
	built[3]["prog"] = int(s.stat(built[3], "build_time", 20) * 10 * 1000 * 0.6)   # half built
	# a short wall with a gate in it, a stone wall and a tower, and the other player's buildings
	for k in 7:
		if k != 3 and k != 4 and s.area_free(c.x - 2 + k, c.y + 9, 1):
			s.spawn_building(me, "palisade", c.x - 2 + k, c.y + 9, true)
	if s.area_free(c.x + 1, c.y + 9, 1) and s.area_free(c.x + 2, c.y + 9, 1):
		s._spawn_gate(me, "wood_gate", [Vector2i(c.x + 1, c.y + 9), Vector2i(c.x + 2, c.y + 9)], true)
	for k in 5:
		if s.area_free(c.x + 7, c.y + 4 + k, 1):
			s.spawn_building(me, "brick_wall", c.x + 7, c.y + 4 + k, true)
	if s.area_free(c.x + 9, c.y + 9, 1):
		s.spawn_building(me, "watchtower", c.x + 9, c.y + 9, true)
	var other: int = 1 - me
	for want in [["house", Vector2i(-5, -5)], ["storehouse", Vector2i(-1, -7)], ["house", Vector2i(3, -6)]]:
		var at: Vector2i = c + want[1]
		var done := false
		for r in range(0, 5):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if not done and s.area_free(at.x + dx - 1, at.y + dy - 1, 4):
						built.append(s.spawn_building(other, want[0], at.x + dx, at.y + dy, true))
						done = true
	var ids := []
	for k in 18:
		var u: Dictionary = s.spawn_unit(me, "axeman" if k % 3 else "spearman", c.x - 3 + k % 6, c.y - 3 + k / 6)
		ids.append(u["id"])
	for i in ids.size():
		var b: Dictionary = built[i % built.size()]
		var tgt := Vector2i(int(b["tx"]) + (5 if i % 2 else -3), int(b["ty"]) + (4 if i % 4 < 2 else -3))
		g.send({"t": "move", "ids": [ids[i]], "x": tgt.x, "y": tgt.y})
	var tree: Dictionary = {}
	var best := 1e9
	for e in s.ents.values():
		if e["k"] == "r" and e.get("rtype", "") == "wood":
			var dd := Vector2(e["tx"] - c.x, e["ty"] - c.y).length()
			if dd < best:
				best = dd
				tree = e
	var focus := Vector2(c.x + 2.5, c.y + 2.5)
	if not tree.is_empty():
		print("tree ", tree["id"], " ", tree["type"], " at ", tree["tx"], ",", tree["ty"], " base at ", c)
	g.cam.zoom = Vector2(1.0, 1.0)
	g.cam.position = g.iso(focus.x, focus.y)
	await get_tree().create_timer(2.0).timeout
	await _freeze(g)
	var out := OS.get_environment("OUT")
	await _snap(g, out, "z1")
	g.cam.zoom = Vector2(0.6, 0.6)
	await _snap(g, out, "z06")
	g.cam.zoom = Vector2(1.0, 1.0)
	g.set_view_angle(deg_to_rad(90.0))
	g.view_target = g.view_angle
	for i in 6:
		await get_tree().process_frame
	g.cam.position = g.iso(focus.x, focus.y)
	await _snap(g, out, "r90")
	g.set_view_angle(0.0)
	g.view_target = 0.0
	for i in 6:
		await get_tree().process_frame
	g.cam.position = g.iso(focus.x, focus.y)
	Settings.set_v("gpu_statics", true)
	for i in 4:
		await get_tree().process_frame
	# a building destroyed and a tree felled: a couple of steps later the cached meshes must show it
	var s2 = g.authority()
	s2.kill(s2.ents[built[2]["id"]])
	if s2.ents.has(built[0]["id"]):
		s2.ents[built[0]["id"]]["hp"] = int(s2.ents[built[0]["id"]]["hp"]) / 2     # a plain house damaged
	if not tree.is_empty() and s2.ents.has(tree["id"]):
		s2.kill(s2.ents[tree["id"]])
	print("killed barracks ", built[2]["id"], " tree ", tree.get("id", -1))
	Engine.time_scale = 1.0
	var t1: int = g.sim.tick
	while g.sim.tick < t1 + 2:
		await get_tree().process_frame
	await _freeze(g)
	await _snap(g, out, "chg")
	Engine.time_scale = 1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
