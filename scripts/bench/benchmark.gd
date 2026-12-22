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
## A Full run adds, on one more game (the Large level, or the level picked): the camera moving across
## the map, the full-screen map open, each graphics setting tried at every value, a battle in the middle
## of the map, a winter storm, and a two-computer game (this PC hosting, with a second copy of the game
## joined to it in the background). Every view also notes where a frame's time went (game code, drawing
## on the CPU, the graphics card) and lists its stutters. The report ends by comparing with the last run.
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
const VIEWS := [
	{"name": "close up", "zoom": 2.0}, {"name": "normal zoom", "zoom": 1.0}, {"name": "zoomed out", "zoom": 0.6},
	{"name": "view turning", "zoom": 1.0, "turn": true}]
## The settings a Full run tries one at a time (everything else as the player has it).
const SWEEP := [["shadow_quality", [0, 1, 2, 3]], ["fx_quality", [0, 1, 2, 3]], ["detail_level", [0, 1, 2]], ["post_quality", [0, 1, 2, 3]]]
const BATTLE_EACH := 150      # soldiers each player gets in the middle of the map for the battle
const STUTTER_MS := 25.0      # a frame this long (and twice the usual one) is a stutter

var main: Node
var levels: Array = []
var seconds := 5.0            # watched this long in each view (tests use less)
var full := false             # the extra scenes too
var extra_level := {}         # the level the extra scenes are played on
var _steps_total := 1
var _steps_done := 0
var cancelled := false
var lines: PackedStringArray = []
var summary: Array = []       # [level name, view, avg fps, 1% low fps, game speed %]
var sysmon := SysMon.new()    # the computer's own load while this runs (processor, graphics card, memory, disk)
var _label: Label
var _bar: ProgressBar
## The game being watched, as drawn. With multi-core on that is the copy for drawing, a new one
## whenever it is switched on: so it is asked for each time, never kept. (To change the game, or read
## what only the real one has, the profiler's figures: g.authority().)
var _s_fixed: Sim = null          # (the tests set this: a game stepped by hand)
var _s: Sim:
	get:
		if _s_fixed != null:
			return _s_fixed
		return main.game.sim if main != null and main.game != null else null
	set(v):
		_s_fixed = v


## A folder to save a half-size picture of each view into as it is measured (--bench-shots=<folder>),
## for checking by eye what a setting drew on this PC. Empty: no pictures.
static var shots_dir := ""
static var front := true       # the window is kept on top and focused for the whole run (an unfocused window is shown late by Windows: 40 stutters a view instead of 3 on the player's PC); --bench-back turns it off


## `which`: a level id ("small", "medium", "large", "extreme"), or "all". `full_run`: the extra scenes too.
func _init(main_node: Node, which := "all", full_run := false, secs := 5.0) -> void:
	main = main_node
	seconds = secs
	full = full_run
	for lv in LEVELS:
		if which == "all" or which == lv.id:
			levels.append(lv)
	extra_level = level_of("large" if which == "all" else which)
	_steps_total = levels.size() + (2 if full else 0)
	layer = 120


static func level_of(id: String) -> Dictionary:
	for lv in LEVELS:
		if lv.id == id:
			return lv
	return {}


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
	# clicks on the window go nowhere while it runs (the game's menu button, the pause button...: a game
	# paused by a stray click made no steps for the rest of that level); Esc still stops it (_input)
	var block := CanvasLayer.new()
	block.layer = 120
	var wall := Control.new()
	wall.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wall.mouse_filter = Control.MOUSE_FILTER_STOP
	block.add_child(wall)
	add_child(block)
	run.call_deferred()


func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
		cancelled = true
		get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	sysmon.stop()        # (whatever ends the benchmark, the readings script goes with it)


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
	Settings.benchmarking = true       # (and it stays off if the window loses focus: no 10 fps background cap)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_header()
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	for li in levels.size():
		if cancelled:
			break
		await _run_level(levels[li])
		_steps_done += 1
	if full and not cancelled and not extra_level.is_empty():
		await _run_extras(extra_level)
		_steps_done += 1
		if not cancelled:
			await _run_multiplayer(extra_level)
		_steps_done += 1
	RenderingServer.viewport_set_measure_render_time(rid, false)
	var whole := sysmon.overall()
	sysmon.stop()
	# back to the title screen, everything as it was
	Settings.benchmarking = false
	if front:
		get_window().always_on_top = false
	Engine.max_fps = was_fps
	Settings.apply()
	if main.game != null:
		main._back_to_menu()
	_out()
	_out("SUMMARY (frames a second: average / slowest 1%; game speed: 100% = keeping up)")
	for r in summary:
		_out("  %-26s %-22s %6.0f / %5.0f fps   game speed %3.0f%%" % r)
	if cancelled:
		_out("  (stopped early with Esc)")
	_system_summary(whole)
	_compare_with_last()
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
	var keys := ["multi_core", "quality", "detail_level", "shadow_quality", "fx_quality", "post_quality", "ground_style", "scenery", "pixel_filter",
		"view_rotation", "ui_scale", "ui_auto", "resolution", "window_mode", "vsync", "fps_cap", "game_speed",
		"view_threads", "gpu_units", "gpu_statics"]
	var parts := []
	for k in keys:
		if Settings.values.has(k):
			parts.append("%s=%s" % [k, str(Settings.values[k])])
	_out("Settings: " + ", ".join(parts))
	_settings_line = ", ".join(parts)
	_out("Run:      %s, %.0f s a view" % ["Full (with the extra scenes)" if full else "Quick", seconds])
	_out("Multi-core: %s" % ("ON (the game steps on a second processor core)" if Settings.get_v("multi_core") else "off"))
	_out("Native:   %s" % native_line())
	for line in sysmon.facts():
		_out(line)
	_out("Storage:  " + _storage_line())
	if sysmon.start():
		_out("(The computer's own load is read about once a second while this runs: the 'system' lines.)")
	else:
		_out("(No system readings: %s.)" % sysmon.why)
	_out("(The frame cap, the background cap and vsync are off during the benchmark.)")


