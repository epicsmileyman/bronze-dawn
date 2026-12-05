extends Node2D
## One match: runs the lockstep loop, draws the world and handles mouse/keys.

signal quit_requested

const DELAY := 2             # commands apply this many ticks after they're given
const HALF_W := 32.0
const HALF_H := 16.0
const UNIT_H := 32.0   # rough on-screen height of a unit sprite, for clicking and health bars

var sim: Sim
var my_peer := 1
var my_slot := 0
var expected: Array = []     # peers whose commands we wait for
var buffer: Dictionary = {}  # tick -> {peer: cmds}
var pending: Array = []
var acc := 0.0
var waiting := false
var desync := false
var my_sums: Dictionary = {}
var their_sums: Dictionary = {}
var prev_pos: Dictionary = {}
var ais: Array = []

var selected: Array = []     # entity ids
var vision: Vision          # what this player has explored / sees (the maps' fog)
var placing := ""            # building type being placed
var place_rot := 0           # which way it will face (R while placing turns it; remembered for the next one)
var _view_t := 1.0           # time since the in-sight fog over the screen was last worked out
var _view_last := Rect2i()
var wall_anchor := Vector2i(-1, -1)   # walls: where the first click went (x < 0: not clicked yet)
var _dbl := false
var cold_tint := Color(0.72, 0.86, 1.25)   # villagers shivering in the winter cold
var shift_down := false      # Shift held (from key events, so it also works when the window isn't focused)            # the current left click is a double-click
var dragging := false
var drag_start := Vector2.ZERO
var click_marks: Array = []  # [world_pos, time]
var messages: Array = []     # [text, time]

var cam: Camera2D
var zoom_level := 2.0        # how big the world looks; kept apart from the UI scale
var hud
var paused := false          # single player only
var brightness: CanvasModulate
var last_alert_pos = null    # world position of the last "under attack" alert
var _last_alert_ms := -100000
var _last_idle_ms := -100000
var _my_hp: Dictionary = {}  # my entity id -> hp last tick (to notice attacks)
var _my_st: Dictionary = {}  # my villager id -> state last tick (to notice idling)
var _seen_id := 0            # highest entity id already known (to notice new units)
var _on_screen: Dictionary = {}  # unit id -> true, units visible last tick (to hear them fall)
var _end_played := false
var _over_world := false     # is the mouse over the map (not over a menu or the HUD)?
var hover_id := 0            # what's under the mouse
var _cursor_t := 0.0
var _slot_full: Texture2D    # villager figure for the worker slots shown over farms / building sites
var _slot_empty: Texture2D
var _tile_tex: Dictionary = {}
var terrain_layer: TileMapLayer


func setup(seed_value: int) -> void:
	my_peer = Net.my_id()
	var peers: Array = Net.players.keys()
	peers.sort_custom(Net.play_order)
	var plist := []
	for p in peers:
		plist.append({"peer": p, "name": Net.players[p].name, "civ": Net.players[p].civ, "team": int(Net.players[p].get("team", 0))})
	# everyone's lobby colour, by slot
	var cols := []
	for p in peers:
		cols.append(Net.color_of(p))
	Mods.set_slot_colors(cols)
	expected = peers.filter(func(p): return p > 0)
	sim = Sim.new(Mods.data, plist, seed_value, Net.settings)
	my_slot = sim.peer_slot.get(my_peer, 0)
	vision = Vision.new(sim, my_slot, grass_tint)
	for p in peers:
		if p < 0:
			ais.append(SimpleAI.new(sim.peer_slot[p], p, str(Net.players[p].get("difficulty", "normal"))))
	for t in range(1, DELAY + 1):
		buffer[t] = {}
		for p in expected:
			buffer[t][p] = []
	Net.cmds_received.connect(_on_cmds)
	Net.checksum_received.connect(_on_checksum)
	Net.peer_left.connect(_on_peer_left)

	for kind in Mods.data.game.get("tiles", {}):
		var arr := []
		for p in Mods.data.game.tiles[kind]:
			arr.append(Mods.tex(p))
		_tile_tex[kind] = arr
	_build_terrain_layer()

	cam = Camera2D.new()
	add_child(cam)
	zoom_level = Settings.default_zoom
	_apply_zoom()
	Settings.ui_scale_changed.connect(_apply_zoom)
	var st: Vector2i = sim.start_tiles[my_slot]
	cam.position = iso(st.x + 0.5, st.y + 0.5)
	cam.make_current()
	brightness = CanvasModulate.new()
	add_child(brightness)
	_apply_brightness()
	Settings.changed.connect(_apply_brightness)
	for id in sim.order:
		_seen_id = maxi(_seen_id, id)
	_make_slot_icons()

	var ol := CanvasLayer.new()
	add_child(ol)
	var ov := preload("res://scripts/overlay.gd").new()
	ov.game = self
	ol.add_child(ov)
	hud = preload("res://scripts/hud.gd").new()
	hud.game = self
	add_child(hud)
	_snapshot_positions()


## The ground never changes during a match, so it goes into a TileMapLayer once:
## Godot then draws only the visible part, in big batches on the graphics card.
func _build_terrain_layer() -> void:
	var ts := TileSet.new()
	ts.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	ts.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	ts.tile_size = Vector2i(int(HALF_W * 2), int(HALF_H * 2))
	var src_ids := {}   # kind -> [source ids]
	for kind in _tile_tex:
		var ids := []
		for tx in _tile_tex[kind]:
			if tx == null:
				continue
			var src := TileSetAtlasSource.new()
			src.texture = tx
			src.texture_region_size = Vector2i(tx.get_width(), tx.get_height())
			src.create_tile(Vector2i.ZERO)
			if kind == "grass":
				# tinted copies: lush green on fertile ground, pale and dry far from water
				for lv in range(1, GRASS_LEVELS):
					var alt := src.create_alternative_tile(Vector2i.ZERO)
					src.get_tile_data(Vector2i.ZERO, alt).modulate = grass_tint(lv * 100.0 / (GRASS_LEVELS - 1))
				src.get_tile_data(Vector2i.ZERO, 0).modulate = grass_tint(0)
			ids.append(ts.add_source(src))
		src_ids[kind] = ids
	terrain_layer = TileMapLayer.new()
	terrain_layer.tile_set = ts
	terrain_layer.show_behind_parent = true
	terrain_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var kinds := ["grass", "sand", "dirt", "water"]
	var shore := _shore_tiles(ts)
	for y in sim.N:
		for x in sim.N:
			var i := sim.idx(x, y)
			var kind: String = kinds[sim.terrain[i]]
			# with rounded shores, water is drawn on its own layer over a sandy bed
			# (except on the map's edge, where rivers run off the map)
			var edge := x == 0 or y == 0 or x == sim.N - 1 or y == sim.N - 1
			if kind == "water" and not shore.is_empty() and not edge:
				kind = "sand"
			var ids: Array = src_ids.get(kind, [])
			if ids.size() > 0:
				var alt := 0
				if kind == "grass":
					alt = clampi(int(round(sim.soil[i] * (GRASS_LEVELS - 1) / 100.0)), 0, GRASS_LEVELS - 1)
				terrain_layer.set_cell(Vector2i(x, y), ids[sim.tvar[i] % ids.size()], Vector2i.ZERO, alt)
	add_child(terrain_layer)
	# line the tile map up with our own iso() coordinates
	terrain_layer.position = iso(0.5, 0.5) - terrain_layer.map_to_local(Vector2i.ZERO)
	if not shore.is_empty():
		_build_water_layer(ts, shore)


const GRASS_LEVELS := 10


## Grass colour for a soil quality: pale, dry and yellowish at 0%, deep green at 100%.
static func grass_tint(s: float) -> Color:
	var t := clampf(s / 100.0, 0.0, 1.0)
	return Color(1.12, 1.07, 0.93).lerp(Color(0.66, 0.97, 0.58), t)


## Shoreline tiles from tools/gen_shore.py: mask (which of the 4 corners are water) -> tile source ids.
func _shore_tiles(ts: TileSet) -> Dictionary:
	var out := {}
	for mask in range(1, 16):
		var ids := []
		for v in 6:
			var path := "res://mods/core/sprites/tiles/shore/shore_%d_%d.png" % [mask, v]
			if not ResourceLoader.exists(path):
				break
			var src := TileSetAtlasSource.new()
			src.texture = load(path)
			src.texture_region_size = Vector2i(64, 32)
			src.create_tile(Vector2i.ZERO)
			ids.append(ts.add_source(src))
		if ids.is_empty():
			return {}
		out[mask] = ids
	return out


## Water on a second grid shifted half a tile, so each of its tiles has 4 map tiles as corners.
## The corner pattern picks a tile with a rounded shoreline for that shape.
func _build_water_layer(ts: TileSet, shore: Dictionary) -> void:
	var water := TileMapLayer.new()
	water.tile_set = ts
	water.show_behind_parent = true
	water.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var wet := func(x: int, y: int) -> bool:
		x = clampi(x, 0, sim.N - 1)
		y = clampi(y, 0, sim.N - 1)
		return sim.terrain[sim.idx(x, y)] == 3
	for j in range(1, sim.N):
		for i in range(1, sim.N):
			var mask := (1 if wet.call(i - 1, j - 1) else 0) | (2 if wet.call(i, j - 1) else 0) \
				| (4 if wet.call(i, j) else 0) | (8 if wet.call(i - 1, j) else 0)
			if mask == 0:
				continue
			var ids: Array = shore[mask]
			water.set_cell(Vector2i(i, j), ids[posmod(i * 7 + j * 13, ids.size())], Vector2i.ZERO)
	add_child(water)
	# cell (i, j) sits centred on the corner shared by map tiles (i-1, j-1) .. (i, j)
	water.position = iso(0, 0) - water.map_to_local(Vector2i.ZERO)


# ================================================================ lockstep
func _on_cmds(peer: int, t: int, cmds: Array) -> void:
	if not buffer.has(t):
		buffer[t] = {}
	buffer[t][peer] = cmds


func _on_checksum(peer: int, t: int, v: int) -> void:
	their_sums[[peer, t]] = v
	if my_sums.has(t) and my_sums[t] != v:
		desync = true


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


## The season on the ground: snow drifts in winter, fallen leaves in autumn, flowers in spring,
## dry grass in summer. Picked per tile from a fixed pattern, so they stay put; they fade in as the season comes.
var _detail_tex := {}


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


func _draw_ground_details() -> void:
	var gd := _ground_detail()
	if gd.is_empty() or float(gd[1]) <= 0.0:
		return
	var kind: String = gd[0]
	if not _detail_tex.has(kind):
		var arr := []
		for v in 4:
			arr.append(load("res://mods/core/sprites/tiles/season/%s_%d.png" % [kind, v]))
		_detail_tex[kind] = arr
	var texs: Array = _detail_tex[kind]
	var amount: float = gd[1]
	var dens: int = gd[2]
	var grass_only: bool = gd[3]
	var box := visible_tiles(_view_rect().grow(64))
	# zoomed far out there are a lot of tiles: thin them out
	if (box[1] - box[0]) * (box[3] - box[2]) > 9000:
		dens = dens / 2
	var mod := Color(1, 1, 1, amount)
	for ty in range(box[2], box[3] + 1):
		var row: int = ty * sim.N
		for tx in range(box[0], box[1] + 1):
			var tr: int = sim.terrain[row + tx]
			if tr == 3 or (grass_only and tr != 0):
				continue
			var h := ((tx * 73856093) ^ (ty * 19349663)) & 0xffff
			if h % 100 >= dens:
				continue
			draw_texture(texs[(h >> 7) % 4], iso(tx, ty) - Vector2(HALF_W, 0), mod)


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
	if sim == null or sim.season_ticks <= 0:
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
	return paused or (hud != null and hud.menu_open() and Settings.get_v("pause_in_menu"))


func send(cmd: Dictionary) -> void:
	pending.append(cmd)


func _process(delta: float) -> void:
	if sim == null:
		return
	var _tp := Time.get_ticks_usec()
	_process_inner(delta)
	_cursor_t += delta
	if _cursor_t > 0.05:
		_cursor_t = 0.0
		_update_cursor()
	_perf("process(sim)", _tp)


