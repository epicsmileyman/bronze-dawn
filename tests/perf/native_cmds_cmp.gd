extends Node
## Orders of every kind, thousands of them at random (good ones and bad ones), given to the same game twice,
## once on the native (Rust) code and once on the GDScript, compared after every step: the checksum, the
## random numbers, the messages to the players, and every unit, building, resource and player field by
## field (in the order of their fields). The computer players of step_ref only ever give a few kinds of order.
##
##   godot --headless --path . res://tests/perf/native_cmds_cmp.tscn
##   STEPS=n       steps (default 1500);  PER=n  orders a step (default 6);  SEED=n
##   NATIVE=...    what the native side runs (default "spawn,seasons,commands")
## Prints "NATIVE_CMDS_CMP OK" and how many orders of each kind were given, or the first difference and
## the orders of that step (exit code 1).

var rng := RandomNumberGenerator.new()


func _ready() -> void:
	var ok := _run()
	print("NATIVE_CMDS_CMP %s" % ("OK" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)


func _make(native: String) -> Sim:
	var lv := Benchmark.level_of("small")
	var civs: Array = Mods.data["civs"].keys()
	var plist := []
	for i in 3:
		plist.append({"peer": -(i + 1), "name": "AI %d" % (i + 1), "civ": civs[i % civs.size()]})
	Sim.nat_want = native
	var s := Sim.new(Mods.data, plist, 20261209, {"size": lv["size"], "pop_limit": "300", "seasons": "1", "slavery": "on"})
	Sim.nat_want = ""
	Benchmark.fill(s, lv["id"])
	# everything a player might have, so that every kind of order has something to act on
	for p in s.players:
		var st: Vector2i = s.start_tiles[p["slot"]]
		var k := 0
		for bt in Mods.data["buildings"]:
			var d: Dictionary = Mods.data["buildings"][bt]
			if d.has("ruin") or d.get("hidden", false) or d.get("bridge", false) or d.get("line", false) or int(d.get("span", 1)) > 1:
				continue
			k += 1
			var at := s.nearest_free(st + Vector2i(8 + (k % 6) * 5, -14 + (k / 6) * 5), 30)
			if s.area_free(at.x, at.y, int(d.get("size", 1))):
				s.spawn_building(p["slot"], bt, at.x, at.y, k % 4 != 0)
		for r in p["res"]:
			p["res"][r] = 20000
		p["tech_points"] = 5000
	s._update_pop()
	return s


func _pick(a: Array):
	return a[rng.randi() % a.size()] if a.size() > 0 else null


## One order at random for this player (read from the GDScript game; both get a copy).
func _order(s: Sim, slot: int) -> Dictionary:
	var mine_u := []
	var mine_b := []
	var foes := []
	var res := []
	for id in s.owned_active(slot):
		if s.ents[id]["k"] == "u":
			mine_u.append(id)
		else:
			mine_b.append(id)
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e["k"] == "r":
			if res.size() < 400:
				res.append(id)
		elif e["owner"] != slot and foes.size() < 400:
			foes.append(id)
	var ids := []
	for i in 1 + rng.randi() % 10:
		var id = _pick(mine_u)
		if id != null:
			ids.append(float(id) if rng.randi() % 9 == 0 else id)      # (numbers come as floats from some places)
	if rng.randi() % 25 == 0:
		ids.append(_pick(foes))        # (not theirs)
		ids.append(999999)             # (nobody)
	var st: Vector2i = s.start_tiles[slot]
	var x := st.x + rng.randi_range(-22, 22)
	var y := st.y + rng.randi_range(-22, 22)
	var b = _pick(mine_b)
	var bt: String = _pick(Mods.data["buildings"].keys())
	var q := rng.randi() % 3 == 0
	var kinds := ["move", "move", "stance", "stop", "attack", "gather", "gather", "work", "build", "build", "build", "build_many",
		"to_arms", "back_to_work", "garrison", "ungarrison", "lock", "wall", "wall", "upgrade", "trade", "send", "produce", "train", "train",
		"research", "auto_train", "cancel", "rally", "delete", "choose_civ", "nonsense"]
	match _pick(kinds):
		"move":
			return {"t": "move", "ids": ids, "x": x, "y": y}
		"stance":
			return {"t": "stance", "ids": ids, "s": _pick(["", "guard", "aggressive", "silly"])}
		"stop":
			return {"t": "stop", "ids": ids}
		"attack":
			return {"t": "attack", "ids": ids, "tgt": _pick(foes + [b, 999999])}
		"gather":
			return {"t": "gather", "ids": ids, "tgt": _pick(res + mine_b)}
		"work":
			return {"t": "work", "ids": ids, "tgt": _pick(mine_b + foes)}
		"build":
			return {"t": "build", "ids": ids, "b": bt, "x": x, "y": y, "r": rng.randi() % 5, "q": q}
		"build_many":
			var spots := []
			for i in rng.randi() % 6:
				spots.append([x + i * 3, y])
			if rng.randi() % 5 == 0:
				spots.append("no")
			return {"t": "build_many", "ids": ids, "b": _pick(["house", bt]), "spots": spots, "r": rng.randi() % 4, "q": q}
		"to_arms":
			return {"t": "to_arms", "ids": ids, "all": rng.randi() % 2 == 0}
		"back_to_work":
			return {"t": "back_to_work", "ids": ids, "all": rng.randi() % 2 == 0}
		"garrison":
			return {"t": "garrison", "ids": ids, "tgt": _pick(mine_b)}
		"ungarrison":
			return {"t": "ungarrison", "b": b}
		"lock":
			return {"t": "lock", "ids": mine_b.slice(0, 60), "on": rng.randi() % 2 == 0}
		"wall":
			var line: Array = Mods.data["buildings"].keys().filter(func(k): return Mods.data["buildings"][k].get("line", false))
			var pts := []
			var along_x := rng.randi() % 2 == 0
			for i in 2 + rng.randi() % 8:
				pts.append([x + i, y] if along_x else [x, y + i])
			return {"t": "wall", "ids": ids, "b": _pick(line), "pts": pts, "q": q}
		"upgrade":
			var some := []
			for i in 1 + rng.randi() % 6:
				some.append(_pick(mine_b))
			return {"t": "upgrade", "ids": some}
		"trade":
			return {"t": "trade", "give": _pick(s.resources()), "get": _pick(s.resources()), "n": rng.randi_range(-5, 900)}
		"send":
			return {"t": "send", "to": rng.randi_range(-1, 3), "r": _pick(s.resources()), "n": rng.randi_range(0, 300)}
		"produce":
			var what := ""
			if b != null:
				what = str(_pick(s.bdef(s.ents[b]).get("produces", {}).keys() + ["nothing"]))
			return {"t": "produce", "b": b, "what": what}
		"train":
			var u := ""
			if b != null:
				u = str(_pick(s.bdef(s.ents[b]).get("trains", []) + [_pick(Mods.data["units"].keys())]))
			return {"t": "train", "b": b, "u": u}
		"research":
			return {"t": "research", "b": b, "tech": _pick(Mods.data["techs"].keys())}
		"auto_train":
			var u2 := ""
			if b != null:
				u2 = str(_pick(s.bdef(s.ents[b]).get("trains", []) + ["", "nobody"]))
			return {"t": "auto_train", "b": b, "u": u2}
		"cancel":
			return {"t": "cancel", "b": b, "i": rng.randi_range(-1, 4)} if rng.randi() % 2 == 0 else {"t": "cancel", "b": b}
		"rally":
			return {"t": "rally", "b": b, "x": x, "y": y}
		"delete":
			return {"t": "delete", "ids": [_pick(mine_u + mine_b)]} if rng.randi() % 4 == 0 else {"t": "stop", "ids": []}
		"choose_civ":
			return {"t": "choose_civ", "civ": _pick(Mods.data["civs"].keys() + ["atlantis"])}
	return {"t": "dance", "ids": "all of them"}


func _diff(a: Sim, b: Sim) -> String:
	if a.checksum() != b.checksum():
		return "checksum %d / %d" % [a.checksum(), b.checksum()]
	if a.rng_state != b.rng_state:
		return "random numbers %d / %d" % [a.rng_state, b.rng_state]
	if str(a.disaster) != str(b.disaster):
		return "disaster\n  native: %s\n  script: %s" % [a.disaster, b.disaster]
	if str(a.events) != str(b.events):
		for i in maxi(a.events.size(), b.events.size()):
			if i >= a.events.size() or i >= b.events.size() or str(a.events[i]) != str(b.events[i]):
				return "message %d\n  native: %s\n  script: %s" % [i, a.events[i] if i < a.events.size() else "-", b.events[i] if i < b.events.size() else "-"]
	if a.order != b.order or a.active != b.active:
		return "the lists of what is in the game"
	for id in a.order:
		var ea: Dictionary = a.ents[id]
		var eb: Dictionary = b.ents[id]
		if str(ea) != str(eb):
			for k in ea:
				if not eb.has(k) or str(ea[k]) != str(eb[k]):
					return "entity %d (%s %s) field %s: native %s, script %s" % [id, ea["k"], ea["type"], k, ea[k], eb.get(k, "<none>")]
			return "entity %d (%s %s): fields or their order\n  native: %s\n  script: %s" % [id, ea["k"], ea["type"], ea.keys(), eb.keys()]
	for i in a.players.size():
		var pa: Dictionary = a.players[i]
		var pb: Dictionary = b.players[i]
		for k in pa:
			if k != "cache" and (not pb.has(k) or str(pa[k]) != str(pb[k])):
				return "player %d field %s: native %s, script %s" % [i, k, pa[k], pb.get(k, "<none>")]
		if str(pa.keys()) != str(pb.keys()) or str(pa["cache"]) != str(pb["cache"]):
			return "player %d: fields, their order, or the worked-out numbers" % i
	for v in ["flood_mask", "dying", "scorch", "stains", "splash_fx", "loot_fx", "_bgrid", "_rgrid", "_owned_b", "_rver", "_bver", "disaster_n", "_cold_set"]:
		if str(a.get(v)) != str(b.get(v)):
			return "the game's %s" % v
	return ""




func _run() -> bool:
	var want := OS.get_environment("NATIVE") if OS.get_environment("NATIVE") != "" else "spawn,seasons,commands"
	rng.seed = int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 7
	var sa := _make(want)
	var sb := _make("off")
	var steps := int(OS.get_environment("STEPS")) if OS.get_environment("STEPS") != "" else 1500
	var per := int(OS.get_environment("PER")) if OS.get_environment("PER") != "" else 6
	print("native_cmds_cmp: %d active; native side runs %s, the other %s; %d steps, %d orders a step" % [sa.active.size(), sa.nat_on, sb.nat_on, steps, per])
	var given := {}
	var why := _diff(sa, sb)
	var i := 0
	var last := []
	while why == "" and i < steps:
		last = []
		for k in per:
			var slot := rng.randi() % sb.players.size()
			var c := _order(sb, slot)
			if c.get("b") == null and c.has("b"):
				c.erase("b")
			if c.get("tgt") == null and c.has("tgt"):
				c["tgt"] = 0
			given[c["t"]] = int(given.get(c["t"], 0)) + 1
			last.append([slot, c.duplicate(true)])
			sa.apply_cmd(-(slot + 1), c.duplicate(true))
			sb.apply_cmd(-(slot + 1), c.duplicate(true))
			why = _diff(sa, sb)
			if why != "":
				why = "after order %s of player %d: %s" % [c, slot, why]
				break
		if why != "":
			break
		sa.step()
		sb.step()
		i += 1
		why = _diff(sa, sb)
		sa.events.clear()
		sb.events.clear()
		# (the game goes on however the orders went: nobody is left with nothing)
		if i % 100 == 0:
			for s in [sa, sb]:
				for p in s.players:
					for r in p["res"]:
						p["res"][r] = 20000
	print("  orders given: %s" % given)
	if why != "":
		print("native_cmds_cmp: DIFFERENT at step %d: %s" % [i, why])
		print("  this step's orders: %s" % [last])
		return false
	print("native_cmds_cmp: the same for %d steps" % steps)
	return true
