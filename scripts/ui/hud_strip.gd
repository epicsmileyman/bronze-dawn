class_name HudStrip
extends FlowContainer
## The strip down the left edge: the Village Center, the villagers without a job, the leader, the champion and the
## control groups, each a tablet with a portrait and a life bar under it. A click selects and goes there, as the
## keys do. Ctrl+1 to 9 makes a group of what's selected, 1 to 9 selects it, the same key again goes there.
## (Groups are only this player's own selections: the match knows nothing of them.)

const SIDE := 42
const AGAIN_MS := 450          # the same group a second time within this: the camera goes there

var game
var idle_button: Button
var idle_label: Label
var groups := {}               # 1..9 -> ids
var _slots := {}               # what it is ("capital", "u12", "g1") -> {box, button, bar, count, ids}
var _heads := []               # ids of the leader and the champion
var _heads_n := -1
var _last_group := 0
var _last_ms := -AGAIN_MS


## A slim bar: a season's time, somebody's life.
class Bar extends Control:
	var part := 1.0:
		set(v):
			# (drawn again only when it moves by a pixel)
			if roundi(v * size.x) != roundi(part * size.x):
				queue_redraw()
			part = v
	var colour := Color.WHITE:
		set(v):
			if v != colour:
				queue_redraw()
			colour = v

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color8(24, 18, 16))
		var w := roundf((size.x - 4.0) * clampf(part, 0.0, 1.0))
		draw_rect(Rect2(2, 2, w, size.y - 4.0), colour)
		draw_rect(Rect2(2, 2, w, 1), colour.lightened(0.35))


func _init() -> void:
	vertical = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("h_separation", 4)
	add_theme_constant_override("v_separation", 5)
	var s := _slot("idle", Mods.tex(Mods.data.units.get("villager", {}).get("icon", "")))
	idle_button = s.button
	idle_label = s.count
	s.bar.queue_free()
	var zz := _small("zz")
	zz.add_theme_color_override("font_color", Color8(214, 214, 244))
	zz.position = Vector2(4, 0)
	idle_button.add_child(zz)


