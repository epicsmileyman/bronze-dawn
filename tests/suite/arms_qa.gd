extends "res://tests/kit.gd"
## Call to arms: villagers fight nearby enemies, then go back to the work they were doing.

func _ready() -> void:
	var s := Sim.new(Mods.data, [{"peer": -1, "name": "a", "civ": "", "team": 0}, {"peer": -2, "name": "b", "civ": "", "team": 0}], 9, {"map": "plains", "size": "large"})
	var st: Vector2i = s.start_tiles[0]
	var at := find_spot(s, 0, "town_center", st, 0)
	var tc := s.spawn_building(0, "town_center", at.x, at.y, true)
	var tree := s.nearest_resource(s.center_milli(tc), "wood", 20)
	check(not tree.is_empty(), "a tree near town")
	var vils := []
	for k in 6:
		var t := s.nearest_free(Vector2i(tree.tx + 1, tree.ty + 1), 5)
		vils.append(s.spawn_unit(0, "villager", t.x, t.y))
	s.apply_cmd(-1, {"t": "gather", "ids": vils.map(func(v): return v.id), "tgt": tree.id})
	sim_steps(s, 30)
	check(vils.all(func(v): return v.st in ["gather", "return"]), "villagers cutting wood")
	var far_v := s.spawn_unit(0, "villager", st.x + 40 if st.x < 60 else st.x - 40, st.y)
	# a raider walks in
	var spot := s.nearest_free(Vector2i(tree.tx + 3, tree.ty), 5)
	var raider := s.spawn_unit(1, "spearman", spot.x, spot.y)
	raider.st = "idle"
	s.step()
	s.step()
	s.apply_cmd(-1, {"t": "to_arms", "all": true})
	check(vils.all(func(v): return v.st == "attack" and v.tgt == raider.id), "every villager nearby goes for the raider")
	check(far_v.st == "idle" and far_v.get("prev", {}).is_empty(), "a villager far away keeps on")
	for i in 600:
		s.step()
		if not s.ents.has(raider.id):
			break
	check(not s.ents.has(raider.id), "six villagers beat a spearman")
	sim_steps(s, 30)
	var alive := vils.filter(func(v): return s.ents.has(v.id))
	check(alive.size() > 0 and alive.all(func(v): return v.st in ["gather", "return"] and v.get("prev", {}).is_empty()), "then they go back to cutting wood (%s)" % [alive.map(func(v): return v.st)])
	# called, then sent back by hand
	var raider2 := s.spawn_unit(1, "axeman", spot.x, spot.y)
	raider2.st = "idle"
	s.step()
	s.step()
	s.apply_cmd(-1, {"t": "to_arms", "ids": [alive[0].id]})
	check(alive[0].st == "attack", "one villager called")
	s.apply_cmd(-1, {"t": "back_to_work", "ids": [alive[0].id]})
	check(alive[0].st in ["gather", "return"], "back to work on command")
	# an order of your own cancels the way back
	s.apply_cmd(-1, {"t": "to_arms", "ids": [alive[0].id]})
	s.apply_cmd(-1, {"t": "move", "ids": [alive[0].id], "x": st.x, "y": st.y})
	check(alive[0].get("prev", {}).is_empty(), "a new order replaces the call to arms")
	# soldiers aren't called (they fight anyway)
	var sp := s.spawn_unit(0, "spearman", spot.x - 1, spot.y)
	s.apply_cmd(-1, {"t": "to_arms", "ids": [sp.id]})
	check(sp.get("prev", {}).is_empty(), "only villagers answer the bell")
	_last_job(s, tree, raider2)
	finish("arms_qa")


## Villagers sent to fight by hand stay where the fight ended; "back_to_work" sends them to their last job.
func _last_job(s: Sim, tree: Dictionary, raider2: Dictionary) -> void:
	s.kill(raider2)
	var t := s.nearest_free(Vector2i(tree.tx + 1, tree.ty + 1), 5)
	var v := s.spawn_unit(0, "villager", t.x, t.y)
	check(not s.has_job_to_resume(v), "a new villager has no job to go back to")
	s.apply_cmd(-1, {"t": "back_to_work", "ids": [v.id]})
	check(v.st == "idle", "... and stays idle when told to")
	s.apply_cmd(-1, {"t": "gather", "ids": [v.id], "tgt": tree.id})
	sim_steps(s, 20)
	check(not s.has_job_to_resume(v), "at work: nothing to go back to")
	var foe := s.spawn_unit(1, "villager", t.x + 2, t.y)
	foe.hp = 1
	s.apply_cmd(-1, {"t": "attack", "ids": [v.id], "tgt": foe.id})
	check(v.st == "attack", "sent to fight")
	sim_steps(s, 20)
	s.kill(foe)
	sim_steps(s, 30)
	check(not s.ents.has(foe.id) and v.st == "idle", "after a fight you sent them to they stay there (%s)" % v.st)
	check(s.has_job_to_resume(v), "they have a job to go back to")
	s.apply_cmd(-1, {"t": "back_to_work", "ids": [v.id]})
	check(v.st in ["gather", "return"] and s._job_t(v, "") == "wood", "gather last resource: back to the wood")
	# walked away in two orders: the job before the first one counts
	s.apply_cmd(-1, {"t": "move", "ids": [v.id], "x": t.x + 6, "y": t.y})
	s.apply_cmd(-1, {"t": "stop", "ids": [v.id]})
	check(int(v.was_tgt) == int(v.tgt) or v.was_st in ["gather", "return"], "a second order doesn't lose the job")
	# their tree is gone meanwhile: another one
	v.was_st = "gather"
	v.was_tgt = 0
	s.apply_cmd(-1, {"t": "back_to_work", "ids": [v.id]})
	var now := s.ent(int(v.tgt))
	check(v.st == "gather" and not now.is_empty() and s._rtype(now) == "wood", "the tree is gone: the nearest other wood")
	# a building site, and one that was finished meanwhile
	var at := find_spot(s, 0, "house", s.start_tiles[0], 1)
	var site := s.spawn_building(0, "house", at.x, at.y, false)
	s.apply_cmd(-1, {"t": "work", "ids": [v.id], "tgt": site.id})
	s.apply_cmd(-1, {"t": "move", "ids": [v.id], "x": t.x, "y": t.y})
	s.apply_cmd(-1, {"t": "back_to_work", "ids": [v.id]})
	check(v.st == "build" and int(v.tgt) == int(site.id), "back to the building they were at")
	s.apply_cmd(-1, {"t": "move", "ids": [v.id], "x": t.x, "y": t.y})
	site.done = true
	s.apply_cmd(-1, {"t": "back_to_work", "ids": [v.id]})
	check(v.st == "gather", "that is finished: back to gathering (%s)" % v.st)
	var sold := s.spawn_unit(0, "spearman", t.x, t.y)
	s.apply_cmd(-1, {"t": "back_to_work", "ids": [sold.id]})
	check(sold.st == "idle" and not s.has_job_to_resume(sold), "soldiers have no job")
