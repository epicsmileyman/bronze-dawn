extends Node
## What the GDScript <-> Rust boundary costs on this PC (native/README.md): the same small functions
## called a few hundred thousand times in GDScript and through the native library.
##   godot --headless --path . res://tests/perf/native_bench.tscn


func _ready() -> void:
	var lv := Benchmark.level_of("small")
	var civs: Array = Mods.data["civs"].keys()
	var plist := []
	for i in int(lv["players"]):
		plist.append({"peer": -(i + 1), "name": "AI %d" % (i + 1), "civ": civs[i % civs.size()]})
	Sim.nat_want = "off"
	var s := Sim.new(Mods.data, plist, 20261209, {"size": lv["size"], "pop_limit": "1000", "disasters": "off"})
	Sim.nat_want = ""
	Benchmark.fill(s, lv["id"])
	if not ClassDB.class_exists(&"BdCore"):
		print("native_bench: no native library loaded")
		get_tree().quit(1)
		return
	var core = ClassDB.instantiate(&"BdCore")
	var units := []
	var builds := []
	for id in s.active:
		(units if s.ents[id]["k"] == "u" else builds).append(s.ents[id])
	var n := 300000
	var nu := units.size()
	var nb := builds.size()
	var acc := 0
	var t0 := Time.get_ticks_usec()
	for i in n:
		acc += s.dist_to(units[i % nu], builds[i % nb])
	var t1 := Time.get_ticks_usec()
	var acc2 := 0
	for i in n:
		acc2 += core.dist_to(s, units[i % nu], builds[i % nb])
	var t2 := Time.get_ticks_usec()
	for i in n:
		acc += core.abi()
	var t3 := Time.get_ticks_usec()
	var f := 0.0
	for i in n:
		f += s.stat(units[i % nu], "speed", 1)
	var t4 := Time.get_ticks_usec()
	var f2 := 0.0
	for i in n:
		f2 += core.stat(s, units[i % nu], "speed", 1)
	var t5 := Time.get_ticks_usec()
	for i in n:
		pass
	var t6 := Time.get_ticks_usec()
	var loop := (t6 - t5) * 1000.0 / n
	print("native_bench (ns a call; the empty loop, %.0f ns, taken off):" % loop)
	print("  an empty native call (GDScript -> Rust -> back)   %5.0f" % ((t3 - t2) * 1000.0 / n - loop))
	print("  dist_to(unit, building)   GDScript %5.0f   native %5.0f   %s" % [(t1 - t0) * 1000.0 / n - loop, (t2 - t1) * 1000.0 / n - loop, "same" if acc2 * 1 == acc - n * core.abi() else "DIFFERENT RESULTS"])
	print("  stat(unit, \"speed\")       GDScript %5.0f   native %5.0f   %s" % [(t4 - t3) * 1000.0 / n - loop, (t5 - t4) * 1000.0 / n - loop, "same" if f == f2 else "DIFFERENT RESULTS"])
	var c0 := Time.get_ticks_usec()
	var ck_gd := 0
	for i in 20:
		ck_gd = s.checksum()            # (this Sim was made with native off)
	var c1 := Time.get_ticks_usec()
	var ck_n := 0
	for i in 20:
		ck_n = core.checksum(s)
	var c2 := Time.get_ticks_usec()
	print("  checksum() of %d things  GDScript %5.0f us   native %5.0f us   %s" % [s.order.size(), (c1 - c0) / 20.0, (c2 - c1) / 20.0, "same" if ck_gd == ck_n else "DIFFERENT RESULTS"])
	get_tree().quit(0)