func _progress(part: float) -> float:
	return (_steps_done + part) / _steps_total


## Which simulation this PC runs: the native (Rust) library and the systems in it that a game made now
## would use (as Sim._nat_load picks them), or the GDScript sim, and why.
static func native_line() -> String:
	var want := Sim.nat_want if Sim.nat_want != "" else OS.get_environment("BD_NATIVE")
	if want == "off" or want == "0":
		return "off (BD_NATIVE=off): the GDScript sim"
	if not ClassDB.class_exists(&"BdCore"):
		return "NOT LOADED (no native library beside the game): the GDScript sim, slower"
	var core = ClassDB.instantiate(&"BdCore")
	if core == null or int(core.abi()) != Sim.NAT_ABI:
		return "NOT LOADED (the native library is from another version of the game): the GDScript sim, slower"
	var must := want.ends_with("!")
	want = want.trim_suffix("!")
	var by_name := want != "" and want != "all" and want != "1"
	var names: PackedStringArray = want.split(",", false)
	var on: Array = []
	for sys in Sim.NAT_SYSTEMS:
		if by_name and not sys in names:
			continue
		if not by_name and not must and sys in Sim.NAT_DEFAULT_OFF:
			continue
		if ClassDB.class_exists(StringName(Sim.NAT_SYSTEMS[sys])):
			on.append(sys)
	var loop := (Sim.nat_loop_want if Sim.nat_loop_want != "" else OS.get_environment("BD_NATIVE_LOOP")) != "0"
	return "loaded (Rust), systems: %s; the step's loop %s%s" % [", ".join(on), "native" if loop else "in GDScript (BD_NATIVE_LOOP=0)",
		"" if want == "" else " (BD_NATIVE=%s)" % (want + ("!" if must else ""))]


## Starts a mock game of this level (filled as it starts: see fill()). Returns the game, or null.
func _start(lv: Dictionary, title: String, online := false):
	_say("%s: setting up..." % title, _progress(0.0))
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	var ms0 := SysMon.now_ms()
	if not online:
		Net.single_player("Benchmark")
	for i in int(lv.players) - Net.players.size():
		Net.add_ai()
	Net.set_setting("size", lv.size)
	Net.set_setting("pop_limit", "1000")
	Net.set_setting("seed", 20261209)
	Net.set_setting("disasters", "off")
	Net.set_setting("bench", lv.id)
	Net.start_game()
	await get_tree().process_frame
	await get_tree().process_frame
	var g = main.game
	if g == null:
		_out("\n%s: the game did not start." % title)
		return null
	var units := _s.active.filter(func(id): return _s.ents[id].k == "u").size()
	_out()
	_out("=== %s: %d players, %s map (%d x %d tiles), %d units, %d buildings, %d resources ===" % [title, lv.players, lv.size, _s.N, _s.N,
		units, _s.active.size() - units, _s.order.size() - _s.active.size()])
	_out("  starting and filling the game %d ms" % (Time.get_ticks_msec() - t0))
	for line in SysMon.describe(sysmon.window(ms0, SysMon.now_ms()), OS.get_processor_count()):
		_out("     system while starting: " + line)
	var st: Vector2i = _s.start_tiles[g.my_slot]
	# let it settle: everyone finds their way, pictures load
	while is_instance_valid(g) and g.warming and not cancelled:      # (behind its cover: scripts/game/warm_up.gd)
		await get_tree().process_frame
	if not is_instance_valid(g):
		return null
	var settle := Time.get_ticks_msec()
	while Time.get_ticks_msec() - settle < int(minf(seconds, 3.0) * 1000) and not cancelled:
		g.cam.position = g.iso(st.x, st.y)
		await get_tree().process_frame
		if not is_instance_valid(g):
			return null
	return g


func _run_level(lv: Dictionary) -> void:
	var g = await _start(lv, lv.name)
	if g == null:
		return
	var st := Vector2(_s.start_tiles[g.my_slot])
	for vi in VIEWS.size():
		if cancelled or not is_instance_valid(g):
			return
		var view: Dictionary = VIEWS[vi].duplicate()
		view.at = st
		_say("%s: %s" % [lv.name, view.name], _progress(0.15 + 0.6 * vi / VIEWS.size()))
		await _measure(g, lv.name, view)
	if cancelled or not is_instance_valid(g):
		return
	g.set_view_angle(0.0)
	g.view_target = 0.0
	_say("%s: timing the game's own work" % lv.name, _progress(0.8))
	await _profile_sim(g, "the game's own work")
	_time_jobs(g)
	await get_tree().process_frame


