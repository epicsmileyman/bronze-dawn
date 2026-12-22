extends Node
## What goes wrong over TIME: long matches between computer players through the normal game scene, as fast as
## they go, one after another (another map, season length, number of players, rules and seed each), for
## SOAK_MINUTES of real time. Not in check.sh's list: it is long.
##
##   SOAK_MINUTES=20   real minutes to run (the match under way is then checked and the verdict given)
##   SEED=1            the first match's seed (the next ones follow from it)
##   SPEED=0           0: as fast as it goes; 4: at game speed 4, as a player would
##   PLAYERS=0         0: 8, 5, 4, 6 in turn; else always this many
##   MATCH_MINUTES=0   game minutes a match may last; 0: 60, 75, 90 in turn (a match won ends sooner)
##   POP=0             0: 300, 500, 150 in turn; else the population limit
##   TWIN=same         the second game the orders are replayed in, every 10 game minutes: same (routes on one core),
##                     slots (the native slots the other way round), gd (all in GDScript: slow), off
##   SELF=1            no match: the verdicts themselves are tried on made-up numbers, leaks and false alarms (2 s)
##   BREAK=desync/leak/menu/error/rule   does the test see it? (one unit hurt in the replayed game; a table and nodes
##                     that grow all match long; a script error; a unit with too much health; menu: 200
##                     objects kept from every match)
##   plus the game's own: BD_NATIVE_SLOTS, BD_SET=multi_core=true ...
##
## Every game minute one line: see _line(). At the end "soak: PASS" or "soak: FAIL" and why. FAILs on: script
## errors, broken rules (SimChecks), the replayed game differing, memory or a table that goes on growing after
## the armies stopped, steps that get dearer with no more units, things left behind from match to match.
## Runs in the exported test program too (tools/testkit, run.json with "limit" in seconds): prints only, files in user://.

const Kit := preload("res://tests/kit.gd")
const MAPS := ["river", "lakes", "mountains", "desert", "plains", "random"]
const SEASONS := ["5", "1", "10"]
const LEVELS := ["hard", "normal", "hard", "easy"]
const CHECK_TICKS := 100          # the rule checks: every so many steps
const TWIN_TICKS := 6000
## Tables that are records of the match and meant to grow with it: listed, not judged.
const RECORDS := ["replay.chunks", "replay.data", "game.my_sums"]
## Tables that follow the land and how much of it has been seen (roads, trodden ground, burnt trees...), not the armies.
const LAND := ["road_layer._tiles", "minimap._pre_blds", "minimap._pre_dots", "sim.wear", "sim.roads", "sim.paved", "sim.scorch", "sim.stains", "front.wear", "front.roads", "front.paved", "front.scorch", "front.stains"]
## The pictures kept once shown: they fill up as new buildings, players' colours and angles come into view, and end when
## all the art has been (every sheet in the game is 680 MB on the graphics card). More than this many MB is no picture cache.
const ART_MB := 900.0
## Tables made anew each time from what is on the map: entries for each unit and building at most (minimap._shapes:
## a building is two rectangles of 4 corners, 4 colours and 6 numbers, a unit one). More than that is not the map.
const PER_THING := {"minimap._shapes": 28}
const PICTURES := ["game._vtex", "game._view_cache", "game._pool_cache", "mods._tex_cache", "mods._team_cache", "mods._team_slot_cache", "game._u_kind", "game._gu_wkind"]


## Hears every error the engine or a script reports, on any thread.
class Ear extends Logger:
	var mx := Mutex.new()
	var errors := {}          # text -> times
	var rules := {}
	func _put(d: Dictionary, k: String) -> void:
		mx.lock()
		d[k] = int(d.get(k, 0)) + 1
		mx.unlock()
	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor: bool, type: int, _bt: Array[ScriptBacktrace]) -> void:
		var what := rationale if rationale != "" else code
		if "RULE BROKEN" in what:
			_put(rules, what)
		elif type != ERROR_TYPE_WARNING and not ("audio" in what.to_lower() or "alsa" in what.to_lower() or "V-Sync" in what):
			_put(errors, "%s (%s:%d)" % [what, file.get_file(), line])
	func _log_message(message: String, error: bool) -> void:
		if error and message.begins_with("FAIL"):
			_put(errors, message.strip_edges())
	func take(d: Dictionary) -> Dictionary:
		mx.lock()
		var out := d.duplicate()
		mx.unlock()
		return out

