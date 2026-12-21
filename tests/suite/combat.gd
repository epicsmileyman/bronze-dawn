extends Node
## Combat test suite:  godot --headless --path . res://tests/suite/combat.tscn
## A) every troop: trainable, moves, deals the damage its stats promise, ranged stays at range
## B) 6v6 matchups between every pair of troop types, watching for idle/stuck units
## C) does a computer player defend its base when raided?

const MIL := ["spearman", "axeman", "archer", "slinger", "champion", "leader"]
var problems: Array = []


func _ready() -> void:
	part_a()
	part_b()
	part_c()
	print("\n===== PROBLEMS FOUND: %d =====" % problems.size())
	for p in problems:
		print("  - ", p)
	get_tree().quit()


func new_sim(map := "plains") -> Sim:
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "Red", "civ": ""}, {"peer": -1, "name": "Blue", "civ": ""}], 777, {"map": map, "size": "small"})
	return s


## Wipe the map to a flat empty field for controlled tests.
func arena(s: Sim) -> void:
	for id in s.order.duplicate():
		s.kill(s.ents[id])
	for i in s.N * s.N:
		s.terrain[i] = 0
	for y in s.N:
		for x in s.N:
			s.astar.set_point_solid(Vector2i(x, y), false)
	s._pf_drop()          # (what is kept of the route grids: they were changed behind its back)
	s.winner = -2
	for p in s.players:
		p.alive = true


func expected_hits(s: Sim, a: Dictionary, t: Dictionary) -> int:
	var atk := s.stat(a, "attack")
	var bonus := 0.0
	for tag in s.tags_of(t):
		bonus += float(s.udef(a).get("bonus", {}).get(tag, 0))
	var dmg := maxi(1, int(round(atk + bonus - s.stat(t, "armor"))))
	return int(ceil(float(t.hp) / dmg))


# ================================================================ A
func part_a() -> void:
	print("===== A) every troop on its own =====")
	for u in Mods.data.units:
		var s := new_sim()
		arena(s)
		var p: Dictionary = s.players[0]
		p.res = {"food": 9999, "wood": 9999, "clay": 9999, "metal": 9999, "leather": 9999, "bricks": 9999, "research": 99}
		for t in Mods.data.techs:
			if not Mods.data.techs[t].has("civ"):
				pass
		p.techs["bronze_age"] = true
		s.recompute(0)
		# 1. train it at the building that makes it
		var bt := ""
		for b in Mods.data.buildings:
			if u in Mods.data.buildings[b].get("trains", []):
				bt = b
		var trained := false
		if bt != "":
			var b := s.spawn_building(0, bt, 10, 10, true)
			s.spawn_building(0, "house", 2, 2, true)
			s.spawn_building(0, "house", 2, 5, true)
			s.spawn_building(0, "house", 5, 2, true)
			s._update_pop()
			s.apply_cmd(1, {"t": "train", "b": b.id, "u": u})
			for i in 600:
				s.step()
				for id in s.order:
					if s.ents[id].k == "u" and s.ents[id].type == u:
						trained = true
				if trained:
					break
		# 2. fight a target dummy (a spearman that won't fight back: put it far from its own sight)
		arena(s)
		var a := s.spawn_unit(0, u, 10, 20)
		var dummy := s.spawn_unit(1, "villager", 18, 20)
		dummy.hp = 60
		var need := expected_hits(s, a, dummy)
		var cd := int(round(s.stat(a, "attack_cooldown", 1.5) * Sim.TPS))
		s.apply_cmd(1, {"t": "attack", "ids": [a.id], "tgt": dummy.id})
		var ticks := 0
		var min_dist := 1 << 30
		var hits := 0
		var last_hp: int = dummy.hp
		while s.ents.has(dummy.id) and ticks < 1200:
			s.step()
			ticks += 1
			if s.ents.has(dummy.id):
				if dummy.hp < last_hp:
					hits += 1
					last_hp = dummy.hp
					min_dist = mini(min_dist, s.dist_to(a, dummy))
		var killed := not s.ents.has(dummy.id)
		var rng := s.stat(a, "range", 1)
		var ok_range := rng <= 2.0 or min_dist >= int((rng - 1.0) * Sim.M)
		var walk_ticks := maxi(0, int((8.0 - maxf(rng, 1.0)) / s.stat(a, "speed", 1) * Sim.TPS))
		var expect_ticks := walk_ticks + (need - 1) * cd
		print("%-10s trained=%s  killed dummy=%s in %ds (expected ~%ds, %d hits)  attack range %.1f, closest hit from %.1f tiles" % [
			u, trained if bt != "" else "n/a", killed, ticks / Sim.TPS, expect_ticks / Sim.TPS, need, rng, min_dist / 1000.0])
		if bt != "" and not trained:
			problems.append("%s could not be trained at %s" % [u, bt])
		if not killed and s.stat(a, "attack") > 0:
			problems.append("%s failed to kill a target in 2 minutes" % u)
		if killed and ticks > expect_ticks * 1.6 + 40:
			problems.append("%s killed far slower than its stats say (%ds vs ~%ds)" % [u, ticks / Sim.TPS, expect_ticks / Sim.TPS])
		if not ok_range:
			problems.append("%s (ranged %.1f) walked into melee before shooting" % [u, rng])
	# healing champion
	var s2 := new_sim()
	arena(s2)
	var ch := s2.spawn_unit(0, "champion", 5, 5)
	ch.hp = 100
	for i in 300:
		s2.step()
	print("champion heal: 100 -> %d HP after 30s (stat %.1f/s)" % [ch.hp, s2.stat(ch, "heal_per_second")])
	if ch.hp <= 100:
		problems.append("champion did not heal")


