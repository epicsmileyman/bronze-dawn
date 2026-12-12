extends "res://scripts/ui/hud_top.gd"
## The interface, part 4: the selection panel: what is selected, and its buttons (build, train, jobs,
## stances, walls, gates, upgrades, demolish).
## One class split over files (each extends the one before; scripts/ui/hud.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to hud_base.gd for ones defined further down.

# (declared here, not with the code that owns them: a file earlier in the chain reads them)
var _sig_shape := ""      # the selection/page part of the panel's signature
var _sig_at := 0          # when the panel was last rebuilt (ms)


## How many of my units were pulled off a job to fight (part of the panel's signature: the "back to
## work" count). Counted once per game step, from the game's list of my own things (as the top bar's
## census does) rather than every entity on the map; with nothing selected the panel shows no such count.
var _fa_n := 0
var _fa_tick := -1
var _fa_sim: Object = null
func _fighting_all(sim: Sim, sel: Array) -> int:
	if sel.is_empty():
		return 0
	if _fa_sim == sim and _fa_tick == sim.tick:
		return _fa_n
	var mine: int = game.my_slot
	var ents: Dictionary = sim.ents
	var ids: Array = sim.active
	if game._mine_at >= 0 and game._mine_at <= sim.tick and sim.tick - game._mine_at < 10:
		ids = game._mine
	var n := 0
	for id in ids:
		var e = ents.get(id)
		if e != null and e["k"] == "u" and e["owner"] == mine and not e.get("prev", {}).is_empty():
			n += 1
	_fa_n = n
	_fa_tick = sim.tick
	_fa_sim = sim
	return n