var ear := Ear.new()
var main: Node
var bad: Array = []               # why it fails
var told := {}                    # errors already printed
var t_start := 0
var secs := 1200.0
var own_us := 0                   # this test's own work since the last frame (not the game's)
var menus: Array = []             # a sample at the menu after each match
var civs := {}
var looks := {}                   # every civilization in every player's colour seen so far
var new_looks := false            # did the last match bring one?
var minutes_total := 0
var checks_ok := 0


func _env(k: String, dflt: String) -> String:
	var v := OS.get_environment(k)
	return v if v != "" else dflt


func _fail(why: String) -> void:
	if not why in bad:
		bad.append(why)
		print("soak: FAIL: ", why)


func _left() -> float:
	return secs - (Time.get_ticks_msec() - t_start) / 1000.0


func _ready() -> void:
	if _env("SELF", "") == "1":
		_self_check()
		return
	OS.add_logger(ear)
	secs = float(_env("SOAK_MINUTES", "20")) * 60.0
	Settings.benchmarking = true           # (no frame cap, no real mouse or keys)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Settings.values["pause_in_menu"] = false
	Settings.values["view_rotation"] = 1
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	t_start = Time.get_ticks_msec()
	var k := 0
	while _left() > 0.0:
		await _match(k)
		await _menu_sample()
		k += 1
	_verdict(k)


# ---------------------------------------------------------------------------------------------- one match

var g: Node
var twin: Sim
var twin_at := 0                  # recorded chunks already gone through
var twin_said := false
var rows: Array = []
var first_tables := {}


