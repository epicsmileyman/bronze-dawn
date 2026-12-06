extends "res://tests/kit.gd"
## Screenshots of a river or stream on one map: a wide view and a close one.
## MAP=<river|plains|lakes|mountains> SEED=<n> OUT=<prefix>  (writes <prefix>_wide.png, <prefix>_close.png)
## MAXW=<n>: most water tiles in the 15x15 window (lower = only thin streams).
## Prints RIVER: <count> for how many river tiles it found (0 = no river on this seed).
func _ready() -> void:
	checks = false
	var map := OS.get_environment("MAP")
	var sd := int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 4242
	await start({"seed": sd, "map": map, "size": "medium"}, 1)
	run(30)
	g.vision.reveal_all = true
	# river tiles: water in a narrow channel that runs right through a 15x15 window
	var maxw := int(OS.get_environment("MAXW")) if OS.get_environment("MAXW") != "" else 90
	var spots := []
	for y in range(8, s.N - 8):
		for x in range(8, s.N - 8):
			if s.terrain[s.idx(x, y)] != 3:
				continue
			var n := 0
			var sides := {}
			for dy in range(-7, 8):
				for dx in range(-7, 8):
					if s.terrain[s.idx(x + dx, y + dy)] == 3:
						n += 1
						if dx == -7: sides["w"] = 1
						if dx == 7: sides["e"] = 1
						if dy == -7: sides["n"] = 1
						if dy == 7: sides["s"] = 1
			if n < maxw and sides.size() >= 2:
				spots.append(Vector2i(x, y))
	print("RIVER: %d" % spots.size())
	if spots.is_empty():
		finish("river_shot")
		return
	var mid := Vector2(s.N / 2.0, s.N / 2.0)
	var pick: Vector2i = spots[0]
	for p in spots:
		if Vector2(p).distance_to(mid) < Vector2(pick).distance_to(mid):
			pick = p
	g.selected = []
	var out := OS.get_environment("OUT")
	for shot in [["wide", 0.55], ["close", 1.7]]:
		g.zoom_level = shot[1]
		g._apply_zoom()
		g.cam.position = g.iso(pick.x + 0.5, pick.y + 0.5)
		for i in 30:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [out, shot[0]])
	finish("river_shot")
