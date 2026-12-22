extends "res://scripts/game/game_base.gd"
## Part 2: the lockstep loop (ticks, commands, checksums, desyncs), recording and bug reports.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.



# ================================================================ lockstep


func _on_cmds(peer: int, t: int, cmds: Array) -> void:
	if not buffer.has(t):
		buffer[t] = {}
	buffer[t][peer] = cmds


func _on_checksum(peer: int, t: int, v: int) -> void:
	their_sums[[peer, t]] = v
	if my_sums.has(t) and my_sums[t] != v:
		_on_desync(peer, t, my_sums[t], v)


## Our copy of the game and `peer`'s disagree at tick t. Save a desync report (once), and swap
## per-entity fingerprints with them so the report can name the units that differ.
func _on_desync(peer: int, t: int, mine: int, theirs: int) -> void:
	desync = true
	if desync_dir == "":
		var msg := "OUT OF SYNC with %s at tick %d (%d:%02d): my checksum %d, theirs %d" % [
			str(Net.players.get(peer, {}).get("name", peer)), t, t / 600, (t / 10) % 60, mine, theirs]
		print(msg)
		desync_dir = save_bug_report("desync_%s_" % str(my_peer % 10000), false, msg + "\n")
		_save_hashes()
		messages.append(["Out of sync! A report was saved to bug_reports (desync_...): please send it", Time.get_ticks_msec()])
	if not _hashes_sent.has(peer):
		_hashes_sent[peer] = true
		# fingerprints are taken every 100 ticks on every machine: send the one for this tick if we
		# have it, else the next one (the other machine sends the same tick's)
		if _hash_hist.has(t):
			Net.send_hashes(peer, t, _hash_hist[t])
		else:
			_hashes_owed[peer] = true


func _save_hashes() -> void:
	var f := FileAccess.open(desync_dir + "/hashes.var", FileAccess.WRITE)
	if f:
		f.store_var({"peer": my_peer, "hashes": _hash_hist, "sums": my_sums})
		f.close()


## The other machine's fingerprints for tick t: which entities differ? Written to diff.txt in the report.
func _on_hashes(peer: int, t: int, theirs: PackedInt64Array) -> void:
	if desync_dir == "":
		_on_desync(peer, t, my_sums.get(t, 0), their_sums.get([peer, t], 0))
	var lines := ["fingerprints from %s for tick %d" % [str(Net.players.get(peer, {}).get("name", peer)), t]]
	if not _hash_hist.has(t) and t > sim.tick:
		await _wait_tick(t)        # they're ahead of us: compare when we get there
	if not _hash_hist.has(t):
		lines.append("(too old here to compare)")
	else:
		lines.append_array(diff_hashes(_hash_hist[t], theirs, sim))
	_save_hashes()     # now including the tick that was compared, for tests/desync_compare
	var f := FileAccess.open(desync_dir + "/diff_%s.txt" % str(peer).replace("-", "m"), FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines) + "\n")
		f.close()
	print("\n".join(lines.slice(0, 12)))
	if lines.size() > 2:
		messages.append(["Out of sync: " + lines[2].strip_edges(), Time.get_ticks_msec()])


func _wait_tick(t: int) -> void:
	while sim != null and sim.tick < t:
		await get_tree().process_frame


func _on_peer_left(peer: int) -> void:
	expected.erase(peer)
	if sim:
		sim.remove_peer(peer)


func _have_all(t: int) -> bool:
	if not buffer.has(t):
		return false
	for p in expected:
		if not buffer[t].has(p):
			return false
	return true


## The UI scale enlarges everything drawn, so the camera undoes it for the map:
## changing the UI scale never changes how big the world looks.
func _apply_zoom() -> void:
	if cam:
		var z := zoom_level / get_tree().root.content_scale_factor
		cam.zoom = Vector2(z, z)


func _apply_brightness() -> void:
	if brightness:
		var b := float(Settings.get_v("brightness"))
		var t := season_tint()
		brightness.color = Color(b * t.r, b * t.g, b * t.b)


func _ground_detail() -> Array:
	# [kind, how much (0-1), how many tiles out of 100, grass only?]
	if sim == null or sim.season_ticks <= 0:
		return []
	var sn := sim.season()
	var into := float(sim.tick % sim.season_ticks)
	var ramp := clampf(into / (60.0 * Sim.TPS), 0.0, 1.0)
	match sn:
		"winter":
			return ["snow", snow_amount(), 70, false]
		"autumn":
			return ["leaves", ramp, 32, true]
		"spring":
			return ["flowers", ramp, 18, true]
		"summer":
			return ["dry", ramp, 16, false]
	return []


## Keeps the baked seasonal layer up to date (called from _process, never while drawing). The view's angle is not
## baked in: a shader places the tiles, as in static_layer.gd, so a turn costs only the few numbers of
## _place_details (it used to draw every speck in view afresh in each frame of a turn, and to bake the whole map
## again at the end of it).
func _update_details() -> void:
	var gd := _ground_detail() if Settings.get_v("ground_details") and zoom_level >= _ground_min_zoom else []
	if gd.is_empty() or float(gd[1]) <= 0.0:
		if _detail_layer != null:
			_detail_layer.visible = false
		if not gd.is_empty() and not _detail_tex.has(gd[0]):
			_load_details(gd[0])
		return
	var kind: String = gd[0]
	_load_details(kind)
	var dens := int(int(gd[2]) * minf(1.3, maxf(_fxm, 0.5)))
	var key := "%s|%d|%d|%d" % [kind, dens, int(gd[3]), sim.N]
	if key != _detail_key:
		_detail_key = key
		_bake_details()
	if not _detail_todo.is_empty():
		# (a season begins with none of its specks showing: they are laid out one stretch of the map a frame while
		# they fade in; otherwise, a game loaded or an option changed, all at once)
		for i in (1 if float(gd[1]) < 0.1 else _detail_todo.size()):
			_bake_chunk(_detail_todo.pop_back(), _detail_tex[kind], dens, gd[3])
			if _detail_todo.is_empty():
				break
		_detail_va = INF
	_detail_layer.visible = true
	_detail_layer.modulate = Color(1, 1, 1, float(gd[1]))
	if view_angle != _detail_va:
		_detail_va = view_angle
		_place_details()


