extends "res://scripts/ui/hud_selection.gd"
## The interface over the game: top bar, selection panel with its buttons, windows, messages.
## This is the end of a chain of files (hud_base -> hud_panels -> hud_top -> hud_selection -> this one);
## here: what is refreshed every frame, and the hover tip.


func _process(delta: float) -> void:
	if game == null or game.sim == null:
		return
	_update_hover_tip(delta)
	# the top bar and panel are text: 15 updates a second look instant and cost a quarter of
	# updating every frame (they count things across the whole map)
	_hud_acc += delta
	# (something else selected: its panel comes with this very frame, whatever else there is to do)
	var picked: int = game.selected.hash()
	_new_sel = picked != _seen_sel
	if not _new_sel and (_hud_acc < 1.0 / 15.0 or not game.may_run("hud")):
		return
	_seen_sel = picked
	var _t0 := Time.get_ticks_usec()
	# (its four bigger jobs, one a frame: the ones left over come with the next update, a moment later)
	_one_job = true
	_job_done = false
	_job_asked.clear()
	_process_inner(_hud_acc)
	if not _job_wait.is_empty() and not _job_wait[0] in _job_asked:
		_job_wait.pop_front()          # (no longer wanted: it doesn't hold up the others)
	_one_job = false
	_new_sel = false
	_hud_acc = 0.05 if _job_left else 0.0
	_hud_said = _hud_acc
	game._perf("hud", _t0)


var _seen_sel := [].hash()  # the selection the panel was last made for
var _new_sel := false
var _one_job := false       # (the game's own frames; a test calling _process_inner gets everything at once)
var _job_done := false
var _job_left := false
var _hud_said := 0.0        # (time already counted in the last update, brought forward to have the next one sooner)
var _job_wait: Array = []   # the jobs that had to wait, the one waiting longest first
var _job_asked: Array = []  # the jobs that came up in this update
## Whether this one of the bigger jobs may be done in this update. The one that has waited longest goes first: in a
## fixed order, at under ten frames a second the first two were due again in every update and the panel's turn never came.
func _job_now(job: String) -> bool:
	if not _one_job:
		return true
	_job_asked.append(job)
	if _job_done or _new_sel or (not _job_wait.is_empty() and _job_wait[0] != job):
		if not job in _job_wait:
			_job_wait.append(job)
		_job_left = true
		return false
	_job_wait.erase(job)
	_job_done = true
	return true


func _process_inner(delta: float) -> void:
	delta = maxf(0.0, delta - _hud_said)
	_hud_said = 0.0
	_job_left = false
	var sim: Sim = game.sim
	var p: Dictionary = sim.players[game.my_slot]
	for r in res_labels:
		var txt := str(p.res.get(r, 0))
		if res_labels[r].text != txt:
			res_labels[r].text = txt
	var starving: bool = p.get("starving", false)
	if starving != _shown_starving:
		_shown_starving = starving
		res_labels.food.add_theme_color_override("font_color", Color8(240, 90, 70) if starving else UITheme.GOLD)
	_food_t += delta
	var _tq := Time.get_ticks_usec()
	if _food_t > 0.5 and _job_now("food"):
		_food_t = 0.0
		_update_food(sim, p)
		_update_res_tips(sim, p)
		game._perf("hud:food and tips", _tq)
	# (texts are only handed to the labels when they change: setting one makes Godot lay it out again)
	var pop_txt := "%d/%d" % [p["pop"], p["pop_cap"]]
	if pop_label.text != pop_txt:
		pop_label.text = pop_txt
	var full: bool = p.pop >= p.pop_cap
	if full != _shown_full:
		_shown_full = full
		pop_label.add_theme_color_override("font_color", Color(1, 0.5, 0.4) if full else Color.WHITE)
	# counting across the whole map (idle villagers, the cold): a few times a second is plenty
	_census_t += delta
	if _census_t > 0.3 and _one_job and not _cs.is_empty() and game.can_read_aside():
		# (multi-core: counted on a helper core, the answer taken with one of the next updates)
		match game.aside_state("census"):
			-1:
				_census(sim, true)
			1:
				var job := _cs_job
				_cs_job = {}
				_census_t = 0.0
				if job.get("ok", false) == true:
					_census_take(job)
					_update_idle(sim, true)
					_update_season(sim)
				game._drop_later([job])
	elif _census_t > 0.3 and _job_now("census"):
		_census_t = 0.0
		_update_idle(sim)
		_update_season(sim)
	_check_disaster(sim, delta)
	_tq = Time.get_ticks_usec()

	var now := Time.get_ticks_msec()
	var keep := int(float(Settings.get_v("message_time")) * 1000)
	game.messages = game.messages.filter(func(m): return now - m[1] < keep)
	while game.messages.size() > 6:
		game.messages.pop_front()
	var want: int = game.messages.size()
	while msg_box.get_child_count() < want:
		var l := _hud_label(16)
		l.add_theme_color_override("font_color", UITheme.TEXT_LIGHT)
		msg_box.add_child(l)
	for i in msg_box.get_child_count():
		var l: Label = msg_box.get_child(i)
		l.visible = i < want
		if i < want:
			l.text = game.messages[i][0]
	msg_frame.visible = want > 0
	msg_frame.reset_size()

	var ct := ""
	if sim.winner != -2:
		if sim.is_winner(game.my_slot):
			ct = "Victory!" if sim.winners.size() == 1 else "Your team wins!"
		elif sim.winner == -1:
			ct = "Draw."
		elif sim.winners.size() > 1:
			ct = "Team %d wins." % int(sim.players[sim.winner].team)
		else:
			ct = "%s wins." % sim.players[sim.winner].name
	elif not p.alive:
		ct = "You have been defeated."
	elif game.desync:
		ct = "Out of sync! Make sure everyone has the same mods."
	elif game.show_waiting and sim.tick > 3:
		ct = "Waiting for other players..."
	elif game.is_paused() and not menu_open():
		ct = "Paused (%s to continue)" % Settings.key_name("toggle_pause")
	center_label.text = ct if not score_panel.visible else ""
	# an open scoreboard during the match: fresh numbers once a second
	if score_panel.visible and sim.winner == -2 and Time.get_ticks_msec() - _score_ms > 1000 and _job_now("scoreboard"):
		_score_ms = Time.get_ticks_msec()
		show_scoreboard()
	if sim.winner != -2 and not _score_shown:
		_score_shown = true
		show_scoreboard()

	_place_command_panel()
	fps_label.visible = Settings.get_v("show_fps")
	if fps_label.visible:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if resign_btn.text != "Resign" and Time.get_ticks_msec() - _resign_armed_ms > 3000:
		resign_btn.text = "Resign"
	if menu_panel.visible:
		_menu_accum += delta
		if _menu_accum > 0.5:
			_menu_accum = 0.0
			_refresh_players()
	game._perf("hud:messages and texts", _tq)
	_accum += delta
	# a big selection (a whole army) is a lot to look over: refresh it less often
	if _new_sel or (_accum > (0.15 if game.selected.size() <= 25 else 0.5) and _job_now("panel")):
		_accum = 0
		_tq = Time.get_ticks_usec()
		_refresh_selection()
		game._perf("hud:panel", _tq)


