extends Node
## Screenshots: a Roman town (forum, temple, castrum, palace, houses, legionaries) and the Roman-style
## interface (in-game panel, Upgrades window with Rome's card). Pictures go to /home/claude/art/roman_*.png.

func snap(name: String) -> void:
	for i in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/roman_%s.png" % name)


func free_spot(s: Sim, slot: int, type: String, near: Vector2i, gap := 1) -> Vector2i:
	var sz := int(s.D.buildings[type].get("size", 1))
	for r in range(1, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var x := near.x + dx
				var y := near.y + dy
				if s.can_place(slot, type, x, y) and s.area_free(x - gap, y - gap, sz + gap * 2):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.set_setting("map", "plains")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = g.sim
	var me: int = g.my_slot
	var p: Dictionary = s.players[me]
	p.tech_points = 12
	g.send({"t": "choose_civ", "civ": "romans"})
	await get_tree().create_timer(0.5).timeout
	print("civilization: ", p.civ)
	p.techs["bronze_age"] = true
	p.techs["palaces"] = true
	p.res.research = 16
	for r in ["food", "wood", "clay", "metal", "bricks", "leather"]:
		p.res[r] = 900
	s.recompute(me)
	g.vision.reveal_all = true
	var home: Vector2i = s.start_tiles[me]
	# the leader settles nothing here: plant the town directly
	for id in s.order.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if not e.is_empty() and e.k == "r" and absi(e.tx - home.x) < 14 and absi(e.ty - home.y) < 14:
			s.kill(e)
	var tcp := free_spot(s, me, "town_center", home, 1)
	var tc := s.spawn_building(me, "town_center", tcp.x, tcp.y, true)
	var plan := [["temple", Vector2i(tcp.x + 5, tcp.y - 1)], ["barracks", Vector2i(tcp.x - 1, tcp.y + 5)],
		["palace", Vector2i(tcp.x + 5, tcp.y + 4)], ["house", Vector2i(tcp.x - 3, tcp.y)], ["house", Vector2i(tcp.x - 3, tcp.y + 3)],
		["house", Vector2i(tcp.x + 1, tcp.y - 4)], ["storehouse", Vector2i(tcp.x - 4, tcp.y - 3)], ["smithy", Vector2i(tcp.x + 9, tcp.y - 1)]]
	for pl in plan:
		var at := free_spot(s, me, pl[0], pl[1], 0)
		if at.x >= 0:
			s.spawn_building(me, pl[0], at.x, at.y, true)
	var kinds := ["spearman", "spearman", "spearman", "spearman", "axeman", "axeman", "archer", "archer", "champion", "villager", "villager", "scout"]
	var k := 0
	for u in kinds:
		var q := s.nearest_free(Vector2i(tcp.x + 3 + k % 4, tcp.y + 3 + k / 4))
		if s.D.units.has(u):
			s.spawn_unit(me, u, q.x, q.y)
		k += 1
	s._update_pop()
	g.zoom_level = 1.6
	g._apply_zoom()
	g.cam.position = g.iso(tcp.x + 3.5, tcp.y + 2.5)
	g.selected = [tc.id]
	await get_tree().create_timer(1.5).timeout
	await snap("town")
	g.zoom_level = 2.4
	g._apply_zoom()
	g.cam.position = g.iso(tcp.x + 4, tcp.y + 3.5)
	g.selected = []
	await get_tree().create_timer(1.0).timeout
	await snap("legion")
	# the interface: the Upgrades window on Rome's card, then the in-game menu
	g.hud.tree.open()
	g.hud.tree._select("civ:romans")
	await get_tree().create_timer(0.5).timeout
	await snap("upgrades_rome")
	var scroll: ScrollContainer = g.hud.tree.find_children("*", "ScrollContainer", true, false)[0]
	scroll.scroll_vertical = 10000
	g.hud.tree._select("tech:testudo")
	await get_tree().create_timer(0.5).timeout
	await snap("upgrades_civs")
	g.hud.tree.visible = false
	g.hud.toggle_menu()
	await snap("menu")
	g.hud.toggle_menu()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