func _small(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_font_override("font", UITheme.bold_font())
	l.add_theme_color_override("font_color", UITheme.TEXT_LIGHT)
	l.add_theme_color_override("font_outline_color", Color8(30, 20, 14))
	l.add_theme_constant_override("outline_size", 6)
	return l


func _slot(what: String, picture: Texture2D) -> Dictionary:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var b := UITheme.tablet_button(picture, SIDE)
	box.add_child(b)
	var count := _small("")
	count.set_anchors_preset(Control.PRESET_FULL_RECT)
	count.offset_right = -4
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	b.add_child(count)
	var bar := Bar.new()
	bar.custom_minimum_size = Vector2(SIDE, 7)
	box.add_child(bar)
	_slots[what] = {"box": box, "button": b, "bar": bar, "count": count, "ids": []}
	return _slots[what]


## counts: how many of each kind of unit are out on the map (the census of hud_top.gd). A few times a second.
func refresh(sim: Sim, counts: Dictionary) -> void:
	var order := []
	for id in sim.buildings_of(game.my_slot):
		if sim.bdef(sim.ents[id]).get("is_capital", false):
			_show(sim, "capital", [id], "Click (or %s): go to it" % Settings.key_name("select_capital"))
			order.append("capital")
			break
	order.append("idle")
	_find_heads(sim, counts)
	for id in _heads:
		var key := "u%d" % id
		_show(sim, key, [id], "Click: go there")
		order.append(key)
	for n in range(1, 10):
		if not groups.has(n):
			continue
		groups[n] = groups[n].filter(func(id): return sim.ents.has(id) and sim.ents[id].owner == game.my_slot)
		if groups[n].is_empty():
			groups.erase(n)
			continue
		_show(sim, "g%d" % n, groups[n], "Click (or %d): select them, twice: go there\nCtrl+%d: make what's selected this group" % [n, n], n)
		order.append("g%d" % n)
	for key in _slots.keys():
		if not key in order:
			_slots[key].box.queue_free()
			_slots.erase(key)
	for i in order.size():
		if _slots[order[i]].box.get_index() != i:
			move_child(_slots[order[i]].box, i)


## The leader and the champion: looked for among my things only when their number changed or one is gone.
func _find_heads(sim: Sim, counts: Dictionary) -> void:
	var n := 0
	for ty in counts:
		if _is_head(ty):
			n += int(counts[ty])
	if n == _heads_n and _heads.all(func(id): return sim.ents.has(id)):
		return
	_heads = []
	for id in (sim.active if game._mine.is_empty() else game._mine):
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k == "u" and e.owner == game.my_slot and _is_head(e.type):
			_heads.append(id)
	_heads_n = _heads.size()


func _is_head(type: String) -> bool:
	var tags: Array = Mods.data.units.get(type, {}).get("tags", [])
	return "leader" in tags or "hero" in tags


## One slot as it is now: the picture of what there is most of, the life of all of them together.
func _show(sim: Sim, key: String, ids: Array, hint: String, group := 0) -> void:
	var hp := 0
	var full := 0
	var kinds := {}
	for id in ids:
		var e: Dictionary = sim.ents[id]
		hp += int(e.get("hp", 0))
		full += sim.max_hp(e)
		kinds[e.type] = kinds.get(e.type, 0) + 1
	var names := kinds.keys()
	names.sort_custom(func(a, b): return kinds[a] > kinds[b])
	var e0: Dictionary = sim.ents[ids[0]]
	var defs: Dictionary = Mods.data.buildings if e0.k == "b" else Mods.data.units
	var s: Dictionary = _slots.get(key, {})
	if s.is_empty():
		s = _slot(key, null)
		s.button.pressed.connect(_clicked.bind(key))
		if group > 0:
			var num := _small(str(group))
			num.add_theme_color_override("font_color", UITheme.GOLD)
			num.position = Vector2(4, 0)
			s.button.add_child(num)
	s.ids = ids
	var picture := Mods.tex(defs.get(names[0], Mods.data.units.get(names[0], Mods.data.buildings.get(names[0], {}))).get("icon", ""))
	if s.button.icon != picture:
		s.button.icon = picture
	var part := float(hp) / maxf(full, 1.0)
	s.bar.part = part
	s.bar.colour = Color8(120, 186, 76) if part > 0.6 else (Color8(230, 164, 56) if part > 0.3 else Color8(214, 66, 48))
	var count := str(ids.size()) if group > 0 else ""
	if s.count.text != count:
		s.count.text = count
	var tip := "%s\nHP %d/%d\n\n%s" % [", ".join(names.map(func(t):
		var nm: String = Mods.data.units.get(t, Mods.data.buildings.get(t, {})).get("name", t)
		return nm if group == 0 else "%d %s" % [kinds[t], nm])), hp, full, hint]
	tip = UITheme.tip(tip)
	if s.button.tooltip_text != tip:
		s.button.tooltip_text = tip


func _clicked(key: String) -> void:
	if key.begins_with("g"):
		pick_group(int(key.substr(1)))
	elif key == "capital":
		game._go_capital()
	else:
		var id: int = _slots[key].ids[0]
		if not game.sim.ents.has(id):
			return
		game.selected = [id]
		game.cam.position = game.unit_screen(game.sim.ents[id])
	Sfx.play("ui_select")


func pick_group(n: int) -> void:
	var sim: Sim = game.sim
	var ids: Array = groups.get(n, []).filter(func(id): return sim.ents.has(id))
	if ids.is_empty():
		return
	game.selected = ids
	var now := Time.get_ticks_msec()
	if _last_group == n and now - _last_ms < AGAIN_MS:
		var e: Dictionary = sim.ents[ids[0]]
		game.cam.position = game.unit_screen(e) if e.k == "u" else game.iso(e.tx + 1, e.ty + 1)
	_last_group = n
	_last_ms = now


func make_group(n: int) -> void:
	var sim: Sim = game.sim
	var ids: Array = game.selected.filter(func(id): return sim.ents.has(id) and sim.ents[id].owner == game.my_slot)
	if not ids.is_empty():
		groups[n] = ids


func _unhandled_key_input(ev: InputEvent) -> void:
	if not ev.pressed or ev.echo or ev.alt_pressed or game.hud.menu_open():
		return
	var key: int = ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode
	if key < KEY_1 or key > KEY_9 or Settings.KEY_ACTIONS.keys().any(func(a): return ev.is_action(a)):
		return
	if ev.ctrl_pressed:
		make_group(key - KEY_0)
	else:
		pick_group(key - KEY_0)
	Sfx.play("ui_select")
	get_viewport().set_input_as_handled()