var _detail_va := INF
var _detail_mat: ShaderMaterial
## The angle of the moment to the shader, and each chunk's box on screen (Godot leaves out what is off it).
func _place_details() -> void:
	_detail_mat.set_shader_parameter("vrot", Vector2(_vcos, _vsin))
	_detail_mat.set_shader_parameter("mid", sim.N * 0.5)
	var o := iso(0, 0)
	var ax := (iso(sim.N, 0) - o) / sim.N         # (one tile along each side of the map, on screen)
	var ay := (iso(0, sim.N) - o) / sim.N
	var half := (ax.abs() + ay.abs()) * DETAIL_CHUNK * 0.5 + Vector2(2 * HALF_W, 2 * HALF_H)
	for c in _detail_chunks:
		var m: Vector2 = o + ax * (c.cx + DETAIL_CHUNK * 0.5) + ay * (c.cy + DETAIL_CHUNK * 0.5)
		RenderingServer.canvas_item_set_custom_rect(c.get_canvas_item(), true, Rect2(m - half, half * 2.0))


func _load_details(kind: String) -> void:
	if not _detail_tex.has(kind):
		var arr := []
		for v in 4:
			arr.append(load("res://mods/core/sprites/tiles/season/%s_%d.png" % [kind, v]))
		_detail_tex[kind] = arr


var _detail_todo: Array = []         # the first tiles of the chunks still to be made
func _bake_details() -> void:
	const SL := preload("res://scripts/game/static_layer.gd")
	if _detail_layer == null:
		var sh := Shader.new()
		sh.code = "shader_type canvas_item;\n" + SL.PLACE.replace("HALF_W", "%.1f" % HALF_W).replace("HALF_H", "%.1f" % HALF_H) \
			+ "void vertex() {\n\tVERTEX = place(VERTEX);\n}\n"
		_detail_mat = ShaderMaterial.new()
		_detail_mat.shader = sh
		_detail_layer = Node2D.new()
		_detail_layer.show_behind_parent = true
		add_child(_detail_layer)
		if water_layer != null:
			move_child(_detail_layer, water_layer.get_index() + 1)
	for c in _detail_chunks:
		c.queue_free()
	_detail_chunks.clear()
	_detail_todo.clear()
	for cy in range(0, sim.N, DETAIL_CHUNK):
		for cx in range(0, sim.N, DETAIL_CHUNK):
			_detail_todo.append(Vector2i(cx, cy))


func _bake_chunk(at: Vector2i, texs: Array, dens: int, grass_only: bool) -> void:
	var n := sim.N
	var chunk := DetailChunk.new()
	# (the four pictures each in a run of their own: the graphics card takes a run of one picture
	# as one order, and tile after tile of mixed pictures was thousands of orders a frame)
	var by_tex := [[], [], [], []]
	for ty in range(at.y, mini(n, at.y + DETAIL_CHUNK)):
		var row: int = ty * n
		for tx in range(at.x, mini(n, at.x + DETAIL_CHUNK)):
			var tr: int = sim.terrain[row + tx]
			if tr == 3 or (grass_only and tr != 0):
				continue
			var h := ((tx * 73856093) ^ (ty * 19349663)) & 0xffff
			if h % 100 >= dens:
				continue
			var v := (h >> 7) % 4
			by_tex[v].append([texs[v], Vector2(tx, ty) * preload("res://scripts/game/static_layer.gd").FAKE - Vector2(HALF_W, HALF_H)])
	var items: Array = by_tex[0] + by_tex[1] + by_tex[2] + by_tex[3]
	if items.is_empty():
		chunk.free()
		return
	chunk.items = items
	chunk.cx = at.x
	chunk.cy = at.y
	chunk.material = _detail_mat
	_detail_layer.add_child(chunk)
	_detail_chunks.append(chunk)


## The tile range covering a rectangle of the world (clamped to the map).
func visible_tiles(r: Rect2) -> Array:
	var c0: Vector2 = world_to_tile(r.position)
	var c1: Vector2 = world_to_tile(r.position + Vector2(r.size.x, 0))
	var c2: Vector2 = world_to_tile(r.end)
	var c3: Vector2 = world_to_tile(r.position + Vector2(0, r.size.y))
	return [clampi(floori(minf(minf(c0.x, c1.x), minf(c2.x, c3.x))) - 1, 0, sim.N - 1),
		clampi(ceili(maxf(maxf(c0.x, c1.x), maxf(c2.x, c3.x))) + 1, 0, sim.N - 1),
		clampi(floori(minf(minf(c0.y, c1.y), minf(c2.y, c3.y))) - 1, 0, sim.N - 1),
		clampi(ceili(maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y))) + 1, 0, sim.N - 1)]


## 1 in winter, 0 otherwise, fading over the last 30 s before and first 30 s after.
func snow_amount() -> float:
	if sim == null or sim.season_ticks <= 0:
		return 0.0
	var blend := 30.0 * Sim.TPS
	var into := float(sim.tick % sim.season_ticks)
	var left := float(sim.season_left())
	var sn := sim.season()
	if sn == "winter":
		return clampf(into / blend, 0.0, 1.0) if into < blend else 1.0
	if sn == "autumn" and left < blend:
		return 1.0 - left / blend
	return 0.0


## The world's colour for the season, easing from one season's into the next over the last 30 s.
func season_tint() -> Color:
	if sim == null or sim.season_ticks <= 0 or not Settings.get_v("season_colors"):
		return Color.WHITE
	var sd: Dictionary = sim.season_def()
	var tn: Array = sd.get("tint", [1, 1, 1])
	var c := Color(tn[0], tn[1], tn[2])
	var left := sim.season_left()
	var blend := 30 * Sim.TPS
	if left < blend:
		var order_s: Array = Mods.data.game.seasons.order
		var nxt: String = order_s[(order_s.find(sim.season()) + 1) % order_s.size()]
		var tn2: Array = Mods.data.game.seasons.list[nxt].get("tint", [1, 1, 1])
		c = c.lerp(Color(tn2[0], tn2[1], tn2[2]), 1.0 - float(left) / blend)
	return c


## Single player can pause and change speed; online games always run in real time.
func is_paused() -> bool:
	if Net.online:
		return false
	return paused or (hud != null and (hud.note.visible or (hud.menu_open() and Settings.get_v("pause_in_menu"))))


