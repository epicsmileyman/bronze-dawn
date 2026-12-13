extends Node
const Kit = preload("res://tests/kit.gd")     # real(g), pause(g, s), frame(g): both multi_core modes
## Troops attacking a building: melee troops walk right up to it, ranged troops shoot from range.
## Then the same on screen, screenshots to /home/claude/art/siege_<SHOT>.png (SHOT env var, default "after").

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func free_spot(s: Sim, slot: int, type: String, near: Vector2i) -> Vector2i:
	var n := int(s.D.buildings[type].get("size", 1))
	for r in range(2, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var x := near.x + dx
				var y := near.y + dy
				if s.can_place(slot, type, x, y) and s.area_free(x - 3, y - 3, n + 6):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


## Spawn `count` of `type` for slot 0 some tiles off, order them at an enemy building, return
## {melee/ranged: the furthest any of them stood from the building's edge when they hit it (tiles)}.
func trial(type: String, count: int, btype: String) -> Dictionary:
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 21)
	var st: Vector2i = (s.start_tiles[0] + s.start_tiles[1]) / 2
	var sp := free_spot(s, 1, btype, st)
	var b := s.spawn_building(1, btype, sp.x, sp.y, true)
	b.hp = 100000      # it shouldn't fall during the test
	var us := []
	for i in count:
		var p := s.nearest_free(Vector2i(sp.x + 10 + i % 4, sp.y + 10 + i / 4))
		us.append(s.spawn_unit(0, type, p.x, p.y))
	s.apply_cmd(1, {"t": "attack", "ids": us.map(func(u): return u.id), "tgt": b.id})
	var worst := 0
	var hitters := {}
	for t in 600:
		var hp: int = b.hp
		s.step()
		for u in us:
			if s.ents.has(u.id) and u.act_tick == s.tick and u.st == "attack" and u.tgt == b.id:
				hitters[u.id] = true
				worst = maxi(worst, s.dist_to(u, b))
		if hitters.size() == count and t > 200:
			break
	return {"worst": worst / 1000.0, "hitting": hitters.size()}


func sim_checks() -> void:
	for btype in ["house", "town_center", "barracks"]:
		for type in ["spearman", "axeman", "villager", "scout"]:
			var r := trial(type, 6, btype)
			ok(r.hitting > 0 and r.worst <= 0.76, "%s hit a %s standing right against it (%d hitting, furthest %.2f tiles from the wall)" % [type, btype, r.hitting, r.worst])
		for type in ["archer", "slinger"]:
			var r := trial(type, 6, btype)
			var rng := float(Mods.data.units[type].range)
			ok(r.hitting == 6 and r.worst > 2.0 and r.worst <= rng + 0.01, "%s shoot a %s from range (all %d hitting, furthest %.2f tiles, range %.1f)" % [type, btype, r.hitting, r.worst, rng])
	# wall pieces too (1 tile)
	var w := trial("spearman", 4, "palisade")
	ok(w.hitting > 0 and w.worst <= 0.76, "spearmen hit a wall standing against it (furthest %.2f tiles)" % w.worst)


func _ready() -> void:
	sim_checks()
	# ---- on screen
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
	var s: Sim = Kit.real(g)
	g.ais.clear()
	g.vision.reveal_all = true
	var me: int = g.my_slot
	var foe := 1 - me
	var st: Vector2i = s.start_tiles[foe]
	var sp := free_spot(s, foe, "town_center", st)
	var b := s.spawn_building(foe, "town_center", sp.x, sp.y, true)
	b.hp = 100000
	var ids := []
	for i in 10:
		var p := s.nearest_free(Vector2i(sp.x + 8 + i % 4, sp.y + 8 + i / 4))
		ids.append(s.spawn_unit(me, "spearman" if i < 4 else ("axeman" if i < 7 else "archer"), p.x, p.y).id)
	g.send({"t": "attack", "ids": ids, "tgt": b.id})
	g.zoom_level = 2.0
	g._apply_zoom()
	g.cam.position = g.iso(sp.x + 3, sp.y + 3)
	await Kit.pause(g, 16.0)
	var spots := {}
	for id in ids:
		if s.ents.has(id) and s.ents[id].type != "archer":
			var tt: Vector2i = s.tile_of(s.ents[id])
			spots[tt - Vector2i(sp.x, sp.y)] = int(spots.get(tt - Vector2i(sp.x, sp.y), 0)) + 1
	print("melee spots around the Village Center (offset from its corner: count): ", spots)
	ok(spots.size() >= 4, "melee troops spread out around the building (%d different spots for 7)" % spots.size())
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = ids
	await Kit.pause(g, 0.3)
	var tag := OS.get_environment("SHOT")
	if tag == "":
		tag = "after"
	DirAccess.make_dir_recursive_absolute("/home/claude/art")
	get_viewport().get_texture().get_image().save_png("/home/claude/art/siege_%s.png" % tag)
	print("siege_qa: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails else 0)
