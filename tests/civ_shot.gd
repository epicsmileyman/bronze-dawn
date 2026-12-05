extends Node
## Lobby colours + civilization art: five players, each a different civ and colour, side by side.
## xvfb-run godot --path . res://tests/civ_shot.tscn

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	for i in 4:
		Net.add_ai()
	# lobby colours: unique, changeable, taken ones refused
	var ids: Array = Net.players.keys()
	ids.sort_custom(Net.slot_order)
	var cols := {}
	for id in ids:
		cols[Net.color_index(id)] = true
	ok(cols.size() == ids.size(), "everyone starts with a different colour")
	var ai1: int = ids[1]                    # computer 1 starts with red
	Net.set_color(1, 1)
	ok(Net.color_index(1) == 0, "can't take a colour someone already has")
	Net.set_color(ai1, 9)                    # move computer 1 to brown...
	ok(Net.color_index(ai1) == 9, "host can recolour a computer player")
	Net.set_color(1, 1)                      # ...and now red is free for Matt
	ok(Net.color_index(1) == 1, "pick red")
	Net.set_color(ai1, 0)                    # blue is free again
	ok(Net.color_index(ai1) == 0, "a freed colour can be taken")
	Net.set_color(ids[2], 8)
	Net.set_color(ids[3], 3)
	Net.set_color(ids[4], 6)
	# lobby screenshot
	await get_tree().create_timer(0.6).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/lobby_colors.png")
	main._open_colors(main.players_box.get_child(0).get_child(0), 1)
	await get_tree().create_timer(0.6).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/art/lobby_color_menu.png")
	for c in main.get_children():
		if c is PopupMenu:
			c.hide()
	Net.set_setting("map", "plains")
	Net.set_setting("size", "large")
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	g.ais.clear()
	ok(Mods.team_color(0).is_equal_approx(Mods.palette_color(1)), "in game, my colour is the red I picked")
	ok(Mods.team_color(2).is_equal_approx(Mods.palette_color(8)), "computer 2 is pink")
	# one little village per civilization in a row
	var civs := ["wanderers", "egyptians", "babylonians", "assyrians", "hittites"]
	var s: Sim = g.sim
	var cx := s.N / 2 - 22
	var cy := s.N / 2 - 3
	for i in 5:
		s.players[i].civ = civs[i]
		s.recompute(i)
	# clear a strip of land
	for y in range(cy - 6, cy + 12):
		for x in range(cx - 4, cx + 50):
			if s.inb(x, y):
				var e := s.ent(s.occ[s.idx(x, y)])
				if not e.is_empty():
					s.kill(e)
	for i in s.N * s.N:
		pass
	var made := 0
	for i in 5:
		var bx := cx + i * 10
		for pl in [["town_center", 0, 0], ["house", 4, 0], ["temple", 0, 4], ["storehouse", 4, 4], ["watchtower", 7, 0], ["house", 7, 2]]:
			if s.can_place(i, pl[0], bx + pl[1], cy + pl[2]):
				s.spawn_building(i, pl[0], bx + pl[1], cy + pl[2], true)
				made += 1
		for k in 6:
			var ut: String = ["villager", "villager", "spearman", "archer", "axeman", "leader"][k]
			s.spawn_unit(i, ut, bx + k % 3 + 1, cy + 8 + k / 3)
	ok(made >= 15, "villages placed (%d buildings)" % made)
	await get_tree().create_timer(0.3).timeout
	g.zoom_level = 1.25
	g._apply_zoom()
	for k in 3:
		g.cam.position = g.iso(cx + 4 + k * 17, cy + 5)
		await get_tree().create_timer(0.8).timeout
		get_viewport().get_texture().get_image().save_png("/home/claude/art/civ_villages_%d.png" % k)
	# art really switched
	var eg_house: String = g.civ_art(1, Mods.data.buildings.house.sprites[2])
	ok(eg_house.contains("/civs/egyptians/"), "Egyptian houses use Egyptian art (%s)" % eg_house)
	ok(g.civ_art(0, Mods.data.buildings.house.sprites[2]).contains("/civs/wanderers/"), "Wanderers live in tents")
	ok(g.civ_art(0, Mods.data.units.villager.sprite) == Mods.data.units.villager.sprite, "Wanderer people keep the default look")
	ok(g.civ_art(4, Mods.data.units.villager.sprite).contains("/civs/hittites/"), "Hittite villagers use Hittite art")
	print("===== CIV QA: %d passed, %d failed =====" % [passes, fails])
	get_tree().quit()
