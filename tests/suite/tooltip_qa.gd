extends Node
const Kit = preload("res://tests/kit.gd")     # real(g), pause(g, s), frame(g): both multi_core modes
## Tooltips: a command button's description shows almost at once (other tooltips after 2 seconds) and
## stays up while the mouse stays on the button, even while the panel underneath keeps changing (a
## villager in training, resources coming in). OUT=<folder> saves a picture.
var _main: Node

var fails := 0
var focus_n := 0          # how often the program lost or got the attention


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_IN]:
		focus_n += 1


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


## The tooltip popup, if one is showing (the game's only PopupPanel is the tooltip).
func tooltip_up() -> bool:
	# the command buttons' own description box (hud.gd hover_tip), or Godot's tooltip elsewhere
	var g = _main.game if _main != null else null
	if g != null and g.hud != null and g.hud.hover_tip != null and g.hud.hover_tip.visible:
		return true
	for w in get_tree().root.find_children("*", "PopupPanel", true, false):
		if w.visible:
			return true
	return false


func hover(p: Vector2) -> void:
	Kit.point(p)          # (the test's own pointer: the real mouse may be moving about)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	_main = main
	Kit.make_stage(get_tree()).add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = Kit.real(g)
	g.ais.clear()
	var me: int = g.my_slot
	ok(is_equal_approx(float(ProjectSettings.get_setting("gui/timers/tooltip_delay_sec", 0.5)), 2.0), "tooltips wait 2 seconds (%s)" % ProjectSettings.get_setting("gui/timers/tooltip_delay_sec", 0.5))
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
	await Kit.shown(g)     # (multi-core: the selection is of what is on screen)
	g.selected = [tc.id]
	await Kit.pause(g, 0.6)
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
		await Kit.pause(g, 0.1)
	ok(btn != null and still >= 4, "the Village Center has a Train villager button")
	hover(at)
	# (polled: on a busy machine a frame can take a few hundred ms)
	var shown_at := -1.0
	for i in 20:
		await Kit.pause(g, 0.1)
		if tooltip_up():
			shown_at = (i + 1) * 0.1
			break
	ok(shown_at > 0 and shown_at <= 1.0, "command button: its description shows almost at once (%.1fs)" % shown_at)
	await Kit.pause(g, 2.0)
	if OS.get_environment("OUT") != "":
		Kit.stage.get_texture().get_image().save_png("%s/tooltip_up.png" % OS.get_environment("OUT"))
	var q0: int = tc.qprog
	var gone_at := -1.0
	for i in 30:
		await Kit.pause(g, 0.2)
		if not tooltip_up() and gone_at < 0:
			gone_at = 2.5 + i * 0.2
	ok(gone_at < 0, "it stays up for 6 more seconds while the villager trains (gone at %.1fs)" % gone_at)
	ok(tc.qprog != q0 or tc.queue.size() < 3, "(the panel underneath really was changing)")
	hover(Vector2(640, 300))
	await Kit.wait_for(g, func(): return not tooltip_up(), 2.0)
	ok(not tooltip_up(), "moving the mouse away closes it")
	await Kit.pause(g, 0.5)
	# the top bar: the People count (its description is rewritten several times a second)
	var people: Control = null
	for c in g.hud.find_children("*", "Control", true, false):
		if c.tooltip_text.begins_with("PEOPLE"):
			people = c
	ok(people != null, "the People count has a description")
	if people:
		# (Godot's own tooltip goes away when the program loses or gets the keyboard's attention, and it should: another
		# window opening on this PC does that. Only when that happened meanwhile is it done again.)
		var up := false
		var gone := -1.0
		for again in 8:
			var focus0 := focus_n
			hover(Vector2(640, 300))
			await Kit.pause(g, 0.3)
			hover(people.get_global_rect().get_center())
			await Kit.pause(g, 2.5)
			up = tooltip_up()
			gone = -1.0
			for i in 20:
				await Kit.pause(g, 0.2)
				if not tooltip_up() and gone < 0:
					gone = 2.5 + i * 0.2
			if (up and gone < 0) or focus_n == focus0:
				break
			print("(another window took the attention meanwhile: once more)")
		ok(up, "top bar: the description shows after 2 seconds")
		ok(gone < 0, "top bar: it stays up while the mouse stays (gone at %.1fs)" % gone)
		hover(Vector2(640, 300))
		await Kit.wait_for(g, func(): return not tooltip_up(), 2.0)
		ok(not tooltip_up(), "top bar: moving away closes it")
	print("tooltip_qa: %s" % ("all passed" if fails == 0 else "%d failed" % fails))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit(1 if fails else 0)