## The game's clock for this frame: the frame's delta, except when Godot capped it (a frame longer than
## CLOCK_CAP, below ~7.5 frames a second): then the time that really passed since the last frame, up to
## a second (the steps it makes due are still made at most STEPS_A_FRAME a frame, and the backlog is
## capped below), so a slow computer keeps ten steps a second for as long as it can make two a frame
## instead of holding everyone back. (A delta given by hand, by the tests, is never below what it says.)
const CLOCK_CAP := 0.13
var _clock_us := 0
func _clock_delta(delta: float) -> float:
	var now := Time.get_ticks_usec()
	var real := (now - _clock_us) / 1000000.0 * Engine.time_scale if _clock_us > 0 else delta
	_clock_us = now
	if delta < CLOCK_CAP * Engine.time_scale:
		return delta
	return clampf(real, delta, maxf(delta, Engine.time_scale))


func send(cmd: Dictionary) -> void:
	pending.append(cmd)


func _process(delta: float) -> void:
	if sim == null:
		return
	var _tp := Time.get_ticks_usec()
	_process_inner(delta)
	_waiting_jobs(delta)
	_cursor_t += delta
	if _cursor_t > 0.05:
		_cursor_t = 0.0
		var _tc := Time.get_ticks_usec()
		_update_cursor()
		_perf("cursor", _tc)
	_perf("process(sim)", _tp)


## What comes round a few times a second, after the step's own work, one job a frame (see may_run).
var _fog_dt := 0.0                # time the fog has not been told of yet (while its turn hasn't come)
func _waiting_jobs(delta: float) -> void:
	if _screen_due and may_run("sounds"):
		# (multi-core: the sounds of the units on screen after the step that came in a frame or two ago)
		var _ts := Time.get_ticks_usec()
		_screen_sounds(_view_rect().grow(40), Settings.get_v("combat_sounds"), Settings.get_v("work_sounds"))
		if _short_due:
			_short_due = false
			_shortage_alerts(Time.get_ticks_msec())
		_perf("tick:sounds and alerts", _ts)
	if vision == null:
		return
	var _tv := Time.get_ticks_usec()
	_view_t += delta
	var vt := _view_tiles()
	# (multi-core: both looks on a helper core, one after the other; the answer a frame or two later. Without
	# it, and where the camera has come to new ground, here and now)
	vision.reader = self
	vision.aside = can_read_aside()
	var busy: bool = vision.take_aside()
	if not vision.reveal_all:
		# what's in sight on screen, tile by tile: at once where the camera has moved on to new ground
		var out := not _view_last.encloses(vt)
		if out or (_view_t > 0.2 and not busy and may_run("fog on screen")):
			if out:
				_heavy_ran("fog on screen")
				vision.aside = false
			_view_t = 0.0
			_view_last = vt.grow(4)
			vision.update_view(_view_last.position.x, _view_last.position.y, _view_last.end.x, _view_last.end.y)
			vision.aside = can_read_aside()
			busy = vision.take_aside()
	_fog_dt += delta
	if not vision.has_work(_fog_dt) or (not busy and may_run("fog")):
		vision.one_job = true
		vision.update(_fog_dt)
		vision.one_job = false
		_fog_dt = 0.0
	vision.aside = false            # (a test calling update() itself has its answer at once)
	if sim.winner != -2 or not sim.players[my_slot].alive:
		vision.reveal_all = true     # game over (or out of it): show the whole map
	_perf("vision", _tv)


func _process_inner(delta: float) -> void:
	var gdt := _clock_delta(delta)     # (also while paused: the time paused is not made up for after)
	_update_view_turn(delta)
	_update_details()
	if sim and sim.season_ticks > 0 and Engine.get_process_frames() % 15 == 0:
		_apply_brightness()       # the season's colour, easing between seasons
	if is_paused():
		var _tc := Time.get_ticks_usec()
		_camera_input(delta)
		_perf("camera", _tc)
		queue_redraw()
		return
	var speed := 1.0 if Net.online else float(Settings.get_v("game_speed"))
	acc += gdt * speed
	_disp_acc += gdt * speed / _disp_span
	_since_shown += gdt * speed
	_frame_base = lerpf(_frame_base, clampf(delta - _slice_last / 1000000.0, 0.002, 0.1), 0.1)
	_slice_last = 0
	var dt := 1.0 / Sim.TPS
	var steps := 0
	var was_waiting := waiting
	waiting = false
	# a step begun in an earlier frame: carry on with it
	if back == null and sim.stepping and _slice_step(speed):
		_tick_end()
		steps += 1
	# multi-core: the steps under way on the second core are taken over once they are done
	# (first the units' batches of the new step are made on another core, a frame or two: see _gu_lead. Not
	# when frames are long or the game is behind: there every frame counts)
	if back != null and _job >= 0 and (_job_waited or _step_done.try_wait()):
		_job_waited = true
		if _job_asked:
			_gu_lead_end()          # (authority() was called since: whoever did goes by the game as it now is, on screen too)
			steps += _thread_finish()
		elif _gu_lead(_job_out["snap"], _frame_base > (0.02 if acc > dt * 1.5 else 0.03)):
			steps += _thread_finish()
	# multi-core: turned on or off between two steps. (After taking over and before handing over: with
	# a step due every frame there is otherwise always one under way. While it is wanted off and steps
	# are still under way nothing new is handed over; the orders waiting go to the next step either way.)
	var want_mc: bool = multi_core_ok and replay.is_empty() and Settings.get_v("multi_core")
	if want_mc != (back != null) and not sim.stepping and _job < 0:
		_set_multi_core(want_mc)
	if back != null and _job < 0 and acc >= dt:
		# the steps due are handed to the second core: as many as this core would make in a frame
		# (STEPS_A_FRAME), each only once everyone's orders for it are in. It makes them one after the
		# other and hands back one copy for drawing, of the game after the last of them.
		var todo: Array = []
		while acc >= dt and todo.size() < STEPS_A_FRAME:
			var tt: int = sim.tick + 1 + todo.size()
			if not _have_all(tt):
				waiting = true
				acc = minf(acc, dt * 1.5)
				break
			_send_for_tick(tt)
			todo.append(tt)
			acc -= dt
		if not todo.is_empty():
			_thread_begin(todo)
	# at most 2 game ticks in one frame: after a slow frame the game catches up over the next few
	# frames instead of doing 5 ticks' work at once (a big hitch on a slow PC)
	while back == null and not sim.stepping and acc >= dt and steps < STEPS_A_FRAME:
		var t := sim.tick + 1
		if replay.is_empty():
			if not _have_all(t):
				waiting = true
				acc = minf(acc, dt * 1.5)
				break
			_send_for_tick(t)
		elif t > int(replay.end_tick):
			acc = 0.0           # end of the recording: stop there
			break
		_tick_begin(t)
		acc -= dt
		if _slice_step(speed):
			_tick_end()
			steps += 1
	acc = minf(acc, dt * 6)      # (a PC that can't keep up plays slower rather than piling up a backlog)
	if steps == 0 and not waiting and was_waiting:
		waiting = true          # (no tick was due this frame: still waiting)
	_net_adapt(delta, steps)
	for ev in sim.events:
		if ev["slot"] == -1 or ev["slot"] == my_slot:
			messages.append([ev["msg"], Time.get_ticks_msec()])
			_event_sound(ev)
	sim.events.clear()
	if sim.winner != -2 and not _end_played:
		_end_played = true
		if rec:
			rec.save()
		Sfx.play("victory" if sim.is_winner(my_slot) else "defeat")
	selected = selected.filter(func(id): return sim.ents.has(id))
	_camera_input(delta)
	queue_redraw()