func _refresh_selection() -> void:
	var sim: Sim = game.sim
	var sel: Array = game.selected
	var p: Dictionary = sim.players[game.my_slot]
	# while the mouse rests on one of the buttons, leave the panel as it is: rebuilding it would
	# close (or never open) that button's description. It catches up when the mouse moves off.
	var sel_s := str(sel)      # (one text of the selection for all the checks below: hundreds of ids)
	if sel_s == _page_sel and _over_buttons():
		return
	if sel_s != _page_sel:
		_page_sel = sel_s
		build_page = ""
	var sig: String = build_page + sel_s + "|" + str(p.res) + "|" + str(p.techs.keys()) + "|" + str(p.pop) + p.civ + str(p.tech_points)
	for id in (sel if sel.size() <= 25 else sel.slice(0, 1)):
		var e: Dictionary = sim.ents.get(id, {})
		if e.has("queue"):
			sig += str(e.queue.size()) + str(e.done) + str(e.qprog) + str(e.get("rally", "")) + str(e.get("auto", "")) + str(e.get("auto_wait", "")) + str(e.get("cprog", "")) + str(e.get("cwait", ""))
		sig += str(e.get("hp", 0)) + str(e.get("amount", 0)) + "g" + str(e.get("garrison", []).size()) + ("L" if e.get("locked", false) else "") + str(e.get("stance", ""))
		if e.get("k", "") == "u":
			sig += villager_job(sim, e) + ("!" if not e.get("prev", {}).is_empty() else "")
	sig += "f%d" % _fighting_all(sim, sel)
	if sig == _sig:
		return
	# the same selection and page, only numbers moved (resources, health, training progress): rebuilt
	# at most 4 times a second, not on every change (several a second while villagers are working)
	var shape: String = build_page + sel_s + str(p.techs.keys()) + p.civ
	var now := Time.get_ticks_msec()
	if shape == _sig_shape and now - _sig_at < 250:
		return
	_sig_shape = shape
	_sig_at = now
	_sig = sig
	for c in buttons.get_children():
		c.queue_free()
	for c in queue_box.get_children():
		c.queue_free()
	info_icon.texture = null
	info_portrait.tooltip_text = ""
	info_name.text = ""
	info_detail.text = ""
	if sel.is_empty():
		info_detail.text = "Select villagers with a left-drag."
		if not sim.has_capital(game.my_slot) and Settings.get_v("show_hints"):
			info_detail.text = "Select your Leader (robe and staff) and found a Village Center. Your first one is free!"
		return
	var first: Dictionary = sim.ents.get(sel[0], {})
	if first.is_empty():
		return
	var mine: bool = first.owner == game.my_slot
	if first.k == "u":
		var d: Dictionary = sim.udef(first)
		info_icon.texture = Mods.team_tex(d.get("icon", ""), Mods.team_color(first.owner if first.owner >= 0 else 0))
		info_portrait.tooltip_text = "%s\n%s" % [d.get("name", first.type), d.get("description", "")]
		if sel.size() > 1:
			info_name.text = "%d units" % sel.size()
		else:
			info_name.text = d.get("name", first.type)
			if first.get("slave", false):
				info_name.text = "Slave"
		info_detail.text = "HP %d/%d   Atk %d   Armour %d" % [first.hp, sim.max_hp(first), 0 if first.get("slave", false) else int(sim.stat(first, "attack")), int(sim.stat(first, "armor"))]
		if first.get("slave", false) and sel.size() == 1:
			info_detail.text += "\nNo house room, no food: walks 20% slower. Can't fight. Freezes in a blizzard."
		var up := 0.0
		for id in sel:
			var u: Dictionary = sim.ents.get(id, {})
			if not u.is_empty() and u.k == "u" and not u.get("slave", false):
				up += sim.stat(u, "upkeep", 0)
		if up > 0:
			info_detail.text += "\nEats %s food / min%s" % [_num(up), " (together)" if sel.size() > 1 else ""]
		if first.st == "cannibal":
			info_detail.text += "\nMad with hunger: hunting another villager! Give them an order to stop them."
		elif first.st == "feast":
			info_detail.text += "\nEating..."
		if first.get("cold", false):
			info_detail.text += "\nCold! Working and walking slower - bring them near a house or Village Center"
		if sim.regen_active(first):
			info_detail.text += "\nFed: recovering health"
		elif first.hp < sim.max_hp(first) and sim.players[first.owner].get("starving", false):
			info_detail.text += "\nStarving: can't recover health until there's food"
		if first.carry_n > 0 and sel.size() == 1:
			var w: Dictionary = Mods.data.game.get("carry_weights", {})
			var load: float = first.carry_n * float(w.get(first.carry_t, 1)) + int(first.get("hides", 0)) * float(w.get("hide", 0))
			var most: float = game.sim.stat(first, "carry", 20)
			info_detail.text += "\nCarrying %d %s%s  (%s/%s weight%s)" % [first.carry_n, first.carry_t,
				(" + %d hides" % first.hides) if int(first.get("hides", 0)) > 0 else "",
				str(snapped(load, 0.5)).trim_suffix(".0"), str(int(most)), ", full" if load + float(w.get(first.carry_t, 1)) > most else ""]
		if not mine:
			info_detail.text += "\n(" + sim.players[first.owner].name + ")"
			return
		# a mixed group: one button per kind of unit, with how many. Click = keep only those,
		# Shift-click = drop those from the selection.
		var by_type := {}
		for id in sel:
			var u: Dictionary = sim.ents.get(id, {})
			if not u.is_empty() and u.k == "u" and u.owner == game.my_slot:
				if not by_type.has(u.type):
					by_type[u.type] = []
				by_type[u.type].append(id)
		# (a group of builders only, like villagers with the Leader, keeps its build menu)
		var all_builders := true
		for ut in by_type:
			if not Mods.data.units[ut].get("can_build", false):
				all_builders = false
		if by_type.size() > 1 and not all_builders:
			var kinds := []
			for ut in Mods.data.units:
				if by_type.has(ut):
					kinds.append(ut)
			info_name.text = "%d units" % sel.size()
			info_detail.text = ", ".join(kinds.map(func(ut): return "%d %s" % [by_type[ut].size(), _plural(Mods.data.units[ut].get("name", ut), by_type[ut].size())]))
			if up > 0:
				info_detail.text += "\nEats %s food / min (together)" % _num(up)
			for ut in kinds:
				var ids: Array = by_type[ut]
				var ud: Dictionary = Mods.data.units[ut]
				var nm := _plural(ud.get("name", ut), ids.size())
				var b := _add_button(ud.get("icon", ""), "%d %s\nClick: select only these\nShift-click: leave these out" % [ids.size(), nm], true,
					func(): _pick_type(ids))
				_count_badge(b, ids.size())
			_arms_buttons(sim, sel, false)
			_stance_buttons(sim, sel)
			_job_row(sim, sel)
			return
		# villagers: what they're all doing, one small button per job (click = just those)
		_job_row(sim, sel)
		_stance_buttons(sim, sel)
		if build_page == "":
			_arms_buttons(sim, sel, false)
		# walls, gates and towers live on their own page behind a "Defenses" button
		if build_page != "":
			var back := _add_button("", "Back to buildings", true, func(): _set_page(""))
			back.text = "<"
			back.add_theme_font_size_override("font_size", 22)
		var has_group := false
		for bt in Mods.data.buildings:
			var bd: Dictionary = Mods.data.buildings[bt]
			if bd.get("hidden", false):
				continue
			var someone := false
			for id in sel:
				var e: Dictionary = sim.ents.get(id, {})
				if not e.is_empty() and e.k == "u" and sim.can_unit_build(e, bt):
					someone = true
			if str(bd.get("group", "")) != build_page:
				if someone and build_page == "" and bd.get("group", "") == "defense":
					has_group = true
				continue
			if someone:
				var cost: Dictionary = sim.build_cost(game.my_slot, bt)
				var ok: bool = sim.has_reqs(game.my_slot, bd.get("requires", []))
				var afford: bool = sim.can_afford(game.my_slot, cost)
				var tip := "%s\nCost: %s\n%s" % [bd.get("name", bt), _cost_text(cost) if cost.size() > 0 else "FREE (your first one)", bd.get("description", "")]
				if not ok:
					tip += "\nRequires: " + ", ".join(bd.get("requires", []).map(func(r): return Mods.data.techs.get(r, {}).get("name", r)))
				if bd.has("limit") and sim.count_of(game.my_slot, bt) >= int(bd.limit):
					ok = false
					tip += "\nYou already have %s." % ("one" if int(bd.limit) == 1 else "%d" % int(bd.limit))
				if bd.get("line", false):
					tip += "\nClick the start, then the end: the wall fills in between. Shift-click to keep going (corners). Right-click to start over."
				if bd.get("on_wall", false):
					tip += "\nCan be built onto one of your walls."
				if bd.has("upgrade") and Mods.data.buildings.has(bd.upgrade.get("to", "")):
					tip += "\nUpgrade to %s later for %s each." % [Mods.data.buildings[bd.upgrade.to].get("name", ""), _cost_text(bd.upgrade.get("cost", {}))]
				_add_button(bd.get("icon", ""), tip, ok and afford, func(): game.start_placing(bt))
		if has_group and build_page == "":
			_add_button(Mods.data.buildings.get("brick_wall", {}).get("icon", ""), "Defenses\nWalls, gates and watchtowers, in wood or brick.", true, func(): _set_page("defense"))
	elif first.k == "b":
		var d: Dictionary = sim.bdef(first)
		info_icon.texture = Mods.team_tex(d.get("icon", ""), Mods.team_color(first.owner if first.owner >= 0 else 0))
		info_portrait.tooltip_text = "%s\n%s" % [d.get("name", first.type), d.get("description", "")]
		info_name.text = d.get("name", first.type)
		# an abandoned building: what it gives, and who holds it
		if d.has("ruin"):
			var cl := int(first.get("claim", -1))
			info_detail.text = "Abandoned.  Bonus: %s\n%s" % [d.ruin.get("bonus", ""),
				("Held by %s (their Outpost is beside it)." % sim.players[cl].name) if cl >= 0 else
				"Unclaimed: build an Outpost right beside it to get the bonus."]
			if cl == game.my_slot:
				info_detail.text = "Abandoned.  Bonus: %s\nYours, while your Outpost beside it stands." % d.ruin.get("bonus", "")
			return
		info_detail.text = "HP %d/%d" % [first.hp, sim.max_hp(first)]
		# a workshop (the kiln): who's working it and what it's doing (JOB-1)
		if d.has("crafts") and first.done and first.owner == game.my_slot:
			var what: String = str(d.crafts.keys()[0])
			var cdef: Dictionary = d.crafts[what]
			var ws: Array = sim.claims.get(first.id, [])
			var working := ws.any(func(id): return sim.ents.has(id) and sim.ents[id].st == "craft" and sim.dist_to(sim.ents[id], first) <= Sim.REACH)
			if ws.is_empty():
				info_detail.text += "\nNo worker: right-click it with a villager to make %s" % _res_name(what).to_lower()
			elif first.get("cbatch", false):
				info_detail.text += "\nMaking %d %s: %d%%" % [int(cdef.get("amount", 10)), _res_name(what).to_lower(),
					int(100.0 * int(first.get("cprog", 0)) / maxf(float(cdef.get("time", 6)) * Sim.TPS, 1.0))]
			elif working and first.get("cwait", false):
				info_detail.text += "\nWaiting for %s" % _cost_text(cdef.get("cost", {}))
			else:
				info_detail.text += "\nWorker on the way"
			info_detail.text += "\n%s -> %d %s every %d s while worked" % [_cost_text(cdef.get("cost", {})), int(cdef.get("amount", 10)), _res_name(what).to_lower(), int(cdef.get("time", 6))]
		if d.has("research_per_min") and mine and first.done:
			info_detail.text += "\nWrites %s research a minute (all yours: %s)" % [_num(sim.research_rate(first)), _num(sim.research_per_min(game.my_slot))]
			if d.has("research_per_worker"):
				info_detail.text += "\nEach villager inside: +%s a minute" % _num(float(d.research_per_worker))
		var held := sim.ent(int(first.get("ruin", 0)))
		if not held.is_empty() and first.done:
			info_detail.text += "\nHolds the %s: %s" % [sim.bdef(held).get("name", ""), sim.bdef(held).ruin.get("bonus", "")]
		if sel.size() > 1 and d.get("wall", false):
			_wall_panel(sim, sel, mine)
			return
		if not first.done:
			var total := sim.stat(first, "build_time", 20) * Sim.TPS * 1000
			info_detail.text += "\nUnder construction: %d%%" % int(100.0 * first.prog / total)
		if d.has("resource") and first.done:
			if d.resource.get("infinite", false):
				var fr := sim.stat(first, "farm_rate", 1.0)
				info_detail.text += "\nNever runs out"
				if first.has("soil"):
					var sm := sim.soil_mul(int(first.soil))
					info_detail.text += "\nSoil %d%%: farm output %d%%" % [int(first.soil), int(round(sm * fr * 100))]
			else:
				info_detail.text += "\nFood left: %d" % first.amount
		if not mine:
			info_detail.text += "\n(" + sim.players[first.owner].name + ")"
			return
		if not first.done:
			_demolish_button(sim, [first])
			return
		for u0 in d.get("trains", []):
			if not Mods.data.units.has(u0) or not sim.rule_allows(Mods.data.units[u0]):
				continue
			var u: String = sim.unit_for(game.my_slot, u0)    # the Elite version once upgraded
			var ud: Dictionary = Mods.data.units[u]
			var ok: bool = sim.has_reqs(game.my_slot, ud.get("requires", []))
			var ucost: Dictionary = sim.unit_cost(game.my_slot, u)
			var afford: bool = sim.can_afford(game.my_slot, ucost)
			var tip := "Train %s\nCost: %s\nEats %s food / min\n%s" % [ud.get("name", u), _cost_text(ucost),
				_num(sim.pstat(game.my_slot, "unit:" + u, "upkeep", 0)), ud.get("description", "")]
			if not ok:
				tip += "\nRequires: " + ", ".join(ud.get("requires", []).map(func(r): return Mods.data.techs.get(r, {}).get("name", r)))
			var bid: int = first.id
			var on_auto: bool = str(first.get("auto", "")) == u0
			tip += "\nRight-click: %s" % ("stop auto-training" if on_auto else "keep training these (auto)")
			var tb := _add_button(ud.get("icon", ""), tip, ok and afford, func(): game.send({"t": "train", "b": bid, "u": u}))
			var base_u: String = u0
			tb.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
					_set_auto(sim, base_u if not on_auto else ""))
			if on_auto:
				_badge(tb, "AUTO")
		# auto-train (AUTO-1/2): one button to switch it on or off
		if not d.get("trains", []).is_empty():
			var cur := str(first.get("auto", ""))
			var first_u := str(d.trains[0])
			var unm := str(Mods.data.units.get(cur if cur != "" else first_u, {}).get("name", cur if cur != "" else first_u))
			var why := {"housing": "paused: your houses are full", "locked": "paused: not unlocked yet", "max": "paused: you have as many as you can"}
			var wait := str(first.get("auto_wait", ""))
			var state := "on: %s" % unm if cur != "" else "off"
			if cur != "" and wait != "":
				state += " (%s)" % (why[wait] if why.has(wait) else "paused: needs more %s" % _res_name(wait).to_lower())
			var ab := _add_button("res://mods/core/sprites/icons/cmd_auto.png", "Auto-train: %s\nKeeps training %s here, one after another. Waits by itself while the houses are full or something runs short, and carries on when it can.\nRight-click a unit's button to auto-train that one instead." % [state, _plural(unm, 2) if cur != "" else _plural(unm, 2) + " (or right-click another unit)"],
				true, func(): _set_auto(sim, "" if cur != "" else first_u))
			ab.name = "AutoTrain"
			ab.set_meta("auto_train", true)
			if cur != "":
				_badge(ab, "ON")
				info_detail.text += "\nAuto-training %s%s" % [_plural(unm, 2), "" if wait == "" else " - " + (why[wait] if why.has(wait) else "needs more %s" % _res_name(wait).to_lower())]
		# spawn point: where new units from this building (and others like it that are selected) go
		if not d.get("trains", []).is_empty():
			var trainers: Array = sel.filter(func(id): return sim.ents.has(id) and sim.ents[id].owner == game.my_slot \
				and sim.ents[id].done and sim.bdef(sim.ents[id]).has("trains"))
			var has_flag: bool = first.get("rally", Vector2i(-1, -1)).x >= 0
			var sb := _add_button("res://mods/core/sprites/icons/spawn_point.png", "Spawn point%s\nClick, then click on the map to plant a flag:\nnew units from %s walk there.\nClick the building itself to remove the flag.\nShift-click: keep placing.  Right-click / Esc: cancel." % [
				" (set: dotted line to the flag)" if has_flag else "", "these buildings" if trainers.size() > 1 else "this building"],
				true, func(): game.start_rally(trainers))
			sb.name = "SpawnPoint"
		if d.get("is_capital", false):
			_arms_buttons(sim, [], true)
		# (founding a civilization is done in the Upgrades window)
		for t in d.get("researches", []):
			if not Mods.data.techs.has(t) or p.techs.has(t) or sim._tech_queued(game.my_slot, t):
				continue
			if not sim.tech_allowed(game.my_slot, t):
				continue
			var td: Dictionary = Mods.data.techs[t]
			var ok: bool = sim.has_reqs(game.my_slot, td.get("requires", []))
			var afford: bool = sim.can_afford(game.my_slot, td.get("cost", {}))
			var tip := "Research %s  (takes effect at once)\nCost: %s\n%s" % [td.get("name", t), _cost_text(td.get("cost", {})), td.get("description", "")]
			if not ok:
				tip += "\nRequires: " + ", ".join(td.get("requires", []).map(func(r): return Mods.data.techs.get(r, {}).get("name", r)))
			var bid: int = first.id
			_add_button(td.get("icon", ""), tip, ok and afford, func(): game.send({"t": "research", "b": bid, "tech": t}))
		# wooden defenses: upgrade to brick
		if d.has("upgrade") and first.queue.is_empty():
			_upgrade_button(sim, [first])
		# gates (and gated bridges): open or close them
		if d.get("gate", false):
			_gate_button(sim, [first])
			info_detail.text += "\nGates %s" % ("closed: nobody crosses" if first.get("locked", false) else "open: your side and allies cross, enemies can't")
		# towers: who's inside (click one to let them out), and everyone out
		var cap := int(d.get("garrison", 0))
		if cap > 0:
			var inside: Array = first.get("garrison", [])
			var who := str(d.get("garrison_label", "Archers"))
			if sim.stat(first, "attack") > 0:
				info_detail.text += "\nAtk %d   Range %d" % [int(sim.stat(first, "attack")), int(sim.stat(first, "range"))]
			var hint := "  (right-click it with %s selected)" % ("villagers" if d.get("garrison_tag", "") == "villager" else "archers or slingers")
			info_detail.text += "\n%s inside: %d/%d%s" % [who, inside.size(), cap, "" if inside.size() else hint]
			var bid: int = first.id
			for u in inside:
				var uid: int = u.id
				var ud: Dictionary = sim.udef(u)
				_add_button(ud.get("icon", ""), "%s inside, %s\nClick to let them out" % [ud.get("name", u.type),
					"writing research" if d.has("research_per_worker") else "shooting from the tower"], true,
					func(): game.send({"t": "ungarrison", "b": bid, "u": uid}))
			if inside.size() > 1:
				var out_b := _add_button("", "Let everyone out", true, func(): game.send({"t": "ungarrison", "b": bid}))
				out_b.text = "Out"
				out_b.add_theme_font_size_override("font_size", 15)
		# workshops: make goods (bricks at the kiln)
		var prods: Dictionary = d.get("produces", {})
		for what in prods:
			var pd: Dictionary = prods[what]
			var bid: int = first.id
			var rname: String = _res_name(what)
			var tip := "Fire %d %s\nCost: %s\nTakes %d s" % [int(pd.get("amount", 10)), rname.to_lower(), _cost_text(pd.get("cost", {})), int(pd.get("time", 6))]
			_add_button(Mods.data.game.get("resource_icons", {}).get(what, ""), tip, sim.can_afford(game.my_slot, pd.get("cost", {})),
				func(): game.send({"t": "produce", "b": bid, "what": what}))
		if d.get("market", false):
			_add_button(d.get("icon", ""), "Open the Market\nTrade materials and send them to other players.", true, func(): market.open())
		_demolish_button(sim, [first])
		for i in first.queue.size():
			var q: Dictionary = first.queue[i]
			var icon_path: String = Mods.data.game.get("resource_icons", {}).get(q.id, "") if q.k == "p" \
				else (Mods.data.units if q.k == "u" else (Mods.data.buildings if q.k == "g" else Mods.data.techs)).get(q.id, {}).get("icon", "")
			var bid: int = first.id
			var qi: int = i
			var b := _add_button(icon_path, "Click to cancel", true, func(): game.send({"t": "cancel", "b": bid, "i": qi}), queue_box)
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			if i == 0:
				var need := 1.0
				if q.k == "u":
					need = sim.pstat(game.my_slot, "unit:" + q.id, "train_time", 10) * Sim.TPS
				elif q.k == "p":
					need = float(d.get("produces", {}).get(q.id, {}).get("time", 6)) * Sim.TPS
				elif q.k == "g":
					need = float(d.get("upgrade", {}).get("time", 10)) * Sim.TPS
				else:
					need = float(Mods.data.techs[q.id].get("time", 20)) * Sim.TPS
				b.text = "%d%%" % int(100.0 * first.qprog / maxf(need, 1))
	else:
		var rd: Dictionary = Mods.data.resources.get(first.type, {})
		info_name.text = rd.get("name", first.type)
		info_detail.text = "%d %s left" % [first.amount, first.rtype]
		var sp: Array = rd.get("sprites", [])
		if sp.size() > 0:
			info_icon.texture = Mods.tex(sp[0])
		info_portrait.tooltip_text = "%s\n%s" % [rd.get("name", first.type), rd.get("desc", "")]


