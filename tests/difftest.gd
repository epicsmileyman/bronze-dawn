extends Node
func _ready() -> void:
	var pairs := [["normal", "easy"], ["easy", "normal"]] if OS.get_environment("QUICK") != "" else [["hard", "easy"], ["easy", "hard"], ["normal", "easy"], ["easy", "normal"], ["hard", "normal"], ["normal", "hard"]]
	for pair in pairs:
		var plist := [{"peer": -1, "name": pair[0], "civ": ""}, {"peer": -2, "name": pair[1], "civ": ""}]
		var s := Sim.new(Mods.data, plist, 321, {"map": "plains", "size": "medium", "resources": "normal"})
		var ais := [SimpleAI.new(0, -1, pair[0]), SimpleAI.new(1, -2, pair[1])]
		while s.tick < 12000 and s.winner == -2:
			var t := s.tick + 1
			for ai in ais:
				if (t + ai.slot) % ai.every == 5 % ai.every:
					for c in ai.think(s):
						s.apply_cmd(ai.peer, c)
				if (t + ai.slot) % 10 == 7:
					for c in ai.defend(s):
						s.apply_cmd(ai.peer, c)
			s.step()
		var w: String = "nobody yet" if s.winner < 0 else s.players[s.winner].name
		var pops := s.players.map(func(p): return "%s pop %d civ %s" % [p.name, p.pop, p.civ])
		print("%s vs %s -> winner: %s at %d min  (%s)" % [pair[0], pair[1], w, s.tick / 600, pops])
	get_tree().quit()