# ================================================================ B
func battle(a_type: String, b_type: String, n_a := 6, n_b := 6, a_attacks := true) -> Dictionary:
	var s := new_sim()
	arena(s)
	var A := []
	var B := []
	for i in n_a:
		A.append(s.spawn_unit(0, a_type, 8 + i % 3, 18 + i / 3))
	for i in n_b:
		B.append(s.spawn_unit(1, b_type, 20 + i % 3, 18 + i / 3))
	# side A is ordered to attack the nearest enemy; side B is idle and must react by itself
	if a_attacks:
		s.apply_cmd(1, {"t": "attack", "ids": A.map(func(u): return u.id), "tgt": B[0].id})
	else:
		s.apply_cmd(1, {"t": "attack", "ids": A.map(func(u): return u.id), "tgt": B[0].id})
		s.apply_cmd(-1, {"t": "attack", "ids": B.map(func(u): return u.id), "tgt": A[mini(2, A.size() - 1)].id})
	var idle_near := 0
	var t := 0
	while t < 1800:
		s.step()
		t += 1
		var alive_a := A.filter(func(u): return s.ents.has(u.id))
		var alive_b := B.filter(func(u): return s.ents.has(u.id))
		if alive_a.is_empty() or alive_b.is_empty():
			break
		# a military unit standing idle with an enemy inside its attack range is a bug
		if t % 5 == 0:
			for u in alive_a + alive_b:
				if u.st != "idle":
					continue
				var foes := alive_b if u.owner == 0 else alive_a
				for f in foes:
					if s.dist_to(u, f) <= int(s.stat(u, "range", 1) * Sim.M) + 300:
						idle_near += 1
						break
	var sa := A.filter(func(u): return s.ents.has(u.id))
	var sb := B.filter(func(u): return s.ents.has(u.id))
	return {"t": t, "a": sa.size(), "b": sb.size(), "idle": idle_near}


