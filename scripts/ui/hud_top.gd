extends "res://scripts/ui/hud_panels.gd"
## The interface, part 3: the top bar: materials and their hover cards, head count, food, the season,
## disaster warnings, idle villagers.
## One class split over files (each extends the one before; scripts/ui/hud.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to hud_base.gd for ones defined further down.


## Food per minute: what came in, what everyone eats, and the difference.
func food_rates(sim: Sim, p: Dictionary) -> Dictionary:
	_food_hist.append([sim.tick, int(p.food_in), int(p.food_spent)])
	# keep one minute of samples (game time)
	while _food_hist.size() > 2 and sim.tick - int(_food_hist[1][0]) >= 60 * Sim.TPS:
		_food_hist.pop_front()
	var first: Array = _food_hist[0]
	var secs := float(sim.tick - int(first[0])) / Sim.TPS
	var per_min := 60.0 / maxf(secs, 1.0)
	var eat := float(p.get("upkeep_rate", 0.0))
	if sim.tick < Sim.UPKEEP_SECONDS * Sim.TPS:
		eat = _upkeep_now(sim, p.slot)
	var income := (int(p.food_in) - int(first[1])) * per_min
	return {"income": income, "eaten": eat, "net": income - eat,
		"spent": (int(p.food_spent) - int(first[2])) * per_min, "measured": secs >= 15.0}


func _upkeep_now(sim: Sim, slot: int) -> float:
	var t := 0.0
	# (my own things only, where the game has a list of them, as in _census: not everyone on the map)
	var ids: Array = sim.active
	if slot == game.my_slot and game._mine_at >= 0 and game._mine_at <= sim.tick and sim.tick - game._mine_at < 10:
		ids = game._mine
	for id in ids:
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k == "u" and e.owner == slot:
			t += sim.stat(e, "upkeep", 0)
	return t


func _res_name(r: String) -> String:
	return str(Mods.data.game.get("resource_info", {}).get(r, {}).get("name", r.capitalize()))


func _res_text(r: String) -> String:
	return str(Mods.data.game.get("resource_info", {}).get(r, {}).get("text", ""))


## Hover popups for wood, clay, metal and People (food has its own, with the eating breakdown).
## Everything the top bar counts across your people, in ONE pass over the game's units (there were five,
## each walking all 8,000 at the population cap, landing together as a 40-60 ms pause twice a second):
## how many of each kind, villagers and what they're gathering, soldiers, idle villagers, the cold.
var _cs := {}
var _cs_kinds := {}      # (for the library, native/bd_sim/src/view.rs) unit type -> 1 a villager + 2 a soldier
var _cs_gives := {}      # building type -> the material worked there
var _cs_job := {}
static func _census_run(job: Dictionary, nat) -> void:
	job["ok"] = nat.census(job)


func _census_take(job: Dictionary) -> void:
	_cs = {}
	for k in ["groups", "on", "idle", "vills", "soldiers", "cold"]:
		_cs[k] = job[k]
	if job["own_list"]:
		_cs.idle.sort()


