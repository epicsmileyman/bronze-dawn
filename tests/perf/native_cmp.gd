extends Node
## The same game played twice in step, once on the native (Rust) simulation and once on the GDScript one
## (native/README.md), compared as they go: they must be the same game, to the last field.
##
##   godot --headless --path . res://tests/perf/native_cmp.tscn
##   SCENES=battle,large,extreme   which games, as tests/perf/step_ref (default battle)
##   STEPS=n         steps (default 300)
##   EVERY=n         compare every n steps (default 10): the checksum, the random numbers, and every unit,
##                   building, resource and player field by field, with the order of their fields
##   NATIVE=...      what the native side runs: "all" (default) or names ("economy,movement")
##   STATS=1         with LOOP=1: how often each job took its quick way in Rust (a step's average)
##   LOOP=1          the native side also runs the step's loop over the units in Rust (src/step.rs)
## Prints "NATIVE_CMP OK" or, at the first difference, which entity and which field (exit code 1).
## With no native library loaded (or nothing ported in it) the two are the same code: it says so, and passes.

const SEED := 20261209
const LEVEL := {"battle": "small", "large": "large", "extreme": "extreme"}
const WITH_BATTLE := {"battle": true, "large": true, "extreme": false}


func _ready() -> void:
	var scenes := OS.get_environment("SCENES") if OS.get_environment("SCENES") != "" else "battle"
	var bad := false
	for sc in scenes.split(",", false):
		if LEVEL.has(sc) and not _run(sc):
			bad = true
	if not Sim.nat_missing.is_empty():
		print("native_cmp: NATIVE MISSING %s" % str(Sim.nat_missing))
		bad = true
	print("NATIVE_CMP %s" % ("FAIL" if bad else "OK"))
	get_tree().quit(1 if bad else 0)


func _make(sc: String, native: String) -> Array:
	var lv := Benchmark.level_of(LEVEL[sc])
	var civs: Array = Mods.data["civs"].keys()
	var plist := []
	for i in int(lv["players"]):
		plist.append({"peer": -(i + 1), "name": "AI %d" % (i + 1), "civ": civs[i % civs.size()]})
	Sim.nat_want = native
	Sim.nat_loop_want = OS.get_environment("LOOP") if native != "off" else "0"
	var s := Sim.new(Mods.data, plist, SEED, {"size": lv["size"], "pop_limit": "1000", "disasters": "off"})
	Sim.nat_want = ""
	Sim.nat_loop_want = ""
	Benchmark.fill(s, lv["id"])
	if WITH_BATTLE[sc]:
		var mid := Vector2i(s.N / 2, s.N / 2)
		for p in s.players:
			var dir := (Vector2(s.start_tiles[p["slot"]]) - Vector2(mid)).normalized()
			var at := mid + Vector2i(dir * 5.0)
			for k in Benchmark.BATTLE_EACH:
				var t := s.nearest_free(at + Vector2i(k % 12 - 6, k / 12 - 6), 30)
				s.spawn_unit(p["slot"], ["spearman", "archer", "axeman", "slinger"][k % 4], t.x, t.y)
		s._update_pop()
	var ais := []
	for p in plist:
		ais.append(SimpleAI.new(s.peer_slot[p["peer"]], p["peer"], "normal"))
	return [s, ais]


func _advance(s: Sim, ais: Array) -> int:
	var t := s.tick + 1
	for ai in ais:
		if (t + ai.slot) % ai.every == 5 % ai.every:
			for c in ai.think(s):
				s.apply_cmd(ai.peer, c)
		if (t + ai.slot) % 10 == 7:
			for c in ai.defend(s):
				s.apply_cmd(ai.peer, c)
	var t0 := Time.get_ticks_usec()
	s.step()
	return Time.get_ticks_usec() - t0


