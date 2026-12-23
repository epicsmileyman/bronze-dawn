extends PanelContainer
## The Upgrades window: every upgrade as a card (upgrade_card.gd), the common ones under "Village", the civilizations
## and, once you have founded one, its own upgrades under "Civilization"; economy to the left, military to the right.
## Pointing at a card opens its description beside it and marks the cards it needs. A click keeps the description
## open, with the button that researches the upgrade or founds the civilization (a second click on an upgrade's
## card does the same as its button).

const Card := preload("res://scripts/ui/upgrade_card.gd")

var game  # game.gd

const GAP := 8.0                # between the parts of the window
const HEAD_H := 34.0            # a heading
const LINE_H := 20.0            # a line of small text
const TOP := 60.0               # the resource bar stays in sight above the window if there is room
const BOX_W := 312.0            # the text of the description box
const ROW_GAP := 6.0
const MAX_W := 1900.0
const VEIL := Color(0.05, 0.03, 0.02, 0.62)

var canvas: Control
var scroll: ScrollContainer
var details: VBoxContainer      # what the description box says
var box: PanelContainer
var points_label: Label
var research_label: Label
var nodes: Dictionary = {}      # key ("tech:x" / "civ:x") -> {button, pos}
var selected_key := ""          # clicked on: its description stays
var shown_civ := ""             # the civilization you founded: its own upgrades are shown
var _hover := ""
var _accum := 0.0
var _box_sig := ""
var _over: Control              # over the window: the close button and the description box
var _chrome: VBoxContainer
var _foot: Control              # the band along the bottom, where there is room for it
var _heads: Array = []          # the two headings
var _sides: Array = []          # "Economy", "Military"
var _village := [[], []]        # keys of the common upgrades: economy, military
var _own: Dictionary = {}       # civilization -> the same for its own
var _civs: Array = []
var _taught: Dictionary = {}    # the upgrades that are researched at a building
var _own_rect := Rect2()        # the field the shown civilization's upgrades lie on
var _width := 0.0               # of the cards' part
var _split := Rect2()           # the line between economy and military

const TARGETS := {"tag:infantry": "Infantry", "tag:ranged": "Ranged units", "tag:villager": "Villagers",
	"tag:archer": "Archers", "tag:melee": "Melee units", "unit:*": "All units", "building:*": "All buildings",
	"building:town_center": "Village Centers"}
const STATS := {"attack": "attack", "armor": "armour", "hp": "HP", "range": "range", "speed": "speed",
	"gather_rate": "gathering speed", "gather_food": "food gathering", "gather_wood": "wood gathering",
	"gather_clay": "clay gathering", "gather_metal": "metal gathering", "build_rate": "building speed",
	"train_time": "training time", "carry": "carry capacity", "resource_amount": "food per farm", "farm_rate": "farm output",
	"heal_per_second": "healing per second", "pop_provided": "housing", "cost_mul": "cost",
	"attack_cooldown": "time between attacks", "upkeep": "food eaten"}

# what makes an upgrade a military one (counted against the rest, see _is_military)
const ARMS := ["tag:infantry", "tag:ranged", "tag:archer", "tag:melee", "tag:tower"]
const ARMS_STATS := ["attack", "armor", "hp", "range", "attack_cooldown", "heal_per_second", "train_time"]

const C_GOOD := Color8(150, 222, 116)
const C_BAD := Color8(255, 146, 112)
const C_HEAD := Color8(240, 196, 100)
const C_INFO := Color8(170, 210, 255)


