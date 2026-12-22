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


var _civ_tip_key := []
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
	var civ_name: String = Mods.data.civs.get(p["civ"], {}).get("name", p["civ"])
	if civ_label.text != civ_name:
		civ_label.text = civ_name
	var wand: bool = sim.is_wanderer(game.my_slot)
	# civilization points: no limit, the real total is always shown
	civ_bar.visible = false     # (no progress bar: just the number)
	civ_pts.visible = true
	var pts_txt := str(int(p["tech_points"]))
	if civ_pts.text != pts_txt:
		civ_pts.text = pts_txt
	var need: int = sim.civ_points_needed() if wand else -1
	var tip_key := [p["name"], civ_name, p["tech_points"], need]
	if tip_key != _civ_tip_key:
		_civ_tip_key = tip_key
		if wand:
			civ_panel.tooltip_text = "%s - %s\nCivilization points: %d (no limit).\nEvery research point you spend on upgrades earns one. With %d or more, found a civilization at your Village Center or in the Upgrades window.\n(These are not research points: research is the blue clay-tablet count.)" % [
				p.name, civ_label.text, p.tech_points, need]
		else:
			civ_panel.tooltip_text = "%s - %s\nCivilization points: %d (no limit): every research point you spend on upgrades earns one." % [p.name, civ_label.text, p.tech_points]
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

	# messages fade after 6 s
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

	# the command panel hugs its contents: shrink it back when a smaller selection needs less room
	if command_panel.size != command_panel.get_combined_minimum_size():
		command_panel.reset_size()
		command_panel.offset_bottom = -6
		command_panel.offset_top = -6 - command_panel.size.y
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


## Tooltips for the command buttons. Godot's own tooltip waits for the mouse to rest on one
## button, but the panel rebuilds its buttons whenever resources, health or a queue change (many
## times a second while villagers work), which restarted that wait, so the tooltip hardly ever
## showed. This one goes by which slot the mouse is over, so it survives the rebuilds, and it shows
## on greyed-out buttons too.
var hover_tip: PanelContainer
var _hover_tip_label: Label
var _tip_key := ""
var _tip_t := 0.0
const TIP_DELAY := 0.15


func _make_hover_tip() -> void:
	hover_tip = PanelContainer.new()
	hover_tip.theme_type_variation = "TooltipPanel"
	hover_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_tip.z_index = 100
	hover_tip.visible = false
	_hover_tip_label = Label.new()
	_hover_tip_label.theme_type_variation = "TooltipLabel"
	_hover_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_tip.add_child(_hover_tip_label)
	add_child(hover_tip)


func _update_hover_tip(delta: float) -> void:
	if hover_tip == null:
		_make_hover_tip()
	var mp := get_viewport().get_mouse_position()
	var tip := ""
	var key := ""
	for box in [buttons, queue_box]:
		if box == null or not box.is_visible_in_tree():
			continue
		var k := 0
		for c in box.get_children():
			k += 1
			if not (c is Control) or c.is_queued_for_deletion() or not c.visible:
				continue
			# buttons made anywhere in the panel: move Godot's tooltip text over to ours
			if c.tooltip_text != "":
				c.set_meta("tip", c.tooltip_text)
				c.tooltip_text = ""
			if c.get_global_rect().has_point(mp) and c.has_meta("tip"):
				tip = str(c.get_meta("tip"))
				key = "%s/%d" % [box.name, k]
				break
		if tip != "":
			break
	if tip == "":
		_tip_key = ""
		_tip_t = 0.0
		hover_tip.visible = false
		return
	if key != _tip_key:
		_tip_key = key
		_tip_t = 0.0
	_tip_t += delta
	if _tip_t < TIP_DELAY:
		return
	if _hover_tip_label.text != tip:
		_hover_tip_label.text = tip
		hover_tip.reset_size()
	hover_tip.visible = true
	# above the cursor, kept on screen
	var vr := get_viewport().get_visible_rect().size
	var sz := hover_tip.get_combined_minimum_size()
	var pos := mp + Vector2(14, -sz.y - 10)
	pos.x = clampf(pos.x, 4.0, vr.x - sz.x - 4.0)
	pos.y = clampf(pos.y, 4.0, vr.y - sz.y - 4.0)
	hover_tip.position = pos
