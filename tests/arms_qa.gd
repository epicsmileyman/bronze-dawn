extends Node
## Call to arms: villagers fight nearby enemies, then go back to the work they were doing.

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	var s := Sim.new(Mods.data, [{"peer": -1, "name": "a", "civ": "", "team": 0}, {"peer": -2, "name": "b", "civ": "", "team": 0}], 9, {"map": "plains", "size": "large"})
	var st: Vector2i = s.start_tiles[0]
	var tc := {}
	for r in range(3, 20):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if tc.is_empty() and s.area_free(st.x + dx, st.y + dy, 3):
					tc = s.spawn_building(0, "town_center", st.x + dx, st.y + dy, true)
	var tree := s.nearest_resource(s.center_milli(tc), "wood", 20)
	ok(not tree.is_empty(), "a tree near town")
	var vils := []
	for k in 6:
		var t := s.nearest_free(Vector2i(tree.tx + 1, tree.ty + 1), 5)
		var v := s.spawn_unit(0, "villager", t.x, t.y)
		vils.append(v)
	s.apply_cmd(-1, {"t": "gather", "ids": vils.map(func(v): return v.id), "tgt": tree.id})
	for i in 30:
		s.step()
	ok(vils.all(func(v): return v.st in ["gather", "return"]), "villagers cutting wood")
	var far_v := s.spawn_unit(0, "villager", st.x + 40 if st.x < 60 else st.x - 40, st.y)
	# a raider walks in
	var spot := s.nearest_free(Vector2i(tree.tx + 3, tree.ty), 5)
	var raider := s.spawn_unit(1, "spearman", spot.x, spot.y)
	raider.st = "idle"
	s.step()
	s.step()
	s.apply_cmd(-1, {"t": "to_arms", "all": true})
	ok(vils.all(func(v): return v.st == "attack" and v.tgt == raider.id), "every villager nearby goes for the raider")
	ok(far_v.st == "idle" and far_v.get("prev", {}).is_empty(), "a villager far away keeps on")
	var dead := false
	for i in 600:
		s.step()
		if not s.ents.has(raider.id):
			dead = true
			break
	ok(dead, "six villagers beat a spearman")
	for i in 30:
		s.step()
	var alive := vils.filter(func(v): return s.ents.has(v.id))
	ok(alive.size() > 0 and alive.all(func(v): return v.st in ["gather", "return"] and v.get("prev", {}).is_empty()), "then they go back to cutting wood (%s)" % [alive.map(func(v): return v.st)])
	# called, then sent back by hand
	var raider2 := s.spawn_unit(1, "axeman", spot.x, spot.y)
	raider2.st = "idle"
	s.step()
	s.step()
	s.apply_cmd(-1, {"t": "to_arms", "ids": [alive[0].id]})
	ok(alive[0].st == "attack", "one villager called")
	s.apply_cmd(-1, {"t": "back_to_work", "ids": [alive[0].id]})
	ok(alive[0].st in ["gather", "return"], "back to work on command")
	# an order of your own cancels the way back
	s.apply_cmd(-1, {"t": "to_arms", "ids": [alive[0].id]})
	s.apply_cmd(-1, {"t": "move", "ids": [alive[0].id], "x": st.x, "y": st.y})
	ok(alive[0].get("prev", {}).is_empty(), "a new order replaces the call to arms")
	# soldiers aren't called (they fight anyway)
	var sp := s.spawn_unit(0, "spearman", spot.x - 1, spot.y)
	s.apply_cmd(-1, {"t": "to_arms", "ids": [sp.id]})
	ok(sp.get("prev", {}).is_empty(), "only villagers answer the bell")
	print("arms_qa: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails else 0)
