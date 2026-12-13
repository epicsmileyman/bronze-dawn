extends Node
const Kit = preload("res://tests/kit.gd")     # real(g), pause(g, s), frame(g): both multi_core modes
## Spawn points: the button on a building that trains units, the flag cursor, placing the flag,
## new units walking to it (spread round it), removing it. Screenshots to /home/claude/art/spawn_*.png.

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what, "  [%.1fs]" % (Time.get_ticks_msec() / 1000.0))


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


func _mouse(p: Vector2) -> void:
	Input.warp_mouse(p)
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)


func _click(p: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	for pressed in [true, false]:
		var c := InputEventMouseButton.new()
		c.button_index = button
		c.pressed = pressed
		c.position = p
		c.global_position = p
		Input.parse_input_event(c)
		await get_tree().process_frame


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
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = Kit.real(g)
	g.ais.clear()
	var me: int = g.my_slot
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
	var flag_tile := Vector2i(bp.x + 7, bp.y + 4)
	g.cam.position = g.iso((bp.x + flag_tile.x) / 2.0 + 1, (bp.y + flag_tile.y) / 2.0 + 1)
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [bar.id]
	await Kit.pause(g, 0.6)

	# ---- the button
	var btn := find_button(g.hud, "SpawnPoint")
	ok(btn != null and not btn.disabled, "a selected barracks has a Spawn point button")
	ok(btn != null and "Spawn point" in str(btn.get_meta("tip", btn.tooltip_text)), "its tooltip says what it does")
	btn.pressed.emit()
	await Kit.frame(g)
	ok(g.rally_ids == [bar.id], "clicking it starts placing the flag")
	# the mouse over the map: the cursor is the flag
	var vp := get_viewport()
	var screen_of := func(tile: Vector2i) -> Vector2:
		return vp.get_canvas_transform() * g.iso(tile.x + 0.5, tile.y + 0.5)
	var at: Vector2 = screen_of.call(flag_tile)
	_mouse(at)
	await Kit.pause(g, 0.3)
	ok(Cursors.current == "flag", "the cursor turns into a little flag (%s)" % Cursors.current)
	vp.get_texture().get_image().save_png("/home/claude/art/spawn_placing_raw.png")
	print("cursor at %d,%d" % [int(at.x), int(at.y)])
	await _click(at)
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	await Kit.pause(g, 0.3)
	ok(bar.rally == flag_tile, "clicking the map plants the flag there (%s, wanted %s)" % [bar.rally, flag_tile])
	ok(g.rally_ids.is_empty() and Cursors.current != "flag", "...and the cursor is back to normal")

	# ---- new soldiers go to the flag, spread round it
	for i in 5:
		g.send({"t": "train", "b": bar.id, "u": "spearman"})
	Settings.set_v("game_speed", 40.0)     # (single player: the game runs up to 5 ticks a frame)
	var t0 := s.tick
	var mine := []
	while s.tick - t0 < 1500:
		await Kit.pause(g, 0.1)
		mine = []
		for id in s.order:
			var e: Dictionary = s.ents[id]
			if e.k == "u" and e.owner == me and e.type == "spearman":
				mine.append(e)
		if mine.size() == 5 and mine.all(func(u): return u.st == "idle"):
			break
	Settings.set_v("game_speed", 1.0)
	ok(mine.size() == 5, "5 spearmen trained")
	var spots := {}
	var far := 0
	for u in mine:
		var tt: Vector2i = s.tile_of(u)
		spots[tt] = true
		far = maxi(far, maxi(absi(tt.x - flag_tile.x), absi(tt.y - flag_tile.y)))
	ok(far <= 1, "every new spearman walked to the flag (furthest %d tiles from it)" % far)
	ok(spots.size() == 5, "...and they stand round it, not on top of each other (%d spots)" % spots.size())
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [bar.id]
	await Kit.pause(g, 0.6)
	vp.get_texture().get_image().save_png("/home/claude/art/spawn_troops.png")

	# ---- right-click / Esc cancel; clicking the building removes the flag
	btn = find_button(g.hud, "SpawnPoint")
	btn.pressed.emit()
	await _click(screen_of.call(Vector2i(bp.x + 2, bp.y + 9)), MOUSE_BUTTON_RIGHT)
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	ok(g.rally_ids.is_empty() and bar.rally == flag_tile, "right-click cancels and keeps the flag where it was")
	btn = find_button(g.hud, "SpawnPoint")
	btn.pressed.emit()
	var k := InputEventKey.new()
	k.keycode = KEY_ESCAPE
	k.pressed = true
	g._unhandled_input(k)
	ok(g.rally_ids.is_empty() and not g.hud.menu_open(), "Esc cancels too (and doesn't open the menu)")
	btn = find_button(g.hud, "SpawnPoint")
	btn.pressed.emit()
	var n := s.size_of(bar)
	g.cam.position = g.iso(bp.x + n / 2.0, bp.y + n / 2.0)
	await Kit.pause(g, 0.3)
	_mouse(screen_of.call(Vector2i(bp.x + n / 2, bp.y + n / 2)))
	await Kit.frame(g)
	await _click(screen_of.call(Vector2i(bp.x + n / 2, bp.y + n / 2)))
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	await Kit.pause(g, 0.3)
	ok(bar.rally.x < 0, "clicking the building itself takes the flag away")
	g.send({"t": "train", "b": bar.id, "u": "spearman"})
	var before := s.order.size()
	t0 = s.tick
	Settings.set_v("game_speed", 40.0)
	while s.order.size() == before and s.tick - t0 < 600:
		await Kit.pause(g, 0.1)
	Settings.set_v("game_speed", 1.0)
	await Kit.pause(g, 0.1)
	var newest: Dictionary = s.ents[s.order.back()]
	ok(newest.type == "spearman" and newest.st == "idle", "without a flag, new troops wait by the building again")

	# ---- several barracks at once, and the Village Center too
	var bp2 := free_spot(s, me, "barracks", Vector2i(bp.x, bp.y + 7))
	var bar2 := s.spawn_building(me, "barracks", bp2.x, bp2.y, true)
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [bar.id, bar2.id]
	await Kit.pause(g, 0.4)
	btn = find_button(g.hud, "SpawnPoint")
	btn.pressed.emit()
	var t2 := Vector2i(bp.x + 6, bp.y + 6)
	g.cam.position = g.iso(t2.x, t2.y)
	await Kit.pause(g, 0.3)
	_mouse(screen_of.call(t2))
	await Kit.frame(g)
	await _click(screen_of.call(t2))
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	await Kit.pause(g, 0.3)
	ok(bar.rally == t2 and bar2.rally == t2, "with two barracks selected, both get the same flag")
	var tc: Dictionary = {}
	for id in s.buildings_of(me):
		if s.ents[id].type == "town_center":
			tc = s.ents[id]
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [tc.id]
	await Kit.pause(g, 0.4)
	ok(find_button(g.hud, "SpawnPoint") != null, "the Village Center has a Spawn point button too")
	var house_id := 0
	for id in s.buildings_of(me):
		if s.ents[id].type == "house":
			house_id = id
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [house_id]
	await Kit.pause(g, 0.4)
	ok(find_button(g.hud, "SpawnPoint") == null, "a house (trains nothing) has no Spawn point button")

	print("spawn_qa: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails else 0)
