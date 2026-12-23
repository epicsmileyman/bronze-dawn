extends "res://tests/kit.gd"
## The two panels at the bottom with every kind of thing selected, and their descriptions. OUT=<folder>; run it at
## 1280x720, 1920x1080, 2560x1440 and 1280x960; UI=1.05: at that UI scale (xvfb -screen 0 <size>x24, godot --resolution <size>).
## Checks too that the panels stay on the screen, clear of the map's corner, and that each title fits.

const MOST_HIGH := 300.0         # (at 100%; of 720)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	await start({"slavery": true}, 1)
	# (the settings made the window 1280x720 in the middle of the screen: all of it again, at the scale that goes with it)
	get_window().position = Vector2i.ZERO
	get_window().size = DisplayServer.screen_get_size()
	await pause(g, 0.5)
	if OS.has_environment("UI"):
		Settings.values["ui_auto"] = false
		Settings.values["ui_scale"] = float(OS.get_environment("UI"))
	Settings.apply_ui_scale()
	print("window %s, scale %.2f" % [get_window().size, get_tree().root.content_scale_factor])
	g.ais.clear()
	g.vision.reveal_all = true
	var foe := 1 - me
	give({"wood": 900, "clay": 900, "food": 900, "metal": 60, "bricks": 30, "leather": 200, "research": 20})
	var st := start_tile()
	clear_land(st.x - 14, st.y - 14, st.x + 14, st.y + 14)
	g.cam.position = g.iso(st.x, st.y)
	await _look("start_hint", [])
	var tc := building("town_center")
	var vils := range(6).map(func(i): return unit("villager", 5 + i % 3, 6 + i / 3).id)
	var leader: int = s.active.filter(func(id): return s.ents[id].get("type", "") == "leader" and s.ents[id].owner == me)[0]
	await _look("leader", [leader])
	await _look("villager", [vils[0]], "Farm")
	s.ents[vils[1]].merge({"carry_t": "wood", "carry_n": 12, "hides": 2}, true)
	await _look("villager_load", [vils[1]])
	g.selected = vils
	var bush: Dictionary = {}
	for id in s.order:
		if s.ents[id].k == "r" and s.ents[id].type == "bush":
			bush = s.ents[id]
			break
	cmd({"t": "work", "ids": vils.slice(0, 2), "tgt": bush.id})
	await pause(g, 0.4)
	await _look("villagers", vils, "Market")
	await _look("villagers_defenses", vils, "Wooden Watch", "defense")
	var spears := range(4).map(func(i): return unit("spearman", 8 + i, 3).id)
	await _look("spearman", [spears[0]])
	cmd({"t": "stance", "ids": spears, "s": "guard"})
	await pause(g, 0.4)
	await _look("spearmen_guard", spears, "Guard")
	var army := spears.duplicate()
	for ut in ["archer", "slinger", "axeman", "scout", "champion", "slaver", "villager"]:
		army.append(unit(ut, 9, 5).id)
		army.append(unit(ut, 10, 5).id)
	await _look("army", army, "Archers")
	await _look("slave", [_slave().id])
	await _look("enemy", [s.spawn_unit(foe, "archer", st.x + 4, st.y - 6).id], "portrait")
	give({"food": 400})
	for i in 4:
		cmd({"t": "train", "b": tc.id, "u": "villager" if i != 2 else "scout"})
	await pause(g, 1.5)
	await _look("village_center", [tc.id], "Train Villager")
	for id in vils.slice(0, 3):
		_send_in(tc, s.ents[id])
	await _look("village_center_inside", [tc.id], "Auto-train")
	var own := {}
	for bt in ["house", "storehouse", "farm", "barracks", "archery_range", "smithy", "temple", "kiln", "market", "palace", "outpost", "wood_tower", "wood_gate", "stone_house"]:
		own[bt] = building(bt)
	var tips := {"barracks": "Research", "smithy": "Bronze Weapons", "house": "Upgrade", "market": "Open", "temple": "Champion", "farm": "Demolish"}
	for bt in own:
		if bt == "palace":
			for i in 2:
				_send_in(own.palace, unit("villager", 6, 6))
		await _look(bt, [own[bt].id], tips.get(bt, ""))
	cmd({"t": "auto_train", "b": own.barracks.id, "u": "spearman"})
	await pause(g, 0.6)
	await _look("barracks_auto", [own.barracks.id], "Bronze Axeman")
	var site := building("barracks", false)
	site.prog = int(s.stat(site, "build_time", 20) * Sim.TPS * 1000 * 0.4)
	await _look("construction", [site.id])
	await _look("houses", [own.house.id, building("house").id, building("house").id])
	await _look("buildings", [own.barracks.id, own.house.id, own.smithy.id, own.kiln.id])
	var wall := range(9).map(func(i): return s.spawn_building(me, "palisade" if i < 5 else "brick_wall", st.x - 12 + i, st.y + 13, true).id)
	await _look("wall", wall, "Upgrade")
	await _look("enemy_building", [s.spawn_building(foe, "barracks", st.x - 12, st.y - 12, true).id])
	await _look("ruin", [s.spawn_building(-1, "ruin_granary", st.x + 11, st.y - 12, true).id])
	for type in ["cedar", "palm", "clay", "metal", "gazelle", "fish"]:
		for id in s.order:
			if s.ents[id].k == "r" and s.ents[id].type == type:
				await _look("resource_" + type, [id])
				break
	await _look("nothing", [])
	check(not g.hud.command_panel.visible, "nothing selected: the panels are gone")
	finish("panels_shot")


