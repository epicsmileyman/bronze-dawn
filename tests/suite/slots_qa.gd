extends Node
## Slots (native/bd_sim/src/slots.rs): the library keeps the ADDRESSES of units' hot fields inside their
## Dictionaries. This does everything that can make a field or a unit go away, move or change its kind.
##   1. twins: the same game with slots and without (both in Rust), given the same rough handling, must stay
##      the same game; after every step each address is held against the game (what BD_SLOT_CHECK=1 does).
##   2. broken rules (an erase without _slot_drop, a unit swapped for another...): must be noticed at the
##      start of the next step, before anything is read through an old address, and the game goes on without slots.
##   3. the sources: every erase of a field with a slot, and everything taken out of `ents`, has its drop.
##   godot --headless --path . res://tests/suite/slots_qa.tscn     ROUNDS=n (default 6)  SEED=n
##   ONLY=twins|broken|source   LEVEL=small|large (default small)
## Under valgrind or an AddressSanitizer build of the library this is the test to run: native/README.md.

const FIELDS := ["owner", "x", "y", "hp", "cd", "st", "tgt", "pi", "path", "timer", "carry_n", "face", "act_tick", "spd", "gt",
	"cont", "cont_t", "drop", "mil", "done"]      # (slots.rs F, held against the source below)
