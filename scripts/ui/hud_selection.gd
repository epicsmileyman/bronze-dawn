extends "res://scripts/ui/hud_top.gd"
## The interface, part 4: the selection panel: what is selected, and its buttons (build, train, jobs,
## stances, walls, gates, upgrades, demolish).
## One class split over files (each extends the one before; scripts/ui/hud.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to hud_base.gd for ones defined further down.

# (declared here, not with the code that owns them: a file earlier in the chain reads them)
var _sig_shape := ""      # the selection/page part of the panel's signature
var _sig_at := 0          # when the panel was last rebuilt (ms)
var _held := false        # the mouse rested on the commands then: they weren't made again

const BIG := 40.0         # a command's tablet
const SMALL := 34.0       # one in the left panel: the queue, who is inside, the kinds selected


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
	_show_hint(sim)
	var sel_s := str(sel)      # (one text of the selection for all the checks below: hundreds of ids)
	var same: bool = sel_s == _page_sel
	# (made again under the mouse, a cancel or "only these" tablet would lose the click)
	if same and _over(queue_box):
		return
	if not same:
		_page_sel = sel_s
		build_page = ""
	var sig: String = str(p.res) + "|" + str(p.pop) + str(p.tech_points)
	# the shape: what the tablets are, not how far things have got
	var shape: String = build_page + sel_s + str(p.techs.keys()) + p.civ
	for id in (sel if sel.size() <= 25 else sel.slice(0, 1)):
		var e: Dictionary = sim.ents.get(id, {})
		if e.has("queue"):
			sig += str(e.queue.size()) + str(e.qprog) + str(e.get("rally", "")) + str(e.get("auto_wait", "")) + str(e.get("cprog", "")) + str(e.get("cwait", ""))
			shape += str(e.done) + str(e.type) + str(e.get("auto", ""))
		sig += str(e.get("hp", 0)) + str(e.get("amount", 0)) + "g" + str(e.get("garrison", []).size())
		shape += ("L" if e.get("locked", false) else "") + str(e.get("stance", ""))
		if e.get("k", "") == "u":
			sig += villager_job(sim, e) + ("!" if not e.get("prev", {}).is_empty() else "") + (str(e.st) if sel.size() == 1 else "")
	sig += "f%dj%d" % [_fighting_all(sim, sel), sel.slice(0, 60).filter(func(id): return sim.ents.has(id) and sim.has_job_to_resume(sim.ents[id])).size()] + shape
	# while the mouse rests on the commands they stay as they are (only the left panel follows the game), unless
	# the click itself changed them: another page, a stance. They catch up when the mouse moves off.
	var hold: bool = same and _over(buttons) and (shape == _sig_shape or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	if sig == _sig and (hold or not _held):
		return
	# the same selection and page, only numbers moved (resources, health, training progress): rebuilt
	# at most 4 times a second, not on every change (several a second while villagers are working)
	var now := Time.get_ticks_msec()
	if shape == _sig_shape and now - _sig_at < 250:
		return
	_sig_at = now
	_sig = sig
	_held = hold
	queue_box.clear()
	if not hold:
		_sig_shape = shape
		buttons.clear()
	var first: Dictionary = sim.ents.get(sel[0], {}) if not sel.is_empty() else {}
	command_panel.visible = not first.is_empty()
	if first.is_empty():
		return
	_life = []
	_work = []
	_stats = []
	_lines = PackedStringArray()
	match first.k:
		"u":
			_unit_info(sim, sel, first)
		"b":
			_building_info(sim, sel, first)
		_:
			_resource_info(first)
	life_card.show_numbers(_life, [])
	info_card.show_numbers(_work, _stats)
	info_card.visible = not (_work.is_empty() and _stats.is_empty())
	info_detail.text = "\n".join(_lines)
	info_detail.visible = info_detail.text != ""
	queue_box.visible = queue_box.is_filled()
	if not hold:
		if first.owner == game.my_slot:
			if first.k == "u":
				_unit_commands(sim, sel)
			elif first.k == "b":
				_building_commands(sim, sel, first)
		commands_panel.visible = buttons.is_filled()


## With nothing selected both panels are gone; until the player has found out how the game begins, a line at the
## bottom of the screen says it.
var _has_picked := false
func _show_hint(sim: Sim) -> void:
	var text := ""
	if game.selected.is_empty():
		if not sim.has_capital(game.my_slot) and Settings.get_v("show_hints"):
			text = "Select your Leader (robe and staff) and found a Village Center. Your first one is free!"
		elif not _has_picked:
			text = "Select villagers with a left-drag."
	else:
		_has_picked = true
	if hint_label.text != text:
		hint_label.text = text
		hint_label.get_parent().visible = text != ""


# ---------------------------------------------------------------- the left panel: what is selected
var _life: Array = []                    # the bar beside the portrait: [part, Color, text]
var _work: Array = []                    # bars under it: building, making something
var _stats: Array = []                   # small pictures with a number, see _stat
var _lines := PackedStringArray()        # the state in words, under the numbers


## A small picture and a number in the grid of stats; tip says what it is.
func _stat(pic: Texture2D, text: String, tip: String, color := UITheme.TEXT) -> void:
	_stats.append({"icon": pic, "text": text, "tip": tip, "color": color})


## Whose this is, when it isn't mine.
func _owner_stat(sim: Sim, slot: int) -> void:
	if slot >= 0 and slot != game.my_slot:
		_stats.append({"icon": null, "swatch": Mods.team_color(slot), "text": sim.players[slot].name, "tip": "Belongs to %s" % sim.players[slot].name})


func _life_bar(hp: int, most: int) -> void:
	var part := hp / maxf(most, 1.0)
	_life = [[part, Color8(104, 150, 62) if part > 0.6 else (Color8(204, 150, 50) if part > 0.3 else Color8(186, 62, 44)), "%d / %d" % [hp, most]]]


## The picture, with what it is on hover.
func _portrait(pic: Texture2D, def: Dictionary, type: String, text_key: String) -> void:
	info_icon.texture = pic
	info_portrait.set_meta("tip", "%s\n%s" % [def.get("name", type), def.get(text_key, "")])


## The name on its strip (a long one a little smaller).
func _name(text: String) -> void:
	if info_name.text != text:
		info_name.text = text
		info_name.add_theme_font_size_override("font_size", 14 if text.length() <= 15 else 12)


## What is selected by type, in the order of the game's lists: type -> ids.
func _by_type(sim: Sim, sel: Array, kind: String) -> Dictionary:
	var found := {}
	for id in sel:
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k == kind:
			if not found.has(e.type):
				found[e.type] = []
			found[e.type].append(id)
	if found.size() < 2:
		return found
	var sorted := {}
	for t in (Mods.data.units if kind == "u" else Mods.data.buildings):
		if found.has(t):
			sorted[t] = found[t]
	return sorted


## Several kinds selected: a portrait for each with how many. Click = keep only those, Shift-click = leave those out.
func _type_row(by_type: Dictionary, defs: Dictionary) -> void:
	for t in by_type:
		var ids: Array = by_type[t]
		var b := _add_button("Selected", _team_pic(defs[t]), "%d %s\nClick: select only these\nShift-click: leave these out" % [
			ids.size(), _plural(defs[t].get("name", t), ids.size())], true, func(): _pick_type(ids), {"box": queue_box})
		_count_badge(b, ids.size())


func _unit_info(sim: Sim, sel: Array, first: Dictionary) -> void:
	var d: Dictionary = sim.udef(first)
	var mine: bool = first.owner == game.my_slot
	var slave: bool = first.get("slave", false)
	var by_type := _by_type(sim, sel, "u")
	_portrait(Mods.team_tex(d.get("icon", ""), Mods.team_color(maxi(first.owner, 0))), d, first.type, "description")
	if sel.size() == 1:
		_name("Slave" if slave else str(d.get("name", first.type)))
	elif by_type.size() == 1:
		_name("%d %s" % [sel.size(), _plural(d.get("name", first.type), sel.size())])
	else:
		_name("%d units" % sel.size())
	var hp := 0
	var most := 0
	var up := 0.0
	for id in sel:
		var u: Dictionary = sim.ents.get(id, {})
		if u.is_empty() or u.k != "u":
			continue
		hp += int(u.hp)
		most += int(sim.max_hp(u))
		if not u.get("slave", false):
			up += sim.stat(u, "upkeep", 0)
	_life_bar(hp, most)
	_owner_stat(sim, first.owner)
	if by_type.size() == 1:
		var each := " (each)" if sel.size() > 1 else ""
		_stat(UIIcons.ui_icon("stat_attack"), str(0 if slave else int(sim.stat(first, "attack"))), "Attack%s\nDamage of one hit, before the other side's armour." % each)
		_stat(UIIcons.ui_icon("stat_armor"), str(int(sim.stat(first, "armor"))), "Armour%s\nTaken off the damage of every hit." % each)
		if sim.stat(first, "range") >= 2.0:
			_stat(UIIcons.ui_icon("stat_range"), _num(sim.stat(first, "range")), "Range%s\nHow far it shoots, in tiles." % each)
		_stat(UIIcons.ui_icon("stat_speed"), _num(sim.stat(first, "speed")), "Speed%s\nTiles a second." % each)
	else:
		_stat(UIIcons.ui_icon("stat_people"), str(sel.size()), "%d units\nHow many are selected." % sel.size())
	if up > 0:
		_stat(UIIcons.ui_icon("stat_food"), _num(up), "Food\nEats %s food / min%s" % [_num(up), " (together)" if sel.size() > 1 else ""])
	if first.carry_n > 0 and sel.size() == 1:
		var w: Dictionary = Mods.data.game.get("carry_weights", {})
		var load: float = first.carry_n * float(w.get(first.carry_t, 1)) + int(first.get("hides", 0)) * float(w.get("hide", 0))
		var can: float = sim.stat(first, "carry", 20)
		var full: bool = load + float(w.get(first.carry_t, 1)) > can
		_stat(WindowParts.res_icon(first.carry_t, true), str(first.carry_n), "Load\nCarrying %d %s%s" % [first.carry_n, first.carry_t, (" + %d hides" % first.hides) if int(first.get("hides", 0)) > 0 else ""])
		_stat(UIIcons.ui_icon("stat_carry"), "%s/%d" % [_num(load), int(can)], "Weight\nWhat it carries weighs %s, and it can carry %d%s." % [_num(load), int(can), ": full" if full else ""],
			UITheme.GOLD if full else UITheme.TEXT)
	if sel.size() == 1:
		var doing := _doing(sim, first)
		if doing != "":
			_lines.append(doing)
	if slave and sel.size() == 1:
		_lines.append("No house room, no food: walks 20% slower. Can't fight. Freezes in a blizzard.")
	if first.st == "cannibal":
		_lines.append("Mad with hunger: hunting another villager! Give them an order to stop them.")
	if first.get("cold", false):
		_lines.append("Cold! Working and walking slower - bring them near a house or Village Center")
	if sim.regen_active(first):
		_lines.append("Fed: recovering health")
	elif first.hp < sim.max_hp(first) and sim.players[first.owner].get("starving", false):
		_lines.append("Starving: can't recover health until there's food")
	if not mine:
		return
	var fighters := _stance_ids(sim, sel)
	if not fighters.is_empty():
		_lines.append("Stance: %s" % {"": "Normal", "guard": "Guard Area", "aggressive": "Aggressive", "mixed": "mixed"}[_stance_of(sim, fighters)])
	if by_type.size() > 1:
		_type_row(by_type, Mods.data.units)
	_job_row(sim, sel)


func _building_info(sim: Sim, sel: Array, first: Dictionary) -> void:
	var d: Dictionary = sim.bdef(first)
	var mine: bool = first.owner == game.my_slot
	_portrait(Mods.team_tex(d.get("icon", ""), Mods.team_color(maxi(first.owner, 0))), d, first.type, "description")
	_name(d.get("name", first.type))
	# an abandoned building: what it gives, and who holds it
	if d.has("ruin"):
		var cl := int(first.get("claim", -1))
		_life = [[0.0, Color.WHITE, "Abandoned"]]
		_owner_stat(sim, cl)
		_stat(UIIcons.ui_icon("stat_bonus"), d.ruin.get("bonus", ""), "Bonus\n%s for whoever holds it." % d.ruin.get("bonus", ""), UITheme.GOLD)
		_lines.append("Unclaimed: build an Outpost right beside it to get the bonus." if cl < 0 else
			("Yours, while your Outpost beside it stands." if cl == game.my_slot else
			"Held by %s (their Outpost is beside it)." % sim.players[cl].name))
		return
	if sel.size() > 1 and d.get("wall", false):
		_wall_info(sim, sel)
		return
	if sel.size() > 1:
		_buildings_info(sim, sel, d)
	else:
		_life_bar(first.hp, sim.max_hp(first))
	_owner_stat(sim, first.owner)
	if sim.stat(first, "armor") > 0:
		_stat(UIIcons.ui_icon("stat_armor"), str(int(sim.stat(first, "armor"))), "Armour\nTaken off the damage of every hit.")
	if not first.done:
		var part: float = first.prog / (sim.stat(first, "build_time", 20) * Sim.TPS * 1000)
		_work.append([part, Color8(196, 146, 62), "Under construction: %d%%" % int(100.0 * part)])
	var room := int(sim.stat(first, "pop_provided"))
	if room > 0:
		_stat(UIIcons.ui_icon("stat_house"), "+%d" % room, "Housing\nRoom for %d people." % room)
	if d.has("resource") and first.done:
		if d.resource.get("infinite", false):
			if first.has("soil"):
				var out := int(round(sim.soil_mul(int(first.soil)) * sim.stat(first, "farm_rate", 1.0) * 100))
				_stat(WindowParts.res_icon("food", true), "%d%%" % out, "Farm output %d%%\nThe soil and your farming upgrades together." % out)
				_lines.append("Soil %d%%" % int(first.soil))
			_lines.append("Never runs out")
		else:
			_stat(WindowParts.res_icon("food", true), str(first.amount), "Food left: %d" % first.amount)
	if not first.done or not mine:
		return
	# a workshop (the kiln): who's working it and what it's doing (JOB-1)
	if d.has("crafts"):
		_craft_info(sim, first, d)
	if d.has("research_per_min"):
		var writes := "Research\nWrites %s research a minute (all yours: %s)" % [_num(sim.research_rate(first)), _num(sim.research_per_min(game.my_slot))]
		if d.has("research_per_worker"):
			writes += "\nEach villager inside: +%s a minute" % _num(float(d.research_per_worker))
		_stat(WindowParts.res_icon("research", true), _num(sim.research_rate(first)), writes)
	if sim.stat(first, "attack") > 0:
		_stat(UIIcons.ui_icon("stat_attack"), str(int(sim.stat(first, "attack"))), "Attack\nDamage of one arrow." + (" It only shoots with somebody inside." if d.get("attack_needs_garrison", false) else ""))
		_stat(UIIcons.ui_icon("stat_range"), _num(sim.stat(first, "range")), "Range\nHow far it shoots, in tiles.")
	var held := sim.ent(int(first.get("ruin", 0)))
	if not held.is_empty():
		_lines.append("Holds the %s: %s" % [sim.bdef(held).get("name", ""), sim.bdef(held).ruin.get("bonus", "")])
	if d.get("gate", false):
		_lines.append("Gates %s" % ("closed: nobody crosses" if first.get("locked", false) else "open: your side and allies cross, enemies can't"))
	var auto := str(first.get("auto", ""))
	if auto != "":
		var wait := str(first.get("auto_wait", ""))
		_lines.append("Auto-training %s%s" % [_plural(Mods.data.units.get(auto, {}).get("name", auto), 2), "" if wait == "" else " - " + _auto_wait(wait)])
	_queue_row(sim, first, d)
	if int(d.get("garrison", 0)) > 0:
		_garrison_row(first, d, int(d.garrison))


## A workshop: what it makes, and how far it is.
func _craft_info(sim: Sim, first: Dictionary, d: Dictionary) -> void:
	var what: String = str(d.crafts.keys()[0])
	var cdef: Dictionary = d.crafts[what]
	var made := int(cdef.get("amount", 10))
	var goods := _res_name(what).to_lower()
	var ws: Array = sim.claims.get(first.id, [])
	var working := ws.any(func(id): return sim.ents.has(id) and sim.ents[id].st == "craft" and sim.dist_to(sim.ents[id], first) <= Sim.REACH)
	if ws.is_empty():
		_lines.append("No worker: right-click it with a villager to make %s" % goods)
	elif first.get("cbatch", false):
		var part := int(first.get("cprog", 0)) / maxf(float(cdef.get("time", 6)) * Sim.TPS, 1.0)
		_work.append([part, Color8(196, 110, 62), "Making %d %s: %d%%" % [made, goods, int(100.0 * part)]])
		_lines.append("A worker is at it")
	elif working and first.get("cwait", false):
		_lines.append("Waiting for %s" % _cost_text(cdef.get("cost", {})))
	else:
		_lines.append("Worker on the way")
	_stat(WindowParts.res_icon(what, true), "%d every %d s" % [made, int(cdef.get("time", 6))], "%s\n%s -> %d %s every %d s while worked" % [_res_name(what), _cost_text(cdef.get("cost", {})), made, goods, int(cdef.get("time", 6))])


## What is being trained, researched, made or upgraded, the first with its progress. Click = cancel.
func _queue_row(sim: Sim, first: Dictionary, d: Dictionary) -> void:
	if first.queue.is_empty():
		return
	var q0: Dictionary = first.queue[0]
	var need := 1.0
	match q0.k:
		"u":
			need = sim.pstat(game.my_slot, "unit:" + q0.id, "train_time", 10)
		"p":
			need = float(d.get("produces", {}).get(q0.id, {}).get("time", 6))
		"g":
			need = float(d.get("upgrade", {}).get("time", 10))
		_:
			need = float(Mods.data.techs[q0.id].get("time", 20))
	var part: float = first.qprog / maxf(need * Sim.TPS, 1.0)
	var title := "%s %d%%" % [{"u": "Training", "g": "Upgrading", "p": "Making"}.get(q0.k, "Researching"), int(100.0 * part)]
	var bid: int = first.id
	for i in first.queue.size():
		var q: Dictionary = first.queue[i]
		var def: Dictionary = {"u": Mods.data.units, "g": Mods.data.buildings, "p": {}}.get(q.k, Mods.data.techs).get(q.id, {})
		var qi: int = i
		var b := _add_button(title, WindowParts.res_icon(q.id) if q.k == "p" else _team_pic(def), "%s\nClick to cancel" % def.get("name", _res_name(q.id)), true,
			func(): game.send({"t": "cancel", "b": bid, "i": qi}), {"box": queue_box})
		_corner_mark(b, UIIcons.ui_icon("cross"), 12.0, Color(2.9, 1.5, 1.2))      # (the icon is dark brown: this makes it red)
	queue_box.set_progress(title, part)


## Who is inside a tower, a palace or the Village Center (click one to let them out), and the places still free.
func _garrison_row(first: Dictionary, d: Dictionary, cap: int) -> void:
	var inside: Array = first.get("garrison", [])
	var villagers: bool = d.get("garrison_tag", "") == "villager"
	var who := str(d.get("garrison_label", "Villagers" if villagers else "Archers"))
	var hint := "Right-click it with %s selected to send them in%s." % ["villagers" if villagers else "archers or slingers",
		" (hold Alt)" if villagers and not d.has("research_per_worker") else ""]
	_stat(UIIcons.ui_icon("stat_garrison"), "%d/%d" % [inside.size(), cap], "%s inside: %d/%d\n%s" % [who, inside.size(), cap, hint])
	if inside.is_empty() and cap > 4:
		return
	var title := "%s inside" % who
	var bid: int = first.id
	for u in inside:
		var uid: int = u.id
		var ud: Dictionary = game.sim.udef(u)
		_add_button(title, _team_pic(ud), "%s inside\n%s. Click to let them out." % [ud.get("name", u.type),
			"Writing research" if d.has("research_per_worker") else ("Safe, and helping to shoot" if villagers else "Shooting from the tower")], true,
			func(): game.send({"t": "ungarrison", "b": bid, "u": uid}), {"box": queue_box})
	for i in (cap - inside.size() if cap <= 7 else 0):       # (of many places only the number is shown)
		var free := Panel.new()
		free.add_theme_stylebox_override("panel", UITheme.inset())
		free.custom_minimum_size = Vector2(SMALL, SMALL)
		free.set_meta("group", title)
		free.set_meta("tip", "A free place\n" + hint)
		queue_box.add_child(free)


func _resource_info(first: Dictionary) -> void:
	var rd: Dictionary = Mods.data.resources.get(first.type, {})
	_name(rd.get("name", first.type))
	if not _res_portraits.has(first.type):
		_res_portraits[first.type] = _resource_portrait(rd)
	_portrait(_res_portraits[first.type], rd, first.type, "desc")
	var colors := {"wood": Color8(150, 104, 58), "clay": Color8(182, 98, 62), "metal": Color8(200, 112, 60), "food": Color8(124, 150, 62)}
	_life = [[first.amount / maxf(float(rd.get("amount", first.amount)), 1.0), colors.get(first.rtype, Color8(140, 130, 116)), "%d %s left" % [first.amount, first.rtype]]]
	if rd.get("desc", "") != "":
		_lines.append(rd.desc)


## What stands on the map, cut out of its picture without the empty edges; of an animal one picture of its sheet.
var _res_portraits := {}
func _resource_portrait(rd: Dictionary) -> Texture2D:
	var sprites: Array = rd.get("sprites", [])
	var pic: Texture2D = null if sprites.is_empty() else Mods.tex(sprites[0])
	var img: Image = null if pic == null else pic.get_image()
	if img == null:
		return pic
	var frame := Rect2i(0, 0, img.get_width() / (int(rd.get("sheet_frames", 1)) if rd.has("sheet") else 1), img.get_height())
	var used := img.get_region(frame).get_used_rect()
	var cut := AtlasTexture.new()
	cut.atlas = pic
	cut.region = used if used.has_area() else frame
	return cut


## Several buildings that are no wall: how many of what, and their life together. (The commands are the first one's.)
func _buildings_info(sim: Sim, sel: Array, d: Dictionary) -> void:
	var by_type := _by_type(sim, sel, "b")
	var hp := 0
	var most := 0
	for t in by_type:
		for id in by_type[t]:
			hp += int(sim.ents[id].hp)
			most += int(sim.max_hp(sim.ents[id]))
	_life_bar(hp, most)
	if by_type.size() == 1:
		_name("%d %s" % [sel.size(), _plural(d.get("name", ""), sel.size())])
	else:
		_name("%d buildings" % sel.size())
		_type_row(by_type, Mods.data.buildings)


## Several wall pieces selected (double-click a wall): totals.
func _wall_info(sim: Sim, sel: Array) -> void:
	var hp := 0
	var most := 0
	var parts := _pieces(sim, sel)
	var n := {"wooden": 0, "brick": 0, "gate": 0, "tower": 0}
	for e in parts:
		hp += int(e.hp)
		most += int(sim.max_hp(e))
		# a two-piece gate is one gate (count it on the half with the lower id)
		if e.has("pair") and int(e.pair) < int(e.id) and sel.has(int(e.pair)):
			continue
		var bd: Dictionary = sim.bdef(e)
		n["gate" if bd.get("gate", false) else ("tower" if "tower" in bd.get("tags", []) else ("wooden" if bd.has("upgrade") else "brick"))] += 1
	var all_bridge := parts.all(func(e): return sim.bdef(e).get("bridge", false))
	_name(("Bridge (%d pieces)" if all_bridge else "Wall (%d pieces)") % parts.size())
	_life_bar(hp, most)
	_owner_stat(sim, parts[0].owner)
	# short summary: "15 wooden, 13 brick, 2 gates, 2 towers"
	var words := PackedStringArray()
	for what in n:
		if n[what] > 0:
			words.append("%d %s" % [n[what], ("plain" if all_bridge else what) if what in ["wooden", "brick"] else _plural(what, n[what])])
	_lines.append(", ".join(words))
	var upgrading := parts.filter(func(e): return e.queue.size() > 0).size()
	if upgrading > 0:
		_lines.append("Upgrading %d..." % upgrading)


## The buildings among what is selected.
func _pieces(sim: Sim, sel: Array) -> Array:
	return sel.map(func(id): return sim.ents.get(id, {})).filter(func(e): return not e.is_empty() and e.k == "b")


# ---------------------------------------------------------------- the right panel: its commands
func _unit_commands(sim: Sim, sel: Array) -> void:
	var by_type := _by_type(sim, sel, "u")
	if build_page == "":
		_arms_buttons(sim, sel, false)
		_stance_buttons(sim, sel)
	# (a group of builders only, like villagers with the Leader, keeps its build menu)
	if by_type.size() > 1 and not by_type.keys().all(func(ut): return Mods.data.units[ut].get("can_build", false)):
		return
	# walls, gates and towers have their own page behind a wide "Defenses" tablet
	if build_page != "":
		_add_button("Back", UIIcons.ui_icon("back"), "Back to buildings", true, func(): _set_page(""))
	var has_group := false
	for bt in Mods.data.buildings:
		var bd: Dictionary = Mods.data.buildings[bt]
		if bd.get("hidden", false):
			continue
		if not sel.any(func(id): return sim.ents.has(id) and sim.ents[id].k == "u" and sim.can_unit_build(sim.ents[id], bt)):
			continue
		if str(bd.get("group", "")) != build_page:
			if build_page == "" and bd.get("group", "") == "defense":
				has_group = true
			continue
		var cost: Dictionary = sim.build_cost(game.my_slot, bt)
		var ok: bool = sim.has_reqs(game.my_slot, bd.get("requires", []))
		var tip := "%s\nCost: %s\n%s" % [bd.get("name", bt), _cost_text(cost) if cost.size() > 0 else "FREE (your first one)", bd.get("description", "")]
		if not ok:
			tip += _requires_text(bd)
		if bd.has("limit") and sim.count_of(game.my_slot, bt) >= int(bd.limit):
			ok = false
			tip += "\nYou already have %s." % ("one" if int(bd.limit) == 1 else "%d" % int(bd.limit))
		if bd.get("line", false):
			tip += "\nClick the start, then the end: the wall fills in between. Shift-click to keep going (corners). Right-click to start over."
		if bd.get("on_wall", false):
			tip += "\nCan be built onto one of your walls."
		if game.can_rotate(bt):
			tip += "\n%s turns it while you place it." % Settings.key_name("rotate_building")
		if bd.has("upgrade") and Mods.data.buildings.has(bd.upgrade.get("to", "")):
			tip += "\nUpgrade to %s later for %s each." % [Mods.data.buildings[bd.upgrade.to].get("name", ""), _cost_text(bd.upgrade.get("cost", {}))]
		_add_button(_build_group(bd), _team_pic(bd), tip, ok and sim.can_afford(game.my_slot, cost), func(): game.start_placing(bt),
			{"cost": cost, "locked": not ok, "time": float(bd.get("build_time", 20))})
	if has_group:
		_add_button("Build: defenses", UIIcons.ui_icon("build"), "Defenses\nWalls, gates and watchtowers, in wood or brick.", true, func(): _set_page("defense"),
			{"wide": UIIcons.ui_icon("walls")})


## Under which title a building stands in the build menu.
func _build_group(bd: Dictionary) -> String:
	if bd.get("group", "") == "defense":
		return "Bridges" if bd.get("bridge", false) else ("Walls" if bd.get("line", false) else "Gates and towers")
	return "Build: army" if (bd.has("trains") or bd.has("researches")) and not bd.get("is_capital", false) else "Build: village"


func _building_commands(sim: Sim, sel: Array, first: Dictionary) -> void:
	var d: Dictionary = sim.bdef(first)
	if d.has("ruin"):
		return
	if sel.size() > 1 and d.get("wall", false):
		var parts := _pieces(sim, sel)
		_gate_button(sim, parts)
		_upgrade_button(sim, parts)
		_demolish_button(sim, parts)
		return
	if first.done:
		_working_commands(sim, sel, first, d)
	_demolish_button(sim, [first])


## What a finished building can do: orders, then training, research and making things.
func _working_commands(sim: Sim, sel: Array, first: Dictionary, d: Dictionary) -> void:
	var bid: int = first.id
	var trains: Array = d.get("trains", [])
	if d.get("market", false):
		_add_button("Trade", UIIcons.ui_icon("trade"), "Open the Market\nTrade materials and send them to other players.", true, func(): market.open(),
			{"wide": UIIcons.ui_icon("send")})
	if not trains.is_empty():
		_training_orders(sim, sel, first, trains)
	if d.get("is_capital", false):
		_arms_buttons(sim, [], true)
	# gates (and gated bridges): open or close them
	if d.get("gate", false):
		_gate_button(sim, [first])
	if first.get("garrison", []).size() > 1:
		_add_button("Orders", UIIcons.ui_icon("leave"), "Let everyone out", true, func(): game.send({"t": "ungarrison", "b": bid}))
	# wooden defenses and houses: upgrade to brick and stone
	if d.has("upgrade") and first.queue.is_empty():
		_upgrade_button(sim, [first])
	for u0 in trains:
		if not Mods.data.units.has(u0) or not sim.rule_allows(Mods.data.units[u0]):
			continue
		var u: String = sim.unit_for(game.my_slot, u0)    # the Elite version once upgraded
		var ud: Dictionary = Mods.data.units[u]
		var ok: bool = sim.has_reqs(game.my_slot, ud.get("requires", []))
		var cost: Dictionary = sim.unit_cost(game.my_slot, u)
		var on_auto: bool = str(first.get("auto", "")) == u0
		var tip := "Train %s\nCost: %s\nEats %s food / min\n%s" % [ud.get("name", u), _cost_text(cost),
			_num(sim.pstat(game.my_slot, "unit:" + u, "upkeep", 0)), ud.get("description", "")]
		if not ok:
			tip += _requires_text(ud)
		tip += "\nRight-click: %s" % ("stop auto-training" if on_auto else "keep training these (auto)")
		var tb := _add_button("Train", _team_pic(ud), tip, ok and sim.can_afford(game.my_slot, cost), func(): _train(bid, u),
			{"cost": cost, "locked": not ok, "time": sim.pstat(game.my_slot, "unit:" + u, "train_time", 10)})
		tb.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
				_set_auto(sim, u0 if not on_auto else ""))
		if on_auto:
			_badge(tb, "AUTO")
	# (founding a civilization is done in the Upgrades window)
	var p: Dictionary = sim.players[game.my_slot]
	for t in d.get("researches", []):
		if not Mods.data.techs.has(t) or p.techs.has(t) or sim._tech_queued(game.my_slot, t) or not sim.tech_allowed(game.my_slot, t):
			continue
		var td: Dictionary = Mods.data.techs[t]
		var ok: bool = sim.has_reqs(game.my_slot, td.get("requires", []))
		var cost: Dictionary = td.get("cost", {})
		var tip := "Research %s\nCost: %s\nTakes effect at once.\n%s" % [td.get("name", t), _cost_text(cost), td.get("description", "")]
		if not ok:
			tip += _requires_text(td)
		_add_button("Research", _team_pic(td), tip, ok and sim.can_afford(game.my_slot, cost), func(): game.send({"t": "research", "b": bid, "tech": t}), {"cost": cost, "locked": not ok})
	# workshops: make goods
	var prods: Dictionary = d.get("produces", {})
	for what in prods:
		var pd: Dictionary = prods[what]
		var cost: Dictionary = pd.get("cost", {})
		_add_button("Make", WindowParts.res_icon(what), "Fire %d %s\nCost: %s\nTakes %d s" % [int(pd.get("amount", 10)), _res_name(what).to_lower(), _cost_text(cost), int(pd.get("time", 6))],
			sim.can_afford(game.my_slot, cost), func(): game.send({"t": "produce", "b": bid, "what": what}), {"cost": cost, "time": float(pd.get("time", 6))})


