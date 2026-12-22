extends Node
## Base for quick tests. A new test:
##
##   extends "res://tests/kit.gd"
##   func _ready() -> void:
##       await start({"seed": 42}, 1)            # lobby settings, number of AIs
##       var v := unit("villager", 3, 3)         # near my start (dx, dy)
##       cmd({"t": "move", "ids": [v.id], "x": 40, "y": 40})
##       run(300)                                # 30 s of game time, through the real game loop
##       check(v.st == "idle", "villager arrived")
##       finish("my_test")
##
## Add it to ALL in tools/check.sh. g = the game node, s = the sim (the REAL one, also with multi_core
## on: see real() below), me = my player slot. `tools/check.sh mc my_test` runs it with multi_core on:
## a test must pass both ways. After an `await` use `await frame(g)` / `await pause(g, secs)`.

var passes := 0
var fails := 0
var main: Node
var g: Node
var s: Sim
var me := 0


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


## Starts a single-player match. settings: any lobby settings (seed, map, size, ...).
## The option multi_core is off, for this run only, unless MC=1 (tools/check.sh mc ...): then it stays as the
## settings / BD_SET say, the real game is stepped on its own thread and `s` is that one (see real() below).
func start(settings: Dictionary = {}, ai_count: int = 0) -> void:
	OS.set_environment("BD_TEST", "1")
	var mc_run := OS.get_environment("MC") == "1"
	if not mc_run:
		Settings.values["multi_core"] = false
	Settings.player_name = "Matt"
	main = load("res://scenes/main.tscn").instantiate()
	if own_pointer:
		make_stage(get_tree())
	(stage if own_pointer else get_tree().root).add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	Net.single_player("Matt")
	for i in ai_count:
		Net.add_ai()
	Net.set_setting("seed", 4242)
	for k in settings:
		Net.set_setting(k, settings[k])
	Net.start_game()
	await get_tree().process_frame
	g = main.game
	if not mc_run:
		g.multi_core_ok = false      # (and on this core)
	g.slice_steps = false        # (tests run the game by hand: a step is always done in one go)
	s = real(g)
	me = g.my_slot


# ---------------------------------------------------------------------------------------------
# A pointer of the test's own. There is one real mouse, someone may be using it, and several tests run side
# by side: moving it (warp_mouse) and hoping it stays goes wrong. A test about pointing plays the game on a
# stage instead: a picture of its own inside the window, which gets no events from the real mouse and whose
# mouse position is the last one the test gave it. Set own_pointer before start(), or call make_stage(get_tree())
# and add the main scene to it; then point() and click(). The game's viewport is `stage`, not get_viewport().
var own_pointer := false
static var stage: SubViewport


static func make_stage(tree: SceneTree) -> SubViewport:
	stage = SubViewport.new()
	stage.size = Vector2i(tree.root.get_visible_rect().size)
	stage.gui_embed_subwindows = true          # (tooltips and menus open on it too)
	stage.handle_input_locally = false
	stage.canvas_item_default_texture_filter = tree.root.canvas_item_default_texture_filter
	stage.snap_2d_transforms_to_pixel = tree.root.snap_2d_transforms_to_pixel
	stage.snap_2d_vertices_to_pixel = tree.root.snap_2d_vertices_to_pixel
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# (the game's look is set on the window and doesn't reach into a picture inside it)
	tree.node_added.connect(func(n: Node):
		if (n is Control or n is Window) and n.theme == null and stage.is_ancestor_of(n) \
				and not (n.get_parent() is Control or n.get_parent() is Window):
			n.theme = tree.root.theme)
	tree.root.add_child.call_deferred(stage)
	# (it begins in the middle: in the corner it would push the view along)
	stage.ready.connect(func():
		stage.notification(NOTIFICATION_VP_MOUSE_ENTER)
		point(Vector2(stage.size) / 2.0))
	return stage


