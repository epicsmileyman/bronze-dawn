extends "res://tests/kit.gd"
## Tooltips: a command button's description shows almost at once (other tooltips after 2 seconds) and
## stays up while the mouse stays on the button, even while the panel underneath keeps changing (a
## villager in training, resources coming in). OUT=<folder> saves a picture.
var focus_n := 0          # how often the program lost or got the attention


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_IN]:
		focus_n += 1


## The tooltip popup, if one is showing (the game's only PopupPanel is the tooltip).
func tooltip_up() -> bool:
	# the command buttons' own description box (hud.gd hover_tip), or Godot's tooltip elsewhere
	if g != null and g.hud != null and g.hud.hover_tip != null and g.hud.hover_tip.visible:
		return true
	if g != null and g.hud != null and g.hud.bar_tip != null and g.hud.bar_tip.visible:        # (the top bar's)
		return true
	for w in get_tree().root.find_children("*", "PopupPanel", true, false):
		if w.visible:
			return true
	return false


func hover(p: Vector2) -> void:
	point(p)          # (the test's own pointer: the real mouse may be moving about)


func _ready() -> void:
	own_pointer = true          # (the real mouse may be moving about)
	await start({}, 1)
	g.ais.clear()
	check(is_equal_approx(float(ProjectSettings.get_setting("gui/timers/tooltip_delay_sec", 0.5)), 2.0), "tooltips wait 2 seconds (%s)" % ProjectSettings.get_setting("gui/timers/tooltip_delay_sec", 0.5))
	# the Leader founds the Village Center straight away, so there's one to train villagers at
	var tc := {}
	for id in s.order:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == me and e.type == "leader":
			var st: Vector2i = s.tile_of(e)
			for r in range(3, 20):
				for dx in range(-r, r + 1):
					for dy in [-r, r]:
						if tc.is_empty() and s.area_free(st.x + dx - 1, st.y + dy - 1, 5) and s.can_place(me, "town_center", st.x + dx, st.y + dy):
							tc = s.spawn_building(me, "town_center", st.x + dx, st.y + dy, true)
			break
	s.players[me].res.food = 5000
	for k in 3:
		g.send({"t": "train", "b": tc.id, "u": "villager"})
	await shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [tc.id]
	await pause(g, 0.6)
	# (the panel is still being filled for a moment, longer on a busy machine: wait until the button stays put)
	var btn: Button = null
	var at := Vector2.INF
	var still := 0
	for i in 50:
		btn = null
		for b in g.hud.buttons.get_children():
			if b is Button and not b.is_queued_for_deletion() and "Villager" in str(b.get_meta("tip", b.tooltip_text)):
				btn = b
		var now: Vector2 = btn.get_global_rect().get_center() if btn != null else Vector2.INF
		still = still + 1 if now == at and btn != null else 0
		at = now
		if still >= 4:
			break
		await pause(g, 0.1)
	check(btn != null and still >= 4, "the Village Center has a Train villager button")
	hover(at)
	# (polled: on a busy machine a frame can take a few hundred ms)
	var shown_at := -1.0
	for i in 20:
		await pause(g, 0.1)
		if tooltip_up():
			shown_at = (i + 1) * 0.1
			break
	check(shown_at > 0 and shown_at <= 1.0, "command button: its description shows almost at once (%.1fs)" % shown_at)
	await pause(g, 2.0)
	save_shot(stage.get_texture().get_image(), "tooltip_up")
	var box: Control = g.hud.hover_tip
	var text_label: Label = g.hud._tip_text
	check(box.get_theme_stylebox("panel") == UITheme.get_theme().get_stylebox("panel", "TooltipPanel"), "the description's box has the game's look")
	check(box.size.x < 400.0, "... and is no wider than 400 (%d)" % box.size.x)
	var wide := []
	for kind in ["buildings", "units", "techs", "civs"]:
		for k in Mods.data[kind]:
			var text: String = str(Mods.data[kind][k].get("description", "")) if Mods.data[kind][k] is Dictionary else ""
			var broken := UITheme.tip(text)
			check(broken.replace("\n", " ") == text.replace("\n", " "), "%s: no word lost" % k)
			for line in broken.split("\n"):
				if text_label.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, text_label.get_theme_font_size("font_size")).x > UITheme.TIP_WIDTH + 1.0:
					wide.append(k)
	check(wide.is_empty(), "every description fits its box: %s" % str(wide))
	var q0: int = tc.qprog
	var gone_at := -1.0
	for i in 30:
		await pause(g, 0.2)
		if not tooltip_up() and gone_at < 0:
			gone_at = 2.5 + i * 0.2
	check(gone_at < 0, "it stays up for 6 more seconds while the villager trains (gone at %.1fs)" % gone_at)
	check(tc.qprog != q0 or tc.queue.size() < 3, "(the panel underneath really was changing)")
	hover(Vector2(640, 300))
	await wait_for(g, func(): return not tooltip_up(), 2.0)
	check(not tooltip_up(), "moving the mouse away closes it")
	await pause(g, 0.5)
	# the top bar: the People count (its description is rewritten several times a second)
	var people: Control = null
	for c in g.hud.find_children("*", "Control", true, false):
		if str(c.get_meta("tip", "")).begins_with("PEOPLE"):
			people = c
	check(people != null, "the People count has a description")
	if people:
		# (Godot's own tooltip goes away when the program loses or gets the keyboard's attention, and it should: another
		# window opening on this PC does that. Only when that happened meanwhile is it done again.)
		var up := false
		var gone := -1.0
		for again in 8:
			var focus0 := focus_n
			hover(Vector2(640, 300))
			await pause(g, 0.3)
			hover(people.get_global_rect().get_center())
			await pause(g, 2.5)
			up = tooltip_up()
			gone = -1.0
			for i in 20:
				await pause(g, 0.2)
				if not tooltip_up() and gone < 0:
					gone = 2.5 + i * 0.2
			if (up and gone < 0) or focus_n == focus0:
				break
			print("(another window took the attention meanwhile: once more)")
		check(up, "top bar: the description shows after 2 seconds")
		check(gone < 0, "top bar: it stays up while the mouse stays (gone at %.1fs)" % gone)
		hover(Vector2(640, 300))
		await wait_for(g, func(): return not tooltip_up(), 2.0)
		check(not tooltip_up(), "top bar: moving away closes it")
	finish("tooltip_qa")