## Our commands for tick t + delay. Each player keeps exactly one batch per tick, in order, with no
## gaps, whatever their delay: when the delay grows we fill the skipped ticks with empty batches, when it
## shrinks we hold our commands until the next tick that hasn't been sent yet. Everyone applies the same
## batches on the same ticks, so the game stays in sync.
func _send_for_tick(t: int) -> void:
	var target := t + delay
	if target <= _last_sent:
		return                   # delay just shrank: keep these commands for the next free tick
	for k in range(_last_sent + 1, target):
		Net.send_cmds(k, [])
	Net.send_cmds(target, pending)
	pending = []
	_last_sent = target


## Online: schedule commands far enough ahead for the slowest link (ping), plus a little more while
## the line has hiccups, so play runs smoothly instead of stopping every few moments. Shrinks back
## slowly once things are calm. And the banner only for a real wait, held steady (no flicker).
func _net_adapt(delta: float, steps: int) -> void:
	if waiting:
		_stall_t += delta
		_stall_recent += delta
		_calm_t = 0.0
	else:
		if steps > 0:
			_stall_t = 0.0
		_calm_t += delta
	_stall_recent = maxf(0.0, _stall_recent - delta * 0.1)
	# the banner: after half a second of real waiting, and it stays up a moment once shown
	if _stall_t > 0.5:
		_banner_hold = 1.0
	else:
		_banner_hold = maxf(0.0, _banner_hold - delta)
	show_waiting = _stall_t > 0.5 or _banner_hold > 0.0
	if not Net.online or _fixed_delay:
		return
	_adapt_t += delta
	if _adapt_t < 0.5:
		return
	_adapt_t = 0.0
	if _stall_recent > 0.15 and _bump < 6:
		_bump += 1                # hiccups: give the line more room
		_stall_recent = 0.0
	elif _calm_t > 30.0 and _bump > 0:
		_bump -= 1                # calm for a while: tighten up again
		_calm_t = 0.0
	var worst := 0
	for p in Net.pings:
		worst = maxi(worst, int(Net.pings[p]))
	# one tick is 100 ms; commands go there and (for other players) on through the host
	var want := clampi(2 + ceili(worst * 0.75 / 100.0) + _bump, DELAY, MAX_DELAY)
	if want != _my_want or _share_t > 3.0:
		_my_want = want
		_share_t = 0.0
		Net.share_delay(want)
	_share_t += 0.5
	# play with the largest delay anyone needs (theirs come in through Net.delay_wants)
	var d := want
	for p in Net.delay_wants:
		if p in expected:
			d = maxi(d, int(Net.delay_wants[p]))
	delay = clampi(d, DELAY, MAX_DELAY)


## One simulation tick: everyone's commands for tick t (from the network and the AIs, or from the
## recording when watching a replay), then the sim step.
func _tick_once(t: int) -> void:
	_tick_begin(t)
	sim.step_units(0)
	_tick_end()


## Does some (or all) of the step under way. True when it's finished.
## A light step is done in one go. A heavy one (thousands of units) is spread over the frames there are
## before the next step is due, so each frame carries a slice of it instead of one frame in six stalling:
## n frames of (the frame's own work + cost / n) have to fit in a step's 100 ms. Never more than ~25 ms
## in a frame: a PC that can't keep up plays slower rather than freezing.
func _slice_step(speed: float) -> bool:
	var t0 := Time.get_ticks_usec()
	var deadline := 0
	if slice_steps and _step_cost >= 6000.0 and replay.is_empty():
		var n := int((0.09 / maxf(speed, 0.25) - _step_cost / 1000000.0) / _frame_base)
		n = clampi(maxi(n, ceili(_step_cost / 25000.0)), 1, 10)
		if n > 1:
			deadline = t0 + int(_step_cost / n * 1.1) + 300
	var done := sim.step_units(deadline)
	_perf("tick:units", t0)
	var spent := Time.get_ticks_usec() - t0
	_step_spent += spent
	_slice_last += spent
	_step_frames += 1
	if done:
		_step_cost = float(_step_spent) if _step_cost <= 0.0 else lerpf(_step_cost, float(_step_spent), 0.25)
	return done


