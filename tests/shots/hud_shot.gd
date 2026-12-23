extends "res://tests/kit.gd"
## The top of the match screen in a rich moment of a match: every material, a champion, control groups,
## a hungry winter with a disaster, messages, the big message; then quiet, and at a small and a 4:3 window and other
## UI scales. Run it with the window as big as wanted. OUT=<folder>.


func _snap(name: String) -> void:
	await get_tree().create_timer(1.2).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	print(name, " ", img.get_size(), " scale ", get_tree().root.content_scale_factor)
	save_shot(img, "hud_%s" % name)
	# nothing of the bar, the clock or the strip may lie outside the screen or on one another
	var all := get_viewport().get_visible_rect()
	var bar: Rect2 = g.hud.top_bar.get_global_rect()
	var clock: Rect2 = g.hud.clock_label.get_global_rect()
	check(bar.position.x >= 0 and bar.end.x < clock.position.x, "%s: the bar and the clock fit side by side (%s, %s)" % [name, bar, clock])
	check(absf(g.hud.food_panel.get_global_rect().get_center().x - all.get_center().x) <= 1.0, "%s: the dial is in the middle" % name)
	check(all.encloses(g.hud.strip.get_global_rect()) and g.hud.strip.get_global_rect().end.x < bar.position.x + 200, "%s: the strip fits (%s)" % [name, g.hud.strip.get_global_rect()])
	for c in g.hud.strip.get_children():
		check(all.encloses(c.get_global_rect()), "%s: every slot of the strip is on the screen" % name)


func _ready() -> void:
	await start({"seed": 7}, 1)
	Settings.set_v("ui_auto", true)
	Settings.set_v("resolution", maxi(0, Settings.RESOLUTIONS.find(DisplayServer.screen_get_size())))
	g.ais.clear()
	var st: Vector2i = s.start_tiles[me]
	var tc := {}
	for r in range(3, 12):
		for dx in range(-r, r + 1):
			if tc.is_empty() and s.area_free(st.x + dx - 1, st.y - r - 1, 5) and s.can_place(me, "town_center", st.x + dx, st.y - r):
				tc = s.spawn_building(me, "town_center", st.x + dx, st.y - r, true)
	var army := []
	var plan := {"champion": 1, "spearman": 9, "archer": 7, "villager": 8}
	var k := 0
	for ut in plan:
		for i in plan[ut]:
			var t := s.nearest_free(Vector2i(st.x + 3 + k % 6, st.y + 3 + k / 6), 6)
			var u := s.spawn_unit(me, ut, t.x, t.y)
			army.append(u.id)
			if ut == "champion":
				u.hp = int(u.hp * 0.55)
			k += 1
	var p: Dictionary = s.players[me]
	p.res = {"food": 640, "wood": 1284, "clay": 415, "metal": 96, "leather": 32, "bricks": 0, "research": 7}
	var workers: Array = army.slice(17, 22)
	for i in workers.size():
		var best := s.nearest_resource(Vector2i(st.x * Sim.M, st.y * Sim.M), ["palm", "cedar", "clay", "bush", "bush"][i], 40)
		if not best.is_empty():
			g.send({"t": "gather", "ids": [workers[i]], "tgt": best.id})
	g.hud.strip.groups = {1: army.slice(1, 10), 2: army.slice(10, 17), 5: army.slice(17)}
	g.cam.position = g.iso(st.x + 4, st.y + 2)
	Input.warp_mouse(Vector2(get_viewport().get_visible_rect().size) * 0.6)
	await get_tree().create_timer(17.0).timeout
	g.messages.append(["Barracks finished.", Time.get_ticks_msec()])
	g.messages.append(["Matt founded Uruk.", Time.get_ticks_msec()])
	await _snap("rich")
	for what in ["wood", "food", "research"]:
		Input.warp_mouse(g.hud.res_panels[what].get_global_rect().get_center() * get_tree().root.content_scale_factor)
		await _snap("tip_" + what)
		print("  the mouse is on ", get_viewport().gui_get_hovered_control(), " at ", get_viewport().get_mouse_position())
		check(g.hud.bar_tip != null and g.hud.bar_tip.visible, "%s: its description shows under the bar" % what)
	Input.warp_mouse(Vector2(700, 500))
	# the hungry winter
	while s.season() != "winter":
		s.season_shift += 1
	s.recompute(me)
	p.res.food = 0
	p.res.wood = 0
	p.starving = true
	p.no_firewood = true
	p.despair_until = s.tick + 600
	p.pop_cap = p.pop
	s.force_disaster("winter")
	await get_tree().create_timer(4.0).timeout
	await _snap("disaster")
	g.hud.disaster_box.visible = false
	g.paused = true
	g.messages.append(["Your people are starving! Units work, walk and fight slower, lose health and die until there's food.", Time.get_ticks_msec()])
	await _snap("famine")
	g.paused = false
	for size in [Vector2i(1024, 768), Vector2i(1280, 800)]:
		get_window().size = size
		await _snap("%dx%d" % [size.x, size.y])
	get_window().size = Vector2i(1280, 720)
	Settings.values["ui_auto"] = false
	for scale in [0.5, 2.5]:
		Settings.values["ui_scale"] = scale
		Settings.apply_ui_scale()
		await _snap("720_scale%d" % int(scale * 100))
	Settings.values["ui_auto"] = true
	finish("hud_shot")