func _match(k: int) -> void:
	var seed_v := int(_env("SEED", "1")) * 1000 + k * 7919 + 17
	var nth := k + 1
	k += maxi(0, int(_env("SEED", "1")) - 1)          # (another seed begins with another map and rules too)
	var n := int(_env("PLAYERS", "0"))
	if n <= 0:
		n = [8, 5, 4, 6][k % 4]
	n = clampi(n, 2, Net.MAX_PLAYERS)
	var mins := int(_env("MATCH_MINUTES", "0"))
	if mins <= 0:
		mins = [60, 75, 90][k % 3]
	Net.single_player("Soak")
	for i in n - 1:
		Net.add_ai()
	var ks: Array = Net.players.keys()
	for i in ks.size():
		if ks[i] < 0:
			Net.set_ai_difficulty(ks[i], LEVELS[i % LEVELS.size()])
		if k % 3 == 2 and n >= 4:
			Net.set_team(ks[i], 1 + i % 2)
	var pop := _env("POP", "0")
	var st := {"seed": seed_v, "map": MAPS[k % MAPS.size()], "size": "large" if n > 5 else "medium", "seasons": SEASONS[k % 3], "disasters": "on",
		"slavery": "on", "pop_limit": pop if pop != "0" else ["300", "500", "150"][k % 3], "fog": ["explored", "sight"][k % 2],
		"start_res": ["standard", "high"][k % 2], "resources": ["normal", "rich", "scarce", "very_rich"][k % 4]}
	for key in st:
		Net.set_setting(key, st[key])
	var speed := float(_env("SPEED", "0"))
	Settings.values["game_speed"] = speed if speed > 0.0 else 1.0
	Net.start_game()
	await get_tree().process_frame
	await get_tree().process_frame
	g = main.game
	var hands := SimpleAI.new(g.my_slot, Net.my_id(), "hard")       # (my own town is played by a computer player too)
	g.authority()
	g.ais.append(hands)
	rows = []
	first_tables = {}
	_twin_make()
	new_looks = false
	k = nth - 1
	print("soak: match %d: seed %d, %d players, %s, %s min at most, native [%s], multi_core %s" % [k + 1, seed_v, n, str(st), mins,
		", ".join(g.authority().nat_on), Settings.get_v("multi_core")])
	var frame_sum := 0.0
	var frame_max := 0.0
	var rest_sum := 0.0
	var rest_max := 0.0
	var frames := 0
	var step_max := 0.0
	var last_us := Time.get_ticks_usec()
	var was := _step_counts()
	var minute_was := was
	var last_tick: int = g.sim.tick
	var next_min := 600
	var next_check := CHECK_TICKS
	var won_at := -1
	var fed := 0
	var still := Time.get_ticks_msec()
	while true:
		own_us = 0
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var ms := (now - last_us - own_us) / 1000.0
		last_us = now
		var c := _step_counts()
		# (what is left of the frame without the steps and the computer players: drawing, the small map, the panels)
		var rest := ms if g.back != null else maxf(0.0, ms - (c[0] - was[0] + c[2] - was[2]) / 1000.0)
		rest_sum += rest
		rest_max = maxf(rest_max, rest)
		if c[1] > was[1]:
			step_max = maxf(step_max, (c[0] - was[0]) / 1000.0 / (c[1] - was[1]))
		was = c
		if g.sim.tick != last_tick:
			last_tick = g.sim.tick
			still = Time.get_ticks_msec()
			_tour(last_tick)
			# (seven other players' checksums come in, as they would online: the same as ours)
			while fed + 50 <= last_tick:
				fed += 50
				if g.my_sums.has(fed):
					for p in range(2, 9):
						g._on_checksum(p, fed, int(g.my_sums[fed]))
		elif Time.get_ticks_msec() - still > 60000:
			_fail("match %d stands still at step %d" % [k + 1, last_tick])
			break
		frames += 1
		frame_sum += ms
		frame_max = maxf(frame_max, ms)
		var t0 := Time.get_ticks_usec()
		if last_tick >= next_check:
			next_check = last_tick + CHECK_TICKS
			_rules()
		if last_tick >= next_min:
			_whole()
			var a: Sim = g.authority()
			var c2 := _step_counts()
			var steps := maxi(1, c2[1] - minute_was[1])
			var row := {"m": last_tick / 600, "tick": last_tick, "step": (c2[0] - minute_was[0]) / 1000.0 / steps, "worst": step_max,
				"ai": (c2[2] - minute_was[2]) / 1000.0 / steps, "frame": frame_sum / maxi(1, frames), "fworst": frame_max, "rest": rest_sum / maxi(1, frames), "rworst": rest_max}
			_sample(row, a)
			rows.append(row)
			_line(k, row)
			_errors()
			minutes_total += 1
			_break(row.m)
			next_min = last_tick - last_tick % 600 + 600
			minute_was = _step_counts()
			frames = 0
			frame_sum = 0.0
			rest_sum = 0.0
			rest_max = 0.0
			frame_max = 0.0
			step_max = 0.0
		if last_tick >= TWIN_TICKS and last_tick / TWIN_TICKS > (twin.tick if twin != null else last_tick) / TWIN_TICKS:
			await _twin_check()
			last_us = Time.get_ticks_usec()
			was = _step_counts()
			t0 = last_us
			still = Time.get_ticks_msec()
		if g.desync:
			_fail("match %d: out of sync at step %d" % [k + 1, last_tick])
			break
		if g.sim.winner != -2 and won_at < 0:
			won_at = last_tick
			print("soak: match %d won by %s at %d:%02d" % [k + 1, str(g.sim.winners), last_tick / 600, last_tick / 10 % 60])
		if last_tick >= mins * 600 or (won_at >= 0 and last_tick > won_at + 300) or _left() <= 0.0:
			break
		# as fast as it goes: two steps due in every frame, and with drawing the dearer part (no graphics card), more by hand
		if speed <= 0.0:
			g.acc = maxf(g.acc, 0.21)
			if true:
				var until := Time.get_ticks_usec() + 60000
				var next_stop := mini(next_min, next_check)
				while Time.get_ticks_usec() < until and g.sim.tick < next_stop and ms > 25.0:
					var b := _step_counts()
					g.authority()                # (multi-core: the steps under way first)
					g._process(0.0)
					var b2 := _step_counts()
					if b2[1] > b[1]:
						step_max = maxf(step_max, (b2[0] - b[0]) / 1000.0 / (b2[1] - b[1]))
					g.acc = maxf(g.acc, 0.21)
				was = _step_counts()
		own_us += Time.get_ticks_usec() - t0
		last_us += own_us
	await _twin_check()
	for p in g.authority().players:
		civs[p.civ] = int(civs.get(p.civ, 0)) + 1
		var look := "%s %d" % [p.civ, p.slot]
		new_looks = new_looks or not looks.has(look)
		looks[look] = true
	_judge(k)
	twin = null
	g = null


## [us spent stepping, steps, us of the computer players], since the match began.
func _step_counts() -> Array:
	if g.back != null:
		var u: Array = g.thread_us
		return [int(u[1]), int(u[4]), int(u[0])]
	var p: Dictionary = g.perf_us
	return [int(p.get("tick:units", 0)) + int(p.get("tick:begin", 0)) + int(p.get("tick:finish", 0)), int(g.sim.tick), int(p.get("tick:computer players", 0))]


