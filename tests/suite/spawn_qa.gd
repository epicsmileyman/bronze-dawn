extends "res://tests/kit.gd"
## Spawn points: the button on a building that trains units, the flag cursor, placing the flag,
## new units walking to it (spread round it), removing it. OUT=<folder> saves pictures.


func free_spot(s: Sim, slot: int, type: String, near: Vector2i) -> Vector2i:
	var n := int(s.D.buildings[type].get("size", 1))
	for r in range(3, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var x := near.x + dx
				var y := near.y + dy
				if s.can_place(slot, type, x, y) and s.area_free(x - 2, y - 2, n + 4):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


func find_button(n: Node, name: String) -> Button:
	if n.is_queued_for_deletion():
		return null
	if n is Button and str(n.name).begins_with(name):
		return n
	for c in n.get_children():
		var b := find_button(c, name)
		if b:
			return b
	return null


func _ready() -> void:
	own_pointer = true          # (the real mouse may be moving about)
	await start({"seed": 4242}, 1)     # (the same land every time)
	g.ais.clear()
	var home: Vector2i = s.start_tiles[me]
	s.players[me].res = {"food": 9000, "wood": 9000, "clay": 9000, "metal": 9000, "leather": 500, "bricks": 500, "research": 50}
	var tcp := free_spot(s, me, "town_center", home)
	s.spawn_building(me, "town_center", tcp.x, tcp.y, true)
	for k in 6:
		var hs := free_spot(s, me, "house", Vector2i(tcp.x - 6, tcp.y))
		s.spawn_building(me, "house", hs.x, hs.y, true)
	var bp := free_spot(s, me, "barracks", Vector2i(tcp.x + 6, tcp.y + 2))
	var bar := s.spawn_building(me, "barracks", bp.x, bp.y, true)
	s._update_pop()
	g.zoom_level = 2.0
	g._apply_zoom()
	# (open ground all round the flag: with a tree beside it one of the five stands a tile further out, as it should)
	var flag_tile := Vector2i(-1, -1)
	for d in [[7, 4], [7, 3], [7, 5], [6, 4], [8, 4], [7, 2], [7, 6], [6, 6], [4, 7], [5, 7], [3, 7], [-4, 4], [-4, 2], [4, -4]]:
		if flag_tile.x < 0 and s.area_free(bp.x + d[0] - 1, bp.y + d[1] - 1, 3):
			flag_tile = Vector2i(bp.x + d[0], bp.y + d[1])
	check(flag_tile.x >= 0, "open ground near the barracks for the flag")
	g.cam.position = g.iso((bp.x + flag_tile.x) / 2.0 + 1, (bp.y + flag_tile.y) / 2.0 + 1)
	await show_panel(g, [bar.id])

	# ---- the button
	var btn := find_button(g.hud, "SpawnPoint")
	check(btn != null and not btn.disabled, "a selected barracks has a Spawn point button")
	check(btn != null and "Spawn point" in str(btn.get_meta("tip", btn.tooltip_text)), "its tooltip says what it does")
	btn.pressed.emit()
	await frame(g)
	check(g.rally_ids == [bar.id], "clicking it starts placing the flag")
	# the mouse over the map: the cursor is the flag
	var vp := stage
	var screen_of := func(tile: Vector2i) -> Vector2:
		return vp.get_canvas_transform() * g.iso(tile.x + 0.5, tile.y + 0.5)
	var at: Vector2 = screen_of.call(flag_tile)
	point(at)
	await wait_for(g, func(): return Cursors.current == "flag")
	check(Cursors.current == "flag", "the cursor turns into a little flag (%s)" % Cursors.current)
	save_shot(stage.get_texture().get_image(), "spawn_placing_raw")
	print("cursor at %d,%d" % [int(at.x), int(at.y)])
	await click(at)
	real(g)     # (multi-core: the real game is safe to touch again)
	await wait_for(g, func(): return bar.rally == flag_tile and Cursors.current != "flag")
	check(bar.rally == flag_tile, "clicking the map plants the flag there (%s, wanted %s)" % [bar.rally, flag_tile])
	check(g.rally_ids.is_empty() and Cursors.current != "flag", "...and the cursor is back to normal")

	# ---- new soldiers go to the flag, spread round it
	for i in 5:
		g.send({"t": "train", "b": bar.id, "u": "spearman"})
	Settings.set_v("game_speed", 40.0)     # (single player: the game runs up to 5 ticks a frame)
	var t0 := s.tick
	var mine := []
	while s.tick - t0 < 1500:
		await pause(g, 0.1)
		mine = []
		for id in s.order:
			var e: Dictionary = s.ents[id]
			if e.k == "u" and e.owner == me and e.type == "spearman":
				mine.append(e)
		if mine.size() == 5 and mine.all(func(u): return u.st == "idle"):
			break
	Settings.set_v("game_speed", 1.0)
	check(mine.size() == 5, "5 spearmen trained")
	var spots := {}
	var far := 0
	for u in mine:
		var tt: Vector2i = s.tile_of(u)
		spots[tt] = true
		far = maxi(far, maxi(absi(tt.x - flag_tile.x), absi(tt.y - flag_tile.y)))
	check(far <= 1, "every new spearman walked to the flag (furthest %d tiles from it)" % far)
	check(spots.size() == 5, "...and they stand round it, not on top of each other (%d spots)" % spots.size())
	await show_panel(g, [bar.id])
	save_shot(stage.get_texture().get_image(), "spawn_troops")

	# ---- right-click / Esc cancel; clicking the building removes the flag
	btn = find_button(g.hud, "SpawnPoint")
	btn.pressed.emit()
	await click(screen_of.call(Vector2i(bp.x + 2, bp.y + 9)), MOUSE_BUTTON_RIGHT)
	real(g)     # (multi-core: the real game is safe to touch again)
	check(g.rally_ids.is_empty() and bar.rally == flag_tile, "right-click cancels and keeps the flag where it was")
	btn = find_button(g.hud, "SpawnPoint")
	btn.pressed.emit()
	var k := InputEventKey.new()
	k.keycode = KEY_ESCAPE
	k.pressed = true
	g._unhandled_input(k)
	check(g.rally_ids.is_empty() and not g.hud.menu_open(), "Esc cancels too (and doesn't open the menu)")
	btn = find_button(g.hud, "SpawnPoint")
	btn.pressed.emit()
	var n := s.size_of(bar)
	g.cam.position = g.iso(bp.x + n / 2.0, bp.y + n / 2.0)
	await pause(g, 0.3)
	point(screen_of.call(Vector2i(bp.x + n / 2, bp.y + n / 2)))
	await frame(g)
	await click(screen_of.call(Vector2i(bp.x + n / 2, bp.y + n / 2)))
	real(g)     # (multi-core: the real game is safe to touch again)
	await wait_for(g, func(): return bar.rally.x < 0)
	check(bar.rally.x < 0, "clicking the building itself takes the flag away")
	g.send({"t": "train", "b": bar.id, "u": "spearman"})
	var before := s.order.size()
	t0 = s.tick
	Settings.set_v("game_speed", 40.0)
	while s.order.size() == before and s.tick - t0 < 600:
		await pause(g, 0.1)
	Settings.set_v("game_speed", 1.0)
	await pause(g, 0.1)
	var newest: Dictionary = s.ents[s.order.back()]
	check(newest.type == "spearman" and newest.st == "idle", "without a flag, new troops wait by the building again")

	# ---- several barracks at once, and the Village Center too
	var bp2 := free_spot(s, me, "barracks", Vector2i(bp.x, bp.y + 7))
	var bar2 := s.spawn_building(me, "barracks", bp2.x, bp2.y, true)
	await show_panel(g, [bar.id, bar2.id])
	btn = find_button(g.hud, "SpawnPoint")
	btn.pressed.emit()
	var t2 := Vector2i(bp.x + 6, bp.y + 6)
	g.cam.position = g.iso(t2.x, t2.y)
	await pause(g, 0.3)
	point(screen_of.call(t2))
	await frame(g)
	await click(screen_of.call(t2))
	real(g)     # (multi-core: the real game is safe to touch again)
	await wait_for(g, func(): return bar.rally == t2 and bar2.rally == t2)
	check(bar.rally == t2 and bar2.rally == t2, "with two barracks selected, both get the same flag")
	var tc: Dictionary = {}
	for id in s.buildings_of(me):
		if s.ents[id].type == "town_center":
			tc = s.ents[id]
	await show_panel(g, [tc.id])
	check(find_button(g.hud, "SpawnPoint") != null, "the Village Center has a Spawn point button too")
	var house_id := 0
	for id in s.buildings_of(me):
		if s.ents[id].type == "house":
			house_id = id
	check(await show_panel(g, [house_id]), "the house's panel shows")
	check(find_button(g.hud, "SpawnPoint") == null, "a house (trains nothing) has no Spawn point button")

	finish("spawn_qa")