const JOBS := ["food", "wood", "clay", "metal", "build", "idle"]
const JOB_NAMES := {"food": "gathering food", "wood": "cutting wood", "clay": "digging clay", "metal": "mining metal",
	"build": "building", "idle": "idle or walking"}


## What a villager is busy with: a resource, "build", "idle" ("" for units that don't gather).
func villager_job(sim: Sim, e: Dictionary) -> String:
	if int(sim.udef(e).get("carry", 0)) <= 0:
		return ""
	if e.st == "gather" or e.st == "return":
		if e.carry_n > 0 and e.carry_t != "":
			return e.carry_t
		var t := sim.ent(e.tgt)
		if not t.is_empty() and (t.k == "r" or sim.bdef(t).has("resource")):
			return sim._rtype(t)
		return e.carry_t if e.carry_t != "" else "idle"
	if e.st == "build":
		return "build"
	if e.st == "craft":
		var k := sim.ent(e.tgt)
		return str(sim.bdef(k).get("crafts", {}).keys()[0]) if not k.is_empty() and sim.bdef(k).has("crafts") else "build"
	return "idle"


func _job_row(sim: Sim, sel: Array) -> void:
	var by_job := {}
	var n := 0
	for id in sel:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty() or e.k != "u" or e.owner != game.my_slot:
			continue
		var j := villager_job(sim, e)
		if j == "":
			continue
		n += 1
		if not by_job.has(j):
			by_job[j] = []
		by_job[j].append(id)
	if n < 2:
		return
	var parts := []
	for j in JOBS:
		if not by_job.has(j):
			continue
		var ids: Array = by_job[j]
		parts.append("%s %d" % [_job_label(j), ids.size()])
		var icon: String = Mods.data.game.get("resource_icons", {}).get(j, "")
		if j == "build":
			icon = Mods.data.buildings.get("house", {}).get("icon", "")
		elif j == "idle":
			icon = Mods.data.units.get("villager", {}).get("icon", "")
		var b := _add_button(icon, "%d %s %s\nClick: select only these\nShift-click: leave these out" % [ids.size(),
			"villager" if ids.size() == 1 else "villagers", JOB_NAMES.get(j, j)], true, func(): _pick_type(ids), queue_box)
		b.custom_minimum_size = Vector2(40, 40)
		_count_badge(b, ids.size(), 13)
		if j == "idle":
			b.modulate = Color(1.0, 0.85, 0.75)
	info_detail.text += "\nVillagers: " + ", ".join(parts)


