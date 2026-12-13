extends Node
const Kit = preload("res://tests/kit.gd")     # real(g), pause(g, s), frame(g): both multi_core modes
## The view turned: a small town (Village Center, houses, a field, a wall with a gate and a tower, a
## bridge) seen at 0, 90, 180 and 270 degrees and at a free 30 degrees; checks that the tile under the
## mouse is still the right one, and that units keep walking the right way on screen.
var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func spot(s: Sim, near: Vector2i, n: int) -> Vector2i:
	for r in range(0, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return near + Vector2i(dx, dy)
	return Vector2i(-1, -1)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("view_rotation", 2)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("map", "plains")
	Net.set_setting("seed", 77)
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	var s: Sim = Kit.real(g)
	g.vision.reveal_all = true
	var me: int = g.my_slot
	var st: Vector2i = s.start_tiles[me]
	var vcp := spot(s, st, 5)
	var vc := s.spawn_building(me, "town_center", vcp.x, vcp.y, true)
	for k in 3:
		var hp := spot(s, vcp + Vector2i(6, -3 + k * 3), 2)
		s.spawn_building(me, "house", hp.x, hp.y, true)
	var fp := spot(s, vcp + Vector2i(-6, 2), 3)
	s.spawn_building(me, "farm", fp.x, fp.y, true)
	# a wall along x with a gate in it, and a tower at its end
	var wy := vcp.y + 7
	for x in range(vcp.x - 3, vcp.x + 6):
		if x == vcp.x + 1 or x == vcp.x + 2:
			continue
		if s.area_free(x, wy, 1):
			s.spawn_building(me, "palisade", x, wy, true)
	if s.area_free(vcp.x + 1, wy, 1) and s.area_free(vcp.x + 2, wy, 1):
		s._spawn_gate(me, "wood_gate", [Vector2i(vcp.x + 1, wy), Vector2i(vcp.x + 2, wy)], true)
	if s.area_free(vcp.x + 6, wy, 1):
		s.spawn_building(me, "wood_tower", vcp.x + 6, wy, true)
	# a wall along y too
	for y in range(wy - 6, wy):
		if s.area_free(vcp.x - 4, y, 1):
			s.spawn_building(me, "palisade", vcp.x - 4, y, true)
	# the starting villagers and leader wait well off (one standing next to the Village Center is drawn
	# over its middle when the view is turned, and a click there rightly picks the unit)
	for id in s.order:
		var su: Dictionary = s.ents[id]
		if su.k == "u" and su.owner == me:
			var away := s.nearest_free(vcp + Vector2i(-10, -10), 8)
			su.x = away.x * Sim.M + Sim.M / 2
			su.y = away.y * Sim.M + Sim.M / 2
			su.path = []
	# villagers walking east (along x)
	var vs := []
	for k in 3:
		var u := s.spawn_unit(me, "villager", vcp.x - 2, vcp.y + 5 + k % 2)
		vs.append(u.id)
	s.apply_cmd(Net.my_id(), {"t": "move", "ids": vs, "x": vcp.x + 12, "y": vcp.y + 5})
	var mid := Vector2(vcp.x + 2.0, vcp.y + 4.0)
	g.zoom_level = 1.5
	g._apply_zoom()
	g.cam.position = g.iso(mid.x, mid.y)
	await Kit.pause(g, 0.8)
	for deg in [0, 90, 180, 270, 30]:
		g.view_target = deg_to_rad(deg)
		g.set_view_angle(deg_to_rad(deg))
		g.cam.position = g.iso(mid.x, mid.y)
		await Kit.pause(g, 0.7)
		get_viewport().get_texture().get_image().save_png("/home/claude/art/rot_%03d.png" % deg)
		# the tile under a point is the tile that point was drawn from
		var tile := Vector2(vc.tx + 2.5, vc.ty + 2.5)
		var back: Vector2 = g.world_to_tile(g.iso(tile.x, tile.y))
		ok(back.distance_to(tile) < 0.01, "%d deg: screen <-> map round trip" % deg)
		# picking: the VC is under its own middle
		ok(g.pick(g.iso(vc.tx + 2.5, vc.ty + 2.5)).get("id", -1) == vc.id, "%d deg: clicking the Village Center's middle picks it" % deg)
		# walkers moving east on the map: on screen they face the way they move
		var u: Dictionary = s.ents[vs[0]]
		var sdx: float = (g.iso(u.x / 1000.0 + 1.0, u.y / 1000.0) - g.iso(u.x / 1000.0, u.y / 1000.0)).x
		if absf(sdx) > 5.0 and u.path.size() > 0:
			ok(g._face(u) == (1 if sdx > 0 else -1), "%d deg: a villager walking faces the way it goes on screen" % deg)
	# free mode: a tap of E doesn't jump a quarter (holding it turns smoothly: settings_qa)
	g.set_view_angle(0.0)
	g.view_target = 0.0
	g.turn_view(1)
	for i in 10:
		await Kit.frame(g)
	ok(g.view_angle == 0.0, "free mode: E doesn't snap a quarter turn")
	# Quarter turns: Q / E turn 90 degrees, eased
	Settings.set_v("view_rotation", 1)
	g.turn_view(1)
	for i in 30:
		await Kit.frame(g)
	ok(absf(g.view_angle - PI / 2.0) < 0.01, "E turns the view a quarter (%.2f)" % g.view_angle)
	Settings.set_v("view_rotation", 0)
	for i in 30:
		await Kit.frame(g)
	ok(g.view_angle == 0.0, "turning it Off puts the view back")
	g.turn_view(1)
	for i in 10:
		await Kit.frame(g)
	ok(g.view_angle == 0.0, "and Q / E do nothing while it's Off")
	print("rotate_shot: %d failures" % fails)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails > 0 else 0)
