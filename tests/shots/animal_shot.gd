extends Node
## Screenshots: the new wild animals grazing, an aurochs charging its hunter, and fishing off the bank.

func vills(s: Sim, slot: int) -> Array:
	return s.order.filter(func(id): return s.ents[id].k == "u" and s.ents[id].owner == slot and s.ents[id].type == "villager").map(func(id): return s.ents[id])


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
	g.vision.reveal_all = true
	var c: Vector2i = s.start_tiles[g.my_slot]
	var vs := vills(s, g.my_slot)
	# a row of every animal, small to big, east of the Village Center
	var kinds := ["hare", "gazelle", "ostrich", "deer", "boar", "aurochs"]
	var base := Vector2i(c.x + 4, c.y + 5)
	var spawned := []
	for i in kinds.size():
		for k in 2:
			var t := s.nearest_free(base + Vector2i(i * 2, k * 2 - 1), 3)
			spawned.append(s.spawn_resource(kinds[i], t.x, t.y))
	g.zoom_level = 2.2
	g._apply_zoom()
	g.cam.position = g.iso(base.x + 5.0, base.y + 0.5)
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/animals.png")
	# the hunt: two villagers spear an aurochs; it turns and charges
	var au: Dictionary = spawned[10]
	s.apply_cmd(Net.my_id(), {"t": "gather", "ids": [vs[0].id, vs[1].id], "tgt": au.id})
	var waited := 0
	Engine.time_scale = 3.0
	while (not au.has("ax") or s.tick - int(au.get("gored", -99)) > 1) and waited < 2000:
		await get_tree().process_frame
		waited += 1
	Engine.time_scale = 0.05
	g.cam.position = g.iso(float(au.ax) / Sim.M, float(au.ay) / Sim.M) if au.has("ax") else g.iso(au.tx, au.ty)
	for i in 8:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/aurochs_charge.png")
	Engine.time_scale = 1.0
	print("charge: ax ", au.has("ax"), " hp ", au.hp, " hunter hp ", vs[0].hp, ",", vs[1].hp)
	# fishing: the shoal nearest home, a villager on the bank
	var best := {}
	var bd := 1 << 30
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "r" and e.type == "fish":
			var d := absi(e.tx - c.x) + absi(e.ty - c.y)
			if d < bd:
				bd = d
				best = e
	if best.is_empty():
		for r in range(2, 40):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if best.is_empty() and s._shore_water(c.x + dx, c.y + dy):
						best = s.spawn_resource("fish", c.x + dx, c.y + dy)
	# a second shoal along the shore for the picture
	var fishers := [vs[2]]
	for v in vs.slice(3, 5):
		fishers.append(v)
	var taken := {}
	for i in fishers.size():
		var v: Dictionary = fishers[i]
		var tl := Vector2i(-1, -1)
		for d in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var q: Vector2i = Vector2i(best.tx, best.ty) + d
			if tl.x < 0 and not taken.has(q) and s.terrain[s.idx(q.x, q.y)] != 3 and s.occ[s.idx(q.x, q.y)] == 0:
				tl = q
		if tl.x < 0:
			continue
		taken[tl] = true
		v.x = tl.x * Sim.M + Sim.M / 2
		v.y = tl.y * Sim.M + Sim.M / 2
		v.path = []
		s.apply_cmd(Net.my_id(), {"t": "gather", "ids": [v.id], "tgt": best.id})
	for i in 30:
		await get_tree().process_frame
	g.cam.position = g.iso(best.tx + 0.0, best.ty + 0.0)
	await get_tree().create_timer(2.0).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/fishing.png")
	print("fishing at ", best.tx, ",", best.ty, " ", bd, " tiles; st ", fishers.map(func(v): return v.st))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