## The two panels at the bottom: in the middle of the screen, but never over the map's corner. Their widths don't
## change, so they stand still whatever is selected; only the height follows what is in them.
const MAP_ROOM := 276.0         # the map's corner at the bottom left, with a gap
const EDGE := 6.0
func _place_command_panel() -> void:
	if not command_panel.visible:
		return
	var need := command_panel.get_combined_minimum_size()
	var both: float = selection_panel.get_combined_minimum_size().x + commands_panel.get_combined_minimum_size().x
	var x := floorf(maxf(MAP_ROOM, (command_panel.get_viewport_rect().size.x - both) / 2.0))
	if command_panel.offset_top != -EDGE - need.y or command_panel.offset_right != x + need.x or command_panel.offset_left != x:
		command_panel.offset_left = x
		command_panel.offset_right = x + need.x
		command_panel.offset_bottom = -EDGE
		command_panel.offset_top = -EDGE - need.y


## The description of what the mouse is on in the two panels, always at the same place: right above the commands and as
## wide as they are. A title with its hotkey, the text, and the cost in boxes along the bottom.
## Godot's own tooltip waits for the mouse to rest on one button, but the tablets are made again whenever resources,
## health or a queue change (many times a second while villagers work), which restarted that wait, so it hardly ever
## showed. This one goes by which place the mouse is on, so it survives that, and it shows on greyed-out tablets too.
var hover_tip: PanelContainer
var _tip_title: Label
var _tip_hotkey: Label
var _tip_text: Label
var _tip_need: Label
var _tip_cost: HBoxContainer
var _tip_key := ""
var _tip_shown := ""
var _tip_t := 0.0
const TIP_DELAY := 0.15
const TIP_HEIGHT := 120.0       # at least; a long text makes it taller


func _make_hover_tip() -> void:
	hover_tip = PanelContainer.new()
	hover_tip.theme = UITheme.get_theme()          # (it lies beside the HUD's root, whose look it wouldn't get)
	hover_tip.theme_type_variation = "TooltipPanel"
	hover_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_tip.z_index = 100
	hover_tip.visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	hover_tip.add_child(v)
	var head := PanelContainer.new()
	head.add_theme_stylebox_override("panel", UITheme.plaque())
	v.add_child(head)
	_tip_title = UITheme.title("", 14)
	head.add_child(_tip_title)
	_tip_hotkey = _hud_label(13)
	_tip_hotkey.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(_tip_hotkey)
	_tip_text = Label.new()
	_tip_text.theme_type_variation = "TooltipLabel"
	_tip_text.add_theme_font_size_override("font_size", 14)
	_tip_text.add_theme_constant_override("line_spacing", 1)
	_tip_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tip_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	v.add_child(_tip_text)
	var red := PanelContainer.new()
	red.add_theme_stylebox_override("panel", UITheme.inset())
	v.add_child(red)
	_tip_need = Label.new()
	_tip_need.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip_need.add_theme_color_override("font_color", Color8(244, 128, 96))
	red.add_child(_tip_need)
	_tip_cost = HBoxContainer.new()
	_tip_cost.alignment = BoxContainer.ALIGNMENT_CENTER
	_tip_cost.add_theme_constant_override("separation", 4)
	v.add_child(_tip_cost)
	add_child(hover_tip)