func _send_in(b: Dictionary, v: Dictionary) -> void:
	v.st = "garrison"
	v.tgt = b.id
	var c: Vector2i = s.center_milli(b)
	v.x = c.x
	v.y = c.y
	cmd({"t": "garrison", "ids": [v.id], "tgt": b.id})
	run(4)


func _slave() -> Dictionary:
	var v := unit("villager", 7, 8)
	v["slave"] = true
	return v


## Selects these, looks at the panels, puts the mouse on the tablet whose description begins so (or "portrait").
func _look(name: String, ids: Array, tip := "", page := "") -> void:
	get_viewport().warp_mouse(Vector2(20, 300))
	await pause(g, 0.1)
	await show_panel(g, ids)
	if page != "":
		g.hud._set_page(page)
		await wait_for(g, func(): return g.hud._sig != "")
	await pause(g, 0.4)
	var hud: Node = g.hud
	if tip != "":
		var on: Control = hud.info_portrait if tip == "portrait" else null
		for b in hud.buttons.get_children() + hud.queue_box.get_children():
			if on == null and tip in str(b.get_meta("tip", "")).split("\n")[0]:
				on = b
		check(on != null, "%s: a tablet for %s" % [name, tip])
		if on != null:
			get_viewport().warp_mouse(on.get_global_rect().get_center())
			await wait_for(g, func(): return hud.hover_tip != null and hud.hover_tip.visible, 5.0)
			await pause(g, 0.2)
			check(hud.hover_tip != null and hud.hover_tip.visible, "%s: %s has its description" % [name, tip])
	await RenderingServer.frame_post_draw
	save_shot(get_viewport().get_texture().get_image(), name)
	if ids.is_empty():
		return
	var r: Rect2 = hud.command_panel.get_global_rect()
	var screen: Vector2 = get_viewport().get_visible_rect().size
	check(hud.command_panel.visible and r.end.x <= hud.map_corner.get_global_rect().position.x and r.position.x >= 0.0 and r.end.y <= screen.y, "%s: on the screen, clear of the map (%s of %s)" % [name, r, screen])
	check(r.size.y <= MOST_HIGH, "%s: not too high (%d)" % [name, r.size.y])
	for b in hud.buttons.get_children() + hud.queue_box.get_children():
		var title := str(b.get_meta("tip", "")).split("\n")[0]
		var w: float = UITheme.title_font().get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		check(w < 330.0, "%s: the title fits: %s (%d)" % [name, title, w])
