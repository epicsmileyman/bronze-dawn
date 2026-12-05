extends Node
func _ready() -> void:
	for pair in [["hard", "normal"], ["normal", "easy"], ["hard", "easy"]]:
		var wins := {pair[0]: 0, pair[1]: 0, "none": 0}
		var k := 0
		for m in ["river", "plains", "desert", "lakes"]:
			for flip in [false, true]:
				k += 1
				var a: String = pair[1] if flip else pair[0]
				var b: String = pair[0] if flip else pair[1]
				var plist := [{"peer": -1, "name": a, "civ": ""}, {"peer": -2, "name": b, "civ": ""}]
				var s := Sim.new(Mods.data, plist, 500 + k * 37, {"map": m, "size": "medium", "resources": "normal"})
				var ais := [SimpleAI.new(0, -1, a), SimpleAI.new(1, -2, b)]
				while s.tick < 12000 and s.winner == -2:
					var t := s.tick + 1
					for ai in ais:
						if (t + ai.slot) % ai.every == 5 % ai.every:
							for c in ai.think(s):
								s.apply_cmd(ai.peer, c)
					s.step()
				if s.winner >= 0:
					wins[s.players[s.winner].name] += 1
				else:
					# no winner after 20 min: whoever has more population is ahead
					var pa: int = s.players[0].pop
					var pb: int = s.players[1].pop
					wins[a if pa > pb * 1.3 else (b if pb > pa * 1.3 else "none")] += 1
		print("%s vs %s over 8 games: %s" % [pair[0], pair[1], wins])
	get_tree().quit()