## The extra scenes of a Full run, all in one more game of this level.
func _run_extras(lv: Dictionary) -> void:
	var title := "Extra scenes (%s)" % lv.name
	var g = await _start(lv, title)
	if g == null:
		return
	var st := Vector2(_s.start_tiles[g.my_slot])
	var mid := Vector2(_s.N / 2.0, _s.N / 2.0)
	# the camera moving across the map (new ground and scenery coming into view all the time)
	_say("%s: moving across the map" % title, _progress(0.1))
	await _measure(g, "Extras", {"name": "moving across the map", "zoom": 1.0, "at": st, "pan": st + (mid - st).limit_length(70.0)})
	if cancelled or not is_instance_valid(g):
		return
	# the full-screen map open
	_say("%s: the full map open" % title, _progress(0.2))
	g.hud.open_big_map()
	await _measure(g, "Extras", {"name": "full map open", "zoom": 1.0, "at": st})
	if not is_instance_valid(g):
		return
	g.hud.close_big_map()
	# each graphics setting at every value
	if not cancelled:
		await _sweep(g, st, title)
	if cancelled or not is_instance_valid(g):
		return
	# a battle: every player's soldiers meet in the middle of the map
	_say("%s: a battle" % title, _progress(0.6))
	var n_fighters := _start_battle(g.authority())
	var t0 := Time.get_ticks_msec()
	while _fighting() < n_fighters / 6 and Time.get_ticks_msec() - t0 < 8000 and not cancelled:      # (let them close in)
		g.cam.position = g.iso(mid.x, mid.y)
		await get_tree().process_frame
		if not is_instance_valid(g):
			return
	_out("  -- a battle: %d soldiers put in the middle of the map, %d fighting when watched" % [n_fighters, _fighting()])
	await _measure(g, "Extras", {"name": "battle", "zoom": 1.0, "at": mid})
	if cancelled or not is_instance_valid(g):
		return
	await _measure(g, "Extras", {"name": "battle, zoomed out", "zoom": 0.6, "at": mid})
	if cancelled or not is_instance_valid(g):
		return
	_say("%s: timing the battle's work" % title, _progress(0.75))
	await _profile_sim(g, "the game's own work in the battle (%d fighting)" % _fighting())
	if cancelled or not is_instance_valid(g):
		return
	# winter, with a storm
	if _s.season_ticks > 0 and Mods.data.game.get("disasters", {}).get("list", {}).has("winter"):
		_say("%s: a winter storm" % title, _progress(0.85))
		var order_s: Array = Mods.data.game.seasons.get("order", [])
		var real: Sim = g.authority()
		real.season_shift = posmod(order_s.find("winter") - (real.tick / real.season_ticks), maxi(1, order_s.size()))
		real.force_disaster("winter")
		t0 = Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 1500 and not cancelled:      # (the storm rolls in)
			g.cam.position = g.iso(st.x, st.y)
			await get_tree().process_frame
		_out("  -- winter: season %s, storm %s" % [_s.season(), str(_s.disaster.get("id", "none")) if not _s.disaster.is_empty() else "none"])
		await _measure(g, "Extras", {"name": "winter storm", "zoom": 1.0, "at": st})
		if cancelled or not is_instance_valid(g):
			return
		await _profile_sim(g, "the game's own work in winter")
	else:
		_out("  -- winter: seasons (or winter storms) are off in this game's rules: skipped")
	await get_tree().process_frame


## Soldiers for everyone in the middle of the map, each army on its own side of it. Returns how many.
func _start_battle(s: Sim = null) -> int:
	if s == null:
		s = _s
	var mid := Vector2i(s.N / 2, s.N / 2)
	var n := 0
	for p in s.players:
		# (standing, not marching: soldiers on the march walk past the enemy; standing ones go for
		# whoever comes in sight, and here that is everyone)
		var dir := (Vector2(s.start_tiles[p.slot]) - Vector2(mid)).normalized()
		var at := mid + Vector2i(dir * 5.0)
		for k in BATTLE_EACH:
			var t := s.nearest_free(at + Vector2i(k % 12 - 6, k / 12 - 6), 30)
			s.spawn_unit(p.slot, ["spearman", "archer", "axeman", "slinger"][k % 4], t.x, t.y)
			n += 1
	s._update_pop()
	return n


func _fighting() -> int:
	var n := 0
	for id in _s.active:
		var e: Dictionary = _s.ents[id]
		if e.k == "u" and e.st == "attack":
			n += 1
	return n


