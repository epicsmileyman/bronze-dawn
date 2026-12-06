extends "res://tests/kit.gd"
## Construction (CON-1..5). PART=<n> runs one part only. OUT=<prefix> saves pictures.

var peer := 0


func _ready() -> void:
	await start()
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	give({"wood": 5000, "clay": 5000, "stone": 5000, "food": 5000, "bricks": 5000, "metal": 5000})
	var part := OS.get_environment("PART")
	if part == "" or part == "1":
		await con1()
	finish("construction_qa")


## CON-1: a building site doesn't clear the fog; a finished building does.
func con1() -> void:
	var st := start_tile()
	g.vision.reveal_all = false
	# somewhere still in the fog, on open land
	var spot := Vector2i(-1, -1)
	for r in range(26, 60):
		for k in 64:
			var a := TAU * k / 64.0
			var t := st + Vector2i(int(cos(a) * r), int(sin(a) * r))
			if s.inb(t.x - 4, t.y - 4) and s.inb(t.x + 6, t.y + 6) and s.area_free(t.x - 1, t.y - 1, 4) \
					and not g.vision.is_explored(t.x, t.y) and not g.vision.is_explored(t.x + 3, t.y + 3):
				spot = t
				break
		if spot.x >= 0:
			break
	check(spot.x >= 0, "found fogged ground to build on")
	var v := unit("villager", 0, 1)
	s.apply_cmd(peer, {"t": "build", "ids": [v.id], "b": "house", "x": spot.x, "y": spot.y})
	var site := s.ent(s.occ[s.idx(spot.x, spot.y)])
	check(not site.is_empty() and not site.done, "a house site placed in the fog")
	v.st = "idle"       # (nobody walks there: only the site itself could clear the fog)
	v.path = []
	for i in 12:
		g.vision.update(0.2)
		await get_tree().process_frame
	check(not g.vision.is_explored(spot.x + 1, spot.y + 1) and not g.vision.is_explored(spot.x + 3, spot.y + 1),
		"the site leaves the fog where it is")
	site.done = true
	site.hp = s.max_hp(site)
	s.recompute(me)
	for i in 12:
		g.vision.update(0.2)
		await get_tree().process_frame
	check(g.vision.is_explored(spot.x + 1, spot.y + 1) and g.vision.is_explored(spot.x + 4, spot.y + 1), "once finished, the house sees around it")
	g.vision.reveal_all = true