## What a player does all match long: looks round, zooms, turns the view, selects, gives an order, opens windows.
func _tour(t: int) -> void:
	var i := t / 40
	if t % 40 > 1 or i == int(get_meta("tour", -1)):
		return
	set_meta("tour", i)
	var s: Sim = g.sim
	var at: Vector2i = s.start_tiles[(i / 3) % s.start_tiles.size()]
	if i % 5 == 4 and not s.active.is_empty():
		var e: Dictionary = s.ents.get(s.active[(i * 7919) % s.active.size()], {})
		if e.get("k", "") == "u":
			at = s.tile_of(e)
	g.cam.position = g.iso(at.x + (i % 5) * 3 - 6, at.y + (i % 3) * 3 - 3)
	g.zoom_level = [1.0, 2.0, 0.6, 3.0][(i / 5) % 4]
	g._apply_zoom()
	var mine: Array = s.owned_active(g.my_slot)
	match i % 15:
		1: g.selected = s.buildings_of(g.my_slot).slice(i % 7, i % 7 + 1)
		2: g.hud.tree.open()
		3: g.hud.tree.visible = false
		4: g.selected = mine.filter(func(id): return s.ents.has(id) and s.ents[id].k == "u").slice(0, 40)
		5: g.hud.open_big_map()
		6: g.hud.close_big_map()
		7: g.turn_view(1)
		9: g.hud.show_scoreboard()
		10: g.hud.score_panel.visible = false
		11: g.selected = []
		12:
			var u: Array = mine.filter(func(id): return s.ents.has(id) and s.ents[id].k == "u" and s.ents[id].st == "idle").slice(0, 5)
			if not u.is_empty():      # (an order of the player's own, through the buffer)
				var to: Vector2i = s.start_tiles[g.my_slot]
				g.send({"t": "move", "ids": u, "x": to.x + i % 9 - 4, "y": to.y + i % 7 + 3})


var _leaked: Array = []
func _break(m: int) -> void:
	match _env("BREAK", ""):
		"desync":
			if m == 1 and twin != null:
				for id in twin.active:
					if twin.ents[id].k == "u":
						twin.ents[id].hp = int(twin.ents[id].hp) - 1
						break
		"leak":
			for i in 40:
				g._fish_types["leak %d %d" % [m, i]] = true
				_leaked.append(Node.new())
		"error":
			if m == 1:
				var none = null
				none.nothing()
		"rule":
			if m == 1:
				g.authority().ents[g.authority().active[0]].hp = 1000000


## A heavy step is spread over several frames (one core): the one under way is finished first, or what is looked at is
## a game halfway through a step (the fallen not yet taken away, orders carried out and the checksum not yet made).
func _whole() -> void:
	var acc: float = g.acc
	g.acc = -1.0
	for i in 1000:
		if g.back != null or not g.sim.stepping:
			break
		g._process(0.0)
	g.acc = acc


func _rules() -> void:
	_whole()
	var a: Sim = g.authority()
	for v in SimChecks.run(a, true):
		var kind := RegEx.create_from_string("[0-9]+").sub(str(v).split(":")[0], "#", true)
		if not told.has("rule " + kind):
			told["rule " + kind] = true
			_fail("rule broken at step %d: %s" % [a.tick, v])


func _errors() -> void:
	var e: Dictionary = ear.take(ear.errors)
	for k in e:
		if not told.has(k):
			told[k] = true
			_fail("error: " + str(k).left(300))
	var r: Dictionary = ear.take(ear.rules)
	for k in r:
		if not told.has(k):
			told[k] = true
			_fail(str(k).left(300))


# ---------------------------------------------------------------------------------------------- the second game

func _twin_make() -> void:
	twin = null
	twin_at = 0
	var how := _env("TWIN", "same")
	if how == "off" or g.rec == null:
		return
	var slots0 := Sim.nat_slots_want
	var want0 := Sim.nat_want
	if how == "slots":
		Sim.nat_slots_want = "0" if g.authority()._nat_slots else "1"
	elif how == "gd":
		Sim.nat_want = "off"
	var d: Dictionary = g.rec.data
	twin = Sim.new(Mods.data, d.plist, int(d.seed), d.settings)
	twin.path_threads = 1
	Sim.nat_slots_want = slots0
	Sim.nat_want = want0


