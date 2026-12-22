extends "res://scripts/sim/sim_economy.gd"
## Buildings each tick: towers, production queues, training, research, upgrades.

const GARRISON_HEIGHT := 1500   # milli-tiles of extra reach for those shooting from inside a tower

func _bflag(type: String) -> int:
	var f = _bflags.get(type)
	if f == null:
		var d: Dictionary = D["buildings"].get(type, {})
		f = (1 if float(d.get("attack", 0)) > 0 else 0) \
			| (2 if d.has("research_per_min") or d.has("research_per_worker") else 0) \
			| (4 if d.has("generates") else 0)
		_bflags[type] = f
	return f


func _update_building(b: Dictionary) -> void:
	if not b["done"]:
		return
	# those inside heal too (once a second)
	if (tick + b["id"]) % TPS == 0 and not b.get("garrison", []).is_empty():
		for u in b["garrison"]:
			_heal(u)
			_regen(u)
	if str(b.get("auto", "")) != "" and (tick + b["id"]) % 5 == 0:
		_auto_train(b)
	var flags := _bflag(b["type"])
	if flags == 0:
		if not b["queue"].is_empty():
			_work_queue(b)
		return
	# Research: Village Centers write it slowly, the Palace faster, more with scholars inside.
	# Counted in thousandths per minute so it comes out the same on every computer.
	var rpm := research_rate(b) if flags & 2 else 0.0
	if rpm > 0.0 and b["owner"] >= 0:
		b["racc"] = int(b.get("racc", 0)) + int(round(rpm * 1000.0))
		var per_point := TPS * 60 * 1000
		while b["racc"] >= per_point:
			b["racc"] -= per_point
			players[b["owner"]]["res"]["research"] = players[b["owner"]]["res"].get("research", 0) + 1
			stat_add(b["owner"], "research")
	# landmarks and the like: a steady trickle of something
	var gen: Dictionary = bdef(b).get("generates", {}) if flags & 4 else {}
	if not gen.is_empty() and b["owner"] >= 0:
		var every := maxi(1, int(round(float(gen.get("every", 1.0)) * TPS)))
		if (tick + b["id"]) % every == 0:
			for r in gen:
				if r != "every":
					players[b["owner"]]["res"][r] = players[b["owner"]]["res"].get(r, 0) + int(gen[r])
					stat_res(b["owner"], "made", r, int(gen[r]))
	if b["cd"] > 0:
		b["cd"] -= 1
	var atk := stat(b, "attack", 0) if flags & 1 else 0.0
	# a Village Center ("attack_needs_garrison") only shoots while someone shelters inside
	if atk > 0 and bdef(b).get("attack_needs_garrison", false) and b.get("garrison", []).is_empty():
		atk = 0.0
	# (a building looks from its middle but is shot at to its edge: its reach adds half its footprint,
	# so it reaches anything that can reach it from its own range)
	var half := size_of(b) * M / 2
	if atk > 0 and b["cd"] <= 0 and (tick + b["id"]) % 3 == 0:
		var foe := _find_enemy(b, int(stat(b, "range", 5) * M) + half, true)
		if not foe.is_empty() and foe["k"] == "u":
			_deal_damage(b, foe)
			b["cd"] = maxi(1, int(round(stat(b, "attack_cooldown", 2) * TPS)))
			# a Village Center shoots 1 more arrow for every 2 villagers sheltering inside (8 inside: 5)
			if bdef(b).get("attack_needs_garrison", false):
				for k in b.get("garrison", []).size() / 2:
					if foe.is_empty() or int(foe["hp"]) <= 0 or not ents.has(foe["id"]):
						foe = _find_enemy(b, int(stat(b, "range", 5) * M) + half, true)
						if foe.is_empty() or foe["k"] != "u" or int(foe["hp"]) <= 0:
							break
					_deal_damage(b, foe)
	# archers inside shoot too, each with their own bow, out to their own range + 1.5 tiles for the
	# height (not the tower's); villagers sheltering in a Village Center don't
	var g: Array = b.get("garrison", []) if atk > 0 and str(bdef(b).get("garrison_tag", "")) != "villager" else []
	if g.size() > 0:
		var foes := {}   # range in milli-tiles -> nearest foe at that range (lookup only, never iterated)
		for u in g:
			if u["cd"] > 0:
				u["cd"] -= 1
				continue
			var ur := int(stat(u, "range", 4) * M) + GARRISON_HEIGHT + half
			if not foes.has(ur):
				foes[ur] = _find_enemy(b, ur, true)
			var foe2: Dictionary = foes[ur]
			if foe2.is_empty() or foe2["k"] != "u" or foe2["hp"] <= 0:
				continue
			_deal_damage(u, foe2)
			var fc := center_milli(foe2)
			if (fc.x - u["x"]) - (fc.y - u["y"]) != 0:
				u["face"] = 1 if (fc.x - u["x"]) - (fc.y - u["y"]) > 0 else -1
			if foe2.get("tgt", 0) == u["id"]:
				foe2["tgt"] = b["id"]       # they can't reach the archer: they go for the tower
			u["cd"] = maxi(1, int(round(stat(u, "attack_cooldown", 1.5) * TPS)))
			u["act_tick"] = tick
	if b["queue"].is_empty():
		return
	_work_queue(b)


