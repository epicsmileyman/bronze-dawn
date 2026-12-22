extends "res://tests/kit.gd"
## Losing your Village Center: you're out of the game, and everyone you had left goes AWOL and
## attacks whatever is nearest (anyone's people or buildings), never standing still.

func _hp_of(s: Sim, slot: int) -> int:
	var hp := 0
	for id in s.active:
		if s.ents[id].owner == slot:
			hp += int(s.ents[id].hp)
	return hp


func _ready() -> void:
	var plist := [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": ""}, {"peer": -3, "name": "c", "civ": ""}]
	var s := Sim.new(Mods.data, plist, 17, {"map": "plains", "size": "small"})
	# everyone gets a Village Center
	var vcs := []
	for slot in 3:
		var st: Vector2i = s.start_tiles[slot]
		vcs.append(s.spawn_building(slot, "town_center", st.x - 1, st.y - 1, true))
	sim_steps(s, 20)
	for slot in 3:
		check(s.players[slot].get("founded", false), "player %d founded a Village Center" % slot)
	# put player 2's people right next to player 0's town, so there's something to attack
	var home0: Vector2i = s.start_tiles[0]
	var rogues := []
	for i in 4:
		var t := s.nearest_free(Vector2i(home0.x + 6 + i, home0.y + 6), 4)
		rogues.append(s.spawn_unit(2, "villager" if i < 2 else "spearman", t.x, t.y))
	var victims_hp := _hp_of(s, 0)
	# player 2's Village Center falls
	vcs[2].hp = 0
	s.dying[vcs[2].id] = true
	sim_steps(s, 10)
	check(not s.players[2].alive, "losing the Village Center knocks the player out")
	check(rogues.all(func(u): return u.get("awol", false)), "all their people go AWOL")
	check(s.is_enemy(2, 0) and s.is_enemy(0, 2) and s.is_enemy(2, 1), "AWOL people are everyone's enemy")
	# their orders don't count any more
	s.apply_cmd(-3, {"t": "move", "ids": [rogues[0].id], "x": 1, "y": 1})
	check(rogues[0].st != "move", "a beaten player can't give orders")
	sim_steps(s, 40)
	var left := rogues.filter(func(u): return s.ents.has(u.id))
	var attacking := left.filter(func(u): return u.st == "attack")
	check(attacking.size() == left.size(), "every one of them is attacking (%d of %d)" % [attacking.size(), left.size()])
	check(attacking.all(func(u): return s.ent(u.tgt).get("owner", 2) != 2), "attacking other players, never each other")
	sim_steps(s, 300)
	var now_hp := _hp_of(s, 0)
	check(now_hp < victims_hp, "they actually hurt the people they attack (%d -> %d HP)" % [victims_hp, now_hp])
	# never standing still: check them every second for half a minute
	var idle_seen := 0
	for k in 30:
		sim_steps(s, 10)
		for u in rogues:
			if s.ents.has(u.id) and u.st == "idle":
				idle_seen += 1
	check(idle_seen <= 2, "they don't stand around (%d idle checks)" % idle_seen)
	check(s.winner == -2, "the game goes on between the other two")
	finish("awol_qa")