func _job_label(j: String) -> String:
	return {"food": "Food", "wood": "Wood", "clay": "Clay", "metal": "Metal", "build": "Building", "idle": "Idle"}.get(j, j)


## "To arms" and "back to work" buttons: for the selected villagers, or (from the Village Center) for all.
func _arms_buttons(sim: Sim, sel: Array, everyone: bool) -> void:
	var vils := []
	var fighting := 0
	if everyone:
		for id in sim.active:
			var e: Dictionary = sim.ents[id]
			if e.k == "u" and e.owner == game.my_slot and "civilian" in sim.udef(e).get("tags", []):
				vils.append(id)
				if not e.get("prev", {}).is_empty():
					fighting += 1
	else:
		for id in sel:
			var e: Dictionary = sim.ents.get(id, {})
			if not e.is_empty() and e.k == "u" and e.owner == game.my_slot and "civilian" in sim.udef(e).get("tags", []):
				vils.append(id)
				if not e.get("prev", {}).is_empty():
					fighting += 1
	if vils.is_empty():
		return
	var key := Settings.key_name("call_to_arms")
	var tip := ("Ring the bell: every villager near an enemy drops their work and fights" if everyone else
		"To arms! %s fight the nearest enemies" % ("this villager will" if vils.size() == 1 else "these %d villagers" % vils.size())) + \
		"\nWhen it's clear they go back to the job they were doing.\nHotkey: %s (with nobody selected: every villager)" % key
	var b := _add_button(Mods.data.units.get("spearman", {}).get("icon", ""), tip, true,
		func(): game.send({"t": "to_arms", "all": true} if everyone else {"t": "to_arms", "ids": vils}))
	b.modulate = Color(1.15, 0.9, 0.85)
	if fighting > 0:
		var w := _add_button(Mods.data.units.get("villager", {}).get("icon", ""),
			"Back to work: %d villager%s stop fighting and go back to their jobs" % [fighting, "" if fighting == 1 else "s"], true,
			func(): game.send({"t": "back_to_work", "all": true} if everyone else {"t": "back_to_work", "ids": vils}))
		_count_badge(w, fighting)


