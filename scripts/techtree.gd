extends PanelContainer
## The Upgrades window: a tree of every upgrade with full details, plus the
## civilization branches and the button to found your civilization.

var game  # game.gd

const COL_W := 150
const ROW_H := 104
const NODE := 64

var canvas: Control
var details: VBoxContainer
var points_bar: ProgressBar
var points_label: Label
var research_label: Label
var nodes: Dictionary = {}      # key ("tech:x" / "civ:x") -> {button, pos}
var links: Array = []            # [from_key, to_key]
var selected_key := ""
var _accum := 0.0

const TARGETS := {"tag:infantry": "Infantry", "tag:ranged": "Ranged units", "tag:villager": "Villagers",
	"tag:archer": "Archers", "tag:melee": "Melee units", "unit:*": "All units", "building:*": "All buildings",
	"building:town_center": "Village Centers"}
const STATS := {"attack": "attack", "armor": "armour", "hp": "HP", "range": "range", "speed": "speed",
	"gather_rate": "gathering speed", "gather_food": "food gathering", "gather_wood": "wood gathering",
	"gather_clay": "clay gathering", "gather_metal": "metal gathering", "build_rate": "building speed",
	"train_time": "training time", "carry": "carry capacity", "resource_amount": "food per farm", "farm_rate": "farm output",
	"heal_per_second": "healing per second", "pop_provided": "housing", "cost_mul": "cost",
	"attack_cooldown": "time between attacks", "upkeep": "food eaten"}


