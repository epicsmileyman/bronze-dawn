extends "res://tests/kit.gd"
## A big lived-in town for a computer player (about 100 buildings, 200 people, everyone busy), then a
## full 360-degree turn round it, one PNG per frame. OUT=<dir> FRAMES= ZOOM= CIV= WARM=<ticks first>
func _ready() -> void:
	checks = false
	await start({"seed": 31, "map": "plains", "size": "large", "pop_limit": "500", "seasons": "off"}, 1)
	var ai := 1 if me == 0 else 0
	var p: Dictionary = s.players[ai]
	p.civ = OS.get_environment("CIV") if OS.get_environment("CIV") != "" else "babylonians"
	p.founded = true
	for r in p.res:
		p.res[r] = 3000
	var c: Vector2i = s.start_tiles[ai]
	# clear the land: everything that isn't the AI's own within 26 tiles
	for id in s.order.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty() or not e.has("tx"):
			continue
		if absi(int(e.tx) - c.x) < 26 and absi(int(e.ty) - c.y) < 26 and (e.k == "r" or e.k == "b"):
			s.kill(e)
	var plan := ["town_center", "palace", "temple", "temple", "market", "barracks", "barracks", "barracks",
		"archery_range", "archery_range", "smithy", "smithy", "kiln", "kiln", "kiln"]
	for i in 6:
		plan.append("storehouse")
	for i in 6:
		plan.append("watchtower")
	for i in 52:
		plan.append("house")
	for i in 16:
		plan.append("farm")
	var made := 0
	var spots := []
	for dy in range(-22, 23):
		for dx in range(-22, 23):
			spots.append(Vector2i(dx, dy))
	spots.sort_custom(func(a, b): return a.length_squared() < b.length_squared())
	for t in plan:
		var n: int = int(Mods.data.buildings[t].get("size", 1))
		var margin := 0 if t == "farm" else 1
		for o in spots:
			var x: int = c.x + o.x - n / 2
			var y: int = c.y + o.y - n / 2
			if t == "farm" and o.length() < 14:
				continue          # fields round the outside
			if s.area_free(x - margin, y - margin, n + 2 * margin) and _land(x - margin, y - margin, n + 2 * margin):
				var b := s.spawn_building(ai, t, x, y, true)
				if not b.is_empty():
					made += 1
					break
	s.recompute(ai)
	# 200 people: villagers and a garrison of every kind of soldier
	var kinds := []
	for i in 150:
		kinds.append("villager")
	for u in ["spearman", "axeman", "archer", "slinger"]:
		for i in 12:
			kinds.append(u)
	kinds.append("leader")
	var people := 0
	var k := 0
	for o in spots:
		if k >= kinds.size():
			break
		var t2: Vector2i = c + o
		if o.length() > 4 and s.walkable(t2) and s.occ[s.idx(t2.x, t2.y)] == 0 and (o.x + o.y) % 2 == 0:
			if not Mods.data.units.has(kinds[k]):
				k += 1
				continue
			var u := s.spawn_unit(ai, kinds[k], t2.x, t2.y)
			if not u.is_empty():
				people += 1
			k += 1
	var nb := s.buildings_of(ai).size()
	print("VILLAGE: %d buildings, %d people, civ %s" % [nb, people, p.civ])
	check(nb >= 90, "about 100 buildings (%d)" % nb)
	check(people >= 190, "about 200 people (%d)" % people)
	g.vision.reveal_all = true
	Settings.set_v("view_rotation", 2)
	# let the computer player put everyone to work
	run(int(OS.get_environment("WARM")) if OS.get_environment("WARM") != "" else 900)
	g.selected = []
	g.zoom_level = float(OS.get_environment("ZOOM")) if OS.get_environment("ZOOM") != "" else 0.8
	g._apply_zoom()
	var out := OS.get_environment("OUT")
	var frames := int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 480
	if out != "":
		for f in frames:
			g.set_view_angle(TAU * f / frames)
			g.view_target = g.view_angle
			g.cam.position = g.iso(c.x + 0.5, c.y + 0.5)
			for i in (20 if f == 0 else 2):
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("%s/f_%03d.png" % [out, f])
	finish("village_spin")


func _land(x: int, y: int, n: int) -> bool:
	for yy in range(y, y + n):
		for xx in range(x, x + n):
			if not s.inb(xx, yy) or s.terrain[s.idx(xx, yy)] == 3 or s.terrain[s.idx(xx, yy)] >= 5:
				return false
	return true