## Training, research, workshop goods and upgrades: the front of a building's queue.
## Auto-train (AUTO-1/2): keeps one of the chosen unit in this building's queue. Holds off (and says
## why, in b.auto_wait) while the houses are full or a material is short, and carries on by itself
## once there's room and enough.
func _auto_train(b: Dictionary) -> void:
	if not b["queue"].is_empty():
		return
	var slot: int = b["owner"]
	var what := unit_for(slot, str(b["auto"]))
	var ud: Dictionary = D["units"].get(what, {})
	if ud.is_empty() or not has_reqs(slot, ud.get("requires", [])):
		b["auto_wait"] = "locked"
		return
	if ud.has("max") and _count_units(slot, what) >= int(ud["max"]):
		b["auto_wait"] = "max"
		return
	# room for it once everything already queued is out
	var queued := 0
	for id in buildings_of(slot):
		for q in ents[id].get("queue", []):
			if q["k"] == "u":
				queued += int(pstat(slot, "unit:" + q["id"], "pop", 1))
	var upop := int(pstat(slot, "unit:" + what, "pop", 1))
	if players[slot]["pop"] + queued + upop > players[slot]["pop_cap"]:
		b["auto_wait"] = "housing"
		return
	var cost: Dictionary = unit_cost(slot, what)
	for r in cost:
		if int(players[slot]["res"].get(r, 0)) < int(cost[r]):
			b["auto_wait"] = r
			return
	pay(slot, cost)
	b["queue"].append({"k": "u", "id": what, "cost": cost})
	b["auto_wait"] = ""


func _work_queue(b: Dictionary) -> void:
	var q: Dictionary = b["queue"][0]
	var slot: int = b["owner"]
	if q["k"] == "u":
		var need := maxi(1, int(round(pstat(slot, "unit:" + q["id"], "train_time", 10) * TPS)))
		if b["qprog"] < need:
			b["qprog"] += 1
			return
		var upop := int(pstat(slot, "unit:" + q["id"], "pop", 1))
		if players[slot]["pop"] + upop > players[slot]["pop_cap"]:
			return   # waits for a house
		var spot := _spawn_spot(b)
		var u := spawn_unit(slot, q["id"], spot.x, spot.y)
		stat_add(slot, "troops_trained" if is_military(u) else "villagers_trained")
		players[slot]["pop"] += upop
		b["queue"].pop_front()
		b["qprog"] = 0
		if b["rally"].x >= 0:
			var on := occ[idx(b["rally"].x, b["rally"].y)] if inb(b["rally"].x, b["rally"].y) else 0
			var tgt := ent(on)
			if not tgt.is_empty() and udef(u).get("carry", 0) > 0 and _is_gatherable(u, tgt):
				u["st"] = "gather"
				u["tgt"] = tgt["id"]
			else:
				# to the spawn point, each new one a step aside from the last so they gather round the flag
				var ring := _formation(b["rally"], 9)
				if ring.size() > 1 and ring[0] == b["rally"]:
					ring.pop_front()      # (the flag's own tile stays clear, so you can see it)
				var k := int(b.get("rally_i", 0))
				b["rally_i"] = k + 1
				u["st"] = "move"
				set_path(u, ring[k % ring.size()])
	elif q["k"] == "g":
		var need := maxi(1, int(round(float(bdef(b).get("upgrade", {}).get("time", 10)) * TPS)))
		b["qprog"] += 1
		if b["qprog"] >= need:
			b["queue"].pop_front()
			b["qprog"] = 0
			_add_paid(b, q.get("cost", {}))
			upgrade_to(b, q["id"])
	elif q["k"] == "p":
		var pd: Dictionary = bdef(b).get("produces", {}).get(q["id"], {})
		var need := maxi(1, int(round(float(pd.get("time", 6)) * TPS * 100.0 / maxf(1.0, stat(b, "work_rate", 100.0)))))
		b["qprog"] += 1
		if b["qprog"] >= need:
			players[slot]["res"][q["id"]] = players[slot]["res"].get(q["id"], 0) + int(pd.get("amount", 10))
			stat_res(slot, "made", q["id"], int(pd.get("amount", 10)))
			b["queue"].pop_front()
			b["qprog"] = 0
	else:
		# (upgrades are instant now; an old queued one just finishes)
		b["queue"].pop_front()
		b["qprog"] = 0
		_learn(slot, q["id"], q["cost"])


## A player gets an upgrade: its effects apply at once, and the research spent on it counts
## towards founding a civilization.
func _learn(slot: int, tech: String, cost: Dictionary) -> void:
	players[slot]["techs"][tech] = true
	var was_ready := can_choose_civ(slot)
	players[slot]["tech_points"] += int(cost.get("research", 0))
	recompute(slot)
	emit_event(slot, "Researched %s." % D["techs"][tech].get("name", tech))
	_apply_unit_upgrade(slot, tech)
	if not was_ready and can_choose_civ(slot):
		emit_event(slot, "You can now found a civilization! Open the Upgrades window (T).")