func _process_inner(delta: float) -> void:
	if vision:
		var _tv := Time.get_ticks_usec()
		vision.update(delta)
		# what's in sight on screen, tile by tile (more often while the camera is moving)
		_view_t += delta
		var vt := _view_tiles()
		if not vision.reveal_all and (_view_t > 0.2 or not _view_last.encloses(vt)):
			_view_t = 0.0
			_view_last = vt.grow(4)
			vision.update_view(_view_last.position.x, _view_last.position.y, _view_last.end.x, _view_last.end.y)
		if sim.winner != -2 or not sim.players[my_slot].alive:
			vision.reveal_all = true     # game over (or out of it): show the whole map
		_perf("vision", _tv)
	if sim and sim.season_ticks > 0 and Engine.get_process_frames() % 15 == 0:
		_apply_brightness()       # the season's colour, easing between seasons
	if is_paused():
		_camera_input(delta)
		queue_redraw()
		return
	acc += delta * (1.0 if Net.online else float(Settings.get_v("game_speed")))
	var dt := 1.0 / Sim.TPS
	var steps := 0
	waiting = false
	while acc >= dt and steps < 5:
		var t := sim.tick + 1
		if not _have_all(t):
			waiting = true
			acc = minf(acc, dt * 1.5)
			break
		Net.send_cmds(t + DELAY, pending)
		pending = []
		var row: Dictionary = buffer[t]
		var peers: Array = row.keys()
		peers.sort()
		_snapshot_positions()
		for p in peers:
			for c in row[p]:
				if typeof(c) == TYPE_DICTIONARY:
					sim.apply_cmd(p, c)
		buffer.erase(t)
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(sim):
					sim.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(sim):
					sim.apply_cmd(ai.peer, c)
		sim.step()
		_after_tick()
		steps += 1
		acc -= dt
		if sim.tick % 50 == 0:
			var cs := sim.checksum()
			my_sums[sim.tick] = cs
			Net.send_checksum(sim.tick, cs)
			for k in their_sums:
				if k[1] == sim.tick and their_sums[k] != cs:
					desync = true
	for ev in sim.events:
		if ev.slot == -1 or ev.slot == my_slot:
			messages.append([ev.msg, Time.get_ticks_msec()])
			_event_sound(ev)
	sim.events.clear()
	if sim.winner != -2 and not _end_played:
		_end_played = true
		Sfx.play("victory" if sim.is_winner(my_slot) else "defeat")
	selected = selected.filter(func(id): return sim.ents.has(id))
	_camera_input(delta)
	queue_redraw()


func _snapshot_positions() -> void:
	prev_pos.clear()
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e.k == "u":
			prev_pos[id] = Vector2(e.x, e.y)


# ================================================================ coordinates
func iso(x: float, y: float) -> Vector2:
	return Vector2((x - y) * HALF_W, (x + y) * HALF_H)


func world_to_tile(p: Vector2) -> Vector2:
	var a := p.x / HALF_W
	var b := p.y / HALF_H
	return Vector2((a + b) / 2.0, (b - a) / 2.0)


func unit_screen(e: Dictionary) -> Vector2:
	var cur := Vector2(e.x, e.y)
	var pos: Vector2 = cur
	if prev_pos.has(e.id):
		pos = (prev_pos[e.id] as Vector2).lerp(cur, clampf(acc * Sim.TPS, 0.0, 1.0))
	return iso(pos.x / Sim.M, pos.y / Sim.M)


func mouse_world() -> Vector2:
	return get_global_mouse_position()


# ================================================================ camera
func _camera_input(delta: float) -> void:
	var v := Vector2.ZERO
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	if not typing:
		if Input.is_action_pressed("cam_left"): v.x -= 1
		if Input.is_action_pressed("cam_right"): v.x += 1
		if Input.is_action_pressed("cam_up"): v.y -= 1
		if Input.is_action_pressed("cam_down"): v.y += 1
	var vp := get_viewport()
	if vp and Settings.edge_scroll and DisplayServer.window_is_focused():
		var m := vp.get_mouse_position()
		var sz := vp.get_visible_rect().size
		if m.x >= 0 and m.y >= 0 and m.x <= sz.x and m.y <= sz.y:
			if m.x < 6: v.x -= 1
			if m.x > sz.x - 6: v.x += 1
			if m.y < 6: v.y -= 1
			if m.y > sz.y - 6: v.y += 1
	cam.position += v * 700.0 * Settings.scroll_speed * delta / cam.zoom.x
	var lim := iso(sim.N, 0)
	cam.position.x = clampf(cam.position.x, -lim.x, lim.x)
	cam.position.y = clampf(cam.position.y, 0, iso(sim.N, sim.N).y)


# ================================================================ input
func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and (ev.keycode == KEY_SHIFT or ev.physical_keycode == KEY_SHIFT):
		shift_down = ev.pressed
	# menus get the mouse first; if it reaches _unhandled_input it's over the map
	if ev is InputEventMouseMotion:
		_over_world = false


func _exit_tree() -> void:
	Cursors.set_cursor("arrow")
	Mods.set_slot_colors([])


