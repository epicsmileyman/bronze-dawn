extends "res://tests/kit.gd"
## The view turned over a river: the water must turn with the land (it once stayed put).
func _ready() -> void:
	Settings.set_v("view_rotation", 2)
	await start({"map": "river", "seed": 77}, 1)
	g.vision.reveal_all = true
	# find a shore tile near the middle
	var c := Vector2i(s.N / 2, s.N / 2)
	var best := c
	for r in 40:
		var found := false
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var p := c + Vector2i(dx, dy)
				if s.inb(p.x+3,p.y+3) and s.terrain[s.idx(p.x, p.y)] == 3 and s.terrain[s.idx(p.x + 3, p.y + 3)] != 3:
					best = p; found = true; break
			if found: break
		if found: break
	g.zoom_level = 1.0
	g._apply_zoom()
	for deg in [0, 90, 30]:
		g.view_target = deg_to_rad(deg)
		g.set_view_angle(deg_to_rad(deg))
		g.cam.position = g.iso(best.x, best.y)
		await get_tree().create_timer(0.8).timeout
		var img := get_viewport().get_texture().get_image()
		save_shot(img, "rg_%d" % deg)
		# the water tile itself must look like water (blue) on screen, whatever the turn
		var sp: Vector2 = get_viewport().get_canvas_transform() * g.iso(best.x + 0.5, best.y + 0.5)
		var col := img.get_pixelv(Vector2i(sp))
		var blue := col.b > col.r + 0.15
		check(blue, "water under the river at %d degrees (%s)" % [deg, col])
	finish("rot_ground")