func _ready() -> void:
	add_theme_stylebox_override("panel", UITheme.stone_panel())
	visible = false
	# everything behind the window is darkened
	var veil := Control.new()
	veil.show_behind_parent = true
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.draw.connect(func(): veil.draw_rect(Rect2(-8000, -8000, 16000, 16000), VEIL))
	add_child(veil)
	_chrome = VBoxContainer.new()
	_chrome.add_theme_constant_override("separation", 4)
	add_child(_chrome)
	_chrome.add_child(_make_top())
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chrome.add_child(scroll)
	canvas = Control.new()
	canvas.draw.connect(_draw_canvas)
	canvas.gui_input.connect(_on_empty_click)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(canvas)
	_chrome.add_child(_make_legend())
	_foot = UITheme.trim(Mods.team_color(game.my_slot))
	_chrome.add_child(_foot)

	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_over)
	_over.add_child(_make_close())
	box = PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = UITheme.STONE_DARKER
	st.border_color = UITheme.STONE_LINE
	st.set_border_width_all(2)
	st.set_content_margin_all(12)
	st.shadow_color = Color(0, 0, 0, 0.45)
	st.shadow_size = 6
	box.add_theme_stylebox_override("panel", st)
	box.visible = false
	box.z_index = 10
	_over.add_child(box)
	details = VBoxContainer.new()
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_theme_constant_override("separation", 4)
	box.add_child(details)
	_make_cards()
	get_viewport().size_changed.connect(func(): if visible: _layout())


## The team's band with the window's name and, in the middle, the research points on their plaque.
func _make_top() -> Control:
	var top := Control.new()
	top.custom_minimum_size = Vector2(0, 42)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band := UITheme.trim(Mods.team_color(game.my_slot))
	band.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.add_child(band)
	var name_p := PanelContainer.new()
	name_p.add_theme_stylebox_override("panel", UITheme.plaque())
	name_p.position = Vector2(8, 0)
	name_p.add_child(UITheme.title("UPGRADES & CIVILIZATIONS", 15))
	top.add_child(name_p)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(mid)
	var plaque := PanelContainer.new()
	plaque.add_theme_stylebox_override("panel", UITheme.plaque())
	mid.add_child(plaque)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	plaque.add_child(row)
	var ic := TextureRect.new()
	ic.texture = Card.res_icon("research", 24)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	row.add_child(ic)
	research_label = Label.new()
	research_label.add_theme_font_override("font", UITheme.bold_font())
	research_label.add_theme_font_size_override("font_size", 20)
	research_label.add_theme_color_override("font_color", C_INFO)
	row.add_child(research_label)
	return top


## The red button on the window's corner.
func _make_close() -> Button:
	var close := Button.new()
	close.text = "X"
	close.focus_mode = Control.FOCUS_NONE
	close.add_theme_font_override("font", UITheme.title_font())
	close.add_theme_font_size_override("font_size", 18)
	for st in ["normal", "hover", "pressed"]:
		var b := StyleBoxFlat.new()
		b.bg_color = {"normal": Color8(170, 44, 34), "hover": Color8(206, 66, 48), "pressed": Color8(128, 30, 26)}[st]
		b.border_color = Color8(250, 206, 150) if st == "hover" else UITheme.STONE_LINE
		b.set_border_width_all(2)
		close.add_theme_stylebox_override(st, b)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		close.add_theme_color_override(c, Color8(255, 236, 206))
	close.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	close.offset_left = -26
	close.offset_right = 6
	close.offset_top = -6
	close.offset_bottom = 26
	visibility_changed.connect(func(): close.tooltip_text = "Close (%s)" % Settings.key_name("open_upgrades"))
	close.pressed.connect(func(): visible = false)
	return close


## What the colours mean, along the bottom.
func _make_legend() -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	for it in [["available", "can research now"], ["poor", "too few points"], ["done", "researched"], ["locked", "locked"],
			["need", "still needed for the card you point at"]]:
		var sw := Panel.new()
		var st := StyleBoxFlat.new()
		st.bg_color = Card.STRIP_COL.get(it[0], UITheme.STONE_DARKER)
		st.border_color = {"available": Color8(250, 204, 90), "need": Color8(255, 140, 50)}.get(it[0], Card.INK)
		st.set_border_width_all(2)
		sw.add_theme_stylebox_override("panel", st)
		sw.custom_minimum_size = Vector2(16, 14)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sw)
		var l := Label.new()
		l.text = it[1] + "    "
		l.add_theme_font_size_override("font_size", 13)
		row.add_child(l)
	return row