## The recorded orders since the last look, replayed in the second game: the same checksum every 50 steps, and at
## the end the same fingerprint of every unit, building and player. The match stands still meanwhile.
func _twin_check() -> void:
	if twin == null:
		return
	_whole()
	Kit.settle(g)
	g.set_process(false)
	var a: Sim = g.authority()
	var t0 := Time.get_ticks_msec()
	var from := twin.tick
	var chunks: Array = g.rec.chunks
	var cmds: Dictionary = Replay._merge(chunks.slice(twin_at), g.rec.data.cmds)
	twin_at = chunks.size()
	var sums: Dictionary = g.rec.data.sums
	var ok := true
	var slice := Time.get_ticks_msec()
	while twin.tick < a.tick:
		for pc in cmds.get(twin.tick + 1, []):
			twin.apply_cmd(int(pc[0]), pc[1])
		twin.step()
		twin.events.clear()
		if twin.tick % 50 == 0 and sums.has(twin.tick) and int(sums[twin.tick]) != twin.checksum():
			_fail("DESYNC: the replayed game differs at step %d (checksum %d, the match's %d)" % [twin.tick, twin.checksum(), int(sums[twin.tick])])
			ok = false
			break
		if Time.get_ticks_msec() - slice > 100:
			await get_tree().process_frame
			slice = Time.get_ticks_msec()
	if ok:
		var why := ""
		if a.checksum() != twin.checksum() or a.entity_hashes() != twin.entity_hashes():
			why = "\n".join(g.diff_hashes(a.entity_hashes(), twin.entity_hashes(), a).slice(0, 6))
		elif a.order != twin.order or a.next_id != twin.next_id or a.rng_state != twin.rng_state:
			why = "order / next id / random state"
		if why != "":
			_fail("DESYNC: the replayed game differs at step %d: %s" % [a.tick, why])
			ok = false
	if ok:
		checks_ok += 1
		var ms := float(Time.get_ticks_msec() - t0)
		print("soak: replayed steps %d to %d: the same game (%.1f ms a step with one thing after another)" % [from, a.tick, ms / maxi(1, a.tick - from)])
	else:
		twin = null            # (said once a match)
	g.set_process(true)


# ---------------------------------------------------------------------------------------------- what is measured

func _sample(row: Dictionary, a: Sim) -> void:
	var units := 0
	for id in a.active:
		if a.ents[id]["k"] == "u":
			units += 1
	row.units = units
	row.blds = a.active.size() - units
	row.ents = a.ents.size()
	row.order = a.order.size()
	row.alive = a.players.filter(func(p): return p.alive).size()
	_memory(row)
	row.tables = _tables(a)
	row.land = a.N * a.N


func _memory(row: Dictionary) -> void:
	var mb := 1048576.0
	row.mem = Performance.get_monitor(Performance.MEMORY_STATIC) / mb
	row.obj = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	row.nodes = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	row.orphans = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	row.res = int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
	row.tex = Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / mb
	row.buf = Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / mb
	row.other = 0.0                       # (the program's memory less the pictures: the software renderer keeps them in it)
	row.vid = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / mb
	_process_numbers(row)
	row.other = maxf(0.0, row.rss - row.tex)


## The whole program as the system sees it (the native library's own memory is only in here): memory, threads and
## open files / handles. Linux: /proc. Windows: PowerShell asked in the background, so last minute's numbers.
func _process_numbers(row: Dictionary) -> void:
	row.rss = 0.0
	row.threads = 0
	row.handles = 0
	if OS.get_name() == "Linux":
		var f := FileAccess.open("/proc/self/status", FileAccess.READ)
		if f != null:
			for l in f.get_buffer(4096).get_string_from_ascii().split("\n"):
				if l.begins_with("RssAnon:"):
					row.rss = int(l.get_slice(":", 1).strip_edges()) / 1024.0
				elif l.begins_with("Threads:"):
					row.threads = int(l.get_slice(":", 1).strip_edges())
		row.handles = DirAccess.get_files_at("/proc/self/fd").size()
	elif OS.get_name() == "Windows":
		var p := "user://soak_process.txt"
		if FileAccess.file_exists(p):
			var v := FileAccess.get_file_as_string(p).strip_edges().split(" ", false)
			if v.size() == 3:
				row.rss = int(v[0]) / 1024.0
				row.threads = int(v[1])
				row.handles = int(v[2])
		if _ps <= 0 or not OS.is_process_running(_ps):
			_ps = OS.create_process("powershell.exe", ["-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command",
				"$g = Get-Process -Id %d; \"$([int]($g.PrivateMemorySize64 / 1KB)) $($g.Threads.Count) $($g.HandleCount)\" | Out-File -Encoding ascii -FilePath '%s'" % [
				OS.get_process_id(), ProjectSettings.globalize_path(p).replace("'", "''")]])
var _ps := -1


