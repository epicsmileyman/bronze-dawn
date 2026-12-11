class_name CoreProbe
extends RefCounted
## A measuring stick for the multi-core option: the same fixed piece of game-like work, timed on the
## main core, on a second core, and on both at once; and (on Windows) on every core of the PC in
## turn, which shows which cores are the fast ones.
##   BronzeDawn.exe -- --core-probe [--bench-out=<file>]
## --affinity=fast (with a benchmark) keeps the game on the fast cores only, for a comparison.

const RUNS := 5


## Game-like work with nothing made or thrown away: reading and writing fields of a set of things.
static func work(n: int) -> int:
	var things: Array = []
	for i in 64:
		things.append({"x": i * 7, "y": i * 3, "hp": 100, "state": "idle", "t": 0})
	var t0 := Time.get_ticks_usec()
	var sum := 0
	for i in n:
		var e: Dictionary = things[i & 63]
		e.x = (e.x + e.y + i) & 0xffff
		if e.state == "idle" and e.hp > 0:
			e.t += 1
		sum += e.x
	return Time.get_ticks_usec() - t0


## Work that makes and throws away small tables all the time, as the copy for drawing does.
static func alloc(n: int) -> int:
	var t0 := Time.get_ticks_usec()
	var keep: Array = []
	for i in n:
		keep.append({"x": i, "y": i, "hp": 100, "state": "idle", "path": [i, i + 1]})
		if keep.size() >= 256:
			keep = []
	return Time.get_ticks_usec() - t0


static func _many(what: Callable, n: int) -> Array:
	var got: Array = []
	for r in RUNS:
		got.append(what.call(n))
	got.sort()
	return got


static func _fmt(got: Array) -> String:
	return "%6.1f ms (best %5.1f, worst %5.1f)" % [got[got.size() / 2] / 1000.0, got[0] / 1000.0, got[-1] / 1000.0]


static func _on_thread(what: Callable, n: int) -> Thread:
	var th := Thread.new()
	th.start(_many.bind(what, n), Thread.PRIORITY_HIGH)
	return th


static func _set_affinity(mask: int) -> void:
	OS.execute("powershell.exe", PackedStringArray(["-NoProfile", "-NonInteractive", "-Command",
		"(Get-Process -Id %d).ProcessorAffinity = [IntPtr]%d" % [OS.get_process_id(), mask]]))


## The time the fixed work takes on each core of the PC in turn (Windows only; [] elsewhere).
static func core_map(n: int) -> Array:
	var out: Array = []
	if OS.get_name() != "Windows":
		return out
	var cores := mini(OS.get_processor_count(), 62)
	for c in cores:
		_set_affinity(1 << c)
		OS.delay_msec(30)
		var best := 1 << 60
		for r in 3:
			best = mini(best, work(n))
		out.append(best)
	_set_affinity((1 << cores) - 1)
	return out


## The cores within 15% of the fastest one, as a bit mask (0 = could not tell).
static func fast_mask(map: Array) -> int:
	if map.is_empty():
		return 0
	var best: int = map.min()
	var mask := 0
	for c in map.size():
		if map[c] <= best * 1.15:
			mask |= 1 << c
	return mask


static func pin_fast() -> String:
	var map := core_map(400000)
	var mask := fast_mask(map)
	if mask == 0:
		return "could not tell the cores apart"
	_set_affinity(mask)
	return "kept to the fast cores, mask %x of %d cores" % [mask, map.size()]


static func _both(what: Callable, n: int) -> String:
	var th := _on_thread(what, n)
	var mine := _many(what, n)
	var theirs: Array = th.wait_to_finish()
	return "main %s   second %s" % [_fmt(mine), _fmt(theirs)]


static func _section(n_work: int, n_alloc: int) -> String:
	var s := ""
	s += "  plain work   main core alone:    %s\n" % _fmt(_many(work, n_work))
	s += "  plain work   second core alone:  %s\n" % _fmt(_on_thread(work, n_work).wait_to_finish())
	s += "  plain work   both at once:       %s\n" % _both(work, n_work)
	s += "  making tables   main core alone:    %s\n" % _fmt(_many(alloc, n_alloc))
	s += "  making tables   second core alone:  %s\n" % _fmt(_on_thread(alloc, n_alloc).wait_to_finish())
	s += "  making tables   both at once:       %s\n" % _both(alloc, n_alloc)
	var th := _on_thread(alloc, n_alloc)
	var w := _many(work, n_work)
	th.wait_to_finish()
	s += "  plain work on main while the second core makes tables:  %s\n" % _fmt(w)
	th = _on_thread(work, n_work)
	_many(alloc, n_alloc)
	s += "  plain work on the second core while main makes tables:  %s\n" % _fmt(th.wait_to_finish())
	return s


# --- small pieces of script, each timed on one core and then on two at once ---------------------
const N := 600000
static func _mk() -> Array:
	var things: Array = []
	for i in 64:
		things.append({"x": i * 7, "y": i * 3, "hp": 100, "state": "idle", "t": 0})
	return things