## The test's pointer goes to p (on the stage).
static func point(p: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	stage.push_input(mm, true)


## Pressed and let go there, a frame apart.
static func click(p: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	point(p)
	for pressed in [true, false]:
		var c := InputEventMouseButton.new()
		c.button_index = button
		c.pressed = pressed
		c.position = p
		c.global_position = p
		stage.push_input(c, true)
		await stage.get_tree().process_frame


# ---------------------------------------------------------------------------------------------
# Both ways of running the game (multi_core off / on). Static: tests that don't extend the kit use
# them as  const Kit = preload("res://tests/kit.gd")  ->  Kit.real(g), await Kit.pause(g, 0.3) ...
#
# With multi_core on, g.sim is a COPY for drawing, replaced after every step: what a test writes
# into it is lost, and entity dictionaries taken from it go stale. The real game is real(g).
#   - WRITE (spawn_unit, apply_cmd, players[..].res, e["hp"] = ...) and read what must be current
#     through real(g) / ent(g, id). Its entity dictionaries stay the same ones from step to step.
#   - the real game may only be touched while no step is under way: real(g) waits for one. A step
#     can begin in any frame, so after EVERY await call real(g) again before touching it (pause()
#     and frame() below do that for you).
#   - what the player SEES (drawn positions, HUD, selection, fog) is g.sim: a write shows there
#     only after the next step (shown(g), or any pause()/frame(), waits for that).
# With multi_core off all of these are the plain g.sim and wait for nothing.

## True when the real game is being stepped on its own thread right now.
static func mc_on(game: Node) -> bool:
	return game != null and game.back != null


## The real game, safe to read and to change until the next await.
static func real(game: Node) -> Sim:
	if not _mc_said and mc_on(game):
		_mc_said = true
		print("(multi_core is on: this test is working on the real game, stepped on its own thread)")
	return game.authority()

static var _mc_said := false


## An entity of the real game by id, as it is now ({} when gone): instead of keeping a dictionary
## read from g.sim across steps.
static func ent(game: Node, id: int) -> Dictionary:
	return game.authority().ents.get(id, {})


## Multi-core: the step under way is taken over by the copy for drawing and no new one is begun, so
## g.sim and real(g) show the same moment. (Off: nothing to do.)
static func settle(game: Node) -> void:
	if not mc_on(game):
		return
	game.authority()
	if game._job >= 0:
		var a: float = game.acc
		game.acc = -1.0              # (no time owed: the frame below only takes the step over)
		game._process(0.0)
		game.acc = a


## n more steps, made right now by hand (no frames go by), in either mode; then settle().
## Returns how many were made (fewer than n only if the game is paused or over-long).
static func step(game: Node, n: int = 1) -> int:
	var r: Sim = game.authority()
	var from: int = r.tick
	var guard := n * 6 + 30
	while r.tick < from + n and guard > 0:
		game._process(0.1)
		r = game.authority()
		guard -= 1
	settle(game)
	return r.tick - from


## Multi-core: waits until what the test just wrote into the real game is in the copy for drawing
## (one step later). Off: returns at once. Gives up after 3 s (a paused game makes no steps).
static func shown(game: Node) -> void:
	if not mc_on(game):
		return
	var to: int = game.authority().tick + 1
	var until := Time.get_ticks_msec() + 3000
	while mc_on(game) and game.sim.tick < to and Time.get_ticks_msec() < until and not game.is_paused():
		await game.get_tree().process_frame
	game.authority()


## `await get_tree().create_timer(secs).timeout` for both modes: what the test wrote before it is
## on screen after it (multi-core: it waits for one more step if need be, unless the game is paused),
## and the real game is safe to touch again.
static func pause(game: Node, secs: float) -> void:
	var to := -1
	if mc_on(game):
		to = game.authority().tick + 1
	await (Engine.get_main_loop() as SceneTree).create_timer(secs).timeout
	await _after_wait(game, to)


## `await get_tree().process_frame` for both modes (see pause()).
static func frame(game: Node) -> void:
	var to := -1
	if mc_on(game):
		to = game.authority().tick + 1
	await (Engine.get_main_loop() as SceneTree).process_frame
	await _after_wait(game, to)


## Waits until cond() is true, at most `secs` of REAL time (a number of frames is no time at all on a fast PC and
## a long one on a slow one). Returns whether it came true: await it, then check() what was waited for as before.
## Waiting never makes a check weaker: what should NOT happen needs a pause of real time instead.
static func wait_for(game: Node, cond: Callable, secs: float = 8.0) -> bool:
	var until := Time.get_ticks_msec() + int(secs * 1000.0)
	while true:
		if game != null and is_instance_valid(game):
			game.authority()          # (multi-core: what cond reads of the real game may be read)
		if cond.call():
			return true
		if Time.get_ticks_msec() > until:
			return false
		await (Engine.get_main_loop() as SceneTree).process_frame
	return false


## Selects these and waits until the panel has been made for them, as they are now (the panel follows the
## game a few times a second, whatever the frame rate). The mouse must not rest on the panel's buttons, or
## it stands still: use own_pointer.
static func show_panel(game: Node, ids: Array) -> bool:
	await shown(game)              # (multi-core: the selection is of what is on screen)
	game.selected = ids.duplicate()
	game.hud._sig = ""
	var ok: bool = await wait_for(game, func(): return game.hud._sig != "")
	await frame(game)              # (the buttons of the one before are gone, the new ones laid out)
	return ok


## A picture for looking at, only when OUT=<folder> is given (that folder, made if need be): nothing is checked
## with it, and the paths of one machine don't exist on another.
static func save_shot(img: Image, name: String) -> void:
	var out := OS.get_environment("OUT")
	if out == "" or img == null:
		return
	DirAccess.make_dir_recursive_absolute(out)
	img.save_png(out.path_join(name + ".png"))


## The same of the whole screen, `frames` frames from now.
func picture(name: String, frames := 3) -> void:
	if OS.get_environment("OUT") == "":
		return
	for i in frames:
		await frame(g)
	save_shot((stage if own_pointer else get_tree().root).get_texture().get_image(), name)


static func _after_wait(game: Node, to: int) -> void:
	if game == null or not is_instance_valid(game):
		return
	if to >= 0:
		var until := Time.get_ticks_msec() + 3000
		while mc_on(game) and game.sim.tick < to and Time.get_ticks_msec() < until and not game.is_paused():
			await (Engine.get_main_loop() as SceneTree).process_frame
	game.authority()


## Runs n ticks through the real game loop (commands, AIs, sim, recording), checking the game's
## rules (scripts/sim/sim_checks.gd) after every frame: a broken rule is a FAIL naming the tick.
var checks := true
var _seen := {}


func run(n: int) -> void:
	s = real(g)
	var to: int = s.tick + n
	var guard := n * 4 + 20
	while s.tick < to and guard > 0:
		g._process(0.1)
		s = real(g)          # (multi-core: waits for the step this frame began)
		guard -= 1
		if checks:
			for v in SimChecks.run(s, s.tick % 50 == 0):
				var kind := RegEx.create_from_string("[0-9]+").sub(str(v).split(":")[0], "#", true)
				if not _seen.has(kind):
					_seen[kind] = true
					check(false, "rule broken at tick %d: %s" % [s.tick, v])
	settle(g)


## Multi-core: one step by hand, so that what the test just wrote is in g.sim (the HUD, the drawing).
## Off: nothing (there g.sim is the game itself).
func sync_view() -> void:
	if mc_on(g):
		run(1)


## A command as if this player clicked (goes through game.send like the UI does).
func cmd(c: Dictionary) -> void:
	g.send(c)


func start_tile() -> Vector2i:
	return s.start_tiles[me]


func unit(type: String, dx: int = 0, dy: int = 0, slot: int = -1) -> Dictionary:
	s = real(g)
	var st := start_tile()
	return s.spawn_unit(me if slot < 0 else slot, type, st.x + dx, st.y + dy)


## A finished (or not) building at the first free spot near my start.
func building(type: String, done: bool = true, slot: int = -1) -> Dictionary:
	s = real(g)
	var st := start_tile()
	var sz := int(Mods.data.buildings[type].get("size", 2))
	for r in range(2, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.area_free(st.x + dx - 1, st.y + dy - 1, sz + 2):
					return s.spawn_building(me if slot < 0 else slot, type, st.x + dx, st.y + dy, done)
	return {}


## Takes the trees, rocks and animals off these tiles.
func clear_land(x0: int, y0: int, x1: int, y1: int) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var e: Dictionary = s.ents.get(s.occ[s.idx(x, y)], {})
			if not e.is_empty() and e.k == "r":
				s.kill(e)


func give(res: Dictionary) -> void:
	s = real(g)
	for r in res:
		s.players[me].res[r] = int(res[r])


func finish(name: String) -> void:
	print("===== %s: %d passed, %d failed =====" % [name, passes, fails])
	get_tree().quit(1 if fails else 0)


# ---------------------------------------------------------------------------------------------
# For tests that step a Sim of their own, without start().

## A new Sim: player 0 (peer 1) and a computer player's side (peer -1) that nobody thinks for.
static func two_sides(seed_v: int, settings := {}) -> Sim:
	return Sim.new(Mods.data, [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"}], seed_v, settings)


static func sim_steps(sim: Sim, n: int) -> void:
	for i in n:
		sim.step()


static func units_of(sim: Sim, slot: int, type: String) -> Array:
	var out := []
	for id in sim.order:
		var e: Dictionary = sim.ents[id]
		if e.k == "u" and e.owner == slot and e.type == type:
			out.append(e)
	return out


## The first spot, in rings round `near`, where this player can place the building with `pad` free tiles all
## round it ((-1, -1): none).
static func find_spot(sim: Sim, slot: int, type: String, near: Vector2i, pad := 1, first_ring := 3) -> Vector2i:
	var n := int(sim.D.buildings[type].get("size", 1))
	for r in range(first_ring, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := near + Vector2i(dx, dy)
				if maxi(absi(dx), absi(dy)) == r and sim.can_place(slot, type, t.x, t.y) and sim.area_free(t.x - pad, t.y - pad, n + 2 * pad):
					return t
	return Vector2i(-1, -1)