## `aside`: only begun, on a helper core (game_base.gd read_aside); _census_take has the answer.
func _census(sim: Sim, aside := false) -> void:
	var mine: int = game.my_slot
	var groups := {}
	var on := {}
	var idle := []
	var vills := 0
	var soldiers := 0
	var cold := 0
	var kinds := {}          # unit type -> [carries things (a villager)?, a soldier?]
	var ents: Dictionary = sim.ents
	# only my own things: the game's list of them (remade every second after a step, and added to as
	# new ones appear), not every unit on the map; the whole map only before that list is made
	var ids: Array = sim.active
	var own_list: bool = game._mine_at >= 0 and game._mine_at <= sim.tick and sim.tick - game._mine_at < 10
	if own_list:
		ids = game._mine
	if game.vision != null and game.vision._nv != null:
		if _cs_kinds.is_empty():
			for ty in sim.D["units"]:
				var one := {"k": "u", "type": ty}
				_cs_kinds[ty] = (1 if int(sim.udef(one).get("carry", 0)) > 0 else 0) + (2 if sim.is_military(one) else 0)
			for ty in sim.D["buildings"]:
				_cs_gives[ty] = str(sim.D["buildings"][ty].get("resource", {}).get("type", "food"))
		var job := {"ents": ents, "ids": ids, "mine": mine, "kinds": _cs_kinds, "gives": _cs_gives, "own_list": own_list}
		if aside:
			_cs_job = job
			game.read_aside("census", _census_run.bind(job, game.vision._nv_aside))
			return
		if game.vision._nv.census(job) == true:
			_census_take(job)
			return
	for id in ids:
		var e = ents.get(id)
		if e == null or e["owner"] != mine or e["k"] != "u":
			continue
		var ty: String = e["type"]
		groups[ty] = groups.get(ty, 0) + 1
		var kind = kinds.get(ty)
		if kind == null:
			kind = [int(sim.udef(e).get("carry", 0)) > 0, sim.is_military(e)]
			kinds[ty] = kind
		if kind[0]:
			vills += 1
			var st: String = e["st"]
			if st == "idle":
				idle.append(id)
			elif st == "gather" or st == "return":
				var t := sim.ent(e["tgt"])
				var rt: String = sim._rtype(t) if not t.is_empty() else str(e["carry_t"])
				on[rt] = on.get(rt, 0) + 1
		if kind[1]:
			soldiers += 1
		if e.get("cold", false):
			cold += 1
	if own_list:
		idle.sort()        # (in the order the whole map would give them: idle villagers are visited in turn)
	_cs = {"groups": groups, "on": on, "idle": idle, "vills": vills, "soldiers": soldiers, "cold": cold}


func _update_res_tips(sim: Sim, p: Dictionary) -> void:
	if _cs.is_empty():
		_census(sim)
	var on: Dictionary = _cs.on
	var vills: int = _cs.vills
	for r in res_panels:
		if r == "food":
			continue
		if r == "research":
			var scholars := 0
			for id in sim.buildings_of(game.my_slot):
				if sim.bdef(sim.ents[id]).has("research_per_worker"):
					scholars += sim.ents[id].get("garrison", []).size()
			var rpm := sim.research_per_min(game.my_slot)
			res_panels[r].tooltip_text = "RESEARCH:  %d\n\n%s\n\nWriting %s a minute (%d scholar%s in your Palace)%s" % [
				int(p.res.get(r, 0)), _res_text(r), _num(rpm), scholars, "" if scholars == 1 else "s",
				"" if rpm > 0 else "\nNothing is writing research yet: build a Village Center."]
			if research_rate:
				research_rate.text = "+%s/m" % _num(rpm)
			continue
		res_panels[r].tooltip_text = "%s:  %d\n\n%s\n\nVillagers gathering it:  %d" % [
			_res_name(r).to_upper(), int(p.res.get(r, 0)), _res_text(r), on.get(r, 0)]
		if r == "wood" and sim.season_def().get("cold", false):
			res_panels[r].tooltip_text += "\nFirewood for your homes: %s a minute%s" % [_num(sim.firewood_per_min(game.my_slot)),
				"  - OUT! Your homes are cold." if p.get("no_firewood", false) else ""]
	_food_gatherers = on.get("food", 0)
	var soldiers: int = _cs.soldiers
	var inside := 0
	for id in sim.buildings_of(game.my_slot):
		for u in sim.ents[id].get("garrison", []):
			inside += 1
			if sim.is_military(u):
				soldiers += 1
			elif sim.udef(u).get("carry", 0) > 0:
				vills += 1
	var room: int = p.pop_cap - p.pop
	var tip := "PEOPLE:  %d / %d\n\nHow many people you have, out of how many your houses\nand Village Centers can shelter.\n\nVillagers:  %d   (%d not gathering)\nSoldiers:  %d\n%s" % [
		p.pop, p.pop_cap, vills, vills - on.values().reduce(func(a, b): return a + b, 0), soldiers,
		("Inside towers and the Palace:  %d\n" % inside) if inside > 0 else ""]
	tip += "\nNo room for more: build a House." if room <= 0 else "\nRoom for %d more." % room
	pop_panel.tooltip_text = tip


