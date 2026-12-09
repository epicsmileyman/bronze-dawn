class_name Benchmark
extends CanvasLayer
## The benchmark (Settings > Benchmark on the title screen): plays mock games of growing size by itself
## and writes down everything needed to find what is slow on this computer.
##
## Each level is a single-player game with computer players, filled straight away with buildings,
## villagers at work and armies marching to the middle. It is watched from close up, at normal zoom,
## zoomed right out and while the view turns; then the game's own profiler times a few seconds of the
## simulation, and the now-and-then jobs (the top bar's counting, the fog) are timed one by one.
## The frame cap and vsync are off while it runs (put back after), so the numbers are what the PC can do.
##
## The report goes to user://benchmarks/ as text (the same text is shown at the end, with buttons to
## open the folder and copy it). tests/benchmark_qa runs a short one.

signal finished(report: String, path: String)

const LEVELS := [
	{"id": "small", "name": "Small", "players": 2, "size": "medium", "villagers": 150, "soldiers": 50, "buildings": 30},
	{"id": "medium", "name": "Medium", "players": 4, "size": "large", "villagers": 250, "soldiers": 150, "buildings": 60},
	{"id": "large", "name": "Large", "players": 8, "size": "huge", "villagers": 200, "soldiers": 100, "buildings": 60},
	{"id": "extreme", "name": "Extreme (population cap)", "players": 8, "size": "huge", "villagers": 600, "soldiers": 400, "buildings": 110},
]
const VIEWS := [["close up", 2.0, false], ["normal zoom", 1.0, false], ["zoomed out", 0.6, false], ["view turning", 1.0, true]]

var main: Node
var levels: Array = []
var seconds := 5.0            # watched this long in each view (tests use less)
var cancelled := false
var lines: PackedStringArray = []
var summary: Array = []       # [level name, view, avg fps, 1% low fps, game speed %]
var _label: Label
var _bar: ProgressBar
var _s: Sim


## `which`: a level id ("small", "medium", "large", "extreme"), or "all".
func _init(main_node: Node, which := "all", secs := 5.0) -> void:
	main = main_node
	seconds = secs
	for lv in LEVELS:
		if which == "all" or which == lv.id:
			levels.append(lv)
	layer = 120


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_style())
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.position.y = 70
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(460, 0)
	panel.add_child(v)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_color", UITheme.TEXT_LIGHT)
	v.add_child(_label)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(0, 14)
	_bar.show_percentage = false
	v.add_child(_bar)
	var hint := Label.new()
	hint.text = "Esc: stop the benchmark"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", UITheme.MUTED)
	v.add_child(hint)
	add_child(panel)
	run.call_deferred()


func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
		cancelled = true
		get_viewport().set_input_as_handled()


func _say(text: String, done: float) -> void:
	_label.text = "BENCHMARK\n" + text
	_bar.value = done * 100.0


func _out(line := "") -> void:
	lines.append(line)


func run() -> void:
	var t_start := Time.get_ticks_msec()
	# what the PC can do, not what the frame cap allows
	var was_fps := Engine.max_fps
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_header()
	for li in levels.size():
		if cancelled:
			break
		await _run_level(levels[li], li)
	# back to the title screen, everything as it was
	Engine.max_fps = was_fps
	Settings.apply()
	if main.game != null:
		main._back_to_menu()
	_out()
	_out("SUMMARY (frames a second: average / slowest 1%; game speed: 100% = keeping up)")
	for r in summary:
		_out("  %-26s %-13s %6.0f / %5.0f fps   game speed %3.0f%%" % r)
	if cancelled:
		_out("  (stopped early with Esc)")
	_out("Took %d s." % ((Time.get_ticks_msec() - t_start) / 1000))
	var text := "\n".join(lines)
	var dir := "user://benchmarks"
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var path := "%s/benchmark-%s.txt" % [dir, stamp]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(text)
		f.close()
	finished.emit(text, ProjectSettings.globalize_path(path))
	queue_free()