## Narrow the selection to one kind of unit (or, with Shift held, take that kind out).
func _pick_type(ids: Array) -> void:
	if Input.is_key_pressed(KEY_SHIFT) or game.shift_down:
		game.selected = game.selected.filter(func(id): return not id in ids)
	else:
		game.selected = ids.duplicate()
	Sfx.play("ui_select")


func _plural(name: String, n: int) -> String:
	if n == 1:
		return name
	if name.ends_with("man"):
		return name.substr(0, name.length() - 3) + "men"
	return name + "s"


## A small number in the corner of a button.
func _count_badge(b: Button, n: int, size := 15) -> void:
	var l := Label.new()
	l.text = str(n)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color8(255, 240, 200))
	l.add_theme_color_override("font_outline_color", Color8(20, 12, 6))
	l.add_theme_constant_override("outline_size", 5)
	l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	l.offset_left = -30
	l.offset_top = -22
	l.offset_right = -4
	l.offset_bottom = -1
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)


var build_page := ""      # "" = normal buildings, "defense" = walls, gates and towers
var _page_sel := ""


func _set_page(pg: String) -> void:
	build_page = pg
	_sig = ""


## Several wall pieces selected (double-click a wall): totals and one button to upgrade them all.
func _wall_panel(sim: Sim, sel: Array, mine: bool) -> void:
	var counts := {}
	var hp := 0
	var mhp := 0
	var parts := []
	for id in sel:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty() or e.k != "b":
			continue
		parts.append(e)
		# a two-piece gate is one gate (count it on the half with the lower id)
		if not (e.has("pair") and int(e.pair) < int(e.id) and sel.has(int(e.pair))):
			counts[e.type] = counts.get(e.type, 0) + 1
		hp += int(e.hp)
		mhp += sim.max_hp(e)
	var all_bridge := parts.all(func(e): return sim.bdef(e).get("bridge", false))
	info_name.text = ("Bridge (%d pieces)" if all_bridge else "Wall (%d pieces)") % parts.size()
	# short summary: "15 wood, 13 brick, 2 gates, 2 towers"
	var wood_n := 0
	var brick_n := 0
	var gates := 0
	var towers := 0
	for t in counts:
		var bd: Dictionary = Mods.data.buildings[t]
		if bd.get("gate", false):
			gates += counts[t]
		elif "tower" in bd.get("tags", []):
			towers += counts[t]
		elif bd.has("upgrade"):
			wood_n += counts[t]
		else:
			brick_n += counts[t]
	var lines := []
	if wood_n:
		lines.append("%d wooden" % wood_n)
	if brick_n:
		lines.append("%d brick" % brick_n)
	if gates:
		lines.append("%d gate%s" % [gates, "" if gates == 1 else "s"])
	if towers:
		lines.append("%d tower%s" % [towers, "" if towers == 1 else "s"])
	info_detail.text = "HP %d/%d\n%s" % [hp, mhp, ", ".join(lines)]
	var upgrading := parts.filter(func(e): return e.queue.size() > 0).size()
	if upgrading > 0:
		info_detail.text += "\nUpgrading %d..." % upgrading
	if mine:
		_upgrade_button(sim, parts)
		_gate_button(sim, parts)
		_demolish_button(sim, parts)


