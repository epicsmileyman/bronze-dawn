extends Node
## Screenshot sets for the drawing ORDER with the "gpu_units" / "gpu_statics" switches: units standing
## directly in front of, beside and behind houses, walls and trees (a ring of units round each, some on
## tile middles, where a unit's depth ties with the thing's, some off them; half the things older than
## their units, half newer, as ties go by age), frozen, at the four view angles and one in between.
## Each as <OUT>ord_<angle>_ref.png (both switches off: the reference), _u (gpu_units), _us (both).
## tests/shots/shot_diff.py compares them.

func _snap(out: String, tag: String) -> void:
	for mode in [["ref", false, false], ["u", true, false], ["us", true, true]]:
		Settings.set_v("gpu_units", mode[1])
		Settings.set_v("gpu_statics", mode[2])
		for i in 8:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out + "ord_%s_%s.png" % [tag, mode[0]])
		var g = get_tree().root.get_node("Main").game if get_tree().root.has_node("Main") else null
		if g != null:
			print("%s %s: unit bands %d (old-path units %d) static bands %d plain buildings %d" % [tag, mode[0],
				g._gu_bands.size() if mode[1] else 0, g._gu_special.size() if mode[1] else 0, g._gs_bands.size() if mode[2] else 0, g._gs_nplain if mode[2] else 0])


func _ring(s, me: int, at: Vector2i, n: int, k0: int) -> void:
	var offs := [Vector2(0, 0), Vector2(0.3, 0.1), Vector2(0, 0), Vector2(-0.2, -0.3), Vector2(0.25, -0.25)]
	var k := k0
	for dy in range(-1, n + 1):
		for dx in range(-1, n + 1):
			if dx >= 0 and dx < n and dy >= 0 and dy < n:
				continue
			var u: Dictionary = s.spawn_unit(me, ["axeman", "spearman", "archer"][k % 3], at.x + dx, at.y + dy)
			var o: Vector2 = offs[k % offs.size()]
			u["x"] = int(u["x"]) + int(o.x * s.M)
			u["y"] = int(u["y"]) + int(o.y * s.M)
			k += 1


## Units right up against a thing's footprint: at its four corners and the middles of its four sides.
func _hug(s, me: int, at: Vector2i, n: int, k0: int) -> void:
	var k := k0
	for p in [Vector2(-0.15, -0.15), Vector2(n * 0.5, -0.2), Vector2(n + 0.15, -0.15), Vector2(n + 0.2, n * 0.5),
			Vector2(n + 0.15, n + 0.15), Vector2(n * 0.5, n + 0.2), Vector2(-0.15, n + 0.15), Vector2(-0.2, n * 0.5)]:
		var u: Dictionary = s.spawn_unit(me, ["spearman", "archer", "axeman"][k % 3], at.x - 1, at.y - 1)
		u["x"] = int((at.x + p.x) * s.M)
		u["y"] = int((at.y + p.y) * s.M)
		k += 1


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("multi_core", OS.get_environment("MC") == "1")
	Settings.set_v("view_threads", OS.get_environment("VT") == "1")
	Settings.set_v("scenery", false)              # (grass sways by the clock: it would differ between shots)
	Settings.set_v("unit_animations", false)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	var s = g.authority()
	g.vision.reveal_all = true
	var me: int = g.my_slot
	var st: Vector2i = s.start_tiles[me]
	var c: Vector2i = st + Vector2i(14, 6)
	# nothing that moves by the clock: no animals, nobody else's units, no idle marks
	for e in s.ents.values().duplicate():
		if s.ents.has(e["id"]) and ((e["k"] == "u" and e["type"] != "leader") or (e["k"] == "r" and e.has("alive"))):
			s.kill(e)
	# the ground cleared
	for e in s.ents.values().duplicate():
		if s.ents.has(e["id"]) and e["k"] != "u" and absi(int(e["tx"]) - c.x - 6) <= 19 and absi(int(e["ty"]) - c.y) <= 13 \
				and not (e["k"] == "b" and int(e["owner"]) == me and e["type"] == "town_center"):
			s.kill(e)
	# [kind, type, offset, size]; the first half get their units first (the units are older)
	var things := [["b", "house", Vector2i(-6, -6), 2], ["r", "cedar", Vector2i(0, -6), 1], ["b", "palisade", Vector2i(6, -6), 1],
		["b", "brick_wall", Vector2i(-6, 0), 1], ["r", "palm", Vector2i(0, 0), 1], ["b", "house", Vector2i(5, 0), 2],
		["b", "palisade", Vector2i(-6, 6), 1], ["r", "cedar", Vector2i(0, 6), 1], ["b", "watchtower", Vector2i(6, 6), 1]]
	for i in things.size():
		var t: Array = things[i]
		var at: Vector2i = c + t[2]
		if i % 2 == 0:
			_ring(s, me, at, t[3], i)
		if t[0] == "b":
			s.spawn_building(me, t[1], at.x, at.y, true)
		else:
			s.spawn_resource(t[1], at.x, at.y)
		if i % 2 == 1:
			_ring(s, me, at, t[3], i)
	# the same things again further along, with units right up against them
	for i in things.size():
		var t: Array = things[i]
		var at: Vector2i = c + Vector2i(t[2].x / 6 * 4 + 16, t[2].y / 6 * 4)
		if i % 2 == 0:
			_hug(s, me, at, t[3], i)
		if t[0] == "b":
			s.spawn_building(me, t[1], at.x, at.y, true)
		else:
			s.spawn_resource(t[1], at.x, at.y)
		if i % 2 == 1:
			_hug(s, me, at, t[3], i)
	# a run of wall with units on both sides, and a row of trees likewise
	for k in 5:
		s.spawn_building(me, "palisade", c.x - 10 + k, c.y + 10, true)
		s.spawn_unit(me, "axeman", c.x - 10 + k, c.y + 11)
		s.spawn_unit(me, "spearman", c.x - 10 + k, c.y + 9)
		s.spawn_unit(me, "archer", c.x + 4 + k, c.y + 11)
		s.spawn_resource("palm" if k % 2 else "cedar", c.x + 4 + k, c.y + 10)
		s.spawn_unit(me, "axeman", c.x + 4 + k, c.y + 9)
	var focus := Vector2(c.x + 7.5, c.y + 1.5)
	g.cam.zoom = Vector2(0.8, 0.8)
	g.cam.position = g.iso(focus.x, focus.y)
	await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 0.0
	var same := 0
	var t0: int = g.sim.tick
	for i in 120:
		await get_tree().process_frame
		same = same + 1 if g.sim.tick == t0 else 0
		t0 = g.sim.tick
		if same >= 8:
			break
	var out := OS.get_environment("OUT")
	for deg in [0, 90, 180, 270, 45, 20, 110]:
		g.set_view_angle(deg_to_rad(float(deg)))
		g.view_target = g.view_angle
		for i in 6:
			await get_tree().process_frame
		g.cam.position = g.iso(focus.x, focus.y)
		await _snap(out, "a%d" % deg)
	Engine.time_scale = 1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
