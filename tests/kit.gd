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
## Add it to ALL in tools/check.sh. g = the game node, s = the sim, me = my player slot.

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
func start(settings: Dictionary = {}, ai_count: int = 0) -> void:
	OS.set_environment("BD_TEST", "1")
	# (kit tests step the game by hand on this core. A run with BD_SET=multi_core=true would have the
	# game go over to two cores in its first frame, before multi_core_ok below is set, and `s` would then
	# be the copy for drawing: so the option itself is off here, for this run only)
	Settings.values["multi_core"] = false
	Settings.player_name = "Matt"
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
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
	g.multi_core_ok = false      # (and on this core)
	g.slice_steps = false        # (tests run the game by hand: a step is always done in one go)
	s = g.sim
	me = g.my_slot


## Runs n ticks through the real game loop (commands, AIs, sim, recording), checking the game's
## rules (scripts/sim/sim_checks.gd) after every frame: a broken rule is a FAIL naming the tick.
var checks := true
var _seen := {}


func run(n: int) -> void:
	var to: int = s.tick + n
	var guard := n * 4 + 20
	while s.tick < to and guard > 0:
		g._process(0.1)
		guard -= 1
		if checks:
			for v in SimChecks.run(s, s.tick % 50 == 0):
				var kind := RegEx.create_from_string("[0-9]+").sub(str(v).split(":")[0], "#", true)
				if not _seen.has(kind):
					_seen[kind] = true
					check(false, "rule broken at tick %d: %s" % [s.tick, v])


## A command as if this player clicked (goes through game.send like the UI does).
func cmd(c: Dictionary) -> void:
	g.send(c)


func start_tile() -> Vector2i:
	return s.start_tiles[me]


func unit(type: String, dx: int = 0, dy: int = 0, slot: int = -1) -> Dictionary:
	var st := start_tile()
	return s.spawn_unit(me if slot < 0 else slot, type, st.x + dx, st.y + dy)


## A finished (or not) building at the first free spot near my start.
func building(type: String, done: bool = true, slot: int = -1) -> Dictionary:
	var st := start_tile()
	var sz := int(Mods.data.buildings[type].get("size", 2))
	for r in range(2, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.area_free(st.x + dx - 1, st.y + dy - 1, sz + 2):
					return s.spawn_building(me if slot < 0 else slot, type, st.x + dx, st.y + dy, done)
	return {}


func give(res: Dictionary) -> void:
	for r in res:
		s.players[me].res[r] = int(res[r])


func finish(name: String) -> void:
	print("===== %s: %d passed, %d failed =====" % [name, passes, fails])
	get_tree().quit(1 if fails else 0)
