extends Node
const Kit = preload("res://tests/kit.gd")     # real(g), pause(g, s), frame(g): both multi_core modes
## Health bars on buildings under attack, turning buildings, "?" over idle villagers, farmers going back
## to their field, fog of war over the game world, and winning by holding the last Village Center
## (with the scoreboard). xvfb-run godot --path . res://tests/suite/bugfix_qa.tscn

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func snap(name: String) -> void:
	for i in 4:
		await get_tree().process_frame
	Kit.save_shot(Kit.stage.get_texture().get_image(), name)


func free_spot(s: Sim, slot: int, type: String, near: Vector2i, pad := 1) -> Vector2i:
	for r in range(2, 25):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var x := near.x + dx
				var y := near.y + dy
				var n := int(Mods.data.buildings[type].get("size", 1))
				if s.can_place(slot, type, x, y) and s.area_free(x - pad, y - pad, n + 2 * pad):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


func units_of(s: Sim, slot: int, type: String) -> Array:
	var out := []
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == slot and e.type == type:
			out.append(e)
	return out


func sim_checks() -> void:
	# ---------- winning: the last Village Center standing
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 5)
	for i in 30:
		s.step()
	ok(s.winner == -2 and s.players[0].alive and s.players[1].alive, "wandering with a leader (no Village Center yet) keeps you in")
	var tcs := []
	for slot in 2:
		var ld: Dictionary = units_of(s, slot, "leader")[0]
		var sp := free_spot(s, slot, "town_center", s.tile_of(ld))
		tcs.append(s.spawn_building(slot, "town_center", sp.x, sp.y, true))
	for i in 20:
		s.step()
	ok(s.players[1].get("founded", false), "a finished Village Center counts as founded")
	s.kill(tcs[1])
	for i in 20:
		s.step()
	ok(not units_of(s, 1, "leader").is_empty(), "b's leader is still alive")
	ok(not s.players[1].alive, "...but losing the last Village Center is defeat")
	ok(s.winner == 0 and s.is_winner(0), "the last one with a Village Center wins")

	# ---------- stats for the scoreboard
	var s2 := Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], 6)
	var vil: Dictionary = units_of(s2, 1, "villager")[0]
	var spear := s2.spawn_unit(0, "spearman", s2.tile_of(vil).x + 1, s2.tile_of(vil).y)
	s2.apply_cmd(1, {"t": "attack", "ids": [spear.id], "tgt": vil.id})
	for i in 300:
		s2.step()
		if not s2.ents.has(vil.id):
			break
	for i in 3:
		s2.step()
	ok(not s2.ents.has(vil.id), "the spearman kills the villager")
	ok(int(s2.players[0].stats.villagers_killed) == 1, "scoreboard: villagers killed (%d)" % int(s2.players[0].stats.villagers_killed))
	ok(int(s2.players[1].stats.units_lost) >= 1, "scoreboard: units lost")
	var ld2: Dictionary = units_of(s2, 0, "leader")[0]
	var sp2 := free_spot(s2, 0, "town_center", s2.tile_of(ld2))
	var tc := s2.spawn_building(0, "town_center", sp2.x, sp2.y, true)
	s2.players[0].res = {"food": 5000, "wood": 5000, "clay": 5000, "metal": 5000, "leather": 500, "bricks": 500, "research": 50}
	for k in 6:
		s2.spawn_building(0, "house", free_spot(s2, 0, "house", Vector2i(tc.tx, tc.ty)).x, free_spot(s2, 0, "house", Vector2i(tc.tx, tc.ty)).y, true)
	s2._update_pop()
	s2.apply_cmd(1, {"t": "train", "b": tc.id, "u": "villager"})
	var fresh := {}
	for i in 400:
		s2.step()
		var vs := units_of(s2, 0, "villager").filter(func(e): return e.id > spear.id)
		if vs.size() > 0:
			fresh = vs[0]
			break
	ok(int(s2.players[0].stats.villagers_trained) == 1, "scoreboard: villagers trained")
	ok(not fresh.is_empty() and fresh.st == "idle", "a new villager from the Village Center stands and waits (%s)" % fresh.get("st", "none"))
	for i in 200:
		s2.step()
	ok(not fresh.is_empty() and fresh.st == "idle", "...and keeps waiting for orders")
	# gathered
	var wood0: int = int(s2.players[0].stats.gathered.get("food", 0))
	var farm_spot := free_spot(s2, 0, "farm", Vector2i(tc.tx, tc.ty))
	var farm := s2.spawn_building(0, "farm", farm_spot.x, farm_spot.y, true)
	s2.apply_cmd(1, {"t": "gather", "ids": [fresh.id], "tgt": farm.id})
	for i in 1200:
		s2.step()
	ok(int(s2.players[0].stats.gathered.get("food", 0)) > wood0, "scoreboard: food gathered")
	ok(fresh.tgt == farm.id and fresh.st in ["gather", "return"], "the farmer keeps working the same field")
	# someone else grabs the field while the farmer is off at the drop-off: the farmer still comes back
	# to it once it's free, the newcomer goes elsewhere
	for i in 400:
		s2.step()
		if fresh.st == "return":
			break
	var other: Dictionary = units_of(s2, 0, "villager")[0]
	s2.apply_cmd(1, {"t": "gather", "ids": [other.id], "tgt": farm.id})
	for i in 600:
		s2.step()
	ok(fresh.tgt == farm.id, "the farmer's field stays theirs after the drop-off")

	# ---------- turning a building
	var hs := free_spot(s2, 0, "house", Vector2i(tc.tx, tc.ty))
	s2.apply_cmd(1, {"t": "build", "ids": [fresh.id], "b": "house", "x": hs.x, "y": hs.y, "r": 1})
	var site: Dictionary = s2.ent(s2.occ[s2.idx(hs.x, hs.y)])
	ok(not site.is_empty() and int(site.get("rot", 0)) == 1, "a house placed turned stays turned")
	var ws := free_spot(s2, 0, "brick_wall", Vector2i(tc.tx + 6, tc.ty + 6)) if Mods.data.buildings.has("brick_wall") else Vector2i(-1, -1)
	if ws.x >= 0:
		s2.apply_cmd(1, {"t": "build", "ids": [fresh.id], "b": "brick_wall", "x": ws.x, "y": ws.y, "r": 1})
		var wp: Dictionary = s2.ent(s2.occ[s2.idx(ws.x, ws.y)])
		ok(not wp.is_empty() and int(wp.get("rot", 0)) == 0, "walls don't turn (they join up on their own)")

	# ---------- damage marks the building for its health bar
	var enemy := s2.spawn_unit(1, "spearman", hs.x - 2, hs.y)
	s2._deal_damage(enemy, tc)
	ok(int(tc.get("hurt", -1)) == s2.tick, "a building hit remembers when (for its health bar)")