func part_b() -> void:
	print("\n===== B) 6 v 6 matchups (row attacks, column defends) =====")
	var types := ["spearman", "axeman", "archer", "slinger"]
	var header := "%-10s" % ""
	for b in types:
		header += "%-16s" % b
	print(header)
	for a in types:
		var line := "%-10s" % a
		for b in types:
			var r := battle(a, b)
			var res := "draw" if r.a == 0 and r.b == 0 else ("WIN %d left" % r.a if r.b == 0 else ("lose %d" % r.b if r.a == 0 else "timeout"))
			line += "%-16s" % ("%s %ds" % [res, r.t / Sim.TPS])
			if r.idle > 20:
				problems.append("%s attacking %s: units stood idle next to enemies (%d checks)" % [a, b, r.idle])
			if r.a > 0 and r.b > 0:
				problems.append("%s vs %s: fight never finished" % [a, b])
		print(line)
	print("\n----- fair fights: both sides charge (balance) -----")
	print(header)
	for a in types:
		var line2 := "%-10s" % a
		for b in types:
			var r := battle(a, b, 6, 6, false)
			var res := "draw" if r.a == 0 and r.b == 0 else ("WIN %d left" % r.a if r.b == 0 else ("lose %d" % r.b if r.a == 0 else "timeout"))
			line2 += "%-16s" % ("%s %ds" % [res, r.t / Sim.TPS])
			if r.idle > 20:
				problems.append("%s vs %s (both charging): idle units next to enemies (%d)" % [a, b, r.idle])
		print(line2)
	# champion vs a squad, leader vs a squad
	for hero in ["champion", "leader"]:
		for squad in [3, 6]:
			var r := battle(hero, "spearman", 1, squad)
			print("%s alone vs %d spearmen: %s after %ds" % [hero, squad, "hero wins" if r.b == 0 else "spearmen win", r.t / Sim.TPS])
	# defenders that are attacked by ranged units from outside their sight must still react
	var r2 := battle("archer", "spearman", 6, 6)
	print("archers attack idle spearmen -> idle-near-enemy checks: %d" % r2.idle)


# ================================================================ C
func part_c() -> void:
	print("\n===== C) raiding a computer player =====")
	for diff in ["easy", "normal", "hard"]:
		var s := Sim.new(Mods.data, [{"peer": 1, "name": "Raider", "civ": ""}, {"peer": -1, "name": "AI", "civ": ""}], 99, {"map": "plains", "size": "small"})
		var ai := SimpleAI.new(1, -1, diff)
		# let the AI build up for 7 minutes while the raider does nothing
		for t in 4200:
			if (s.tick + 1 + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					s.apply_cmd(-1, c)
			if (s.tick + 1 + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					s.apply_cmd(-1, c)
			s.step()
		var tc := {}
		var ai_army := 0
		for id in s.order:
			var e: Dictionary = s.ents[id]
			if e.owner == 1 and e.k == "b" and s.bdef(e).get("is_capital", false):
				tc = e
			if e.owner == 1 and s.is_military(e):
				ai_army += 1
		if tc.is_empty():
			problems.append("%s AI had no village center after 7 minutes" % diff)
			continue
		# raid: 10 spearmen appear near the AI village and attack its village center
		var raid := []
		for i in 10:
			var spot := s.nearest_free(Vector2i(tc.tx + 7 + i % 3, tc.ty + 7 + i / 3))
			raid.append(s.spawn_unit(0, "spearman", spot.x, spot.y))
		s.apply_cmd(1, {"t": "attack", "ids": raid.map(func(u): return u.id), "tgt": tc.id})
		var first_response := -1
		var tc_shots := 0
		var hp0: int = tc.hp
		var t := 0
		while t < 1200:
			if (s.tick + 1 + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					s.apply_cmd(-1, c)
			if (s.tick + 1 + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					s.apply_cmd(-1, c)
			var shots_before := s.shots.size()
			s.step()
			t += 1
			for sh in s.shots.slice(shots_before):
				if Vector2i(sh[0]) == s.center_milli(tc):
					tc_shots += 1
			if first_response < 0:
				for id in s.order:
					var e: Dictionary = s.ents[id]
					if e.owner == 1 and s.is_military(e) and e.st == "attack":
						var tg: Dictionary = s.ents.get(e.tgt, {})
						if not tg.is_empty() and tg.owner == 0:
							first_response = t
							break
			if raid.filter(func(u): return s.ents.has(u.id)).is_empty():
				break
		var left := raid.filter(func(u): return s.ents.has(u.id)).size()
		var tc_alive := s.ents.has(tc.id)
		print("%-6s AI (army %d): defended within %s, village center fired %d times, raid survivors %d/10, VC %s (%d -> %d HP)" % [
			diff, ai_army, ("%.1fs" % (first_response / 10.0)) if first_response >= 0 else "NEVER", tc_shots, left,
			"standing" if tc_alive else "DESTROYED", hp0, tc.hp if tc_alive else 0])
		if ai_army > 0 and (first_response < 0 or first_response > 100):
			problems.append("%s AI took too long (or never) to defend against a raid" % diff)
		if tc_shots != 0:
			problems.append("%s AI village center shot at raiders (it shouldn't defend itself)" % diff)
