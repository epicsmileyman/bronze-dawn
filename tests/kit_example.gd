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
	finish("kit_example")