## Auto-train (AUTO-1/2), one tablet to switch it on or off, and where the new units go.
func _training_orders(sim: Sim, sel: Array, first: Dictionary, trains: Array) -> void:
	var cur := str(first.get("auto", ""))
	var unit := cur if cur != "" else str(trains[0])
	var unm := _plural(str(Mods.data.units.get(unit, {}).get("name", unit)), 2)
	var wait := str(first.get("auto_wait", ""))
	var tip := "Auto-train: %s\n" % ("on" if cur != "" else "off")
	if cur != "" and wait != "":
		tip += "Now " + _auto_wait(wait) + ".\n"
	tip += "Keeps training %s here, one after another. Waits by itself while the houses are full or something runs short, and carries on when it can.\nRight-click a unit's button to auto-train that one instead." % [
		unm + ("" if cur != "" else " (or right-click another unit)")]
	var ab := _add_button("Orders", UIIcons.ui_icon("auto"), tip, true, func(): _set_auto(sim, "" if cur != "" else unit), {"on": cur != ""})
	ab.name = "AutoTrain"
	ab.set_meta("auto_train", true)
	# spawn point: where new units from this building (and others like it that are selected) go
	var trainers: Array = sel.filter(func(id): return sim.ents.has(id) and sim.ents[id].owner == game.my_slot \
		and sim.ents[id].done and sim.bdef(sim.ents[id]).has("trains"))
	var has_flag: bool = first.get("rally", Vector2i(-1, -1)).x >= 0
	var sb := _add_button("Orders", UIIcons.ui_icon("rally"), "Spawn point\n%sClick, then click on the map to plant a flag:\nnew units from %s walk there.\nClick the building itself to remove the flag.\nShift-click: keep placing.  Right-click / Esc: cancel." % [
		"It is set: a dotted line leads to the flag.\n" if has_flag else "", "these buildings" if trainers.size() > 1 else "this building"],
		true, func(): game.start_rally(trainers))
	sb.name = "SpawnPoint"


