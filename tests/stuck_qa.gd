extends "res://tests/kit.gd"
## Stuck units: one that has somewhere to go but gets nowhere for 15 s (here: made to pace back and forth
## between two tiles) tries another way and gets there; one walking normally is left alone.


func _ready() -> void:
	await start()
	var st := start_tile()
	var v := unit("villager", 3, 3)
	var w := unit("villager", 3, 5)
	var t0 := s.tile_of(v)
	var goal := t0 + Vector2i(8, 0)
	# v paces between two tiles (its path goes back and forth), but its goal is 8 tiles away
	var pace := []
	for k in 40:
		pace.append(t0 + Vector2i(k % 2, 0))
	pace.append(goal)
	v.path = pace
	v.pi = 1
	v.goal = goal
	v.st = "move"
	# w just walks somewhere far
	var far := s.nearest_free(s.tile_of(w) + Vector2i(-18, 0), 6, me)
	s.set_path(w, far)
	w.st = "move"
	run(Sim.TPS * 8)
	check(int(v.get("detours", 0)) == 0, "not before 15 s")
	run(Sim.TPS * 9)
	check(int(v.get("detours", 0)) >= 1, "after 15 s of getting nowhere it takes another way (%d)" % int(v.get("detours", 0)))
	run(Sim.TPS * 25)
	check(s.tile_of(v).distance_to(goal) <= 1.5, "and gets where it was going (%s, goal %s)" % [s.tile_of(v), goal])
	check(int(w.get("detours", 0)) == 0, "a villager walking normally is left alone")
	finish("stuck_qa")
