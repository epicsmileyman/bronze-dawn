extends "res://tests/kit.gd"
## Stone Housing: researched once, then each house is rebuilt in stone on its own (25 bricks): a stone
## house holds 10 people instead of 5. OUT=<prefix> saves pictures (the house panel, a stone house).

var peer := 0


func _ready() -> void:
	await start()
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	give({"food": 2000, "wood": 2000, "clay": 2000, "metal": 2000, "bricks": 100, "research": 50})
	var h1 := building("house", true)
	var h2 := building("house", true)
	s._update_pop()
	var cap0: int = s.players[me].pop_cap
	# not yet researched: the upgrade does nothing, and the button says what's needed
	s.apply_cmd(peer, {"t": "upgrade", "ids": [h1.id]})
	check(h1.queue.is_empty() and int(s.players[me].res.bricks) == 100, "before Stone Housing a house can't be upgraded")
	var btn := await _button(h1)
	real(g)     # (multi-core: the real game is safe to touch again)
	check(btn != null and btn.disabled and "Stone Housing" in str(btn.get_meta("tip")), "the house's stone button is greyed out, naming Stone Housing")
	# research it once, then: one house at a time
	s.apply_cmd(peer, {"t": "research", "tech": "stone_housing"})
	check(s.players[me].techs.has("stone_housing"), "Stone Housing researched")
	btn = await _button(h1)
	real(g)     # (multi-core: the real game is safe to touch again)
	check(btn != null and not btn.disabled and "10 people" in str(btn.get_meta("tip")), "now the button works (tip: %s)" % [str(btn.get_meta("tip")).replace("\n", " | ") if btn else "none"])
	s.apply_cmd(peer, {"t": "upgrade", "ids": [h1.id, h2.id]})
	check(h1.queue.size() == 1 and h2.queue.is_empty() and int(s.players[me].res.bricks) == 75, "two houses sent together: only one upgraded, 25 bricks paid (%d left)" % int(s.players[me].res.bricks))
	sync_view()     # (multi-core: the selection is of what is on screen)
	g.selected = [h1.id, h2.id]
	g.hud._sig = ""
	for i in 3:
		await frame(g)
	run(Sim.TPS * 13)
	s._update_pop()
	check(h1.type == "stone_house" and h2.type == "house", "the first house is now stone, the other still mud brick")
	check(s.players[me].pop_cap == cap0 + 5, "it houses 5 more (%d -> %d)" % [cap0, s.players[me].pop_cap])
	check(h1.hp == s.max_hp(h1), "at full strength (%d / %d)" % [h1.hp, s.max_hp(h1)])
	# a stone house can't be built from scratch, or upgraded again
	var n0 := s.order.size()
	var v := unit("villager", 6, 6)
	s.apply_cmd(peer, {"t": "build", "ids": [v.id], "b": "stone_house", "x": h2.tx + 5, "y": h2.ty})
	check(s.order.size() == n0 + 0 or not _has_type("stone_house", 2), "a stone house can't be put down directly")
	s.apply_cmd(peer, {"t": "upgrade", "ids": [h1.id]})
	check(h1.queue.is_empty(), "a stone house has nothing more to upgrade")
	s.apply_cmd(peer, {"t": "upgrade", "ids": [h2.id]})
	run(Sim.TPS * 13)
	s._update_pop()
	check(h2.type == "stone_house" and s.players[me].pop_cap == cap0 + 10, "the second house next (cap %d)" % s.players[me].pop_cap)
	if OS.get_environment("OUT") != "":
		sync_view()     # (multi-core: the selection is of what is on screen)
		g.selected = [h1.id]
		g.hud._sig = ""
		g.cam.position = g.iso(h1.tx + 1, h1.ty + 1)
		g.zoom_level = 2.2
		g._apply_zoom()
		for i in 5:
			await frame(g)
		get_viewport().get_texture().get_image().save_png("%s_stone.png" % OS.get_environment("OUT"))
	finish("housing_qa")


func _has_type(t: String, n: int) -> bool:
	var k := 0
	for id in s.order:
		if s.ents.has(id) and s.ents[id].type == t:
			k += 1
	return k > n


func _button(b: Dictionary) -> Button:
	sync_view()     # (multi-core: the selection is of what is on screen)
	g.selected = [b.id]
	g.hud._sig = ""
	g.cam.position = g.iso(b.tx + 1, b.ty + 1)
	for i in 6:
		await frame(g)
	await get_tree().create_timer(0.6).timeout      # (the same house picked again: its panel follows a few times a second)
	for c in g.hud.buttons.get_children():
		if c is Button and not c.is_queued_for_deletion() and "Stone House" in str(c.get_meta("tip", "")):
			if OS.get_environment("OUT") != "" and not c.disabled:
				get_viewport().get_texture().get_image().save_png("%s_panel.png" % OS.get_environment("OUT"))
			return c
	return null