func _unhandled_input(ev: InputEvent) -> void:
	if sim == null:
		return
	if ev is InputEventMouseMotion:
		_over_world = true
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and mb.pressed:
			var zin := mb.button_index == MOUSE_BUTTON_WHEEL_UP
			if Settings.get_v("invert_zoom"):
				zin = not zin
			var f := 1.0 + 0.12 * float(Settings.get_v("zoom_speed"))
			zoom_level = clampf(zoom_level * (f if zin else 1.0 / f), 0.6, 4.0)
			_apply_zoom()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if placing != "":
					if Mods.data.buildings.get(placing, {}).get("line", false):
						_place_wall(mb.shift_pressed)
					else:
						_place_building(mb.shift_pressed)
				else:
					dragging = true
					_dbl = mb.double_click
					drag_start = mouse_world()
			elif dragging:
				dragging = false
				_finish_select(mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if placing != "" and wall_anchor.x >= 0:
				wall_anchor = Vector2i(-1, -1)
			elif placing != "":
				placing = ""
			else:
				_context_command()
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.keycode == KEY_ESCAPE:
			if hud.settings_open():
				return
			if hud.score_panel.visible:
				hud.score_panel.visible = false
			elif hud.big_map.visible:
				hud.close_big_map()
			elif hud.market.visible:
				hud.market.visible = false
			elif hud.tree.visible:
				hud.tree.visible = false
			elif placing != "" and wall_anchor.x >= 0:
				wall_anchor = Vector2i(-1, -1)
			elif placing != "":
				placing = ""
			else:
				hud.toggle_menu()
		elif ev.is_action("rotate_building") and placing != "":
			if can_rotate(placing):
				place_rot = 1 - place_rot
				Sfx.play("ui_click")
		elif ev.is_action("open_upgrades"):
			hud.toggle_tree()
		elif ev.is_action("delete_selected"):
			var mine := selected.filter(func(id): return sim.ents.has(id) and sim.ents[id].owner == my_slot)
			if mine.size() > 0:
				send({"t": "delete", "ids": mine})
		elif ev.is_action("select_capital"):
			_go_capital()
		elif ev.is_action("toggle_map"):
			hud.toggle_big_map()
		elif ev.is_action("call_to_arms"):
			call_to_arms()
		elif ev.is_action("idle_villager"):
			if next_idle_villager():
				Sfx.play("ui_select")
		elif ev.is_action("jump_alert"):
			if last_alert_pos != null:
				cam.position = last_alert_pos
		elif ev.is_action("toggle_pause"):
			if not Net.online:
				paused = not paused


## Villagers fight: the selected ones, or every villager if none are selected.
func call_to_arms() -> void:
	var vils := _my_selected_units().filter(func(id): return "civilian" in sim.udef(sim.ents[id]).get("tags", []))
	if vils.is_empty():
		send({"t": "to_arms", "all": true})
	else:
		send({"t": "to_arms", "ids": vils})
	Sfx.play("ui_command")


func back_to_work(all := false) -> void:
	if all:
		send({"t": "back_to_work", "all": true})
	else:
		send({"t": "back_to_work", "ids": _my_selected_units()})
	Sfx.play("ui_command")


## Select the next villager with nothing to do (cycling through them) and look at them.
func next_idle_villager() -> bool:
	var idle := []
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e.k == "u" and e.owner == my_slot and e.st == "idle" and int(sim.udef(e).get("carry", 0)) > 0:
			idle.append(id)
	if idle.is_empty():
		return false
	var at := -1
	if selected.size() == 1:
		at = idle.find(selected[0])
	var id: int = idle[(at + 1) % idle.size()]
	selected = [id]
	cam.position = unit_screen(sim.ents[id])
	return true


func _go_capital() -> void:
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e.k == "b" and e.owner == my_slot and sim.bdef(e).get("is_capital", false):
			selected = [id]
			cam.position = iso(e.tx + 1.5, e.ty + 1.5)
			return
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e.k == "u" and e.owner == my_slot and "leader" in sim.udef(e).get("tags", []):
			selected = [id]
			cam.position = unit_screen(e)
			return


# ================================================================ sounds and alerts
func _event_sound(ev: Dictionary) -> void:
	var m: String = ev.msg
	if ev.slot != my_slot and not m.contains("founded"):
		return
	if m.ends_with(" finished."):
		Sfx.play("build_done")
	elif m.begins_with("Researched") or m.contains("founded"):
		Sfx.play("research_done")
	elif m.contains("was destroyed"):
		Sfx.play("destroyed")
	elif m.begins_with("Your people are starving"):
		Sfx.play("alert")


# ================================================================ cursor and worker slots
const TOOL_CURSORS := {"chop": "axe", "mine": "pickaxe", "dig": "shovel", "pick": "sickle", "farm": "sickle",
	"hunt": "spear", "butcher": "spear"}

func _update_cursor() -> void:
	var want := "arrow"
	hover_id = 0
	if _over_world and placing == "" and not dragging and not hud.menu_open() and not hud.tree.visible:
		var tg := pick(mouse_world())
		if not tg.is_empty():
			hover_id = tg.id
			var units := _my_selected_units()
			if units.size() > 0:
				want = cursor_for(units, tg)
	Cursors.set_cursor(want)


## Which tool cursor to show for these units over this target.
func cursor_for(units: Array, tg: Dictionary) -> String:
	var ud := units.map(func(id): return sim.udef(sim.ents[id]))
	if tg.owner >= 0 and tg.owner != my_slot:
		return "sword" if ud.any(func(d): return float(d.get("attack", 0)) > 0) else "arrow"
	var can_gather: bool = ud.any(func(d): return int(d.get("carry", 0)) > 0)
	var can_build: bool = ud.any(func(d): return d.get("can_build", false))
	if tg.k == "r" and can_gather:
		var rd: Dictionary = Mods.data.resources.get(tg.type, {})
		if rd.get("huntable", false):
			return "spear"
		return TOOL_CURSORS.get(str(rd.get("action", "pick")), "sickle")
	if tg.k == "b" and tg.owner == my_slot:
		var bd: Dictionary = sim.bdef(tg)
		if not tg.done and can_build:
			return "hammer"
		if tg.done and bd.has("resource") and can_gather:
			return TOOL_CURSORS.get(str(bd.get("gather_action", "farm")), "sickle")
	return "arrow"


## Two little villager figures made from the villager sprite: one filled in, one just an outline.
func _make_slot_icons() -> void:
	var d: Dictionary = Mods.data.units.get("villager", {})
	var tex := Mods.tex(d.get("sprite", ""))
	if tex == null:
		return
	var src := tex.get_image()
	src.convert(Image.FORMAT_RGBA8)
	var fw := src.get_width() / maxi(1, int(d.get("frames", 5)))
	var fh := src.get_height() / maxi(1, int(d.get("rows", 1)))
	var frame := src.get_region(Rect2i(0, 0, fw, fh))
	var used := frame.get_used_rect()
	frame = frame.get_region(used.grow(2).intersection(Rect2i(0, 0, fw, fh)))
	var w := frame.get_width()
	var h := frame.get_height()
	var full := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var empty := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var solid := func(x: int, y: int) -> bool:
		return x >= 0 and y >= 0 and x < w and y < h and frame.get_pixel(x, y).a > 0.5
	for y in h:
		for x in w:
			if solid.call(x, y):
				full.set_pixel(x, y, Color8(246, 206, 112))
				empty.set_pixel(x, y, Color(0.55, 0.53, 0.5, 0.22))
			elif solid.call(x + 1, y) or solid.call(x - 1, y) or solid.call(x, y + 1) or solid.call(x, y - 1):
				full.set_pixel(x, y, Color8(46, 28, 16))
				empty.set_pixel(x, y, Color8(168, 164, 156))
	_slot_full = ImageTexture.create_from_image(full)
	_slot_empty = ImageTexture.create_from_image(empty)


## How many villager spots to show over a building: a farm's worker limit, or for a
## building site a sensible crew size (more builders can still help; they show as extra figures).
func worker_slots(b: Dictionary) -> Array:
	var bd: Dictionary = sim.bdef(b)
	if b.done:
		var mw := int(bd.get("max_workers", 0))
		if mw <= 0 or not bd.has("resource"):
			return []
		return [mw, sim.workers_at(b).size(), "Farmers"]
	var n := sim.workers_at(b).size()
	return [maxi(n, clampi(sim.size_of(b) * 2, 2, 6)), n, "Builders"]


func _draw_worker_slots(ci: CanvasItem) -> void:
	var b: Dictionary = sim.ents.get(hover_id, {})
	if b.is_empty() or b.k != "b" or b.owner != my_slot or _slot_full == null:
		return
	var info := worker_slots(b)
	if info.is_empty():
		return
	var slots: int = info[0]
	var filled: int = info[1]
	var top := to_screen(_building_top(b)) + Vector2(0, -44 if not b.done or b.queue.size() > 0 else -14)
	var iw := float(_slot_full.get_width())
	var ih := float(_slot_full.get_height())
	var gap := 2.0
	var total := slots * iw + (slots - 1) * gap
	var x0 := top.x - total / 2.0
	var y0 := top.y - ih
	var f := UITheme.font()
	var label := "%s %d / %d" % [info[2], filled, slots] if b.done else "%s: %d" % [info[2], filled]
	if b.has("soil"):
		label += "   Soil %d%%" % int(b.soil)
	var tw := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var pw := maxf(total, tw) + 14
	var plate := Rect2(top.x - pw / 2.0, y0 - 4, pw, ih + 22)
	ci.draw_rect(plate, Color(0.12, 0.08, 0.05, 0.82))
	ci.draw_rect(plate, Color8(150, 104, 52), false, 1.0)
	for i in slots:
		ci.draw_texture(_slot_full if i < filled else _slot_empty, Vector2(x0 + i * (iw + gap), y0))
	ci.draw_string(f, Vector2(top.x - tw / 2.0, y0 + ih + 14), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
		UITheme.GOLD if filled > 0 else UITheme.MUTED)


## Selected villagers with several buildings to put up: a dotted path through the sites, numbered in order.
func _draw_build_lists(ci: CanvasItem) -> void:
	var done := {}
	var f := UITheme.font()
	for id in selected:
		var u: Dictionary = sim.ents.get(id, {})
		if u.is_empty() or u.k != "u" or u.owner != my_slot or u.st != "build":
			continue
		var chain := [u.tgt]
		chain.append_array(u.get("bq", []))
		if chain.size() < 2:
			continue
		var key := str(chain)
		if done.has(key):
			continue
		done[key] = true
		var prev := to_screen(unit_screen(u))
		var n := 0
		for bid in chain:
			var b: Dictionary = sim.ents.get(bid, {})
			if b.is_empty() or b.done:
				continue
			n += 1
			var s := sim.size_of(b)
			var c := to_screen(iso(b.tx + s / 2.0, b.ty + s / 2.0))
			ci.draw_dashed_line(prev, c, Color(1, 0.86, 0.45, 0.85), 2.0, 8.0)
			ci.draw_circle(c, 11, Color8(46, 28, 16))
			ci.draw_circle(c, 9, Color8(240, 196, 100))
			var txt := str(n)
			var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			ci.draw_string(f, c + Vector2(-tw / 2.0, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color8(40, 24, 14))
			prev = c


## The tiles on screen (a rectangle in tile coordinates around the screen's diamond).
func _view_tiles() -> Rect2i:
	var v := _view_rect().grow(80)
	var cs := [world_to_tile(v.position), world_to_tile(Vector2(v.end.x, v.position.y)), world_to_tile(v.end), world_to_tile(Vector2(v.position.x, v.end.y))]
	var x0 := floori(minf(minf(cs[0].x, cs[1].x), minf(cs[2].x, cs[3].x)))
	var x1 := ceili(maxf(maxf(cs[0].x, cs[1].x), maxf(cs[2].x, cs[3].x)))
	var y0 := floori(minf(minf(cs[0].y, cs[1].y), minf(cs[2].y, cs[3].y)))
	var y1 := ceili(maxf(maxf(cs[0].y, cs[1].y), maxf(cs[2].y, cs[3].y)))
	return Rect2i(x0, y0, x1 - x0, y1 - y0)


func _view_rect() -> Rect2:
	var vp := get_viewport_rect().size / cam.zoom
	return Rect2(cam.position - vp / 2, vp)


## Runs once per simulation tick, only on this computer: sounds, attack and idle warnings.
## It only reads the simulation, so it can't cause a desync.
func _after_tick() -> void:
	var view := _view_rect().grow(40)
	var now := Time.get_ticks_msec()
	var combat: bool = Settings.get_v("combat_sounds")
	var work: bool = Settings.get_v("work_sounds")
	# units that were on screen and are gone have fallen
	if combat:
		for id in _on_screen:
			if not sim.ents.has(id):
				Sfx.play("death", -4.0, 0.1)
				break
	_on_screen.clear()
	var attacked_at = null
	var went_idle := false
	var new_units := 0
	for id in sim.order:
		var e: Dictionary = sim.ents[id]
		if e.k == "r":
			continue
		if id > _seen_id:
			_seen_id = id
			if e.k == "u" and e.owner == my_slot and sim.tick > 5:
				new_units += 1
		if e.owner == my_slot:
			var old: int = _my_hp.get(id, e.hp)
			if e.hp < old and attacked_at == null:
				attacked_at = unit_screen(e) if e.k == "u" else iso(e.tx + 1, e.ty + 1)
			_my_hp[id] = e.hp
			if e.k == "u" and sim.udef(e).get("can_build", false):
				var was: String = _my_st.get(id, e.st)
				if e.st == "idle" and was in ["gather", "build", "return"]:
					went_idle = true
				_my_st[id] = e.st
		if e.k != "u":
			continue
		var p := unit_screen(e)
		if not view.has_point(p):
			continue
		_on_screen[id] = true
		if e.act_tick != sim.tick:
			continue
		if e.st == "attack" and combat:
			if sim.stat(e, "range", 1) > 2.0:
				Sfx.play("arrow", -6.0, 0.15)
			else:
				Sfx.play("melee" if (id + sim.tick) % 2 == 0 else "melee2", -5.0, 0.15)
		elif work and e.st in ["gather", "build"]:
			match _work_action(e):
				"chop", "butcher": Sfx.play("chop", -12.0, 0.15)
				"mine", "dig": Sfx.play("mine", -13.0, 0.15)
				"build": Sfx.play("hammer", -11.0, 0.15)
				"farm", "pick": Sfx.play("farm", -14.0, 0.15)
	if new_units > 0:
		Sfx.play("trained", -4.0)
	if attacked_at != null and Settings.get_v("attack_alerts"):
		if not _view_rect().has_point(attacked_at) and now - _last_alert_ms > 20000:
			_last_alert_ms = now
			last_alert_pos = attacked_at
			messages.append(["You are under attack! (%s to look)" % Settings.key_name("jump_alert"), now])
			Sfx.play("alert")
	if went_idle and Settings.get_v("idle_alerts") and now - _last_idle_ms > 10000:
		_last_idle_ms = now
		messages.append(["A villager is idle. (%s to find)" % Settings.key_name("idle_villager"), now])
	# forget entities that are gone
	if sim.tick % 50 == 0:
		for id in _my_hp.keys():
			if not sim.ents.has(id):
				_my_hp.erase(id)
				_my_st.erase(id)


func pick(world: Vector2) -> Dictionary:
	var best := {}
	var best_d := UNIT_H * 0.45
	var fog := vision != null and not vision.reveal_all
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if e.k != "u":
			continue
		if fog and not vision.can_see(e):
			continue
		var p := unit_screen(e) + Vector2(0, -UNIT_H * 0.4)
		var d := p.distance_to(world)
		if d < best_d:
			best_d = d
			best = e
	if not best.is_empty():
		return best
	var t := world_to_tile(world)
	var ti := Vector2i(floori(t.x), floori(t.y))
	if sim.inb(ti.x, ti.y):
		var id: int = sim.occ[sim.idx(ti.x, ti.y)]
		if id != 0 and sim.ents.has(id):
			if fog and not vision.is_explored(ti.x, ti.y):
				return {}
			return sim.ents[id]
	return {}


func _finish_select(add: bool) -> void:
	var a := drag_start
	var b := mouse_world()
	var r := Rect2(a, b - a).abs()
	var picked := []
	if r.size.length() < 6:
		var e := pick(b)
		if not e.is_empty():
			picked = [e.id]
			if _dbl and e.k == "b" and e.owner == my_slot and sim.bdef(e).get("wall", false):
				picked = connected_wall(e)
			# double-click a unit: every one of that kind on screen
			elif _dbl and e.k == "u" and e.owner == my_slot:
				var view := _view_rect()
				picked = []
				for id in sim.active:
					var u: Dictionary = sim.ents[id]
					if u.k == "u" and u.owner == my_slot and u.type == e.type and view.has_point(unit_screen(u)):
						picked.append(id)
	else:
		for id in sim.active:
			var e: Dictionary = sim.ents[id]
			if e.k == "u" and e.owner == my_slot and r.has_point(unit_screen(e) + Vector2(0, -UNIT_H * 0.3)):
				picked.append(id)
	if add:
		for id in picked:
			if not id in selected:
				selected.append(id)
	else:
		selected = picked
	if picked.size() > 0 and sim.ents[picked[0]].owner == my_slot:
		Sfx.play("ui_select")


## Every wall piece, gate and tower joined to this one (4-way neighbours, same owner).
func connected_wall(start: Dictionary) -> Array:
	var seen := {start.id: true}
	var todo := [start]
	var out := [start.id]
	while todo.size() > 0 and out.size() < 800:
		var e: Dictionary = todo.pop_back()
		for o in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
			var x: int = e.tx + o.x
			var y: int = e.ty + o.y
			if not sim.inb(x, y):
				continue
			var n: Dictionary = sim.ents.get(sim.occ[sim.idx(x, y)], {})
			if n.is_empty() or seen.has(n.id) or n.k != "b" or n.owner != start.owner or not sim.bdef(n).get("wall", false):
				continue
			seen[n.id] = true
			out.append(n.id)
			todo.append(n)
	return out


func _my_selected_units() -> Array:
	return selected.filter(func(id): return sim.ents.has(id) and sim.ents[id].k == "u" and sim.ents[id].owner == my_slot)


func _context_command() -> void:
	var w := mouse_world()
	var t := world_to_tile(w)
	var ti := Vector2i(floori(t.x), floori(t.y))
	var units := _my_selected_units()
	if units.is_empty():
		# a selected own building: set rally point
		for id in selected:
			var b: Dictionary = sim.ents.get(id, {})
			if not b.is_empty() and b.k == "b" and b.owner == my_slot and sim.bdef(b).has("trains"):
				send({"t": "rally", "b": id, "x": ti.x, "y": ti.y})
				click_marks.append([w, Time.get_ticks_msec()])
		return
	var tg := pick(w)
	click_marks.append([w, Time.get_ticks_msec()])
	Sfx.play("ui_command")
	if not tg.is_empty():
		if tg.owner >= 0 and tg.owner != my_slot:
			send({"t": "attack", "ids": units, "tgt": tg.id})
			return
		var gatherers := units.filter(func(id): return sim.udef(sim.ents[id]).get("carry", 0) > 0)
		var builders := units.filter(func(id): return sim.udef(sim.ents[id]).get("can_build", false))
		var others := units.filter(func(id): return not id in gatherers)
		if tg.k == "r" or (tg.k == "b" and tg.owner == my_slot and tg.done and sim.bdef(tg).has("resource")):
			var mw := int(sim.bdef(tg).get("max_workers", 0)) if tg.k == "b" else 0
			if mw > 0 and gatherers.size() > 0:
				var there: Array = sim.claims.get(tg.id, [])
				var room := mw - there.filter(func(id): return not id in gatherers).size()
				if room <= 0:
					messages.append(["This %s is full (%s)." % [sim.bdef(tg).get("name", "farm").to_lower(),
						"one villager works it" if mw == 1 else "%d villagers max" % mw], Time.get_ticks_msec()])
					Sfx.play("ui_error")
				elif gatherers.size() > room:
					messages.append(["Only %d more can work this %s." % [room, sim.bdef(tg).get("name", "farm").to_lower()], Time.get_ticks_msec()])
			if gatherers.size() > 0:
				send({"t": "gather", "ids": gatherers, "tgt": tg.id})
			if others.size() > 0:
				send({"t": "move", "ids": others, "x": ti.x, "y": ti.y})
			return
		# archers into a tower
		if tg.k == "b" and tg.owner == my_slot and tg.done and int(sim.bdef(tg).get("garrison", 0)) > 0:
			var fits := units.filter(func(id): return sim.unit_fits(tg, sim.ents[id]))
			if fits.size() > 0:
				var room: int = int(sim.bdef(tg).get("garrison", 0)) - tg.get("garrison", []).size()
				if room <= 0:
					messages.append(["This tower is full (%d inside)." % int(sim.bdef(tg).garrison), Time.get_ticks_msec()])
					Sfx.play("ui_error")
					return
				send({"t": "garrison", "ids": fits.slice(0, room), "tgt": tg.id})
				if fits.size() > room:
					messages.append(["Only %d more fit in this tower." % room, Time.get_ticks_msec()])
				var rest := units.filter(func(id): return not id in fits.slice(0, room))
				if rest.size() > 0:
					send({"t": "move", "ids": rest, "x": ti.x, "y": ti.y})
				return
		if tg.k == "b" and tg.owner == my_slot and not tg.done and builders.size() > 0:
			send({"t": "work", "ids": builders, "tgt": tg.id})
			var rest := units.filter(func(id): return not id in builders)
			if rest.size() > 0:
				send({"t": "move", "ids": rest, "x": ti.x, "y": ti.y})
			return
	send({"t": "move", "ids": units, "x": ti.x, "y": ti.y})


func start_placing(type: String) -> void:
	placing = type
	wall_anchor = Vector2i(-1, -1)


## Tiles of a wall from a to b: a 4-connected line (every step goes along x or y, never
## diagonally), so the wall has no gaps units could slip through.
static func line_tiles(a: Vector2i, b: Vector2i, max_len := 150) -> Array:
	var out := [a]
	var dx := absi(b.x - a.x)
	var dy := absi(b.y - a.y)
	var sx := signi(b.x - a.x)
	var sy := signi(b.y - a.y)
	var ix := 0
	var iy := 0
	var x := a.x
	var y := a.y
	while (ix < dx or iy < dy) and out.size() < max_len:
		var step_x: bool
		if dy == 0 or iy >= dy:
			step_x = true
		elif dx == 0 or ix >= dx:
			step_x = false
		else:
			step_x = (0.5 + ix) / dx < (0.5 + iy) / dy
		if step_x:
			x += sx
			ix += 1
		else:
			y += sy
			iy += 1
		out.append(Vector2i(x, y))
	return out


## Which neighbours of a tile are wall pieces of this player (bits: 1 N, 2 E, 4 S, 8 W).
## extra: tiles of a wall being previewed, counted as walls too.
func wall_mask(x: int, y: int, slot: int, extra := {}) -> int:
	var m := 0
	var bit := 1
	for o in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var t := Vector2i(x + o.x, y + o.y)
		if extra.has(t):
			m |= bit
		elif sim.inb(t.x, t.y):
			var n: Dictionary = sim.ents.get(sim.occ[sim.idx(t.x, t.y)], {})
			if not n.is_empty() and n.k == "b" and n.owner == slot and sim.bdef(n).get("wall", false):
				m |= bit
		bit <<= 1
	return m


## The wall pieces a click right now would place: the line from the first click to the cursor,
## minus tiles where it can't go. Returns [tiles in the line, tiles that can be built].
func wall_plan() -> Array:
	var pt := _placement_tile()
	var a := wall_anchor if wall_anchor.x >= 0 else pt
	var tiles := line_tiles(a, pt)
	var ok := tiles.filter(func(t): return sim.can_place(my_slot, placing, t.x, t.y))
	return [tiles, ok]


func _place_wall(keep: bool) -> void:
	var pt := _placement_tile()
	var builders := _my_selected_units().filter(func(id): return sim.can_unit_build(sim.ents[id], placing))
	if builders.is_empty():
		placing = ""
		return
	if wall_anchor.x < 0:
		# first click: start of the wall
		if not sim.inb(pt.x, pt.y):
			return
		wall_anchor = pt
		Sfx.play("ui_place")
		return
	var plan := wall_plan()
	var ok: Array = plan[1]
	if ok.is_empty():
		messages.append(["Can't build a wall there.", Time.get_ticks_msec()])
		Sfx.play("ui_error")
		return
	if not sim.can_afford(my_slot, sim.build_cost(my_slot, placing)):
		messages.append(["Not enough resources.", Time.get_ticks_msec()])
		Sfx.play("ui_error")
		return
	send({"t": "wall", "ids": builders, "b": placing, "pts": ok.map(func(t): return [t.x, t.y]), "q": keep})
	Sfx.play("ui_place")
	if keep:
		wall_anchor = pt      # shift: carry on from here (for corners)
	else:
		placing = ""
		wall_anchor = Vector2i(-1, -1)


func _placement_tile() -> Vector2i:
	var n := int(Mods.data.buildings[placing].get("size", 1))
	var t := world_to_tile(mouse_world())
	return Vector2i(floori(t.x - n / 2.0 + 0.5), floori(t.y - n / 2.0 + 0.5))


func _place_building(keep: bool) -> void:
	var pt := _placement_tile()
	var builders := _my_selected_units().filter(func(id): return sim.can_unit_build(sim.ents[id], placing))
	if builders.is_empty():
		placing = ""
		return
	var cost: Dictionary = sim.build_cost(my_slot, placing)
	if not sim.can_place(my_slot, placing, pt.x, pt.y):
		messages.append(["Can't build there.", Time.get_ticks_msec()])
		Sfx.play("ui_error")
		return
	if not sim.can_afford(my_slot, cost):
		messages.append(["Not enough resources.", Time.get_ticks_msec()])
		Sfx.play("ui_error")
		return
	# shift: queue it after what they're already building
	send({"t": "build", "ids": builders, "b": placing, "x": pt.x, "y": pt.y, "q": keep, "r": place_rot if can_rotate(placing) else 0})
	Sfx.play("ui_place")
	if not keep:
		placing = ""


# ================================================================ drawing
var perf_us: Dictionary = {}

func _perf(key: String, t0: int) -> void:
	perf_us[key] = perf_us.get(key, 0) + Time.get_ticks_usec() - t0


func _draw() -> void:
	# winter: a layer of snow over the land (and ice on the water), easing in and out with the season
	var snow := snow_amount()
	if snow > 0.0:
		draw_rect(_view_rect().grow(300), Color(0.94, 0.97, 1.0, 0.34 * snow))
	_draw_ground_details()
	_draw_stains(_view_rect().grow(60))
	if sim == null:
		return
	var _t0 := Time.get_ticks_usec()
	var vp := get_viewport_rect().size / cam.zoom
	var view := Rect2(cam.position - vp / 2 - Vector2(140, 140), vp + Vector2(280, 280))
	_perf("tiles", _t0)
	_t0 = Time.get_ticks_usec()
	# selection rings under everything standing
	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty():
			continue
		var col := Color(0.4, 1, 0.4) if e.owner == my_slot else (Color(1, 0.4, 0.4) if e.owner >= 0 else Color(1, 1, 0.6))
		if e.k == "u":
			_ellipse(unit_screen(e), 9, col)
		else:
			var n := sim.size_of(e)
			var pts := PackedVector2Array([iso(e.tx, e.ty), iso(e.tx + n, e.ty), iso(e.tx + n, e.ty + n), iso(e.tx, e.ty + n), iso(e.tx, e.ty)])
			draw_polyline(pts, col, 1.0)

	var list := []
	var big := view.grow(200)
	# what's on screen: on a big map it's cheaper to look up the tiles in view than to check every tree
	var cand: Array = sim.order
	var c0: Vector2 = world_to_tile(big.position)
	var c1: Vector2 = world_to_tile(big.position + Vector2(big.size.x, 0))
	var c2: Vector2 = world_to_tile(big.end)
	var c3: Vector2 = world_to_tile(big.position + Vector2(0, big.size.y))
	var x0 := clampi(floori(minf(minf(c0.x, c1.x), minf(c2.x, c3.x))) - 2, 0, sim.N - 1)
	var x1 := clampi(ceili(maxf(maxf(c0.x, c1.x), maxf(c2.x, c3.x))) + 2, 0, sim.N - 1)
	var y0 := clampi(floori(minf(minf(c0.y, c1.y), minf(c2.y, c3.y))) - 2, 0, sim.N - 1)
	var y1 := clampi(ceili(maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y))) + 2, 0, sim.N - 1)
	if (x1 - x0 + 1) * (y1 - y0 + 1) < sim.order.size():
		var seen := {}
		cand = []
		for ty in range(y0, y1 + 1):
			var row := ty * sim.N
			for tx in range(x0, x1 + 1):
				var oid: int = sim.occ[row + tx]
				if oid != 0 and not seen.has(oid):
					seen[oid] = true
					cand.append(oid)
		# units: from the who-is-where grid, only the cells in view (a few hundred, not thousands)
		var cell := float(Sim.CELL)
		for gy in range(floori(y0 / cell) - 1, floori(y1 / cell) + 2):
			for gx in range(floori(x0 / cell) - 1, floori(x1 / cell) + 2):
				for id in sim._grid.get(Vector2i(gx, gy), []):
					if not seen.has(id):
						seen[id] = true
						cand.append(id)
	var fog := vision != null and not vision.reveal_all
	for id in cand:
		if not sim.ents.has(id):
			continue
		var e: Dictionary = sim.ents[id]
		# enemies you can't see right now (in the fog) aren't drawn
		if fog and e.k != "r" and not vision.can_see(e):
			continue
		var depth: float
		if e.k == "u":
			if not big.has_point(iso(e.x / float(Sim.M), e.y / float(Sim.M))):
				continue
			depth = (e.x + e.y) / float(Sim.M)
		else:
			var n := sim.size_of(e)
			if not big.has_point(iso(e.tx + n * 0.5, e.ty + n * 0.5)):
				continue
			depth = e.tx + e.ty + n
		list.append([depth, id])
	list.sort_custom(func(a, b): return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	for it in list:
		var e: Dictionary = sim.ents[it[1]]
		if e.k == "u":
			_draw_unit(e, view)
		else:
			_draw_static(e, view)

	_perf("entities", _t0)
	_t0 = Time.get_ticks_usec()
	# arrows / stones
	for s in sim.shots:
		var age: float = (sim.tick - s[2] + acc * Sim.TPS) / 4.0
		if age > 1.0:
			continue
		var a := iso(s[0].x / float(Sim.M), s[0].y / float(Sim.M)) + Vector2(0, -14)
		var b := iso(s[1].x / float(Sim.M), s[1].y / float(Sim.M)) + Vector2(0, -10)
		var p := a.lerp(b, age) + Vector2(0, -sin(age * PI) * 14)
		var dir := (b - a).normalized() * 4
		draw_line(p - dir, p + dir, Color(0.25, 0.18, 0.12), 1.0)

	# fog of war: one pixel per tile, laid over the map as diamonds (black = never explored,
	# dimmed = explored but out of sight right now)
	if fog:
		draw_set_transform_matrix(Transform2D(Vector2(HALF_W, HALF_H), Vector2(-HALF_W, HALF_H), Vector2.ZERO))
		draw_texture_rect(vision.fog_main_tex, Rect2(0, 0, sim.N, sim.N), false)
		draw_set_transform_matrix(Transform2D.IDENTITY)

	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k == "b" and e.done and sim.stat(e, "attack", 0) > 0 and selected.size() <= 12:
			var n := sim.size_of(e)
			_range_ring(Vector2(e.tx + n / 2.0, e.ty + n / 2.0), sim.stat(e, "range", 5), Mods.team_color(e.owner))
	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k != "r" and e.owner >= 0:
			_hp_bar(e)

	# placement ghost
	if placing != "" and Mods.data.buildings[placing].get("line", false):
		_draw_wall_ghost()
	elif placing != "":
		var d: Dictionary = Mods.data.buildings[placing]
		var n := int(d.get("size", 1))
		var pt := _placement_tile()
		var ok := sim.can_place(my_slot, placing, pt.x, pt.y)
		var farm := d.has("resource")
		var here := sim.soil_of_area(pt.x, pt.y, n) if farm else 0
		var ppath: String = d.sprites[2]
		var gt: Array = []
		if int(d.get("span", 1)) > 1:
			gt = sim.gate_tiles(my_slot, placing, pt.x, pt.y, place_rot)
			if gt.size() < 2:
				gt = sim.gate_tiles(my_slot, placing, pt.x, pt.y, 1 - place_rot)
		if gt.size() == 2:
			var gtex := Mods.team_tex(civ_art(my_slot, str(d.wide_sprites[2]) % (0 if gt[1].x != gt[0].x else 1)), Mods.team_color(my_slot))
			if gtex:
				draw_texture(gtex, sprite_pos(gt[0].x, gt[0].y, 2, gtex), Color(1, 1, 1, 0.6))
			for t in gt:
				var cell := PackedVector2Array([iso(t.x, t.y), iso(t.x + 1, t.y), iso(t.x + 1, t.y + 1), iso(t.x, t.y + 1)])
				draw_colored_polygon(cell, Color(0.2, 1, 0.2, 0.25))
		elif d.has("connect_sprites"):
			ppath = str(d.connect_sprites[2]) % wall_mask(pt.x, pt.y, my_slot)
		if farm and d.has("soil_sprites"):
			var ss: Array = d.soil_sprites
			ppath = ss[clampi(here * ss.size() / 101, 0, ss.size() - 1)]
		var tex := Mods.team_tex(civ_art(my_slot, ppath), Mods.team_color(my_slot))
		if tex and gt.size() < 2:
			_draw_tex(tex, sprite_pos(pt.x, pt.y, n, tex), place_rot == 1 and can_rotate(placing), Color(1, 1, 1, 0.6) if ok else Color(1, 0.3, 0.3, 0.6))
		# tile grid around the cursor, only while placing
		var gr := 9 if farm else 7
		for gy in range(pt.y - gr, pt.y + n + gr):
			for gx in range(pt.x - gr, pt.x + n + gr):
				if not sim.inb(gx, gy):
					continue
				var dd := maxi(maxi(pt.x - gx, gx - (pt.x + n - 1)), maxi(pt.y - gy, gy - (pt.y + n - 1)))
				var a := clampf(0.35 - dd * 0.045, 0.0, 0.35)
				if a <= 0.0:
					continue
				var blocked: bool = sim.terrain[sim.idx(gx, gy)] == 3 or sim.occ[sim.idx(gx, gy)] != 0
				var cell := PackedVector2Array([iso(gx, gy), iso(gx + 1, gy), iso(gx + 1, gy + 1), iso(gx, gy + 1), iso(gx, gy)])
				if farm and not blocked:
					# soil map: red = poor, yellow = average, green = rich
					draw_colored_polygon(cell, soil_color(sim.soil[sim.idx(gx, gy)], a * 1.4))
				if blocked:
					draw_colored_polygon(cell, Color(1, 0.3, 0.2, a * 0.5))
				draw_polyline(cell, Color(1, 1, 1, a), 1.0)
		var pts := PackedVector2Array([iso(pt.x, pt.y), iso(pt.x + n, pt.y), iso(pt.x + n, pt.y + n), iso(pt.x, pt.y + n)])
		draw_colored_polygon(pts, Color(0.2, 1, 0.2, 0.25) if ok else Color(1, 0.2, 0.2, 0.3))
		if d.get("needs_ruin", false):
			_draw_ruin_targets(pt)
		if float(d.get("attack", 0)) > 0:
			_range_ring(Vector2(pt.x + n / 2.0, pt.y + n / 2.0), sim.pstat(my_slot, "building:" + placing, "range", float(d.get("range", 5))), Mods.team_color(my_slot))

	var now := Time.get_ticks_msec()
	click_marks = click_marks.filter(func(c): return now - c[1] < 500)
	for c in click_marks:
		var k: float = 1.0 - (now - c[1]) / 500.0
		_ellipse(c[0], 4 + 6 * k, Color(1, 1, 0.5, k))

	_perf("rest", _t0)
	if dragging:
		var r := Rect2(drag_start, mouse_world() - drag_start).abs()
		if r.size.length() > 6:
			draw_rect(r, Color(1, 1, 1, 0.12), true)
			draw_rect(r, Color(1, 1, 1, 0.7), false, 1.0)


## Wall preview: every piece of the line from the first click to the cursor, joined up,
## green where it can go and red where it can't.
func _draw_wall_ghost() -> void:
	var d: Dictionary = Mods.data.buildings[placing]
	var plan := wall_plan()
	var tiles: Array = plan[0]
	var extra := {}
	for t in tiles:
		extra[t] = true
	var cost: Dictionary = sim.build_cost(my_slot, placing)
	var res: Dictionary = sim.players[my_slot].res
	var can_n := 1 << 30
	for r in cost:
		if int(cost[r]) > 0:
			can_n = mini(can_n, int(res.get(r, 0)) / int(cost[r]))
	var order := tiles.duplicate()
	order.sort_custom(func(a, b): return a.x + a.y < b.x + b.y if a.x + a.y != b.x + b.y else a.x < b.x)
	var ok_set := {}
	var k := 0
	for t in plan[1]:
		ok_set[t] = k < can_n     # pieces past what you can pay for show red too
		k += 1
	for t in order:
		if not sim.inb(t.x, t.y):
			continue
		var ok: bool = ok_set.get(t, false)
		var mine_already := not sim.wall_piece_at(my_slot, t.x, t.y).is_empty()
		var pts := PackedVector2Array([iso(t.x, t.y), iso(t.x + 1, t.y), iso(t.x + 1, t.y + 1), iso(t.x, t.y + 1)])
		draw_colored_polygon(pts, Color(0.2, 1, 0.2, 0.3) if ok or mine_already else Color(1, 0.2, 0.2, 0.35))
		if mine_already:
			continue
		var tex := Mods.team_tex(civ_art(my_slot, str(d.connect_sprites[2]) % wall_mask(t.x, t.y, my_slot, extra)), Mods.team_color(my_slot))
		if tex:
			draw_texture(tex, iso(t.x, t.y) - Vector2(HALF_W, tex.get_height() - 2 * HALF_H),
				Color(0.75, 1, 0.75, 0.7) if ok else Color(1, 0.35, 0.3, 0.6))
	if wall_anchor.x >= 0:
		_ellipse(iso(wall_anchor.x + 0.5, wall_anchor.y + 0.5), 10, Color(1, 1, 0.5, 0.9))


## The archers inside a tower, drawn with their own sprites standing on the roof. The front
## battlements are drawn again over their legs, so they look out from behind the parapet.
## They turn towards what they shoot at and draw their bows when they fire.
var _roof_cache: Dictionary = {}


## Where a tower's roof is in its image: [row of the roof's left/right corners, half its width, how far
## the archers stand sunk behind the parapet]. Worked out from the picture unless the building says.
func _roof_of(t: Texture2D, d: Dictionary) -> Array:
	if d.has("lookout"):
		return [float(d.lookout.side_row), float(d.lookout.half_w), float(d.lookout.get("sink", 12))]
	if _roof_cache.has(t):
		return _roof_cache[t]
	var out := [30.0, 18.0, 12.0]
	var img := t.get_image()
	if img:
		var w := img.get_width()
		var cx := w / 2
		# half the width of the tower's shaft, measured a little above the ground
		var y0 := int(img.get_height() - w / (2.0 * HALF_W) * 2 * HALF_H - 10)   # just above the ground apron
		var hw := 0
		while cx + hw + 1 < w and img.get_pixel(cx + hw + 1, y0).a > 0.5:
			hw += 1
		var side := img.get_height()
		for x in [cx - hw + 2, cx + hw - 2]:
			for y in img.get_height():
				if img.get_pixel(x, y).a > 0.5:
					side = mini(side, y)
					break
		out = [float(side) + 2.0, float(hw), 12.0]
	_roof_cache[t] = out
	return out


func _draw_garrison(e: Dictionary, tower_tex: Texture2D, img_pos: Vector2) -> void:
	var g: Array = e.garrison
	var roof := _roof_of(tower_tex, sim.bdef(e))
	var side_row: float = roof[0]
	var hw: float = roof[1]
	var sink: float = roof[2]
	var cx := tower_tex.get_width() / 2.0
	# the front edge of the roof: a V, lowest in the middle (iso slope 1/2)
	var front := func(dx: float) -> float: return side_row + (hw - absf(dx)) * 0.5
	# two at the back, two at the front, back ones drawn first
	var spots := [[-0.62, -0.05], [0.62, -0.05], [-0.22, 0.18], [0.22, 0.18]]
	for i in g.size():
		var u: Dictionary = g[i]
		var sp: Array = spots[i % spots.size()]
		var d: Dictionary = sim.udef(u)
		var tex := Mods.team_tex_slot(civ_art(u.owner, d.get("sprite", "")), u.owner)
		if tex == null:
			continue
		var frames := maxi(1, int(d.get("frames", 5)))
		var fw := tex.get_width() / frames
		var fh := tex.get_height() / maxi(1, int(d.get("rows", 1)))
		var f := 3 if sim.tick - int(u.get("act_tick", -100)) < 4 else 0
		f = mini(f, frames - 1)
		var dx: float = sp[0] * hw
		var feet := Vector2(img_pos.x + cx + dx, img_pos.y + side_row + sp[1] * hw + sink)
		var region := Rect2(f * fw, 0, fw, fh)
		if int(u.get("face", 1)) < 0:
			draw_set_transform(feet, 0, Vector2(-1, 1))
			draw_texture_rect_region(tex, Rect2(-fw / 2.0, -fh, fw, fh), region)
			draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		else:
			draw_texture_rect_region(tex, Rect2(feet.x - fw / 2.0, feet.y - fh, fw, fh), region)
	# a roof over the lookout: its front edge goes back over the archers' heads
	var look: Dictionary = sim.bdef(e).get("lookout", {})
	if look.has("eave_row"):
		var er := float(look.eave_row)
		var ehw := float(look.eave_half_w)
		for x in range(int(cx - ehw - 1), int(cx + ehw + 2)):
			var line := er + (ehw - absf(x + 0.5 - cx)) * 0.5
			var src := Rect2(x, line - 16, 1, 18)
			draw_texture_rect_region(tower_tex, Rect2(img_pos + src.position, src.size), src)
	# the front battlements and the top of the walls below them, drawn over the archers' legs
	var x0 := int(cx - hw - 1)
	var x1 := int(cx + hw + 1)
	for x in range(x0, x1 + 1):
		var top: float = front.call(x + 0.5 - cx) - 4.0
		var src := Rect2(x, top, 1, sink + 26)
		draw_texture_rect_region(tower_tex, Rect2(img_pos + src.position, src.size), src)


## While placing an Outpost: every free ruin gets a yellow ring of ground where an outpost can go;
## the one this spot would claim is outlined brighter.
func _draw_ruin_targets(pt: Vector2i) -> void:
	var reach := int(Mods.data.game.get("ruins", {}).get("claim_range", 2))
	var target := sim.ruin_for_outpost(pt.x, pt.y)
	for id in sim.ruins:
		var r: Dictionary = sim.ents.get(id, {})
		if r.is_empty() or not sim.ent(int(r.get("site", 0))).is_empty():
			continue
		var n := sim.size_of(r)
		var a := Vector2(r.tx - reach, r.ty - reach)
		var b := Vector2(r.tx + n + reach, r.ty + n + reach)
		var pts := PackedVector2Array([iso(a.x, a.y), iso(b.x, a.y), iso(b.x, b.y), iso(a.x, b.y), iso(a.x, a.y)])
		var hot: bool = not target.is_empty() and target.id == r.id
		draw_colored_polygon(pts.slice(0, 4), Color(1, 0.9, 0.3, 0.16 if hot else 0.07))
		draw_polyline(pts, Color(1, 0.9, 0.3, 0.95 if hot else 0.45), 2.0 if hot else 1.0)


## Smoke curling up from a heated home in winter.
func _draw_smoke(e: Dictionary) -> void:
	var top := _building_top(e) + Vector2(6, 4)
	var t: float = Time.get_ticks_msec() / 1000.0 + float(e.id) * 0.61
	for k in 4:
		var ph := fmod(t * 0.45 + k * 0.25, 1.0)
		var p := top + Vector2(sin(ph * 5.0 + e.id) * 3.0 + ph * 8.0, -ph * 26.0)
		draw_circle(p, 2.0 + ph * 4.0, Color(0.78, 0.78, 0.8, 0.5 * (1.0 - ph)))


## A claimed ruin flies a small flag in its holder's colour.
func _draw_claim_flag(e: Dictionary) -> void:
	var base := iso(e.tx + 0.35, e.ty + 0.35)
	var col := Mods.team_color(int(e.claim))
	draw_line(base, base + Vector2(0, -30), Color8(70, 48, 30), 2.0)
	draw_colored_polygon(PackedVector2Array([base + Vector2(1, -30), base + Vector2(14, -26), base + Vector2(1, -21)]), col)
	draw_polyline(PackedVector2Array([base + Vector2(1, -30), base + Vector2(14, -26), base + Vector2(1, -21)]), Color8(40, 26, 16), 1.0)


## The ground a tower can shoot over: a circle on the map (an ellipse on screen), lightly filled.
func _range_ring(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in 64:
		var a := TAU * k / 64.0
		pts.append(iso(c.x + cos(a) * r, c.y + sin(a) * r))
	draw_colored_polygon(pts, Color(col.r, col.g, col.b, 0.10))
	pts.append(pts[0])
	draw_polyline(pts, Color(1, 1, 1, 0.75), 2.0)
	draw_polyline(pts, Color(col.r, col.g, col.b, 0.9), 1.0)


func _ellipse(c: Vector2, r: float, col: Color) -> void:
	draw_set_transform(c, 0, Vector2(1, 0.5))
	draw_arc(Vector2.ZERO, r, 0, TAU, 24, col, 1.5)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)


func _draw_unit(e: Dictionary, view: Rect2) -> void:
	var p := unit_screen(e)
	if not view.has_point(p):
		return
	var d: Dictionary = sim.udef(e)
	var tex := Mods.team_tex_slot(civ_art(e.owner, d.get("sprite", "")), e.owner)
	if tex == null:
		draw_circle(p + Vector2(0, -6), 5, Mods.team_color(e.owner))
		return
	var frames := maxi(1, int(d.get("frames", 5)))
	var fw := tex.get_width() / frames
	var fh := tex.get_height() / maxi(1, int(d.get("rows", 1)))
	var foot := fh / 10.0   # feet sit just above the bottom of the frame
	var f := 0
	var since: int = sim.tick - e.act_tick
	match e.st:
		"move":
			f = 1 + int((sim.tick / 2 + e.id) % 2)
		"attack":
			if since < 3:
				f = 3
			elif not e.path.is_empty():
				f = 1 + int((sim.tick / 2 + e.id) % 2)
		"gather", "build":
			if since < 2:
				f = 4 if (sim.tick / 3 + e.id) % 2 == 0 else 0
			elif not e.path.is_empty():
				f = 1 + int((sim.tick / 2 + e.id) % 2)
		"return":
			if not e.path.is_empty():   # standing still while waiting for a drop-off
				f = 1 + int((sim.tick / 2 + e.id) % 2)
	f = mini(f, frames - 1)
	var row := 0
	# job animations: farming, chopping, mining, digging, building, picking, hunting, butchering
	var act := _work_action(e) if Settings.get_v("unit_animations") else ""
	var rows: Dictionary = d.get("anim_rows", {})
	if act != "" and rows.has(act):
		row = int(rows[act])
		f = int(Time.get_ticks_msec() / 140 + e.id * 3) % maxi(1, int(d.get("anim_frames", 4)))
	var region := Rect2(f * fw, row * fh, fw, fh)
	var cold: bool = e.get("cold", false)
	var mad: bool = e.st == "cannibal" or e.st == "feast"
	if e.st == "feast" and not e.get("body", {}).is_empty():
		if Settings.get_v("blood"):
			var span := maxf(1.0, float(int(e.get("feast_until", 0)) - int(e.get("feast_from", 0))))
			var grow := clampf(float(sim.tick - int(e.get("feast_from", sim.tick))) / span, 0.0, 1.0)
			_draw_blood_pool(iso(float(e.body.x) / Sim.M, float(e.body.y) / Sim.M) + Vector2(0, 5), e.id, 0.8 + 0.4 * grow, 1.0)
		_draw_body(e.body, e.owner)
	if mad:
		cold = true
		cold_tint = Color(1.3, 0.72, 0.68)
	else:
		cold_tint = Color(0.72, 0.86, 1.25)
	if e.face < 0:
		draw_set_transform(p, 0, Vector2(-1, 1))
		draw_texture_rect_region(tex, Rect2(-fw / 2.0, -fh + foot, fw, fh), region, cold_tint if cold else Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	else:
		draw_texture_rect_region(tex, Rect2(p.x - fw / 2.0, p.y - fh + foot, fw, fh), region, cold_tint if cold else Color.WHITE)
	if int(e.get("bloody_until", 0)) > sim.tick and Settings.get_v("blood"):
		_draw_bloodied(e, p, fh, foot)
	if cold:
		# breath clouds puffing in the cold
		var ph := fmod(Time.get_ticks_msec() / 900.0 + e.id * 0.37, 1.0)
		if ph < 0.6:
			var bp := p + Vector2(5 * e.face + ph * 6 * e.face, -fh * 0.8 - ph * 5)
			draw_circle(bp, 1.5 + ph * 2.0, Color(1, 1, 1, 0.55 * (1.0 - ph / 0.6)))
	# carrying a load home: show it on the shoulder
	if e.carry_n > 0 and act == "" and d.has("carry_sprite"):
		var ct := Mods.tex(d.carry_sprite)
		var ci: int = ["food", "wood", "clay", "metal"].find(e.carry_t)
		if ct and ci >= 0:
			var cs := ct.get_height()
			var bob := 1.0 if (e.st in ["move", "return"] and int(Time.get_ticks_msec() / 200) % 2 == 0) else 0.0
			draw_texture_rect_region(ct, Rect2(p.x - cs / 2.0 - 4.0 * e.face, p.y - fh * 0.78 + bob, cs, cs), Rect2(ci * cs, 0, cs, cs))
	if (e.hp < sim.max_hp(e) or Settings.always_show_health) and not (e.id in selected):
		_hp_bar(e)
	var starving: bool = e.owner >= 0 and sim.players[e.owner].get("starving", false)
	if starving:
		_draw_hunger(e, p + Vector2(0, -fh + foot - 9), mad)
	# my villagers with nothing to do: a "?" over their heads until they get an order
	if e.owner == my_slot and e.st == "idle" and d.get("can_build", false) and not e.get("arms", false):
		_draw_question(p + Vector2(0, -fh + foot - (20 if starving else 6)))


func _draw_question(at: Vector2) -> void:
	var f := UITheme.bold_font()
	var bob := sin(Time.get_ticks_msec() / 260.0) * 1.5 if Settings.get_v("unit_animations") else 0.0
	var pos := Vector2(at.x - 4.5, at.y + bob)
	draw_string_outline(f, pos, "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color8(40, 26, 12))
	draw_string(f, pos, "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color8(255, 222, 90))


## Hunger above a starving unit's head: a bread icon and a bar that fills as the famine drags on
## (full = desperate). Those driven mad by it show it in red, pulsing.
var _food_icon: Texture2D


func _draw_hunger(e: Dictionary, at: Vector2, mad: bool) -> void:
	if _food_icon == null:
		_food_icon = Mods.tex(Mods.data.game.get("resource_icons", {}).get("food", ""))
	var pl: Dictionary = sim.players[e.owner]
	var need := float(Mods.data.game.get("hunger", {}).get("desperate_after", 90)) * Sim.TPS
	var frac := clampf(float(sim.tick - int(pl.get("starve_since", sim.tick))) / need, 0.0, 1.0)
	if mad:
		frac = 1.0
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 120.0) if mad else 1.0
	var col := Color(1, 0.25, 0.2) if mad else Color(1.0, 0.85 - 0.6 * frac, 0.25 - 0.15 * frac)
	if _food_icon:
		var sz := 9.0
		draw_texture_rect(_food_icon, Rect2(at - Vector2(sz / 2.0, sz), Vector2(sz, sz)), false,
			Color(1.0, 0.45, 0.4, pulse) if mad else Color(1, 1, 1, 0.95))
	var bar := Rect2(at.x - 6, at.y + 1, 12, 2)
	draw_rect(bar.grow(1), Color(0.1, 0.06, 0.04, 0.9))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), Color(col.r, col.g, col.b, pulse))


## Pixelated blood: a ragged pool of dark-red squares, the same shape every frame for the same seed.
const BLOOD := [Color8(120, 14, 16), Color8(150, 22, 24), Color8(96, 10, 12), Color8(176, 34, 32)]


func _draw_blood_pool(c: Vector2, seed: int, size: float, alpha: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + 17
	var n := int(44 * size)
	for i in n:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 19.0 * size
		var q := c + Vector2(cos(a) * r, sin(a) * r * 0.5)
		q = Vector2(floorf(q.x / 2.0) * 2.0, floorf(q.y / 2.0) * 2.0)    # on the 2-pixel art grid
		var col: Color = BLOOD[rng.randi() % BLOOD.size()]
		col.a = alpha * (0.9 if r < 12.0 * size else 0.7)
		draw_rect(Rect2(q, Vector2(2, 2) * (1 + rng.randi() % 2)), col)
	# a few spatters further out
	for i in 5:
		var a := rng.randf() * TAU
		var r := (20.0 + rng.randf() * 8.0) * size
		var q := c + Vector2(cos(a) * r, sin(a) * r * 0.5)
		var col: Color = BLOOD[rng.randi() % BLOOD.size()]
		col.a = alpha * 0.8
		draw_rect(Rect2(Vector2(floorf(q.x / 2.0) * 2.0, floorf(q.y / 2.0) * 2.0), Vector2(2, 2)), col)


## Blood around the mouth, down the chest and on the hands of a villager who ate someone; it fades
## over the last 30 seconds.
func _draw_bloodied(e: Dictionary, p: Vector2, fh: float, foot: float) -> void:
	var left := float(int(e.bloody_until) - sim.tick)
	var a := clampf(left / (30.0 * Sim.TPS), 0.0, 1.0)
	var top := p.y - fh + foot
	var s: float = float(e.face)
	for px in [[0, 8, 0], [2, 8, 1], [-2, 10, 0], [0, 12, 2], [-2, 14, 1], [2, 16, 0], [0, 18, 3], [4, 16, 1], [6, 16, 0], [6, 18, 2], [-6, 16, 1]]:
		var col: Color = BLOOD[int(px[2])]
		col.a = a * 0.95
		draw_rect(Rect2(Vector2(p.x + float(px[0]) * s - 1.0, top + float(px[1])), Vector2(2, 2)), col)


## Old blood where someone was eaten: fades away over a couple of minutes.
func _draw_stains(view: Rect2) -> void:
	if sim.stains.is_empty() or not Settings.get_v("blood"):
		return
	var keep := float(Mods.data.game.get("hunger", {}).get("stain_seconds", 120)) * Sim.TPS
	for st in sim.stains:
		var c := iso(float(st.x) / Sim.M, float(st.y) / Sim.M)
		if not view.has_point(c):
			continue
		var a := clampf(1.0 - float(sim.tick - int(st.tick)) / keep, 0.0, 1.0)
		_draw_blood_pool(c + Vector2(0, 5), int(st.seed), 1.2, a * 0.85)


## The fallen villager a hunger-mad one is eating: lying on the ground, greyed (no gore).
func _draw_body(b: Dictionary, owner: int) -> void:
	var d: Dictionary = Mods.data.units.get(str(b.get("type", "villager")), {})
	var tex := Mods.team_tex_slot(civ_art(owner, d.get("sprite", "")), owner)
	if tex == null:
		return
	var frames := maxi(1, int(d.get("frames", 5)))
	var fw := tex.get_width() / frames
	var fh := tex.get_height() / maxi(1, int(d.get("rows", 1)))
	var p := iso(float(b.x) / Sim.M, float(b.y) / Sim.M)
	var side := 1.0 if int(b.get("face", 1)) > 0 else -1.0
	draw_set_transform(p + Vector2(0, -3), side * PI / 2.0, Vector2(1, 1))
	draw_texture_rect_region(tex, Rect2(-fw / 2.0, -fh * 0.55, fw, fh), Rect2(0, 0, fw, fh), Color(0.62, 0.6, 0.58, 0.95))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)


## Which job animation a unit should show right now ("" = none).
func _work_action(e: Dictionary) -> String:
	if e.st == "feast":
		return "pick"        # kneeling over the body
	if not (e.st in ["gather", "build"]) or sim.tick - e.act_tick > 3:
		return ""
	if e.st == "build":
		return "build"
	var t: Dictionary = sim.ents.get(e.tgt, {})
	if t.is_empty():
		return ""
	if t.k == "b":
		return str(sim.bdef(t).get("gather_action", "farm"))
	var rd: Dictionary = Mods.data.resources.get(t.type, {})
	if rd.get("huntable", false):
		return "hunt" if t.get("alive", false) else "butcher"
	return str(rd.get("action", "pick"))


## Which grazing frame an animal shows now. Each animal keeps its own pace (0.45-1.1 s a step) and its
## own starting point, and each step picks its pose at random, so it sometimes holds a pose a while
## and a herd never moves in step. Worked out from the id and the clock: nothing to store.
func _graze_frame(id: int, frames: int) -> int:
	if frames <= 1:
		return 0
	var h := (id * 2654435761) & 0x7fffffff
	var period := 450 + h % 650
	var step := (Time.get_ticks_msec() + (h >> 10) % 7000) / period
	var r := (((step * 1103515245 + id * 12345 + 7) & 0x7fffffff) >> 8) & 0xffff
	return r % frames


func _draw_static(e: Dictionary, view: Rect2) -> void:
	var n := sim.size_of(e)
	var anchor := iso(e.tx, e.ty)
	if not view.grow(120).has_point(anchor):
		return
	var tex: Texture2D
	if e.k == "b":
		var d: Dictionary = sim.bdef(e)
		var stage := 2
		if not e.done:
			var total := sim.stat(e, "build_time", 20) * Sim.TPS * 1000
			stage = 1 if e.prog * 2 >= total else 0
		var sprites: Array = d.get("sprites", [])
		if sprites.is_empty():
			return
		var spath: String = sprites[mini(stage, sprites.size() - 1)]
		# a two-tile gate: the front half draws the whole thing, the back half nothing
		if e.has("pair") and d.has("wide_sprites"):
			if not e.get("gfront", false):
				return
			var mate: Dictionary = sim.ents.get(int(e.pair), {})
			if not mate.is_empty():
				var ws: Array = d.wide_sprites
				var wt := Mods.team_tex_slot(civ_art(e.owner, str(ws[mini(stage, ws.size() - 1)]) % int(e.get("gaxis", 0))), e.owner)
				if wt:
					draw_texture(wt, sprite_pos(mini(e.tx, mate.tx), mini(e.ty, mate.ty), 2, wt))
				return
		if d.has("connect_sprites"):
			var cs: Array = d.connect_sprites
			spath = str(cs[mini(stage, cs.size() - 1)]) % wall_mask(e.tx, e.ty, e.owner)
		# farms: the field's colour shows its soil
		if e.has("soil") and stage >= 1:
			var ss: Array = d.get("soil_sprites" if stage == 2 else "soil_sprites_building", [])
			if ss.size() > 0:
				spath = ss[clampi(int(e.soil) * ss.size() / 101, 0, ss.size() - 1)]
		tex = Mods.team_tex_slot(civ_art(e.owner, spath), e.owner)
	else:
		var rd: Dictionary = Mods.data.resources[e.type]
		if rd.has("sheet"):
			# animated resource (animals): grazing frames, last frame = dead
			var st := Mods.tex(rd.sheet)
			if st == null:
				return
			var nf := maxi(1, int(rd.get("sheet_frames", 1)))
			var fw := st.get_width() / nf
			var fi := nf - 1
			if e.get("alive", false):
				fi = _graze_frame(e.id, nf - 1)
			var h := st.get_height()
			draw_texture_rect_region(st, Rect2(anchor.x - fw / 2.0, anchor.y - (h - 2 * HALF_H), fw, h), Rect2(fi * fw, 0, fw, h))
			return
		var sp: Array = rd.get("sprites", [])
		if sp.is_empty():
			return
		tex = Mods.tex(sp[e.get("var", 0) % sp.size()])
	if tex:
		var at := sprite_pos(e.tx, e.ty, n, tex) if e.k == "b" else anchor - Vector2(n * HALF_W, tex.get_height() - n * 2 * HALF_H)
		_draw_tex(tex, at, int(e.get("rot", 0)) == 1)
		if e.k == "b" and int(e.get("claim", -1)) >= 0:
			_draw_claim_flag(e)
		if e.k == "b" and e.done and e.owner >= 0 and sim.bdef(e).has("firewood_per_min") and sim.season_def().get("cold", false) \
				and not sim.players[e.owner].get("no_firewood", false):
			_draw_smoke(e)
		if e.k == "b" and e.get("garrison", []).size() > 0 and "tower" in sim.bdef(e).get("tags", []):
			_draw_garrison(e, tex, at)


## A picture at a spot, mirrored (a building turned the other way) if asked.
func _draw_tex(tex: Texture2D, at: Vector2, flip: bool, mod := Color.WHITE) -> void:
	if not flip:
		draw_texture(tex, at, mod)
		return
	draw_set_transform(at + Vector2(tex.get_width(), 0), 0.0, Vector2(-1, 1))
	draw_texture(tex, Vector2.ZERO, mod)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func can_rotate(type: String) -> bool:
	var d: Dictionary = Mods.data.buildings.get(type, {})
	if int(d.get("span", 1)) > 1:
		return true      # a gate on open ground: across or along (on a wall it follows the wall)
	return not d.is_empty() and not d.get("line", false) and not d.has("connect_sprites")


## Where to draw a building's picture: centred on its footprint, bottom corner on the footprint's
## bottom corner. A picture can be wider than the footprint (the towers are drawn 1.5x as big as
## their one tile, so they stand astride a wall).
func sprite_pos(tx: float, ty: float, n: int, tex: Texture2D) -> Vector2:
	var nimg := tex.get_width() / (2.0 * HALF_W)
	return iso(tx + n / 2.0, ty + n / 2.0) - Vector2(tex.get_width() / 2.0, tex.get_height() - nimg * HALF_H)


## Called by the screen overlay: progress bars above buildings.
func draw_overlay(ci: CanvasItem) -> void:
	var _t0 := Time.get_ticks_usec()
	_draw_weather(ci)
	_draw_overlay_inner(ci)
	_perf("overlay", _t0)


## Snow falling in winter, a few leaves drifting down in autumn (screen space, purely for looks).
func _draw_weather(ci: CanvasItem) -> void:
	if sim == null or sim.season_ticks <= 0 or not Settings.get_v("unit_animations"):
		return
	var sn := sim.season()
	var vp := get_viewport_rect().size
	var t := Time.get_ticks_msec() / 1000.0
	if sn == "winter":
		var gust := sin(t * 0.25) * 30.0
		for i in 300:
			var sx := fposmod(i * 97.13 + sin(t * 0.7 + i) * 18.0 + t * (12.0 + gust), vp.x)
			var sy := fposmod(i * 53.71 + t * (30.0 + (i % 5) * 11.0), vp.y)
			var r := 1.0 + (i % 4) * 0.55
			ci.draw_circle(Vector2(sx, sy), r, Color(1, 1, 1, 0.5 + (i % 3) * 0.15))
	elif sn == "autumn":
		var cols := [Color8(204, 112, 40), Color8(222, 160, 60), Color8(170, 74, 36)]
		for i in 45:
			var sx := fmod(i * 211.7 + t * 22.0 + sin(t * 1.3 + i) * 30.0, vp.x)
			var sy := fmod(i * 131.3 + t * (34.0 + (i % 4) * 8.0), vp.y)
			var a := t * 2.0 + i
			var d := Vector2(cos(a), sin(a) * 0.5) * 3.0
			ci.draw_colored_polygon(PackedVector2Array([Vector2(sx, sy) - d, Vector2(sx, sy) + Vector2(-d.y, d.x) * 0.6, Vector2(sx, sy) + d,
				Vector2(sx, sy) - Vector2(-d.y, d.x) * 0.6]), cols[i % 3])


## The sprite in this player's civilization style (Egyptian, Babylonian...), once they've founded one.
var _art_cache: Dictionary = {}   # slot -> [civ, {path -> civ path}] (called for every unit, every frame)

func civ_art(slot: int, path: String) -> String:
	if slot < 0 or slot >= sim.players.size():
		return path
	var civ: String = sim.players[slot].get("civ", "")
	var c: Array = _art_cache.get(slot, [])
	if c.is_empty() or c[0] != civ:
		c = [civ, {}]
		_art_cache[slot] = c
	var m: Dictionary = c[1]
	var out = m.get(path)
	if out == null:
		out = Mods.civ_sprite(path, civ)
		m[path] = out
	return out


## Red (poor) through yellow (average) to green (rich).
static func soil_color(s: int, alpha: float) -> Color:
	var t := clampf(s / 100.0, 0.0, 1.0)
	var c := Color(0.86, 0.32, 0.2).lerp(Color(0.95, 0.82, 0.3), t * 2.0) if t < 0.5 \
		else Color(0.95, 0.82, 0.3).lerp(Color(0.3, 0.82, 0.3), (t - 0.5) * 2.0)
	c.a = alpha
	return c


## Placing a farm: show the soil under it and what that means for output.
func _draw_outpost_label(ci: CanvasItem) -> void:
	if placing == "" or not Mods.data.buildings.get(placing, {}).get("needs_ruin", false):
		return
	var pt := _placement_tile()
	var r := sim.ruin_for_outpost(pt.x, pt.y)
	var txt := "Build right beside a ruin (yellow) to claim it"
	var col := Color8(240, 200, 110)
	if not r.is_empty():
		var rd: Dictionary = sim.bdef(r)
		txt = "Claims the %s: %s" % [rd.get("name", ""), rd.get("ruin", {}).get("bonus", "")]
		col = Color8(150, 230, 120)
	var c := to_screen(iso(pt.x + 0.5, pt.y + 0.5)) + Vector2(0, 30)
	var f := UITheme.font()
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var rr := Rect2(c.x - tw / 2.0 - 8, c.y - 15, tw + 16, 22)
	ci.draw_rect(rr, Color(0.12, 0.08, 0.05, 0.85))
	ci.draw_rect(rr, col, false, 2.0)
	ci.draw_string(f, Vector2(c.x - tw / 2.0, c.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col.lightened(0.3))


func _draw_wall_label(ci: CanvasItem) -> void:
	if placing == "" or not Mods.data.buildings.get(placing, {}).get("line", false):
		return
	var pt := _placement_tile()
	var plan := wall_plan()
	var n: int = plan[1].size()
	var cost: Dictionary = sim.build_cost(my_slot, placing)
	var total := {}
	for r in cost:
		total[r] = int(cost[r]) * n
	var afford := sim.can_afford(my_slot, total)
	var txt := "Click where the wall starts" if wall_anchor.x < 0 else \
		"%d piece%s  -  %s%s" % [n, "" if n == 1 else "s", ", ".join(total.keys().map(func(r): return "%d %s" % [total[r], r])),
		"" if afford else "  (not enough)"]
	var c := to_screen(iso(pt.x + 0.5, pt.y + 0.5)) + Vector2(0, 30)
	var f := UITheme.font()
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var r := Rect2(c.x - tw / 2.0 - 8, c.y - 15, tw + 16, 22)
	var col := Color8(150, 230, 120) if afford or wall_anchor.x < 0 else Color8(240, 120, 100)
	ci.draw_rect(r, Color(0.12, 0.08, 0.05, 0.85))
	ci.draw_rect(r, col, false, 2.0)
	ci.draw_string(f, Vector2(c.x - tw / 2.0, c.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col.lightened(0.3))


func _draw_soil_label(ci: CanvasItem) -> void:
	if placing == "" or not Mods.data.buildings.get(placing, {}).has("resource"):
		return
	var n := int(Mods.data.buildings[placing].get("size", 1))
	var pt := _placement_tile()
	if not sim.inb(pt.x, pt.y):
		return
	var s := sim.soil_of_area(pt.x, pt.y, n)
	var c := to_screen(iso(pt.x + n / 2.0, pt.y + n / 2.0)) + Vector2(0, 26)
	var f := UITheme.font()
	var txt := "Soil %d%%  -  farm output %d%%" % [s, int(round(sim.soil_mul(s) * 100))]
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var r := Rect2(c.x - tw / 2.0 - 8, c.y - 15, tw + 16, 22)
	ci.draw_rect(r, Color(0.12, 0.08, 0.05, 0.85))
	ci.draw_rect(r, soil_color(s, 1.0), false, 2.0)
	ci.draw_string(f, Vector2(c.x - tw / 2.0, c.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, soil_color(s, 1.0).lightened(0.35))


func _draw_overlay_inner(ci: CanvasItem) -> void:
	_draw_worker_slots(ci)
	_draw_soil_label(ci)
	_draw_wall_label(ci)
	_draw_outpost_label(ci)
	_draw_build_lists(ci)
	_draw_building_health(ci)
	_draw_rotate_hint(ci)
	if not Settings.get_v("show_progress_bars"):
		return
	var vp := get_viewport_rect().size
	var view := Rect2(Vector2(-150, -150), vp + Vector2(300, 300))
	var bids := []
	for p in sim.players:
		bids.append_array(sim.buildings_of(p.slot))
	for id in bids:
		var e: Dictionary = sim.ents.get(id, {})
		if e.is_empty():
			continue
		# a wall is many little pieces: only show their bars when they're selected
		if sim.bdef(e).get("line", false) and not (id in selected):
			continue
		# nothing to show, or nowhere near the screen: skip before the costlier work
		if e.done and (e.owner != my_slot or e.queue.is_empty()):
			continue
		if vision != null and not vision.reveal_all and not vision.can_see(e):
			continue
		if not view.has_point(to_screen(iso(e.tx, e.ty))):
			continue
		var n := sim.size_of(e)
		var top := to_screen(_building_top(e))
		if not view.has_point(top):
			continue
		if not e.done:
			var total := sim.stat(e, "build_time", 20) * Sim.TPS * 1000
			var frac := clampf(float(e.prog) / maxf(total, 1.0), 0.0, 1.0)
			_progress_bar(ci, top + Vector2(0, -16), 64.0 + n * 16.0, frac, Color8(240, 196, 100), "%d%%" % int(frac * 100), null)
		elif e.owner == my_slot and e.queue.size() > 0:
			var q: Dictionary = e.queue[0]
			var need := 1.0
			var icon_path := ""
			if q.k == "u":
				need = sim.pstat(my_slot, "unit:" + q.id, "train_time", 10) * Sim.TPS
				icon_path = Mods.data.units.get(q.id, {}).get("icon", "")
			elif q.k == "g":
				need = float(sim.bdef(e).get("upgrade", {}).get("time", 10)) * Sim.TPS
				icon_path = Mods.data.buildings.get(q.id, {}).get("icon", "")
			elif q.k == "p":
				need = float(sim.bdef(e).get("produces", {}).get(q.id, {}).get("time", 6)) * Sim.TPS
				icon_path = Mods.data.game.get("resource_icons", {}).get(q.id, "")
			else:
				need = float(Mods.data.techs.get(q.id, {}).get("time", 20)) * Sim.TPS
				icon_path = Mods.data.techs.get(q.id, {}).get("icon", "")
			var frac2 := clampf(float(e.qprog) / maxf(need, 1.0), 0.0, 1.0)
			var label := "+%d" % (e.queue.size() - 1) if e.queue.size() > 1 else ""
			_progress_bar(ci, top + Vector2(10, -14), 48.0 + n * 12.0, frac2, Color8(110, 190, 210), label,
				Mods.team_tex(icon_path, Mods.team_color(my_slot)) if icon_path != "" else null)


## Health bars over buildings that are under attack (hit in the last 15 seconds), and over every
## damaged building with "always show health" on. Drawn on top, so the picture can't hide them.
func _draw_building_health(ci: CanvasItem) -> void:
	var vp := get_viewport_rect().size
	var view := Rect2(Vector2(-100, -100), vp + Vector2(200, 200))
	var recent := 15 * Sim.TPS
	var always: bool = Settings.always_show_health
	var fog := vision != null and not vision.reveal_all
	for p in sim.players:
		for id in sim.buildings_of(p.slot):
			var e: Dictionary = sim.ents.get(id, {})
			if e.is_empty() or not e.done:
				continue
			var mx := sim.max_hp(e)
			var hit: bool = sim.tick - int(e.get("hurt", -100000)) < recent
			if not (hit or (always and e.hp < mx) or (id in selected and e.hp < mx)):
				continue
			if not view.has_point(to_screen(iso(e.tx, e.ty))):
				continue
			if fog and not vision.can_see(e):
				continue
			var n := sim.size_of(e)
			var wall: bool = sim.bdef(e).get("line", false)
			var top := to_screen(_building_top(e)) + Vector2(0, -34 if not e.queue.is_empty() and e.owner == my_slot else -16)
			var frac := clampf(float(e.hp) / maxf(1.0, mx), 0.0, 1.0)
			var col := Color8(90, 200, 80) if frac > 0.6 else (Color8(230, 190, 60) if frac > 0.3 else Color8(220, 70, 50))
			var w := (30.0 if wall else 56.0 + n * 14.0) * cam.zoom.x / 1.5
			w = clampf(w, 24.0, 160.0)
			var h := 7.0
			var r := Rect2(top.x - w / 2.0, top.y - h / 2.0, w, h)
			# a flash around it at the moment it's hit
			var since := sim.tick - int(e.get("hurt", -100000))
			var edge := Color8(240, 90, 60) if since < 4 else Color8(36, 22, 14)
			ci.draw_rect(r.grow(2), edge)
			ci.draw_rect(r, Color8(40, 28, 20))
			ci.draw_rect(Rect2(r.position, Vector2(w * frac, h)), col)
			ci.draw_rect(Rect2(r.position, Vector2(w * frac, 2)), col.lightened(0.3))
			if not wall and w >= 60.0:
				var f := UITheme.font()
				var txt := "%d / %d" % [maxi(e.hp, 0), int(mx)]
				var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				ci.draw_string_outline(f, Vector2(top.x - tw / 2.0, r.position.y - 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color8(30, 20, 14))
				ci.draw_string(f, Vector2(top.x - tw / 2.0, r.position.y - 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color8(250, 236, 200))


## While placing a building that can turn: "R: rotate" by the cursor.
func _draw_rotate_hint(ci: CanvasItem) -> void:
	if placing == "" or not can_rotate(placing) or not _over_world:
		return
	var f := UITheme.font()
	var m := get_viewport().get_mouse_position() + Vector2(18, 30)
	var txt := "%s: rotate" % Settings.key_name("rotate_building")
	ci.draw_string_outline(f, m, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color8(30, 20, 14))
	ci.draw_string(f, m, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color8(250, 236, 200))


func to_screen(world: Vector2) -> Vector2:
	return (world - cam.position) * cam.zoom + get_viewport_rect().size / 2.0


## World point just above the top of a building's sprite.
func _building_top(e: Dictionary) -> Vector2:
	var n := sim.size_of(e)
	var d: Dictionary = sim.bdef(e)
	var sprites: Array = d.get("sprites", [])
	var h := 40.0
	if sprites.size() > 0:
		var stage := 2
		if not e.done:
			var total := sim.stat(e, "build_time", 20) * Sim.TPS * 1000
			stage = 1 if e.prog * 2 >= total else 0
		var t := Mods.tex(civ_art(e.owner, sprites[mini(stage, sprites.size() - 1)]))
		if t == null:
			t = Mods.tex(sprites[mini(stage, sprites.size() - 1)])
		if t:
			# from the footprint's top corner up to the first painted row of the picture
			var nimg := t.get_width() / (2.0 * HALF_W)
			h = t.get_height() - nimg * HALF_H - n * HALF_H - _opaque_top(t)
	return iso(e.tx, e.ty) - Vector2(0, h)


var _top_cache: Dictionary = {}

## First non-transparent row of a sprite (so bars sit right on the roof, not on empty space).
func _opaque_top(t: Texture2D) -> int:
	if _top_cache.has(t):
		return _top_cache[t]
	var v := 0
	var img := t.get_image()
	if img:
		v = img.get_used_rect().position.y
	_top_cache[t] = v
	return v


## A bronze-framed bar with optional text and a small icon on its left.
func _progress_bar(ci: CanvasItem, center: Vector2, w: float, frac: float, fill: Color, text: String, icon: Texture2D) -> void:
	var h := 16.0
	var r := Rect2(center.x - w / 2.0, center.y - h / 2.0, w, h)
	ci.draw_rect(r.grow(2), Color8(36, 22, 14))
	ci.draw_rect(r.grow(1), Color8(176, 122, 54))
	ci.draw_rect(r, Color8(40, 28, 20))
	if frac > 0.0:
		var fr := Rect2(r.position, Vector2(r.size.x * frac, h))
		ci.draw_rect(fr, fill)
		ci.draw_rect(Rect2(fr.position, Vector2(fr.size.x, 2)), fill.lightened(0.35))
		ci.draw_rect(Rect2(fr.position + Vector2(0, h - 2), Vector2(fr.size.x, 2)), fill.darkened(0.25))
	if icon:
		var s := 28.0
		var ir := Rect2(r.position.x - s - 4, center.y - s / 2.0, s, s)
		ci.draw_rect(ir.grow(2), Color8(36, 22, 14))
		ci.draw_rect(ir.grow(1), Color8(176, 122, 54))
		ci.draw_texture_rect(icon, ir, false)
	if text != "":
		var f := UITheme.font()
		var fs := 22
		center = center.round()
		var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var pos := Vector2(round(center.x - tw / 2.0), center.y + 6)
		if icon:
			pos = Vector2(r.end.x + 6, center.y + 6)
		ci.draw_string_outline(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color8(30, 20, 14))
		ci.draw_string(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color8(250, 236, 200))


func _hp_bar(e: Dictionary) -> void:
	var mx := sim.max_hp(e)
	var frac := clampf(float(e.hp) / maxf(1.0, mx), 0, 1)
	var p: Vector2
	var w := 16.0
	if e.k == "u":
		p = unit_screen(e) + Vector2(-8, -UNIT_H - 4)
	else:
		var n := sim.size_of(e)
		p = iso(e.tx, e.ty) + Vector2(-n * 10, -18)
		w = n * 20.0
	draw_rect(Rect2(p, Vector2(w, 3)), Color(0, 0, 0, 0.7))
	var col := Color(0.3, 0.9, 0.3) if e.owner == my_slot else Color(0.9, 0.3, 0.3)
	draw_rect(Rect2(p + Vector2(0.5, 0.5), Vector2((w - 1) * frac, 2)), col)