func _ready() -> void:
	add_theme_stylebox_override("panel", UITheme.panel_style())
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 40
	offset_right = -40
	offset_top = 52
	offset_bottom = -12
	visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	add_child(v)

	var head := HBoxContainer.new()
	v.add_child(head)
	var title := UITheme.title("UPGRADES & CIVILIZATIONS", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.add_child(title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	research_label = Label.new()
	research_label.add_theme_color_override("font_color", Color8(170, 210, 255))
	research_label.add_theme_font_size_override("font_size", 18)
	head.add_child(research_label)
	points_label = Label.new()
	head.add_child(points_label)
	points_bar = ProgressBar.new()
	points_bar.custom_minimum_size = Vector2(180, 16)
	points_bar.show_percentage = false
	points_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(points_bar)
	var close := Button.new()
	close.text = " X "
	close.tooltip_text = "Close (T)"
	close.pressed.connect(func(): visible = false)
	head.add_child(close)
	var legend := RichTextLabel.new()
	legend.bbcode_enabled = true
	legend.fit_content = true
	legend.scroll_active = false
	legend.autowrap_mode = TextServer.AUTOWRAP_OFF
	legend.custom_minimum_size = Vector2(700, 0)
	legend.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	legend.add_theme_color_override("default_color", UITheme.TEXT)
	legend.text = "[color=#82d264]━ researched[/color]    [color=#facc5a]━ requirement met[/color]    [color=#a0886a]╍ still needed[/color]    [color=#facc5a]▢[/color] can research now    [color=#aad2ff]■ research cost[/color]"
	v.add_child(legend)
	v.add_child(UITheme.band())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	v.add_child(body)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	canvas = Control.new()
	canvas.draw.connect(_draw_links)
	scroll.add_child(canvas)

	var dpanel := PanelContainer.new()
	var dst := StyleBoxFlat.new()
	dst.bg_color = Color8(232, 214, 170)
	dst.border_color = Color8(36, 22, 14)
	dst.set_border_width_all(2)
	dst.border_width_top = 4
	dst.border_color = Color8(214, 166, 70)
	dst.set_content_margin_all(14)
	dpanel.add_theme_stylebox_override("panel", dst)
	dpanel.custom_minimum_size = Vector2(330, 0)
	body.add_child(dpanel)
	var dscroll := ScrollContainer.new()
	dscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dpanel.add_child(dscroll)
	details = VBoxContainer.new()
	details.custom_minimum_size = Vector2(300, 0)
	details.add_theme_constant_override("separation", 6)
	dscroll.add_child(details)
	_build_tree()


# ---------------------------------------------------------------- layout
func _build_tree() -> void:
	var D: Dictionary = Mods.data
	var civ_techs := {}
	for c in D.civs:
		for t in D.civs[c].get("techs", []):
			civ_techs[t] = c
	# general upgrades: each upgrade that opens others gets a row of its own, with what it opens to its
	# right (wrapping onto a second row if there are many); upgrades that open nothing sit together after.
	var general := []
	for t in D.techs:
		if not D.techs[t].has("civ") and not civ_techs.has(t):
			general.append(t)
	var kids := {}
	for t in general:
		for rq in D.techs[t].get("requires", []):
			if not kids.has(rq):
				kids[rq] = []
			kids[rq].append(t)
	# the roots of each family, in data order
	var placed := {}
	var row := 0
	var max_col := 0
	const PER_ROW := 5
	_section_label("General upgrades  -  each row: an upgrade, then what it opens up", Vector2(20, 6))
	for t in general:
		if D.techs[t].get("requires", []).size() > 0 or not kids.has(t):
			continue
		var fam := []
		var todo: Array = kids[t].duplicate()
		while not todo.is_empty():
			var k: String = todo.pop_front()
			if placed.has(k) or k in fam:
				continue
			fam.append(k)
			todo.append_array(kids.get(k, []))
		var y := 40 + row * ROW_H
		_add_node("tech:" + t, Vector2(20, y), D.techs[t].get("icon", ""), D.techs[t].get("name", t))
		placed[t] = true
		for i in fam.size():
			var k: String = fam[i]
			var c: int = 1 + i % PER_ROW
			var r: int = i / PER_ROW
			_add_node("tech:" + k, Vector2(20 + c * COL_W, y + r * ROW_H), D.techs[k].get("icon", ""), D.techs[k].get("name", k))
			placed[k] = true
			max_col = maxi(max_col, c)
		row += 1 + (fam.size() - 1) / PER_ROW
	for t in general:
		for rq in D.techs[t].get("requires", []):
			if D.techs.has(rq) and placed.has(t):
				var a: Vector2 = nodes["tech:" + rq].pos
				var b: Vector2 = nodes["tech:" + t].pos
				# next to each other in the same row: a straight line; otherwise along the top of the row
				links.append(["tech:" + rq, "tech:" + t] if a.y == b.y and b.x - a.x <= COL_W else ["tech:" + rq, "tech:" + t, "bus"])
	# the rest: no requirements, nothing after them
	var rest := general.filter(func(t): return not placed.has(t))
	if rest.size() > 0:
		var ry := 40 + row * ROW_H + 10
		_section_label("Other upgrades  -  no requirements", Vector2(20, ry))
		for i in rest.size():
			var t: String = rest[i]
			var c: int = i % (PER_ROW + 1)
			_add_node("tech:" + t, Vector2(20 + c * COL_W, ry + 34 + (i / (PER_ROW + 1)) * ROW_H), D.techs[t].get("icon", ""), D.techs[t].get("name", t))
			max_col = maxi(max_col, c)
		row += 1 + (rest.size() - 1) / (PER_ROW + 1)
	var max_rows: int = row

	# civilization branches below the general tree
	var gy := 40 + max_rows * ROW_H + (54 if rest.size() > 0 else 10)
	_section_label("Civilizations - found one at %d civilization points, then research its unique upgrades" % int(D.game.get("civ_unlock_points", 500)), Vector2(20, gy))
	row = 0
	var widest := 0
	for c in D.civs:
		if not D.civs[c].get("selectable", true):
			continue
		var y := gy + 34 + row * ROW_H
		_add_node("civ:" + c, Vector2(20, y), D.civs[c].get("icon", ""), D.civs[c].get("name", c))
		var k := 0
		for t in D.civs[c].get("techs", []):
			if not D.techs.has(t):
				continue
			_add_node("tech:" + t, Vector2(170 + k * 125, y), D.techs[t].get("icon", ""), D.techs[t].get("name", t))
			# every unique upgrade opens up as soon as you found the civilization (not one after another)
			links.append(["civ:" + c, "tech:" + t] if k == 0 else ["civ:" + c, "tech:" + t, "bus"])
			k += 1
		widest = maxi(widest, k)
		row += 1
	canvas.custom_minimum_size = Vector2(maxi(20 + (max_col + 1) * COL_W, 170 + widest * 125) + 30, gy + 34 + row * ROW_H + 20)


func _section_label(text: String, pos: Vector2) -> void:
	var l := UITheme.title(text.to_upper(), 14)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.position = pos
	canvas.add_child(l)


func _add_node(key: String, pos: Vector2, icon: String, label: String) -> void:
	var b := Button.new()
	b.theme_type_variation = "IconButton"
	b.custom_minimum_size = Vector2(NODE, NODE)
	b.size = Vector2(NODE, NODE)
	b.position = pos
	b.icon = Mods.team_tex(icon, Mods.team_color(game.my_slot))
	b.expand_icon = true
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func(): _select(key))
	canvas.add_child(b)
	var l := Label.new()
	l.text = label
	l.position = pos + Vector2(-28, NODE + 1)
	l.custom_minimum_size = Vector2(NODE + 56, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 14)
	canvas.add_child(l)
	var mark := Label.new()
	mark.position = pos + Vector2(NODE - 14, -6)
	mark.add_theme_font_size_override("font_size", 18)
	mark.add_theme_color_override("font_outline_color", Color8(30, 20, 14))
	mark.add_theme_constant_override("outline_size", 5)
	canvas.add_child(mark)
	# its research cost, on a little tablet in the corner
	if key.begins_with("tech:"):
		var rc := int(Mods.data.techs.get(key.substr(5), {}).get("cost", {}).get("research", 0))
		if rc > 0:
			var badge := PanelContainer.new()
			var bs := StyleBoxFlat.new()
			bs.bg_color = Color8(30, 46, 80)
			bs.border_color = Color8(170, 210, 255)
			bs.set_border_width_all(1)
			bs.set_corner_radius_all(3)
			bs.content_margin_left = 3
			bs.content_margin_right = 3
			bs.content_margin_top = 0
			bs.content_margin_bottom = 0
			badge.add_theme_stylebox_override("panel", bs)
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			badge.position = pos + Vector2(NODE - 18, NODE - 16)
			var bl := Label.new()
			bl.text = str(rc)
			bl.add_theme_font_size_override("font_size", 13)
			bl.add_theme_color_override("font_color", Color8(220, 236, 255))
			badge.add_child(bl)
			canvas.add_child(badge)
			badge.tooltip_text = "Research cost"
	nodes[key] = {"button": b, "label": l, "mark": mark, "pos": pos}


## The lines between upgrades. A line only lights up once the upgrade it comes FROM is researched:
##   dashed and dark  - that requirement isn't researched yet
##   gold             - requirement met: the way is open
##   green            - both ends researched (a path you've taken)
## The upgrade you've clicked on has its whole chain of requirements drawn thicker, so you can see
## exactly what's still missing. Behind each icon: a gold frame = can be researched now, green = done.
const C_DONE := Color8(130, 210, 100)
const C_OPEN := Color8(250, 204, 90)
const C_NOT := Color8(160, 136, 106)
const C_EDGE := Color8(30, 20, 14)


func _draw_links() -> void:
	var chain := _chain_of(selected_key)
	for lk in links:
		if not nodes.has(lk[0]) or not nodes.has(lk[1]):
			continue
		var a: Vector2 = nodes[lk[0]].pos + Vector2(NODE, NODE / 2.0)
		var b: Vector2 = nodes[lk[1]].pos + Vector2(0, NODE / 2.0)
		var from_done := _state(lk[0]) == "done"
		var to_done := _state(lk[1]) == "done"
		var col := C_DONE if from_done and to_done else (C_OPEN if from_done else C_NOT)
		var hot: bool = chain.has(lk[1]) and chain.has(lk[0])
		var w := 5.0 if hot else 3.0
		var mid := b.x - 24.0 if b.x - a.x > COL_W else (a.x + b.x) / 2.0
		var pts := [a, Vector2(mid, a.y), Vector2(mid, b.y), b]
		var bus: bool = lk.size() > 2 and lk[2] == "bus"
		if bus:
			# out of the source's right side into the gap beside it, up (or down) to just over the
			# target's row, along it, then down into the target: never across another icon
			var top: float = nodes[lk[1]].pos.y - 10.0
			var trunk: float = nodes[lk[0]].pos.x + NODE + 22.0
			b = nodes[lk[1]].pos + Vector2(NODE / 2.0, 0)
			pts = [a, Vector2(trunk, a.y), Vector2(trunk, top), Vector2(b.x, top), b]
		if from_done:
			canvas.draw_polyline(PackedVector2Array(pts), C_EDGE, w + 3.0)
			canvas.draw_polyline(PackedVector2Array(pts), col, w)
		else:
			# not met: a dashed, unlit line
			for i in pts.size() - 1:
				if pts[i].distance_to(pts[i + 1]) < 1.0:
					continue
				canvas.draw_dashed_line(pts[i], pts[i + 1], C_EDGE, w + 2.0, 9.0)
				canvas.draw_dashed_line(pts[i], pts[i + 1], C_NOT.lightened(0.25) if hot else C_NOT, w, 9.0)
		# an arrowhead into the upgrade it leads to
		var tip := b
		var arrow := PackedVector2Array([tip, tip + Vector2(-9, -6), tip + Vector2(-9, 6)]) if not bus \
			else PackedVector2Array([tip, tip + Vector2(-6, -9), tip + Vector2(6, -9)])
		canvas.draw_colored_polygon(arrow, col if from_done else C_NOT)
	# a civilization's upgrade that also needs a general one (Iron Smelting needs the Bronze Age):
	# that upgrade's icon in a little badge beside it, until you have it
	var p: Dictionary = game.sim.players[game.my_slot]
	for key in nodes:
		if not key.begins_with("tech:"):
			continue
		var td: Dictionary = Mods.data.techs.get(key.substr(5), {})
		if not td.has("civ") and not _is_civ_tech(key.substr(5)):
			continue
		var k := 0
		for rq in td.get("requires", []):
			if p.techs.has(rq) or not Mods.data.techs.has(rq):
				continue
			var ic := Mods.tex(Mods.data.techs[rq].get("icon", ""))
			var r := Rect2(nodes[key].pos + Vector2(-30, NODE - 26 - k * 28), Vector2(24, 24))
			canvas.draw_rect(r.grow(2), Color8(200, 80, 60))
			if ic:
				canvas.draw_texture_rect(ic, r, false, Color(0.75, 0.7, 0.68))
			k += 1
	# frames behind the icons
	for key in nodes:
		var st := _state(key)
		var r := Rect2(nodes[key].pos, Vector2(NODE, NODE)).grow(4)
		if st == "done":
			canvas.draw_rect(r, C_DONE)
		elif st == "available" or st == "queued":
			var pulse := 0.65 + 0.35 * sin(Time.get_ticks_msec() / 300.0)
			canvas.draw_rect(r, Color(C_OPEN, pulse))
		if key == selected_key:
			canvas.draw_rect(r.grow(3), Color8(255, 246, 210), false, 2.0)


var _civ_tech_set := {}


func _is_civ_tech(t: String) -> bool:
	if _civ_tech_set.is_empty():
		for c in Mods.data.civs:
			for x in Mods.data.civs[c].get("techs", []):
				_civ_tech_set[x] = true
	return _civ_tech_set.has(t)


## The selected upgrade and everything it needs, all the way back.
func _chain_of(key: String) -> Dictionary:
	var out := {}
	if key == "":
		return out
	var todo := [key]
	while not todo.is_empty():
		var k: String = todo.pop_back()
		if out.has(k):
			continue
		out[k] = true
		for lk in links:
			if lk[1] == k:
				todo.append(lk[0])
	return out


# ---------------------------------------------------------------- state
func _state(key: String) -> String:
	var sim: Sim = game.sim
	var slot: int = game.my_slot
	var p: Dictionary = sim.players[slot]
	if key.begins_with("civ:"):
		var c := key.substr(4)
		if p.civ == c:
			return "done"
		if not sim.is_wanderer(slot):
			return "locked"
		return "available" if sim.can_choose_civ(slot) else "locked"
	var t := key.substr(5)
	if p.techs.has(t):
		return "done"
	if sim._tech_queued(slot, t):
		return "queued"
	if not sim.tech_allowed(slot, t) or not sim.has_reqs(slot, Mods.data.techs[t].get("requires", [])):
		return "locked"
	return "available"


func _process(delta: float) -> void:
	if not visible or game == null or game.sim == null:
		return
	_accum += delta
	if _accum < 0.25:
		return
	_accum = 0.0
	refresh()


func refresh() -> void:
	var sim: Sim = game.sim
	var p: Dictionary = sim.players[game.my_slot]
	var need := sim.civ_points_needed()
	points_bar.visible = false     # (no progress bar: just the number)
	if sim.can_choose_civ(game.my_slot):
		points_label.text = "Civilization points %d  -  ready to found a civilization!  " % p.tech_points
	elif sim.is_wanderer(game.my_slot):
		points_label.text = "Civilization points %d  (%d to found a civilization)  " % [p.tech_points, need]
	else:
		points_label.text = "%s  ·  civilization points %d  " % [Mods.data.civs.get(p.civ, {}).get("name", p.civ), p.tech_points]
	research_label.text = "Research %d  (+%s a minute)   " % [int(p.res.get("research", 0)), _fmt(sim.research_per_min(game.my_slot))]
	for key in nodes:
		var n: Dictionary = nodes[key]
		var st := _state(key)
		var b: Button = n.button
		match st:
			"done":
				b.modulate = Color(1, 1, 1)
				n.mark.text = "✓"
				n.mark.add_theme_color_override("font_color", Color8(150, 230, 110))
			"queued":
				b.modulate = Color(0.85, 0.95, 1.1)
				n.mark.text = "…"
				n.mark.add_theme_color_override("font_color", Color8(120, 200, 230))
			"available":
				b.modulate = Color(1, 1, 1)
				n.mark.text = ""
			_:
				b.modulate = Color(0.32, 0.3, 0.29)
				n.mark.text = ""
		n.button.tooltip_text = _hover_text(key, st)
		n.label.add_theme_color_override("font_color", UITheme.GOLD_TEXT if key == selected_key else (UITheme.TEXT if st != "locked" else UITheme.MUTED))
	canvas.queue_redraw()
	if selected_key != "":
		_show_details(selected_key)


func open() -> void:
	visible = true
	if selected_key == "":
		selected_key = "tech:" + Mods.data.techs.keys()[0]
	refresh()


# ---------------------------------------------------------------- details
## What hovering over an upgrade or civilization shows (after the usual tooltip delay): everything
## you need to decide, without clicking.
func _hover_text(key: String, st: String) -> String:
	var D: Dictionary = Mods.data
	var sim: Sim = game.sim
	var slot: int = game.my_slot
	var p: Dictionary = sim.players[slot]
	var out := []
	if key.begins_with("civ:"):
		var c := key.substr(4)
		var cd: Dictionary = D.civs[c]
		out.append(str(cd.get("name", c)).to_upper())
		out.append(str(cd.get("description", "")))
		out.append("")
		out.append("BONUSES (as soon as you found it)")
		for line in _effect_lines(cd.get("effects", [])):
			out.append("  •  " + line)
		out.append("")
		out.append("UNIQUE UPGRADES (only this civilization)")
		for t in cd.get("techs", []):
			var td: Dictionary = D.techs.get(t, {})
			out.append("  •  %s: %s" % [td.get("name", t), ", ".join(_effect_lines(td.get("effects", [])))])
		out.append("")
		match st:
			"done":
				out.append("This is your civilization.")
			"available":
				out.append("Ready to found! Click it, then \"Found the %s\". You can only choose once." % cd.get("name", c))
			_:
				if sim.is_wanderer(slot):
					out.append("Needs %d more civilization points to found." % maxi(0, sim.civ_points_needed() - int(p.tech_points)))
				else:
					out.append("You already founded the %s." % D.civs.get(p.civ, {}).get("name", p.civ))
		return "\n".join(out)
	var t := key.substr(5)
	var td: Dictionary = D.techs.get(t, {})
	out.append(str(td.get("name", t)).to_upper())
	out.append(str(td.get("description", "")))
	var rc := int(td.get("cost", {}).get("research", 0))
	if rc > 0:
		out.append("Cost: %d research" % rc)
	match st:
		"done":
			out.append("Researched.")
		"available":
			out.append("Ready to research: click it.")
		_:
			out.append("Not yet: click it to see what it needs.")
	return "\n".join(out)


func _select(key: String) -> void:
	selected_key = key
	refresh()


func _effect_lines(effs: Array) -> Array:
	var out := []
	for e in effs:
		var tgt: String = str(e.get("target", ""))
		var who: String = TARGETS.get(tgt, "")
		if who == "":
			var id := tgt.split(":")[-1]
			who = Mods.data.units.get(id, Mods.data.buildings.get(id, {})).get("name", id.capitalize())
			if tgt.begins_with("building:"):
				who += "s"
		var stat: String = STATS.get(str(e.get("stat", "")), str(e.get("stat", "")))
		var val := ""
		if e.has("add"):
			val = "%s %s" % [_signed(float(e.add)), stat]
		elif e.has("mul"):
			var pct := int(round((float(e.mul) - 1.0) * 100))
			val = "%s%% %s" % [_signed(pct), stat]
		out.append("%s: %s" % [who, val])
	return out


func _signed(v: float) -> String:
	var txt := str(int(v)) if is_equal_approx(v, round(v)) else str(snapped(v, 0.01))
	return ("+" if v >= 0 else "") + txt


func _dl(text: String, size := 16, color := UITheme.TEXT_DARK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(290, 0)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	details.add_child(l)
	return l


func _show_details(key: String) -> void:
	for c in details.get_children():
		c.queue_free()
	var sim: Sim = game.sim
	var slot: int = game.my_slot
	var p: Dictionary = sim.players[slot]
	var D: Dictionary = Mods.data
	var st := _state(key)
	var head := HBoxContainer.new()
	details.add_child(head)
	var ic := TextureRect.new()
	ic.custom_minimum_size = Vector2(56, 56)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	head.add_child(ic)
	# plain dark lettering: shadows and outlines smear on the light papyrus
	var name_l := Label.new()
	name_l.add_theme_font_override("font", UITheme.title_font())
	name_l.add_theme_font_size_override("font_size", 18)
	name_l.add_theme_color_override("font_color", Color8(70, 36, 14))
	name_l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	name_l.add_theme_constant_override("outline_size", 0)
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.custom_minimum_size = Vector2(220, 0)
	head.add_child(name_l)

	if key.begins_with("civ:"):
		var c := key.substr(4)
		var cd: Dictionary = D.civs[c]
		ic.texture = Mods.team_tex(cd.get("icon", ""), Mods.team_color(slot))
		name_l.text = cd.get("name", c).to_upper()
		_dl(cd.get("description", ""))
		_dl("Civilization bonuses", 16, Color8(110, 60, 20))
		for line in _effect_lines(cd.get("effects", [])):
			_dl("  •  " + line)
		_dl("Unique upgrades", 16, Color8(110, 60, 20))
		for t in cd.get("techs", []):
			var td: Dictionary = D.techs.get(t, {})
			_dl("  •  %s - %s" % [td.get("name", t), ", ".join(_effect_lines(td.get("effects", [])))])
		var status := ""
		var btn := Button.new()
		btn.text = "Found the %s" % cd.get("name", c)
		btn.disabled = st != "available"
		btn.pressed.connect(func():
			game.send({"t": "choose_civ", "civ": c})
			_accum = 1.0)
		match st:
			"done":
				status = "This is your civilization."
			"locked":
				if sim.is_wanderer(slot):
					status = "Needs %d more civilization points. Spend research points on upgrades to earn them." % (sim.civ_points_needed() - p.tech_points)
				else:
					status = "You already founded the %s." % D.civs.get(p.civ, {}).get("name", p.civ)
			_:
				status = "Ready! You can only choose once."
		_dl(status, 15, Color8(120, 40, 30) if st == "locked" else Color8(40, 100, 40))
		if st != "done":
			details.add_child(btn)
		return

	var t := key.substr(5)
	var td: Dictionary = D.techs[t]
	ic.texture = Mods.team_tex(td.get("icon", ""), Mods.team_color(slot))
	name_l.text = td.get("name", t).to_upper()
	_dl(td.get("description", ""))
	var lines := _effect_lines(td.get("effects", []))
	if lines.size() > 0:
		_dl("Effects", 16, Color8(110, 60, 20))
		for line in lines:
			_dl("  •  " + line)
	var up: Dictionary = td.get("upgrades_unit", {})
	if D.units.has(str(up.get("from", ""))) and D.units.has(str(up.get("to", ""))):
		_dl("Tier 2: %s  →  %s" % [D.units[up.from].get("name", up.from), D.units[up.to].get("name", up.to)], 16, Color8(110, 60, 20))
	var unlocks := []
	for u in D.units:
		if t in D.units[u].get("requires", []):
			unlocks.append(D.units[u].get("name", u))
	for b in D.buildings:
		if t in D.buildings[b].get("requires", []):
			unlocks.append(D.buildings[b].get("name", b))
	for o in D.techs:
		if t in D.techs[o].get("requires", []):
			unlocks.append(D.techs[o].get("name", o))
	if unlocks.size() > 0:
		_dl("Unlocks: " + ", ".join(unlocks), 15, Color8(40, 80, 110))
	var cost: Dictionary = td.get("cost", {})
	var rn := int(cost.get("research", 0))
	if rn > 0:
		var have := int(sim.players[slot].res.get("research", 0))
		if st == "done":
			_dl("Research: %d  (paid)" % rn, 17, Color8(90, 90, 90))      # already yours: no red "you have 0"
		else:
			_dl("Research: %d  (you have %d)" % [rn, have], 17, Color8(30, 70, 140) if have >= rn else Color8(150, 40, 30))
	var parts := []
	for r in cost:
		if r != "research":
			parts.append("%d %s" % [int(cost[r]), r])
	var afford: bool = sim.can_afford(slot, cost)
	if parts.size() > 0:     # (a mod can still give an upgrade other costs)
		_dl("Also costs: %s" % ", ".join(parts), 15, UITheme.TEXT_DARK if afford else Color8(150, 40, 30))
	_dl("Takes effect at once.", 14, Color8(70, 70, 70))
	var where := []
	for b in D.buildings:
		if t in D.buildings[b].get("researches", []):
			where.append(D.buildings[b].get("name", b))
	if where.is_empty():
		_dl("No building needed: buy it right here.", 15, Color8(40, 80, 40))
	else:
		_dl("Researched at: " + ", ".join(where), 15)
	if td.has("civ"):
		_dl("Only for the %s." % D.civs.get(td.civ, {}).get("name", td.civ), 15, Color8(110, 60, 20))
	var reqs: Array = td.get("requires", [])
	if reqs.size() > 0:
		_dl("Requires: " + ", ".join(reqs.map(func(r): return D.techs.get(r, {}).get("name", r))), 15)
	_dl("Earns %d civilization points." % int(cost.get("research", 0)), 14, Color8(110, 90, 60))

	match st:
		"done":
			_dl("Researched.", 16, Color8(40, 100, 40))
		"queued":
			_dl("Being researched...", 16, Color8(40, 90, 120))
		"locked":
			_dl("Locked.", 16, Color8(120, 40, 30))
		_:
			var bld := _research_building(t)
			var anywhere := where.is_empty()       # bought from this window, no building needed
			var btn := Button.new()
			btn.text = "Research"
			btn.disabled = (bld.is_empty() and not anywhere) or not afford
			if bld.is_empty() and not anywhere:
				_dl("You need a %s to research this." % (where[0] if where.size() > 0 else "building"), 15, Color8(120, 40, 30))
			elif not afford:
				var short := int(cost.get("research", 0)) - int(sim.players[slot].res.get("research", 0))
				var rate := sim.research_per_min(slot)
				_dl("Not enough research points yet%s." % ((": about %d min more at +%s a minute" % [ceili(short / rate), _fmt(rate)]) if short > 0 and rate > 0 else ""), 15, Color8(120, 40, 30))
			btn.pressed.connect(func():
				var b2 := _research_building(t)
				if not b2.is_empty():
					game.send({"t": "research", "b": b2.id, "tech": t})
				elif anywhere:
					game.send({"t": "research", "b": 0, "tech": t})
				_accum = 1.0)
			details.add_child(btn)


func _fmt(v: float) -> String:
	return str(int(v)) if absf(v - round(v)) < 0.05 else "%.1f" % v


func _points(cost: Dictionary) -> int:
	var n := 0
	for r in cost:
		n += int(cost[r])
	return n


## Your finished building that can research this tech and has the shortest queue.
func _research_building(t: String) -> Dictionary:
	var sim: Sim = game.sim
	var best := {}
	for id in sim.order:
		var e: Dictionary = sim.ents[id]
		if e.k == "b" and e.owner == game.my_slot and e.done and t in sim.bdef(e).get("researches", []) and e.queue.size() < 5:
			if best.is_empty() or e.queue.size() < best.queue.size():
				best = e
	return best
