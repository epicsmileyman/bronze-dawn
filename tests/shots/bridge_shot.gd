extends Node
## Screenshots: a plank bridge and a gated bridge across the (now wide) river, people crossing, the
## gated one selected (open / close button), and one being built.

func crossings(s: Sim, near: Vector2i) -> Array:
	var out := []
	for y in range(6, s.N - 6):
		var x := 2
		while x < s.N - 3:
			if s.terrain[s.idx(x, y)] != 3 and s.terrain[s.idx(x + 1, y)] == 3:
				var w := []
				var k := x + 1
				while k < s.N - 2 and s.terrain[s.idx(k, y)] == 3:
					w.append(Vector2i(k, y))
					k += 1
				if w.size() >= 5 and w.size() <= 10 and s.walkable(Vector2i(x, y)) and s.walkable(Vector2i(k, y)):
					out.append([Vector2i(x, y), w, Vector2i(k, y), absi(x - near.x) + absi(y - near.y)])
				x = k
			x += 1
	out.sort_custom(func(a, b): return a[3] < b[3])
	return out


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("map", "river")
	Net.set_setting("seed", 7)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	var s: Sim = g.sim
	g.vision.reveal_all = true
	var me: int = g.my_slot
	var cs := crossings(s, s.start_tiles[me])
	# two crossings 6+ rows apart: plank bridge on the first, gated on the second
	var a: Array = cs[0]
	var b: Array = []
	for c in cs:
		if absi(c[0].y - a[0].y) >= 6 and absi(c[0].y - a[0].y) <= 9:
			b = c
			break
	for t in a[1]:
		var p := s.spawn_building(me, "bridge", t.x, t.y, true)
		p.rot = 0
	for t in b[1]:
		var p := s.spawn_building(me, "gate_bridge", t.x, t.y, true)
		p.rot = 0
	for t in a[1]:
		s._occupy(t.x, t.y, 1, s.occ[s.idx(t.x, t.y)])
	# people heading over the plank bridge
	var ids := []
	for k in 4:
		var u := s.spawn_unit(me, "villager", a[0].x - 1 - k % 2, a[0].y + k / 2)
		ids.append(u.id)
	s.apply_cmd(Net.my_id(), {"t": "move", "ids": ids, "x": a[2].x + 2, "y": a[2].y})
	var mid: Vector2i = (a[0] + b[2]) / 2
	g.zoom_level = 1.6
	g._apply_zoom()
	g.cam.position = g.iso(mid.x + 0.5, mid.y + 0.5)
	Engine.time_scale = 2.0
	await get_tree().create_timer(4.0).timeout
	Engine.time_scale = 1.0
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/bridges_open.png")
	# select the gated bridge and close it
	var gid: int = s.occ[s.idx(b[1][0].x, b[1][0].y)]
	g.selected = [gid]
	await get_tree().create_timer(1.0).timeout
	for bb in g.hud.buttons.get_children():
		print("button icon ", bb.icon, " tip ", bb.tooltip_text.split("\n")[0])
	get_viewport().get_texture().get_image().save_png("/home/claude/art/bridge_selected.png")
	s.apply_cmd(Net.my_id(), {"t": "lock", "ids": [gid], "on": true})
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/bridges_closed.png")
	# placing a new bridge: the ghost across the river
	var c: Array = []
	for cc in cs:
		if absi(cc[0].y - a[0].y) >= 3 and absi(cc[0].y - b[0].y) >= 3 and absi(cc[0].y - a[0].y) < 20:
			c = cc
			break
	if not c.is_empty():
		g.selected = []
		var vs := []
		for k in 2:
			vs.append(s.spawn_unit(me, "villager", c[0].x - 1, c[0].y + k).id)
		g.selected = vs
		g.placing = "bridge"
		g.wall_anchor = c[0]
		g.cam.position = g.iso(c[0].x + 4.0, c[0].y + 0.5)
		await get_tree().create_timer(0.3).timeout
		var sp: Vector2 = g.to_screen(g.iso(c[2].x + 0.5, c[2].y + 0.5))
		Input.warp_mouse(sp)
		var mm := InputEventMouseMotion.new()
		mm.position = sp
		Input.parse_input_event(mm)
		await get_tree().create_timer(0.5).timeout
		get_viewport().get_texture().get_image().save_png("/home/claude/art/bridge_placing.png")
		# and build it
		g._place_wall(false)
		Engine.time_scale = 3.0
		await get_tree().create_timer(5.0).timeout
		Engine.time_scale = 1.0
		get_viewport().get_texture().get_image().save_png("/home/claude/art/bridge_building.png")
	print("bridges at ", a[0], " and ", b[0])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
