extends Node
## Counts how often any unit stands on a tile blocked by a building or resource.
func _ready() -> void:
	var plist := [{"peer": -2, "name": "A", "civ": "hittites"}, {"peer": -1, "name": "B", "civ": "egyptians"}]
	var s := Sim.new(Mods.data, plist, 4242)
	var ais := [SimpleAI.new(0, -2), SimpleAI.new(1, -1)]
	var bad := 0
	var samples := 0
	var examples := []
	for t in 6000:
		if (s.tick + 1) % 10 == 5:
			for ai in ais:
				for c in ai.think(s):
					s.apply_cmd(ai.peer, c)
		s.step()
		for id in s.order:
			var e: Dictionary = s.ents[id]
			if e.k != "u":
				continue
			samples += 1
			# check the exact spot plus points slightly toward each side (unit body)
			for off in [Vector2i(0, 0), Vector2i(200, 0), Vector2i(-200, 0), Vector2i(0, 200), Vector2i(0, -200)]:
				var tx: int = (e.x + off.x) / Sim.M
				var ty: int = (e.y + off.y) / Sim.M
				if s.inb(tx, ty) and s.occ[s.idx(tx, ty)] != 0:
					var o: Dictionary = s.ents.get(s.occ[s.idx(tx, ty)], {})
					if o.get("k") == "b":
						bad += 1
						if examples.size() < 8:
							examples.append([s.tick, e.type, e.st, Vector2(e.x, e.y) / 1000.0, o.type, off])
						break
	print("unit samples ", samples, "  inside buildings ", bad)
	for x in examples:
		print("  ", x)
	get_tree().quit()