## The start of a simulation tick: everyone's commands for tick t, then the step is begun.
func _tick_begin(t: int) -> void:
	# where everyone on the move stands now (what's drawn eases from here to where the step takes them;
	# those standing still or at work need no easing, and with thousands of units they're most of them)
	# where everyone on the move stands before the step (what's drawn eases on from there): those in
	# or near the view only, found through the game's 8x8-tile buckets. (Going through every unit on
	# the map for this, after every step, was several ms a step at the population cap.)
	var _t0 := Time.get_ticks_usec()
	_at_begin = {}
	var ents: Dictionary = sim.ents
	var vt := _view_tiles()
	var cl: int = Sim.CELL
	for gy in range(floori(float(vt.position.y - cl) / cl), floori(float(vt.end.y + cl) / cl) + 1):
		for gx in range(floori(float(vt.position.x - cl) / cl), floori(float(vt.end.x + cl) / cl) + 1):
			var ul = sim._grid.get(Vector2i(gx, gy))
			if ul == null:
				continue
			for id in ul:
				var e = ents.get(id)
				if e != null and e["k"] == "u" and e["pi"] < e["path"].size():
					_at_begin[id] = Vector2(e["x"], e["y"])
	_perf("tick:where units stand", _t0)
	_step_spent = 0
	_step_frames = 0
	if replay.is_empty():
		var row: Dictionary = buffer.get(t, {})
		var peers: Array = row.keys()
		peers.sort()
		for p in peers:
			for c in row[p]:
				if typeof(c) == TYPE_DICTIONARY:
					if rec: rec.add(t, p, c)
					sim.apply_cmd(p, c)
		buffer.erase(t)
		var _ta := Time.get_ticks_usec()
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(sim):
					if rec: rec.add(t, ai.peer, c)
					sim.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(sim):
					if rec: rec.add(t, ai.peer, c)
					sim.apply_cmd(ai.peer, c)
		_perf("tick:computer players", _ta)
	else:
		for pc in replay.cmds.get(t, []):
			sim.apply_cmd(int(pc[0]), pc[1])
	var _tb := Time.get_ticks_usec()
	var _edge0 := Time.get_ticks_usec()
	sim.step_begin()
	_step_edge = Time.get_ticks_usec() - _edge0
	_perf("tick:begin", _tb)


# ================================================================ the step on a second core
# A thread of the game's own (high priority, so the system keeps it on a fast core) waits for a step
# to make; this core hands it the orders and goes on drawing; when the step and the copy for drawing
# are done, the thread says so and this core takes the copy over between two frames.
const STEPS_A_FRAME := 2      # the most steps made in one frame, or handed to the second core at once
var _job := -1                # the steps under way on the second core (the number of the first), or -1
var _job_waited := false      # ...known to be done
var _job_asked := false       # ...someone waited for it: authority()
var _job_t := 0
var _job_out := {}            # what it hands back: the snapshot, checksum, the computer players' orders, its timings
var _trash: Array = []        # what the copy held before the last snapshot: dropped on another core
var _step_thread: Thread = null
var _step_go := Semaphore.new()       # this core -> the thread: a step to make (or: stop)
var _step_done := Semaphore.new()     # the thread -> this core: made
var _step_job: Array = []             # what to make (only touched by the thread between go and done)
var _helpers := 0                     # more cores for the copying (see Sim.snapshot)
## When the second core did what (the benchmark lines its stutters up against these): [jobs logged so
## far, then for each of the last MARKS jobs: began, its steps done (the copy begun), the copy done], in
## Time.get_ticks_usec(). Written by the step thread only, each slot an int written once a job (read on
## this core, which only ever looks at jobs already logged).
const MARKS := 256
var step_marks: Array = []


## Multi-core on: `sim` becomes a copy for drawing and the real game goes to `back`. Off: back again.
func _set_multi_core(on: bool) -> void:
	if on:
		back = sim
		sim = back.make_front()
		_helpers = clampi(OS.get_processor_count() / 2 - 2, 0, 5)
		if _step_thread == null:
			if step_marks.is_empty():
				step_marks.resize(1 + 3 * MARKS)
				step_marks.fill(0)
			_step_thread = Thread.new()
			# (normal priority, not high: on Windows a higher-priority thread wins a core from the one that
			# draws for as long as it runs, a whole step (frames of 65 and 130 ms, one and two steps, with no
			# game code in them, on the player's PC); the step has 100 ms a step to spare, a frame has 3)
			_step_thread.start(_step_loop.bind(_step_go, _step_done, _step_job), Thread.PRIORITY_NORMAL)
	else:
		sim = back
		sim._solid_log = null
		sim._last_es = {}
		sim._prev_es = {}
		sim._last_vars = {}
		sim._spare = {}
		back = null
		_drop_later(_trash)
		_trash = []
	if vision != null:
		vision.sim = sim
		vision.owned = null
	_at_begin = {}
	_disp_span = 1.0
	_since_shown = 0.0
	_mine_at = -1
	_snap_owned = null


## The thread: makes each step it is handed, until handed none.
static func _step_loop(go: Semaphore, done: Semaphore, job: Array) -> void:
	while true:
		go.wait()
		if job.is_empty():
			return
		_thread_step(job[0], job[1], job[2], job[3], job[4], job[5])
		done.post()


## Thousands of small things no longer needed: let go of on a third thread of the game's own, whenever
## it has a moment (clearing them away takes a while, and neither this core nor the stepping one should
## wait for it).
var _bin_thread: Thread = null
var _bin_go := Semaphore.new()
var _bin_lock := Mutex.new()
var _bin: Array = []              # [things to drop, ...]; an empty entry: stop
func _drop_later(things: Array) -> void:
	if things.is_empty():
		return
	if _bin_thread == null:
		_bin_thread = Thread.new()
		_bin_thread.start(_bin_loop.bind(_bin_go, _bin_lock, _bin), Thread.PRIORITY_LOW)
	_bin_lock.lock()
	_bin.append(things)
	_bin_lock.unlock()
	_bin_go.post()


static func _bin_loop(go: Semaphore, lock: Mutex, bin: Array) -> void:
	while true:
		go.wait()
		lock.lock()
		var got = bin.pop_front()
		lock.unlock()
		if not (got is Array):        # (declared types only, on every core but the first: see _copy_ents in sim.gd)
			return
		var things: Array = got
		if things.is_empty():
			return
		got = null
		things.clear()


func _stop_step_thread() -> void:
	if _step_thread == null:
		return
	if _job >= 0 and not _job_waited:
		_step_done.wait()
	_job = -1
	_step_job.clear()
	_step_go.post()
	_step_thread.wait_to_finish()
	_step_thread = null
	if _bin_thread != null:
		_bin_lock.lock()
		_bin.append([])
		_bin_lock.unlock()
		_bin_go.post()
		_bin_thread.wait_to_finish()
		_bin_thread = null


## The real game, safe to read or change right now: waits for a step under way on the second core
## to end first. (For the benchmark and the tools, which reach into the game directly. What is changed
## shows on screen after the next step.)
func authority() -> Sim:
	if back == null:
		return sim
	_job_asked = _job >= 0
	if _job >= 0 and not _job_waited:
		_step_done.wait()
		_job_waited = true
	return back


