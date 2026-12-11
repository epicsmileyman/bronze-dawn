extends "res://tests/kit.gd"
## Example / self-test of tests/kit.gd: the template for new bug-fix tests.
func _ready() -> void:
	await start({"seed": 42}, 1)
	var v := unit("villager", 3, 3)
	var dest := start_tile() + Vector2i(8, 8)
	cmd({"t": "move", "ids": [v.id], "x": dest.x, "y": dest.y})
	run(300)
	check(s.tick >= 300, "game ran")
	check(v.st == "idle" and absi(int(v.x) / Sim.M - dest.x) <= 2 and absi(int(v.y) / Sim.M - dest.y) <= 2, "villager walked to where it was sent")
	give({"wood": 500})
	check(int(s.players[me].res.wood) == 500, "give() sets resources")
	var b := building("house")
	check(not b.is_empty() and b.owner == me, "building() places a building near the start")
	check(g.rec.all_cmds().size() > 0, "the match is recorded")
	# the rule checks catch broken states (each is put back right after)
	var has := func(what: String) -> bool:
		return SimChecks.run(s).any(func(v): return str(v).contains(what))
	check(SimChecks.run(s).is_empty(), "rules hold in a normal game")
	s.players[me].res.wood = -5
	check(has.call("negative resource"), "rule: negative resources caught")
	s.players[me].res.wood = 500
	var hp: int = v.hp
	v.hp = 9999
	check(has.call("hp above max"), "rule: health above max caught")
	v.hp = hp
	var vx: int = v.x
	var vy: int = v.y
	v.x = int(b.tx) * Sim.M + 500
	v.y = int(b.ty) * Sim.M + 500
	check(has.call("unit inside building"), "rule: unit inside a building caught")
	v.x = vx
	v.y = vy
	s.active.erase(v.id)
	check(has.call("active has"), "rule: entity lists out of step caught")
	s.active.append(v.id)
	s.active.sort()
	check(SimChecks.run(s).is_empty(), "rules hold again after putting things back")
	finish("kit_example")