## How many things every table holds: each array and dictionary in the game's scripts, and one level into it.
## Names: sim. (the real game), front. (the copy for drawing), ai., replay., vision., and for nodes the script's file.
func _tables(a: Sim) -> Dictionary:
	var out := {}
	_count(out, "sim", a)
	if g.sim != a:
		_count(out, "front", g.sim)
	for ai in g.ais:
		_count(out, "ai", ai)
	_count(out, "replay", g.rec)
	_count(out, "vision", g.vision)
	for auto in ["Net", "Mods", "Settings", "Sfx", "Cursors", "UITheme", "Updater"]:
		var nd := get_tree().root.get_node_or_null(NodePath(auto))
		if nd != null:
			_count(out, auto.to_lower(), nd)
	var todo: Array = [main]
	while not todo.is_empty():
		var nd: Node = todo.pop_back()
		var sc: Script = nd.get_script()
		if sc != null and sc.resource_path != "":
			_count(out, sc.resource_path.get_file().get_basename(), nd)
		todo.append_array(nd.get_children(true))
	return out


var _props := {}                  # script -> the names of its variables
func _count(out: Dictionary, tag: String, o: Object) -> void:
	if o == null:
		return
	var sc: Script = o.get_script()
	if sc == null:
		return
	if not _props.has(sc):
		var names: PackedStringArray = []
		for p in o.get_property_list():
			if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and not p.name in ["D", "rows", "game"]:
				names.append(p.name)
		_props[sc] = names
	for nm in _props[sc]:
		var v = o.get(nm)
		var n := -1
		match typeof(v):
			TYPE_DICTIONARY:
				n = v.size()
				for q in v.values():
					if typeof(q) >= TYPE_DICTIONARY:
						n += q.size()
			TYPE_ARRAY:
				n = v.size()
				for q in v:
					if typeof(q) >= TYPE_DICTIONARY:
						n += q.size()
			_:
				if typeof(v) > TYPE_ARRAY:
					n = v.size()
		if n >= 0:
			var key: String = tag + "." + nm
			out[key] = int(out.get(key, 0)) + n


## match, game minute, step | step ms average / worst, computer players' ms | frame ms average / worst, and without the steps | units, buildings, all
## things, order list, players left | memory MB (engine's static, the program's own as the system sees it), objects, nodes,
## nodes nobody holds, resources, textures / buffers / video MB, threads, handles | the ten tables that grew most since the start.
func _line(k: int, r: Dictionary) -> void:
	if first_tables.is_empty():
		first_tables = r.tables
	var grew: Array = []
	for t in r.tables:
		var d := int(r.tables[t]) - int(first_tables.get(t, 0))
		if d > 0:
			grew.append([d, t])
	grew.sort_custom(func(x, y): return x[0] > y[0] if x[0] != y[0] else x[1] < y[1])
	print("soak %d %3d min tick %d | step %.1f/%.1f ai %.1f | frame %.1f/%.0f without steps %.1f/%.0f | units %d blds %d ents %d order %d alive %d | mem %.1f sys %.0f obj %d nodes %d orphan %d res %d tex %.1f buf %.1f vid %.1f thr %d hnd %d | grew: %s" % [
		k + 1, r.m, r.tick, r.step, r.worst, r.ai, r.frame, r.fworst, r.rest, r.rworst, r.units, r.blds, r.ents, r.order, r.alive,
		r.mem, r.rss, r.obj, r.nodes, r.orphans, r.res, r.tex, r.buf, r.vid, r.threads, r.handles,
		", ".join(grew.slice(0, 10).map(func(x): return "%s +%d" % [x[1], x[0]]))])


# ---------------------------------------------------------------------------------------------- the verdict

func _nums(part: Array, key: String) -> Array:
	var out := part.map(func(r): return float(r[key]))
	out.sort()
	return out


