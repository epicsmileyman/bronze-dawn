extends Node
## Screenshot pairs MID-TURN (gpu_units_shot's scene): the view at 20, 45 and 70 degrees while turning,
## "gpu_units" off, then on with the band meshes filled 15 degrees earlier (without multi_core they are
## filled once a step, and the game is frozen: the shader moves them the rest of the way; with MC=1 VT=1
## the worker fills them again at the new angle). OUT=<prefix> for the PNGs.
## GS=1: "gpu_statics" switched with it, at normal zoom, over a wider scene (trees and rocks around, both
## players' buildings, walls, a tower, a road): turnN_True.png is three frames after the angle changed
## (the shader has moved everything; only the buckets the frame budget reached have this angle's building
## pictures), turnN_settled.png once every bucket is of this angle (must match turnN_False.png).

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("multi_core", OS.get_environment("MC") == "1")
	Settings.set_v("view_threads", OS.get_environment("VT") == "1")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	var s = g.authority()          # (with multi_core: the real game, between its steps)
	g.vision.reveal_all = true
	var me: int = g.my_slot
	var st: Vector2i = s.start_tiles[me]
	# a few buildings in the open near the start, units walking around and between them
	var c: Vector2i = st + Vector2i(7, 3)
	var built := []
	for want in [["house", Vector2i(0, 0)], ["storehouse", Vector2i(4, 1)], ["barracks", Vector2i(1, 5)]]:
		var at: Vector2i = c + want[1]
		var done := false
		for r in range(0, 6):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if not done and s.area_free(at.x + dx - 1, at.y + dy - 1, 5):
						built.append(s.spawn_building(me, want[0], at.x + dx, at.y + dy, true))
						done = true
	var gs_on := OS.get_environment("GS") == "1"
	if gs_on:
		for k in 7:
			if s.area_free(c.x - 2 + k, c.y + 9, 1):
				s.spawn_building(me, "palisade", c.x - 2 + k, c.y + 9, true)
		for k in 5:
			if s.area_free(c.x + 8, c.y + 3 + k, 1):
				s.spawn_building(me, "brick_wall", c.x + 8, c.y + 3 + k, true)
		if s.area_free(c.x + 10, c.y + 9, 1):
			s.spawn_building(me, "watchtower", c.x + 10, c.y + 9, true)
		var other: int = 1 - me
		for want in [["house", Vector2i(-5, -5)], ["storehouse", Vector2i(-1, -7)], ["house", Vector2i(3, -6)]]:
			var at: Vector2i = c + want[1]
			var done := false
			for r in range(0, 5):
				for dy in range(-r, r + 1):
					for dx in range(-r, r + 1):
						if not done and s.area_free(at.x + dx - 1, at.y + dy - 1, 4):
							s.spawn_building(other, want[0], at.x + dx, at.y + dy, true)
							done = true
		for k in 12:
			s.roads[s.idx(c.x - 4 + k, c.y + 7)] = true
		s.roads_ver += 1
	var ids := []
	var hurt := 0
	for k in 18:
		var u: Dictionary = s.spawn_unit(me, "axeman" if k % 3 else "spearman", c.x - 3 + k % 6, c.y - 3 + k / 6)
		ids.append(u["id"])
		if k % 2 == 0:
			u["hp"] = maxi(1, int(u["hp"]) * (3 + k % 5) / 9)
			hurt += 1
	# villagers carrying loads home
	var vids := []
	for k in 6:
		var v: Dictionary = s.spawn_unit(me, "villager", c.x + 8, c.y - 2 + k)
		v["carry_n"] = 5
		v["carry_t"] = ["food", "wood", "clay", "metal"][k % 4]
		vids.append(v["id"])
	# groups ordered across the buildings (each walks around, in front of, behind)
	for i in ids.size():
		var b: Dictionary = built[i % built.size()]
		var tgt := Vector2i(int(b["tx"]) + (5 if i % 2 else -3), int(b["ty"]) + (4 if i % 4 < 2 else -3))
		g.send({"t": "move", "ids": [ids[i]], "x": tgt.x, "y": tgt.y})
	g.send({"t": "move", "ids": vids, "x": c.x - 4, "y": c.y + 6})
	g.cam.zoom = Vector2(1.0, 1.0) if gs_on else Vector2(2.0, 2.0)
	g.cam.position = g.iso(c.x + 2.5, c.y + 2.5)
	await get_tree().create_timer(float(OS.get_environment("WAIT")) if OS.get_environment("WAIT") != "" else 2.2).timeout
	Engine.time_scale = 0.0
	# (with multi_core a step already handed to the other core still arrives: wait until none does)
	var same := 0
	var t0: int = g.sim.tick
	for i in 120:
		await get_tree().process_frame
		same = same + 1 if g.sim.tick == t0 else 0
		t0 = g.sim.tick
		if same >= 8:
			break
	var out := OS.get_environment("OUT")
	for deg in [20, 45, 70]:
		for on in [false, true]:
			Settings.set_v("gpu_units", false)
			if gs_on:
				Settings.set_v("gpu_statics", on)
			g.set_view_angle(deg_to_rad(deg - 15))
			g.view_target = g.view_angle
			for i in 2:
				await get_tree().process_frame
			Settings.set_v("gpu_units", on)
			for i in 3:
				await get_tree().process_frame
			g.set_view_angle(deg_to_rad(deg))
			g.view_target = g.view_angle
			g._turned_ms = Time.get_ticks_msec() + 100000       # (turning, as during a real turn)
			for i in 3:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out + "turn%d_%s.png" % [deg, str(on)])
			if on and gs_on:
				var waited := 0
				while (g._gs_redo or g._gs_mixed) and waited < 300:
					await get_tree().process_frame
					waited += 1
				for i in 2:
					await get_tree().process_frame
				get_viewport().get_texture().get_image().save_png(out + "turn%d_settled.png" % deg)
				print("angle ", deg, " statics settled after ", waited, " frames; buckets ", g._gs_cell.size(), " rows ", g._gs_bands.size())
			if on:
				var plain := 0
				for b in g._gu_bands:
					for mt in b[2]:
						plain += (mt[0] as MultiMesh).instance_count
				print("angle ", deg, " turning ", g.is_turning(), " shader-moved ", g._gu_turned, " plain ", plain, " special ", g._gu_special.size())
	g._turned_ms = -100000
	Engine.time_scale = 1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