## Which tablet, portrait or number the mouse is on: [where, its description, the tablet], or [] for none.
func _tip_under(mp: Vector2) -> Array:
	if not command_panel.is_visible_in_tree() or not command_panel.get_global_rect().has_point(mp):
		return []
	if info_portrait.get_global_rect().has_point(mp):
		return ["portrait", str(info_portrait.get_meta("tip", "")), info_portrait]
	if info_card.visible:
		var stat: Array = info_card.tip_at(mp)
		if not stat.is_empty():
			return ["stat%d" % stat[0], stat[1], info_card]
	for box: Container in [buttons, queue_box]:
		if not box.is_visible_in_tree() or not box.get_global_rect().has_point(mp):
			continue
		var k := 0
		for c in box.get_children():
			if c is Control and not c.is_queued_for_deletion():
				k += 1
				if c.has_meta("tip") and c.get_global_rect().has_point(mp):
					return ["%s/%d" % [box.name, k], str(c.get_meta("tip")), c]
	return []


func _update_hover_tip(delta: float) -> void:
	if hover_tip == null:
		_make_hover_tip()
	var on := _tip_under(get_viewport().get_mouse_position())
	if on.is_empty() or on[1] == "":
		_tip_key = ""
		_tip_t = 0.0
		hover_tip.visible = false
		return
	if on[0] != _tip_key:
		_tip_key = on[0]
		_tip_t = 0.0
	_tip_t += delta
	if _tip_t < TIP_DELAY:
		return
	_fill_tip(on[1], on[2].get_meta("cost", {}), float(on[2].get_meta("time", 0.0)), str(on[2].get_meta("key", "")))
	hover_tip.visible = true
	var at := command_panel.get_global_rect().position + Vector2(selection_panel.size.x, 0.0)
	hover_tip.position = Vector2(at.x, maxf(4.0, at.y - hover_tip.get_combined_minimum_size().y))


## The first line of a description is its title; the cost stands in boxes (green: enough, red: too little), and what
## stands in the way (an upgrade it needs, one is all you may have) by itself.
func _fill_tip(tip: String, cost: Dictionary, time: float, key: String) -> void:
	var have: Dictionary = game.sim.players[game.my_slot].res
	var short: Array = cost.keys().filter(func(r): return int(have.get(r, 0)) < int(cost[r]))
	var now := tip + str(cost) + str(short)
	if now == _tip_shown:
		return
	_tip_shown = now
	var text := PackedStringArray()
	var need := PackedStringArray()
	var lines := tip.split("\n")
	for i in range(1, lines.size()):
		if lines[i].begins_with("Requires:") or lines[i].begins_with("You already have") or lines[i].begins_with("Not enough"):
			need.append(lines[i])
		elif not (lines[i].begins_with("Cost:") and not cost.is_empty()) and lines[i] != "":
			text.append(lines[i])
	_tip_title.text = lines[0]
	_tip_hotkey.text = key
	_tip_text.text = UITheme.tip("\n".join(text))
	_tip_need.text = UITheme.tip("\n".join(need))
	_tip_need.get_parent().visible = not need.is_empty()
	for c in _tip_cost.get_children():
		_tip_cost.remove_child(c)
		c.queue_free()
	for r in cost:
		_cost_box(_res_pic(r), str(int(cost[r])), Color8(134, 52, 40) if r in short else Color8(74, 104, 50))
	if time > 0.0 and not cost.is_empty():
		_cost_box(UIIcons.ui_icon("stat_time"), "%d s" % roundi(time), UITheme.STONE_DARKER)
	_tip_cost.visible = not cost.is_empty()
	hover_tip.custom_minimum_size = Vector2(commands_panel.get_combined_minimum_size().x, TIP_HEIGHT)
	hover_tip.reset_size()


## One part of a cost: its picture over the number, on a coloured ground.
func _cost_box(pic: Texture2D, text: String, ground: Color) -> void:
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = ground
	st.border_color = Color8(28, 22, 20)
	st.set_border_width_all(2)
	st.set_content_margin_all(3)
	p.add_theme_stylebox_override("panel", st)
	p.custom_minimum_size.x = 48
	_tip_cost.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -1)
	p.add_child(v)
	var ic := _bar_icon(v, pic)
	ic.custom_minimum_size = Vector2(24, 24)
	if pic != null and pic.get_height() < 24:
		ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	var l := _hud_label(14)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