## Each graphics setting tried at every value (the others as the player has them), at normal zoom.
func _sweep(g, st: Vector2, title: String) -> void:
	_out("  -- graphics settings, one at a time (frames a second / script ms a frame; * = your setting):")
	var secs := clampf(seconds * 0.4, 0.3, 2.0)
	var k_n := 0
	for item in SWEEP:
		var key: String = item[0]
		var mine = Settings.values.get(key)
		var parts := []
		for val in item[1]:
			if cancelled or not is_instance_valid(g):
				break
			_say("%s: %s = %d" % [title, key, val], _progress(0.3 + 0.3 * k_n / SWEEP.size()))
			Settings.values[key] = val
			Settings.changed.emit()
			var r: Dictionary = await _measure(g, "", {"name": key, "zoom": 1.0, "at": st, "quiet": true, "secs": secs})
			if r.is_empty():
				break
			parts.append("%d%s: %.0f fps / %.1f ms" % [val, "*" if val == mine else "", r.fps, r.script_ms])
		Settings.values[key] = mine
		Settings.changed.emit()
		_out("     %-15s %s" % [key, "    ".join(parts)])
		k_n += 1


## A two-computer game: this PC hosts, and a second copy of the game (no window) joins it from this
## same PC. Shows what playing online adds: waiting for the other side's orders, and the sync checks.
func _run_multiplayer(lv: Dictionary) -> void:
	var title := "Two-computer game (%s)" % lv.name
	_say("%s: starting a second copy of the game..." % title, _progress(0.0))
	if main.game != null:
		main._back_to_menu()
	await get_tree().process_frame
	var was := Net.lan_only
	Net.lan_only = true
	var err := Net.host("Benchmark")
	Net.lan_only = was
	if err != OK:
		_out("\n%s: skipped, could not open the game's port (is another copy hosting?)." % title)
		return
	var args := PackedStringArray(["--headless"])
	if not OS.has_feature("template"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--", "--bench-client"])
	var pid := OS.create_process(OS.get_executable_path(), args)
	var t0 := Time.get_ticks_msec()
	while Net.players.size() < 2 and Time.get_ticks_msec() - t0 < 30000 and not cancelled:
		await get_tree().process_frame
	if Net.players.size() < 2:
		_out("\n%s: skipped, the second copy did not join within 30 s." % title)
		_stop_client(pid)
		return
	var joined := Time.get_ticks_msec() - t0
	var g = await _start(lv, title, true)
	if g != null and not cancelled:
		_out("  the second copy joined after %d ms" % joined)
		var st := Vector2(_s.start_tiles[g.my_slot])
		_say("%s: playing" % title, _progress(0.5))
		await _measure(g, "Two computers", {"name": "normal zoom", "zoom": 1.0, "at": st, "net": true})
		# the two copies compare notes every 50 steps: play on until they have, at least once
		t0 = Time.get_ticks_msec()
		while is_instance_valid(g) and _sync_checks(g) < 1 and not g.desync and Time.get_ticks_msec() - t0 < 20000 and not cancelled:
			await get_tree().process_frame
		if is_instance_valid(g):
			_out("     in sync with the second copy: %s (compared %d times, up to step %d), orders take effect %d steps after they are given" % [
				"NO: a desync report was saved" if g.desync else "yes", _sync_checks(g), _s.tick, int(g.delay)])
	if main.game != null:
		main._back_to_menu()          # (leaves the lobby: the second copy closes itself)
	await get_tree().create_timer(0.5).timeout
	_stop_client(pid)


## How many times this copy and the other have compared their games so far.
func _sync_checks(g) -> int:
	var n := 0
	for k in g.their_sums:
		if g.my_sums.has(k[1]):
			n += 1
	return n


func _stop_client(pid: int) -> void:
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)


## Fills a game just started: buildings round each player's start, villagers sent to gather, an army
## sent to the middle of the map. Called as the game starts (main.gd), on every computer in it, so in a
## two-computer game both sides hold the same thing.
static func fill(s: Sim, level_id: String) -> void:
	var lv := level_of(level_id)
	if lv.is_empty():
		return
	var kinds := ["house", "house", "house", "farm", "farm", "storehouse", "barracks", "archery_range", "house", "farm"]
	for p in s.players:
		var st: Vector2i = s.start_tiles[p.slot]
		for r in s.resources():
			p.res[r] = 50000
		for k in int(lv.buildings):
			var bt: String = kinds[k % kinds.size()]
			if not Mods.data.buildings.has(bt):
				continue
			var sp := _free_spot(s, st, int(Mods.data.buildings[bt].get("size", 1)))
			if sp.x >= 0:
				s.spawn_building(p.slot, bt, sp.x, sp.y, true)
		for k in int(lv.villagers):
			var t := s.nearest_free(st + Vector2i(k % 25 - 12, k / 25 - 12), 30)
			var v := s.spawn_unit(p.slot, "villager", t.x, t.y)
			var res := s.nearest_resource(Vector2i(v.x, v.y), ["wood", "food", "clay", "metal", "wood"][k % 5], 40)
			if not res.is_empty():
				s.apply_cmd(p.peer, {"t": "gather", "ids": [v.id], "tgt": res.id})
		var army := []
		for k in int(lv.soldiers):
			var t := s.nearest_free(st + Vector2i(k % 20 + 8, k / 20 + 8), 30)
			army.append(s.spawn_unit(p.slot, ["spearman", "archer", "axeman", "slinger"][k % 4], t.x, t.y).id)
		s.apply_cmd(p.peer, {"t": "move", "ids": army, "x": s.N / 2, "y": s.N / 2})
	s._update_pop()


