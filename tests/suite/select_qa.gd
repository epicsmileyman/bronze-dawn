extends "res://tests/kit.gd"
## Selecting villagers (SEL-1): bigger click area, the nearest unit wins (over buildings too), moving
## units, the box catches units on its edge, and the hover highlight. OUT=<prefix> saves pictures.

func _ready() -> void:
	own_pointer = true          # (the real mouse may be moving about)
	await start()
	var st := start_tile()
	var house := building("house", true)
	g.vision.reveal_all = true
	# a villager standing right next to the house
	var v := s.spawn_unit(me, "villager", house.tx - 1, house.ty + 1)
	var v2 := s.spawn_unit(me, "villager", house.tx - 2, house.ty + 1)
	g.zoom_level = 1.0
	g._apply_zoom()
	g.cam.position = g.iso(house.tx, house.ty + 1)
	await frame(g)
	var feet: Vector2 = g.unit_screen(v)
	# clicks around the villager's body, a little off, all pick it, not the house
	for off in [Vector2(0, -2), Vector2(0, -UNIT_H_TEST()), Vector2(10, -14), Vector2(-11, -6), Vector2(0, 4)]:
		var e: Dictionary = g.pick(feet + off)
		check(e.get("id", -1) == v.id, "a click %s from the villager's feet picks it (got %s)" % [off, e.get("type", "nothing")])
	check(g.pick(feet + Vector2(0, -60)).get("id", -1) != v.id, "a click well above it doesn't")
	# two villagers close together: the nearer one wins
	var gap: Vector2 = g.unit_screen(v) - g.unit_screen(v2)
	var nearer: Dictionary = g.pick(g.unit_screen(v2) + gap * 0.35 + Vector2(0, -12))
	check(nearer.get("id", -1) == v2.id, "between two villagers, the nearer one is picked (got #%s; v #%d at %s, v2 #%d at %s)" % [nearer.get("id", -1), v.id, g.unit_screen(v), v2.id, g.unit_screen(v2)])
	# zoomed right out, the catch area stays at least ~12 screen pixels
	g.zoom_level = 0.6
	g._apply_zoom()
	await frame(g)
	check(g.pick_radius() * g.cam.zoom.x >= 11.9, "zoomed out the click area is still ~12 px on screen (%.1f)" % [g.pick_radius() * g.cam.zoom.x])
	g.zoom_level = 1.0
	g._apply_zoom()
	# a moving villager: picked where it's drawn
	var far := Vector2i(house.tx - 8, house.ty + 4)
	s.apply_cmd(_peer(), {"t": "move", "ids": [v.id], "x": far.x, "y": far.y})
	run(4)
	for i in 3:
		await frame(g)
	check(g.pick(g.unit_screen(v) + Vector2(3, -12)).get("id", -1) == v.id, "a walking villager is picked where it's drawn")
	# box select: a box just touching the edge of a villager's picture takes it
	var r: Rect2 = g.unit_rect(v2)
	var box := Rect2(r.position + Vector2(r.size.x - 2, r.size.y * 0.5), Vector2(40, 30))
	check(v2.id in g.box_units(box), "a box touching a villager's edge takes it")
	check(not v2.id in g.box_units(Rect2(r.position + Vector2(r.size.x + 3, 0), Vector2(40, 40))), "a box just beside it doesn't")
	# hover: what's under the mouse is highlighted (and is what a click would pick)
	sync_view()     # (multi-core: the selection is of what is on screen)
	g.selected = [v.id]
	g.cam.position = g.unit_screen(v2)
	g.zoom_level = 2.0
	g._apply_zoom()
	await frame(g)
	await frame(g)          # (the view has moved there)
	var sp: Vector2 = g.get_canvas_transform() * (g.unit_screen(v2) + Vector2(4, -12))
	point(sp)
	await wait_for(g, func(): return g.hover_id == v2.id)
	check(g.hover_id == v2.id, "the villager under the mouse is the one highlighted (%d)" % g.hover_id)
	await _shot("hover")
	real(g)     # (multi-core: the real game is safe to touch again)
	# Ctrl-click (like Shift-click) adds one more to the group; a plain click replaces it
	for mods in [["ctrl", true], ["shift", true], ["plain", false]]:
		sync_view()     # (multi-core: the selection is of what is on screen)
		g.selected = [v.id]
		g._dbl = false
		for down in [true, false]:
			var mb := InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTON_LEFT
			mb.pressed = down
			mb.position = sp
			mb.ctrl_pressed = mods[0] == "ctrl"
			mb.shift_pressed = mods[0] == "shift"
			g._unhandled_input(mb)
		var want: Array = [v.id, v2.id] if mods[1] else [v2.id]
		check(g.selected == want, "%s-click on another villager: selection %s (want %s)" % [mods[0], g.selected, want])
	finish("select_qa")


func UNIT_H_TEST() -> float:
	return g.UNIT_H * 0.8


func _peer() -> int:
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			return p
	return 0


func _shot(name: String) -> void:
	if OS.get_environment("OUT") == "":
		return
	await frame(g)
	stage.get_texture().get_image().save_png("%s_%s.png" % [OS.get_environment("OUT"), name])