func _header() -> void:
	_out("BRONZE DAWN BENCHMARK   v%s   %s" % [Updater.current(), Time.get_datetime_string_from_system().replace("T", " ")])
	_out("System:   %s %s, %s" % [OS.get_name(), OS.get_version(), OS.get_distribution_name()])
	_out("CPU:      %s (%d threads)" % [OS.get_processor_name(), OS.get_processor_count()])
	_out("GPU:      %s (%s), driver %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(), " ".join(OS.get_video_adapter_driver_info())])
	_out("Renderer: %s, %s" % [str(ProjectSettings.get_setting("rendering/renderer/rendering_method")), RenderingServer.get_video_adapter_api_version()])
	var win := get_window()
	_out("Window:   %d x %d (screen %d x %d at %.0f Hz), mode %d, memory %d MB" % [win.size.x, win.size.y,
		DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y, DisplayServer.screen_get_refresh_rate(), win.mode,
		int(OS.get_memory_info().get("physical", 0) / 1048576)])
	var keys := ["quality", "detail_level", "shadow_quality", "fx_quality", "post_quality", "ground_style", "scenery", "pixel_filter",
		"view_rotation", "ui_scale", "ui_auto", "resolution", "window_mode", "vsync", "fps_cap", "game_speed"]
	var parts := []
	for k in keys:
		if Settings.values.has(k):
			parts.append("%s=%s" % [k, str(Settings.values[k])])
	_out("Settings: " + ", ".join(parts))
	_out("(The frame cap and vsync are off during the benchmark.)")


func _run_level(lv: Dictionary, li: int) -> void:
	var base := float(li) / levels.size()
	var span := 1.0 / levels.size()
	_say("%s: setting up..." % lv.name, base)
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	Net.single_player("Benchmark")
	for i in int(lv.players) - 1:
		Net.add_ai()
	Net.set_setting("size", lv.size)
	Net.set_setting("pop_limit", "1000")
	Net.set_setting("seed", 20261209)
	Net.set_setting("disasters", "off")
	Net.start_game()
	await get_tree().process_frame
	await get_tree().process_frame
	var g = main.game
	if g == null:
		_out("\n%s: the game did not start." % lv.name)
		return
	g.rec = null                  # (not a real match: nothing to record)
	_s = g.sim
	var t_start := Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	_populate(lv)
	var units := _s.active.filter(func(id): return _s.ents[id].k == "u").size()
	_out()
	_out("=== %s: %d players, %s map (%d x %d tiles), %d units, %d buildings, %d resources ===" % [lv.name, lv.players, lv.size, _s.N, _s.N,
		units, _s.active.size() - units, _s.order.size() - _s.active.size()])
	_out("  starting the game %d ms, filling it %d ms" % [t_start, Time.get_ticks_msec() - t0])
	var st: Vector2i = _s.start_tiles[g.my_slot]
	# let it settle: everyone finds their way, pictures load
	var settle := Time.get_ticks_msec()
	while Time.get_ticks_msec() - settle < int(minf(seconds, 3.0) * 1000) and not cancelled:
		g.cam.position = g.iso(st.x, st.y)
		await get_tree().process_frame
	for vi in VIEWS.size():
		if cancelled or not is_instance_valid(g):
			return
		var view: Array = VIEWS[vi]
		_say("%s: %s" % [lv.name, view[0]], base + span * (0.15 + 0.6 * vi / VIEWS.size()))
		await _measure(g, lv, view, st)
	if cancelled or not is_instance_valid(g):
		return
	g.set_view_angle(0.0)
	g.view_target = 0.0
	_say("%s: timing the game's own work" % lv.name, base + span * 0.8)
	await _profile_sim(g)
	_time_jobs(g)
	await get_tree().process_frame


## Fills the game: buildings round each player's start, villagers sent to gather, an army sent to the
## middle of the map. (Straight into the game's state: this is not a match anyone else is in.)
func _populate(lv: Dictionary) -> void:
	var kinds := ["house", "house", "house", "farm", "farm", "storehouse", "barracks", "archery_range", "house", "farm"]
	for p in _s.players:
		var st: Vector2i = _s.start_tiles[p.slot]
		for r in _s.resources():
			p.res[r] = 50000
		for k in int(lv.buildings):
			var bt: String = kinds[k % kinds.size()]
			if not Mods.data.buildings.has(bt):
				continue
			var sp := _free_spot(st, int(Mods.data.buildings[bt].get("size", 1)))
			if sp.x >= 0:
				_s.spawn_building(p.slot, bt, sp.x, sp.y, true)
		for k in int(lv.villagers):
			var t := _s.nearest_free(st + Vector2i(k % 25 - 12, k / 25 - 12), 30)
			var v := _s.spawn_unit(p.slot, "villager", t.x, t.y)
			var res := _s.nearest_resource(Vector2i(v.x, v.y), ["wood", "food", "clay", "metal", "wood"][k % 5], 40)
			if not res.is_empty():
				_s.apply_cmd(p.peer, {"t": "gather", "ids": [v.id], "tgt": res.id})
		var army := []
		for k in int(lv.soldiers):
			var t := _s.nearest_free(st + Vector2i(k % 20 + 8, k / 20 + 8), 30)
			army.append(_s.spawn_unit(p.slot, ["spearman", "archer", "axeman", "slinger"][k % 4], t.x, t.y).id)
		_s.apply_cmd(p.peer, {"t": "move", "ids": army, "x": _s.N / 2, "y": _s.N / 2})
	_s._update_pop()


func _free_spot(near: Vector2i, n: int) -> Vector2i:
	for r in range(2, 60):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if _s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return Vector2i(near.x + dx, near.y + dy)
	return Vector2i(-1, -1)


## Watches the game in one view for `seconds`: every frame's length, what each part of a frame cost
## (the game's own per-part timers), draw calls, and whether the game kept up.
func _measure(g, lv: Dictionary, view: Array, st: Vector2i) -> void:
	g.set_view_angle(0.0)
	g.view_target = 0.0
	g.zoom_level = view[1]
	g._apply_zoom()
	for i in 6:
		g.cam.position = g.iso(st.x, st.y)
		await get_tree().process_frame
	g.perf_us.clear()
	var frames := PackedFloat32Array()
	var slice_worst := 0
	var cost_sum := 0.0
	var draws := 0
	var prims := 0
	var tick0: int = _s.tick
	var angle := 0.0
	var before := {}              # the per-part timers before this frame (to see what the slowest frame was made of)
	var worst_ms := 0.0
	var worst_parts := {}
	var t_begin := Time.get_ticks_usec()
	var last := t_begin
	var limit := int(seconds * 1000000)
	while last - t_begin < limit and not cancelled:
		if view[2]:
			# (a steady turn, about a quarter circle every two seconds)
			angle = 0.8 * (last - t_begin) / 1000000.0
			g.view_target = angle
			g.set_view_angle(angle)
		g.cam.position = g.iso(st.x, st.y)
		await get_tree().process_frame
		if not is_instance_valid(g):
			return
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		frames.append(ms)
		last = now
		if ms > worst_ms:
			worst_ms = ms
			worst_parts = {}
			for k in g.perf_us:
				worst_parts[k] = int(g.perf_us[k]) - int(before.get(k, 0))
		before = g.perf_us.duplicate()
		slice_worst = maxi(slice_worst, int(g._slice_last))
		cost_sum += g._step_cost
		draws = maxi(draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		prims = maxi(prims, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
	var n := frames.size()
	if n == 0:
		return
	var total_s := (last - t_begin) / 1000000.0
	var sorted := frames.duplicate()
	sorted.sort()
	var avg_ms := total_s * 1000.0 / n
	var p99: float = sorted[mini(n - 1, n * 99 / 100)]
	var steps: int = _s.tick - tick0
	var speed := 100.0 * steps / maxf(1.0, total_s * Sim.TPS * float(Settings.get_v("game_speed")))
	summary.append([lv.name, view[0], 1000.0 / avg_ms, 1000.0 / maxf(p99, 0.001), minf(speed, 100.0)])
	_out("  -- %s (zoom %.1f): %d frames in %.1f s" % [view[0], view[1], n, total_s])
	_out("     fps %.1f average   frame ms: average %.2f, median %.2f, 95%% %.2f, 99%% %.2f, worst %.2f" % [
		1000.0 / avg_ms, avg_ms, sorted[n / 2], sorted[mini(n - 1, n * 95 / 100)], p99, sorted[n - 1]])
	_out("     game: %d steps (%.0f%% of full speed), a step costs %.1f ms, most step work in one frame %.1f ms" % [
		steps, speed, cost_sum / n / 1000.0, slice_worst / 1000.0])
	_out("     draw calls %d, primitives %d, objects %d, nodes %d, memory %.0f MB, video memory %.0f MB" % [draws, prims,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	var keys: Array = g.perf_us.keys()
	keys.sort_custom(func(a, b): return g.perf_us[a] > g.perf_us[b])
	var parts := []
	for k in keys:
		parts.append("%s %.2f" % [k, g.perf_us[k] / 1000.0 / n])
	_out("     script ms per frame: " + ", ".join(parts))
	var wkeys: Array = worst_parts.keys()
	wkeys.sort_custom(func(a, b): return worst_parts[a] > worst_parts[b])
	parts = []
	for k in wkeys.slice(0, 8):
		parts.append("%s %.2f" % [k, worst_parts[k] / 1000.0])
	_out("     the slowest frame (%.2f ms) spent: %s" % [worst_ms, ", ".join(parts)])


## A few seconds with the game's profiler on: where a step's time goes, by kind of work.
func _profile_sim(g) -> void:
	_s.prof.clear()
	_s.profiling = true
	var tick0: int = _s.tick
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(minf(seconds, 4.0) * 1000) and not cancelled:
		await get_tree().process_frame
		if not is_instance_valid(g):
			return
	_s.profiling = false
	var steps: int = maxi(1, _s.tick - tick0)
	var units := _s.active.filter(func(id): return _s.ents[id].k == "u").size()
	_out("  -- the game's own work: %d steps profiled, %d units alive" % [steps, units])
	var keys: Array = _s.prof.keys()
	keys.sort_custom(func(a, b): return _s.prof[a][0] > _s.prof[b][0])
	for k in keys:
		var v: Array = _s.prof[k]
		_out("     %-16s %7.2f ms a step   %8.1f calls a step   %6.1f us each   slowest %6.1f ms" % [k, v[0] / 1000.0 / steps, float(v[1]) / steps,
			float(v[0]) / maxi(1, v[1]), v[2] / 1000.0])
	_s.prof.clear()


## The jobs that run now and then (each is a pause in the frame it lands on), timed one by one.
func _time_jobs(g) -> void:
	var hud = g.hud
	var p: Dictionary = _s.players[g.my_slot]
	var jobs := {
		"top bar: counting people": func(): hud._census(_s),
		"top bar: food": func(): hud._update_food(_s, p),
		"top bar: tips": func(): hud._update_res_tips(_s, p),
		"fog of war": func(): g.vision._t = 1.0; g.vision.update(0.0),
		"cursor": func(): g._update_cursor(),
		"sync checksum": func(): _s.checksum(),
	}
	var parts := []
	for name in jobs:
		var best := 1 << 60
		for k in 3:
			var a := Time.get_ticks_usec()
			jobs[name].call()
			best = mini(best, Time.get_ticks_usec() - a)
		parts.append("%s %.2f ms" % [name, best / 1000.0])
	_out("  -- now-and-then jobs: " + ", ".join(parts))