# ---------------------------------------------------------------- the cards
## Every upgrade and civilization there is, the mods' too, sorted into the window's parts.
func _make_cards() -> void:
	var D: Dictionary = Mods.data
	for text in ["VILLAGE", "CIVILIZATION"]:
		var h := UITheme.heading(text, 17)
		canvas.add_child(h)
		_heads.append(h)
	for text in ["Economy", "Military"]:
		_sides.append(_small_label(text))
	# how far you are from founding, on a small plaque
	points_label = _small_label("")
	points_label.add_theme_stylebox_override("normal", UITheme.plaque())
	for b in D.buildings:
		for t in D.buildings[b].get("researches", []):
			_taught[t] = true
	var owner_of := {}
	for c in D.civs:
		if not D.civs[c].get("selectable", true):
			continue
		_civs.append(c)
		_own[c] = [[], []]
		for t in D.civs[c].get("techs", []):
			if D.techs.has(t):
				owner_of[t] = c
	for t in D.techs:
		var c: String = owner_of.get(t, str(D.techs[t].get("civ", "")))
		var part: Array = _own.get(c, _village)
		part[1 if _is_military(t) else 0].append("tech:" + t)
		_add_card("tech:" + t, D.techs[t])
	for c in _civs:
		_add_card("civ:" + c, D.civs[c])
	# in each part: first what needs nothing, then what needs those...; the cheaper before the dearer
	var at := {}
	for t in D.techs:
		at["tech:" + t] = [_depth(t), int(D.techs[t].get("cost", {}).get("research", 0)), at.size()]
	for part in [_village] + _own.values():
		for side in part:
			side.sort_custom(func(a, b): return at[a] < at[b])


func _small_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", UITheme.GOLD_TEXT)
	canvas.add_child(l)
	return l


func _add_card(key: String, d: Dictionary) -> void:
	var id := key.get_slice(":", 1)
	var card := Card.new()
	card.title = d.get("name", id)
	card.team = Mods.team_color(game.my_slot)
	card.icon_path = d.get("icon", "")
	# its pictures lie in sprites/cards of the mod it comes from
	var at := card.icon_path.rfind("/sprites/")
	card.picture = (card.icon_path.left(at) if at >= 0 else "res://mods/core") + "/sprites/cards/" + key.replace("tech:", "").replace(":", "_")
	if key.begins_with("civ:"):
		card.strip = 0.0
		# (the picture files hold every art pixel as 2x2)
		if Card.has_file(card.picture + ".png"):
			card.pic = Mods.tex(card.picture + ".png").get_size() / 2
	else:
		card.cost = d.get("cost", {})
	card.pressed.connect(_on_card.bind(key))
	card.mouse_entered.connect(_on_hover.bind(key))
	card.mouse_exited.connect(func(): if _hover == key: _on_hover(""))
	canvas.add_child(card)
	nodes[key] = {"button": card, "pos": Vector2.ZERO}


## How many upgrades have to come before this one, one after the other.
func _depth(t: String, seen := {}) -> int:
	var most := 0
	if seen.has(t):
		return 0       # (a mod's upgrades that need each other)
	seen[t] = true
	for rq in Mods.data.techs.get(t, {}).get("requires", []):
		most = maxi(most, 1 + _depth(rq, seen))
	seen.erase(t)
	return most


## Does an upgrade belong to the soldiers? By what it changes, so that the mods' upgrades find their side themselves.
func _is_military(t: String) -> bool:
	var td: Dictionary = Mods.data.techs[t]
	if td.has("upgrades_unit"):
		return true
	var arms := 0
	for e in td.get("effects", []):
		var tgt := str(e.get("target", ""))
		var war: bool = tgt in ARMS or (tgt.begins_with("unit:") and not tgt in ["unit:*", "unit:villager"]) \
			or (tgt != "building:farm" and str(e.get("stat", "")) in ARMS_STATS)
		arms += 1 if war else -1
	return arms > 0


