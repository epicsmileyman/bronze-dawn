extends "res://tests/kit.gd"
## UI QA (needs a display):  xvfb-run godot --path . res://tests/suite/ui_qa.tscn


func key(k: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.pressed = true
	stage.push_input(e, true)
	await get_tree().process_frame
	var r := InputEventKey.new()
	r.keycode = k
	r.pressed = false
	stage.push_input(r, true)
	await get_tree().process_frame


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	# ---- settings save and load
	Settings.player_name = "QA Tester"
	Settings.scroll_speed = 1.7
	Settings.always_show_health = true
	Settings.save_settings()
	Settings.player_name = ""
	Settings.scroll_speed = 1.0
	Settings.always_show_health = false
	Settings.load_settings()
	check(Settings.player_name == "QA Tester" and is_equal_approx(Settings.scroll_speed, 1.7) and Settings.always_show_health, "settings save and load")
	Settings.always_show_health = false

	var main: Node = load("res://scenes/main.tscn").instantiate()
	make_stage(get_tree()).add_child.call_deferred(main)     # (the test's own pointer: the real mouse may be moving about)
	await frames(3)
	check(main.menu != null and main.home_box.visible, "home screen shows")
	check(main.name_edit.text == "QA Tester", "saved name fills the name box")
	main.show_settings(true)
	await frames(2)
	check(main.settings_panel.visible and not main.main_panel.visible, "settings screen opens")
	main.show_settings(false)
	await frames(2)
	check(main.main_panel.visible, "settings screen closes")

	# ---- lobby
	Net.single_player("QA Tester")
	await frames(2)
	check(main.lobby_box.visible and not main.home_box.visible, "lobby replaces the home screen")
	Net.add_ai()
	Net.add_ai()
	Net.set_ai_difficulty(-2, "hard")
	await frames(2)
	check(Net.players.size() == 3 and Net.players[-2].difficulty == "hard", "add computers and set difficulty")
	Net.remove_ai(-1)
	await frames(2)
	check(Net.players.size() == 2 and Net.players.has(-2), "remove a specific computer")
	Net.set_setting("map", "desert")
	Net.set_setting("size", "medium")
	var seed0: int = Net.settings.seed
	Net.reroll_map()
	await frames(3)
	check(Net.settings.seed != seed0, "New Map rerolls the seed")
	check(main.preview.texture != null, "map preview is drawn")
	check(main.setting_pickers.map.get_item_text(main.setting_pickers.map.selected) == "Desert Oasis", "map picker shows the setting")

	# ---- game
	Net.start_game()
	await frames(5)
	var g = main.game
	check(g != null and g.sim != null, "game starts")
	check(g.sim.map_type == "desert" and g.sim.N == Sim.MAP_SIZES.medium, "game uses the lobby map settings")
	check(g.ais.size() == 1 and g.ais[0].difficulty == "hard", "computer difficulty carried into the game")
	await wait_for(g, func(): return g.sim.tick > 0)
	check(g.sim.tick > 0, "simulation advances")
	# H selects the leader before a village exists
	await key(KEY_H)
	check(g.selected.size() == 1 and g.sim.ents[g.selected[0]].type == "leader", "H selects your leader")
	await show_panel(g, g.selected)
	check(g.hud.buttons.get_child_count() == 1, "leader shows exactly one build button (Village Center)")
	# place the village through the real placement path
	g.start_placing("town_center")
	var st: Vector2i = g.sim.start_tiles[g.my_slot]
	var spot := Vector2i(-1, -1)
	for r in range(1, 12):
		for dx in range(-r, r + 1):
			if spot.x < 0 and g.sim.area_free(st.x + dx - 2, st.y - r - 2, 5):
				spot = Vector2i(st.x + dx, st.y - r)
	g.cam.position = g.iso(spot.x + 0.5, spot.y + 0.5)
	await frames(2)
	point(stage.get_visible_rect().size / 2)
	await frames(2)
	var pt: Vector2i = g._placement_tile()
	g._place_building(false)
	await wait_for(g, func(): return g.sim.ents.values().any(func(e): return e.get("type", "") == "town_center" and e.owner == g.my_slot))
	var vc := {}
	for id in g.sim.order:
		if g.sim.ents[id].type == "town_center" and g.sim.ents[id].owner == g.my_slot:
			vc = g.sim.ents[id]
	check(not vc.is_empty(), "village center placed with the mouse (at %s)" % [pt])
	check(g.placing == "", "placement mode ends after placing")
	# select all my villagers with a drag box
	g.cam.zoom = Vector2(0.6, 0.6)
	g.cam.position = g.iso(st.x, st.y)
	await frames(3)
	g.drag_start = g.cam.position - Vector2(900, 600)
	point(stage.get_visible_rect().size - Vector2(5, 5))
	await frames(2)
	g._finish_select(false)
	var vsel: Array = g.selected.filter(func(id): return g.sim.ents[id].type == "villager")
	check(vsel.size() >= 5, "drag box selects your villagers (%d)" % vsel.size())
	await show_panel(g, g.selected)
	check(g.hud.buttons.get_child_count() >= 8, "villagers show the building buttons (%d)" % g.hud.buttons.get_child_count())
	# right-click on the construction site makes them help build
	g.send({"t": "work", "ids": vsel, "tgt": vc.id})
	await wait_for(g, func(): return vsel.any(func(id): return g.sim.ents.has(id) and g.sim.ents[id].st == "build"))
	var builders: Array = vsel.filter(func(id): return g.sim.ents.has(id) and g.sim.ents[id].st == "build")
	check(builders.size() > 0, "villagers help build")
	# upgrades window (the mouse off the map's tablets: with a tooltip open, Godot lets the first Esc close just that)
	point(stage.get_visible_rect().size / 2)
	await frames(2)
	await key(KEY_T)
	check(g.hud.tree.visible, "T opens the upgrades window")
	g.hud.tree._select("tech:bronze_age")
	await frames(3)
	check(g.hud.tree.details.get_child_count() > 4, "upgrade details are shown")
	await key(KEY_ESCAPE)
	check(not g.hud.tree.visible, "Esc closes the upgrades window")
	# minimap click moves the camera
	var mm = g.hud.minimap
	var before: Vector2 = g.cam.position
	mm._jump(mm.size * Vector2(0.2, 0.7))
	check(g.cam.position.distance_to(before) > 50, "minimap click moves the camera")
	# the map's corner: its stone catches the mouse, beside it is the game; its tablets; a click on the map opens the full one
	var corner: Control = g.hud.map_corner
	var foot := corner.global_position + Vector2(corner.size.x / 2.0 - 40, corner.size.y - 8)
	point(foot)
	await frames(2)
	check(stage.gui_get_hovered_control() == corner, "the map's stone catches the mouse")
	point(corner.global_position + Vector2(20, 12))
	await frames(2)
	var over: Control = stage.gui_get_hovered_control()
	check(over != corner and (over == null or not corner.is_ancestor_of(over)), "above the map's upper edge the mouse is not on the corner")
	var sel0: Array = g.selected.duplicate()
	await click(foot)
	check(g.selected == sel0 and not g.dragging, "a click on the stone does nothing in the game")
	var z0: float = g.zoom_level
	await click(corner.zoom_in.get_global_rect().get_center())
	check(g.zoom_level > z0, "the + tablet zooms in")
	await click(corner.zoom_out.get_global_rect().get_center())
	check(is_equal_approx(g.zoom_level, z0), "the - tablet zooms out")
	await click(mm.get_global_rect().get_center())
	check(g.hud.big_map.visible, "a click on the small map opens the full map")
	await frames(2)
	await click(g.hud.big_minimap.get_global_rect().position + Vector2(4, 4))
	check(g.hud.big_map.visible, "a click beside the full map's diamond does nothing")
	await click(g.hud.big_minimap.get_global_rect().get_center())
	check(not g.hud.big_map.visible, "a click on the full map goes there and closes it")
	# Settings > Graphics > Minimap size
	var small: Rect2 = corner.get_global_rect()
	Settings.set_v("minimap_scale", 1.5)
	await wait_for(g, func(): return corner.scale.x > 1.4)
	var wide: Rect2 = corner.get_global_transform() * Rect2(Vector2.ZERO, corner.size)
	check(is_equal_approx(wide.size.x, small.size.x * 1.5) and wide.end.is_equal_approx(small.end), "the map grows out of its corner (%s -> %s)" % [small, wide])
	await wait_for(g, func(): return g.hud.command_panel.get_global_rect().end.x <= wide.position.x)
	check(not g.hud.command_panel.visible or g.hud.command_panel.get_global_rect().end.x <= wide.position.x, "... and the panels make room for it")
	await click(wide.position + mm.position * 1.5 + mm.size * 0.75)
	check(g.hud.big_map.visible, "a click on the bigger map opens the full map")
	g.hud.close_big_map()
	Settings.set_v("minimap_scale", 1.0)
	await wait_for(g, func(): return corner.scale.x == 1.0)
	var lazy: int = vsel.filter(func(id): return g.sim.ents.has(id))[0]
	g.send({"t": "stop", "ids": [lazy]})
	await wait_for(g, func(): return lazy in g.hud._idle_ids)
	g.selected = []
	await click(corner.all_idle.get_global_rect().get_center())
	check(lazy in g.selected, "the idle villagers' tablet selects them (%s)" % [g.selected])
	g.selected = []
	await click(corner.next_idle.get_global_rect().get_center())
	check(g.selected.size() == 1, "the next idle villager's tablet selects one")
	# in-game menu
	g.hud.menu_panel.visible = true
	await frames(2)
	check(g.hud.menu_panel.visible, "menu opens")
	g.hud.menu_panel.visible = false
	# messages and overlay
	g.messages.append(["QA message", Time.get_ticks_msec()])
	await wait_for(g, func(): return g.hud.msg_frame.visible)
	check(g.hud.msg_frame.visible, "message box appears for events")
	# leave to the main menu
	g.quit_requested.emit()
	await frames(5)
	check(main.game == null and main.menu != null and is_instance_valid(main.menu), "leaving returns to the main menu")
	check(Net.players.is_empty(), "leaving clears the lobby")
	Settings.player_name = ""
	Settings.save_settings()
	finish("ui_qa")