static func m_numbers(_a) -> int:
	var t0 := Time.get_ticks_usec(); var s := 0
	for i in N * 3:
		s = (s + i * 3) & 0xffff
	return Time.get_ticks_usec() - t0
static func m_dot_read(things: Array) -> int:
	var t0 := Time.get_ticks_usec(); var s := 0
	for i in N:
		var e: Dictionary = things[i & 63]
		s += e.x + e.y
	return Time.get_ticks_usec() - t0
static func m_index_read(things: Array) -> int:
	var t0 := Time.get_ticks_usec(); var s := 0
	for i in N:
		var e: Dictionary = things[i & 63]
		s += e["x"] + e["y"]
	return Time.get_ticks_usec() - t0
static func m_dot_write(things: Array) -> int:
	var t0 := Time.get_ticks_usec()
	var e: Dictionary = things[0]
	for i in N:
		e.t = i
	return Time.get_ticks_usec() - t0
static func m_index_write(things: Array) -> int:
	var t0 := Time.get_ticks_usec()
	var e: Dictionary = things[0]
	for i in N:
		e["t"] = i
	return Time.get_ticks_usec() - t0
static func m_word_read(things: Array) -> int:
	var t0 := Time.get_ticks_usec(); var s := 0
	var e: Dictionary = things[0]
	for i in N:
		var st = e["state"]
		s += 1
	return Time.get_ticks_usec() - t0
static func m_get_call(things: Array) -> int:
	var t0 := Time.get_ticks_usec(); var s := 0
	var e: Dictionary = things[0]
	for i in N:
		s += e.get("x", 0)
	return Time.get_ticks_usec() - t0
static func m_copy_table(things: Array) -> int:
	var e: Dictionary = things[0]
	var t0 := Time.get_ticks_usec()
	for i in N / 4:
		var d := e.duplicate()
	return Time.get_ticks_usec() - t0
static func m_copy_number_keys(_a) -> int:
	var e := {1: 5, 2: 6, 3: 100, 4: 7, 5: 0}
	var t0 := Time.get_ticks_usec()
	for i in N / 4:
		var d := e.duplicate()
	return Time.get_ticks_usec() - t0
static func m_make_list(_a) -> int:
	var t0 := Time.get_ticks_usec()
	for i in N / 4:
		var d := [i, i, 100, 0, 0]
	return Time.get_ticks_usec() - t0
static func m_fill_in_place(things: Array) -> int:
	var e: Dictionary = things[0]
	var keys := e.keys()
	var f := e.duplicate()
	var t0 := Time.get_ticks_usec()
	for i in N / 4:
		for k in keys:
			f[k] = e[k]
	return Time.get_ticks_usec() - t0
static func m_call(_a) -> int:
	var t0 := Time.get_ticks_usec(); var s := 0
	for i in N:
		s += _helper(i)
	return Time.get_ticks_usec() - t0
static func _helper(i: int) -> int:
	return i & 3
static func m_vector(_a) -> int:
	var t0 := Time.get_ticks_usec(); var s := 0.0
	var v := Vector2(1, 2)
	for i in N:
		s += v.x + v.y
	return Time.get_ticks_usec() - t0


static func micro() -> String:
	var s := "\nSmall pieces of script: one core alone, then two at once (x = how much slower)\n"
	var me: Script = load("res://scripts/core_probe.gd")
	for name in ["m_numbers", "m_dot_read", "m_index_read", "m_dot_write", "m_index_write", "m_word_read",
			"m_get_call", "m_copy_table", "m_copy_number_keys", "m_make_list", "m_fill_in_place", "m_call", "m_vector"]:
		var c := Callable(me, name)
		var alone := 1 << 60
		var both := 1 << 60
		for r in 3:
			alone = mini(alone, c.call(_mk()))
		for r in 3:
			var th := Thread.new()
			th.start(c.bind(_mk()), Thread.PRIORITY_HIGH)
			var mine: int = c.call(_mk())
			var theirs: int = th.wait_to_finish()
			both = mini(both, (mine + theirs) / 2)
		s += "  %-20s alone %6.1f ms   two at once %6.1f ms   x%.2f\n" % [name.substr(2), alone / 1000.0, both / 1000.0, float(both) / maxf(alone, 1.0)]
	return s


static func report() -> String:
	var n_work := 1500000
	var n_alloc := 300000
	var s := "Bronze Dawn core probe, %s, %d cores\n\n" % [OS.get_processor_name(), OS.get_processor_count()]
	s += "On all cores (Windows chooses):\n" + _section(n_work, n_alloc)
	s += micro()
	var map := core_map(400000)
	if not map.is_empty():
		s += "\nThe same plain work on each core in turn (ms):\n "
		for c in map.size():
			s += " %d:%.1f" % [c, map[c] / 1000.0]
		var mask := fast_mask(map)
		s += "\n  fast cores mask %x\n" % mask
		_set_affinity(mask)
		OS.delay_msec(50)
		s += "\nOn the fast cores only:\n" + _section(n_work, n_alloc)
		s += micro()
		_set_affinity((1 << map.size()) - 1)
	return s