## Steps `ticks` (one or more, in order), on the second core: this frame hands it everyone's orders
## for each and goes on drawing.
func _thread_begin(ticks: Array) -> void:
	var todo := []
	for t in ticks:
		var cmds := []
		var row: Dictionary = buffer.get(t, {})
		var peers: Array = row.keys()
		peers.sort()
		for p in peers:
			for c in row[p]:
				if typeof(c) == TYPE_DICTIONARY:
					if rec: rec.add(t, p, c)
					cmds.append([p, c])
		buffer.erase(t)
		todo.append([t, cmds, Net.online and t % 100 == 0])
	_job_out = {"want_checks": replay.is_empty(), "reuse": not _copy_read_elsewhere()}
	_reuse_n[1 if _job_out["reuse"] else 0] += 1
	if _reuse_say and (_reuse_n[0] + _reuse_n[1]) % 50 == 0:
		print("SNAP_CHECK: of %d copies, %d could fill tables in again, %d could not (a helper core still read an older copy)" % [_reuse_n[0] + _reuse_n[1], _reuse_n[1], _reuse_n[0]])
	_job_waited = false
	_drop_later(_trash)
	_trash = []
	_step_job.clear()
	_step_job.append_array([back, ais, todo, _job_out, _helpers, step_marks])
	_job = ticks[0]
	_step_go.post()


## Is a helper core still reading a copy for drawing (the units' drawing lists, the minimap's dots: each
## reads the tables of the copy as it was when its work began, perhaps an older one than `sim` holds
## now)? Then the next copy must not fill in tables of older copies again (see Sim.snapshot's `reuse`).
## ANY new work on another core that reads sim.ents across frames must be asked about here.
var _reuse_n := [0, 0]            # copies asked for [without, with] tables filled in again
var _reuse_say := OS.get_environment("SNAP_CHECK") != ""
func _copy_read_elsewhere() -> bool:
	# (the workers' task numbers are read by name, game_units.gd and minimap.gd coming later than this
	# file: a name not found would silently let tables be filled in while still read, so it is an error,
	# and then no table is filled in again at all)
	if not "_gu_task" in self:
		_copy_guard_broken("_gu_task (game_units.gd)")
		return true
	var g: int = get("_gu_task")
	if g >= 0 and not WorkerThreadPool.is_task_completed(g):
		return true
	if not "_gu_lead_task" in self:
		_copy_guard_broken("_gu_lead_task (game_units.gd)")
		return true
	g = get("_gu_lead_task")
	if g >= 0 and not WorkerThreadPool.is_task_completed(g):
		return true
	for name in _readers:
		if not WorkerThreadPool.is_task_completed(_readers[name]):
			return true
	if hud != null:
		for mm in [hud.minimap, hud.big_minimap]:
			if mm != null and is_instance_valid(mm):
				if not "_job" in mm:
					_copy_guard_broken("_job (minimap.gd)")
					return true
				var j: int = mm.get("_job")
				if j >= 0 and not WorkerThreadPool.is_task_completed(j):
					return true
	return false


var _guard_said := false
func _copy_guard_broken(what: String) -> void:
	if not _guard_said:
		_guard_said = true
		push_error("_copy_read_elsewhere: %s is gone (renamed?): the copies for drawing no longer fill tables in again until this is fixed" % what)
	assert(false, "_copy_read_elsewhere: " + what + " not found")


## What the second core does with the steps it is handed ([[number, orders, hashes wanted], ...]): for
## each the orders, the computer players, the step itself, the checksum when one is due; then one
## snapshot for drawing, of the game after the last. Touches nothing but what it is handed.
## out.steps: one entry per step made, in order: {t, ai (the computer players' orders), and when due
## sum, hashes, checks}; out.us: the time taken, summed over the steps.
static func _thread_step(s: Sim, ai_list: Array, todo: Array, out: Dictionary, helpers: int, marks: Array = []) -> void:
	var us := [0, 0, 0, 0]
	var at := 1 + 3 * (int(marks[0]) % MARKS) if not marks.is_empty() else -1
	if at > 0:
		marks[at] = Time.get_ticks_usec()
	var made := []
	for job in todo:
		var t: int = job[0]
		var t0 := Time.get_ticks_usec()
		for pc in job[1]:
			s.apply_cmd(pc[0], pc[1])
		var ai_cmds := []
		for ai in ai_list:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(s):
					ai_cmds.append([ai.peer, c])
					s.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(s):
					ai_cmds.append([ai.peer, c])
					s.apply_cmd(ai.peer, c)
		var t1 := Time.get_ticks_usec()
		s.step_begin()
		s.step_units(0)
		s.step_finish()
		var t2 := Time.get_ticks_usec()
		var one := {"t": s.tick, "ai": ai_cmds}
		if s.tick % 50 == 0:
			one["sum"] = s.checksum()
			if job[2]:
				one["hashes"] = s.entity_hashes()
			if out.get("want_checks", false):
				# (the rule checks: here, on the real game, not on the main thread's copy in the frame the step arrives)
				one["checks"] = SimChecks.run(s, s.tick % 3000 == 0, (s.tick / 50) % 10, 10)
		made.append(one)
		us[0] += t1 - t0
		us[1] += t2 - t1
		us[2] += Time.get_ticks_usec() - t2
	var t3 := Time.get_ticks_usec()
	out["bver"] = s._bver
	out["snap"] = s.snapshot(helpers, out.get("reuse", false))
	us[3] = Time.get_ticks_usec() - t3
	if at > 0:
		marks[at + 1] = t3
		marks[at + 2] = t3 + us[3]
		marks[0] = int(marks[0]) + 1
	out["steps"] = made
	out["us"] = us


var _disp_span := 1.0             # how many steps' time what's drawn takes to ease to the last snapshot (multi-core: 1 to STEPS_A_FRAME)
var _since_shown := 0.0           # (multi-core) game time since the last steps were taken over
var _snap_owned = null            # (multi-core) owner -> ids, from the last step's snapshot, until _after_tick takes it
var _snap_hurt: Array = []
var _snap_idled: Array = []
var _snap_bver := -1              # (multi-core) the real game's count of building changes as of the last step taken over
var _short_due := false           # (multi-core) the shortage messages, likewise a frame after the step
var _screen_due := false          # (multi-core) the units on screen still to be heard after the last step: next frame

