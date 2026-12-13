extends Node
## Balance hunt (maps): generate many maps and measure every start.
##   godot --headless --path . res://tests/perf/bal_maps_gen.tscn
##   TYPES=river,desert  SIZES=small,medium  PLAYERS=2,4  SEEDS=10  SEED0=1000
## Prints one "S ..." CSV line per start and one "M ..." line per map.

func _ready() -> void:
	var types := _env("TYPES", "river,desert,plains,lakes,mountains").split(",", false)
	var sizes := _env("SIZES", "small,medium,large,huge").split(",", false)
	var pls := _env("PLAYERS", "2,4,6,8").split(",", false)
	var seeds := int(_env("SEEDS", "10"))
	var seed0 := int(_env("SEED0", "1000"))
	var civs: Array = Mods.data["civs"].keys()
	print("H type,size,np,seed,slot,sx,sy,wood10,wood20,wood30,food10,food20,food30,clay10,clay20,clay30,metal10,metal20,metal30,fish20,water,enemy,landpath,build3,ruins30,ruin_near,reach_all,huntfood20")
	for ty in types:
		for sz in sizes:
			for np_s in pls:
				var np := int(np_s)
				for k in seeds:
					var sd := seed0 + k * 7919
					var plist := []
					for i in np:
						plist.append({"peer": -(i + 1), "name": "AI %d" % i, "civ": civs[i % civs.size()]})
					var t0 := Time.get_ticks_msec()
					var s := Sim.new(Mods.data, plist, sd, {"map": ty, "size": sz, "disasters": "off"})
					_measure(s, ty, sz, np, sd)
					print("M %s,%s,%d,%d,%d,%d" % [ty, sz, np, sd, s.N, Time.get_ticks_msec() - t0])
	get_tree().quit(0)


func _env(k: String, d: String) -> String:
	var v := OS.get_environment(k)
	return d if v == "" else v


func _measure(s: Sim, ty: String, sz: String, np: int, sd: int) -> void:
	var N: int = s.N
	var res := []
	for id in s.ents:
		var e: Dictionary = s.ents[id]
		if e["k"] == "r" and int(e.get("amount", 0)) > 0:
			res.append(e)
	for p in s.players:
		var slot: int = p["slot"]
		var st: Vector2i = s.start_tiles[slot]
		var acc := {}
		for r in ["wood", "food", "clay", "metal"]:
			for R in [10, 20, 30]:
				acc["%s%d" % [r, R]] = 0
		var fish20 := 0
		var hunt20 := 0
		for e in res:
			var dx: int = e["tx"] - st.x
			var dy: int = e["ty"] - st.y
			var d2 := dx * dx + dy * dy
			if d2 > 900:
				continue
			var rt: String = e["rtype"]
			if not rt in ["wood", "food", "clay", "metal"]:
				continue
			for R in [10, 20, 30]:
				if d2 <= R * R:
					acc["%s%d" % [rt, R]] += int(e["amount"])
			if d2 <= 400 and e["type"] == "fish":
				fish20 += int(e["amount"])
			if d2 <= 400 and e.get("alive", false):
				hunt20 += int(e["amount"])
		# nearest water (euclid)
		var wd := 999.0
		for y in range(maxi(0, st.y - 40), mini(N, st.y + 41)):
			for x in range(maxi(0, st.x - 40), mini(N, st.x + 41)):
				if s.terrain[y * N + x] == 3:
					wd = minf(wd, Vector2(x - st.x, y - st.y).length())
		# nearest enemy (euclid) and land path to it; reach every other start
		var en := 99999.0
		var enslot := -1
		for q in s.players:
			if q["slot"] == slot:
				continue
			var d := Vector2(s.start_tiles[q["slot"]] - st).length()
			if d < en:
				en = d
				enslot = q["slot"]
		var a := s.nearest_free(st, 6)
		var reach_all := 1
		var landpath := -1
		for q in s.players:
			if q["slot"] == slot:
				continue
			var b := s.nearest_free(s.start_tiles[q["slot"]], 6)
			var path := s.astar.get_id_path(a, b)
			if path.is_empty():
				reach_all = 0
			elif q["slot"] == enslot:
				landpath = path.size()
		# open buildable 3x3 spots within 12 tiles
		var b3 := 0
		for y in range(st.y - 12, st.y + 12):
			for x in range(st.x - 12, st.x + 12):
				if s.area_free(x, y, 3):
					b3 += 1
		var r30 := 0
		var rnear := 999.0
		for id in s.ruins:
			var r: Dictionary = s.ents[id]
			var d := Vector2(r["tx"] - st.x, r["ty"] - st.y).length()
			if d <= 30:
				r30 += 1
			rnear = minf(rnear, d)
		# near-start clusters: everything within Chebyshev 10 (scattered resources keep 10+ away)
		var ns := {}
		for e in res:
			if maxi(absi(e["tx"] - st.x), absi(e["ty"] - st.y)) <= 10:
				var ty2: String = e["type"]
				if not ns.has(ty2):
					ns[ty2] = [0, 0.0, 0]
				ns[ty2][0] += int(e["amount"])
				ns[ty2][1] += Vector2(e["tx"] - st.x, e["ty"] - st.y).length()
				ns[ty2][2] += 1
		var nsl := []
		for ty2 in ["palm", "bush", "clay", "metal", "gazelle", "hare", "deer", "fish"]:
			if ns.has(ty2):
				nsl.append("%s:%d:%.1f" % [ty2, ns[ty2][0], ns[ty2][1] / ns[ty2][2]])
			else:
				nsl.append("%s:0:0" % ty2)
		print("N %s,%s,%d,%d,%d,%s" % [ty, sz, np, sd, slot, ",".join(nsl)])
		print("S %s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%.1f,%.1f,%d,%d,%d,%.1f,%d,%d" % [
			ty, sz, np, sd, slot, st.x, st.y,
			acc["wood10"], acc["wood20"], acc["wood30"], acc["food10"], acc["food20"], acc["food30"],
			acc["clay10"], acc["clay20"], acc["clay30"], acc["metal10"], acc["metal20"], acc["metal30"],
			fish20, wd, en, landpath, b3, r30, rnear, reach_all, hunt20])