## Stances for the soldiers selected (CMB-1): Guard Area and Aggressive, each a toggle (off = normal).
func _stance_buttons(sim: Sim, sel: Array) -> void:
	var ids := sel.filter(func(id): return sim.ents.has(id) and sim.ents[id].k == "u" and sim.ents[id].owner == game.my_slot \
		and sim.is_military(sim.ents[id]) and not sim.udef(sim.ents[id]).get("can_build", false))     # (not the Leader)
	if ids.is_empty():
		return
	var stances := {}
	for id in ids:
		stances[str(sim.ents[id].get("stance", ""))] = true
	var cur := str(stances.keys()[0]) if stances.size() == 1 else "mixed"
	var names := {"": "Normal", "guard": "Guard Area", "aggressive": "Aggressive", "mixed": "mixed"}
	info_detail.text += "\nStance: %s" % names[cur]
	for pair in [["guard", "res://mods/core/sprites/icons/cmd_guard.png",
				"Guard Area\nStay by this spot (or where you send them next) and take on any enemy that comes within %d tiles, then come back." % Sim.GUARD_RADIUS],
			["aggressive", "res://mods/core/sprites/icons/cmd_aggressive.png",
				"Aggressive\nGo after the closest enemy unit, soldier or villager, up to %d tiles away, and the next one after it." % Sim.AGGRO_RADIUS]]:
		var st: String = pair[0]
		var on := cur == st
		var tip: String = pair[2] + ("\nClick again: back to normal." if on else "")
		var b := _add_button(pair[1], tip, true, func(): game.send({"t": "stance", "ids": ids, "s": "" if on else st}))
		b.name = "Stance_" + st
		b.set_meta("stance", st)
		if on:
			_badge(b, "ON")


