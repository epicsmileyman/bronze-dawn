extends "res://scripts/sim/sim_move.gd"
## Player commands (apply_cmd): every action a player or AI can take.


func apply_cmd(peer: int, c: Dictionary) -> void:
	if _n_commands != null: return _n_commands.apply_cmd(self, peer, c)
	if not peer_slot.has(peer):
		return
	var slot: int = peer_slot[peer]
	if not players[slot]["alive"]:
		return
	var t: String = str(c.get("t", ""))
	var us := _own_units(slot, c.get("ids", []))
	# any new order (except queueing another building) forgets the villager's build list
	if t in ["move", "stop", "gather", "attack", "work"] or (t == "build" and not c.get("q", false)):
		for u in us:
			u["bq"] = []
	# any order you give yourself replaces a call to arms (they won't wander back to the old job)
	if t in ["move", "stop", "gather", "attack", "work", "build", "wall", "garrison"]:
		for u in us:
			u["prev"] = {}
	match t:
		"move":
			var dest := Vector2i(int(c["x"]), int(c["y"]))
			var spots := _formation(dest, us.size())
			for i in us.size():
				var u: Dictionary = us[i]
				u["st"] = "move"
				u["tgt"] = 0
				set_path(u, spots[i])
				if str(u.get("stance", "")) == "guard":
					u["gpt"] = spots[i]          # guarding: wherever they're sent is the spot they guard
		"stance":
			# soldiers' stance (CMB-1): "guard" (Guard Area, the spot they're on), "aggressive", "" (normal)
			var st := str(c.get("s", ""))
			if not st in ["", "guard", "aggressive"]:
				return
			for u in us:
				if not is_military(u) or udef(u).get("can_build", false):
					continue
				u["stance"] = st
				if st == "guard":
					u["gpt"] = tile_of(u) if u["st"] != "move" or u["path"].is_empty() else u["path"][u["path"].size() - 1]
		"stop":
			for u in us:
				u["st"] = "idle"
				u["path"] = []
		"attack":
			us = us.filter(func(u): return not u.get("slave", false))     # (slaves can't fight)
			var tg := ent(int(c["tgt"]))
			if tg.is_empty() or not is_enemy(slot, tg["owner"]):
				return
			for u in us:
				u["st"] = "attack"
				u["tgt"] = tg["id"]
				u["path"] = []
		"gather":
			var tg := ent(int(c["tgt"]))
			if tg.is_empty() or (tg["k"] == "r" and D["resources"].get(tg["type"], {}).get("obstacle", false)):
				return
			for u in us:
				if udef(u).get("carry", 0) > 0:
					u["st"] = "gather"
					u["tgt"] = tg["id"]
					u["gather_t"] = _rtype(tg) if tg["k"] == "r" or bdef(tg).has("resource") else ""      # what they were sent for (if it runs out before they get any)
					u["path"] = []
					u["timer"] = 0
					u.erase("field")
					u.erase("wx")
		"work":
			var tg := ent(int(c["tgt"]))
			if tg.is_empty() or tg["k"] != "b" or tg["owner"] != slot:
				return
			# a finished workshop (the kiln): villagers go and work it, as many as it has room for (JOB-1)
			if tg["done"] and bdef(tg).has("crafts"):
				var room: int = int(bdef(tg).get("max_workers", 1)) - claims.get(tg["id"], []).filter(func(id): return not us.any(func(u): return u["id"] == id)).size()
				for u in us:
					if room <= 0 or int(udef(u).get("carry", 0)) <= 0:
						continue
					u["st"] = "craft"
					u["tgt"] = tg["id"]
					u["bq"] = []
					u["path"] = []
					room -= 1
				return
			for u in us:
				if udef(u).get("can_build", false):
					u["st"] = "build"
					u["tgt"] = tg["id"]
					u["bq"] = []          # (the rest of its wall, if it's part of one: see _next_in_job)
					u["path"] = []
		"build":
			var bt: String = str(c.get("b", ""))
			if not D["buildings"].has(bt) or D["buildings"][bt].has("ruin") or D["buildings"][bt].get("hidden", false):
				return          # (ruins and stone houses are never built from scratch)
			var builders := us.filter(func(u): return can_unit_build(u, bt))
			if builders.is_empty():
				return
			var cost: Dictionary = build_cost(slot, bt)
			if not can_place(slot, bt, int(c["x"]), int(c["y"])) or not can_afford(slot, cost):
				return
			# a gate: two tiles, worked out before anything is pulled down
			var gt: Array = []
			if int(D["buildings"][bt].get("span", 1)) > 1:
				var gr := int(c.get("r", 0)) & 1
				gt = gate_tiles(slot, bt, int(c["x"]), int(c["y"]), gr)
				if gt.size() < 2:
					gt = gate_tiles(slot, bt, int(c["x"]), int(c["y"]), 1 - gr)
			pay(slot, cost)
			var old := wall_piece_at(slot, int(c["x"]), int(c["y"])) if D["buildings"][bt].get("on_wall", false) else {}
			if not old.is_empty():
				kill(old)
			var b: Dictionary
			if gt.size() == 2:
				b = _spawn_gate(slot, bt, gt, false)
			else:
				b = spawn_building(slot, bt, int(c["x"]), int(c["y"]), false)
			if not b.is_empty():
				b["paid"] = cost.duplicate()          # (half comes back if it's demolished)
			# which way it faces (0-3, a quarter turn each), chosen with R while placing; only the picture
			if int(c.get("r", 0)) & 3 and gt.size() < 2 and not D["buildings"][bt].get("line", false) and not D["buildings"][bt].has("connect_sprites"):
				b["rot"] = int(c.get("r", 0)) & 3
			for u in builders:
				# shift-placed while already building: add it to the list, build it next
				if c.get("q", false) and u["st"] == "build" and _is_site(u, ent(u["tgt"])):
					u["bq"].append(b["id"])
					continue
				u["st"] = "build"
				u["tgt"] = b["id"]
				u["path"] = []
		"build_many":
			# a row of buildings dragged out in one go (houses, CON-4): each spot placed and paid for if it
			# can be, all one job for the builders (like a wall)
			var bt: String = str(c.get("b", ""))
			if not D["buildings"].has(bt) or not D["buildings"][bt].get("drag_row", false):
				return
			var builders := us.filter(func(u): return can_unit_build(u, bt))
			var spots: Array = c.get("spots", [])
			if builders.is_empty() or spots.is_empty() or spots.size() > 40:
				return
			var placed := []
			for sp in spots:
				if not (sp is Array) or sp.size() < 2:
					continue
				var cost: Dictionary = build_cost(slot, bt)
				if not can_place(slot, bt, int(sp[0]), int(sp[1])) or not can_afford(slot, cost):
					continue
				pay(slot, cost)
				var b := spawn_building(slot, bt, int(sp[0]), int(sp[1]), false)
				if b.is_empty():
					pay(slot, cost, -1)
					continue
				b["paid"] = cost.duplicate()
				if int(c.get("r", 0)) & 3:
					b["rot"] = int(c.get("r", 0)) & 3
				placed.append(b["id"])
			if placed.is_empty():
				return
			for id in placed:
				ents[id]["job"] = placed[0]
			for k in builders.size():
				var u: Dictionary = builders[k]
				var start := k * placed.size() / builders.size()
				var mine := placed.slice(start) + placed.slice(0, start)
				if c.get("q", false) and u["st"] == "build" and _is_site(u, ent(u["tgt"])):
					u["bq"].append_array(mine)
					continue
				u["st"] = "build"
				u["tgt"] = mine[0]
				u["bq"] = mine.slice(1)
				u["path"] = []
		"to_arms":
			# call to arms: villagers drop what they're doing and fight the nearest enemies, then go
			# back to work once it's clear. {ids} = these villagers, or {all: true} = every villager.
			var who := us
			if c.get("all", false):
				who = []
				for id in active:
					var e: Dictionary = ents[id]
					if e["k"] == "u" and e["owner"] == slot:
						who.append(e)
			var called := 0
			for u in who:
				if not "civilian" in udef(u).get("tags", []) or int(udef(u).get("carry", 0)) <= 0 or u.get("slave", false):
					continue
				var foe := _find_enemy(u, ARMS_RADIUS * M, true)
				if foe.is_empty():
					continue
				if u["st"] != "attack" or u.get("prev", {}).is_empty():
					u["prev"] = {"st": u["st"], "tgt": u["tgt"], "bq": u.get("bq", []).duplicate()}
				u["st"] = "attack"
				u["tgt"] = foe["id"]
				u["path"] = []
				called += 1
			emit_event(slot, "To arms! %d villager%s fighting." % [called, "" if called == 1 else "s"] if called > 0 else "No enemies close to your villagers.")
		"back_to_work":
			var who := us
			if c.get("all", false):
				who = []
				for id in active:
					var e: Dictionary = ents[id]
					if e["k"] == "u" and e["owner"] == slot:
						who.append(e)
			for u in who:
				if not u.get("prev", {}).is_empty():
					_back_to_work(u)
		"garrison":
			# archers into a tower: {ids, tgt}
			var tw := ent(int(c.get("tgt", 0)))
			if not can_garrison(slot, tw):
				return
			for u in us:
				if unit_fits(tw, u):
					u["st"] = "garrison"
					u["tgt"] = tw["id"]
					u["path"] = []
					u["bq"] = []
		"ungarrison":
			# let one (u = its id) or everyone (no u) out of a tower
			var tw := ent(int(c.get("b", 0)))
			if tw.is_empty() or tw["k"] != "b" or tw["owner"] != slot:
				return
			var who := int(c.get("u", 0))
			eject(tw, who)
		"lock":
			# close (on = true) or open the gates of a gated bridge or a wall gate: {ids, on}.
			# A whole bridge (and both halves of a gate) open and close together.
			var on := bool(c.get("on", true))
			var todo := []
			for bid in c.get("ids", []):
				var g := ent(int(bid))
				if not g.is_empty() and g["k"] == "b" and g["owner"] == slot and bdef(g).get("gate", false):
					todo.append(g)
			var seen := {}
			while not todo.is_empty():
				var g: Dictionary = todo.pop_back()
				if seen.has(g["id"]):
					continue
				seen[g["id"]] = true
				g["locked"] = on
				_occupy(g["tx"], g["ty"], 1, g["id"])
				var mate := ent(int(g.get("pair", 0)))
				if not mate.is_empty():
					todo.append(mate)
				if bdef(g).get("bridge", false):
					for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var nt: Vector2i = Vector2i(g["tx"], g["ty"]) + o
						if inb(nt.x, nt.y):
							var n := ent(occ[idx(nt.x, nt.y)])
							if not n.is_empty() and n["k"] == "b" and n["type"] == g["type"] and n["owner"] == g["owner"]:
								todo.append(n)
			if seen.size() > 0:
				emit_event(slot, "Gates %s." % ("closed: nobody gets through" if on else "opened"))
		"wall":
			# a whole line of wall pieces from one click to another: {b, pts: [[x, y], ...]}
			var bt := str(c.get("b", ""))
			if not D["buildings"].has(bt) or not D["buildings"][bt].get("line", false):
				return
			var builders := us.filter(func(u): return can_unit_build(u, bt))
			var pts: Array = c.get("pts", [])
			if builders.is_empty() or pts.size() > 300:
				return
			var is_bridge: bool = D["buildings"][bt].get("bridge", false)
			var brot := 0
			if is_bridge:
				# a bridge runs straight across, along x or along y, and is built from the builders' bank
				pts = pts.filter(func(pt): return pt is Array and pt.size() >= 2)
				if pts.is_empty():
					return
				var p0: Array = pts[0]
				var p1: Array = pts[pts.size() - 1]
				brot = 0 if absi(int(p1[0]) - int(p0[0])) >= absi(int(p1[1]) - int(p0[1])) else 1
				pts = pts.filter(func(pt): return int(pt[1]) == int(p0[1]) if brot == 0 else int(pt[0]) == int(p0[0]))
				var bc := Vector2i(builders[0].x, builders[0].y)
				var a0 := Vector2i(int(pts[0][0]) * M, int(pts[0][1]) * M)
				var a1 := Vector2i(int(pts[pts.size() - 1][0]) * M, int(pts[pts.size() - 1][1]) * M)
				if (a1 - bc).length_squared() < (a0 - bc).length_squared():
					pts.reverse()
			var placed := []
			for pt in pts:
				if not (pt is Array) or pt.size() < 2:
					continue
				var x := int(pt[0])
				var y := int(pt[1])
				if not can_place(slot, bt, x, y):
					continue
				var cost: Dictionary = build_cost(slot, bt)
				if not can_afford(slot, cost):
					emit_event(slot, "Not enough resources for the whole wall: %d pieces placed." % placed.size())
					break
				pay(slot, cost)
				var b := spawn_building(slot, bt, x, y, false)
				if not b.is_empty():
					b["paid"] = cost.duplicate()
					if is_bridge:
						b["rot"] = brot
					placed.append(b["id"])
			if placed.is_empty():
				return
			# one drag = one job: whoever works on any piece of it carries on to the rest (CON-3)
			for id in placed:
				ents[id]["job"] = placed[0]
			if is_bridge:
				# everyone works on it from the bank outwards, piece by piece (the next piece can only be
				# reached once the one before is done)
				for u in builders:
					if c.get("q", false) and u["st"] == "build" and _is_site(u, ent(u["tgt"])):
						u["bq"].append_array(placed)
						continue
					u["st"] = "build"
					u["tgt"] = placed[0]
					u["bq"] = placed.slice(1)
					u["path"] = []
				return
			# each builder starts at a different spot along the line and works round it
			for k in builders.size():
				var u: Dictionary = builders[k]
				var start := k * placed.size() / builders.size()
				var mine := placed.slice(start) + placed.slice(0, start)
				if c.get("q", false) and u["st"] == "build" and _is_site(u, ent(u["tgt"])):
					u["bq"].append_array(mine)
					continue
				u["st"] = "build"
				u["tgt"] = mine[0]
				u["bq"] = mine.slice(1)
				u["path"] = []
		"upgrade":
			# wooden walls, gates and towers -> brick (one or many at once)
			var ids: Array = c.get("ids", [])
			if ids.size() > 500:
				return
			var started := 0
			var taken := {}
			for bid in ids:
				var b := ent(int(bid))
				if b.is_empty() or b["k"] != "b" or b["owner"] != slot or not b["done"] or not b["queue"].is_empty():
					continue
				# a gate is upgraded once, both halves together
				if taken.has(b["id"]) or (b.has("pair") and not ent(int(b["pair"])).get("queue", []).is_empty()):
					continue
				if b.has("pair"):
					taken[int(b["pair"])] = true
				var up: Dictionary = bdef(b).get("upgrade", {})
				if up.is_empty() or not D["buildings"].has(str(up.get("to", ""))):
					continue
				# some upgrades need a research first (Stone Housing), and some go one building at a time
				if str(up.get("requires", "")) != "" and not players[slot]["techs"].has(str(up["requires"])):
					continue
				if up.get("one_at_a_time", false) and started > 0:
					break
				var ucost: Dictionary = up.get("cost", {})
				if not can_afford(slot, ucost):
					emit_event(slot, "Not enough resources to upgrade them all (%d started)." % started)
					break
				pay(slot, ucost)
				b["queue"].append({"k": "g", "id": str(up["to"]), "cost": ucost})
				b["qprog"] = 0
				started += 1
		"trade":
			# swap one material for another at a market
			var give_r := str(c.get("give", ""))
			var get_r := str(c.get("get", ""))
			var n := int(c.get("n", 0))
			if not give_r in tradeable() or not get_r in tradeable() or give_r == get_r or n <= 0 or n > 10000:
				return
			if not has_market(slot) or players[slot]["res"].get(give_r, 0) < n:
				return
			var tr := _trade_run(give_r, get_r, n)
			var out: int = tr[0]
			if out <= 0:
				return
			players[slot]["res"][give_r] -= n
			players[slot]["res"][get_r] = players[slot]["res"].get(get_r, 0) + out
			# the trade moved the prices slice by slice (_trade_run); keep where they ended
			prices[give_r] = int(tr[1])
			prices[get_r] = int(tr[2])
		"send":
			# give materials to another player (needs a market)
			var to := int(c.get("to", -1))
			var r := str(c.get("r", ""))
			var n := int(c.get("n", 0))
			if to < 0 or to >= players.size() or to == slot or not players[to]["alive"] or not r in tradeable():
				return
			if is_enemy(slot, to):     # only to teammates (no feeding an enemy, or a friend in a free-for-all)
				emit_event(slot, "You can only send materials to a teammate.")
				return
			if n <= 0 or n > 10000 or not has_market(slot) or players[slot]["res"].get(r, 0) < n:
				return
			if n < SEND_MIN:
				emit_event(slot, "Send at least %d at a time." % SEND_MIN)
				return
			# the carriers take a cut: SEND_FEE% of it (rounded up) is lost on the way
			var fee := (n * SEND_FEE + 99) / 100
			players[slot]["res"][r] -= n
			players[to]["res"][r] = players[to]["res"].get(r, 0) + n - fee
			var rn: String = D["game"].get("resource_info", {}).get(r, {}).get("name", r)
			emit_event(to, "%s sent you %d %s." % [players[slot]["name"], n - fee, rn.to_lower()])
			emit_event(slot, "Sent %d %s to %s (%d lost on the way)." % [n - fee, rn.to_lower(), players[to]["name"], fee])
		"produce":
			# make goods at a workshop (e.g. bricks at a kiln)
			var b := ent(int(c.get("b", 0)))
			if b.is_empty() or b["k"] != "b" or b["owner"] != slot or not b["done"] or b["queue"].size() >= 5:
				return
			var what := str(c.get("what", ""))
			var pd: Dictionary = bdef(b).get("produces", {}).get(what, {})
			if pd.is_empty() or not can_afford(slot, pd.get("cost", {})):
				return
			pay(slot, pd["cost"])
			b["queue"].append({"k": "p", "id": what, "cost": pd["cost"]})
		"train", "research":
			var b := ent(int(c.get("b", 0)))
			# upgrades no building researches (the general ones) are bought straight from the Upgrades window
			if t == "research" and tech_buildings(str(c.get("tech", ""))).is_empty():
				_research_anywhere(slot, str(c.get("tech", "")))
				return
			if b.is_empty() or b["k"] != "b" or b["owner"] != slot or not b["done"] or (t == "train" and b["queue"].size() >= 5):
				return
			var d: Dictionary = bdef(b)
			var what: String = str(c.get("u" if t == "train" else "tech", ""))
			if t == "train":
				# asking for a unit or its Elite version both work; you get whichever you've unlocked
				var base: String = str(D["units"].get(what, {}).get("upgraded_from", what))
				if not base in d.get("trains", []) or not D["units"].has(base):
					return
				what = unit_for(slot, base)
				var ud: Dictionary = D["units"][what]
				if not has_reqs(slot, ud.get("requires", [])) or not rule_allows(ud):
					return
				if ud.has("max") and _count_units(slot, what) >= int(ud["max"]):
					return
				var cost: Dictionary = unit_cost(slot, what)
				if not can_afford(slot, cost):
					return
				pay(slot, cost)
				b["queue"].append({"k": "u", "id": what, "cost": cost})
			else:
				if not what in d.get("researches", []) or not D["techs"].has(what):
					return
				var td: Dictionary = D["techs"][what]
				if players[slot]["techs"].has(what) or _tech_queued(slot, what) or not has_reqs(slot, td.get("requires", [])):
					return
				if not tech_allowed(slot, what):
					return
				# upgrades cost research points only and take effect at once
				var cost: Dictionary = td.get("cost", {})
				if not can_afford(slot, cost):
					return
				pay(slot, cost)
				_learn(slot, what, cost)
		"auto_train":
			# keep training this unit here (AUTO-1/2): {b, u} ("" stops it)
			var b := ent(int(c.get("b", 0)))
			if b.is_empty() or b["k"] != "b" or b["owner"] != slot or not b["done"]:
				return
			var base := str(c.get("u", ""))
			if base != "" and not base in bdef(b).get("trains", []):
				return
			b["auto"] = base
			b["auto_wait"] = ""
		"cancel":
			var b := ent(int(c.get("b", 0)))
			if b.is_empty() or b["k"] != "b" or b["owner"] != slot or b["queue"].is_empty():
				return
			var i := clampi(int(c.get("i", b["queue"].size() - 1)), 0, b["queue"].size() - 1)
			# all back if it hasn't started; once under way, only the share of the time still to go
			pay(slot, queue_refund(b, i), -1)
			b["queue"].remove_at(i)
			if i == 0:
				b["qprog"] = 0
		"rally":
			var b := ent(int(c.get("b", 0)))
			if not b.is_empty() and b["k"] == "b" and b["owner"] == slot:
				b["rally"] = Vector2i(int(c["x"]), int(c["y"]))     # (-1, -1): no spawn point
				b["rally_i"] = 0
		"delete":
			# units are just gone; a building is demolished: half of what it cost comes back
			var back := {}
			var names := []
			for id in c.get("ids", []):
				var e := ent(int(id))
				if not e.is_empty() and e["owner"] == slot:
					if e["k"] == "b":
						var nm: String = str(bdef(e).get("name", e["type"]))
						var got := demolish(slot, e)
						if not got.is_empty() or not ents.has(e["id"]):
							names.append(nm)
						for r in got:
							back[r] = int(back.get(r, 0)) + int(got[r])
					else:
						if e.get("freev", false):
							players[slot]["free_n"] = FREE_VILLAGER_MAX     # (a free villager thrown away: no more of them)
						kill(e)
			if names.size() > 0:
				var parts := []
				for r in back:
					parts.append("%d %s" % [back[r], r])
				emit_event(slot, "%s demolished%s." % [names[0] if names.size() == 1 else "%d buildings" % names.size(),
					(": got back " + ", ".join(parts)) if parts.size() else ""])
		"choose_civ":
			var civ: String = str(c.get("civ", ""))
			if not can_choose_civ(slot) or not D["civs"].has(civ) or not D["civs"][civ].get("selectable", true):
				return
			players[slot]["civ"] = civ
			recompute(slot)
			emit_event(-1, "%s founded the %s!" % [players[slot]["name"], D["civs"][civ].get("name", civ)])
		"resign":
			players[slot]["alive"] = false
			emit_event(-1, "%s resigned." % players[slot]["name"])
			_go_awol(slot)


