extends Node
## Slow frames on first use: a filled game (LEVEL=medium, as the benchmark's), and every kind of view shown
## twice: the first time (shaders compiled, pictures read, meshes made on the spot) against the second. With
## an empty settings folder and shader caches, as on a new install (the warm-up at game start must have
## done all of it already: scripts/game/warm_up.gd; BD_WARM=0 leaves it out):
##   rm -rf /tmp/ff; XDG_DATA_HOME=/tmp/ff/d XDG_CACHE_HOME=/tmp/ff/c MESA_SHADER_CACHE_DIR=/tmp/ff/m \
##     xvfb-run godot --path . --resolution 640x360 res://tests/perf/first_frames.tscn
const FRAMES := 40
var g


func _wait(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _view(what: String, zoom: float, per_frame := Callable()) -> Array:
	g.zoom_level = zoom
	g._apply_zoom()
	var ms := []
	var parts := {}
	var worst := 0.0
	for i in FRAMES:
		var before: Dictionary = g.perf_us.duplicate()
		var a := Time.get_ticks_usec()
		if per_frame.is_valid():
			per_frame.call(i)
		await get_tree().process_frame
		var d := (Time.get_ticks_usec() - a) / 1000.0
		ms.append(d)
		if d > worst:
			worst = d
			parts = {}
			for k in g.perf_us:
				var u: int = g.perf_us[k] - before.get(k, 0)
				if u > 3000:
					parts[k] = u / 1000
	var s := ms.duplicate()
	s.sort()
	return [s[FRAMES - 1], s[FRAMES - 3], s[FRAMES / 2], ms.find(s[FRAMES - 1]), parts, what]


func _season(id: String) -> void:
	var real: Sim = g.authority()
	var order: Array = Mods.data.game.seasons.get("order", [])
	real.season_shift = posmod(order.find(id) - (real.tick / real.season_ticks), maxi(1, order.size()))


func _ready() -> void:
	Settings.load_settings()
	Settings.values["fps_cap"] = 5
	Settings.values["multi_core"] = false
	Settings.apply()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _wait(5)
	Net.single_player("Perf")
	for i in 3:
		Net.add_ai()
	Net.set_setting("size", "medium")
	Net.set_setting("pop_limit", "1000")
	Net.set_setting("seed", 20261209)
	Net.set_setting("disasters", "off")
	Net.set_setting("bench", OS.get_environment("LEVEL") if OS.get_environment("LEVEL") != "" else "medium")
	var t0 := Time.get_ticks_msec()
	Net.start_game()
	g = main.game
	print("game made in %d ms" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	while g.get("warming") != null and g.warming:
		await get_tree().process_frame
	print("warm-up %d ms" % (Time.get_ticks_msec() - t0))
	g.paused = OS.get_environment("PAUSED") != "0"
	var mine: Array = g.sim.active.filter(func(id): return g.sim.ents[id].k == "u" and g.sim.ents[id].owner == g.my_slot)
	var house: Array = g.sim.active.filter(func(id): return g.sim.ents[id].k == "b" and g.sim.ents[id].owner == g.my_slot)
	var turn := func(i): g.view_target = 0.05 * i; g.set_view_angle(0.05 * i)
	var steps := [["close", 2.0, null, null], ["normal", 1.0, null, null], ["zoomed out", 0.6, null, null],
		["turning", 1.0, null, turn],
		["units selected", 1.0, func(): g.set_view_angle(0.0); g.view_target = 0.0; g.selected = mine.slice(0, 60), null],
		["building selected", 1.0, func(): g.selected = house.slice(0, 1), null],
		["placing", 1.0, func(): g.selected = []; g.placing = "house", null],
		["hurt", 2.0, func(): g.placing = ""; for id in mine.slice(0, 40): g.authority().ents[id].hp -= 1; for i in 5: g._spawn_blood(g.cam.position, 6); g._spawn_sparks(g.cam.position, 6, Color.WHITE), null],
		["autumn", 1.0, func(): _season("autumn"), null], ["winter", 1.0, func(): _season("winter"), null],
		["spring", 1.0, func(): _season("spring"), null]]
	var res := [[], []]
	for pass_i in 2:
		for st in steps:
			if st[2] != null:
				st[2].call()
			res[pass_i].append(await _view(st[0], st[1], st[3] if st[3] != null else Callable()))
	print("%-18s %28s   %28s" % ["", "first: worst, 3rd, median", "second"])
	var extra := 0.0
	for i in steps.size():
		var a: Array = res[0][i]
		var b: Array = res[1][i]
		extra += maxf(0.0, a[0] - b[0])
		print("%-18s %8.0f %8.0f %8.0f ms   %8.0f %8.0f %8.0f ms   (frame %d: %s)" % [steps[i][0], a[0], a[1], a[2], b[0], b[1], b[2], a[3], a[4]])
	print("FIRST FRAMES: the worst frames together %.0f ms longer the first time" % extra)
	get_tree().quit()