## A number that moves on whenever a building is added, finished, upgraded or lost (the game's own
## count; with multi-core the real game's, sent along with each step: the copy for drawing has none).
func buildings_ver() -> int:
	return _snap_bver * 2 + 1 if back != null else sim._bver * 2


## The steps are done: the copy for drawing takes over the game as it stands after the last of them,
## and the frame carries on as after any step. Returns how many steps that was.
func _thread_finish() -> int:
	_job = -1
	_job_waited = false
	_job_asked = false
	var out := _job_out
	_job_out = {}
	var made: Array = out.steps
	if rec:
		for one in made:
			for pc in one.ai:
				rec.add(one.t, pc[0], pc[1])
	# (where everyone who moved stood before these steps, noted as the copy was made: what's drawn eases on from there)
	_at_begin = out.snap.moved
	# (worked out on the second core for _after_tick: whose is what, who was hurt, who went idle)
	_snap_owned = out.snap.owned
	_snap_hurt = out.snap.hurt
	_snap_idled = out.snap.idled
	_snap_bver = int(out.get("bver", -1))
	var _t0 := Time.get_ticks_usec()
	_trash.append(sim.adopt(out.snap))
	_trash.append(out)
	_perf("tick:taking over the step", _t0)
	var us: Array = out.us
	for i in 4:
		thread_us[i] += int(us[i])
	thread_us[4] += made.size()
	var each := float(us[1]) / maxi(1, made.size())
	_step_cost = each if _step_cost <= 0.0 else lerpf(_step_cost, each, 0.25)
	_step_frames = 2
	# several steps taken over together: what's drawn eases over the time they stand for instead of
	# one step's, when that is how long they took to come (a game too heavy for ten steps a second, or
	# a slow frame rate); not while catching up after a hitch, when the next are in within a moment
	_disp_span = clampf(_since_shown * Sim.TPS, 1.0, float(maxi(1, made.size())))
	_since_shown = 0.0
	# what belongs to each step (the recording, the sync check with the other players, the rule checks):
	# for every one of them, in order; what is drawn and heard: once, for the game as it now stands
	_tick_shown()
	for one in made:
		_tick_sync(one.t, one.get("sum"), one.get("hashes"), one.get("checks"))
	return made.size()


## The end of a simulation tick, once every unit has had its turn.
func _tick_end() -> void:
	var _te := Time.get_ticks_usec()
	var _edge1 := Time.get_ticks_usec()
	sim.step_finish()
	_step_edge += Time.get_ticks_usec() - _edge1
	_step_edges = float(_step_edge) if _step_edges <= 0.0 else lerpf(_step_edges, float(_step_edge), 0.25)
	_perf("tick:finish", _te)
	_disp_span = 1.0
	_tick_shown()
	_tick_sync(sim.tick, null, null, null)


## After a step (multi-core: after the last of those made together): what's drawn, the sounds and alerts.
func _tick_shown() -> void:
	# what's drawn eases from where units stood before this step to where they stand now, starting
	# now (straight on from the last step if this one was done within its frame)
	if _land_frame != Engine.get_process_frames():
		_land_before = _land_frame
		_land_frame = Engine.get_process_frames()
	if back != null:
		_trash.append(prev_pos)       # (thousands of places, and nobody else's: cleared away on another core)
	prev_pos = _at_begin
	_disp_acc = acc if _step_frames <= 1 else 0.0
	_disp_tick = sim.tick
	var _tf := Time.get_ticks_usec()
	_after_tick()
	_perf("tick:sounds and alerts", _tf)


## After step t, however it was made, once for every step: the recording, the sync check, the rule checks.
## `given_sum`, `given_hashes`, `given_checks`: the checksum, per-thing hashes and rule checks' findings
## when the second core made them (always, for a step that was not the last of those it made together:
## this core only has the game as it stands after the last).
func _tick_sync(t: int, given_sum, given_hashes, given_checks) -> void:
	if rec:
		rec.set_end(t)
	if t % 50 == 0:
		var cs: int = given_sum if given_sum != null else sim.checksum()
		if replay.is_empty():
			my_sums[t] = cs
			if rec:
				rec.sum(t, cs)     # before the desync check below, so a desync report includes it
			if Net.online and t % 100 == 0:
				_hash_hist[t] = given_hashes if given_hashes != null else sim.entity_hashes()
				_hash_hist.erase(t - 1000)
				for p in _hashes_owed:
					Net.send_hashes(p, t, _hash_hist[t])
				_hashes_owed.clear()
			Net.send_checksum(t, cs)
			for k in their_sums:
				if k[1] == t and their_sums[k] != cs:
					_on_desync(k[0], t, cs, their_sums[k])
			# (theirs from more than 10 minutes back: this look through them all took 1.6 ms, every 5 s, by the end of a
			# 90-minute game of eight)
			if their_sums.size() > 200:
				for k in their_sums.keys():
					if k[1] < t - 6000:
						their_sums.erase(k)
			# the rule checks (scripts/sim/sim_checks.gd), spread out: a tenth of the units every 50 ticks, so
			# everything is checked every ~50 s; the whole-map scan every 5 min. First break of each -> log.
			_run_checks(t % 3000 == 0, (t / 50) % 10, 10, given_checks)
			if rec:
				if t % 3000 == 0:      # every 5 minutes of game time
					rec.save()
		elif replay_mismatch < 0 and replay.sums.has(t) and int(replay.sums[t]) != cs:
			replay_mismatch = t


## Replays only: run the recording forward to tick `to` as fast as possible.
func fast_forward(to: int) -> void:
	to = mini(to, int(replay.get("end_tick", 0)))
	while sim.tick < to:
		_tick_once(sim.tick + 1)
	sim.events.clear()
	prev_pos.clear()


## Rule checks during a real game: the first time each rule breaks it's printed (so it's in the log
## and in F9 reports). Never changes the game.
## `found`: what the second core found for this step (multi-core), instead of looking here.
func _run_checks(deep: bool, part := 0, parts := 1, found = null) -> void:
	for v in (found if found != null else SimChecks.run(sim, deep, part, parts)):
		var kind := RegEx.create_from_string("[0-9]+").sub(str(v).split(":")[0], "#", true)
		if not _rule_seen.has(kind):
			_rule_seen[kind] = true
			push_warning("RULE BROKEN at tick %d (%d:%02d): %s" % [sim.tick, sim.tick / 600, (sim.tick / 10) % 60, v])