## Units that only exist under a lobby rule ("rule": "slavery" -> the Slaver).
func rule_allows(ud: Dictionary) -> bool:
	if _n_commands is RefCounted: return _n_commands.rule_allows(self, ud)
	match str(ud.get("rule", "")):
		"":
			return true
		"slavery":
			return slavery_on
	return false


func _own_units(slot: int, ids) -> Array:
	if _n_commands != null: return _n_commands.own_units(self, slot, ids)
	var out := []
	if typeof(ids) != TYPE_ARRAY:
		return out
	for id in ids:
		var e := ent(int(id))
		if not e.is_empty() and e["k"] == "u" and e["owner"] == slot and e["st"] != "drown":
			out.append(e)
	return out


func _formation(dest: Vector2i, n: int) -> Array:
	if _n_commands != null: return _n_commands.formation(self, dest, n)
	var out := []
	var r := 0
	while out.size() < n and r < 10:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t := Vector2i(dest.x + dx, dest.y + dy)
				if walkable(t) and out.size() < n:
					out.append(t)
		r += 1
	while out.size() < n:
		out.append(dest)
	return out


func _count_units(slot: int, type: String) -> int:
	if _n_commands != null: return _n_commands.count_units(self, slot, type)
	var n := 0
	for id in active:
		var e: Dictionary = ents[id]
		if e["owner"] == slot:
			if e["k"] == "u" and e["type"] == type:
				n += 1
			elif e["k"] == "b":
				for u in e.get("garrison", []):
					if u["type"] == type:
						n += 1
				for q in e["queue"]:
					if q["k"] == "u" and q["id"] == type:
						n += 1
	return n