var _food_gatherers := 0


func _update_food(sim: Sim, p: Dictionary) -> void:
	var r := food_rates(sim, p)
	var net: float = r.net
	if not r.measured:
		food_rate.text = "-%d/m" % int(round(r.eaten))
		food_rate.add_theme_color_override("font_color", UITheme.MUTED)
	else:
		food_rate.text = ("+%d/m" if net >= 0 else "%d/m") % int(round(net))
		food_rate.add_theme_color_override("font_color", Color8(150, 220, 120) if net >= 0 else Color8(240, 110, 80))
	# who eats what
	if _cs.is_empty():
		_census(sim)
	var groups: Dictionary = (_cs.groups as Dictionary).duplicate()   # unit type -> count
	# (those inside towers and the Palace eat too)
	for id in sim.buildings_of(game.my_slot):
		for u in sim.ents[id].get("garrison", []):
			groups[u.type] = groups.get(u.type, 0) + 1
	var lines := ["%s:  %d" % [_res_name("food").to_upper(), int(p.res.get("food", 0))], "", _res_text("food"), "",
		"Villagers gathering it:  %d" % _food_gatherers]
	lines.append(("Gathered:  %d / min" % int(round(r.income))) if r.measured else "Gathered:  measuring...")
	lines.append("Eaten:  %d / min" % int(round(r.eaten)))
	var keys := groups.keys()
	keys.sort_custom(func(a, b): return groups[a] > groups[b])
	for t in keys:
		var each := sim.pstat(game.my_slot, "unit:" + t, "upkeep", 0)
		if each > 0:
			var nm: String = Mods.data.units.get(t, {}).get("name", t)
			lines.append("    %d %s x %s = %s" % [groups[t], nm, _num(each), _num(each * groups[t])])
	if r.measured:
		lines.append("Net (gathered - eaten):  %s / min" % (("+%d" if net >= 0 else "%d") % int(round(net))))
		if r.spent > 0:
			lines.append("Spent on training and building:  %d / min" % int(round(r.spent)))
		if net < 0 and p.res.get("food", 0) > 0:
			lines.append("")
			lines.append("Food runs out in about %d min." % maxi(1, int(p.res.food / -net)))
	if p.get("starving", false):
		lines.append("")
		lines.append("STARVING: units work, walk and fight slower, lose health and die until there's food.")
	if int(p.get("despair_until", 0)) > game.sim.tick:
		lines.append("Your people are shaken by the famine: villagers work 15%% slower (%d s)." % ((int(p.despair_until) - game.sim.tick) / Sim.TPS))
	food_panel.tooltip_text = "\n".join(lines)


func _num(x: float) -> String:
	return str(int(x)) if absf(x - round(x)) < 0.05 else "%.1f" % x


