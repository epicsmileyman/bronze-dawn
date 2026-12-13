extends "res://tests/kit.gd"
## Stuck units: one that has somewhere to go but gets nowhere for 15 s (here: made to pace back and forth
## between two tiles) tries another way and gets there; one walking normally is left alone.


func _ready() -> void:
	await start()
	var st := start_tile()
	# (a spot with open ground for 9 tiles to the right: what lies near the start depends on the map)
	var oy := 3
	for cand in [3, 4, 2, 5, 1, 6, 7, 8]:
		var ok := true
		for k in 9:
			ok = ok and s.walkable_for(me, st + Vector2i(3 + k, cand))
		if ok:
			oy = cand
			break
	var v := unit("villager", 3, oy)
	var w := unit("villager", 3, oy + 2)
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
	# ---- a place that can't be reached (walled in): the first search for a way walks the whole map;
	# what it found is kept, so later tries are quick and end at the same spot
	var hole := Vector2i(-1, -1)
	for r in range(8, 40):
		var c := st + Vector2i(r, r)
		if s.area_free(c.x - 2, c.y - 2, 5):
			hole = c
			break
	check(hole.x >= 0, "a clear spot to wall in")
	var walls: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx != 0 or dy != 0:
				walls.append(s.spawn_building(me, "palisade", hole.x + dx, hole.y + dy, true))
	check(not s.walkable_for(me, hole + Vector2i(1, 0)) and s.walkable_for(me, hole), "the spot is walled in")
	var a := unit("villager", 2, 2)
	var b := unit("villager", -3, 2)
	var q0 := Time.get_ticks_usec()
	s.set_path(a, hole)
	var first := Time.get_ticks_usec() - q0
	var end_a: Vector2i = a.path[-1]
	check(end_a != hole and s.walkable_for(me, end_a), "no way in: the route ends at the nearest spot outside (%s)" % end_a)
	q0 = Time.get_ticks_usec()
	for k in 20:
		s.set_path(b, hole)
	var later := (Time.get_ticks_usec() - q0) / 20
	check(b.path[-1] == end_a, "the next unit is sent to the same spot (%s)" % [b.path[-1]])
	check(later * 3 < first, "and finding its way takes a fraction of the time (%d us, the first search %d us)" % [later, first])
	# open the wall: the remembered dead end is dropped, and there's a way in
	s.kill(walls[4])
	s.set_path(b, hole)
	check(b.path[-1] == hole, "a wall piece gone: now the route goes in")
	finish("stuck_qa")
