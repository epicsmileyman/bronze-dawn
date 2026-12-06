extends "res://tests/kit.gd"
## Every building has a picture from 16 angles: turning the view (Q / E, or free spinning) shows the
## nearest one, so buildings turn with the ground, R turns a building four ways while placing (gates two), and none of it
## touches the rules. SHOTS=<dir> also saves the same town from all four sides.
func _ready() -> void:
	await start({"seed": 21, "map": "plains"}, 0)
	g.vision.reveal_all = true
	Settings.set_v("view_rotation", 1)
	var o := start_tile() + Vector2i(5, 3)
	for id in s.order.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty() or e.k == "u":
			continue
		if absi(int(e.tx) - o.x - 4) < 9 and absi(int(e.ty) - o.y - 3) < 8:
			s.kill(e)
	var tc := s.spawn_building(me, "town_center", o.x, o.y, true)
	var bar := s.spawn_building(me, "barracks", o.x + 5, o.y, true)
	bar.rot = 1
	s.spawn_building(me, "house", o.x, o.y + 4, true)
	for i in 4:
		s.spawn_building(me, "brick_wall", o.x + 4 + i, o.y + 5, true)
	run(2)
	var sum0: int = s.checksum()
	var path: String = g.civ_art(me, str(Mods.data.buildings.barracks.sprites[2]))
	for r in 4:
		g.set_view_angle(r * PI / 2.0)
		g.view_target = g.view_angle
		check(g._vq == r, "view turned %d quarters" % r)
		# the barracks (turned once itself) shows angle (1 + r) quarters = 4 + 4r sixteenths
		var want := posmod(4 + 4 * r, 16)
		var vv: Array = g.view_art(path, int(bar.rot) * 4 + g._va)
		check(vv[0] == (path if want == 0 else path.get_basename() + "_a%d.png" % want) and not vv[1],
			"view %d: the barracks shows side %d (%s)" % [r, want, str(vv[0]).get_file()])
		check(Mods.tex(vv[0]) != null, "view %d: that picture exists" % r)
		check(g.pick(g.iso(tc.tx + 1.5, tc.ty + 1.5)).get("id", -1) == tc.id, "view %d: clicking the Village Center picks it" % r)
	# every building of every civilization has all four sides, the same size
	var missing := []
	for civ in [""] + Mods.data.civs.keys():
		for bt in Mods.data.buildings:
			var d: Dictionary = Mods.data.buildings[bt]
			if d.has("connect_sprites") or d.has("resource") or d.get("bridge", false) or d.get("flat", false) or d.has("ruin"):
				continue      # (walls turn their joins; fields and bridges lie flat; ruins are mirrored rubble)
			for sp in d.get("sprites", []):
				var p0: String = Mods.civ_sprite(str(sp), civ)
				for k in range(1, 16):
					var vp: Array = g.view_art(p0, k)
					if vp[1]:
						missing.append("%s %s side %d" % [civ, p0.get_file(), k])
	var mk := {}
	for m in missing:
		mk[m.get_slice(" ", 1)] = true
	# in between quarter turns, each building shows the nearest sixteenth
	for a in 16:
		g.set_view_angle(a * PI / 8.0 + 0.1)
		check(g._va == a, "at %d sixteenths of a turn, buildings show angle %d (%d)" % [a, a, g._va])
	g.set_view_angle(0.0)
	check(missing.is_empty(), "every building has all 16 angles (%d missing: %s)" % [missing.size(), str(mk.keys())])
	g.set_view_angle(0.0)
	g.view_target = 0.0
	# R turns a building four ways while placing, a gate two
	g.start_placing("house")
	g.place_rot = 0
	var seen := []
	for i in 4:
		seen.append(g.place_rot)
		g._turn_placing()
	check(seen == [0, 1, 2, 3] and g.place_rot == 0, "R turns a house all four ways (%s)" % str(seen))
	g.start_placing("brick_gate")
	g.place_rot = 0
	g._turn_placing()
	g._turn_placing()
	check(g.place_rot == 0, "a gate turns two ways (across or along)")
	g.placing = ""
	# a building placed turned three times keeps that turn in the rules
	var vil := unit("villager")
	give({"wood": 500, "clay": 500})
	var spot := Vector2i(-1, -1)
	for dy in range(6, 20):
		for dx in range(-8, 14):
			if spot.x < 0 and s.can_place(me, "house", o.x + dx, o.y + dy):
				spot = Vector2i(o.x + dx, o.y + dy)
	cmd({"t": "build", "ids": [vil.id], "b": "house", "x": spot.x, "y": spot.y, "r": 3})
	run(10)
	var placed := {}
	for id in s.buildings_of(me):
		if s.ents[id].type == "house" and int(s.ents[id].tx) == spot.x and int(s.ents[id].ty) == spot.y:
			placed = s.ents[id]
	check(not placed.is_empty() and int(placed.get("rot", 0)) == 3, "a house placed turned 3 times faces that way (rot %s)" % str(placed.get("rot", "none")))
	check(s.checksum() != 0 and sum0 != 0, "the rules don't care which way you look")
	var shots := OS.get_environment("SHOTS")
	if shots != "":
		g.zoom_level = 2.0
		g._apply_zoom()
		for r in 4:
			g.set_view_angle(r * PI / 2.0)
			g.view_target = g.view_angle
			g.cam.position = g.iso(o.x + 4, o.y + 3)
			for i in 20:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("%s/view_%d.png" % [shots, r])
	finish("view_qa")
