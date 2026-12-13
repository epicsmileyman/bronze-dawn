extends "res://tests/kit.gd"
## The hidden Slavery rule: the lobby option (Ctrl+Shift+H shows it), Slavers from the barracks, a
## villager beaten below 40% becomes the Slaver's side's slave: 1 house room, 1 food a minute, 20% slower,
## can't hurt anyone, still works; a blizzard kills slaves (not other villagers). Off: none of it.
## OUT=<prefix> saves pictures (the lobby option, a slave).

var peer := 0


func _ready() -> void:
	# ---- the lobby: hidden until Ctrl+Shift+H
	OS.set_environment("BD_TEST", "1")
	Settings.player_name = "Matt"
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await frame(g)
	await frame(g)
	Net.single_player("Matt")
	Net.add_ai()
	await frame(g)
	main._refresh_lobby()
	check(main.hidden_rows.size() == 2 and not main.hidden_rows[1].visible, "the Slavery option is hidden in the lobby")
	var k := InputEventKey.new()
	k.keycode = KEY_H
	k.pressed = true
	k.ctrl_pressed = true
	k.shift_pressed = true
	main._unhandled_key_input(k)
	check(main.hidden_rows[1].visible, "Ctrl+Shift+H shows it")
	var ob: OptionButton = main.hidden_rows[1]
	ob.select(ob.get_meta("keys").find("on"))
	ob.item_selected.emit(ob.selected)
	check(str(Net.settings.get("slavery", "")) == "on", "picking On sets the rule")
	main._unhandled_key_input(k)
	check(main.hidden_rows[1].visible, "once on, it stays showing (everyone can see it's on)")
	for i in 3:
		await frame(g)
	if OS.get_environment("OUT") != "":
		get_viewport().get_texture().get_image().save_png("%s_lobby.png" % OS.get_environment("OUT"))
	Net.set_setting("seed", 4242)
	Net.start_game()
	await frame(g)
	g = main.game
	s = real(g)
	me = g.my_slot
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	var foe := 1 - me
	check(s.slavery_on, "the game has the rule on")
	give({"food": 2000, "wood": 2000, "clay": 2000, "metal": 2000})
	# ---- Slavers from the barracks
	var bar := building("barracks", true)
	s.apply_cmd(peer, {"t": "train", "b": bar.id, "u": "slaver"})
	check(bar.queue.size() == 1, "the barracks trains Slavers")
	s.apply_cmd(peer, {"t": "cancel", "b": bar.id})     # (so it doesn't come out mid-capture and count in the pop below)
	check(bar.queue.is_empty(), "(and the Slaver in training is called off)")
	# ---- the capture
	# (our own leader walks off first: since the leader fights on its own, it joined in and beat the
	# villager to death, and that's not what this checks)
	var st := start_tile()
	var away: Vector2i = st - s.start_tiles[foe]
	var side := Vector2i(clampi(st.x - signi(away.y) * 22, 2, s.N - 3), clampi(st.y + signi(away.x) * 22, 2, s.N - 3))
	for id in s.active:
		if s.ents[id].k == "u" and int(s.ents[id].owner) == me and s.ents[id].type == "leader":
			s.apply_cmd(peer, {"t": "move", "ids": [id], "x": side.x, "y": side.y})
	run(Sim.TPS * 22)
	var sl := unit("slaver", 4, 4)
	var vic: Dictionary = s.spawn_unit(foe, "villager", s.tile_of(sl).x + 1, s.tile_of(sl).y)
	for i in 3:
		building("house", true)          # (house room for the slave)
	s._update_pop()
	var pop0: int = s.players[me].pop
	var foe_pop0: int = s.players[foe].pop
	# (the computer player keeps going meanwhile: units it trains, and its leader settling into its new
	# Village Center, don't count below)
	var id0: int = s.next_id
	var foe_leaders := []
	for id in s.active:
		if s.ents[id].k == "u" and int(s.ents[id].owner) == foe and s.ents[id].type == "leader":
			foe_leaders.append(id)
	s.apply_cmd(peer, {"t": "attack", "ids": [sl.id], "tgt": vic.id})
	var t0 := s.tick
	while s.tick - t0 < Sim.TPS * 30 and int(vic.owner) != me and s.ents.has(vic.id):
		run(5)
	check(s.ents.has(vic.id) and int(vic.owner) == me and vic.get("slave", false), "the villager is captured alive, now our slave")
	check(vic.hp >= 1 and vic.hp <= int(s.max_hp(vic) * 0.4), "beaten below 40%% (%d/%d)" % [vic.hp, s.max_hp(vic)])
	check(sl.st != "attack", "the Slaver stops hitting it")
	run(Sim.TPS * 2)
	s._update_pop()
	var foe_new := 0
	for id in s.active:
		var fe: Dictionary = s.ents[id]
		if fe.k == "u" and int(fe.owner) == foe and int(fe.id) >= id0:
			foe_new += int(s.stat(fe, "pop", 1))
	for id in foe_leaders:
		if not s.ents.has(id):
			foe_new -= 1
	check(s.players[me].pop == pop0 + 1 and s.players[foe].pop - foe_new == foe_pop0 - 1, "takes 1 house room (pop %d, was %d); the enemy has one fewer (%d, was %d, %+d trained or settled)" % [s.players[me].pop, pop0, s.players[foe].pop, foe_pop0, foe_new])
	# fed scraps: a slave eats 1 food a minute
	var due := 0.0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == me and not e.get("slave", false):
			due += s.stat(e, "upkeep", 0)
	s._eat()
	check(is_equal_approx(float(s.players[me].upkeep_rate), due + 1.0), "eats 1 food a minute (upkeep %.1f/min = everyone else's %.1f + 1)" % [s.players[me].upkeep_rate, due])
	# slower
	var v := unit("villager", 6, 6)
	var spot := s.tile_of(v)
	check(_step_len(vic, spot) * 100 <= _step_len(v, spot) * 82, "walks 20% slower than a fed villager")
	# can't hurt anyone (the Slaver is sent home first, so it doesn't join in)
	s.kill(sl)
	var target: Dictionary = s.spawn_unit(foe, "villager", s.tile_of(vic).x + 1, s.tile_of(vic).y)
	var hp0: int = target.hp
	s.apply_cmd(peer, {"t": "attack", "ids": [vic.id], "tgt": target.id})
	check(vic.st != "attack", "a slave can't be sent to attack")
	s._deal_damage(vic, target)
	check(target.hp == hp0, "and its blows do nothing (%d -> %d)" % [hp0, target.hp])
	s.kill(target)
	# still works like a villager
	var tree := _nearest_tree(s.tile_of(vic))
	s.apply_cmd(peer, {"t": "gather", "ids": [vic.id], "tgt": tree.id})
	t0 = s.tick
	while s.tick - t0 < Sim.TPS * 25 and int(vic.get("carry_n", 0)) == 0:
		run(5)
	check(int(vic.get("carry_n", 0)) > 0, "and chops wood like any villager (%d)" % int(vic.get("carry_n", 0)))
	await _shot(vic)
	real(g)     # (multi-core: the real game is safe to touch again)
	# ---- a blizzard kills slaves (not villagers)
	s.disaster = {"id": "blizzard", "season": "winter", "active": true, "start": s.tick, "end": s.tick + Sim.TPS * 60, "n": 1, "x": 0, "y": 0}
	run(Sim.TPS * (Sim.SLAVE_BLIZZARD_SECONDS + 3))
	check(not s.ents.has(vic.id), "the slave freezes to death in the blizzard")
	check(s.ents.has(v.id), "a free villager doesn't")
	s.disaster = {}
	# ---- rule off: no Slavers, no capturing
	s.slavery_on = false
	s.apply_cmd(peer, {"t": "train", "b": bar.id, "u": "slaver"})
	check(bar.queue.is_empty(), "rule off: no Slavers trained")
	var sl2 := unit("slaver", 4, 4)
	var vic2: Dictionary = s.spawn_unit(foe, "villager", s.tile_of(sl2).x + 1, s.tile_of(sl2).y)
	vic2.hp = 10
	s._deal_damage(sl2, vic2)
	check(int(vic2.owner) == foe and not vic2.get("slave", false), "rule off: a Slaver's blow just hurts")
	finish("slavery_qa")


func _step_len(u: Dictionary, t: Vector2i) -> int:
	u.x = t.x * Sim.M + Sim.M / 2
	u.y = t.y * Sim.M + Sim.M / 2
	u.path = [t + Vector2i(1, 0)]
	u.pi = 0
	u.spd = 0
	u.st = "move"
	var x0: int = u.x
	s.step_move(u)
	u.path = []
	u.st = "idle"
	return int(u.x) - x0


func _nearest_tree(c: Vector2i) -> Dictionary:
	var best := {}
	var bd := 1 << 30
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "r" and e.type in ["palm", "cedar"]:
			var d := (Vector2i(int(e.tx), int(e.ty)) - c).length_squared()
			if d < bd:
				bd = d
				best = e
	return best


func _shot(u: Dictionary) -> void:
	if OS.get_environment("OUT") == "":
		return
	sync_view()     # (multi-core: the selection is of what is on screen)
	g.selected = [u.id]
	g.hud._sig = ""
	g.cam.position = g.unit_screen(u)
	g.zoom_level = 2.4
	g._apply_zoom()
	for i in 5:
		await frame(g)
	get_viewport().get_texture().get_image().save_png("%s_slave.png" % OS.get_environment("OUT"))
