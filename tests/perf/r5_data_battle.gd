extends Node
## r5_data_battle: headless battle harness (no rendering). Two players on open ground, equal-value armies
## (value = cost at market values: food/wood/clay 1, metal 1.5, leather 2), Aggressive stance, fight to the end.
## env: MODE = pairs | towers (default pairs), UPG = 0 | 1 | both (all generic upgrades for both sides),
##      UPGLIST (comma list replacing the generic upgrades, e.g. to price one tech), VALUE (army value, default 600), SEEDS (default 3), UNITS (comma list, default all core military).
## pairs: every unit pair, SEEDS seeds, sides swapped; prints per pair win% and margin (surviving value
## difference as % of the army) and a per-unit summary (average over all its match-ups).
## asym: ASYM (comma list of "tech:unit", default the civ techs) - that one tech for side A only, A's army of
## VALUE against plain armies of k x VALUE for k = 1.0..1.8; prints the margin per k and the k where it is even
## (how many plain-army multiples the tech is worth). UPG applies the generic upgrades to both sides as usual.
## vc: a Village Center with 8 villagers inside vs 300 / 600 value of axemen attacking it; XARROWS=1 lets it
## shoot 1 extra arrow per 2 villagers inside (cooldown divided by 1 + 8/2) to stand in for that rule.
## towers: wood_tower / watchtower with 0/1/2 archers inside vs 300 and 600 value of each unit, which
## attack the tower; prints whether the tower stands, attackers' surviving value, archers alive, seconds.

const VAL := {"food": 1.0, "wood": 1.0, "clay": 1.0, "metal": 1.5, "leather": 2.0, "bricks": 1.0}
const UPGRADES := ["bronze_age", "bronze_weapons", "bronze_armor", "fletching", "military_drill", "recurve_practice", "medicine"]
const UNITS := ["spearman", "elite_spearman", "axeman", "elite_axeman", "archer", "elite_archer", "slinger", "elite_slinger"]
const LIMIT := 3000    # ticks (5 minutes) before a battle counts as a draw

var s: Sim
var cx := 0
var cy := 0


func _ready() -> void:
	var mode := OS.get_environment("MODE") if OS.get_environment("MODE") != "" else "pairs"
	var upg := OS.get_environment("UPG") if OS.get_environment("UPG") != "" else "both"
	var units: Array = Array(OS.get_environment("UNITS").split(",", false)) if OS.get_environment("UNITS") != "" else UNITS.duplicate()
	var t0 := Time.get_ticks_msec()
	for u in ([false, true] if upg == "both" else [upg == "1"]):
		_new_sim(u)
		if mode == "towers":
			_towers(units)
		elif mode == "asym":
			_asym()
		elif mode == "vc":
			_vc()
		else:
			_pairs(units)
	print("r5_data_battle done in %ds" % ((Time.get_ticks_msec() - t0) / 1000))
	get_tree().quit()


func _new_sim(upgraded: bool) -> void:
	if OS.get_environment("XARROWS") == "1" and not Mods.data.buildings["town_center"].has("_cd0"):
		Mods.data.buildings["town_center"]["_cd0"] = Mods.data.buildings["town_center"]["attack_cooldown"]
		Mods.data.buildings["town_center"]["attack_cooldown"] = float(Mods.data.buildings["town_center"]["_cd0"]) / 5.0
	var plist := [{"peer": -1, "name": "A", "civ": ""}, {"peer": -2, "name": "B", "civ": ""}]
	s = Sim.new(Mods.data, plist, 4242, {"map": "plains", "size": "small", "resources": "normal", "disasters": "off", "seasons": "off", "pop_limit": "1000"})
	cx = s.N / 2
	cy = s.N / 2
	# clear a 40x40 field in the middle (resources and start villagers); leaders stay, far off, so nobody is beaten
	for id in s.active.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty():
			continue
		if e["k"] == "u" and e["type"] == "villager":
			s.kill(e)
		elif e["k"] == "r":
			var t := Vector2i(int(e.get("tx", 0)), int(e.get("ty", 0)))
			if absi(t.x - cx) <= 20 and absi(t.y - cy) <= 20:
				s.kill(e)
	for y in range(cy - 20, cy + 21):
		for x in range(cx - 20, cx + 21):
			if s.terrain[s.idx(x, y)] == 3:
				s.terrain[s.idx(x, y)] = 0
	var ups: Array = Array(OS.get_environment("UPGLIST").split(",", false)) if OS.get_environment("UPGLIST") != "" else UPGRADES.duplicate()
	if upgraded:
		for slot in 2:
			for t in ups:
				s._learn(slot, t, {})
	print("=== %s generic upgrades (%s) ===" % ["WITH" if upgraded else "WITHOUT", ", ".join(ups) if upgraded else "none"])