func _ready() -> void:
	sim_checks()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	Kit.make_stage(get_tree()).add_child.call_deferred(main)     # (the test's own pointer: the real mouse may be moving about)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.settings.size = "small"
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = Kit.real(g)
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	Engine.time_scale = 6.0
	while s.tick < 2400:
		await Kit.pause(g, 0.5)
	Engine.time_scale = 1.0
	g.ais = g.ais.filter(func(a): return a.slot != g.my_slot)
	var tc := {}
	for id in s.buildings_of(g.my_slot):
		if s.bdef(s.ents[id]).get("is_capital", false):
			tc = s.ents[id]
	ok(not tc.is_empty(), "my AI founded a Village Center")
	# ---- fog over the game world
	ok(not g.vision.reveal_all, "fog on during play")
	var far := Vector2i(s.N - 3, s.N - 3) if s.start_tiles[g.my_slot].x < s.N / 2 else Vector2i(2, 2)
	ok(not g.vision.is_explored(far.x, far.y), "the far corner is unexplored")
	var enemy_seen := 0
	var enemy_total := 0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner != g.my_slot and e.owner >= 0:
			enemy_total += 1
			if g.vision.can_see(e):
				enemy_seen += 1
	ok(enemy_total > 0 and enemy_seen < enemy_total, "enemy units out of sight are hidden (%d of %d visible)" % [enemy_seen, enemy_total])
	g.zoom_level = 0.7
	g._apply_zoom()
	g.cam.position = g.iso(tc.tx + 1, tc.ty + 1)
	await Kit.pause(g, 0.5)
	await snap("fog_world")
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	# ---- a new villager with a "?"
	g.zoom_level = 2.2
	g._apply_zoom()
	s.players[g.my_slot].res.food += 500
	s._update_pop()
	tc.rally = Vector2i(-1, -1)     # (the computer that played this side earlier set a gather point)
	tc.queue.clear()                # ...and may have left villagers queued
	tc.qprog = 0
	if s.players[g.my_slot].pop + 1 > s.players[g.my_slot].pop_cap:   # ...or filled every house
		var hs := free_spot(s, g.my_slot, "house", Vector2i(tc.tx, tc.ty))
		s.spawn_building(g.my_slot, "house", hs.x, hs.y, true)
		s._update_pop()
	g.send({"t": "train", "b": tc.id, "u": "villager"})
	var before: int = units_of(s, g.my_slot, "villager").size()
	var t0 := s.tick
	while units_of(s, g.my_slot, "villager").size() <= before and s.tick - t0 < 400:
		await Kit.frame(g)     # every frame: under load a 0.2 s wait let it find work first
	var newest: Dictionary = units_of(s, g.my_slot, "villager").back()
	ok(newest.st == "idle", "the new villager waits by the Village Center (state %s, %d ticks after training, pop %d/%d, queue %d)" % [newest.st, s.tick - t0, s.players[g.my_slot].pop, s.players[g.my_slot].pop_cap, tc.queue.size()])
	g.cam.position = g.unit_screen(newest)
	await Kit.pause(g, 0.4)
	await snap("new_villager_question")
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	# ---- health bar on a building under attack
	var house := {}
	for id in s.buildings_of(g.my_slot):
		if s.ents[id].type == "house" and s.ents[id].done:
			house = s.ents[id]
			break
	var raider := s.spawn_unit(1 - g.my_slot if s.players.size() == 2 else 1, "axeman", house.tx - 1, house.ty + 2)
	for i in 6:
		s._deal_damage(raider, house)
	g.zoom_level = 2.0
	g._apply_zoom()
	g.cam.position = g.iso(house.tx + 1, house.ty + 1)
	await Kit.pause(g, 0.3)
	await snap("building_health")
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	s.kill(raider)
	# ---- turning buildings: one each way, side by side, and the ghost while placing
	var vil: Dictionary = newest
	var p1 := free_spot(s, g.my_slot, "barracks", Vector2i(tc.tx + 8, tc.ty), 1)
	s.players[g.my_slot].res.wood += 1000
	s.players[g.my_slot].res.clay += 1000
	var b1 := s.spawn_building(g.my_slot, "barracks", p1.x, p1.y, true)
	var p2 := free_spot(s, g.my_slot, "barracks", Vector2i(p1.x + 5, p1.y), 1)
	var b2 := s.spawn_building(g.my_slot, "barracks", p2.x, p2.y, true)
	b2.rot = 1
	g.zoom_level = 1.6
	g._apply_zoom()
	g.cam.position = (g.iso(b1.tx + 1, b1.ty + 1) + g.iso(b2.tx + 1, b2.ty + 1)) / 2.0
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [vil.id]
	g.start_placing("house")
	g.place_rot = 1
	var gp := free_spot(s, g.my_slot, "house", Vector2i(p1.x, p1.y + 5), 1)
	Kit.point(g.to_screen(g.iso(gp.x + 1, gp.y + 1)))
	await Kit.pause(g, 0.3)
	await snap("rotate_buildings")
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	ok(g.can_rotate("house") and not g.can_rotate("brick_wall" if Mods.data.buildings.has("brick_wall") else "zz"), "houses turn, walls don't")
	g.placing = ""
	# ---- win: the enemy's Village Centers fall
	for p in s.players:
		if p.slot == g.my_slot:
			continue
		for id in s.buildings_of(p.slot).duplicate():
			if s.bdef(s.ents[id]).get("is_capital", false):
				s.kill(s.ents[id])
		p.founded = true
	var t1 := s.tick
	while s.winner == -2 and s.tick - t1 < 100:
		await Kit.pause(g, 0.2)
	ok(s.is_winner(g.my_slot), "victory once only my Village Center is left")
	await Kit.pause(g, 0.8)
	ok(g.hud.score_panel.visible, "the scoreboard comes up")
	ok(g.vision.reveal_all, "the whole map is shown when the game ends")
	await snap("scoreboard")
	Kit.real(g)     # (multi-core: the real game is safe to touch again)
	print("===== BUGFIX QA: %d passed, %d failed =====" % [passes, fails])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails else 0)