var fails := 0
var passes := 0
var rng := RandomNumberGenerator.new()


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	rng.seed = int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 20261222
	var probe = ClassDB.instantiate(&"BdCore") if ClassDB.class_exists(&"BdCore") else null
	if probe == null or not probe.has_method("slot_reset"):
		print("slots_qa: all passed (no native library: no slots)")
		get_tree().quit()
		return
	probe.slots_on(true)
	check(probe.slots_in_use(), "a Dictionary's values stay where they are in this Godot (stays_put)")
	probe = null
	var only := OS.get_environment("ONLY")
	if only in ["", "source"]:
		_sources()
	if only in ["", "broken"]:
		_broken()
	if only in ["", "twins"]:
		_twins()
		_other_core()
		_rematch()
	print("slots_qa: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails else 0)


# ---------------------------------------------------------------- making and stepping
func _make(slots: bool, level: String, data: Dictionary = Mods.data, settings := {}) -> Array:
	var lv := Benchmark.level_of(level if level != "" else "small")
	var plist := []
	for i in int(lv["players"]):
		plist.append({"peer": -(i + 1), "name": "AI %d" % (i + 1), "civ": data["civs"].keys()[i % data["civs"].size()]})
	Sim.nat_want = "all"
	Sim.nat_loop_want = "1"
	Sim.nat_slots_want = "1" if slots else "0"
	var st := {"size": lv["size"], "pop_limit": "1000", "disasters": "off", "slavery": "on"}
	st.merge(settings, true)
	var s := Sim.new(data, plist, 20261209, st)
	Sim.nat_want = ""
	Sim.nat_loop_want = ""
	Sim.nat_slots_want = ""
	if level != "":
		Benchmark.fill(s, level)
	var ais := []
	for p in plist:
		ais.append(SimpleAI.new(s.peer_slot[p["peer"]], p["peer"], "normal"))
	return [s, ais]


func _orders(g: Array) -> void:
	var s: Sim = g[0]
	for ai in g[1]:
		var t := s.tick + 1
		if (t + ai.slot) % ai.every == 5 % ai.every:
			for c in ai.think(s):
				s.apply_cmd(ai.peer, c)
		if (t + ai.slot) % 10 == 7:
			for c in ai.defend(s):
				s.apply_cmd(ai.peer, c)


func _step(g: Array, bits := false) -> void:
	_orders(g)
	var s: Sim = g[0]
	s.step_begin()
	if bits:
		while not s.step_units(Time.get_ticks_usec() + 150):
			_verify(s, "between two parts of a step")
	else:
		s.step_units(0)
	_verify(s, "after the units of")
	s.step_finish()
	_verify(s, "after")
	if s._nat_slots:
		for p in s.players:
			for id in s.buildings_of(p["slot"]):
				_been_in += s.ents[id].get("garrison", []).size()


func _verify(s: Sim, when: String) -> void:
	if s._nat_slots and s._n_core.slots_in_use():
		var why: String = s._n_core.slot_check(s)
		if why != "":
			check(false, "%s step %d: %s" % [when, s.tick, why])


func _same(a: Sim, b: Sim, what: String) -> bool:
	var ok := a.checksum() == b.checksum() and a.rng_state == b.rng_state and a.active == b.active
	if ok and a.entity_hashes() != b.entity_hashes():
		ok = false
	if ok:
		for id in a.active:
			if a.ents[id] != b.ents[id] or a.ents[id].keys() != b.ents[id].keys():
				ok = false
				print("  #%d: %s / %s" % [id, a.ents[id], b.ents[id]])
				break
	check(ok, "%s: with slots and without, the same game (tick %d)" % [what, a.tick])
	return ok


# ---------------------------------------------------------------- 1. the same rough handling
## Units and buildings to be handled, the same in both games.
func _pick(s: Sim, n: int, k: String, where := func(_e): return true) -> Array:
	var all: Array = s.active.filter(func(id): return s.ents[id]["k"] == k and where.call(s.ents[id]))
	var out := []
	for i in mini(n, all.size()):
		var j := rng.randi_range(0, all.size() - 1)
		out.append(all[j])
		all.remove_at(j)
	return out


## What is done to the game between two steps. Each is given the game, the ids chosen and a number.
func _handlings() -> Array:
	return [
		["killed", 12, "u", func(s: Sim, ids: Array, _n: int):
			for id in ids:
				if s.ents.has(id): s.kill(s.ents[id])],
		["killed, then others with the same numbers", 10, "u", func(s: Sim, ids: Array, _n: int):
			for id in ids:
				var e: Dictionary = s.ents[id].duplicate(true)
				s.kill(s.ents[id])
				e["st"] = "idle"
				s.ents[id] = e
				s.order.append(id)
				s.active.append(id)
				s._own_add(e)],
		["buildings gone", 3, "b", func(s: Sim, ids: Array, _n: int):
			for id in ids:
				if s.ents.has(id): s.kill(s.ents[id])],
		["Elite versions and back", 25, "u", func(s: Sim, ids: Array, _n: int):
			for id in ids:
				var e: Dictionary = s.ents[id]
				var t: String = e["type"]
				if s.D["units"].has("elite_" + t):
					s._retype_unit(e, "elite_" + t)
				elif t != "villager":
					s._retype_unit(e, "villager")],
		["made slaves", 10, "u", func(s: Sim, ids: Array, n: int):
			for id in ids:
				s._enslave(s.ents[id], n % s.players.size())],
		["dozens of new fields, some gone again", 30, "u", func(s: Sim, ids: Array, n: int):
			for id in ids:
				var e: Dictionary = s.ents[id]
				for i in 90:
					e["mod_%d_%d" % [n, i]] = i
				for i in 80:
					e.erase("mod_%d_%d" % [n, i])],
		["fields without a slot erased, all sorted", 30, "u", func(s: Sim, ids: Array, _n: int):
			for id in ids:
				var e: Dictionary = s.ents[id]
				for k in ["key", "sk_t", "regen_acc", "wx", "field", "stance"]:
					e.erase(k)
				e.sort()],
		["the drop said first, then fields erased", 30, "u", func(s: Sim, ids: Array, _n: int):
			for id in ids:
				s._slot_drop(id)
				for k in ["spd", "mil", "cont", "cont_t", "gt", "drop"]:
					s.ents[id].erase(k)],
		["the drop said first, then cleared and filled in again", 20, "u", func(s: Sim, ids: Array, n: int):
			for id in ids:
				s._slot_drop(id)
				var e: Dictionary = s.ents[id]
				var was := e.duplicate()
				if n % 2 == 0:
					e.clear()
					e.merge(was)
				else:
					e.assign(was)],
		["the drop said first, then another Dictionary in its place", 20, "u", func(s: Sim, ids: Array, _n: int):
			for id in ids:
				s._slot_drop(id)
				s.ents[id] = s.ents[id].duplicate(true)],
		["merged over (same places)", 20, "u", func(s: Sim, ids: Array, _n: int):
			for id in ids:
				s.ents[id].merge(s.ents[id].duplicate(true), true)],
		["numbers of another kind", 30, "u", func(s: Sim, ids: Array, n: int):
			_other_kinds(s, ids, n)],
		["the same words from elsewhere", 30, "u", func(s: Sim, ids: Array, n: int):
			for i in ids.size():
				var e: Dictionary = s.ents[ids[i]]
				var w: String = e["st"]
				if (i + n) % 2 == 0:
					e["st"] = "".join(Array(w.split("")))       # (a String of its own, with another address)
				elif w == "idle":
					e["st"] = StringName(w)],
		["words made and dropped by the hundred", 20, "u", func(s: Sim, ids: Array, n: int):
			for i in 400:
				s.ents[ids[i % ids.size()]]["st"] = "nonsense %d %d" % [n, i]
				if i % 40 == 0:
					s.step_begin(); s.step_units(0); s.step_finish()
			for id in ids:
				if s.ents.has(id):
					s.ents[id]["st"] = "idle"],
		["routes of another kind", 20, "u", func(s: Sim, ids: Array, n: int):
			for i in ids.size():
				var e: Dictionary = s.ents[ids[i]]
				var here := Vector2i(e["x"] / Sim.M, e["y"] / Sim.M)
				if (i + n) % 2 == 0:
					e["path"] = []
				else:
					e["path"] = [here] as Array[Vector2i]
				e["pi"] = 0],
		["orders", 40, "u", func(s: Sim, ids: Array, n: int):
			for p in s.players:
				var mine: Array = ids.filter(func(id): return s.ents[id]["owner"] == p["slot"])
				s.apply_cmd(p["peer"], {"t": "move", "ids": mine, "x": (n * 7) % s.N, "y": (n * 13) % s.N})],
		["into towers", 40, "u", func(s: Sim, _ids: Array, _n: int):
			_towers(s, true)],
		["out of towers", 1, "u", func(s: Sim, _ids: Array, _n: int):
			_towers(s, false)],
		["newcomers", 1, "u", func(s: Sim, _ids: Array, n: int):
			for p in s.players:
				for i in 15:
					var t := s.nearest_free(s.start_tiles[p["slot"]] + Vector2i(i % 6 - 3, i / 6 + 4), 30)
					var e := s.spawn_unit(p["slot"], ["spearman", "archer", "villager"][(i + n) % 3], t.x, t.y)
					if i % 5 == 0:
						s.kill(e)],
	]


func _other_kinds(s: Sim, ids: Array, n: int) -> void:
	for i in ids.size():
		var e: Dictionary = s.ents[ids[i]]
		match (i + n) % 8:
			0: e["hp"] = float(e["hp"])
			1: e["spd"] = null
			2: e["spd"] = 61.5
			3: e["cont"] = null
			4:
				e["act_tick"] = "a text where a number was"       # (looked at, but not stepped with: nothing takes a text for a number)
				_verify(s, "a text where a number was,")
				e["act_tick"] = 5
			5: e["gt"] = 9.0
			6: e["timer"] = float(e["timer"])
			7: e["cont_t"] = false


func _towers(s: Sim, go_in: bool) -> void:
	for p in s.players:
		var tower = null
		for id in s.buildings_of(p["slot"]):
			if s.can_garrison(p["slot"], s.ents[id]):
				tower = s.ents[id]
				break
		if tower == null:
			for bt in s.D["buildings"]:
				if s.D["buildings"][bt].has("garrison") and not s.D["buildings"][bt].get("wall", false):
					var sp := Benchmark._free_spot(s, s.start_tiles[p["slot"]], int(s.D["buildings"][bt].get("size", 1)))
					if sp.x >= 0:
						tower = s.spawn_building(p["slot"], bt, sp.x, sp.y, true)
						break
		if tower == null or tower.is_empty():
			continue
		if go_in:
			var fit: Array = s.owned_active(p["slot"]).filter(func(id): return s.ents[id]["k"] == "u" and s.unit_fits(tower, s.ents[id])).slice(0, 8)
			# (at its door, so that they are in within a step or two)
			for id in fit:
				var t := s.nearest_free(Vector2i(tower["tx"], tower["ty"]) + Vector2i(-1, -1), 8)
				s.ents[id]["x"] = t.x * Sim.M + Sim.M / 2
				s.ents[id]["y"] = t.y * Sim.M + Sim.M / 2
			s.apply_cmd(p["peer"], {"t": "garrison", "ids": fit, "tgt": tower["id"]})
		else:
			for u in tower.get("garrison", []):       # (one inside has no row; its fields may go)
				if s.D["units"].has("elite_" + u["type"]):
					s._retype_unit(u, "elite_" + u["type"])
			s.apply_cmd(p["peer"], {"t": "ungarrison", "b": tower["id"]})

var _been_in := 0


func _twins() -> void:
	var level := OS.get_environment("LEVEL") if OS.get_environment("LEVEL") != "" else "small"
	# (a mod's units and fields: another unit type, and definitions of its own)
	var data: Dictionary = Mods.data.duplicate(true)
	data["units"]["mod_giant"] = data["units"]["spearman"].duplicate(true)
	data["units"]["mod_giant"]["attack"] = 40
	var a := _make(true, level, data)
	var b := _make(false, level, data)
	var sa: Sim = a[0]
	var sb: Sim = b[0]
	check("slots" in sa.nat_on and not "slots" in sb.nat_on, "one game with slots, one without")
	for s: Sim in [sa, sb]:
		for p in s.players:
			for i in 12:
				var t := s.nearest_free(Vector2i(s.N / 2 + i, s.N / 2 + int(p["slot"]) * 3), 30)
				var e := s.spawn_unit(p["slot"], "mod_giant", t.x, t.y)
				e["my_mod_field"] = {"anything": [1, 2, 3]}
	var rounds := int(OS.get_environment("ROUNDS")) if OS.get_environment("ROUNDS") != "" else 6
	var n := 0
	for r in rounds:
		for h in _handlings():
			n += 1
			var ids := _pick(sa, h[1], h[2])
			h[3].call(sa, ids, n)
			h[3].call(sb, ids, n)
			_verify(sa, "\"%s\" before" % h[0])
			for i in 3 + n % 4:
				_step(a, n % 3 == 0)
				_step(b)
				if n % 5 == 0:
					# (copies for drawing taken in between, on several cores: they share nothing with the game)
					sa.snapshot(2, false)
			if not _same(sa, sb, h[0]):
				return
	# a player's end: everyone runs wild
	for s: Sim in [sa, sb]:
		s._go_awol(1)
	for i in 30:
		_step(a)
		_step(b)
	_same(sa, sb, "a player gone wild")
	# the whole table of things replaced: the rows are of another one, and made again
	sa.ents = sa.ents.duplicate()
	sb.ents = sb.ents.duplicate()
	for i in 5:
		_step(a)
		_step(b)
	_same(sa, sb, "another `ents`")
	check(sa._n_core.slots_in_use(), "slots still in use at the end (no guard had to switch them off)")
	check(_been_in > 0, "someone had been inside a tower")
	# the profiler's way through the step (the GDScript loop), and back
	for s: Sim in [sa, sb]:
		s.profiling = true
	for i in 8:
		_step(a)
		_step(b)
	for s: Sim in [sa, sb]:
		s.profiling = false
	for i in 8:
		_step(a)
		_step(b)
	_same(sa, sb, "the profiler on and off")


## Stepped on another core while this one reads the copy for drawing, as the multi-core option does.
func _other_core() -> void:
	var a := _make(true, "small")
	var b := _make(false, "small")
	var c := _make(true, "small")           # (a third game with slots, stepped at the same moment on this core)
	var real: Sim = a[0]
	var front := real.make_front()
	for i in 60:
		var th := Thread.new()
		th.start(func(): _step(a); return real.snapshot(1, true))
		_step(c)
		var seen := 0
		for id in front.active:
			seen += int(front.ents[id]["hp"]) + int(front.ents[id].get("x", 0))
		var snap: Dictionary = th.wait_to_finish()
		front.adopt(snap)
		_step(b)
	_same(real, b[0], "stepped on another core")
	_same(c[0], b[0], "two games with slots at once")
	check(front.checksum() == real.checksum(), "the copy for drawing is that game")
	check(real._n_core.slots_in_use() and c[0]._n_core.slots_in_use(), "slots still in use on both")


## A match left and another begun, again and again: nothing kept, nothing of the old one seen in the new.
func _rematch() -> void:
	var sums := {}
	var gone: Array = []
	for i in 4:
		var g := _make(true, "small")
		for k in 40:
			_step(g)
		sums[(g[0] as Sim).checksum()] = true
		gone.append(weakref(g[0]))
		gone.append(weakref((g[0] as Sim)._n_core))
		g.clear()
	check(sums.size() == 1, "the same match four times over")
	check(gone.all(func(w): return w.get_ref() == null), "a match that is over is let go of, with its library objects")


# ---------------------------------------------------------------- 2. rules broken
func _broken() -> void:
	var unit := func(s: Sim) -> Dictionary:
		for id in s.active:
			if s.ents[id]["k"] == "u" and s.ents[id]["st"] == "move" and s.ents[id].has("spd"):
				return s.ents[id]
		return {}
	var ways := {
		"a field with a slot erased": func(s: Sim): unit.call(s).erase("spd"),
		"a field erased and made again": func(s: Sim):
			var e: Dictionary = unit.call(s)
			var held := []
			var v = e["spd"]
			e.erase("spd")
			for i in 50:
				held.append({"x": i})      # (somebody else gets the memory)
			e["spd"] = v,
		"a unit cleared and filled in": func(s: Sim):
			var e: Dictionary = unit.call(s)
			var was := e.duplicate()
			e.clear()
			e.merge(was),
		"a unit assigned to": func(s: Sim):
			var e: Dictionary = unit.call(s)
			e.assign(e.duplicate()),
		"a unit swapped for a copy": func(s: Sim):
			var e: Dictionary = unit.call(s)
			s.ents[e["id"]] = e.duplicate(true),
		"a unit taken out without a word": func(s: Sim):
			var e: Dictionary = unit.call(s)
			s.ents.erase(e["id"])
			s.order.erase(e["id"])
			s.active.erase(e["id"]),
	}
	for what in ways:
		var a := _make(true, "")
		var b := _make(false, "")
		a[0]._slot_check = false        # (BD_SLOT_CHECK=1 would call the rule broken on purpose a FAIL)
		for g in [a, b]:
			for p in g[0].players:
				var ids := []
				for i in 10:
					var t: Vector2i = g[0].nearest_free(g[0].start_tiles[p["slot"]] + Vector2i(i, 5), 30)
					ids.append(g[0].spawn_unit(p["slot"], "spearman", t.x, t.y)["id"])
				g[0].apply_cmd(p["peer"], {"t": "move", "ids": ids, "x": g[0].N / 2, "y": g[0].N / 2})
			for i in 6:
				_step(g)
		check(a[0]._n_core.slot_check(a[0]) == "" and a[0]._n_core.slots_in_use(), "%s: all well before" % what)
		ways[what].call(a[0])
		ways[what].call(b[0])
		var why: String = a[0]._n_core.slot_check(a[0])
		check(why != "", "%s: the check sees it" % what)
		for i in 20:
			_step(a)
			_step(b)
		check(not a[0]._n_core.slots_in_use(), "%s: the next step's guard switched slots off" % what)
		_same(a[0], b[0], what)


# ---------------------------------------------------------------- 3. the sources
func _sources() -> void:
	if not FileAccess.file_exists("res://native/bd_sim/src/slots.rs") or not FileAccess.file_exists("res://scripts/sim/sim.gd"):
		print("slots_qa: no sources here (an exported game): not read")
		return
	var src := FileAccess.get_file_as_string("res://native/bd_sim/src/slots.rs")
	var inside := src.substr(src.find("pub fn name(f: F)"))
	inside = inside.substr(0, inside.find("\n}\n"))
	var names := []
	for m in _all('key!\\("(\\w+)"\\)', inside):
		names.append(m.get_string(1))
	check(names == FIELDS, "the fields with a slot are those this test knows: %s" % [names])
	var files := []
	_files("res://scripts", ".gd", files)
	_files("res://native/bd_sim/src", ".rs", files)
	check(files.size() > 30, "sources found")
	var direct := 0
	for f: String in files:
		if f.ends_with("/slots.rs"):
			continue
		var lines := FileAccess.get_file_as_string(f).split("\n")
		for i in lines.size():
			var l: String = lines[i].split("//")[0] if f.ends_with(".rs") else lines[i].split("#")[0]
			var bad := ""
			# e.erase("spd"), and `for k in ["a", "spd"]:` with an erase(k) in the next line
			for m in _all('\\.(erase|remove)\\(&?(key!\\()?"(\\w+)"', l):
				if m.get_string(3) in FIELDS:
					bad = "erases '%s'" % m.get_string(3)
			if _all('^\\s*for \\w+ in &?\\[', l).size() > 0 and i + 1 < lines.size() and _all('\\w+\\.(erase|remove)\\(', lines[i + 1]).size() > 0:
				for m in _all('"(\\w+)"', l):
					if m.get_string(1) in FIELDS:
						bad = "erases '%s'" % m.get_string(1)
			if _all('(^|[^_\\w])ents\\.(erase|remove)\\(', l).size() > 0:
				bad = "takes something out of `ents`"
			if f.contains("/sim/") or f.ends_with(".rs"):
				# (whole entities emptied: none do; c, es, moved: the copy's own tables in snapshot())
				if _all('(^|[^.\\w])(e|u|b|t|a|v|w|g|unit|mate)\\.(clear|assign)\\(', l).size() > 0:
					bad = "empties an entity"
			if bad == "":
				continue
			direct += 1
			var said := false
			for j in range(maxi(0, i - 5), i):
				if lines[j].contains("_slot_drop(") or lines[j].contains(".drop_id("):
					said = true
			check(said, "%s:%d %s without _slot_drop / drop_id just before it: %s" % [f.get_file(), i + 1, bad, l.strip_edges()])
	check(direct >= 6, "the known places are found (%d)" % direct)


func _files(dir: String, end: String, into: Array) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(end):
			into.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		_files(dir + "/" + d, end, into)


func _all(re: String, text: String) -> Array:
	return RegEx.create_from_string(re).search_all(text)