static func value_of(type: String) -> float:
	var v := 0.0
	var c: Dictionary = Mods.data.units[type].get("cost", {})
	for r in c:
		v += float(c[r]) * VAL.get(r, 1.0)
	return v


func _army_value(slot: int) -> float:
	var v := 0.0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e["k"] == "u" and e["owner"] == slot and e["type"] != "leader" and e["hp"] > 0:
			v += value_of(e["type"])
	return v


func _clear_armies() -> void:
	for id in s.active.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty():
			continue
		if (e["k"] == "u" and e["type"] != "leader") or (e["k"] == "b"):
			s.kill(e)
	for slot in 2:
		s.players[slot]["res"]["food"] = 100000


func _spawn(slot: int, type: String, value: float, x0: int, dir: int, rng: RandomNumberGenerator) -> Array:
	var n := maxi(1, int(round(value / value_of(type))))
	var ids := []
	var per_col := 6
	for i in n:
		var col := i / per_col
		var row := i % per_col
		var x := x0 + dir * col
		var y := cy - per_col / 2 + row + (rng.randi_range(-1, 1) if col > 0 else 0)
		var e := s.spawn_unit(slot, type, x, y)
		ids.append(e["id"])
	return ids


func _battle(ta: String, tb: String, value: float, seed: int, value_b := -1.0, flip := false) -> Array:
	_clear_armies()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var d := -1 if flip else 1
	var a := _spawn(0, ta, value, cx - d * (6 + rng.randi_range(0, 2)), -d, rng)
	var b := _spawn(1, tb, value if value_b < 0.0 else value_b, cx + d * (6 + rng.randi_range(0, 2)), d, rng)
	var va := _army_value(0)
	var vb := _army_value(1)
	s.apply_cmd(-1, {"t": "stance", "ids": a, "s": "aggressive"})
	s.apply_cmd(-2, {"t": "stance", "ids": b, "s": "aggressive"})
	var t := 0
	while t < LIMIT:
		for k in 10:
			s.step()
		t += 10
		if _army_value(0) <= 0.0 or _army_value(1) <= 0.0:
			break
	# survivors' value as share of what each side started with (armies differ a little from rounding)
	var sa := _army_value(0) / va
	var sb := _army_value(1) / vb
	return [sa, sb, t]


func _pairs(units: Array) -> void:
	var value := float(OS.get_environment("VALUE")) if OS.get_environment("VALUE") != "" else 600.0
	var seeds := int(OS.get_environment("SEEDS")) if OS.get_environment("SEEDS") != "" else 3
	var sum := {}
	for u in units:
		sum[u] = [0.0, 0.0, 0]   # margin sum, wins, games
	print("pair (A vs B)                     A win%%   margin%%  (value %d, %d seeds x 2 sides)" % [value, seeds])
	for i in units.size():
		for j in range(i + 1, units.size()):
			var ua: String = units[i]
			var ub: String = units[j]
			var wins := 0.0
			var marg := 0.0
			var n := 0
			for sd in seeds:
				for swap in 2:
					var r := _battle(ub, ua, value, 1000 + sd) if swap == 1 else _battle(ua, ub, value, 1000 + sd)
					var m: float = (r[1] - r[0]) if swap == 1 else (r[0] - r[1])
					marg += m
					wins += 1.0 if m > 0.0 else (0.5 if m == 0.0 else 0.0)
					n += 1
			print("%-15s vs %-15s  %5.0f%%  %+6.0f%%" % [ua, ub, 100.0 * wins / n, 100.0 * marg / n])
			sum[ua][0] += marg / n
			sum[ua][1] += wins / n
			sum[ua][2] += 1
			sum[ub][0] -= marg / n
			sum[ub][1] += 1.0 - wins / n
			sum[ub][2] += 1
	print("-- per unit (average over its match-ups)")
	for u in units:
		print("%-15s  win %4.0f%%  margin %+5.0f%%" % [u, 100.0 * sum[u][1] / sum[u][2], 100.0 * sum[u][0] / sum[u][2]])