## F9: replay + screenshot + a text summary in a new folder, which then opens. Matt sends the folder.
## Also used for desync reports (prefix "desync_", not opened mid-game).
## `shot`: the picture to save instead of the screen as it is now; `base`: the folder the new folder
## goes in; `on_screen`: bug_info() from an earlier moment (F1 notes: when F1 was pressed).
func save_bug_report(prefix := "", open_folder := true, note := "", shot: Image = null, base := "user://bug_reports", on_screen := "") -> String:
	var dir := base.path_join(prefix + Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_"))
	var n := 2
	while DirAccess.dir_exists_absolute(dir):     # (two in the same second)
		dir = base.path_join(prefix + Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_") + "_%d" % n)
		n += 1
	DirAccess.make_dir_recursive_absolute(dir)
	if rec:
		rec.save()
		rec.save(dir + "/replay.bdreplay", true)
	var img := shot if shot != null else get_viewport().get_texture().get_image()
	if img:
		img.save_png(dir + "/screenshot.png")
	var log_text := _session_log()
	var lf := FileAccess.open(dir + "/log.txt", FileAccess.WRITE)
	if lf:
		lf.store_string(log_text)
		lf.close()
	var f := FileAccess.open(dir + "/info.txt", FileAccess.WRITE)
	if f:
		f.store_string(note + (on_screen if on_screen != "" else bug_info()) + _error_summary(log_text))
		f.close()
	var abs_dir := ProjectSettings.globalize_path(dir)
	if open_folder and DisplayServer.get_name() != "headless" and OS.get_environment("BD_TEST") == "":
		OS.shell_open(abs_dir)
	if open_folder:
		messages.append(["Bug report saved (F9): " + abs_dir, Time.get_ticks_msec()])
	return dir


## Where F1 notes go: Downloads/BronzeDawn-notes (easy to find and to send), or the game's own folder
## when there's no Downloads folder (and in tests). BD_NOTES_DIR: there instead (a test's own folder).
func notes_dir() -> String:
	if OS.get_environment("BD_NOTES_DIR") != "":
		return OS.get_environment("BD_NOTES_DIR")
	var d := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if d == "" or OS.get_environment("BD_TEST") != "":
		return "user://bug_notes"
	return d.path_join("BronzeDawn-notes")


## F1: take the picture now (the note window isn't up yet, so it isn't in it), then ask what's wrong.
## Single player pauses while the window is open; online the game carries on behind it.
func open_bug_note() -> void:
	if hud == null or hud.note.visible:
		return
	var img: Image = null
	if DisplayServer.get_name() != "headless":
		img = get_viewport().get_texture().get_image()
	hud.note.open(img, "note taken at tick %d\n" % sim.tick + bug_info())


## Send in the note window: a new folder with the picture (marks drawn in), the note, the replay, the
## log and what was on screen, and one line added to notes.txt beside it (the list of every note).
func save_bug_note(text: String, shot: Image, on_screen := "") -> String:
	var base := notes_dir()
	var dir := save_bug_report("note_", false, "NOTE: " + text + "\n\n", shot, base, on_screen)
	var f := FileAccess.open(dir + "/note.txt", FileAccess.WRITE)
	if f:
		f.store_string(text + "\n")
		f.close()
	var list := base.path_join("notes.txt")
	var lf := FileAccess.open(list, FileAccess.READ_WRITE) if FileAccess.file_exists(list) else FileAccess.open(list, FileAccess.WRITE)
	if lf:
		lf.seek_end()
		lf.store_line("%s | v%s | %d:%02d | %s" % [dir.get_file(), Net.VERSION, sim.tick / 600, (sim.tick / 10) % 60, text.replace("\n", " ")])
		lf.close()
	notes_sent += 1
	messages.append(["Note saved (%d this game): %s" % [notes_sent, ProjectSettings.globalize_path(dir)], Time.get_ticks_msec()])
	return dir


## This session's Godot log (user://logs/godot.log, written automatically): script errors land here
## even though they don't crash the game. Only the last 3000 lines.
func _session_log() -> String:
	var path := "user://logs/godot.log"
	if not FileAccess.file_exists(path):
		return "(no log file: file logging is off)\n"
	var lines := FileAccess.get_file_as_string(path).split("\n")
	if lines.size() > 3000:
		lines = lines.slice(lines.size() - 3000)
	return "\n".join(lines)


## Error lines from the log, for the top of info.txt (harmless engine noise left out).
func _error_summary(log_text: String) -> String:
	var errs := []
	var ls := log_text.split("\n")
	for i in ls.size():
		var l: String = ls[i]
		if (l.begins_with("SCRIPT ERROR") or l.begins_with("ERROR:") or l.contains("RULE BROKEN") or l.begins_with("OUT OF SYNC")) and not _log_noise(l):
			var at := ls[i + 1].strip_edges() if i + 1 < ls.size() and ls[i + 1].strip_edges().begins_with("at:") else ""
			errs.append(l + ("  " + at if at != "" else ""))
	var out := "errors in log this session: %d\n" % errs.size()
	for e in errs.slice(maxi(0, errs.size() - 25)):
		out += "  " + e + "\n"
	return out


## What was on screen when F9 was pressed: time, camera, selection (full entity data).
func bug_info() -> String:
	var ct := world_to_tile(cam.position)
	var lines := [
		"Bronze Dawn %s  mods %s" % [Net.VERSION, Mods.content_hash],
		"tick %d (%d:%02d game time)  me: slot %d peer %d  online %s" % [sim.tick, sim.tick / 600, (sim.tick / 10) % 60, my_slot, my_peer, Net.online],
		"camera at tile %d,%d  zoom %.2f" % [int(ct.x), int(ct.y), zoom_level],
		"selected: %d" % selected.size()]
	for p in sim.players:
		lines.append("player %s: alive %s res %s" % [p.get("name", "?"), p.alive, p.res])
	for id in selected.slice(0, 20):
		if sim.ents.has(id):
			lines.append("  " + str(sim.ents[id]))
	lines.append("recent messages:")
	for m in messages.slice(maxi(0, messages.size() - 10)):
		lines.append("  " + str(m[0]))
	return "\n".join(lines) + "\n"


func _snapshot_positions() -> void:
	prev_pos.clear()
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e["k"] == "u":
			prev_pos[id] = Vector2(e["x"], e["y"])