## The part of the match after the armies stopped growing (from the first minute with 90% of the most units there
## ever were), its first third against its last. Growing: even the least of the last third is above the most of the first.
func _judge(k: int) -> void:
	var most := 0
	for r in rows:
		most = maxi(most, r.units)
	var from := 0
	while from < rows.size() and rows[from].units < most * 0.9:
		from += 1
	var late: Array = rows.slice(from)
	if late.size() < 12:
		print("soak: match %d: %d minutes, only %d after the armies stopped growing: growth not judged" % [k + 1, rows.size(), late.size()])
		return
	var n := late.size() / 3
	var a: Array = late.slice(0, n)
	var b: Array = late.slice(late.size() - n)
	var ents_up := maxf(1.0, _nums(b, "ents")[n - 1] / maxf(1.0, _nums(a, "ents")[0]))
	var why: Array = []
	for lim in [["mem", 0.08, 24.0], ["other", 0.10, 60.0], ["obj", 0.15, 500.0], ["nodes", 0.08, 40.0], ["orphans", 0.0, 5.0], 
			["buf", 0.15, 30.0], ["threads", 0.0, 3.0], ["handles", 0.10, 30.0]]:
		var hi: float = _nums(a, lim[0])[n - 1]
		var lo: float = _nums(b, lim[0])[0]
		if hi > 0.0 and lo > hi * (1.0 + lim[1]) + lim[2]:
			why.append("%s goes on growing: at most %.0f in minutes %d-%d, at least %.0f in minutes %d-%d" % [lim[0], hi, a[0].m, a[-1].m, lo, b[0].m, b[-1].m])
	if b[-1].tex > ART_MB:
		why.append("textures take %.0f MB: more than all the art there is" % b[-1].tex)
	# (a table with fewer entries than there are things on the map is not what fills a PC's memory: said, not judged)
	var small: Array = []
	for t in b[-1].tables:
		if t in RECORDS or t in LAND or t in PICTURES:
			continue
		var hi := 0
		var lo := 1 << 40
		for r in a:
			hi = maxi(hi, int(r.tables.get(t, 0)))
		for r in b:
			lo = mini(lo, int(r.tables.get(t, 0)))
		if lo > hi * 1.25 * ents_up + 64 and _bound(t, b):
			continue
		if lo > hi * 1.25 * ents_up + 64 and lo <= int(b[-1].ents):
			small.append("%s %d -> %d" % [t, hi, lo])
		elif lo > hi * 1.25 * ents_up + 64:
			why.append("table %s goes on growing: at most %d in minutes %d-%d, at least %d in minutes %d-%d" % [t, hi, a[0].m, a[-1].m, lo, b[0].m, b[-1].m])
	# (steps: per unit and building, as there may be fewer now; a third's middle value, so one battle or a busy PC isn't it)
	var cost := func(part: Array) -> float:
		var v := part.map(func(r): return r.step / maxf(1.0, r.units + r.blds) * 1000.0)
		v.sort()
		return v[v.size() / 2]
	var ca: float = cost.call(a)
	var cb: float = cost.call(b)
	var sa: float = _nums(a, "step")[n / 2]
	var sb: float = _nums(b, "step")[n / 2]
	print("soak: match %d: armies full from minute %d; step %.1f -> %.1f ms (%.1f -> %.1f us a unit or building), memory %.0f -> %.0f MB, objects %d -> %d" % [
		k + 1, late[0].m, sa, sb, ca, cb, a[0].mem, b[-1].mem, a[0].obj, b[-1].obj])
	var fa: float = _nums(a, "rest")[n / 2]
	var fb: float = _nums(b, "rest")[n / 2]
	if fb > fa * 1.5 and fb > fa + 2.0:      # (said, not judged: a map full of roads and buildings is more to draw)
		print("soak: match %d: frames get dearer (without the steps): %.1f -> %.1f ms" % [k + 1, fa, fb])
	if sb > sa * 1.5 and sb > sa + 1.5 and cb > ca * 1.5:
		why.append("steps get dearer without more units: %.1f -> %.1f ms" % [sa, sb])
	if not small.is_empty():
		print("soak: match %d: small tables that went on growing: %s" % [k + 1, ", ".join(small)])
	for w in why:
		_fail("match %d: %s" % [k + 1, w])


## A table that can't fill the memory, however much more it holds than at first: one number for every tile of the land
## (sim._warm, made in the first winter: exactly as many entries as tiles in every minute since), or one made anew
## from what is on the map (PER_THING), as long as it holds no more than that.
func _bound(t: String, part: Array) -> bool:
	if PER_THING.has(t):
		return part.all(func(r): return int(r.tables.get(t, 0)) <= int(PER_THING[t]) * (int(r.units) + int(r.blds)) + 200)
	return part.all(func(r): return int(r.tables.get(t, 0)) == int(r.land))


## The pictures kept from match to match (scripts/autoload/mods.gd): each is an object the engine counts.
func _pictures() -> int:
	return Mods._tex_cache.size() + Mods._team_cache.size()


func _menu_sample() -> void:
	if _env("BREAK", "") == "menu":
		for i in 200:
			_leaked.append(RefCounted.new())
	main._back_to_menu()
	for i in 20:
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	var r := {}
	_memory(r)
	r.pics = _pictures()
	r.new_looks = new_looks
	menus.append(r)
	print("soak: back at the menu: pictures kept %d, mem %.1f sys %.0f obj %d nodes %d orphan %d res %d tex %.1f buf %.1f thr %d hnd %d" % [r.pics, r.mem, r.rss, r.obj, r.nodes, r.orphans, r.res, r.tex, r.buf, r.threads, r.handles])
	_errors()