# ---------------------------------------------------------------- layout
## Sets the window's size and every card's place. Pictures are doubled where there is room for it.
func _layout() -> void:
	var vp := get_viewport_rect().size
	var frame := get_theme_stylebox("panel").get_minimum_size()
	var w := minf(vp.x - 16, MAX_W)
	var inner := w - frame.x
	var spare: float = _chrome.get_child(0).get_combined_minimum_size().y + _chrome.get_child(2).get_combined_minimum_size().y + 8 + frame.y
	# the sizes at which an art pixel is a whole number of screen pixels, from double down to single
	var px: float = get_tree().root.content_scale_factor
	var zooms := []
	for k in range(int(2 * px + 0.01), 0, -1):
		if k / px > 0.99:
			zooms.append(k / px)
	if zooms.is_empty() or zooms[-1] > 1.01:
		zooms.append(1.0)       # (not whole, but better than having to scroll)
	# the largest pictures that fit, the common upgrades' first
	var h := 0.0
	var fits := false
	for a in zooms:
		for b in zooms:
			h = _place_all(inner, a, b)
			fits = h + spare <= vp.y - 16
			if fits:
				break
		if fits:
			break
	if not fits:
		h = _place_all(inner - 12, zooms[-1], zooms[-1])         # (it scrolls: room for the bar)
	var foot_h := _foot.get_combined_minimum_size().y + 4
	_foot.visible = h + spare + foot_h <= vp.y - TOP - 8
	if _foot.visible:
		spare += foot_h
	canvas.custom_minimum_size = Vector2(0, h)
	size = Vector2(w, minf(h + spare, vp.y - 16))
	position = Vector2((vp.x - w) / 2, maxf(minf(TOP, vp.y - 8 - size.y), (vp.y - size.y) / 2)).floor()
	canvas.queue_redraw()
	_box_sig = ""


## Places everything for this width and these zooms (common upgrades; the civilizations and their own); gives the
## height back.
func _place_all(w: float, z_village: float, z_own: float) -> float:
	_width = w
	var y := 0.0
	_put(_heads[0], 0, y, w, HEAD_H)
	y += HEAD_H
	for i in 2:
		_put(_sides[i], i * w / 2, y - LINE_H + 5, w / 2, LINE_H)       # (just under the heading's rule)
	y += 8
	var top := y
	y = _place_sides(_village, 0, y, w, z_village)
	_split = Rect2(floorf(w / 2), top, 1, y - top - ROW_GAP)
	_put(_heads[1], 0, y, w, HEAD_H)
	y += HEAD_H
	var pw := points_label.get_combined_minimum_size()
	_put(points_label, (w - pw.x) / 2, y, pw.x, pw.y)
	y += pw.y + 6
	# the civilizations: one row, or more if a mod brings many
	if not _civs.is_empty():
		var widest := 0.0
		for c in _civs:
			widest = maxf(widest, nodes["civ:" + c].button.tablet_size(z_own).x)
		var per := clampi(int(w / (widest + 12)), 1, _civs.size())
		y = _place_rows(_civs.map(func(c): return "civ:" + c), 0, y, w, z_own, per)
	# your own civilization's upgrades on a field below
	for c in _civs:
		for key in _own[c][0] + _own[c][1]:
			nodes[key].button.visible = c == shown_civ
	_own_rect = Rect2()
	if _own.has(shown_civ) and not (_own[shown_civ][0] + _own[shown_civ][1]).is_empty():
		var from := y + 4
		y = _place_sides(_own[shown_civ], 8, from + 8, w - 16, z_own)
		_own_rect = Rect2(0, from, w, y - from)
	return y


