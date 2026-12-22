extends "res://tests/kit.gd"
## A lived-in screenshot of one environment: computer players build for a while, then the camera
## looks at one of their towns. MAP=<river|desert|plains|lakes> OUT=<png> TICKS=<n> [ZOOM=1.6]
## NEAR_WATER=1: the town nearest a river, framed with it (LERP=0.8: how far towards the water).
var best := 1          # the computer player with the most buildings
var most := -1         # ... how many


func _ready() -> void:
	checks = false
	var c: Vector2 = await _town()
	g.selected = []
	g.zoom_level = float(OS.get_environment("ZOOM")) if OS.get_environment("ZOOM") != "" else 1.6
	g._apply_zoom()
	g.cam.position = g.iso(c.x, c.y)
	for i in 30:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT"))
	print("SHOT %s: %s, %d buildings, %d:%02d" % [OS.get_environment("MAP"), s.players[best].get("civ", ""), most, s.tick / 600, (s.tick / 10) % 60])
	finish("env_shot")


## Plays TICKS steps; where to look.
func _town() -> Vector2:
	await start({"seed": 17, "map": OS.get_environment("MAP"), "size": "small"}, 2)
	var ticks := int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 6000
	run(ticks)
	g.vision.reveal_all = true
	# the AI town with the most buildings
	for p in s.players:
		if p.slot == me:
			continue
		var nb: int = s.buildings_of(p.slot).size()
		if nb > most:
			most = nb
			best = p.slot
	var vc := {}
	for id in s.buildings_of(best):
		if s.ents[id].type == "town_center":
			vc = s.ents[id]
	var c: Vector2 = Vector2(vc.tx + 1.5, vc.ty + 2.5) if not vc.is_empty() else Vector2(s.start_tiles[best])
	if OS.get_environment("NEAR_WATER") == "1":
		# the town nearest a stretch of water, framed with it
		var pick := c
		var pickd := 1e9
		var pickw := c
		for p in s.players:
			if p.slot == me:
				continue
			for id in s.buildings_of(p.slot):
				if s.ents[id].type != "town_center":
					continue
				var tcc := Vector2(s.ents[id].tx + 1.5, s.ents[id].ty + 1.5)
				var w := _near_water(tcc)
				if tcc.distance_to(w) < pickd:
					pickd = tcc.distance_to(w)
					pick = tcc
					pickw = w
		c = pick.lerp(pickw, float(OS.get_environment("LERP")) if OS.get_environment("LERP") != "" else 0.8)
	return c


func _near_water(c: Vector2) -> Vector2:
	var bestd := 1e9
	var wt := c
	for y in range(maxi(0, int(c.y) - 40), mini(s.N, int(c.y) + 40)):
		for x in range(maxi(0, int(c.x) - 40), mini(s.N, int(c.x) + 40)):
			if s.terrain[s.idx(x, y)] != 3:
				continue
			var wet := 0
			for dy in range(-6, 7, 2):
				for dx in range(-6, 7, 2):
					if s.inb(x + dx, y + dy) and s.terrain[s.idx(x + dx, y + dy)] == 3:
						wet += 1
			var dd := Vector2(x, y).distance_to(c)
			if wet >= 20 and dd < bestd:   # a river, not the town pond
				bestd = dd
				wt = Vector2(x, y)
	return wt