## A little label in the bottom corner of a button (AUTO, ON), over its picture.
func _badge(b: Button, txt: String) -> void:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color8(255, 230, 130))
	l.add_theme_color_override("font_outline_color", Color8(30, 18, 8))
	l.add_theme_constant_override("outline_size", 4)
	l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	l.grow_vertical = Control.GROW_DIRECTION_BEGIN
	l.offset_right = -3
	l.offset_bottom = -1
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)


## Auto-train on (a unit) or off (""), for every selected building of mine that can train it.
func _set_auto(sim: Sim, u: String) -> void:
	for id in game.selected:
		var b: Dictionary = sim.ents.get(id, {})
		if b.is_empty() or b.k != "b" or b.owner != game.my_slot or not b.done:
			continue
		if u == "" or u in sim.bdef(b).get("trains", []):
			game.send({"t": "auto_train", "b": id, "u": u})
	Sfx.play("ui_click")
	_sig = ""


## Demolish: pulls down these buildings of mine (built or still going up) for half of what they cost.
## It takes two clicks, the first one asks "Sure?", so a stray click doesn't flatten a house.
## The Delete key does the same without asking.
func _demolish_button(sim: Sim, parts: Array) -> void:
	var back := {}
	var taken := {}
	var ids := []
	for e in parts:
		if taken.has(int(e.id)) or sim.bdef(e).has("ruin"):
			continue
		if e.has("pair"):
			taken[int(e.pair)] = true      # (a gate's halves are paid for, and refunded, once)
		ids.append(e.id)
		var r: Dictionary = sim.demolish_refund(e)
		for k in r:
			back[k] = int(back.get(k, 0)) + int(r[k])
	if ids.is_empty():
		return
	var what := "this building" if ids.size() == 1 else "these %d buildings" % ids.size()
	var tip := "Demolish %s\nYou get back half of what %s cost: %s\nClick twice to confirm (the Delete key doesn't ask)." % [
		what, "it" if ids.size() == 1 else "they", _cost_text(back) if not back.is_empty() else "nothing"]
	var btn := _add_button("res://mods/core/sprites/icons/cmd_demolish.png", tip, true, func(): pass)
	btn.name = "Demolish"
	btn.add_theme_font_size_override("font_size", 14)
	var armed := Time.get_ticks_msec() - _demolish_at < 3000 and _demolish_ids == ids
	if armed:
		btn.text = "Sure?"
		btn.modulate = Color(1.0, 0.55, 0.45)
	btn.pressed.connect(func():
		if Time.get_ticks_msec() - _demolish_at < 3000 and _demolish_ids == ids:
			_demolish_at = -100000
			game.send({"t": "delete", "ids": ids})
		else:
			_demolish_at = Time.get_ticks_msec()
			_demolish_ids = ids
			btn.text = "Sure?"
			btn.modulate = Color(1.0, 0.55, 0.45))


