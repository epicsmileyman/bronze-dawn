extends Node
## The regression tool for making the game step cheaper: the step must give exactly the same game.
## Builds fixed-seed games straight from the rules (no window, no drawing), every player a computer
## player, steps them by hand and prints the game's checksum every 50 ticks, the average ms a step, the
## computer players' share, and (PROF=1) the game's own per-phase timers.
##
##   godot --headless --path . res://tests/perf/step_ref.tscn
##   SCENES=battle,large,extreme   which games (default battle,large):
##       battle  = the benchmark's Small game (2 players) with its battle in the middle: long, all fighting
##       large   = the benchmark's Large game (8 players, huge map) plus the battle
##       extreme = the benchmark's population-cap game (8 players, ~8,000 units)
##   STEPS=n         steps for every scene (defaults: battle 600, large 300, extreme 200)
##   SAVE=<file>     write the checksum lines to this file (the reference, made from an untouched tree)
##   REF=<file>      compare the checksum lines with this file: prints "REF MATCH" or "REF MISMATCH"
##                   (tests/perf/step_ref_saved.txt: battle 600, large 300, extreme 200 steps, saved before
##                   the round-9 speed-ups; make it again after any change that is MEANT to change the rules)
##                   (exit code 1 on a mismatch)
##   TIMES=<file>   add every step's own time to this file; after several runs,
##                   python3 tests/perf/step_times.py <file> [<file of another version>] gives the ms a step
##                   with each step taken from its quickest run (on a busy PC the plain averages wander)
##   PROF=1          per-phase timers too (the timers themselves cost time: compare like with like)

const SEED := 20261209
const DEFAULT_STEPS := {"battle": 600, "large": 300, "extreme": 200}
const LEVEL := {"battle": "small", "large": "large", "extreme": "extreme"}
const WITH_BATTLE := {"battle": true, "large": true, "extreme": false}