func _towers(units: Array) -> void:
	print("tower        archers  attacker        value  tower?   attackers left  archers alive  secs")
	for tw in ["wood_tower", "watchtower"]:
		for na in [0, 1, 2]:
			for u in units:
				for value in ([float(OS.get_environment("VALUE"))] if OS.get_environment("VALUE") != "" else [300.0, 600.0]):
					_clear_armies()
					var b := s.spawn_building(0, tw, cx, cy, true)
					var inside := []
					for k in na:
						var ar := s.spawn_unit(0, "archer", cx - 1, cy + k)
						inside.append(ar["id"])
					if na > 0:
						s.apply_cmd(-1, {"t": "garrison", "ids": inside, "tgt": b["id"]})
						for k in 30:
							s.step()
					var rng := RandomNumberGenerator.new()
					rng.seed = 7
					var att := _spawn(1, u, value, cx + 9, 1, rng)
					var v0 := _army_value(1)
					s.apply_cmd(-2, {"t": "attack", "ids": att, "tgt": b["id"]})
					var t := 0
					while t < LIMIT and s.ents.has(b["id"]) and _army_value(1) > 0.0:
						for k in 10:
							s.step()
						t += 10
					var alive := 0
					for id in inside:
						if s.ents.has(id) and s.ents[id]["hp"] > 0:
							alive += 1
					if s.ents.has(b["id"]):
						alive = s.ents[b["id"]].get("garrison", []).size()   # (those inside are off the map)
					print("%-12s %d        %-15s %5d  %-8s %5.0f%%          %d/%d            %d" % [tw, na, u, value,
						"stands" if s.ents.has(b["id"]) else "falls", 100.0 * _army_value(1) / v0, alive, na, t / 10])


const ASYM := ["iron_smelting:spearman", "iron_smelting:axeman", "siege_craft:axeman", "iron_weapons:spearman",
	"iron_weapons:axeman", "legionary_drill:spearman", "testudo:spearman", "medjay:archer", "medjay:slinger",
	"composite_bows:archer"]


func _asym() -> void:
	var value := float(OS.get_environment("VALUE")) if OS.get_environment("VALUE") != "" else 600.0
	var seeds := int(OS.get_environment("SEEDS")) if OS.get_environment("SEEDS") != "" else 3
	var list: Array = Array(OS.get_environment("ASYM").split(",", false)) if OS.get_environment("ASYM") != "" else ASYM.duplicate()
	var ks := [1.0, 1.15, 1.3, 1.45, 1.6, 1.8]
	print("tech:unit (value %d, %d seeds x 2 sides): A margin%% vs plain army of k x value, k = %s" % [value, seeds, str(ks)])
	for tu in list:
		var tech: String = tu.split(":")[0]
		var unit: String = tu.split(":")[1]
		s._learn(0, tech, {})
		var ms := []
		for k in ks:
			var marg := 0.0
			var n := 0
			for sd in seeds:
				for flip in 2:
					var r := _battle(unit, unit, value, 2000 + sd, value * k, flip == 1)
					marg += r[0] - r[1]
					n += 1
			ms.append(marg / n)
		var even: float = ks[-1]
		for i in range(1, ks.size()):
			if ms[i] <= 0.0 and ms[i - 1] > 0.0:
				even = float(ks[i - 1]) + (ks[i] - ks[i - 1]) * ms[i - 1] / (ms[i - 1] - ms[i])
				break
		if ms[0] <= 0.0:
			even = 1.0
		var row := ""
		for m in ms:
			row += " %+5.0f%%" % (100.0 * m)
		print("%-28s%s   worth %.2fx" % [tu, row, even])
		# undo the tech for the next row
		s.players[0]["techs"].erase(tech)
		s.recompute(0)


func _vc() -> void:
	print("Village Center, 8 villagers inside (extra arrows %s) vs axemen" % OS.get_environment("XARROWS"))
	var vcunits: Array = Array(OS.get_environment("UNITS").split(",", false)) if OS.get_environment("UNITS") != "" else ["axeman", "elite_axeman", "spearman"]
	var vals: Array = [float(OS.get_environment("VALUE"))] if OS.get_environment("VALUE") != "" else [300.0, 600.0, 900.0]
	for unit in vcunits:
		for value in vals:
			_new_sim(OS.get_environment("UPG") == "1")    # (a fresh game each time: the shelter state starts clean)
			_clear_armies()
			var b := s.spawn_building(0, "town_center", cx, cy, true)
			var inside := []
			for k in 8:
				var v := s.spawn_unit(0, "villager", cx - 3, cy - 3 + k)
				inside.append(v["id"])
			s.apply_cmd(-1, {"t": "garrison", "ids": inside, "tgt": b["id"]})
			for k in 50:
				s.step()
			var gin: int = s.ents[b["id"]].get("garrison", []).size()
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			var att := _spawn(1, unit, value, cx + 9, 1, rng)
			var v0 := _army_value(1)
			s.apply_cmd(-2, {"t": "attack", "ids": att, "tgt": b["id"]})
			var t := 0
			while t < LIMIT * 2 and s.ents.has(b["id"]) and _army_value(1) > 0.0:
				for k in 10:
					s.step()
				t += 10
			print("%-13s %4d value (%d inside): VC %s after %ds, attackers left %3.0f%%" % [unit, value, gin,
				"stands" if s.ents.has(b["id"]) else "falls", t / 10, 100.0 * _army_value(1) / v0])
