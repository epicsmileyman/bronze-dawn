extends Node
## A step of the game worked through in pieces (Sim.step_begin / step_units / step_finish, how a heavy
## step is spread over several frames) must give exactly the same game as doing it in one go:
## two games with 4 computer players from the same seed, one stepped whole and one in slices of a few
## units at a time, compared by checksum every 50 ticks for 4 minutes of play.
func _game() -> Array:
	var plist := []
	for i in 4:
		plist.append({"peer": -(i + 1), "name": "AI%d" % i, "civ": ""})
	var s := Sim.new(Mods.data, plist, 4711, {"map": "river", "size": "medium", "resources": "rich"})
	var ais := []
	for i in 4:
		ais.append(SimpleAI.new(i, -(i + 1), "hard"))
	return [s, ais]


func _cmds(s: Sim, ais: Array) -> void:
	var t := s.tick + 1
	for ai in ais:
		if (t + ai.slot) % ai.every == 5 % ai.every:
			for c in ai.think(s):
				s.apply_cmd(ai.peer, c)
		if (t + ai.slot) % 10 == 7:
			for c in ai.defend(s):
				s.apply_cmd(ai.peer, c)


func _ready() -> void:
	var a := _game()
	var b := _game()
	var sa: Sim = a[0]
	var sb: Sim = b[0]
	var bad := -1
	var slices := 0
	for k in 2400:
		_cmds(sa, a[1])
		sa.step()
		_cmds(sb, b[1])
		sb.step_begin()
		# (a deadline already past: it stops at every check, 32 units at a time)
		while not sb.step_units(1):
			slices += 1
		sb.step_finish()
		if sa.tick % 50 == 0 and sa.checksum() != sb.checksum():
			bad = sa.tick
			break
	var units := sa.active.filter(func(id): return sa.ents[id].k == "u").size()
	print("  %d ticks, %d units at the end, %d slices" % [sa.tick, units, slices])
	if bad >= 0 or slices < 2400 or sa.stepping or sb.stepping:
		print("FAIL: sliced and whole steps differ at tick %d (slices %d)" % [bad, slices])
		get_tree().quit(1)
		return
	print("slice_qa: all passed (a step in slices is the same game as a step in one go)")
	get_tree().quit()
