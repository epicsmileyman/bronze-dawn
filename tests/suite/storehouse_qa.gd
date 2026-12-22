extends "res://tests/kit.gd"
## UI-2: no research at the storehouse; its two upgrades (Bronze Axes, Shaft Mining) are at the Smithy.

func _ready() -> void:
	own_pointer = true          # (the real mouse over the panel would hold up its buttons)
	await start()
	s.players[me].techs["bronze_age"] = true
	give({"research": 50, "wood": 500, "clay": 500, "metal": 500, "bricks": 500, "food": 500})
	var sh := building("storehouse", true)
	var sm := building("smithy", true)
	check(s.bdef(sh).get("researches", []).is_empty(), "the storehouse researches nothing")
	check("bronze_axes" in s.bdef(sm).researches and "shaft_mining" in s.bdef(sm).researches, "Bronze Axes and Shaft Mining are at the Smithy")
	check(s.tech_buildings("bronze_axes").has("smithy") and not s.tech_buildings("bronze_axes").has("storehouse"), "the game knows where to research them")
	# the panels
	for b in [sh, sm]:
		sync_view()     # (multi-core: the selection is of what is on screen)
		g.selected = [b.id]
		g.hud._sig = ""
		await pause(g, 0.4)       # (real time, not frames: at 300 frames a second 4 of them are over before the panel is made)
		for i in 4:
			await frame(g)
		var tips := []
		for c in g.hud.buttons.get_children():
			if c is Button and not c.is_queued_for_deletion():
				tips.append(str(c.get_meta("tip", "")))
		var axes := tips.any(func(t): return "Bronze Axes" in t)
		if b == sh:
			check(not axes and not tips.any(func(t): return t.begins_with("Research")), "the storehouse panel has no research")
		else:
			check(axes, "the Smithy panel offers Bronze Axes")
	# and it can be researched there
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			s.apply_cmd(p, {"t": "research", "b": sm.id, "tech": "bronze_axes"})
	check(s.players[me].techs.has("bronze_axes"), "Bronze Axes researched at the Smithy")
	finish("storehouse_qa")