func _put(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.position = Vector2(x, y).floor()
	c.size = Vector2(w, h).floor()


## Economy cards in the left half, military ones in the right.
func _place_sides(part: Array, x: float, y: float, w: float, z: float) -> float:
	var half := w / 2 - 4
	var card_w: float = Card.PIC.x * z + Card.STRIP + Card.EDGE * 3 + 3
	var per := maxi(1, int(half / card_w))
	return maxf(_place_rows(part[0], x, y, half, z, per), _place_rows(part[1], x + w - half, y, half, z, per))


func _place_rows(keys: Array, x: float, y: float, w: float, z: float, per: int) -> float:
	var cell := floorf(w / per)
	for i in range(0, keys.size(), per):
		var row := keys.slice(i, i + per)
		var lines := 1
		for key in row:
			lines = maxi(lines, nodes[key].button.name_in(cell - 3).size())
		var tall := 0.0
		for k in row.size():
			var card: Card = nodes[row[k]].button
			card.place(Vector2(floorf(x + k * cell) + 2, y), cell - 3, z, lines)
			nodes[row[k]].pos = card.position
			tall = maxf(tall, card.size.y)
		y += tall + ROW_GAP
	return y


func _draw_canvas() -> void:
	canvas.draw_rect(_split, Color(UITheme.STONE_LINE, 0.35))
	if _own_rect.size.y > 0:
		canvas.draw_style_box(UITheme.inset(), _own_rect)
		# a notch under the civilization they belong to
		var card: Card = nodes["civ:" + shown_civ].button
		var x := card.position.x + card.size.x / 2
		var top := _own_rect.position.y
		canvas.draw_colored_polygon(PackedVector2Array([Vector2(x - 10, top + 1), Vector2(x, top - 8), Vector2(x + 10, top + 1)]), UITheme.STONE_DARKER)
		canvas.draw_rect(Rect2(floorf(_width / 2), top + 8, 1, _own_rect.size.y - 16), Color(UITheme.STONE_LINE, 0.35))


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


## The upgrades you can research now as far as buildings go: those of your finished buildings with room in their queue.
func _served() -> Dictionary:
	var out := {}
	for id in game.sim.buildings_of(game.my_slot):
		var e: Dictionary = game.sim.ents[id]
		if e.done and e.queue.size() < 5:
			for t in game.sim.bdef(e).get("researches", []):
				out[t] = true
	return out


## How a card looks: _state(), but grey too while its building is missing, and "poor" for one that only lacks the price.
func _look(key: String, st: String, served: Dictionary) -> String:
	if key.begins_with("civ:"):
		return "poor" if st == "locked" and game.sim.is_wanderer(game.my_slot) else st
	if st != "available":
		return st
	var t := key.substr(5)
	if _taught.has(t) and not served.has(t):
		return "locked"
	return "available" if game.sim.can_afford(game.my_slot, Mods.data.techs[t].get("cost", {})) else "poor"


## Everything an upgrade needs, all the way back. {key: true}
func _needs(key: String) -> Dictionary:
	var out := {}
	var todo := []
	if key.begins_with("tech:"):
		todo.append(key.substr(5))
		for c in _own:
			if key in _own[c][0] or key in _own[c][1]:
				out["civ:" + c] = true
	while not todo.is_empty():
		for rq in Mods.data.techs.get(todo.pop_back(), {}).get("requires", []):
			if nodes.has("tech:" + rq) and not out.has("tech:" + rq):
				out["tech:" + rq] = true
				todo.append(rq)
	return out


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
	var mine: String = p.civ if p.civ in _civs else ""
	if mine != shown_civ:
		shown_civ = mine       # founded just now
		_layout()
	var need := sim.civ_points_needed()
	var said := points_label.text
	if sim.can_choose_civ(game.my_slot):
		points_label.text = "Civilization points %d  -  ready to found a civilization!" % p.tech_points
	elif sim.is_wanderer(game.my_slot):
		points_label.text = "Civilization points %d  (%d to found a civilization)" % [p.tech_points, need]
	else:
		points_label.text = "%s  ·  civilization points %d" % [Mods.data.civs.get(p.civ, {}).get("name", p.civ), p.tech_points]
	if points_label.text != said:
		var pw := points_label.get_combined_minimum_size()
		_put(points_label, (_width - pw.x) / 2, points_label.position.y, pw.x, pw.y)
	research_label.text = "Research %d  (+%s a minute)" % [int(p.res.get("research", 0)), _fmt(sim.research_per_min(game.my_slot))]
	var about := _hover if _hover != "" else selected_key
	var needs := _needs(about)
	var served := _served()
	for key in nodes:
		var card: Card = nodes[key].button
		if not card.is_visible_in_tree():
			continue
		var st := _state(key)
		var short := {}
		for r in card.cost:
			if int(p.res.get(r, 0)) < int(card.cost[r]):
				short[r] = true
		card.set_state(_look(key, st, served), short, ("have" if st == "done" else "need") if needs.has(key) else "",
			key == selected_key)
	_show_box(about)


func open() -> void:
	visible = true
	selected_key = ""
	_hover = ""
	_layout()
	refresh()


# ---------------------------------------------------------------- pointing and clicking
func _on_hover(key: String) -> void:
	_hover = key
	refresh()


func _on_card(key: String) -> void:
	if key == selected_key and key.begins_with("tech:") and _look(key, _state(key), _served()) == "available":
		_research(key.substr(5))
	else:
		_select(key)


## Beside the cards: the description goes away.
func _on_empty_click(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_select("")


func _select(key: String) -> void:
	selected_key = key
	refresh()


func _research(t: String) -> void:
	var b := _research_building(t)
	if not b.is_empty() or _where(t).is_empty():       # (0: bought from this window, no building needed)
		game.send({"t": "research", "b": b.get("id", 0), "tech": t})
	_accum = 1.0


## The names of the buildings that research this (none: it is bought right here).
func _where(t: String) -> Array:
	var out := []
	for b in Mods.data.buildings:
		if t in Mods.data.buildings[b].get("researches", []):
			out.append(Mods.data.buildings[b].get("name", b))
	return out


# ---------------------------------------------------------------- the description box
## Fills and places the box for this card. Made again only when something it says has changed: its button would
## otherwise be gone under the mouse four times a second.
func _show_box(key: String) -> void:
	if key == "" or not nodes.has(key):
		box.visible = false
		_box_sig = ""
		return
	var sim: Sim = game.sim
	var p: Dictionary = sim.players[game.my_slot]
	var st := _state(key)
	var fixed := key == selected_key
	var sig := str([key, st, fixed, p.tech_points, p.civ, sim.research_per_min(game.my_slot),
		nodes[key].button.cost.keys().map(func(r): return int(p.res.get(r, 0)))])
	if sig == _box_sig:
		return
	_box_sig = sig
	for c in details.get_children():
		details.remove_child(c)
		c.queue_free()
	if key.begins_with("civ:"):
		_describe_civ(key.substr(4), st, fixed)
	else:
		_describe_tech(key.substr(5), st, fixed)
	# (only the box that stays can be pointed at: the other one would take the mouse from the cards)
	box.mouse_filter = Control.MOUSE_FILTER_STOP if fixed else Control.MOUSE_FILTER_IGNORE
	box.visible = true
	_place_box(key)
	_place_box.call_deferred(key)       # (the broken lines have their height a moment later)


## The card a description opens beside: another civilization's upgrade has none in sight, but its civilization has.
func _card_for(key: String) -> Card:
	for c in _own:
		if c != shown_civ and (key in _own[c][0] or key in _own[c][1]):
			return nodes["civ:" + c].button
	return nodes[key].button


## Beside the card, on the side where it covers the fewest of the cards it needs.
func _place_box(key: String) -> void:
	if not box.visible:
		return
	box.reset_size()
	var vp := get_viewport_rect().size
	var card: Card = _card_for(key)
	var r := Rect2(card.get_global_rect().position + card.tablet().position, card.tablet().size).grow(4)
	var s := box.size
	var needs := _needs(key)
	var best := Vector2.ZERO
	var least := INF
	var spots := [Vector2(r.end.x, r.position.y - 20), Vector2(r.position.x - s.x, r.position.y - 20),
		Vector2(r.position.x, r.end.y), Vector2(r.position.x, r.position.y - s.y)]
	for i in spots.size():
		var at := Vector2(clampf(spots[i].x, 6, maxf(6, vp.x - s.x - 6)), clampf(spots[i].y, 6, maxf(6, vp.y - s.y - 6))).floor()
		var here := Rect2(at, s)
		var bad := i * 0.1 + (100.0 if here.intersects(r.grow(-4)) else 0.0)
		for k in needs:
			if nodes[k].button.visible and here.intersects(nodes[k].button.get_global_rect()):
				bad += 1.0
		if bad < least:
			least = bad
			best = at
	box.global_position = best


## A line of the box. One that begins with a bullet, or with an icon before it: its further lines start under its text.
func _dl(text: String, size := 15, color := UITheme.TEXT, icon: Texture2D = null) -> Label:
	var l := Label.new()
	var dot := text.begins_with("  •  ")
	l.text = text.trim_prefix("  •  ")
	var wide := BOX_W
	if dot or icon != null:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		if dot:
			var d := Label.new()
			d.text = " •"
			d.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			d.add_theme_font_size_override("font_size", size)
			row.add_child(d)
		else:
			var ic := TextureRect.new()
			ic.texture = icon
			ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(ic)
		row.add_child(l)
		details.add_child(row)
		wide -= 22
	else:
		details.add_child(l)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(wide, 0)
	l.size = Vector2(wide, 0)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## Puts a line of the box beside a large picture.
func _beside_picture(l: Label, tex: Texture2D) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	var pic := TextureRect.new()
	pic.texture = tex
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(pic)
	details.add_child(row)
	l.reparent(row, false)
	l.custom_minimum_size.x = BOX_W - tex.get_width() - 10
	l.size = l.custom_minimum_size
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER


## The box's title on its plaque.
func _box_title(text: String) -> void:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := UITheme.plaque()
	p.add_theme_stylebox_override("panel", st)
	var l := UITheme.title(text.to_upper(), 16)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(BOX_W - st.get_minimum_size().x, 0)
	l.size = l.custom_minimum_size
	p.add_child(l)
	details.add_child(p)


func _box_button(text: String, works: bool, act: Callable) -> void:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.disabled = not works
	btn.pressed.connect(act)
	details.add_child(btn)


func _describe_civ(c: String, st: String, fixed: bool) -> void:
	var D: Dictionary = Mods.data
	var sim: Sim = game.sim
	var p: Dictionary = sim.players[game.my_slot]
	var cd: Dictionary = D.civs[c]
	_box_title(cd.get("name", c))
	_dl(cd.get("description", ""))
	_dl("Civilization bonuses (as soon as you found it)", 15, C_HEAD)
	for line in _effect_lines(cd.get("effects", [])):
		_dl("  •  " + line)
	_dl("Unique upgrades (only this civilization)", 15, C_HEAD)
	for t in cd.get("techs", []):
		var td: Dictionary = D.techs.get(t, {})
		var price := []
		for r in td.get("cost", {}):
			price.append("%d %s" % [int(td.cost[r]), r])
		var needs: Array = td.get("requires", []).map(func(r): return D.techs.get(r, {}).get("name", r))
		_dl("  •  %s - %s (%s%s)" % [td.get("name", t), ", ".join(_effect_lines(td.get("effects", []))), ", ".join(price),
			"; requires " + ", ".join(needs) if needs.size() > 0 else ""], 14)
	var status := ""
	match st:
		"done":
			status = "This is your civilization."
		"locked":
			if sim.is_wanderer(game.my_slot):
				status = "Needs %d more civilization points. Spend research points on upgrades to earn them." % (sim.civ_points_needed() - p.tech_points)
			else:
				status = "You already founded the %s." % D.civs.get(p.civ, {}).get("name", p.civ)
		_:
			status = "Ready! You can only choose once." if fixed else "Ready to found! Click it, then \"Found the %s\". You can only choose once." % cd.get("name", c)
	_dl(status, 15, C_BAD if st == "locked" else C_GOOD)
	if fixed and st != "done":
		_box_button("Found the %s" % cd.get("name", c), st == "available", func():
			game.send({"t": "choose_civ", "civ": c})
			_accum = 1.0)


func _describe_tech(t: String, st: String, fixed: bool) -> void:
	var D: Dictionary = Mods.data
	var sim: Sim = game.sim
	var slot: int = game.my_slot
	var p: Dictionary = sim.players[slot]
	var td: Dictionary = D.techs[t]
	_box_title(td.get("name", t))
	var said := _dl(td.get("description", ""), 14)
	var painted: String = nodes["tech:" + t].button.picture + ".png"
	if Card.has_file(painted):
		_beside_picture(said, Mods.tex(painted))
	var lines := _effect_lines(td.get("effects", []))
	if lines.size() > 0:
		_dl("Effects", 15, C_HEAD)
		for line in lines:
			_dl("  •  " + line)
	var up: Dictionary = td.get("upgrades_unit", {})
	if D.units.has(str(up.get("from", ""))) and D.units.has(str(up.get("to", ""))):
		_dl("Tier 2: %s  →  %s" % [D.units[up.from].get("name", up.from), D.units[up.to].get("name", up.to)], 15, C_HEAD)
	var unlocks := []
	for kind in ["units", "buildings", "techs"]:
		for o in D[kind]:
			if t in D[kind][o].get("requires", []):
				unlocks.append(D[kind][o].get("name", o))
	if unlocks.size() > 0:
		_dl("Unlocks: " + ", ".join(unlocks), 14, C_INFO)
	var cost: Dictionary = td.get("cost", {})
	var rn := int(cost.get("research", 0))
	var have := int(p.res.get("research", 0))
	if rn > 0:
		if st == "done":
			_dl("Research: %d  (paid)" % rn, 16, UITheme.MUTED, Card.res_icon("research", 16))      # already yours: no red "you have 0"
		else:
			_dl("Research: %d  (you have %d)" % [rn, have], 16, C_INFO if have >= rn else C_BAD, Card.res_icon("research", 16))
	for r in cost:
		if r != "research":
			var got := int(p.res.get(r, 0))
			_dl("Also costs: %d %s%s" % [int(cost[r]), r, "" if st == "done" else "  (you have %d)" % got], 15,
				C_BAD if got < int(cost[r]) and st != "done" else UITheme.TEXT, Card.res_icon(r, 16))
	var where := _where(t)
	_dl("Takes effect at once. " + ("No building needed: buy it right here." if where.is_empty() else "Researched at: " + ", ".join(where)), 13, UITheme.MUTED)
	_dl("Earns %d civilization points." % rn, 13, UITheme.MUTED)
	if td.has("civ"):
		_dl("Only for the %s." % D.civs.get(td.civ, {}).get("name", td.civ), 14, C_HEAD)
	var reqs: Array = td.get("requires", [])
	if reqs.size() > 0:
		_dl("Requires: " + ", ".join(reqs.map(func(r): return D.techs.get(r, {}).get("name", r))), 15, C_GOOD if sim.has_reqs(slot, reqs) else C_BAD)

	match st:
		"done":
			_dl("Researched.", 15, C_GOOD)
		"queued":
			_dl("Being researched...", 15, C_INFO)
		"locked":
			_dl("Locked.", 15, C_BAD)
		_:
			var no_building := not where.is_empty() and _research_building(t).is_empty()
			var afford: bool = sim.can_afford(slot, cost)
			if no_building:
				_dl("You need a %s to research this." % where[0], 14, C_BAD)
			elif not afford:
				var lack := rn - have
				var rate := sim.research_per_min(slot)
				if lack > 0:
					_dl("Not enough research points yet%s." % ((": about %d min more at +%s a minute" % [ceili(lack / rate), _fmt(rate)]) if rate > 0 else ""), 14, C_BAD)
				else:
					_dl("Not enough %s yet." % " or ".join(cost.keys().filter(func(r): return int(p.res.get(r, 0)) < int(cost[r]))), 14, C_BAD)
			elif not fixed:
				_dl("Ready to research: click it.", 15, C_GOOD)
			if fixed:
				_box_button("Research", afford and not no_building, _research.bind(t))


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


func _fmt(v: float) -> String:
	return str(int(v)) if absf(v - round(v)) < 0.05 else "%.1f" % v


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