func _run(sc: String) -> bool:
	var want := OS.get_environment("NATIVE") if OS.get_environment("NATIVE") != "" else "all"
	var a: Array = _make(sc, want)
	var b: Array = _make(sc, "off")
	var sa: Sim = a[0]
	var sb: Sim = b[0]
	var steps := int(OS.get_environment("STEPS")) if OS.get_environment("STEPS") != "" else 300
	var every := int(OS.get_environment("EVERY")) if OS.get_environment("EVERY") != "" else 10
	print("native_cmp %s: %d active; native side runs %s, the other %s; %d steps, compared every %d" % [sc, sa.active.size(), sa.nat_on, sb.nat_on, steps, every])
	if sa.nat_on.is_empty():
		print("native_cmp: NOTE no native system in use (library not loaded, or BD_NATIVE=off): both sides are the GDScript")
	var why := _diff(sa, sb)
	var ua := 0
	var ub := 0
	var n := 0
	while why == "" and n < steps:
		ua += _advance(sa, a[1])
		ub += _advance(sb, b[1])
		n += 1
		if n % every == 0 or n == steps:
			why = _diff(sa, sb)
	if why != "":
		print("native_cmp %s: DIFFERENT at step %d (tick %d): %s" % [sc, n, sa.tick, why])
		return false
	if OS.get_environment("STATS") == "1" and sa._n_core != null:
		var st: Dictionary = sa._n_core.loop_stats()
		for k in st:
			print("    %-14s %8.1f a step" % [k, float(st[k]) / maxi(1, n)])
	print("native_cmp %s: the same game for %d steps (checksum %d); step %.2f ms native, %.2f ms GDScript" % [sc, n, sa.checksum(), ua / 1000.0 / maxi(1, n), ub / 1000.0 / maxi(1, n)])
	return true


## "" if the two games are the same, or the first difference found.
func _diff(a: Sim, b: Sim) -> String:
	if a.rng_state != b.rng_state:
		return "random numbers (rng_state %d, GDScript %d): one side drew more often" % [a.rng_state, b.rng_state]
	if a.order != b.order:
		return "the list of entities (order): %d things, GDScript %d" % [a.order.size(), b.order.size()]
	if a.active != b.active:
		return "the list of units and buildings (active)"
	for id in a.order:
		var d := _diff_dict(a.ents[id], b.ents[id])
		if d != "":
			var e: Dictionary = b.ents[id]
			return "#%d (%s %s, st %s): %s" % [id, e["k"], e["type"], str(e.get("st", "-")), d]
	for i in a.players.size():
		var d := _diff_dict(a.players[i], b.players[i])
		if d != "":
			return "player %d: %s" % [i, d]
	for nm in ["claims", "wear", "roads", "paved", "prices", "disaster", "mil_count", "attackers", "dying", "winner", "next_id", "_beasts", "occ", "ruins", "_grid", "_gmask"]:
		if a.get(nm) != b.get(nm):
			return "sim.%s" % nm
		if a.get(nm) is Dictionary and a.get(nm).keys() != b.get(nm).keys():
			return "sim.%s: same content, another order" % nm
	if a.entity_hashes() != b.entity_hashes():
		return "entity_hashes() (the desync report's fingerprints; nothing compared above differs)"
	if a.checksum() != b.checksum():
		return "checksum %d, GDScript %d (nothing compared above differs)" % [a.checksum(), b.checksum()]
	return ""


func _diff_dict(x: Dictionary, y: Dictionary) -> String:
	if x == y and x.keys() == y.keys():
		return ""
	for k in y:
		if not x.has(k):
			return "field '%s' missing on the native side (GDScript: %s)" % [k, str(y[k]).left(80)]
		if typeof(x[k]) != typeof(y[k]):
			return "field '%s' is another type: %s, GDScript %s" % [k, type_string(typeof(x[k])), type_string(typeof(y[k]))]
		if x[k] is Dictionary and y[k] is Dictionary:
			var d := _diff_dict(x[k], y[k])
			if d != "":
				return "%s.%s" % [k, d]
		elif x[k] != y[k]:
			return "field '%s': %s, GDScript %s" % [k, str(x[k]).left(80), str(y[k]).left(80)]
	for k in x:
		if not y.has(k):
			return "field '%s' only on the native side (%s)" % [k, str(x[k]).left(80)]
	return "the same fields in another order: %s, GDScript %s" % [str(x.keys()).left(120), str(y.keys()).left(120)]
