extends "res://tests/kit.gd"
## Villager jobs: the kiln needs a worker (JOB-1); a farm's builder farms it (JOB-2).

var peer := 0


func _ready() -> void:
	await start()
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	give({"wood": 600, "clay": 600, "food": 600, "metal": 600})
	await job1()
	finish("jobs_qa")


func job1() -> void:
	var k := building("kiln", true)
	check(s.bdef(k).has("crafts") and int(s.bdef(k).get("max_workers", 0)) == 1, "the kiln has a worker slot")
	var b0 := int(s.players[me].res.get("bricks", 0))
	run(Sim.TPS * 10)
	check(int(s.players[me].res.get("bricks", 0)) == b0, "with nobody in it, it makes nothing")
	var v := unit("villager", 2, 2)
	var v2 := unit("villager", 3, 2)
	s.apply_cmd(peer, {"t": "work", "ids": [v.id, v2.id], "tgt": k.id})
	check(v.st == "craft" and v2.st != "craft", "one villager goes to work it (one slot): %s, %s" % [v.st, v2.st])
	var clay0 := int(s.players[me].res.clay)
	run(Sim.TPS * 25)
	var made := int(s.players[me].res.get("bricks", 0)) - b0
	check(made >= 20, "while staffed it turns clay into bricks (%d bricks)" % made)
	check(clay0 - int(s.players[me].res.clay) >= 40, "using up clay (%d)" % (clay0 - int(s.players[me].res.clay)))
	# out of clay: it waits, and starts again when there's clay
	s.players[me].res.clay = 5
	run(Sim.TPS * 10)
	var b1 := int(s.players[me].res.get("bricks", 0))
	run(Sim.TPS * 10)
	check(int(s.players[me].res.get("bricks", 0)) == b1 and k.get("cwait", false), "out of clay: it waits")
	s.players[me].res.clay = 200
	run(Sim.TPS * 10)
	check(int(s.players[me].res.get("bricks", 0)) > b1, "more clay: it carries on")
	# the worker leaves: production stops
	s.apply_cmd(peer, {"t": "stop", "ids": [v.id]})
	run(Sim.TPS * 8)
	var b2 := int(s.players[me].res.get("bricks", 0))
	run(Sim.TPS * 10)
	check(int(s.players[me].res.get("bricks", 0)) == b2, "with the worker gone it stops")
	# the panel says what's going on
	g.selected = [k.id]
	g.hud._sig = ""
	for i in 4:
		await get_tree().process_frame
	check("worker" in g.hud.info_detail.text.to_lower(), "the panel talks about its worker (%s)" % g.hud.info_detail.text.replace("\n", " | "))