## Why auto-training stands still.
func _auto_wait(wait: String) -> String:
	return {"housing": "paused: your houses are full", "locked": "paused: not unlocked yet",
		"max": "paused: you have as many as you can"}.get(wait, "paused: needs more %s" % _res_name(wait).to_lower())


func _requires_text(def: Dictionary) -> String:
	return "\nRequires: " + ", ".join(def.get("requires", []).map(func(r): return Mods.data.techs.get(r, {}).get("name", r)))


const JOBS := ["food", "wood", "clay", "metal", "bricks", "build", "idle"]
const JOB_NAMES := {"food": "gathering food", "wood": "cutting wood", "clay": "digging clay", "metal": "mining metal", "bricks": "making bricks",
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


## What one unit is doing, in words ("" = nothing worth a line).
func _doing(sim: Sim, e: Dictionary) -> String:
	match e.st:
		"feast":
			return "Eating..."
		"attack":
			return "Fighting"
		"move":
			return "Walking"
		"garrison":
			return "Going inside"
		"gather", "return", "craft", "build":
			var words: String = JOB_NAMES.get(villager_job(sim, e), "")
			return words.left(1).to_upper() + words.substr(1)
		"idle":
			return "Idle" if villager_job(sim, e) != "" else ""
	return ""


## Several villagers: what they're all doing, one small tablet per job (click = just those).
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
	for j in JOBS:
		if not by_job.has(j):
			continue
		var ids: Array = by_job[j]
		var b := _add_button("Villagers at work", UIIcons.ui_icon(j) if j in ["build", "idle"] else WindowParts.res_icon(j), "%d %s %s\nClick: select only these\nShift-click: leave these out" % [
			ids.size(), "villager" if ids.size() == 1 else "villagers", JOB_NAMES[j]], true, func(): _pick_type(ids), {"box": queue_box})
		_count_badge(b, ids.size())


## "To arms" beside "gather last resource": for the selected villagers, or (from the Village Center) for all: those
## it called to arms.
func _arms_buttons(sim: Sim, sel: Array, everyone: bool) -> void:
	var vils := []
	var fighting := 0
	var away := 0            # have a job to go back to
	for id in (sim.active if everyone else sel):
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k == "u" and e.owner == game.my_slot and "civilian" in sim.udef(e).get("tags", []):
			vils.append(id)
			if not e.get("prev", {}).is_empty():
				fighting += 1
			if not everyone and sim.has_job_to_resume(e):
				away += 1
	if vils.is_empty():
		return
	var key := Settings.key_name("call_to_arms")
	var tip := ("To arms!\nRing the bell: every villager near an enemy drops their work and fights." if everyone else
		"To arms!\n%s fight the nearest enemies." % ("This villager will" if vils.size() == 1 else "These %d villagers" % vils.size())) + \
		"\nWhen it's clear they go back to the job they were doing.\nHotkey: %s (with nobody selected: every villager)" % key
	_add_button("Orders", UIIcons.ui_icon("to_arms"), tip, true,
		func(): game.send({"t": "to_arms", "all": true} if everyone else {"t": "to_arms", "ids": vils}), {"key": key})
	if not everyone:
		var again := Settings.key_name("back_to_work")
		var back := _add_button("Orders", UIIcons.ui_icon("back_to_work"),
			"Gather last resource\nBack to the job they had before you sent them to fight or walk: the resource they gathered, or the building they were at.%s\nHotkey: %s" \
			% ["" if away > 0 else "\nNobody here needs it: they are at work, or had no job yet.", again], away > 0,
			func(): game.send({"t": "back_to_work", "ids": vils}), {"key": again})
		if away > 0:
			_count_badge(back, away)
	elif fighting > 0:
		var w := _add_button("Orders", UIIcons.ui_icon("back_to_work"),
			"Back to work\n%d villager%s stop fighting and go back to their jobs." % [fighting, "" if fighting == 1 else "s"], true,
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
	if name.ends_with("s"):
		return name
	if name.ends_with("thy"):
		return name.substr(0, name.length() - 1) + "ies"
	return name + "s"


## How many, in the bottom right corner of a tablet.
func _count_badge(b: Button, n: int) -> void:
	_corner_text(b, str(n), 14, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_BOTTOM)


## A little word in the bottom corner of a tablet (AUTO, ON), over its picture.
func _badge(b: Button, txt: String) -> void:
	_corner_text(b, txt, 10, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_BOTTOM)


func _corner_text(b: Button, txt: String, size: int, across: HorizontalAlignment, down: VerticalAlignment) -> void:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_override("font", UITheme.bold_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color8(255, 240, 200))
	l.add_theme_color_override("font_outline_color", Color8(30, 18, 8))
	l.add_theme_constant_override("outline_size", 5)
	l.horizontal_alignment = across
	l.vertical_alignment = down
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	l.offset_left = 4
	l.offset_right = -3
	l.offset_top = -1
	l.offset_bottom = 1


## A small picture in the top right corner of a tablet: locked, what is missing, cancel.
func _corner_mark(b: Button, pic: Texture2D, size: float, tint := Color.WHITE) -> void:
	var t := TextureRect.new()
	t.texture = pic
	t.modulate = tint
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(t)
	t.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	t.offset_left = -size - 1.0
	t.offset_right = -1.0
	t.offset_top = 1.0
	t.offset_bottom = size + 1.0


var build_page := ""      # "" = normal buildings, "defense" = walls, gates and towers
var _page_sel := ""


func _set_page(pg: String) -> void:
	build_page = pg
	_sig = ""


## The soldiers of mine among these (not the Leader): the ones that have a stance.
func _stance_ids(sim: Sim, sel: Array) -> Array:
	return sel.filter(func(id): return sim.ents.has(id) and sim.ents[id].k == "u" and sim.ents[id].owner == game.my_slot \
		and sim.is_military(sim.ents[id]) and not sim.udef(sim.ents[id]).get("can_build", false))


## The stance they all have, or "mixed".
func _stance_of(sim: Sim, ids: Array) -> String:
	var cur := str(sim.ents[ids[0]].get("stance", ""))
	return cur if ids.all(func(id): return str(sim.ents[id].get("stance", "")) == cur) else "mixed"


## Stances for the soldiers selected (CMB-1): Guard Area and Aggressive, each a toggle (off = normal).
func _stance_buttons(sim: Sim, sel: Array) -> void:
	var ids := _stance_ids(sim, sel)
	if ids.is_empty():
		return
	var cur := _stance_of(sim, ids)
	for pair in [["guard", "Guard Area\nStay by this spot (or where you send them next) and take on any enemy that comes within %d tiles, then come back." % Sim.GUARD_RADIUS],
			["aggressive", "Aggressive\nGo after the closest enemy unit, soldier or villager, up to %d tiles away, and the next one after it." % Sim.AGGRO_RADIUS]]:
		var st: String = pair[0]
		var on := cur == st
		var b := _add_button("Stance", UIIcons.ui_icon("stance_" + st), pair[1] + ("\nClick again: back to normal." if on else ""), true,
			func(): game.send({"t": "stance", "ids": ids, "s": "" if on else st}), {"on": on})
		b.name = "Stance_" + st
		b.set_meta("stance", st)


func _train(bid: int, u: String) -> void:
	game.send({"t": "train", "b": bid, "u": u})
	var p: Dictionary = game.sim.players[game.my_slot]
	if p.pop >= p.pop_cap:
		game.tell_housing(Time.get_ticks_msec())      # (it's queued, but waits for a house)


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
	var key := Settings.key_name("delete_selected")
	var tip := "Demolish %s\nYou get back half of what %s cost: %s\nClick twice to confirm (the %s key doesn't ask)." % [
		what, "it" if ids.size() == 1 else "they", _cost_text(back) if not back.is_empty() else "nothing", key]
	var btn := _add_button("Demolish", UIIcons.ui_icon("demolish"), tip, true, func(): pass)
	btn.name = "Demolish"
	btn.set_meta("key", key)
	btn.add_theme_font_size_override("font_size", 13)
	var ask := func():
		btn.icon = null
		btn.text = "Sure?"
		btn.self_modulate = Color(1.0, 0.55, 0.45)
	if Time.get_ticks_msec() - _demolish_at < 3000 and _demolish_ids == ids:
		ask.call()
	btn.pressed.connect(func():
		if Time.get_ticks_msec() - _demolish_at < 3000 and _demolish_ids == ids:
			_demolish_at = -100000
			game.send({"t": "delete", "ids": ids})
		else:
			_demolish_at = Time.get_ticks_msec()
			_demolish_ids = ids
			ask.call())


## Open / close gates: one button that does the opposite of what the (first) gate is now.
func _gate_button(sim: Sim, parts: Array) -> void:
	var gates := parts.filter(func(e): return e.done and sim.bdef(e).get("gate", false))
	if gates.is_empty():
		return
	var closed: bool = gates[0].get("locked", false)
	var gids: Array = gates.map(func(e): return e.id)
	var tip := "Open the gates\nYour people and your allies can cross again (enemies still can't)." if closed \
		else "Close the gates\nNobody gets through, not even your own people, until you open them again."
	_add_button("Orders", UIIcons.ui_icon("gate_open" if closed else "gate_closed"), tip, true,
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
		_add_button("Upgrade", UIIcons.ui_icon("upgrade"), tip, known, func(): game.send({"t": "upgrade", "ids": ids}), {"cost": cost, "locked": not known, "wide": _team_pic(td)})


## The picture of a unit, building or upgrade in my colour.
func _team_pic(def: Dictionary) -> Texture2D:
	return Mods.team_tex(def.get("icon", ""), Mods.team_color(game.my_slot))


## A tablet in one of the groups of the right panel, or of the box given. More can be said about it in opts:
## cost and time (boxes in the description, and a mark on the tablet when there is too little), locked (needs an
## upgrade first), on (a switch that is on), key (its hotkey), wide (a second picture beside the first), box
## (queue_box: a small one there).
func _add_button(group: String, pic: Texture2D, tip: String, enabled: bool, cb: Callable, opts := {}) -> Button:
	var small: bool = opts.has("box")
	var b := UITheme.tablet_button(pic, int(SMALL if small else BIG))
	b.set_meta("group", group)
	b.set_meta("tip", tip)       # shown by _update_hover_tip (Godot's own tooltip can't survive the rebuilds)
	for what in ["cost", "time", "key"]:
		if opts.has(what):
			b.set_meta(what, opts[what])
	b.disabled = not enabled
	b.pressed.connect(cb)
	(opts.box if small else buttons).add_child(b)
	if opts.has("wide"):
		b.icon = null
		b.custom_minimum_size.x = BIG * 2.0 + 3.0
		for i in 2:
			var one := TextureRect.new()
			one.texture = [pic, opts.wide][i]
			one.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			one.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED if one.texture.get_height() <= 24 else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			one.mouse_filter = Control.MOUSE_FILTER_IGNORE
			one.modulate = Color.WHITE if enabled else Color(0.45, 0.4, 0.38)
			b.add_child(one)
			one.position = Vector2(4.0 + i * (BIG + 1.0), 3.0)
			one.size = Vector2(BIG - 6.0, BIG - 6.0)
	if opts.get("on", false):
		b.toggle_mode = true
		b.set_pressed_no_signal(true)
		_badge(b, "ON")
	if opts.has("key"):
		_corner_text(b, opts.key, 11, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_TOP)
	if opts.get("locked", false):
		b.add_theme_color_override("icon_disabled_color", Color(0.3, 0.27, 0.25, 0.75))
		_corner_mark(b, UIIcons.ui_icon("locked"), 24.0, Color(2.9, 4.0, 3.8))      # (dark brown made sand-coloured)
	elif not enabled:
		# (can't be paid: the picture stays, faded, with the first thing there's too little of)
		b.add_theme_color_override("icon_disabled_color", Color(0.62, 0.42, 0.38))
		var have: Dictionary = game.sim.players[game.my_slot].res
		for r in opts.get("cost", {}):
			if int(have.get(r, 0)) < int(opts.cost[r]):
				_corner_mark(b, WindowParts.res_icon(r, true), 16.0)
				break
	return b
