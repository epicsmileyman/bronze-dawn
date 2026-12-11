extends Node
## Runs the menu backdrop for a while and checks walkers never enter a blocked tile.
func _ready() -> void:
	var bg = load("res://scripts/ui/menu_bg.gd").new()
	bg.size = Vector2(1280, 720)
	add_child(bg)
	await get_tree().process_frame
	var bad := 0
	var moves := 0
	for i in 6000:
		bg._process(1.0 / 30.0)
		for w in bg._walkers:
			# sample the body around the feet
			for off in [Vector2.ZERO, Vector2(0.2, 0), Vector2(-0.2, 0), Vector2(0, 0.2), Vector2(0, -0.2)]:
				var p: Vector2 = w.pos + off
				if bg._astar.is_point_solid(Vector2i(floori(p.x), floori(p.y))):
					bad += 1
					break
			if not w.path.is_empty():
				moves += 1
	print("menu walkers: moving samples ", moves, "  inside blocked tiles ", bad)
	get_tree().quit()
