extends Node
## The screen's loops in Rust (native/bd_sim/src/view.rs: the top bar's head count, the fog of war) and the sync
## checksum (copy.rs checksum_things) must give exactly what the GDScript gives: a game goes on for a while, and
## at each of many moments both are asked, as every player, over several parts of the map, with and without a blizzard.
var passes := 0
var fails := 0


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		if fails < 30:
			print("FAIL: ", what)


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(0.5).timeout
	Settings.values["multi_core"] = false
	Net.single_player("View")
	for i in 3:
		Net.add_ai()
	Net.set_setting("size", "medium")
	Net.set_setting("seed", 77)
	Net.set_setting("bench", "small")
	Net.start_game()
	await get_tree().process_frame
	await get_tree().process_frame
	var g = main.game
	g.set_process(false)
	var s: Sim = g.sim
	if s._n_core == null or not s._n_core.has_method("fog_pass"):
		print("view_native_qa: no native library, nothing to compare: all passed")
		get_tree().quit(0)
		return
	s.players[1]["team"] = 1         # (two on one side: they share what they see)
	s.players[2]["team"] = 1
	var core = s._n_core
	var a := []                      # [player, by GDScript, by Rust]
	for slot in 4:
		var va := Vision.new(s, slot, g.grass_tint)
		var vb := Vision.new(s, slot, g.grass_tint)
		va.nat_ok = false
		a.append([slot, va, vb])
	var was_slot: int = g.my_slot
	var found := {"idle": 0, "on": 0, "cold": 0, "lit": 0, "new": 0}
	for m in 60:
		for i in 7:
			s.step()
		if m == 20:                  # some stop work, some are cold, a few walk off to new ground
			for id in s.active.slice(0, 60):
				if s.ents[id]["k"] == "u":
					s.ents[id]["st"] = "idle"
					s.ents[id]["cold"] = id % 2 == 0
			for id in s.active.filter(func(q): return s.ents[q]["k"] == "u").slice(-40):
				s.ents[id]["x"] = (5 + id % (s.N - 10)) * Sim.M
				s.ents[id]["y"] = (5 + (id * 7) % (s.N - 10)) * Sim.M
			s._build_grid()
		var storm := m >= 30 and m < 40
		var dis: Dictionary = s.disaster
		if storm:
			s.disaster = {"id": "blizzard", "active": true, "season": 0, "start": s.tick, "end": s.tick + 100}
		# the checksum: in the library both ways, and in GDScript
		var c1: int = core.checksum(s)
		check(c1 == core.checksum_by_name(s), "step %d: the checksum, walked and by name" % s.tick)
		s._n_core = null
		check(c1 == s.checksum(), "step %d: the checksum, Rust and GDScript" % s.tick)
		s._n_core = core
		for t in a:
			var va: Vision = t[1]
			var vb: Vision = t[2]
			var tag := "step %d, player %d" % [s.tick, t[0]]
			var before := vb.explored.count(1)
			for v in [va, vb]:
				v._start_pass(false)
				v._run_pass(-1)
			check(va.seen == vb.seen, tag + ": in sight, coarse")
			check(va.explored == vb.explored, tag + ": explored")
			check(va.cell_left == vb.cell_left, tag + ": left to explore")
			found["new"] += vb.explored.count(1) - before
			var x0: int = (m * 13) % (s.N - 20)
			var y0: int = (m * 29) % (s.N - 20)
			for v in [va, vb]:
				v.update_view(x0, y0, x0 + 20 + m, y0 + 30)
			check(va.vis == vb.vis, tag + ": in sight, by the tile")
			check(va.vis_rect == vb.vis_rect, tag + ": the part looked at")
			check(va.fog_bytes == vb.fog_bytes, tag + ": the fog")
			check(va.fog_img.get_data() == vb.fog_img.get_data(), tag + ": the map's fog")
			found["lit"] += vb.vis.count(1)
			g.my_slot = t[0]
			g._mine_at = -1
			if m % 2 == 1:           # (from the game's list of my things, or from everyone)
				g._mine_at = s.tick
				g._mine = s.active.filter(func(q): return s.ents[q]["owner"] == t[0])
			g.hud.nat_census = false
			g.hud._census(s)
			var x: Dictionary = g.hud._cs
			g.hud.nat_census = true
			g.hud._census(s)
			var y: Dictionary = g.hud._cs
			check(str(x) == str(y), "%s: the head count: %s / %s" % [tag, x, y])
			found["idle"] += x.idle.size()
			found["on"] += x.on.size()
			found["cold"] += int(x.cold)
		s.disaster = dis
	g.my_slot = was_slot
	for w in found:
		check(found[w] > 0, "there was something to compare: %s (%d)" % [w, found[w]])
	print("view_native_qa: %d passed, %d failed (met: %s)" % [passes, fails, found])
	print("ALL PASSED" if fails == 0 else "FAILED")
	get_tree().quit(1 if fails > 0 else 0)
