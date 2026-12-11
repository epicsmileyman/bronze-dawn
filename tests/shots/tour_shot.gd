extends Node
## Screenshot tour of the whole game for Matt: menus, settings (every tab), towers and every button on
## them (with its description), the Upgrades window and the detail card of every upgrade and civilization.
## Pictures go to /home/claude/art/tour/.   xvfb-run godot --path . res://tests/shots/tour_shot.tscn

const OUT := "/home/claude/art/tour/"
var n := 0


func snap(name: String, frames := 10) -> void:
	for i in frames:
		await get_tree().process_frame
	n += 1
	print("snap> ", name)
	var simg := get_viewport().get_texture().get_image()
	print("snap got ", name)
	simg.save_png(OUT + "%02d_%s.png" % [n, name])
	print("snap< ", name)


## Save only part of the screen (the upgrade detail cards).
func snap_rect(name: String, r: Rect2) -> void:
	for i in 6:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.get_region(Rect2i(r)).save_png(OUT + "cards/" + name + ".png")


func hover(p: Vector2) -> void:
	print("hover ", p)
	Input.warp_mouse(p)
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)


func away() -> void:
	hover(Vector2(640, 260))
	await get_tree().create_timer(0.3).timeout


func free_spot(s: Sim, slot: int, type: String, near: Vector2i, gap := 2) -> Vector2i:
	var sz := int(s.D.buildings[type].get("size", 1))
	for r in range(2, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var x := near.x + dx
				var y := near.y + dy
				if s.can_place(slot, type, x, y) and s.area_free(x - gap, y - gap, sz + gap * 2):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


func settings_tabs(panel: Node, prefix: String) -> void:
	for t in SettingsPanel.TABS:
		panel.show_tab(t)
		await snap("%s_%s" % [prefix, t.to_lower()])


## Every button on the selection panel: hover it 2 s and photograph its description.
func panel_buttons(g, prefix: String) -> void:
	var bs: Array = g.hud.buttons.get_children().filter(func(b): return b is Button and not b.is_queued_for_deletion() and b.visible)
	var i := 0
	for b in bs:
		i += 1
		if not is_instance_valid(b) or b.is_queued_for_deletion():
			continue      # (the panel was rebuilt under us)
		hover(b.get_global_rect().get_center())
		await get_tree().create_timer(2.4).timeout
		await snap("%s_option%d" % [prefix, i], 2)
	await away()


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT + "cards")
	for f in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + f)
	for f in DirAccess.get_files_at(OUT + "cards"):
		DirAccess.remove_absolute(OUT + "cards/" + f)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.player_name = "Matt"
	get_window().size = Vector2i(1280, 720)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(3.0).timeout

	# ---------------------------------------------------------------- main menu
	main.ip_edit.text = ""
	await snap("main_menu")
	main.show_settings(true)
	var sp: Node = main.find_children("*", "SettingsPanel", true, false)[0] if main.find_children("*", "SettingsPanel", true, false).size() > 0 else null
	if sp:
		await settings_tabs(sp, "main_settings")
	main.show_settings(false)
	Net.host("Matt")
	Net.add_ai()
	Net.add_ai()
	await get_tree().create_timer(5.0).timeout
	await snap("lobby")
	Net.leave()
	await get_tree().create_timer(1.0).timeout

	# ---------------------------------------------------------------- a game in progress
	Net.single_player("Matt")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = g.sim
	g.ais.clear()
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))      # let the computer build us a town
	Engine.time_scale = 8.0
	while s.tick < 4200:
		await get_tree().create_timer(0.5).timeout
	Engine.time_scale = 1.0
	g.ais.clear()
	var me: int = g.my_slot
	var p: Dictionary = s.players[me]
	p.res.research = 14
	for r in ["food", "wood", "clay", "metal", "bricks", "leather"]:
		p.res[r] = maxi(int(p.res.get(r, 0)), 600)
	var tc := {}
	for id in s.buildings_of(me):
		if s.ents[id].type == "town_center":
			tc = s.ents[id]
	g.selected = []
	g.cam.position = g.iso(tc.tx + 1, tc.ty + 1)
	g.zoom_level = 1.4
	g._apply_zoom()
	await get_tree().create_timer(1.0).timeout
	await snap("game")

	# in-game menu, settings, scoreboard, full map
	g.hud.toggle_menu()
	await snap("ingame_menu")
	g.hud.menu_panel.visible = false
	g.hud.settings_panel.visible = true
	await settings_tabs(g.hud.settings_panel, "ingame_settings")
	g.hud.settings_panel.visible = false
	g.hud.show_scoreboard()
	await snap("scoreboard")
	g.hud.score_panel.visible = false
	g.hud.open_big_map()
	await snap("full_map")
	g.hud.close_big_map()

	# ---------------------------------------------------------------- towers
	var home: Vector2i = Vector2i(tc.tx, tc.ty)
	var ws := free_spot(s, me, "wood_tower", home + Vector2i(8, 6), 3)
	var wt := s.spawn_building(me, "wood_tower", ws.x, ws.y, true)
	var bs := free_spot(s, me, "watchtower", Vector2i(ws.x + 4, ws.y), 3)
	var bt := s.spawn_building(me, "watchtower", bs.x, bs.y, true)
	var archers := []
	for i in 8:
		var q := s.nearest_free(Vector2i(ws.x + 2 + i % 4, ws.y + 3 + i / 4))
		archers.append(s.spawn_unit(me, "archer", q.x, q.y).id)
	g.zoom_level = 2.2
	g._apply_zoom()
	g.cam.position = g.iso((ws.x + bs.x) / 2.0 - 1.0, ws.y - 1.5)
	# empty
	g.selected = [wt.id]
	await get_tree().create_timer(0.8).timeout
	await snap("wooden_watchtower_empty")
	await panel_buttons(g, "wooden_watchtower_empty")
	g.selected = [bt.id]
	await get_tree().create_timer(0.8).timeout
	await snap("brick_watchtower_empty")
	await panel_buttons(g, "brick_watchtower_empty")
	# with archers inside
	s.apply_cmd(Net.my_id(), {"t": "garrison", "ids": archers.slice(0, 4), "tgt": wt.id})
	s.apply_cmd(Net.my_id(), {"t": "garrison", "ids": archers.slice(4, 8), "tgt": bt.id})
	Engine.time_scale = 4.0
	await get_tree().create_timer(2.0).timeout
	Engine.time_scale = 1.0
	g.selected = [wt.id]
	await get_tree().create_timer(0.8).timeout
	await snap("wooden_watchtower_4_archers")
	await panel_buttons(g, "wooden_watchtower_4_archers")
	g.selected = [bt.id]
	await get_tree().create_timer(0.8).timeout
	await snap("brick_watchtower_4_archers")
	await panel_buttons(g, "brick_watchtower_4_archers")
	# the build menu's defence page (walls, gates, towers), with a villager selected
	var vil := 0
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == me and e.type == "villager":
			vil = id
			break
	g.selected = [vil]
	await get_tree().create_timer(0.5).timeout
	g.hud._set_page("defense")
	await get_tree().create_timer(0.5).timeout
	await snap("build_menu_defence")
	await panel_buttons(g, "build_menu_defence")
	g.hud._set_page("")
	g.selected = []

	# ---------------------------------------------------------------- the Upgrades window
	p.techs["bronze_age"] = true
	p.techs["tools"] = true
	s.recompute(me)
	var tree = g.hud.tree
	tree.open()
	await get_tree().create_timer(0.5).timeout
	var scroll: ScrollContainer = tree.find_children("*", "ScrollContainer", true, false)[0]
	var page := 0
	var max_scroll: int = int(scroll.get_v_scroll_bar().max_value)
	while true:
		scroll.scroll_vertical = page * 430
		await snap("upgrades_window_%d" % (page + 1))
		page += 1
		if page * 430 >= max_scroll - 300 or page > 6:
			break
	scroll.scroll_vertical = 0
	# every upgrade's and civilization's card
	var keys := []
	for t in Mods.data.techs:
		keys.append("tech:" + t)
	for c in Mods.data.civs:
		if Mods.data.civs[c].get("selectable", true):
			keys.append("civ:" + c)
	for k in keys:
		tree._select(k)
		await get_tree().process_frame
		var r: Rect2 = tree.details.get_global_rect()
		await snap_rect(k.replace(":", "_"), r)
	tree.visible = false
	print("tour done: %d screenshots, %d cards" % [n, keys.size()])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