func _ready() -> void:
	var scenes := "battle,large"
	if OS.get_environment("SCENES") != "":
		scenes = OS.get_environment("SCENES")
	var lines: PackedStringArray = []
	for sc in scenes.split(",", false):
		if not LEVEL.has(sc):
			print("step_ref: no scene called ", sc)
			continue
		lines.append_array(_run(sc))
	var bad := false
	var save := OS.get_environment("SAVE")
	if save != "":
		var f := FileAccess.open(save, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
		f.close()
		print("step_ref: %d checksum lines saved to %s" % [lines.size(), save])
	var ref := OS.get_environment("REF")
	if ref != "":
		var want := {}
		for l in FileAccess.get_file_as_string(ref).split("\n", false):
			var parts := l.split(" ", false)
			if parts.size() == 4 and parts[0] == "CK":
				want[parts[1] + " " + parts[2]] = parts[3]
		var n := 0
		for l in lines:
			var parts := l.split(" ", false)
			var key := parts[1] + " " + parts[2]
			if not want.has(key):
				print("step_ref: REF has no line for ", key)
				bad = true
			elif want[key] != parts[3]:
				print("step_ref: DIFFERENT at %s: now %s, reference %s" % [key, parts[3], want[key]])
				bad = true
			else:
				n += 1
		print("REF %s (%d of %d checksum lines the same as %s)" % ["MISMATCH" if bad else "MATCH", n, lines.size(), ref])
	if not Sim.nat_missing.is_empty():
		print("step_ref: NATIVE MISSING %s: BD_NATIVE asked for it and the run was on the GDScript instead: FAIL" % str(Sim.nat_missing))
		bad = true
	get_tree().quit(1 if bad else 0)


func _run(sc: String) -> PackedStringArray:
	var lv := Benchmark.level_of(LEVEL[sc])
	var civs: Array = Mods.data["civs"].keys()
	var plist := []
	for i in int(lv["players"]):
		plist.append({"peer": -(i + 1), "name": "AI %d" % (i + 1), "civ": civs[i % civs.size()]})
	var t_build := Time.get_ticks_msec()
	var s := Sim.new(Mods.data, plist, SEED, {"size": lv["size"], "pop_limit": "1000", "disasters": "off"})
	Benchmark.fill(s, lv["id"])
	if WITH_BATTLE[sc]:
		_battle(s)
	var ais := []
	for p in plist:
		ais.append(SimpleAI.new(s.peer_slot[p["peer"]], p["peer"], "normal"))
	var steps: int = DEFAULT_STEPS[sc]
	if OS.get_environment("STEPS") != "":
		steps = int(OS.get_environment("STEPS"))
	var units := 0
	for id in s.active:
		if s.ents[id]["k"] == "u":
			units += 1
	print("step_ref %s: %d players, map %d, %d units, %d active, built in %d ms; %d steps" % [sc, plist.size(), s.N, units, s.active.size(), Time.get_ticks_msec() - t_build, steps])
	print("step_ref %s: native %s" % [sc, str(s.nat_on)])     # (the systems on the Rust library: native/README.md; [] = all GDScript)
	s.profiling = OS.get_environment("PROF") == "1"
	var out: PackedStringArray = []
	var cpu0 := _cpu_ms()
	var us_ai := 0
	var us_step := 0
	var worst := 0
	var each_step := PackedInt32Array()
	var each_ai := PackedInt32Array()
	for i in steps:
		var t := s.tick + 1
		var t0 := Time.get_ticks_usec()
		# (the computer players exactly as scripts/game/game_net.gd runs them)
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					s.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					s.apply_cmd(ai.peer, c)
		var t1 := Time.get_ticks_usec()
		s.step()
		var t2 := Time.get_ticks_usec()
		us_ai += t1 - t0
		us_step += t2 - t1
		each_ai.append(t1 - t0)
		each_step.append(t2 - t1)
		worst = maxi(worst, t2 - t0)
		if s.tick % 50 == 0:
			var line := "CK %s %d %d" % [sc, s.tick, s.checksum()]
			print(line)
			out.append(line)
	var alive := 0
	var fighting := 0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e["k"] == "u":
			alive += 1
			if e["st"] == "attack":
				fighting += 1
	# (cpu: this process's own processor time, which other programs running beside it don't stretch)
	print("TIME %s: step %.2f ms, computer players %.2f ms, both %.2f ms a step (slowest %.1f ms), cpu %.2f ms a step; %d units at the end, %d fighting, rng %d" % [
		sc, us_step / 1000.0 / steps, us_ai / 1000.0 / steps, (us_step + us_ai) / 1000.0 / steps, worst / 1000.0,
		(_cpu_ms() - cpu0) / float(steps), alive, fighting, s.rng_state])
	# every step's own time, for tests/perf/step_times.py: the same step does the same work in
	# every run, so the quickest of several runs of each step is its cost without the PC's other work
	if OS.get_environment("TIMES") != "":
		var path := OS.get_environment("TIMES")
		var f := FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
		f.seek_end()
		f.store_line("T %s step %s" % [sc, " ".join(Array(each_step).map(func(v): return str(v)))])
		f.store_line("T %s ai %s" % [sc, " ".join(Array(each_ai).map(func(v): return str(v)))])
		f.close()
	if s.profiling:
		var keys: Array = s.prof.keys()
		keys.sort_custom(func(a, c): return s.prof[a][0] > s.prof[c][0])
		for k in keys:
			var v: Array = s.prof[k]
			print("  %-24s %7.2f ms a step  %8.1f calls  %6.1f us each  slowest %5.1f ms" % [k, v[0] / 1000.0 / steps, float(v[1]) / steps, float(v[0]) / maxi(1, v[1]), v[2] / 1000.0])
	return out


## Processor time this process has used so far, in ms (Linux: /proc/self/stat, in 10 ms ticks; 0 elsewhere).
func _cpu_ms() -> int:
	var f := FileAccess.open("/proc/self/stat", FileAccess.READ)
	if f == null:
		return 0
	var parts := f.get_buffer(1024).get_string_from_ascii().get_slice(") ", 1).split(" ")
	if parts.size() < 13:
		return 0
	return (int(parts[11]) + int(parts[12])) * 10


## Soldiers for everyone in the middle of the map (as the benchmark's battle scene: Benchmark._start_battle).
func _battle(s: Sim) -> void:
	var mid := Vector2i(s.N / 2, s.N / 2)
	for p in s.players:
		var dir := (Vector2(s.start_tiles[p["slot"]]) - Vector2(mid)).normalized()
		var at := mid + Vector2i(dir * 5.0)
		for k in Benchmark.BATTLE_EACH:
			var t := s.nearest_free(at + Vector2i(k % 12 - 6, k / 12 - 6), 30)
			s.spawn_unit(p["slot"], ["spearman", "archer", "axeman", "slinger"][k % 4], t.x, t.y)
	s._update_pop()
