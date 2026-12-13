extends Node
## r3_ai_games: headless computer-player games (from bal_pace_long). Logs per game: civs, when each Palace
## and watchtower went up, villagers hidden in the Village Center during raids, resources sent to
## teammates, Slaver captures, food income vs upkeep, and the winner (and when).
## env: NP (players, 2), SEED (777), TICKS (36000), WALL (seconds, 300), DIFF (normal), SIZE (medium),
##      TCGAR (Village Center garrison override), TEAMS ("1,2,1,2": team per seat; empty = free-for-all), SLAVERY (on/off), MAP (river)
func _ready() -> void:
	var ticks := int(_env("TICKS", "36000"))
	var wall := int(_env("WALL", "300"))
	var diff := _env("DIFF", "normal")
	var seed := int(_env("SEED", "777"))
	var n := int(_env("NP", "2"))
	var teams: PackedStringArray = _env("TEAMS", "").split(",", false)
	# TCGAR=8: a Village Center that holds 8 (as the round-3 data change makes it), to see villagers hide
	if _env("TCGAR", "") != "":
		Mods.data["buildings"]["town_center"]["garrison"] = int(_env("TCGAR", "0"))
	var plist := []
	for i in n:
		plist.append({"peer": -(i + 1), "name": "AI%d" % i, "civ": "", "team": int(teams[i]) if i < teams.size() else 0})
	var s := Sim.new(Mods.data, plist, seed, {"map": _env("MAP", "river"), "size": _env("SIZE", "medium"), "resources": "normal",
		"disasters": "off", "slavery": _env("SLAVERY", "off")})
	var ais := []
	for i in n:
		ais.append(SimpleAI.new(i, -(i + 1), diff))
	var t0 := Time.get_ticks_msec()
	var first := {}          # "p<i> <what>" -> minute it first happened
	var sends := 0
	var hid_max := []
	var food_mark := []
	for i in n:
		hid_max.append(0)
		food_mark.append(0)
	print("GAME np=%d seed=%d teams=%s slavery=%s N=%d" % [n, seed, str(teams), _env("SLAVERY", "off"), s.N])
	for k in ticks:
		var t := s.tick + 1
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					if c["t"] == "send":
						sends += 1
						_mark(first, s, "p%d send %s" % [ai.slot, c["r"]])
					s.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					s.apply_cmd(ai.peer, c)
		s.step()
		if s.tick % 50 == 0:
			for i in n:
				for id in s.buildings_of(i):
					var b: Dictionary = s.ents[id]
					if b["done"] and b["type"] in ["palace", "watchtower", "market"]:
						_mark(first, s, "p%d %s" % [i, b["type"]])
					if s.bdef(b).get("is_capital", false):
						var h: int = b.get("garrison", []).filter(func(u): return u["type"] == "villager").size()
						if h > 0:
							_mark(first, s, "p%d villagers_hidden" % i)
						hid_max[i] = maxi(hid_max[i], h)
				for tech in s.players[i]["techs"]:
					if tech in ["bronze_age", "palaces"]:
						_mark(first, s, "p%d tech %s" % [i, tech])
					if s.D.civs.get(s.players[i]["civ"], {}).get("techs", []).has(tech):
						_mark(first, s, "p%d civtech %s" % [i, tech])
		if s.tick % 3000 == 0:
			print("== minute %d (wall %ds)" % [s.tick / 600, (Time.get_ticks_msec() - t0) / 1000])
			for i in n:
				var p: Dictionary = s.players[i]
				var vil := 0
				var mil := 0
				var slaves := 0
				for id in s.owned_active(i):
					var e: Dictionary = s.ents[id]
					if e["k"] == "u" and e["owner"] == i:
						if e.has("slave"): slaves += 1
						elif e["type"] == "villager": vil += 1
						elif s.is_military(e) and e["type"] != "leader": mil += 1
				var got := int(p["stats"]["gathered"].get("food", 0))
				var r: Dictionary = p["res"]
				print("P%d %s t%d alive=%s vil=%d mil=%d slaves=%d food_in/min=%d upkeep/min=%.0f f%d w%d c%d m%d b%d techs=%d hid_max=%d" % [i, p["civ"],
					p["team"], p["alive"], vil, mil, slaves, (got - food_mark[i]) / 5, float(p.get("upkeep_rate", 0.0)), r.get("food", 0), r.get("wood", 0),
					r.get("clay", 0), r.get("metal", 0), r.get("bricks", 0), p["techs"].size(), hid_max[i]])
				food_mark[i] = got
		if s.winner != -2:
			print("WINNER %d at minute %.1f" % [s.winner, s.tick / 600.0])
			break
		if Time.get_ticks_msec() - t0 > wall * 1000:
			print("WALL stop at minute %.1f" % (s.tick / 600.0))
			break
	var keys := first.keys()
	keys.sort()
	for key in keys:
		print("FIRST %s m%.1f" % [key, first[key]])
	print("SENDS %d  END minute %.1f winner=%d" % [sends, s.tick / 600.0, s.winner])
	get_tree().quit()


func _mark(first: Dictionary, s: Sim, key: String) -> void:
	if not first.has(key):
		first[key] = s.tick / 600.0


func _env(k: String, d: String) -> String:
	var v := OS.get_environment(k)
	return v if v != "" else d
