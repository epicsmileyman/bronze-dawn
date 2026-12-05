extends Node
## Screenshots of one map type (run once per type):  MAP=river|desert|plains|lakes
## env_<map>_home.png (the start area), env_<map>_water.png (the nearest water), env_<map>_wide.png (zoomed out)

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var mp := OS.get_environment("MAP") if OS.get_environment("MAP") != "" else "river"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("map", mp)
	Net.set_setting("seed", 4242)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	var s: Sim = g.sim
	print("map type: ", s.map_type)
	g.vision.reveal_all = true
	g.hud.visible = false
	var st: Vector2i = s.start_tiles[g.my_slot]
	# the nearest open water (a few tiles in from its edge)
	var wt := st
	var found := false
	var mid := Vector2i(s.N / 2, s.N / 2)
	for r in range(0, 120):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if found or maxi(absi(dx), absi(dy)) != r:
					continue
				var x := mid.x + dx
				var y := mid.y + dy
				if s.inb(x, y) and s.terrain[s.idx(x, y)] == 3:
					wt = Vector2i(x, y)
					found = true
	if mp == "mountains":
		var best := 0
		for id in s.order:
			var e: Dictionary = s.ents[id]
			if e.k == "r" and e.type == "mountain_3":
				var cnt := 0
				for id2 in s.order:
					var f: Dictionary = s.ents[id2]
					if f.k == "r" and str(f.type).begins_with("mountain") and absi(f.tx - e.tx) < 8 and absi(f.ty - e.ty) < 8:
						cnt += 1
				if cnt > best:
					best = cnt
					wt = Vector2i(e.tx, e.ty)
	var shots := [["home", st + Vector2i(3, 3), 1.3], ["water", wt + Vector2i(2, 2), 1.1], ["wide", Vector2i(s.N / 2, s.N / 2), 0.32]]
	for sh in shots:
		g.zoom_level = sh[2]
		g._apply_zoom()
		g.cam.position = g.iso(sh[1].x, sh[1].y)
		await get_tree().create_timer(1.2).timeout
		get_viewport().get_texture().get_image().save_png("/home/claude/art/env_%s_%s.png" % [mp, sh[0]])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()


## Water that's the main river or a lake (not a pond): plenty of water around it.
func _deep(s: Sim, x: int, y: int) -> bool:
	if not s.inb(x, y) or s.terrain[s.idx(x, y)] != 3:
		return false
	var n := 0
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			if s.inb(x + dx, y + dy) and s.terrain[s.idx(x + dx, y + dy)] == 3:
				n += 1
	return n >= 26
