extends Control
## A sheet with every piece of the interface (scripts/ui/ui_theme.gd) in every state. OUT=<folder>; the picture's name
## says the size: godot --resolution 1920x1080 --path . res://tests/shots/kit_shot.tscn
const Kit = preload("res://tests/kit.gd")


func _icon() -> Texture2D:
	return UIIcons.ui_icon("attack_move")


## A stone panel with a column in it, at a fixed place on the sheet.
func _panel(at: Rect2, style: StyleBox = UITheme.stone_panel()) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", style)
	p.position = at.position
	p.custom_minimum_size = at.size
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	return v


func _row(v: Container, gap := 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	v.add_child(h)
	return h


## The button as it looks in a state (nobody points at it here).
func _frozen(b: Button, state: String) -> Button:
	var t := UITheme.get_theme()
	var kind: String = b.theme_type_variation if b.theme_type_variation != &"" else &"Button"
	b.disabled = state == "disabled"
	if not b.disabled:
		b.add_theme_stylebox_override("normal", t.get_stylebox(state, kind))
		if state == "hover":
			b.add_theme_color_override("font_color", t.get_color("font_hover_color", kind))
	return b


func _button(text: String, kind := "") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = kind
	return b


func _ready() -> void:
	await get_tree().process_frame
	get_tree().root.content_scale_factor = get_tree().root.size.y / 720.0
	await get_tree().process_frame
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var back := ColorRect.new()
	back.color = Color8(104, 124, 72)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)

	# ---- buttons, tabs
	var v := _panel(Rect2(8, 8, 510, 0))
	v.add_child(UITheme.trim(Color8(52, 104, 206)))
	v.add_child(UITheme.heading("Buttons"))
	for kind in ["", "RedButton"]:
		var h := _row(v)
		for st in ["normal", "hover", "pressed", "disabled"]:
			var b := _button(st.capitalize(), kind)
			h.add_child(_frozen(b, st))
		if kind == "":
			var on := _button("Active")
			UITheme.set_active(on, true)
			h.add_child(on)
	for size in [40, 28]:
		var h := _row(v, 4)
		for st in ["normal", "hover", "pressed", "active", "disabled"]:
			var b := UITheme.tablet_button(_icon(), size)
			h.add_child(b)
			if st == "active":
				UITheme.set_active(b, true)
			else:
				_frozen(b, st)
		for st in ["normal", "hover", "pressed"]:
			var c := UITheme.close_button(size)
			h.add_child(_frozen(c, st))
		var old := _button("7", "IconButton")
		old.custom_minimum_size = Vector2(size, size)
		h.add_child(old)
	var tabs := _row(v, 2)
	for t in ["Game", "Graphics", "Sound"]:
		var b := _button(t, "TabButton")
		b.toggle_mode = true
		b.button_pressed = t == "Graphics"
		tabs.add_child(b)

	# ---- things to set
	v = _panel(Rect2(8, 334, 510, 0))
	v.add_child(UITheme.heading("Settings", 15))
	var h := _row(v, 16)
	for i in 4:
		var c := CheckButton.new()
		c.text = ["On", "Off", "On", "Off"][i]
		c.button_pressed = i % 2 == 0
		c.disabled = i > 1
		h.add_child(c)
	h = _row(v, 16)
	for i in 4:
		var c := CheckBox.new()
		c.text = ["Yes", "No", "Yes", "No"][i]
		c.button_pressed = i % 2 == 0
		c.disabled = i > 1
		h.add_child(c)
	h = _row(v)
	for x in [0.0, 0.4, 1.0]:
		var s := HSlider.new()
		s.max_value = 1.0
		s.step = 0.01
		s.value = x
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(s)
	h = _row(v)
	var o := OptionButton.new()
	for t in ["Large map", "Medium map", "Small map"]:
		o.add_item(t)
	h.add_child(o)
	for i in 2:
		var e := LineEdit.new()
		e.text = "Matt" if i == 0 else ""
		e.placeholder_text = "Your name"
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if i == 0:
			e.add_theme_stylebox_override("normal", theme.get_stylebox("focus", "LineEdit"))
		h.add_child(e)
	h = _row(v)
	for x in [30, 75]:
		var p := ProgressBar.new()
		p.value = x
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(p)

	# ---- numbers, dial, life
	v = _panel(Rect2(530, 8, 400, 0))
	v.add_child(UITheme.trim(Color8(200, 48, 40)))
	h = _row(v, 10)
	for x in [[1.0, UITheme.LIFE_GOOD], [0.62, UITheme.LIFE_HALF], [0.2, UITheme.LIFE_LOW]]:
		var d := Dial.new()
		d.value = x[0]
		d.colour = x[1]
		h.add_child(d)
		var n := UITheme.label("%d" % (x[0] * 400), "NumberLabel")
		n.position = Dial.FACE.position
		n.size = Dial.FACE.size
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		d.add_child(n)
	h = _row(v)
	for x in [60, 34, 12]:
		var b := UITheme.life_bar(true)
		b.set_life(x, 60)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(b)
	h = _row(v)
	for x in [60, 34, 12, 0]:
		var b := UITheme.life_bar()
		b.set_life(x, 60)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(b)
	h = _row(v, 4)
	for t in ["Attack 12", "Range 6", "Armour 2"]:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UITheme.inset())
		p.add_child(UITheme.label(t))
		h.add_child(p)

	# ---- words
	v = _panel(Rect2(530, 262, 400, 0))
	v.add_child(UITheme.heading("Village", 20))
	h = _row(v, 12)
	h.add_child(UITheme.label("Plain text"))
	h.add_child(UITheme.label("Number 1234", "NumberLabel"))
	h.add_child(UITheme.label("Small text", "SmallLabel"))
	h.add_child(UITheme.label("Muted", "MutedLabel"))
	v.add_child(UITheme.band())
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 50)
	v.add_child(sc)
	var lines := UITheme.label("A long list with a scroll bar.\nBarracks\nArchery Range\nTemple\nMarket\nPalace\nSmithy\nStorehouse")
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(lines)

	# ---- a small strip, a description, the emblem
	v = _panel(Rect2(944, 8, 150, 0), UITheme.stone_panel_thin())
	v.add_child(UITheme.label("Idle villagers: 3", "SmallLabel"))
	v = _panel(Rect2(944, 70, 0, 0), theme.get_stylebox("panel", "TooltipPanel"))
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UITheme.tip_title())
	strip.add_child(UITheme.label("Barracks", "HeadingLabel"))
	v.add_child(strip)
	v.add_child(UITheme.label(UITheme.tip("Trains spearmen and swordsmen. Soldiers trained here gather round the flag you plant.\n\n• Costs 120 wood and 40 clay\n• 3 of them train at once"), "TooltipLabel"))
	v = _panel(Rect2(944, 262, 326, 0))
	v.add_child(UITheme.ornament())
	v.add_child(UITheme.title("BRONZE DAWN", 32))
	var cols := _row(v)
	for c in [Color8(232, 200, 60), Color8(60, 160, 80), Color8(140, 70, 180), Color8(236, 236, 236)]:
		var t := UITheme.trim(c)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols.add_child(t)
	cols.add_child(UITheme.ornament(true))

	# ---- the map's stone, with buttons on its foot
	var m := UITheme.map_stone()
	m.position = Vector2(0, 720 - m.texture.get_height())
	add_child(m)
	for at in UITheme.MAP_BUTTONS:
		var b := UITheme.tablet_button(_icon(), 28)
		b.position = at
		m.add_child(b)

	# ---- a window with its pages beside it
	var w := UITheme.window("Settings", func(): pass)
	w.color = Color8(52, 104, 206)
	w.position = Vector2(690, 482)
	w.custom_minimum_size = Vector2(240, 0)
	add_child(w)
	w.content.add_child(UITheme.word_switch("No", "Yes", true))
	w.content.add_child(UITheme.rule())
	w.content.add_child(UITheme.word_switch("Classic", "Natural"))
	var side := _panel(Rect2(560, 500, 0, 0), UITheme.stone_panel_thin())
	var group := ButtonGroup.new()
	for t in ["Game", "Graphics", "Sound"]:
		var b := UITheme.side_tab(t, group)
		b.button_pressed = t == "Graphics"
		side.add_child(b)

	# ---- the menus' buttons, a panel with a title strip, a price
	var menu := VBoxContainer.new()
	menu.position = Vector2(262, 620)
	add_child(menu)
	for pair in [["normal", "hover"], ["pressed", "disabled"]]:
		h = _row(menu, 4)
		for st in pair:
			h.add_child(_frozen(UITheme.menu_button(st.capitalize()), st))
	v = _panel(Rect2(1110, 440, 164, 0), UITheme.stone_panel(0))
	v.add_child(UITheme.title_strip("Leader", 15))
	h = _row(v, 4)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(UITheme.cost_box(_icon(), "120"))
	h.add_child(UITheme.cost_box(_icon(), "40", "short"))
	h.add_child(UITheme.cost_box(_icon(), "25 s", "plain"))
	v.add_child(UITheme.tablet_button(_icon(), 56))

	await get_tree().create_timer(0.5).timeout
	o.show_popup()
	o.get_popup().position = Vector2i(Vector2(944, 440) * get_tree().root.content_scale_factor)
	await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	Kit.save_shot(img, "kit_%d" % img.get_width())
	get_tree().quit()