## Tier 2: a researched "upgrades_unit" turns every unit of that type the player has (out in the
## world, in towers, and waiting in training queues) into the Elite version, keeping how hurt it is.
func _apply_unit_upgrade(slot: int, tech: String) -> void:
	var up: Dictionary = D["techs"].get(tech, {}).get("upgrades_unit", {})
	var from := str(up.get("from", ""))
	var to := str(up.get("to", ""))
	if from == "" or not D["units"].has(to):
		return
	var n := 0
	for id in active:
		var e: Dictionary = ents[id]
		if e["owner"] != slot:
			continue
		if e["k"] == "u" and e["type"] == from:
			_retype_unit(e, to)
			n += 1
		elif e["k"] == "b":
			for g in e.get("garrison", []):
				if g["type"] == from:
					_retype_unit(g, to)
					n += 1
			for q in e["queue"]:
				if q["k"] == "u" and q["id"] == from:
					q["id"] = to
	if n > 0:
		emit_event(slot, "%d %s upgraded to %s." % [n, D["units"][from].get("name", from), D["units"][to].get("name", to)])


func _retype_unit(e: Dictionary, to: String) -> void:
	var old_max := maxi(1, max_hp(e))
	e["type"] = to
	_bver += 1
	_slot_drop(int(e.get("id", 0)))      # (two of the fields below have slots)
	e.erase("key")       # cached stat key, speed and military flag belong to the old type
	e.erase("spd")
	e.erase("mil")
	e["hp"] = clampi(int(e["hp"]) * max_hp(e) / old_max, 1, max_hp(e))


## Turn a building into its upgraded version in place, keeping how damaged it is.
func upgrade_to(b: Dictionary, to: String) -> void:
	if not D["buildings"].has(to) or b["type"] == to:
		return
	var frac := float(b["hp"]) / maxf(1.0, max_hp(b))
	b["type"] = to
	_bver += 1
	b["key"] = key_of(b)
	b["hp"] = maxi(1, int(round(frac * max_hp(b))))
	var mate = ents.get(int(b.get("pair", 0)))
	if mate != null:
		upgrade_to(mate, to)


func _spawn_spot(b: Dictionary) -> Vector2i:
	var n := size_of(b)
	# prefer the front (bottom) side of the building
	for c in [Vector2i(b["tx"] + n / 2, b["ty"] + n), Vector2i(b["tx"] + n, b["ty"] + n / 2), Vector2i(b["tx"] + n, b["ty"] + n)]:
		if walkable(c):
			return c
	return nearest_free(Vector2i(b["tx"] + n, b["ty"] + n), 10)


# ------------------------------------------------------------------ demolishing
## What a player gets back for pulling down their own building: half of what they paid for it
## (and its upgrade), rounded down. Both halves of a gate count together. Buildings nobody paid for
## (the ones you start with) give nothing back.
func demolish_refund(b: Dictionary) -> Dictionary:
	var paid := {}
	for e in [b, ent(int(b.get("pair", 0)))]:
		for r in e.get("paid", {}):
			paid[r] = int(paid.get(r, 0)) + int(e["paid"][r])
	var back := {}
	for r in paid:
		if int(paid[r]) / 2 > 0:
			back[r] = int(paid[r]) / 2
	return back


## Pulls down one of the player's buildings, built or still going up: half its cost back, plus anything
## still waiting in its queue as if cancelled (in full, the one under way only in part). Returns the half given back.
func demolish(slot: int, b: Dictionary) -> Dictionary:
	if b.is_empty() or b["k"] != "b" or b["owner"] != slot or bdef(b).has("ruin"):
		return {}
	var back := demolish_refund(b)
	for e in [b, ent(int(b.get("pair", 0)))]:
		var qs: Array = e.get("queue", [])
		for i in qs.size():
			pay(slot, queue_refund(e, i), -1)
	if b.get("cbatch", false) and bdef(b).has("crafts"):
		pay(slot, bdef(b).crafts.values()[0].get("cost", {}), -1)       # (the batch in the kiln)
	pay(slot, back, -1)
	kill(b)
	return back


## What cancelling item i of b's queue gives back: all of it if it hasn't started; once under way, only
## the share of the time still to go (whole numbers, rounded down). (Cancel and demolish alike.)
func queue_refund(b: Dictionary, i: int) -> Dictionary:
	var back: Dictionary = b["queue"][i].get("cost", {})
	if i == 0 and int(b.get("qprog", 0)) > 0:
		var need := maxi(1, _queue_need(b, b["queue"][0]))
		var left := maxi(0, need - int(b["qprog"]))
		var part := {}
		for r in back:
			part[r] = int(back[r]) * left / need
		back = part
	return back


func _add_paid(b: Dictionary, cost: Dictionary) -> void:
	if cost.is_empty():
		return
	var p: Dictionary = b.get("paid", {})
	for r in cost:
		p[r] = int(p.get(r, 0)) + int(cost[r])
	b["paid"] = p