## A dark recessed plate on the top bar; returns the row to put icon + text in.
## A small see-through chip on the top bar.
func _update_season(sim: Sim) -> void:
	if sim.season_ticks <= 0:
		return
	var sn := sim.season()
	var sd: Dictionary = sim.season_def()
	if sn != _season_shown:
		_season_shown = sn
		season_icon.texture = Mods.tex(sd.get("icon", ""))
		var cols := {"spring": Color8(170, 230, 140), "summer": Color8(255, 220, 110), "autumn": Color8(240, 160, 80), "winter": Color8(190, 220, 255)}
		season_label.add_theme_color_override("font_color", cols.get(sn, Color.WHITE))
	var left := sim.season_left() / Sim.TPS
	season_label.text = "%s %d:%02d" % [sd.get("name", sn), left / 60, left % 60]
	# a disaster going on: it takes over the season box
	var dis: bool = sim.disaster.get("active", false)
	if dis:
		var dd := sim.disaster_def()
		var dl := maxi(0, (int(sim.disaster.end) - sim.tick) / Sim.TPS)
		season_label.text = "%s! %d:%02d" % [dd.get("name", ""), dl / 60, dl % 60]
		season_icon.texture = Mods.tex(str(dd.get("icon", "")).replace(".png", "_small.png"))
		season_label.add_theme_color_override("font_color", Color8(255, 130, 80))
		_season_shown = ""          # put the season back when it's over
		season_panel.tooltip_text = "%s\n\n%s" % [str(dd.get("name", "")).to_upper(), dd.get("text", "")]
		return
	var order_s: Array = Mods.data.game.seasons.order
	var nxt: String = order_s[(order_s.find(sn) + 1) % order_s.size()]
	var cold_n: int = _cs.get("cold", 0)
	season_panel.tooltip_text = "%s\n\n%s\n\n%s in %d:%02d%s" % [str(sd.get("name", sn)).to_upper(), sd.get("text", ""),
		Mods.data.game.seasons.list[nxt].get("name", nxt), left / 60, left % 60,
		("\n\nCold villagers right now: %d" % cold_n) if sd.get("cold", false) else ""]


# ---------------------------------------------------------------- natural disasters
var disaster_box: PanelContainer
var _dis_pic: TextureRect
var _dis_title: Label
var _dis_text: Label
var _dis_season: Label
var _dis_shown := 0          # the number of the last disaster we popped up
var _dis_left := 0.0


func _build_disaster_box(root: Control) -> void:
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_CENTER_TOP)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	disaster_box = PanelContainer.new()
	disaster_box.add_theme_stylebox_override("panel", _box())
	disaster_box.visible = false
	disaster_box.custom_minimum_size = Vector2(560, 0)
	disaster_box.position = Vector2(-280, 78)
	holder.add_child(disaster_box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	disaster_box.add_child(v)
	_dis_season = Label.new()
	_dis_season.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dis_season.add_theme_color_override("font_color", Color8(255, 150, 100))
	_dis_season.add_theme_font_size_override("font_size", 14)
	v.add_child(_dis_season)
	_dis_title = UITheme.title("", 30)
	_dis_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_dis_title)
	v.add_child(UITheme.ornament())
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.slot_style())
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(frame)
	_dis_pic = TextureRect.new()
	_dis_pic.custom_minimum_size = Vector2(192, 132)
	_dis_pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_dis_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_dis_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.add_child(_dis_pic)
	_dis_text = Label.new()
	_dis_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dis_text.custom_minimum_size = Vector2(320, 0)
	_dis_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dis_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dis_text.add_theme_color_override("font_color", UITheme.TEXT)
	_dis_text.add_theme_font_size_override("font_size", 15)
	h.add_child(_dis_text)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 12)
	v.add_child(btns)
	var show_me := Button.new()
	show_me.text = "Show me"
	show_me.custom_minimum_size = Vector2(130, 0)
	show_me.focus_mode = Control.FOCUS_NONE
	show_me.pressed.connect(_disaster_show_me)
	btns.add_child(show_me)
	var okb := Button.new()
	okb.text = "OK"
	okb.custom_minimum_size = Vector2(130, 0)
	okb.focus_mode = Control.FOCUS_NONE
	okb.pressed.connect(func(): disaster_box.visible = false)
	btns.add_child(okb)