## Open / close gates: one button that does the opposite of what the (first) gate is now.
func _gate_button(sim: Sim, parts: Array) -> void:
	var gates := parts.filter(func(e): return e.done and sim.bdef(e).get("gate", false))
	if gates.is_empty():
		return
	var closed: bool = gates[0].get("locked", false)
	var gids: Array = gates.map(func(e): return e.id)
	var tip := "Open the gates\nYour people and your allies can cross again (enemies still can't)." if closed \
		else "Close the gates\nNobody gets through, not even your own people, until you open them again."
	_add_button("res://mods/core/sprites/icons/cmd_gate_open.png" if closed else "res://mods/core/sprites/icons/cmd_gate_closed.png", tip, true,
		func(): game.send({"t": "lock", "ids": gids, "on": not closed}))


func _upgrade_button(sim: Sim, parts: Array) -> void:
	# group what can be upgraded by what it becomes
	var by_to := {}
	var taken := {}
	for e in parts:
		# a gate is upgraded (and paid for) once, both halves together
		if taken.has(int(e.id)):
			continue
		if e.has("pair"):
			taken[int(e.pair)] = true
		var up: Dictionary = sim.bdef(e).get("upgrade", {})
		if up.is_empty() or not e.done or e.queue.size() > 0 or not Mods.data.buildings.has(up.get("to", "")):
			continue
		if up.get("one_at_a_time", false) and by_to.has(up.to):
			continue          # (houses: one at a time)
		if not by_to.has(up.to):
			by_to[up.to] = {"ids": [], "cost": {}, "needs": str(up.get("requires", ""))}
		by_to[up.to].ids.append(e.id)
		for r in up.get("cost", {}):
			by_to[up.to].cost[r] = by_to[up.to].cost.get(r, 0) + int(up.cost[r])
	for to in by_to:
		var td: Dictionary = Mods.data.buildings[to]
		var ids: Array = by_to[to].ids
		var cost: Dictionary = by_to[to].cost
		var tip := "Upgrade %s to %s\nCost: %s\n%d HP, armour %d" % [
			"this" if ids.size() == 1 else "all %d" % ids.size(), td.get("name", to), _cost_text(cost),
			int(td.get("hp", 0)), int(td.get("armor", 0))]
		if ids.size() == 1 and int(td.get("pop_provided", 0)) > 0:
			tip += "\nHouses %d people" % int(td.pop_provided)
		var needs: String = by_to[to].needs
		var known: bool = needs == "" or sim.players[game.my_slot].techs.has(needs)
		if not known:
			tip += "\nRequires: %s (Upgrades window)" % Mods.data.techs.get(needs, {}).get("name", needs)
		elif not game.sim.can_afford(game.my_slot, cost):
			tip += "\nNot enough for all of them: as many as you can afford get upgraded." if ids.size() > 1 else "\nNot enough resources."
		var b := _add_button(td.get("icon", ""), tip, known, func(): game.send({"t": "upgrade", "ids": ids}))
		b.modulate = Color(1.1, 1.05, 0.9)


func _add_button(icon_path: String, tip: String, enabled: bool, cb: Callable, parent: Node = null) -> Button:
	var b := Button.new()
	b.theme_type_variation = "IconButton"
	b.custom_minimum_size = Vector2(52, 52) if parent == null else Vector2(34, 34)
	b.icon = Mods.team_tex(icon_path, Mods.team_color(game.my_slot))
	b.expand_icon = true
	b.set_meta("tip", tip)       # shown by _update_hover_tip (Godot's own tooltip can't survive the rebuilds)
	b.disabled = not enabled
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	(parent if parent else buttons).add_child(b)
	return b
