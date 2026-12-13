extends Node
## r3_seat_duel: 2 computer players (SimpleAI, same civ both sides), headless, to look for a seat bias.
## env: SEEDS (e.g. "1-12" or "1,2,5"), SIZE ("" = 64-tile default, small, ...), MAP (river), CIV (forced civ,
##   default the first selectable), DIFF (normal), CAP (game minutes, 35), ORDER ("01" P0 thinks first,
##   "10" P1 first, "both"), MAPONLY=1 (only the per-seat start measurements), WALL (seconds budget).
## Prints one DUEL line per game: winner (or the leader by score at the cap) and per-seat numbers.
var civ := ""


func _ready() -> void:
	var seeds := _seeds(OS.get_environment("SEEDS") if OS.get_environment("SEEDS") != "" else "1-12")
	var cap := int(OS.get_environment("CAP")) if OS.get_environment("CAP") != "" else 35
	var diff := OS.get_environment("DIFF") if OS.get_environment("DIFF") != "" else "normal"
	var order := OS.get_environment("ORDER") if OS.get_environment("ORDER") != "" else "01"
	var wall := int(OS.get_environment("WALL")) if OS.get_environment("WALL") != "" else 3000
	civ = OS.get_environment("CIV")
	if civ == "":
		for c in Mods.data["civs"]:
			if Mods.data["civs"][c].get("selectable", true):
				civ = c
				break
	var t0 := Time.get_ticks_msec()
	var wins := [0, 0, 0]
	for sd in seeds:
		for o in (["01", "10"] if order == "both" else [order]):
			var s := _new_sim(sd)
			_measure(s, sd)
			if OS.get_environment("MAPONLY") == "1":
				break
			var w := _play(s, sd, o, cap, diff)
			wins[w if w >= 0 else 2] += 1
			if Time.get_ticks_msec() - t0 > wall * 1000:
				print("WALL stop")
				break
	print("TOTAL seat0=%d seat1=%d draw=%d (wall %ds)" % [wins[0], wins[1], wins[2], (Time.get_ticks_msec() - t0) / 1000])
	get_tree().quit()


func _seeds(t: String) -> Array:
	var out := []
	for part in t.split(","):
		if "-" in part:
			for k in range(int(part.split("-")[0]), int(part.split("-")[1]) + 1):
				out.append(k)
		else:
			out.append(int(part))
	return out


func _new_sim(sd: int) -> Sim:
	var plist := [{"peer": -1, "name": "AI0", "civ": ""}, {"peer": -2, "name": "AI1", "civ": ""}]
	var st := {"map": OS.get_environment("MAP") if OS.get_environment("MAP") != "" else "river", "resources": "normal", "disasters": "off"}
	if OS.get_environment("SIZE") != "":
		st["size"] = OS.get_environment("SIZE")
	return Sim.new(Mods.data, plist, sd, st)


## o = "01": seat 0's computer decides (and its orders go in) first on a shared tick; "10": seat 1 first.
func _play(s: Sim, sd: int, o: String, cap: int, diff: String) -> int:
	var ais := [SimpleAI.new(0, -1, diff), SimpleAI.new(1, -2, diff)]
	if o == "10":
		ais.reverse()
	var first_hit := -1
	while s.tick < cap * 600 and s.winner == -2:
		var t := s.tick + 1
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					if c.get("t", "") == "choose_civ":
						c["civ"] = civ
					s.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					s.apply_cmd(ai.peer, c)
		s.step()
		if first_hit < 0 and s.tick % 50 == 0:
			for i in 2:
				if int(s.players[1 - i]["stats"]["units_lost"]) + int(s.players[1 - i]["stats"]["buildings_lost"]) > 0:
					first_hit = i
	var sc := [_score(s, 0), _score(s, 1)]
	var w := s.winner
	var how := "won"
	if w == -2:
		how = "cap"
		w = 0 if sc[0] > sc[1] else (1 if sc[1] > sc[0] else -1)
	var line := "DUEL seed=%d order=%s %s=%d t=%.1fm firsthit=%d" % [sd, o, how, w, s.tick / 600.0, first_hit]
	for i in 2:
		var p: Dictionary = s.players[i]
		var g: Dictionary = p["stats"]["gathered"]
		line += " | P%d sc=%d civ=%s techs=%d g[f%d w%d c%d m%d] vil=%d tr=%d lost=%d bl=%d" % [i, sc[i], p["civ"], p["techs"].size(),
			int(g.get("food", 0)), int(g.get("wood", 0)), int(g.get("clay", 0)), int(g.get("metal", 0)),
			int(p["stats"]["villagers_trained"]), int(p["stats"]["troops_trained"]), int(p["stats"]["units_lost"]), int(p["stats"]["buildings_lost"])]
	print(line)
	return w


func _score(s: Sim, i: int) -> int:
	var v := 0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e["owner"] == i and e["k"] in ["u", "b"]:
			v += 3 if e["k"] == "b" else 1
	var g: Dictionary = s.players[i]["stats"]["gathered"]
	for r in g:
		v += int(g[r]) / 100
	return v + s.players[i]["techs"].size() * 5


## Per seat: what's near the start (amount by kind within 10/15/20/30 tiles, nearest of each), open
## dry ground within 10, distance and path length to the other start.
func _measure(s: Sim, sd: int) -> void:
	var a: Vector2i = s.start_tiles[0]
	var b: Vector2i = s.start_tiles[1]
	var path := s.astar.get_id_path(a, b).size() if not s.astar.is_point_solid(a) and not s.astar.is_point_solid(b) else -1
	print("MAP seed=%d type=%s N=%d starts=%s %s dist=%.1f path=%d" % [sd, s.map_type, s.N, a, b, a.distance_to(b), path])
	for i in 2:
		var st: Vector2i = s.start_tiles[i]
		var amt := {}
		var near := {}
		for id in s.ents:
			var e: Dictionary = s.ents[id]
			if e["k"] != "r" or e["rtype"] == "mountain":
				continue
			var d := Vector2(e["tx"] - st.x, e["ty"] - st.y).length()
			var k: String = e["rtype"]
			near[k] = minf(near.get(k, 999.0), d)
			for r in [10, 15, 20, 30]:
				if d <= r:
					amt["%s%d" % [k, r]] = amt.get("%s%d" % [k, r], 0) + int(e["amount"])
		var open := 0
		for dy in range(-10, 11):
			for dx in range(-10, 11):
				var x := st.x + dx
				var y := st.y + dy
				if s.inb(x, y) and dx * dx + dy * dy <= 100 and s.terrain[s.idx(x, y)] != 3 and s.occ[s.idx(x, y)] == 0:
					open += 1
		var line := "SEAT seed=%d P%d open10=%d" % [sd, i, open]
		for k in ["wood", "food", "clay", "metal"]:
			line += " %s[n%.0f %d/%d/%d/%d]" % [k, near.get(k, 999.0), amt.get(k + "10", 0), amt.get(k + "15", 0), amt.get(k + "20", 0), amt.get(k + "30", 0)]
		print(line)
