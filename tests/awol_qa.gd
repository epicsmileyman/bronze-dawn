extends Node
## Losing your Village Center: you're out of the game, and everyone you had left goes AWOL and
## attacks whatever is nearest (anyone's people or buildings), never standing still.

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func run(s: Sim, n: int) -> void:
	for i in n:
		s.step()


func _ready() -> void:
	var plist := [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": ""}, {"peer": -3, "name": "c", "civ": ""}]
	var s := Sim.new(Mods.data, plist, 17, {"map": "plains", "size": "small"})
	# everyone gets a Village Center, a few villagers and soldiers
	var vcs := []
	for slot in 3:
		var st: Vector2i = s.start_tiles[slot]
		var vc := s.spawn_building(slot, "town_center", st.x - 1, st.y - 1, true)
		vcs.append(vc)
	run(s, 20)
	for slot in 3:
		ok(s.players[slot].get("founded", false), "player %d founded a Village Center" % slot)
	# put player 2's people right next to player 0's town, so there's something to attack
	var home0: Vector2i = s.start_tiles[0]
	var rogues := []
	for i in 4:
		var t := s.nearest_free(Vector2i(home0.x + 6 + i, home0.y + 6), 4)
		rogues.append(s.spawn_unit(2, "villager" if i < 2 else "spearman", t.x, t.y))
	var victims_hp := 0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.owner == 0:
			victims_hp += int(e.hp)
	# player 2's Village Center falls
	vcs[2].hp = 0
	s.dying[vcs[2].id] = true
	run(s, 10)
	ok(not s.players[2].alive, "losing the Village Center knocks the player out")
	ok(rogues.all(func(u): return u.get("awol", false)), "all their people go AWOL")
	ok(s.is_enemy(2, 0) and s.is_enemy(0, 2) and s.is_enemy(2, 1), "AWOL people are everyone's enemy")
	# their orders don't count any more
	s.apply_cmd(-3, {"t": "move", "ids": [rogues[0].id], "x": 1, "y": 1})
	ok(rogues[0].st != "move", "a beaten player can't give orders")
	run(s, 40)
	var attacking := rogues.filter(func(u): return s.ents.has(u.id) and u.st == "attack")
	ok(attacking.size() == rogues.filter(func(u): return s.ents.has(u.id)).size(), "every one of them is attacking (%d of %d)" % [attacking.size(), rogues.size()])
	ok(attacking.all(func(u): return s.ent(u.tgt).get("owner", 2) != 2), "attacking other players, never each other")
	run(s, 300)
	var now_hp := 0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.owner == 0:
			now_hp += int(e.hp)
	ok(now_hp < victims_hp, "they actually hurt the people they attack (%d -> %d HP)" % [victims_hp, now_hp])
	# never standing still: check them every second for half a minute
	var idle_seen := 0
	for k in 30:
		run(s, 10)
		for u in rogues:
			if s.ents.has(u.id) and u.st == "idle":
				idle_seen += 1
	ok(idle_seen <= 2, "they don't stand around (%d idle checks)" % idle_seen)
	ok(s.winner == -2, "the game goes on between the other two")
	print("awol_qa: %d passed, %d failed" % [passes, fails])
	get_tree().quit()
