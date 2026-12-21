extends Node
## Routes worked out ahead on several cores (scripts/sim/sim_move.gd: _pf_ahead) must give the very
## same game as every route searched for in its turn on one core: the same fixed-seed game (the
## benchmark's Small level, computer players) is played with path_threads = 1 (none ahead), 2 and 5
## (more than this PC may have cores: the lots are then just taken in turn), and the checksums are
## compared every 5 steps. The games with cores ahead must also really have used routes made ahead
## (pf_hits), and one of them throws its cores' own route grids away mid-game (they are made again).
##   godot --headless --path . res://tests/suite/path_qa.tscn      TICKS=300 by default
const SEED := 20261221


func _make(threads: int) -> Array:
	var lv := Benchmark.level_of("small")
	var civs: Array = Mods.data["civs"].keys()
	var plist := []
	for i in int(lv["players"]):
		plist.append({"peer": -(i + 1), "name": "AI %d" % (i + 1), "civ": civs[i % civs.size()]})
	var s := Sim.new(Mods.data, plist, SEED, {"size": lv["size"], "pop_limit": "1000", "disasters": "off"})
	Benchmark.fill(s, lv["id"])
	s.path_threads = threads
	var ais := []
	for p in plist:
		ais.append(SimpleAI.new(s.peer_slot[p["peer"]], p["peer"], "normal"))
	return [s, ais]


func _step(g: Array) -> void:
	var s: Sim = g[0]
	var t := s.tick + 1
	for ai in g[1]:
		if (t + ai.slot) % ai.every == 5 % ai.every:
			for c in ai.think(s):
				s.apply_cmd(ai.peer, c)
		if (t + ai.slot) % 10 == 7:
			for c in ai.defend(s):
				s.apply_cmd(ai.peer, c)
	s.step()


func _ready() -> void:
	var ticks := 300
	if OS.get_environment("TICKS") != "":
		ticks = int(OS.get_environment("TICKS"))
	var games := [_make(1), _make(2), _make(5)]
	var bad := -1
	for i in ticks:
		for g in games:
			_step(g)
		if i == ticks / 2:
			games[2][0]._pf_drop()
		if (i + 1) % 5 == 0:
			var want: int = games[0][0].checksum()
			if games[1][0].checksum() != want or games[2][0].checksum() != want:
				bad = i + 1
				break
	var a: Sim = games[0][0]
	var b: Sim = games[1][0]
	var c: Sim = games[2][0]
	var units := a.active.filter(func(id): return a.ents[id].k == "u").size()
	print("  %d ticks, %d units; routes made ahead / used: 1 core %d / %d, 2 cores %d / %d, 5 cores %d / %d; checksum %d" % [
		a.tick, units, a.pf_made, a.pf_hits, b.pf_made, b.pf_hits, c.pf_made, c.pf_hits, a.checksum()])
	if bad >= 0:
		print("FAIL: the games differ at tick %d" % bad)
		get_tree().quit(1)
		return
	if a.pf_made != 0 or b.pf_hits < 50 or c.pf_hits < 50:
		print("FAIL: routes made ahead were not used (or were made with path_threads = 1)")
		get_tree().quit(1)
		return
	print("path_qa: all passed (routes worked out ahead on 2 and on 5 cores: the same game as on 1)")
	get_tree().quit()