## What each match leaves behind: the first few fill the picture caches, after that the menu should cost what it did.
func _judge_menus() -> void:
	if menus.size() < 5:
		return
	for r in menus:
		# (a picture kept is not a leak: it is counted by itself, below; nor are the files they were cut from (res: the
		# engine keeps each file once, so there are no more of them than files). Measured in 7 matches, pictures
		# 239 -> 450: what is left goes 3336, 3321, 3295, 3278, 3271, 3252, 3253)
		r.own = r.obj - r.pics - r.res
	var m: Array = menus.slice(menus.size() - 3)
	for lim in [["mem", 6.0], ["other", 25.0], ["own", 150.0], ["nodes", 5.0], ["orphans", 1.0], ["buf", 5.0], ["threads", 1.0], ["handles", 3.0]]:
		if m[1][lim[0]] - m[0][lim[0]] > lim[1] and m[2][lim[0]] - m[1][lim[0]] > lim[1]:
			_fail("every match leaves %s behind: %.0f, %.0f, %.0f at the menu" % ["objects (not pictures)" if lim[0] == "own" else lim[0], m[0][lim[0]], m[1][lim[0]], m[2][lim[0]]])
	# (new pictures come with a civilization in a colour not seen before; once they all have been, there are no more)
	if not m[1].new_looks and not m[2].new_looks and m[1].pics - m[0].pics > 150 and m[2].pics - m[1].pics > 150:
		_fail("every match leaves pictures behind, though every civilization and colour was seen before: %d, %d, %d" % [m[0].pics, m[1].pics, m[2].pics])


## SELF=1: the verdicts on made-up numbers: what grows by itself must be let through, a leak must be caught.
func _self_check() -> void:
	var wrong := 0
	var land := 20736
	# [what, the table, its size in minute m, must it fail?]
	for c in [["a table of one number a tile, made in the first winter", "sim._warm", func(m): return 0 if m < 25 else land, false],
			["the same table, growing on", "sim._warm", func(m): return 0 if m < 25 else land + m, true],
			["the small map's shapes, more of the map seen", "minimap._shapes", func(m): return 3000 + m * 200, false],
			["the small map's shapes, never emptied", "minimap._shapes", func(m): return 3000 + m * 2000, true],
			["a table that grows all match long", "game._fish_types", func(m): return m * 400, true],
			["a table that stays as it is", "game._cast", func(_m): return 9000, false]]:
		rows = []
		for m in range(1, 61):
			var r := {"m": m, "units": 600, "blds": 200, "ents": 3000, "land": land, "step": 5.0, "rest": 5.0, "tex": 100.0, "tables": {c[1]: c[2].call(m)}}
			for k in ["mem", "other", "obj", "nodes", "orphans", "buf", "threads", "handles"]:
				r[k] = 100.0
			rows.append(r)
		wrong += _self_say(c[0], c[3], func(): _judge(0))
	# [what, objects and pictures at the menu after each match, new civilizations or colours in them, must it fail?]
	for c in [["pictures kept for new civilizations", func(i): return [4000 + i * 700, 500 + i * 690], true, false],
			["objects kept from every match, beside new pictures", func(i): return [4000 + i * 900, 500 + i * 690], true, true],
			["pictures kept with nothing new to show", func(i): return [4000 + i * 700, 500 + i * 690], false, true],
			["the menu as it was", func(_i): return [4000, 500], false, false]]:
		menus = []
		for i in 6:
			var v: Array = c[1].call(i)
			var r := {"obj": v[0], "pics": v[1], "new_looks": c[2]}
			for k in ["mem", "other", "nodes", "orphans", "buf", "threads", "handles", "res"]:
				r[k] = 100.0
			menus.append(r)
		wrong += _self_say(c[0], c[3], _judge_menus)
	print("soak self check: %s" % ("all right" if wrong == 0 else "%d failed" % wrong))
	get_tree().quit(1 if wrong else 0)


func _self_say(what: String, want: bool, judge: Callable) -> int:
	bad = []
	judge.call()
	print("  %s: %s, %s" % [what, "caught" if not bad.is_empty() else "let through", "as it should" if bad.is_empty() != want else "WRONG"])
	return 0 if bad.is_empty() != want else 1


func _verdict(n: int) -> void:
	_errors()
	_judge_menus()
	print("soak: %d matches, %d game minutes in %.1f real minutes, %d replays the same, civilizations seen: %s" % [n, minutes_total,
		(Time.get_ticks_msec() - t_start) / 60000.0, checks_ok, str(civs)])
	for w in bad:
		print("soak: FAIL: ", w)
	print("soak: PASS" if bad.is_empty() else "soak: %d failed" % bad.size())
	OS.remove_logger(ear)
	get_tree().quit(1 if not bad.is_empty() else 0)