## The building types that research this upgrade ([] = none: bought from the Upgrades window).
func tech_buildings(tech: String) -> Array:
	if _n_commands != null: return _n_commands.tech_buildings(self, tech)
	var out := []
	for bt in D["buildings"]:
		if tech in D["buildings"][bt].get("researches", []):
			out.append(bt)
	return out


func _research_anywhere(slot: int, tech: String) -> void:
	if _n_commands != null: return _n_commands.research_anywhere(self, slot, tech)
	if not D["techs"].has(tech) or players[slot]["techs"].has(tech) or not has_reqs(slot, D["techs"][tech].get("requires", [])):
		return
	if not tech_allowed(slot, tech):
		return
	var cost: Dictionary = D["techs"][tech].get("cost", {})
	if not can_afford(slot, cost):
		return
	pay(slot, cost)
	_learn(slot, tech, cost)


func _tech_queued(slot: int, tech: String) -> bool:
	if _n_commands is RefCounted: return _n_commands.tech_queued(self, slot, tech)      # (declared types only: see stat() in sim_base.gd)
	for id in buildings_of(slot):
		for q in ents[id]["queue"]:
			var k: String = q["k"]
			var what: String = q["id"]
			if k == "t" and what == tech:
				return true
	return false


## How many ticks the first item in a building's queue takes (as _work_queue counts them).
func _queue_need(b: Dictionary, q: Dictionary) -> int:
	if _n_commands != null: return _n_commands.queue_need(self, b, q)
	var slot: int = b["owner"]
	match str(q.get("k", "")):
		"u":
			return maxi(1, int(round(pstat(slot, "unit:" + str(q["id"]), "train_time", 10) * TPS)))
		"g":
			return maxi(1, int(round(float(bdef(b).get("upgrade", {}).get("time", 10)) * TPS)))
		"p":
			var pd: Dictionary = bdef(b).get("produces", {}).get(str(q["id"]), {})
			return maxi(1, int(round(float(pd.get("time", 6)) * TPS * 100.0 / maxf(1.0, stat(b, "work_rate", 100.0)))))
	return 1
