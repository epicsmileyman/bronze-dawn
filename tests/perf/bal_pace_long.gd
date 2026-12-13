extends Node
## bal_pace: 4 computer players, medium map, headless; per-minute log of research, techs, pop and map resources.
## env: TICKS (default 36000), WALL (seconds budget, default 170), DIFF (normal), SEED, POP
func _ready() -> void:
	var ticks := int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 36000
	var wall := int(OS.get_environment("WALL")) if OS.get_environment("WALL") != "" else 170
	var diff := OS.get_environment("DIFF") if OS.get_environment("DIFF") != "" else "normal"
	var seed := int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 777
	var n := int(OS.get_environment("NP")) if OS.get_environment("NP") != "" else 4
	var plist := []
	for i in n:
		plist.append({"peer": -(i + 1), "name": "AI%d" % i, "civ": ""})
	var s := Sim.new(Mods.data, plist, seed, {"map": "river", "size": OS.get_environment("SIZE") if OS.get_environment("SIZE") != "" else "medium", "resources": "normal", "disasters": "off"})
	var ais := []
	for i in n:
		ais.append(SimpleAI.new(i, -(i + 1), diff))
	var known := []
	for i in n:
		known.append({})
	var fix := OS.get_environment("FIXKILN") == "1"
	var t0 := Time.get_ticks_msec()
	print("map N=%d maxpop=%d" % [s.N, s.max_pop])
	_map(s)
	for k in ticks:
		var t := s.tick + 1
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					s.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					s.apply_cmd(ai.peer, c)
		if fix and s.tick % 20 == 0:
			_staff_kilns(s, n)
		s.step()
		if s.tick % 100 == 0:
			for i in n:
				for tech in s.players[i]["techs"]:
					if not known[i].has(tech):
						known[i][tech] = true
						print("TECH m%.1f p%d %s" % [s.tick / 600.0, i, tech])
				if s.players[i]["civ"] != "wanderers" and not known[i].has("#civ"):
					known[i]["#civ"] = true
					print("TECH m%.1f p%d CIV %s" % [s.tick / 600.0, i, s.players[i]["civ"]])
		if s.tick % 1800 == 0:
			print("== minute %d (wall %ds)" % [s.tick / 600, (Time.get_ticks_msec() - t0) / 1000])
			for i in n:
				var p: Dictionary = s.players[i]
				var vil := 0
				var mil := 0
				var bl := {}
				for id in s.active:
					var e: Dictionary = s.ents[id]
					if e["owner"] != i:
						continue
					if e["k"] == "u":
						if e["type"] == "villager": vil += 1
						elif e["type"] != "leader": mil += 1
					elif e["k"] == "b":
						bl[e["type"]] = bl.get(e["type"], 0) + 1
					for g in e.get("garrison", []):
						if g["type"] == "villager": vil += 1
				var r: Dictionary = p["res"]
				print("P%d %s alive=%s vil=%d mil=%d cap=%d rpm=%.0f res=%d spent=%d techs=%d f%d w%d c%d m%d b%d L%d pal=%d tc=%d farm=%d house=%d kiln=%d smithy=%d temple=%d market=%d barr=%d rng=%d pop=%d up=%.0f %s" % [i, p["civ"], p["alive"], vil, mil, p.get("pop_cap", 0), s.research_per_min(i), r.get("research", 0), p["tech_points"], p["techs"].size(), r.get("food",0), r.get("wood",0), r.get("clay",0), r.get("metal",0), r.get("bricks",0), r.get("leather",0), bl.get("palace",0), bl.get("town_center",0), bl.get("farm",0), bl.get("house",0)+bl.get("stone_house",0), bl.get("kiln",0), bl.get("smithy",0), bl.get("temple",0), bl.get("market",0), bl.get("barracks",0), bl.get("archery_range",0), p.get("pop",0), float(p.get("upkeep_rate", 0.0)), s.season()])
			_map(s)
			if s.winner != -2:
				print("WINNER ", s.winner)
				break
		if Time.get_ticks_msec() - t0 > wall * 1000:
			print("WALL stop at minute %.1f" % (s.tick / 600.0))
			break
	_map(s)
	get_tree().quit()


func _map(s: Sim) -> void:
	var tot := {}
	var cnt := {}
	for id in s.ents:
		var e: Dictionary = s.ents[id]
		if e["k"] == "r" and e["rtype"] != "mountain":
			tot[e["rtype"]] = tot.get(e["rtype"], 0) + int(e["amount"])
			cnt[e["rtype"]] = cnt.get(e["rtype"], 0) + 1
	print("MAP t=%.1fm %s nodes %s" % [s.tick / 600.0, str(tot), str(cnt)])


## FIXKILN=1: what ai.gd's kiln staffing would do if its `sim.tick % 20 == 0` test could ever be true
## inside think() (it can't for most slots): a free villager goes into an idle kiln while clay is spare.
func _staff_kilns(s: Sim, n: int) -> void:
	for i in n:
		var r: Dictionary = s.players[i]["res"]
		if not s.players[i]["alive"] or r.get("clay", 0) < 80 or r.get("bricks", 0) >= 260:
			continue
		for id in s.buildings_of(i):
			var k: Dictionary = s.ents[id]
			if k["type"] != "kiln" or not k["done"] or not s.claims.get(id, []).is_empty():
				continue
			for uid in s.active:
				var v: Dictionary = s.ents[uid]
				if v["owner"] == i and v["k"] == "u" and v["type"] == "villager" and v["st"] in ["gather", "idle"] and int(v.get("carry_n", 0)) == 0:
					s.apply_cmd(-(i + 1), {"t": "work", "ids": [uid], "tgt": id})
					break