func _check_disaster(sim: Sim, delta: float) -> void:
	var d: Dictionary = sim.disaster
	var n := int(d.get("n", 0))
	if d.get("active", false) and n != _dis_shown:
		_dis_shown = n
		var dd := sim.disaster_def()
		_dis_title.text = str(dd.get("name", "")).to_upper()
		_dis_season.text = "NATURAL DISASTER  -  %s" % str(Mods.data.game.seasons.list.get(str(d.season), {}).get("name", "")).to_upper()
		_dis_text.text = str(dd.get("text", "")).replace("\n", " ")
		_dis_pic.texture = Mods.tex(str(dd.get("icon", "")))
		disaster_box.visible = true
		disaster_box.modulate.a = 0.0
		disaster_box.scale = Vector2(0.85, 0.85)
		disaster_box.pivot_offset = Vector2(280, 0)
		var tw: Tween = create_tween().set_parallel()
		tw.set_speed_scale(1.0 / maxf(Engine.time_scale, 0.01))     # same speed at any game speed
		tw.tween_property(disaster_box, "modulate:a", 1.0, 0.35)
		tw.tween_property(disaster_box, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_dis_left = 20.0
		Sfx.play("alert")
		_update_season(sim)
	if disaster_box.visible:
		_dis_left -= delta
		if _dis_left <= 0.0 and not disaster_box.get_global_rect().has_point(get_viewport().get_mouse_position()):
			disaster_box.visible = false     # goes away on its own after 20 s


## Move the camera to the disaster (the flood: the flooded ground nearest your Village Center).
func _disaster_show_me() -> void:
	var sim: Sim = game.sim
	var d: Dictionary = sim.disaster
	if d.is_empty():
		return
	var at := Vector2(float(d.get("x", 0)) / Sim.M, float(d.get("y", 0)) / Sim.M)
	if d.id == "flood" and not sim.flood_mask.is_empty():
		var home: Vector2 = game.world_to_tile(game.cam.position)
		var best := 1 << 30
		for i in range(0, sim.N * sim.N, 3):
			if sim.flood_mask[i] != 0:
				var dd: int = absi(i % sim.N - int(home.x)) + absi(i / sim.N - int(home.y))
				if dd < best:
					best = dd
					at = Vector2(i % sim.N, i / sim.N)
	elif d.id == "wildfire" and not d.burning.is_empty():
		var e = sim.ents.get(d.burning.keys()[d.burning.size() / 2])
		if e != null:
			at = Vector2(e.tx, e.ty)
	if d.id != "blizzard":
		game.cam.position = game.iso(at.x + 0.5, at.y + 0.5)
	disaster_box.visible = false


## Count the villagers with no job and light the box up when there are any.
func _update_idle(sim: Sim, counted := false) -> void:
	if not counted:
		_census(sim)
	_idle_ids = _cs.idle
	var n := _idle_ids.size()
	if idle_label.text == str(n) and idle_panel.tooltip_text != "":
		return
	idle_label.text = str(n)
	idle_label.add_theme_color_override("font_color", Color8(255, 170, 70) if n > 0 else Color8(150, 140, 125))
	idle_panel.modulate = Color(1, 1, 1, 1.0 if n > 0 else 0.6)
	var st: StyleBoxFlat = idle_panel.get_theme_stylebox("panel")
	st.border_color = Color8(255, 190, 70, 240) if n > 0 else Color8(214, 166, 70, 210)
	idle_panel.tooltip_text = "Villagers without a job: %d\nClick: select them all\nShift-click (or %s): jump to them one at a time" % [n, Settings.key_name("idle_villager")] if n > 0 \
		else "Villagers without a job: none - everyone's busy"


func _on_idle_click(ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT):
		return
	if _idle_ids.is_empty():
		return
	if ev.shift_pressed or game.shift_down:
		game.next_idle_villager()
	else:
		# every villager without a job, and the camera on the nearest bunch of them
		var ids := _idle_ids.filter(func(id): return game.sim.ents.has(id))
		if ids.is_empty():
			return
		game.selected = ids
		game.cam.position = game.unit_screen(game.sim.ents[ids[0]])
	Sfx.play("ui_select")
	idle_panel.accept_event()
