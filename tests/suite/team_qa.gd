extends "res://tests/kit.gd"
## Teams: allies don't fight, teams win together, lobby team picker.
## xvfb-run godot --path . res://tests/suite/team_qa.tscn


func _ready() -> void:
	var plist := []
	for k in 4:
		plist.append({"peer": -1 - k, "name": "p%d" % k, "civ": "", "team": [1, 1, 2, 2][k]})
	var s := Sim.new(Mods.data, plist, 7, {"map": "plains", "size": "large"})
	check(not s.is_enemy(0, 1) and not s.is_enemy(2, 3), "teammates are allies")
	check(s.is_enemy(0, 2) and s.is_enemy(3, 1), "other team is the enemy")
	check(not s.is_enemy(0, 0) and not s.is_enemy(0, -1), "not your own enemy, not nature's")
	# an ally's spearman standing next to my villager leaves it alone; an enemy's doesn't
	var spot: Vector2i = s.start_tiles[0] + Vector2i(3, 3)
	var vil := s.spawn_unit(0, "villager", spot.x, spot.y)
	var ally := s.spawn_unit(1, "spearman", spot.x + 1, spot.y)
	for i in 80:
		s.step()
	check(vil.hp == s.max_hp(vil), "ally's soldier doesn't attack my villager")
	s.apply_cmd(-2, {"t": "attack", "ids": [ally.id], "tgt": vil.id})
	check(ally.st != "attack", "can't order an attack on an ally")
	var foe := s.spawn_unit(2, "spearman", spot.x, spot.y + 1)
	# (it goes for my villager, or for the ally's spearman or a leader that joins in first: any of
	# the other team counts)
	var hit_foe := false
	for i in 80:
		s.step()
		if s.ents.has(foe.id) and foe.st == "attack" and s.is_enemy(2, int(s.ent(int(foe.get("tgt", 0))).get("owner", 2))):
			hit_foe = true
	check(hit_foe or not s.ents.has(vil.id) or vil.hp < s.max_hp(vil), "an enemy soldier does attack")
	# AI never picks an ally as a target
	var ai := SimpleAI.new(0, -1, "hard")
	var tc := {}
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == 0:
			tc = e
			break
	var lead := {}
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == 0 and "leader" in s.udef(e).get("tags", []):
			lead = e
	var b := s.spawn_building(1, "house", s.start_tiles[1].x, s.start_tiles[1].y, true)
	var b2 := s.spawn_building(2, "house", s.start_tiles[2].x, s.start_tiles[2].y, true)
	var tgt: Dictionary = ai._enemy_target(s, lead)
	check(not tgt.is_empty() and s.is_enemy(0, tgt.owner), "AI aims at an enemy building (owner %s)" % [tgt.get("owner", "?")])
	# team 2 knocked out -> team 1 (both players) wins
	for p in [2, 3]:
		for id in s.order.duplicate():
			var e: Dictionary = s.ents.get(id, {})
			if not e.is_empty() and e.owner == p:
				s.kill(e)
	for i in 30:
		s.step()
	check(s.winner >= 0 and s.winners.size() == 2 and s.is_winner(0) and s.is_winner(1), "team 1 wins together (%s)" % [s.winners])
	check(not s.is_winner(2), "team 2 lost")
	# free-for-all still ends with one winner
	var s2 := Sim.new(Mods.data, [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": "", "team": 0}], 3)
	for id in s2.order.duplicate():
		var e: Dictionary = s2.ents.get(id, {})
		if not e.is_empty() and e.owner == 1:
			s2.kill(e)
	for i in 30:
		s2.step()
	check(s2.winner == 0 and s2.winners == [0], "no teams: last one standing wins")

	# ---- lobby
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	for i in 3:
		Net.add_ai()
	var ids: Array = Net.players.keys()
	ids.sort_custom(Net.slot_order)
	Net.set_team(1, 1)
	Net.set_team(ids[3], 1)
	Net.set_team(ids[1], 2)
	Net.set_team(ids[2], 2)
	check(Net.team_of(1) == 1 and Net.team_of(ids[1]) == 2, "teams picked in the lobby")
	var order: Array = Net.players.keys()
	order.sort_custom(Net.play_order)
	check(order[0] == 1 and order[1] == ids[3], "teammates get neighbouring start spots (%s)" % [order])
	await get_tree().create_timer(0.5).timeout
	save_shot(get_viewport().get_texture().get_image(), "lobby_teams")
	for id in ids:
		Net.set_team(id, 3)
	check(Net.teams_problem() != "", "everyone on one team can't start")
	var before = main.game
	Net.start_game()
	await get_tree().create_timer(0.3).timeout
	check(main.game == before, "start refused")
	Net.set_team(ids[1], 4)
	Net.set_team(ids[2], 4)
	check(Net.teams_problem() == "", "two teams can start")
	Net.start_game()
	await get_tree().create_timer(1.2).timeout
	var g = main.game
	check(g != null and g.sim.players[0].team == 3 and not g.sim.is_enemy(0, 1), "teams carried into the match")
	g.hud.toggle_menu()
	await get_tree().create_timer(0.6).timeout
	save_shot(get_viewport().get_texture().get_image(), "menu_teams")
	finish("team_qa")
