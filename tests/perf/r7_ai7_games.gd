extends Node
## r7_ai7_games (copy of r3_ai5_games, round 7): adds RUSHU (rush unit type, default spearman; "archer" for
## an archer rush), RUSHN (how many, 4), army@10 per seat, civ and techs at the end, and RUSH lines also
## give the rushers' losses. Below: the original description.
## r3_ai5_games: headless computer-player games for the AI fixes of round 5 (stalls, early rush, finishing
## off crippled players, team help, towers). One GAME line per game: winner and minute, and per seat the
## villagers/army at the end, the most villagers ever stuck (gather, same node, nothing more in hand for
## 60 s), the longest stretch with no soldier trained after the first one (minutes), and the army at minute 5.
## env: NP (2), SEEDS ("1-6"), DIFFS (per seat, e.g. "normal,hard"; one value = every seat), CAP (minutes, 45),
##      TEAMS ("1,1,2,2"; empty = free-for-all), MAP (river), SIZE (medium), WALL (seconds, 3000),
##      RUSH=1: four enemy spearmen (no owner's AI behind them: seat 0's) appear 14 tiles from seat 1's
##      Village Center at 3.3 min and go for its villagers; prints RUSH (what they killed, if they died).
func _ready() -> void:
	var n := int(_env("NP", "2"))
	var cap := int(_env("CAP", "45"))
	var wall := int(_env("WALL", "3000"))
	var diffs: PackedStringArray = _env("DIFFS", "normal").split(",")
	var teams: PackedStringArray = _env("TEAMS", "").split(",", false)
	var t0 := Time.get_ticks_msec()
	for sd in _seeds(_env("SEEDS", "1-6")):
		var plist := []
		for i in n:
			plist.append({"peer": -(i + 1), "name": "AI%d" % i, "civ": "", "team": int(teams[i]) if i < teams.size() else 0})
		var s := Sim.new(Mods.data, plist, sd, {"map": _env("MAP", "river"), "size": _env("SIZE", "medium"), "resources": "normal", "disasters": "off"})
		var ais := []
		for i in n:
			ais.append(SimpleAI.new(i, -(i + 1), diffs[i] if i < diffs.size() else diffs[0]))
		var stuck_max := []
		var gap_max := []
		var last_mil := []
		var seen_mil := []
		var army5 := []
		var army10 := []
		var first_mil := []
		var first_bar := []
		var stk := []          # per seat: villager id -> [tgt, carry, since]
		for i in n:
			stuck_max.append(0); gap_max.append(0); last_mil.append(-1); seen_mil.append({}); army5.append(0); army10.append(0); stk.append({}); first_mil.append(-1); first_bar.append(-1)
		var rush := []
		var rush_on := _env("RUSH", "") == "1"
		if rush_on:
			ais[0].first_attack = 1 << 30      # (seat 0 only rushes: its own waves would muddle what the rush did)
		var v1_at_rush := 0
		while s.tick < cap * 600 and s.winner == -2:
			var t := s.tick + 1
			for ai in ais:
				if (t + ai.slot) % ai.every == 5 % ai.every:
					for c in ai.think(s):
						s.apply_cmd(ai.peer, c)
				if (t + ai.slot) % 10 == 7:
					for c in ai.defend(s):
						s.apply_cmd(ai.peer, c)
			s.step()
			if rush_on and s.tick == 1980:
				var cap1 := _cap(s, 1)
				var c0 := _cap(s, 0)
				if not cap1.is_empty() and not c0.is_empty():
					var a := Vector2(c0.tx, c0.ty)
					var b := Vector2(cap1.tx, cap1.ty)
					var p := b + (a - b).normalized() * 14.0
					for k in int(_env("RUSHN", "4")):
						rush.append(s.spawn_unit(0, _env("RUSHU", "spearman"), int(p.x) + k % 2, int(p.y) + k / 2))
					v1_at_rush = _count(s, 1, true)
			if rush_on and rush.size() > 0 and s.tick % 50 == 0 and s.tick <= 1980 + 3000:
				var live := rush.filter(func(u): return s.ents.has(u.id))
				var prey := {}
				var bd := 1 << 60
				for id in s.active:
					var e: Dictionary = s.ents[id]
					if e.k == "u" and e.owner == 1 and live.size() > 0:
						var d: int = (s.center_milli(e) - s.center_milli(live[0])).length_squared()
						if d < bd:
							bd = d; prey = e
				if live.size() > 0 and not prey.is_empty():
					s.apply_cmd(-1, {"t": "attack", "ids": live.map(func(u): return u.id), "tgt": prey.id})
			if rush_on and rush.size() > 0 and s.tick == 1980 + 3000:
				var live := rush.filter(func(u): return s.ents.has(u.id))
				print("RUSH seed=%d diff1=%s villagers before=%d after 5 min=%d rushers left=%d/%d seat1 army=%d" % [sd, ais[1].difficulty, v1_at_rush, _count(s, 1, true), live.size(), rush.size(), _count(s, 1, false)])
			if _env("DBG", "") != "" and s.tick % 1200 == 0:
				var w := int(_env("DBG", "1"))
				var bs := []
				for id in s.buildings_of(w):
					if s.ents[id].type == "barracks":
						bs.append("%s q%d" % [s.ents[id].done, s.ents[id].queue.size()])
				print("DBG t=%.1f vil=%d army=%d res=%s bar=%s pop=%d/%d waves=%d/%d foe army=%d" % [s.tick / 600.0, _count(s, w, true), _count(s, w, false), s.players[w].res, bs, s.players[w].pop, s.players[w].pop_cap, ais[w].attack_wave, ais[1 - w].attack_wave, _count(s, 1 - w, false)])
			if s.tick % 100 == 0:
				for i in n:
					var stuck := 0
					var mine: Dictionary = stk[i]
					for id in s.owned_active(i):
						var e: Dictionary = s.ents[id]
						if e.owner != i or e.k != "u":
							continue
						if s.is_military(e) and not seen_mil[i].has(e.id) and first_mil[i] < 0:
							first_mil[i] = s.tick
						if s.is_military(e) and not seen_mil[i].has(e.id):
							seen_mil[i][e.id] = true
							if last_mil[i] >= 0:
								gap_max[i] = maxi(gap_max[i], s.tick - last_mil[i])
							last_mil[i] = s.tick
						if e.st == "gather":
							var r: Array = mine.get(e.id, [])
							if r.is_empty() or r[0] != int(e.tgt) or r[1] != int(e.get("carry_n", 0)):
								mine[e.id] = [int(e.tgt), int(e.get("carry_n", 0)), s.tick]
							elif s.tick - int(r[2]) >= 600:
								stuck += 1
						else:
							mine.erase(e.id)
					stuck_max[i] = maxi(stuck_max[i], stuck)
					if first_bar[i] < 0:
						for id in s.buildings_of(i):
							if s.ents[id].type == "barracks":
								first_bar[i] = s.tick
					if s.tick == 3000:
						army5[i] = _count(s, i, false)
					if s.tick == 6000:
						army10[i] = _count(s, i, false)
		var line := "GAME seed=%d np=%d diffs=%s teams=%s winner=%s at %.1f min |" % [sd, n, str(diffs), str(teams), str(s.winner), s.tick / 600.0]
		for i in n:
			if last_mil[i] >= 0 and s.players[i].alive:
				gap_max[i] = maxi(gap_max[i], s.tick - last_mil[i])
			line += " p%d(%s %s) vil=%d army=%d stuckmax=%d nomilgap=%.1fm army@5=%d army@10=%d barracks@%.1f soldier1@%.1f civ=%s techs=%d res=%d |" % [i, ais[i].difficulty, "alive" if s.players[i].alive else "dead", _count(s, i, true), _count(s, i, false), stuck_max[i], gap_max[i] / 600.0, army5[i], army10[i], first_bar[i] / 600.0, first_mil[i] / 600.0, s.players[i].civ, s.players[i].techs.size(), int(s.players[i].res.get("food", 0)) + int(s.players[i].res.get("wood", 0)) + int(s.players[i].res.get("clay", 0)) + int(s.players[i].res.get("metal", 0))]
		print(line)
		if Time.get_ticks_msec() - t0 > wall * 1000:
			print("WALL stop")
			break
	get_tree().quit()


func _cap(s: Sim, who: int) -> Dictionary:
	for id in s.buildings_of(who):
		var b: Dictionary = s.ents[id]
		if b.done and s.bdef(b).get("is_capital", false):
			return b
	return {}


func _count(s: Sim, who: int, vills: bool) -> int:
	var k := 0
	for id in s.owned_active(who):
		var e: Dictionary = s.ents[id]
		if e.owner == who and e.k == "u" and s.udef(e).get("can_build", false) == vills and (vills or s.is_military(e)):
			k += 1
	return k


func _seeds(t: String) -> Array:
	var out := []
	for part in t.split(","):
		if "-" in part:
			for k in range(int(part.split("-")[0]), int(part.split("-")[1]) + 1):
				out.append(k)
		else:
			out.append(int(part))
	return out


func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.get_environment(k) != "" else d