static func _free_spot(s: Sim, near: Vector2i, n: int) -> Vector2i:
	for r in range(2, 60):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return Vector2i(near.x + dx, near.y + dy)
	return Vector2i(-1, -1)


## Watches the game in one view: every frame's length, what each part of a frame cost (the game's own
## per-part timers), where the frame went (game code, drawing, graphics card), its stutters, draw calls,
## and whether the game kept up.
## `view`: name, zoom, at (map tile to look at); turn (the view turning), pan (a tile to travel to and
## back), net (a two-computer game: note the waiting), quiet (no report lines: for the settings sweep),
## secs (instead of `seconds`). Returns {fps, low, script_ms} ({} when stopped).
func _measure(g, level_name: String, view: Dictionary) -> Dictionary:
	var at: Vector2 = view.at
	var turn: bool = view.get("turn", false)
	var has_pan: bool = view.has("pan")
	var quiet: bool = view.get("quiet", false)
	g.set_view_angle(0.0)
	g.view_target = 0.0
	g.zoom_level = view.zoom
	g._apply_zoom()
	for i in 3 if quiet else 6:
		g.cam.position = g.iso(at.x, at.y)
		await get_tree().process_frame
		if not is_instance_valid(g):
			return {}
	g.perf_us.clear()
	var rid := get_viewport().get_viewport_rid()
	var frames := PackedFloat32Array()
	var focus_frames := 0         # frames with the game's window focused (an unfocused or covered window may be shown late by Windows)
	if front:
		get_window().always_on_top = true
		get_window().move_to_foreground()
		get_window().grab_focus()
	var slice_worst := 0
	var cost_sum := 0.0
	var draws := 0
	var prims := 0
	var code_ms := 0.0            # the game's code (everything in _process)
	var draw_cpu_ms := 0.0        # the engine turning the frame into orders for the graphics card
	var gpu_ms := 0.0             # the graphics card carrying them out
	var waited := 0               # frames spent waiting for the other computer's orders
	var paused_frames := 0        # frames that began with the game paused (and were made to go on)
	var tick0: int = _s.tick
	var angle := 0.0
	var before := {}              # the per-part timers before this frame (to see what a slow frame was made of)
	var slow := []                # [ms, seconds in, {part: us}] for every frame over STUTTER_MS (the first 300)
	var worst_ms := 0.0
	var worst_parts := {}
	var flog = null
	if not quiet:
		flog = preload("res://scripts/bench/frame_log.gd").new()
		flog.start(g)
	var t_begin := Time.get_ticks_usec()
	var ms_begin := SysMon.now_ms()
	var last := t_begin
	var limit := int(float(view.get("secs", seconds)) * 1000000)
	while last - t_begin < limit and not cancelled:
		var along := float(last - t_begin) / limit
		if turn:
			# (a steady turn, about a quarter circle every two seconds)
			angle = 0.8 * (last - t_begin) / 1000000.0
			g.view_target = angle
			g.set_view_angle(angle)
		var look := at
		if has_pan:
			look = at.lerp(view.pan, 1.0 - absf(along * 2.0 - 1.0))      # there and back
		g.cam.position = g.iso(look.x, look.y)
		if _unpause(g):
			paused_frames += 1
		await get_tree().process_frame
		if not is_instance_valid(g):
			return {}
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		frames.append(ms)
		if get_window().has_focus():
			focus_frames += 1
		last = now
		if ms > worst_ms or (ms > STUTTER_MS and slow.size() < 300):
			var parts_now := {}
			for k in g.perf_us:
				parts_now[k] = int(g.perf_us[k]) - int(before.get(k, 0))
			if ms > worst_ms:
				worst_ms = ms
				worst_parts = parts_now
			if ms > STUTTER_MS and slow.size() < 300:
				slow.append([ms, (now - t_begin) / 1000000.0, parts_now, now])
		before = g.perf_us.duplicate()
		slice_worst = maxi(slice_worst, int(g._slice_last))
		cost_sum += g._step_cost + (0.0 if g.back != null else g._step_edges)
		draw_cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu()
		gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		if g.waiting:
			waited += 1
		draws = maxi(draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		prims = maxi(prims, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
	var split: Array = []
	if flog != null:
		split = flog.report(4)
		flog.stop()
	var n := frames.size()
	if n == 0:
		return {}
	if shots_dir != "" and not quiet:
		_save_shot(level_name, str(view.name))
	var total_s := (last - t_begin) / 1000000.0
	var ms_end := SysMon.now_ms()
	var sorted := frames.duplicate()
	sorted.sort()
	var avg_ms := total_s * 1000.0 / n
	var p99: float = sorted[mini(n - 1, n * 99 / 100)]
	var median: float = sorted[n / 2]
	var steps: int = _s.tick - tick0
	var speed := 100.0 * steps / maxf(1.0, total_s * Sim.TPS * float(Settings.get_v("game_speed")))
	var script_us := 0
	for k in ["process(sim)", "entities", "ground", "overlay", "hud", "minimap", "rest"]:
		script_us += int(g.perf_us.get(k, 0))
	code_ms = script_us / 1000.0          # (the timers that don't sit inside one another: together, the game's code)
	var result := {"fps": 1000.0 / avg_ms, "low": 1000.0 / maxf(p99, 0.001), "script_ms": script_us / 1000.0 / n}
	if quiet:
		return result
	summary.append([level_name, view.name, result.fps, result.low, minf(speed, 100.0)])
	_out("  -- %s (zoom %.1f): %d frames in %.1f s" % [view.name, view.zoom, n, total_s])
	_out("     fps %.1f average   frame ms: average %.2f, median %.2f, 95%% %.2f, 99%% %.2f, worst %.2f" % [
		1000.0 / avg_ms, avg_ms, median, sorted[mini(n - 1, n * 95 / 100)], p99, sorted[n - 1]])
	_out("     game: %d steps (%.0f%% of full speed), a step costs %.1f ms, most step work in one frame %.1f ms" % [
		steps, speed, cost_sum / n / 1000.0, slice_worst / 1000.0])
	if paused_frames > 0:
		_out("     (the game was found paused or a menu open %d times, and made to go on)" % paused_frames)
	if view.get("net", false):
		_out("     waiting for the other computer's orders: %d of %d frames (%.0f%%)" % [waited, n, 100.0 * waited / n])
	# where a frame goes: the game's code and the engine's drawing run on the processor, one after the
	# other; the graphics card works alongside (it is the limit only when its time is near the frame's)
	var other := maxf(0.0, avg_ms - code_ms / n - draw_cpu_ms / n)
	_out("     a frame's %.2f ms: game code %.2f, drawing (processor) %.2f, other / waiting for the graphics card %.2f; graphics card busy %s" % [
		avg_ms, code_ms / n, draw_cpu_ms / n, other,
		("%.2f ms (%.0f%% of the frame)" % [gpu_ms / n, 100.0 * gpu_ms / n / avg_ms]) if gpu_ms > 0.0 else "not reported by this renderer"])
	# (the engine only counts its own memory in debug builds: the game as shipped reports the video memory alone)
	var mem := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
	_out("     draw calls %d, primitives %d, objects %d, nodes %d, %svideo memory %.0f MB" % [draws, prims,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		("memory %.0f MB, " % mem) if mem > 0.0 else "", Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	var keys: Array = g.perf_us.keys()
	keys.sort_custom(func(a, b): return g.perf_us[a] > g.perf_us[b])
	var parts := []
	for k in keys:
		parts.append("%s %.2f" % [k, g.perf_us[k] / 1000.0 / n])
	_out("     script ms per frame: " + ", ".join(parts))
	_out("     the slowest frame (%.2f ms) spent: %s" % [worst_ms, _top_parts(worst_parts, 8)])
	_out("     every frame, cut in three (game: scripts and drawing calls; engine: the graphics card's orders and the wait; between: window and input):")
	for l in split:
		_out("       " + l)
	# stutters: frames that took at least STUTTER_MS and twice as long as the usual frame here
	_out("     window: focused in %d%% of the frames%s" % [roundi(100.0 * focus_frames / maxi(1, frames.size())), " (kept on top)" if front else ""])
	var bar := maxf(STUTTER_MS, median * 2.0)
	var stut := slow.filter(func(f): return f[0] >= bar)
	if stut.is_empty():
		_out("     stutters (frames over %.0f ms): none" % bar)
	else:
		_out("     stutters (frames over %.0f ms): %d%s" % [bar, stut.size(), " or more" if slow.size() >= 300 else ""])
		# (multi-core: what the second core was doing meanwhile, from its own log of each job)
		var during := {}
		for f in stut:
			var w := second_core_during(g.step_marks, int(f[3]) - int(f[0] * 1000.0), int(f[3]))
			f.append(w)
			during[w] = int(during.get(w, 0)) + 1
		if not g.step_marks.is_empty():
			_out("       while the second core was: stepping %d, copying for drawing %d, idle %d" % [
				int(during.get("stepping", 0)), int(during.get("copying", 0)), int(during.get("idle", 0))])
		stut.sort_custom(func(a, b): return a[0] > b[0])
		for f in stut.slice(0, 5):
			_out("       at %.1f s: %.1f ms (%s)%s" % [f[1], f[0], _top_parts(f[2], 4), "" if g.step_marks.is_empty() else "; second core " + str(f[4])])
	for line in SysMon.describe(sysmon.window(ms_begin, ms_end), OS.get_processor_count()):
		_out("     system: " + line)
	return result


## What the step thread was doing over [t0, t1] (usec): "stepping", "copying" (the copy for drawing) or
## "idle", whichever took most of it, from game_net's step_marks.
static func second_core_during(marks: Array, t0: int, t1: int) -> String:
	if marks.is_empty():
		return ""
	var n: int = marks[0]
	var m: int = (marks.size() - 1) / 3
	var step := 0
	var copy := 0
	for j in range(maxi(0, n - m), n):
		var at := 1 + 3 * (j % m)
		var b: int = marks[at]
		var c0: int = marks[at + 1]
		var c1: int = marks[at + 2]
		step += maxi(0, mini(t1, c0) - maxi(t0, b))
		copy += maxi(0, mini(t1, c1) - maxi(t0, c0))
	var nb: int = marks[1 + 3 * (n % m)]
	if nb > int(marks[2 + 3 * (n % m)]):
		step += maxi(0, t1 - maxi(t0, nb))       # (a job under way, not logged as done yet: stepping or copying)
	var idle := (t1 - t0) - step - copy
	if step >= copy and step >= idle:
		return "stepping"
	return "copying" if copy >= idle else "idle"


## The game's files and saved data on disk, and the room left there.
func _save_shot(level_name: String, view_name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	if img == null:
		return
	img.shrink_x2()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	var name := ("%s-%s" % [level_name, view_name]).to_lower().replace(" ", "_").replace(",", "").replace(":", "")
	img.save_jpg(shots_dir.path_join(name + ".jpg"), 0.8)


func _storage_line() -> String:
	var parts := []
	var game_dir := OS.get_executable_path().get_base_dir()
	if OS.has_feature("template"):
		var game := _dir_size(game_dir, false)
		parts.append("the game %.0f MB in %d files (%s)" % [game[0] / 1048576.0, game[1], game_dir])
	var data := _dir_size(OS.get_user_data_dir(), true)
	parts.append("saved data %.1f MB in %d files (%s)" % [data[0] / 1048576.0, data[1], OS.get_user_data_dir()])
	var d := DirAccess.open("user://")
	if d != null:
		parts.append("%.0f GB free on that disk" % (d.get_space_left() / 1073741824.0))
	return ", ".join(parts)


## [bytes, files] under a folder (its subfolders too when `deep`).
func _dir_size(dir: String, deep: bool) -> Array:
	var total := 0
	var count := 0
	var d := DirAccess.open(dir)
	if d == null:
		return [0, 0]
	for f in d.get_files():
		var fa := FileAccess.open(dir.path_join(f), FileAccess.READ)
		if fa != null:
			total += fa.get_length()
			count += 1
	if deep:
		for sub in d.get_directories():
			var r := _dir_size(dir.path_join(sub), true)
			total += r[0]
			count += r[1]
	return [total, count]


## The computer's load over the whole run: the highs and lows that tell of a limit being hit (the
## processor's clock dropping, memory running out, the graphics card running hot).
func _system_summary(w: Dictionary) -> void:
	if int(w.get("n", 0)) == 0:
		if sysmon.why == "":
			_out()
			_out("THE COMPUTER OVER THE WHOLE RUN: no readings arrived from the system. %s" % sysmon.trouble())
		return
	_out()
	_out("THE COMPUTER OVER THE WHOLE RUN (%d readings)" % int(w.n))
	var threads := OS.get_processor_count()
	if w.has("cpu"):
		_out("  processor: %.0f%% of all %d threads on average (highest %.0f%%)%s%s" % [w.cpu, threads, w.cpu_hi,
			(", the game itself %.2f threads' worth (highest %.2f)" % [w.game_cpu / 100.0, w.game_cpu_hi / 100.0]) if w.has("game_cpu") else "",
			(", busiest thread %.0f%%" % w.cpu_max_hi) if w.has("cpu_max") else ""])
	elif w.has("game_cpu"):
		_out("  processor: the game itself %.2f threads' worth (highest %.2f)" % [w.game_cpu / 100.0, w.game_cpu_hi / 100.0])
	if w.has("cpu_clock"):
		_out("  processor clock: %.0f%% of its rated speed on average, lowest %.0f%%, highest %.0f%%%s" % [w.cpu_clock, w.cpu_clock_lo, w.cpu_clock_hi,
			"   <- it slowed down at some point (heat, battery or a power-saving plan)" if w.cpu_clock_lo < 80.0 else ""])
	if w.has("cpu_temp"):
		_out("  processor temperature: highest %.0f C" % w.cpu_temp_hi)
	if w.has("gpu"):
		_out("  graphics card: %.0f%% busy on average (highest %.0f%%)%s%s%s" % [w.gpu, w.gpu_hi,
			(", memory in use up to %.0f MB" % w.gpu_mem_hi) if w.has("gpu_mem") else "",
			(", %.0f to %.0f C" % [w.gpu_temp_lo, w.gpu_temp_hi]) if w.has("gpu_temp") else "",
			(", %.0f W on average (highest %.0f W)" % [w.gpu_w, w.gpu_w_hi]) if w.has("gpu_w") else ""])
	elif w.has("gpu_game"):
		_out("  graphics card: %.0f%% busy with the game on average (highest %.0f%%)" % [w.gpu_game, w.gpu_game_hi])
	if w.has("game_mb"):
		_out("  memory: the game %.0f to %.0f MB%s" % [w.game_mb_lo, w.game_mb_hi,
			(", the system had %.0f MB free at its lowest" % w.free_mb_lo) if w.has("free_mb") else ""])
	if w.has("disk_read"):
		_out("  disk: read %.1f MB/s on average (highest %.1f), written %.1f MB/s (highest %.1f)%s%s" % [w.disk_read / 1048576.0, w.disk_read_hi / 1048576.0,
			w.get("disk_write", 0.0) / 1048576.0, w.get("disk_write_hi", 0.0) / 1048576.0,
			(", busy %.0f%% (highest %.0f%%)" % [w.disk_busy, w.disk_busy_hi]) if w.has("disk_busy") else "",
			(", of which the game read %.2f MB/s and wrote %.2f MB/s" % [w.game_read / 1048576.0, w.get("game_write", 0.0) / 1048576.0]) if w.has("game_read") else ""])


func _top_parts(parts: Dictionary, n: int) -> String:
	var keys: Array = parts.keys()
	keys.sort_custom(func(a, b): return parts[a] > parts[b])
	var out := []
	for k in keys.slice(0, n):
		out.append("%s %.2f" % [k, parts[k] / 1000.0])
	return ", ".join(out)


## The last run's summary is kept beside the reports; this one is set against it, line by line.
var _settings_line := ""
func _compare_with_last() -> void:
	var path := "user://benchmarks/last.json"
	var old = null
	if FileAccess.file_exists(path):
		old = JSON.parse_string(FileAccess.get_file_as_string(path))
	var win := get_window()
	var now := {"version": str(Updater.current()), "when": Time.get_datetime_string_from_system().replace("T", " "),
		"settings": _settings_line, "window": "%d x %d" % [win.size.x, win.size.y], "seconds": seconds, "rows": {}}
	for r in summary:
		now.rows["%s | %s" % [r[0], r[1]]] = [r[2], r[3], r[4]]
	if old is Dictionary and old.get("rows") is Dictionary:
		var rows := []
		for r in summary:
			var o = old.rows.get("%s | %s" % [r[0], r[1]])
			if o is Array and o.size() >= 3 and float(o[0]) > 0.0:
				rows.append("  %-26s %-22s %6.0f -> %5.0f fps (%+.0f%%)   slowest 1%%: %5.0f -> %5.0f   game speed %3.0f%% -> %3.0f%%" % [
					r[0], r[1], float(o[0]), r[2], 100.0 * (r[2] - float(o[0])) / float(o[0]), float(o[1]), r[3], float(o[2]), r[4]])
		if not rows.is_empty():
			_out()
			_out("COMPARED WITH THE LAST RUN (v%s, %s)" % [str(old.get("version", "?")), str(old.get("when", "?"))])
			if str(old.get("settings", "")) != _settings_line or str(old.get("window", "")) != now.window:
				_out("  (the settings or the window size were different then: not a like-for-like comparison)")
				_out("  then: %s, window %s" % [str(old.get("settings", "")), str(old.get("window", ""))])
			for line in rows:
				_out(line)
	if not cancelled and not summary.is_empty():
		DirAccess.make_dir_recursive_absolute("user://benchmarks")
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(now))
			f.close()


## A few seconds with the game's profiler on: where a step's time goes, by kind of work.
func _profile_sim(g, what: String) -> void:
	var real: Sim = g.authority()
	real.prof.clear()
	real.profiling = true
	var tick0: int = _s.tick
	var th0: Array = g.thread_us.duplicate()
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(minf(seconds, 4.0) * 1000) and not cancelled:
		_unpause(g)
		await get_tree().process_frame
		if not is_instance_valid(g):
			return
	real = g.authority()
	real.profiling = false
	var prof: Dictionary = real.prof.duplicate(true)
	real.prof.clear()
	var steps: int = maxi(1, _s.tick - tick0)
	var units := _s.active.filter(func(id): return _s.ents[id].k == "u").size()
	_out("  -- %s: %d steps profiled, %d units alive" % [what, steps, units])
	var keys: Array = prof.keys()
	keys.sort_custom(func(a, b): return prof[a][0] > prof[b][0])
	for k in keys:
		var v: Array = prof[k]
		_out("     %-16s %7.2f ms a step   %8.1f calls a step   %6.1f us each   slowest %6.1f ms" % [k, v[0] / 1000.0 / steps, float(v[1]) / steps,
			float(v[0]) / maxi(1, v[1]), v[2] / 1000.0])
	# multi-core: what the second core did for each step (none of it held up a frame)
	var th_steps: int = int(g.thread_us[4]) - int(th0[4])
	if th_steps > 0:
		_out("     on the second core, a step: orders and computer players %.2f ms, the step %.2f ms, checksums %.2f ms, the copy for drawing %.2f ms" % [
			(g.thread_us[0] - th0[0]) / 1000.0 / th_steps, (g.thread_us[1] - th0[1]) / 1000.0 / th_steps,
			(g.thread_us[2] - th0[2]) / 1000.0 / th_steps, (g.thread_us[3] - th0[3]) / 1000.0 / th_steps])
		var th_all := 0.0
		for i in 4:
			th_all += (g.thread_us[i] - th0[i]) / 1000.0 / th_steps
		var room := 100.0 / float(Settings.get_v("game_speed"))
		_out("     ...%.1f ms of the %.0f ms there is for a step (%.0f%%)%s; the copy shared with %d more cores" % [th_all, room, 100.0 * th_all / room,
			"   <- TOO MUCH: the game runs slow" if th_all > room else "", int(g._helpers)])


## The game paused (its pause, the bug note or a menu open): closed, so it steps again. True if it was.
## (Input is kept from the game while the benchmark runs, but a menu could be open already.)
func _unpause(g) -> bool:
	if not g.is_paused():
		return false
	g.paused = false
	if g.hud != null:
		g.hud.note.visible = false
		g.hud.menu_panel.visible = false
		g.hud.settings_panel.visible = false
	return true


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
