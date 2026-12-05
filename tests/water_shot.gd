extends Node
## Screenshots of rivers and lakes (rounded shores).

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	for mt in ["river", "lakes"]:
		Net.single_player("Matt")
		Net.set_setting("map", mt)
		Net.start_game()
		await get_tree().create_timer(1.0).timeout
		var g = main.game
		# find the water tile with the most shoreline nearby
		var best := Vector2i(g.sim.N / 2, g.sim.N / 2)
		var best_n := -1
		for y in range(6, g.sim.N - 6, 2):
			for x in range(6, g.sim.N - 6, 2):
				if g.sim.terrain[g.sim.idx(x, y)] != 3:
					continue
				var n := 0
				for dy in range(-5, 6):
					for dx in range(-5, 6):
						if g.sim.terrain[g.sim.idx(x + dx, y + dy)] != 3:
							n += 1
				if n > best_n and n < 90:
					best_n = n
					best = Vector2i(x, y)
		g.cam.position = g.iso(best.x, best.y)
		g.zoom_level = 2.0
		g._apply_zoom()
		await get_tree().create_timer(0.6).timeout
		get_viewport().get_texture().get_image().save_png("/home/claude/art/water_%s.png" % mt)
		g.quit_requested.emit()
		await get_tree().create_timer(0.6).timeout
		Net.leave()
		await get_tree().create_timer(0.3).timeout
	get_tree().quit()
