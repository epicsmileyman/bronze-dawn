extends Node2D
## One match: runs the lockstep loop, draws the world and handles mouse/keys.

signal quit_requested

const DELAY := 2             # commands apply this many ticks after they're given (at the start; online it adapts)
const MAX_DELAY := 8         # never more than 0.8 s
var delay := DELAY           # this computer's current command delay (each player has their own; see _send_for_tick)
var _last_sent := DELAY      # the last tick we've sent our commands for (ticks 1..DELAY start out empty)
var _stall_t := 0.0          # how long we've been waiting for someone's commands, right now
var _stall_recent := 0.0     # waiting time in the last few seconds (decays), to grow the delay
var _calm_t := 0.0           # time since the last real wait, to shrink the delay again
var _adapt_t := 0.0
var _bump := 0               # extra delay from hiccups on the line
var _my_want := 0            # the delay this computer's link needs (shared with the others)
var _share_t := 0.0
var show_waiting := false    # the "Waiting for other players" banner (only for real waits, never a flicker)
var _banner_hold := 0.0
var _fixed_delay := OS.get_environment("NET_FIXED_DELAY") != ""     # (testing: the old fixed 0.2 s delay)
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
var rec: Replay = null          # this match being recorded (live games)
var replay: Dictionary = {}     # playing back a recorded match (watch only), else empty
var replay_mismatch := -1
var desync_dir := ""           # the desync report folder, once one is saved
var _hash_hist: Dictionary = {}  # checksum tick -> sim.entity_hashes() (last few, for desync reports)
var _hashes_sent: Dictionary = {}  # peers we've sent our fingerprints to
var _hashes_owed: Dictionary = {}  # peers to send fingerprints to at the next fingerprint tick
var _rule_seen: Dictionary = {}    # SimChecks rules already written to the log this match
var debug_view := false        # F10: id + state over every unit and building (for bug screenshots)       # first tick whose checksum differs from the recording

var selected: Array = []     # entity ids
var vision: Vision          # what this player has explored / sees (the maps' fog)
var placing := ""            # building type being placed
var rally_ids: Array = []    # placing a spawn point (flag cursor) for these buildings
var place_rot := 0           # which way it will face (R while placing turns it; remembered for the next one)
var _rot_t := -10.0         # when it was last turned (the ghost swings round for a moment)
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
# turning the view (Settings > Gameplay > View rotation): the map turns about its middle; everything
# standing on it (people, trees, buildings) stays upright. view_angle in radians, eased toward view_target.
var view_angle := 0.0
var view_target := 0.0
var _vcos := 1.0
var _vsin := 0.0
var _vq := 0                 # nearest quarter turn (0-3): which way walls are drawn
var _va := 0                 # nearest 128th of a turn (0-127): which picture of each building is drawn
const VIEW_ANGLES := 128     # building pictures per full turn (<name>_a1 .. _a127.png)
const BLEND_ANGLES := true    # blend the two nearest pictures while turning (a sharp dot-pattern mix: see TEAM_SHADER)
var blend_angles := BLEND_ANGLES   # (tests can switch it on: spin_shot BLEND=1)
var _face_mul := 1           # left/right on screen for a unit facing "east" on the map
var _spin_drag := false      # middle mouse held: spinning freely
var _sface := {}             # unit id -> which way it last walked on screen (when the view is turned)
var _hover_since := {"id": 0, "ms": 0}    # how long the mouse has rested on it (for the info card)
var _cursor_t := 0.0
var _slot_full: Texture2D    # villager figure for the worker slots shown over farms / building sites
var _slot_empty: Texture2D
var _tile_tex: Dictionary = {}
var terrain_layer: TileMapLayer
var ground            # the natural ground (scripts/ground.gd)
var water_layer: TileMapLayer   # the tiled water; it can't turn, so the natural ground draws water while the view is turned


## playback: a Dictionary from Replay.load_file() to watch a recorded match instead of playing.
## Buildings are drawn in their owner's colour on the graphics card: their pictures are drawn as they
## are, with the team colour passed in the draw colour (raised by 2.0, which marks it: no other draw
## colour goes above 1), and this shader paints the magenta pixels that colour, keeping their shade.
## So turning the view (a new picture for every building, 128 per turn) never has to recolour pictures
## on the CPU (that made turning stutter). The draw colour's alpha still fades the picture (blending
## two angles: see _blend_draw).
const TEAM_SHADER := """
shader_type canvas_item;
varying vec4 vcol;
const float BAYER[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
void vertex() {
	vcol = COLOR;
}
void fragment() {
	vec4 t = texture(TEXTURE, UV);
	if (vcol.r > 1.5) {
		if (vcol.a < 0.999) {
			// faded in over another angle's picture: a dot pattern on the art's own pixels (one texel of
			// the half-size sheets) instead of see-through, so it stays sharp
			ivec2 ap = ivec2(floor(UV / TEXTURE_PIXEL_SIZE));
			if (vcol.a <= (BAYER[(ap.x & 3) + (ap.y & 3) * 4] + 0.5) / 16.0) {
				discard;
			}
		}
		bool mag = t.r > 0.298 && t.g < 0.251 && abs(t.r - t.b) < 0.153;
		COLOR = mag ? vec4((vcol.rgb - 2.0) * t.r, t.a) : t;
	} else {
		COLOR = t * vcol;
	}
}
"""
var _draw_team := Color.WHITE   # set while drawing a building: its team colour (see TEAM_SHADER)
var _draw_over: Texture2D = null   # and the next angle's picture, blended in by _draw_over_t (0-1)
var _draw_over_t := 0.0
var _draw_like := ""            # set while drawing a building: its base picture (for borrowed shadows)


func team_mod(slot: int, alpha := 1.0) -> Color:
	var c := Mods.team_color(slot)
	return Color(c.r + 2.0, c.g + 2.0, c.b + 2.0, alpha)


## Smooth turning: the view is usually between two of a building's 64 angles. Both pictures are drawn,
## blended by how far it is between them (the nearer one in full, the other faded over it, so the
## building never goes see-through). base = the building's own turn in 64ths. Returns [lower angle's
## [path, mirror?], higher angle's, 0-1 how far toward the higher].
func blend_pair(path: String, base: int) -> Array:
	if not blend_angles:
		var near := view_art(path, base + _va)
		return [near, near, 0.0]
	var f := float(base) + view_angle / (TAU / VIEW_ANGLES)
	var lo := floori(f)
	return [view_art(path, lo), view_art(path, lo + 1), f - lo]


## Draw a picture blended with the next angle's (from blend_pair): over / t as _draw_over / _draw_over_t.
func _blend_draw(tex: Texture2D, over: Texture2D, t: float, at: Vector2, flip: bool, mod: Color) -> void:
	if over == null or t <= 0.01 or t >= 0.99 or over == tex:
		_draw_tex(over if (over != null and t >= 0.99) else tex, at, flip, mod)
		return
	# only the middle half of the step is mixed: one clean picture the rest of the time
	t = clampf((t - 0.25) / 0.5, 0.0, 1.0)
	if t <= 0.0 or t >= 1.0:
		_draw_tex(over if t >= 1.0 else tex, at, flip, mod)
		return
	var a := tex if t < 0.5 else over
	var b := over if t < 0.5 else tex
	var fade := t if t < 0.5 else 1.0 - t
	_draw_tex(a, at, flip, mod)
	var m2 := mod
	m2.a *= fade
	_draw_tex(b, at, flip, m2)


func setup(seed_value: int, playback: Dictionary = {}) -> void:
	if material == null:
		var sh := Shader.new()
		sh.code = TEAM_SHADER
		var mat := ShaderMaterial.new()
		mat.shader = sh
		material = mat
	replay = playback
	my_peer = Net.my_id()
	var peers: Array = []
	var plist := []
	var cols := []
	var settings: Dictionary = Net.settings
	if replay.is_empty():
		peers = Net.players.keys()
		peers.sort_custom(Net.play_order)
		for p in peers:
			plist.append({"peer": p, "name": Net.players[p].name, "civ": Net.players[p].civ, "team": int(Net.players[p].get("team", 0))})
		# everyone's lobby colour, by slot
		for p in peers:
			cols.append(Net.color_of(p))
	else:
		# commands (AIs' included) come from the recording; nobody to wait for, no AIs to run
		plist = replay.plist
		cols = replay.colors
		settings = replay.settings
		seed_value = int(replay.seed)
		my_peer = int(replay.my_peer)
	Mods.set_slot_colors(cols)
	expected = peers.filter(func(p): return p > 0)
	if replay.is_empty():
		Net.delay_wants.clear()
	sim = Sim.new(Mods.data, plist, seed_value, settings)
	if replay.is_empty():
		rec = Replay.start(seed_value, plist, cols, settings, Net.players, my_peer)
	my_slot = sim.peer_slot.get(my_peer, 0)
	vision = Vision.new(sim, my_slot, grass_tint)
	vision.keep_units = str(settings.get("fog", "explored")) != "sight"
	for p in peers:
		if p < 0:
			ais.append(SimpleAI.new(sim.peer_slot[p], p, str(Net.players[p].get("difficulty", "normal"))))
	for t in range(1, DELAY + 1):
		buffer[t] = {}
		for p in expected:
			buffer[t][p] = []
	if replay.is_empty():
		Net.cmds_received.connect(_on_cmds)
		Net.checksum_received.connect(_on_checksum)
		Net.hashes_received.connect(_on_hashes)
		Net.peer_left.connect(_on_peer_left)

	for kind in Mods.data.game.get("tiles", {}):
		var arr := []
		for p in Mods.data.game.tiles[kind]:
			arr.append(Mods.tex(p))
		_tile_tex[kind] = arr
	# the natural ground (a shader), under the tile map; Settings > Graphics > Ground picks which shows
	ground = preload("res://scripts/ground.gd").new()
	add_child(ground)
	ground.setup(self)
	_build_terrain_layer()
	_build_decor()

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

	var fl := preload("res://scripts/fog_layer.gd").new()
	fl.game = self
	add_child(fl)
	add_child(preload("res://scripts/post_fx.gd").new())     # contrast / saturation / vignette over the world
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
	terrain_layer.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE    # sharp or smoothed: Pixel look option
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
	water.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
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
	water_layer = water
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


## Compares two entity_hashes() lists. Lines naming what differs (first 40), with our current data for each.
static func diff_hashes(mine: PackedInt64Array, theirs: PackedInt64Array, s: Sim) -> Array:
	var a := {}
	var b := {}
	for i in range(0, mine.size(), 2):
		a[mine[i]] = mine[i + 1]
	for i in range(0, theirs.size(), 2):
		b[theirs[i]] = theirs[i + 1]
	var ids := {}
	for k in a:
		ids[k] = true
	for k in b:
		ids[k] = true
	var keys := ids.keys()
	keys.sort()
	var out := []
	var n := 0
	for k in keys:
		var what := ""
		if not a.has(k):
			what = "only on THEIR machine"
		elif not b.has(k):
			what = "only on MY machine"
		elif a[k] != b[k]:
			what = "different"
		if what == "":
			continue
		n += 1
		if n <= 40:
			var desc := "player slot %d" % (-k - 1) if k < 0 else ("#%d" % k)
			var e = s.players[-k - 1] if k < 0 and -k - 1 < s.players.size() else s.ents.get(k, null)
			out.append("  %s: %s   now here: %s" % [desc, what, str(e).left(400) if e != null else "(gone)"])
	out.insert(0, "%d entities/players differ" % n)
	return out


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
	# (normally the baked layer below shows them; only while the view is turning are they drawn here)
	var gd := _ground_detail() if _f_ground and zoom_level >= _ground_min_zoom else []
	if gd.is_empty() or float(gd[1]) <= 0.0 or view_target == view_angle:
		return
	var kind: String = gd[0]
	if _detail_tex.has(kind):
		_draw_details_now(_detail_tex[kind], int(int(gd[2]) * minf(1.3, maxf(_fxm, 0.5))), gd[3], float(gd[1]))


## Keeps the baked seasonal layer up to date (called from _process, never while drawing).
func _update_details() -> void:
	var gd := _ground_detail() if Settings.get_v("ground_details") and zoom_level >= _ground_min_zoom else []
	var turning := view_target != view_angle
	if gd.is_empty() or float(gd[1]) <= 0.0 or turning:
		if _detail_layer != null:
			_detail_layer.visible = false
		if not gd.is_empty() and not _detail_tex.has(gd[0]):
			_load_details(gd[0])
		return
	var kind: String = gd[0]
	_load_details(kind)
	var dens := int(int(gd[2]) * minf(1.3, maxf(_fxm, 0.5)))
	var key := "%s|%d|%d|%.4f" % [kind, dens, int(gd[3]), view_angle]
	if key != _detail_key:
		_detail_key = key
		_bake_details(_detail_tex[kind], dens, gd[3])
	_detail_layer.visible = true
	_detail_layer.modulate = Color(1, 1, 1, float(gd[1]))


func _load_details(kind: String) -> void:
	if not _detail_tex.has(kind):
		var arr := []
		for v in 4:
			arr.append(load("res://mods/core/sprites/tiles/season/%s_%d.png" % [kind, v]))
		_detail_tex[kind] = arr


## The seasonal specks (snow, leaves, flowers, dry grass) baked into chunks of the map, made once a
## season: Godot only draws the chunks on screen, and nothing here loops over tiles each frame.
var _detail_layer: Node2D


## One chunk of the baked seasonal specks: draws its list once (Godot keeps the drawing until it changes).
class DetailChunk extends Node2D:
	var items: Array = []

	func _draw() -> void:
		for it in items:
			draw_texture(it[0], it[1])


var _detail_chunks: Array = []
var _detail_key := ""
const DETAIL_CHUNK := 24


func _bake_details(texs: Array, dens: int, grass_only: bool) -> void:
	if _detail_layer == null:
		_detail_layer = Node2D.new()
		_detail_layer.show_behind_parent = true
		add_child(_detail_layer)
		if water_layer != null:
			move_child(_detail_layer, water_layer.get_index() + 1)
	for c in _detail_chunks:
		c.queue_free()
	_detail_chunks.clear()
	var n := sim.N
	for cy in range(0, n, DETAIL_CHUNK):
		for cx in range(0, n, DETAIL_CHUNK):
			var chunk := DetailChunk.new()
			var items := []
			for ty in range(cy, mini(n, cy + DETAIL_CHUNK)):
				var row: int = ty * n
				for tx in range(cx, mini(n, cx + DETAIL_CHUNK)):
					var tr: int = sim.terrain[row + tx]
					if tr == 3 or (grass_only and tr != 0):
						continue
					var h := ((tx * 73856093) ^ (ty * 19349663)) & 0xffff
					if h % 100 >= dens:
						continue
					items.append([texs[(h >> 7) % 4], iso(tx + 0.5, ty + 0.5) - Vector2(HALF_W, HALF_H)])
			if items.is_empty():
				chunk.free()
				continue
			chunk.items = items
			_detail_layer.add_child(chunk)
			_detail_chunks.append(chunk)


func _draw_details_now(texs: Array, dens: int, grass_only: bool, amount: float) -> void:
	var box := visible_tiles(_view_rect().grow(64))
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
			draw_texture(texs[(h >> 7) % 4], iso(tx + 0.5, ty + 0.5) - Vector2(HALF_W, HALF_H), mod)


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
		var _tc := Time.get_ticks_usec()
		_update_cursor()
		_perf("cursor", _tc)
	_perf("process(sim)", _tp)


func _process_inner(delta: float) -> void:
	_update_view_turn(delta)
	_update_details()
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
		var _tc := Time.get_ticks_usec()
		_camera_input(delta)
		_perf("camera", _tc)
		queue_redraw()
		return
	acc += delta * (1.0 if Net.online else float(Settings.get_v("game_speed")))
	var dt := 1.0 / Sim.TPS
	var steps := 0
	var was_waiting := waiting
	waiting = false
	# at most 2 game ticks in one frame: after a slow frame the game catches up over the next few
	# frames instead of doing 5 ticks' work at once (a big hitch on a slow PC)
	while acc >= dt and steps < 2:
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
		_snapshot_positions()
		_tick_once(t)
		steps += 1
		acc -= dt
	acc = minf(acc, dt * 6)      # (a PC that can't keep up plays slower rather than piling up a backlog)
	if steps == 0 and not waiting and was_waiting:
		waiting = true          # (no tick was due this frame: still waiting)
	_net_adapt(delta, steps)
	for ev in sim.events:
		if ev.slot == -1 or ev.slot == my_slot:
			messages.append([ev.msg, Time.get_ticks_msec()])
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
		for ai in ais:
			if (t + ai.slot) % ai.every == 5 % ai.every:
				for c in ai.think(sim):
					if rec: rec.add(t, ai.peer, c)
					sim.apply_cmd(ai.peer, c)
			if (t + ai.slot) % 10 == 7:
				for c in ai.defend(sim):
					if rec: rec.add(t, ai.peer, c)
					sim.apply_cmd(ai.peer, c)
	else:
		for pc in replay.cmds.get(t, []):
			sim.apply_cmd(int(pc[0]), pc[1])
	sim.step()
	_after_tick()
	if rec:
		rec.set_end(sim.tick)
	if sim.tick % 50 == 0:
		var cs := sim.checksum()
		if replay.is_empty():
			my_sums[sim.tick] = cs
			if rec:
				rec.sum(sim.tick, cs)     # before the desync check below, so a desync report includes it
			if Net.online and sim.tick % 100 == 0:
				_hash_hist[sim.tick] = sim.entity_hashes()
				_hash_hist.erase(sim.tick - 1000)
				for p in _hashes_owed:
					Net.send_hashes(p, sim.tick, _hash_hist[sim.tick])
				_hashes_owed.clear()
			Net.send_checksum(sim.tick, cs)
			for k in their_sums:
				if k[1] == sim.tick and their_sums[k] != cs:
					_on_desync(k[0], sim.tick, cs, their_sums[k])
			# the rule checks (scripts/sim_checks.gd), spread out: a tenth of the units every 50 ticks, so
			# everything is checked every ~50 s; the whole-map scan every 5 min. First break of each -> log.
			_run_checks(sim.tick % 3000 == 0, (sim.tick / 50) % 10, 10)
			if rec:
				if sim.tick % 3000 == 0:      # every 5 minutes of game time
					rec.save()
		elif replay_mismatch < 0 and replay.sums.has(sim.tick) and int(replay.sums[sim.tick]) != cs:
			replay_mismatch = sim.tick


## Replays only: run the recording forward to tick `to` as fast as possible.
func fast_forward(to: int) -> void:
	to = mini(to, int(replay.get("end_tick", 0)))
	while sim.tick < to:
		_tick_once(sim.tick + 1)
	sim.events.clear()
	prev_pos.clear()


## Rule checks during a real game: the first time each rule breaks it's printed (so it's in the log
## and in F9 reports). Never changes the game.
func _run_checks(deep: bool, part := 0, parts := 1) -> void:
	for v in SimChecks.run(sim, deep, part, parts):
		var kind := RegEx.create_from_string("[0-9]+").sub(str(v).split(":")[0], "#", true)
		if not _rule_seen.has(kind):
			_rule_seen[kind] = true
			push_warning("RULE BROKEN at tick %d (%d:%02d): %s" % [sim.tick, sim.tick / 600, (sim.tick / 10) % 60, v])


## F9: replay + screenshot + a text summary in a new folder, which then opens. Matt sends the folder.
## Also used for desync reports (prefix "desync_", not opened mid-game).
func save_bug_report(prefix := "", open_folder := true, note := "") -> String:
	var dir := "user://bug_reports/" + prefix + Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	DirAccess.make_dir_recursive_absolute(dir)
	if rec:
		rec.save()
		rec.save(dir + "/replay.bdreplay", true)
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png(dir + "/screenshot.png")
	var log_text := _session_log()
	var lf := FileAccess.open(dir + "/log.txt", FileAccess.WRITE)
	if lf:
		lf.store_string(log_text)
		lf.close()
	var f := FileAccess.open(dir + "/info.txt", FileAccess.WRITE)
	if f:
		f.store_string(note + bug_info() + _error_summary(log_text))
		f.close()
	var abs_dir := ProjectSettings.globalize_path(dir)
	if open_folder and DisplayServer.get_name() != "headless" and OS.get_environment("BD_TEST") == "":
		OS.shell_open(abs_dir)
	if open_folder:
		messages.append(["Bug report saved (F9): " + abs_dir, Time.get_ticks_msec()])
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


static func _log_noise(l: String) -> bool:
	for n in ["leaked", "audio", "ALSA", "V-Sync", "vsync", "pulseaudio", "WASAPI"]:
		if l.containsn(n):
			return true
	return false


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
		if e.k == "u":
			prev_pos[id] = Vector2(e.x, e.y)


# ================================================================ coordinates
func iso(x: float, y: float) -> Vector2:
	if _vsin != 0.0 or _vcos != 1.0:
		var c := sim.N * 0.5
		var dx := x - c
		var dy := y - c
		x = c + dx * _vcos - dy * _vsin
		y = c + dx * _vsin + dy * _vcos
	return Vector2((x - y) * HALF_W, (x + y) * HALF_H)


func world_to_tile(p: Vector2) -> Vector2:
	var a := p.x / HALF_W
	var b := p.y / HALF_H
	var t := Vector2((a + b) / 2.0, (b - a) / 2.0)
	if _vsin != 0.0 or _vcos != 1.0:
		var c := sim.N * 0.5
		var dx := t.x - c
		var dy := t.y - c
		t = Vector2(c + dx * _vcos + dy * _vsin, c - dx * _vsin + dy * _vcos)
	return t


## How far "down the screen" a point on the map is (what's further down is drawn in front).
func dsum(x: float, y: float) -> float:
	if _vsin == 0.0 and _vcos == 1.0:
		return x + y
	var c := sim.N * 0.5
	return 2.0 * c + (x - c) * (_vcos + _vsin) + (y - c) * (_vcos - _vsin)


## Map tiles -> world, as a transform (for things drawn in tile units: fog, floods).
func tile_xform() -> Transform2D:
	var o := iso(0, 0)
	return Transform2D(iso(1, 0) - o, iso(0, 1) - o, o)


## Which way a unit (or animal) faces on screen: when the view is turned, by the way it was last
## seen moving on screen, else the map facing turned with the view.
func _face(e: Dictionary) -> int:
	var f := int(e.get("face", 1))
	if _vsin == 0.0 and _vcos == 1.0:
		return f
	if e.get("k", "") == "u" and prev_pos.has(e.id):
		var a: Vector2 = prev_pos[e.id]
		var dx := (iso(float(e.x) / Sim.M, float(e.y) / Sim.M) - iso(a.x / Sim.M, a.y / Sim.M)).x
		if absf(dx) > 0.05:
			_sface[e.id] = 1 if dx > 0 else -1
	return int(_sface.get(e.id, f * _face_mul))


## Turn the view to this angle (radians), keeping the spot in the middle of the screen where it is.
func set_view_angle(a: float) -> void:
	var mid := world_to_tile(cam.position) if cam != null else Vector2(sim.N / 2.0, sim.N / 2.0)
	view_angle = fposmod(a, TAU)
	_vcos = cos(view_angle)
	_vsin = sin(view_angle)
	if absf(_vsin) < 0.0001 and absf(_vcos - 1.0) < 0.0001:
		_vcos = 1.0
		_vsin = 0.0
	_vq = posmod(int(round(view_angle / (PI / 2.0))), 4)
	_va = posmod(int(round(view_angle / (TAU / VIEW_ANGLES))), VIEW_ANGLES)
	var east := iso(sim.N * 0.5 + 1.0, sim.N * 0.5 - 1.0) - iso(sim.N * 0.5, sim.N * 0.5)
	_face_mul = -1 if east.x < -0.5 else 1
	if cam != null:
		cam.position = iso(mid.x, mid.y)
	if ground != null:
		ground.update_view()
	_sface.clear()
	queue_redraw()


## Q / E: a quarter turn either way (from the nearest quarter, in free mode).
func turn_view(dir: int) -> void:
	var mode := int(Settings.get_v("view_rotation"))
	if mode == 0:
		return
	var q: float = round(view_target / (PI / 2.0))
	view_target = (q + dir) * PI / 2.0


## Ease the view toward where it's been turned to (a quarter turn takes about a quarter second).
func _update_view_turn(delta: float) -> void:
	var mode := int(Settings.get_v("view_rotation"))
	if mode == 0 and (view_target != 0.0 or view_angle != 0.0):
		view_target = 0.0
	var diff := wrapf(view_target - view_angle, -PI, PI)
	if diff == 0.0:
		return
	var step := diff * minf(1.0, delta * 14.0)
	if absf(diff) < 0.003:
		step = diff
	set_view_angle(view_angle + step)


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
	# kept over the map (its four corners, wherever the view has turned them)
	var cs := [iso(0, 0), iso(sim.N, 0), iso(sim.N, sim.N), iso(0, sim.N)]
	var lo := Vector2(minf(minf(cs[0].x, cs[1].x), minf(cs[2].x, cs[3].x)), minf(minf(cs[0].y, cs[1].y), minf(cs[2].y, cs[3].y)))
	var hi := Vector2(maxf(maxf(cs[0].x, cs[1].x), maxf(cs[2].x, cs[3].x)), maxf(maxf(cs[0].y, cs[1].y), maxf(cs[2].y, cs[3].y)))
	cam.position.x = clampf(cam.position.x, lo.x, hi.x)
	cam.position.y = clampf(cam.position.y, lo.y, hi.y)


# ================================================================ input
func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and (ev.keycode == KEY_SHIFT or ev.physical_keycode == KEY_SHIFT):
		shift_down = ev.pressed
	# menus get the mouse first; if it reaches _unhandled_input it's over the map
	if ev is InputEventMouseMotion:
		_over_world = false


func _exit_tree() -> void:
	if rec and sim and sim.tick > 0:
		rec.save("", true)
	Cursors.set_cursor("arrow")
	Mods.set_slot_colors([])


func _unhandled_input(ev: InputEvent) -> void:
	if sim == null:
		return
	if ev is InputEventMouseMotion:
		_over_world = true
		# free view turning: hold the middle mouse button and drag sideways
		if _spin_drag and int(Settings.get_v("view_rotation")) == 2:
			var a := view_angle + (ev as InputEventMouseMotion).relative.x * 0.006
			view_target = a
			set_view_angle(a)
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_MIDDLE:
		_spin_drag = (ev as InputEventMouseButton).pressed and int(Settings.get_v("view_rotation")) == 2
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		# Shift + mouse wheel while placing turns the building (instead of zooming)
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and mb.pressed and mb.shift_pressed \
				and placing != "" and can_rotate(placing):
			_turn_placing()
			get_viewport().set_input_as_handled()
			return
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and mb.pressed:
			var zin := mb.button_index == MOUSE_BUTTON_WHEEL_UP
			if Settings.get_v("invert_zoom"):
				zin = not zin
			var f := 1.0 + 0.12 * float(Settings.get_v("zoom_speed"))
			zoom_level = clampf(zoom_level * (f if zin else 1.0 / f), 0.6, 4.0)
			_apply_zoom()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and not rally_ids.is_empty():
				_place_rally(mb.shift_pressed)
			elif mb.pressed:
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
			if not rally_ids.is_empty():
				rally_ids = []
			elif placing != "" and wall_anchor.x >= 0:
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
			elif not rally_ids.is_empty():
				rally_ids = []
			elif placing != "" and wall_anchor.x >= 0:
				wall_anchor = Vector2i(-1, -1)
			elif placing != "":
				placing = ""
			else:
				hud.toggle_menu()
		elif ev.is_action("rotate_building") and placing != "":
			_turn_placing()
		elif ev.is_action("view_left"):
			turn_view(-1)
		elif ev.is_action("view_right"):
			turn_view(1)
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
		elif ev.is_action("bug_report"):
			save_bug_report()
		elif ev.is_action("debug_view"):
			debug_view = not debug_view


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
	if not rally_ids.is_empty() and _over_world and not hud.menu_open():
		Cursors.set_cursor("flag")
		return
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
	if tg.owner >= 0 and sim.is_enemy(my_slot, tg.owner):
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
			if not sim.ents.has(id) and not sim.quiet_gone.has(id):
				Sfx.play("death", -4.0, 0.1)
				break
	_on_screen.clear()
	var attacked_at = null
	var went_idle := false
	var new_units := 0
	for id in sim.active:      # (not sim.order: that has every tree and rock too)
		var e: Dictionary = sim.ents[id]
		if e.k == "r":
			continue
		if id > _seen_id:
			_seen_id = id
			if e.k == "u" and e.owner == my_slot and sim.tick > 5:
				new_units += 1
		if e.owner == my_slot:
			var old: int = _my_hp.get(id, e.hp)
			# (only blows from someone: hunger, fire and floods have their own messages)
			if e.hp < old and attacked_at == null and int(e.get("hurt", -100)) >= sim.tick - 2:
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
	# only the units near the mouse: the game's 8x8-tile buckets around it (not every unit on the map)
	var t := world_to_tile(world)
	var cl := float(Sim.CELL)
	for gy in range(floori((t.y - 3) / cl), floori((t.y + 3) / cl) + 1):
		for gx in range(floori((t.x - 3) / cl), floori((t.x + 3) / cl) + 1):
			var ul = sim._grid.get(Vector2i(gx, gy))
			if not ul:
				continue
			for id in ul:
				var e: Dictionary = sim.ents.get(id, {})
				if e.is_empty() or e.k != "u":
					continue
				if fog and not vision.can_see(e):
					continue
				var p := unit_screen(e) + Vector2(0, -UNIT_H * 0.4)
				var d := p.distance_to(world)
				if d < best_d or (d == best_d and not best.is_empty() and id < best.id):
					best_d = d
					best = e
	if not best.is_empty():
		return best
	var ti := Vector2i(floori(t.x), floori(t.y))
	if sim.inb(ti.x, ti.y):
		var id: int = sim.occ[sim.idx(ti.x, ti.y)]
		if id != 0 and sim.ents.has(id):
			if fog and not vision.is_explored(ti.x, ti.y):
				return {}
			var pe: Dictionary = sim.ents[id]
			if pe.k == "r" and Mods.data.resources.get(pe.type, {}).get("obstacle", false):
				return {}         # mountains: nothing to select or work (a right-click there just walks)
			return pe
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
		if tg.owner >= 0 and sim.is_enemy(my_slot, tg.owner):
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
					return      # don't pull anyone off what they were doing
				elif gatherers.size() > room:
					messages.append(["Only %d more can work this %s." % [room, sim.bdef(tg).get("name", "farm").to_lower()], Time.get_ticks_msec()])
					# the ones who don't fit carry on with what they were doing
					var nf: Array = gatherers.filter(func(id): return not id in there)
					gatherers = gatherers.filter(func(id): return id in there) + nf.slice(0, room)
					others = others.filter(func(id): return not id in nf.slice(room))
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
					messages.append(["This %s is full (%d inside)." % [str(sim.bdef(tg).get("name", "tower")).to_lower(), int(sim.bdef(tg).garrison)], Time.get_ticks_msec()])
					Sfx.play("ui_error")
					return
				send({"t": "garrison", "ids": fits.slice(0, room), "tgt": tg.id})
				if fits.size() > room:
					messages.append(["Only %d more fit in this %s." % [room, str(sim.bdef(tg).get("name", "tower")).to_lower()], Time.get_ticks_msec()])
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
	rally_ids = []
	wall_anchor = Vector2i(-1, -1)


## The "Spawn point" button: the cursor becomes a flag; a click on the map sets where new troops
## from these buildings go. Clicking one of the buildings itself removes it. Right-click / Esc: cancel.
func start_rally(ids: Array) -> void:
	placing = ""
	rally_ids = ids.filter(func(id): return sim.ents.has(id) and sim.ents[id].owner == my_slot)


func _place_rally(keep: bool) -> void:
	var w := mouse_world()
	var t := world_to_tile(w)
	var ti := Vector2i(floori(t.x), floori(t.y))
	var on := pick(w)
	var clear: bool = not on.is_empty() and on.id in rally_ids
	for id in rally_ids:
		if sim.ents.has(id):
			if clear:
				send({"t": "rally", "b": id, "x": -1, "y": -1})
			else:
				send({"t": "rally", "b": id, "x": ti.x, "y": ti.y})
	click_marks.append([w, Time.get_ticks_msec()])
	Sfx.play("ui_place")
	if not keep:
		rally_ids = []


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
	# turned view: the pieces join up in the directions they now point on screen
	if _vq != 0:
		m = ((m << _vq) | (m >> (4 - _vq))) & 15
	return m


## A wall piece drawn from parts, so it turns smoothly with the view: its post (the middle of the tile)
## and an arm toward each neighbouring wall, each a picture from 128 angles (<kind>_<stage>_post.png,
## _arm.png and their _a1 .. _a127; the arm picture runs toward +x). Arms behind the post first.
## False if the art has no parts (older mods): then the 16 joined pieces are used.
const _WALL_DIRS := [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]


func _draw_wall_turned(e: Dictionary, pattern: String, shadow_only: bool) -> bool:
	if not pattern.contains("%d"):
		return false
	var post := civ_art(e.owner, pattern.replace("%d", "post"))
	if not _art_exists(post):
		return false
	if shadow_only:
		return true          # (thin walls: their parts' shadows made a row of dark teeth)
	var arm := civ_art(e.owner, pattern.replace("%d", "arm"))
	var m := _wall_mask_of(e)
	if _vq != 0:
		m = ((m >> _vq) | (m << (4 - _vq))) & 15      # (back to the map's own directions)
	var parts := []
	for k in 4:
		if m & (1 << k):
			var dv: Vector2 = _WALL_DIRS[k]
			var depth := (dv.x * _vcos - dv.y * _vsin) + (dv.x * _vsin + dv.y * _vcos)
			parts.append([depth, arm, (k - 1) * (VIEW_ANGLES / 4)])
	parts.append([0.0, post, 0])
	parts.sort_custom(func(a, b): return a[0] < b[0])
	var col := team_mod(e.owner)
	for pt in parts:
		var vv := view_art(str(pt[1]), int(pt[2]) + _va)
		var t := Mods.tex(vv[0])
		if t == null:
			continue
		var at := sprite_pos(e.tx, e.ty, 1, t)
		if shadow_only:
			_draw_cast_shadow(t, at, 1, str(pt[1]) + str(pt[2]))
		else:
			_draw_tex(t, at, vv[1], col)
	return true


## A placed wall piece's joins, remembered: they only change when a building goes up or comes down
## (or the view turns), so they aren't looked up from the 4 neighbours for every piece every frame.
var _wmask := {}
var _wmask_key := -1


func _wall_mask_of(e: Dictionary) -> int:
	var key: int = (sim.next_id * 1000003 + sim.ents.size()) * 4 + _vq
	if key != _wmask_key:
		_wmask_key = key
		_wmask.clear()
	var m = _wmask.get(e.id)
	if m == null:
		m = wall_mask(e.tx, e.ty, e.owner)
		_wmask[e.id] = m
	return m


## The wall pieces a click right now would place: the line from the first click to the cursor,
## minus tiles where it can't go. Returns [tiles in the line, tiles that can be built].
func wall_plan() -> Array:
	var pt := _placement_tile()
	var a := wall_anchor if wall_anchor.x >= 0 else pt
	if Mods.data.buildings.get(placing, {}).get("bridge", false):
		# bridges run straight across: along x or along y, whichever way the mouse has gone further
		if absi(pt.x - a.x) >= absi(pt.y - a.y):
			pt.y = a.y
		else:
			pt.x = a.x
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
		var is_br: bool = Mods.data.buildings.get(placing, {}).get("bridge", false)
		messages.append(["Bridges go across water: click on one bank, then the other." if is_br else "Can't build a wall there.", Time.get_ticks_msec()])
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


var _f_ground := true
var _ground_min_zoom := 0.8

func _draw() -> void:
	_f_ground = Settings.get_v("ground_details")
	_ground_min_zoom = [1.2, 0.8, 0.45][clampi(int(Settings.get_v("detail_level")), 0, 2)]
	# winter: a layer of snow over the land (and ice on the water), easing in and out with the season
	var snow := snow_amount()
	if snow > 0.0:
		draw_rect(_view_rect().grow(300), Color(0.94, 0.97, 1.0, 0.34 * snow))
	var _tg := Time.get_ticks_usec()
	_draw_ground_details()
	_draw_stains(_view_rect().grow(60))
	if sim == null:
		return
	_draw_scorch(_view_rect().grow(60))
	_draw_drops()
	_draw_decor(_view_rect())
	_draw_flood()
	_perf("ground", _tg)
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
		var col := Color(0.4, 1, 0.4) if e.owner == my_slot else (Color(1, 1, 0.6) if e.owner < 0 \
			else (Color(1, 0.4, 0.4) if sim.is_enemy(my_slot, e.owner) else Color(0.45, 0.75, 1.0)))
		if e.k == "u":
			_ellipse(unit_screen(e), 9, col)
		else:
			var n := sim.size_of(e)
			var pts := PackedVector2Array([iso(e.tx, e.ty), iso(e.tx + n, e.ty), iso(e.tx + n, e.ty + n), iso(e.tx, e.ty + n), iso(e.tx, e.ty)])
			draw_polyline(pts, col, 1.0)

	# looked up once a frame rather than once per unit
	_f_anim = Settings.get_v("unit_animations")
	# (the tiled "classic" ground can't turn: with the view turned the natural ground stands in)
	var natural := int(Settings.get_v("ground_style")) == 0 or view_angle != 0.0
	if ground != null:
		ground.visible = natural
		if natural and Engine.get_frames_drawn() % 30 == 0:
			ground.update_worn()
	if terrain_layer != null:
		terrain_layer.visible = not natural
	if water_layer != null:
		water_layer.visible = view_angle == 0.0
	_f_shadows = int(Settings.get_v("shadow_quality"))
	_fx = int(Settings.get_v("fx_quality"))
	_fxm = [0.0, 0.4, 1.0, 1.6][clampi(_fx, 0, 3)]
	_bakes_left = 3            # building/tree shadows still to be made: a few a frame, never a hitch
	if (_f_shadows >= 3) != (_cast_soft == 1):
		_cast.clear()
		_cast_soft = 1 if _f_shadows >= 3 else 0
	var tf := CanvasItem.TEXTURE_FILTER_LINEAR if int(Settings.get_v("pixel_filter")) == 1 else CanvasItem.TEXTURE_FILTER_NEAREST
	if texture_filter != tf:
		texture_filter = tf
	# zoomed out: leave out details too small to notice (how far out depends on the "Small details" option)
	_lod = zoom_level < [1.5, 0.9, 0.0][clampi(int(Settings.get_v("detail_level")), 0, 2)]
	_f_blood = Settings.get_v("blood")
	_mhp_cache.clear()
	_sel_set.clear()
	for sid in selected:
		_sel_set[sid] = true
	var keys := PackedInt64Array()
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
	# buildings, resources and units straight from the game's 8x8-tile buckets for the area in view:
	# a couple of hundred buckets instead of reading every tile (which cost a lot when zoomed out)
	cand = []
	var cellf := float(Sim.CELL)
	var gx0 := floori(x0 / cellf) - 1
	var gx1 := floori(x1 / cellf) + 1
	var gy0 := floori(y0 / cellf) - 1
	var gy1 := floori(y1 / cellf) + 1
	var rgrids: Array = sim._rgrid.values()
	for gy in range(gy0, gy1 + 1):
		for gx in range(gx0, gx1 + 1):
			var key := Vector2i(gx, gy)
			var bl = sim._bgrid.get(key)
			if bl:
				cand.append_array(bl)
			for rg in rgrids:
				var rl = rg.get(key)
				if rl:
					cand.append_array(rl)
			var ul = sim._grid.get(key)
			if ul:
				cand.append_array(ul)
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
			depth = dsum(e.x / float(Sim.M), e.y / float(Sim.M))
		else:
			var n := sim.size_of(e)
			if not big.has_point(iso(e.tx + n * 0.5, e.ty + n * 0.5)):
				continue
			depth = dsum(e.tx + n * 0.5, e.ty + n * 0.5)
			if e.has("ax"):
				depth = dsum(float(e.ax) / Sim.M, float(e.ay) / Sim.M)   # a charging animal: where it is now
			elif e.k == "b" and sim.bdef(e).get("bridge", false):
				depth = dsum(e.tx + 0.5, e.ty + 0.5) - 1.5      # a bridge is walked on: drawn under whoever's crossing
		# depth and id packed into one number (depth in 1/256 tile steps, then id): sorted natively,
		# with no little arrays made and no script comparisons, every frame
		keys.append(((int(floor(depth * 256.0)) + 0x40000000) << 32) | int(id))
	_perf("ent:find", _t0)
	var _ts := Time.get_ticks_usec()
	keys.sort()
	_perf("ent:sort", _ts)
	_ts = Time.get_ticks_usec()
	# shadows first, so no shadow ever falls across a sprite drawn before it
	if _f_shadows >= 2 and not _lod:
		for kk in keys:
			var e: Dictionary = sim.ents[kk & 0xffffffff]
			if e.k != "u":
				_draw_static(e, view, true)
	for kk in keys:
		var e: Dictionary = sim.ents[kk & 0xffffffff]
		if e.k == "u":
			_draw_unit(e, view)
		else:
			_draw_static(e, view)
	_draw_sparks()
	_perf("ent:draw", _ts)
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
		if _fx >= 3:
			draw_line(p - dir * 4.0, p - dir, Color(1, 1, 1, 0.25), 1.0)
		draw_line(p - dir, p + dir, Color(0.25, 0.18, 0.12), 1.0)

	_draw_disaster_world(view)
	_draw_life(view)

	# fog of war: drawn by its own child node on top of all this (scripts/fog_layer.gd), so it can be
	# smoothed without smoothing the pixel art

	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k == "b" and e.done and sim.stat(e, "attack", 0) > 0 and selected.size() <= 12:
			var n := sim.size_of(e)
			_range_ring(Vector2(e.tx + n / 2.0, e.ty + n / 2.0), sim.stat(e, "range", 5), Mods.team_color(e.owner))
	for id in selected:
		var e: Dictionary = sim.ents.get(id, {})
		if not e.is_empty() and e.k != "r" and e.owner >= 0:
			_hp_bar(e)
	_draw_spawn_points()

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
			gt = sim.gate_tiles(my_slot, placing, pt.x, pt.y, place_rot & 1)
			if gt.size() < 2:
				gt = sim.gate_tiles(my_slot, placing, pt.x, pt.y, 1 - (place_rot & 1))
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
		var pflip := false
		ppath = civ_art(my_slot, ppath)
		if not d.has("connect_sprites") and not farm and not d.get("flat", false) and not d.get("bridge", false):
			var pv := view_art(ppath, (place_rot if can_rotate(placing) else 0) * (VIEW_ANGLES / 4) + _va)
			ppath = pv[0]
			pflip = pv[1]
		var tex := Mods.team_tex(ppath, Mods.team_color(my_slot))
		if tex and gt.size() < 2:
			var gcol := Color(1, 1, 1, 0.6) if ok else Color(1, 0.3, 0.3, 0.6)
			var flip := pflip
			var spin := clampf((Time.get_ticks_msec() / 1000.0 - _rot_t) / 0.22, 0.0, 1.0)
			if spin < 1.0:
				# just turned: the ghost swings round (narrows to an edge, then opens out the other way)
				var sx := absf(cos(spin * PI))
				var sp := sprite_pos(pt.x, pt.y, n, tex)
				var mid := sp + Vector2(tex.get_width() / 2.0, 0)
				draw_set_transform(mid, 0, Vector2(maxf(sx, 0.05), 1))
				_draw_tex(tex, Vector2(-tex.get_width() / 2.0, 0), flip, gcol)
				draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
			else:
				_draw_tex(tex, sprite_pos(pt.x, pt.y, n, tex), flip, gcol)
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
		if d.get("bridge", false) and not ok and sim.terrain[sim.idx(t.x, t.y)] != 3:
			continue      # the banks at either end: nothing to build there
		var mine_already := not sim.wall_piece_at(my_slot, t.x, t.y).is_empty()
		var pts := PackedVector2Array([iso(t.x, t.y), iso(t.x + 1, t.y), iso(t.x + 1, t.y + 1), iso(t.x, t.y + 1)])
		draw_colored_polygon(pts, Color(0.2, 1, 0.2, 0.3) if ok or mine_already else Color(1, 0.2, 0.2, 0.35))
		if mine_already:
			continue
		if d.get("bridge", false):
			# a bridge piece, turned the way the span runs; only the water part gets built
			if not ok:
				continue
			var btex := Mods.tex(str(d.sprites[2]))
			var along_y: bool = tiles.size() > 1 and (tiles[0] as Vector2i).x == (tiles[tiles.size() - 1] as Vector2i).x
			var gflip: bool = _span_dir({"k": "b", "tx": t.x, "ty": t.y, "rot": 1 if along_y else 0})[1]
			if btex:
				_draw_tex(btex, iso(t.x + 0.5, t.y + 0.5) - Vector2(HALF_W, btex.get_height() - HALF_H), gflip, Color(0.75, 1, 0.75, 0.75))
			continue
		var tex := Mods.team_tex(civ_art(my_slot, str(d.connect_sprites[2]) % wall_mask(t.x, t.y, my_slot, extra)), Mods.team_color(my_slot))
		if tex:
			draw_texture(tex, iso(t.x + 0.5, t.y + 0.5) - Vector2(HALF_W, tex.get_height() - HALF_H),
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
	var img := _img_of(t)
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
		if _face(u) < 0:
			# from the mirrored sheet (no transform switch, which breaks up the sprite batch)
			var mregion := Rect2(tex.get_width() - (f + 1) * fw, 0, fw, fh)
			draw_texture_rect_region(_flipped(tex), Rect2(feet.x - fw / 2.0, feet.y - fh, fw, fh), mregion)
		else:
			draw_texture_rect_region(tex, Rect2(feet.x - fw / 2.0, feet.y - fh, fw, fh), region)
	# the lookout's roof and the front battlements, drawn back over the archers (their heads under the
	# eave, their legs behind the parapet): one picture cut from the tower once, then a single draw
	var front_tex := _tower_front(tower_tex, sim.bdef(e), front, cx, hw, sink)
	if front_tex:
		draw_texture(front_tex, img_pos, team_mod(e.owner))


## The parts of a tower picture that go in front of the archers on its roof, cut out once per picture
## (the rest see-through). Drawing them a pixel column at a time cost 40-60 draws per tower per frame.
var _front_cache := {}


func _tower_front(tower_tex: Texture2D, bd: Dictionary, front: Callable, cx: float, hw: float, sink: float) -> Texture2D:
	var key := tower_tex.get_instance_id()
	if _front_cache.has(key):
		return _front_cache[key]
	var src := _img_of(tower_tex)
	if src == null:
		_front_cache[key] = null
		return null
	if src.is_compressed():
		src.decompress()
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var copy := func(x: int, y0: float, hgt: float) -> void:
		if x < 0 or x >= w:
			return
		var a := maxi(0, int(floor(y0)))
		var b := mini(h, int(floor(y0 + hgt)))
		if b > a:
			out.blit_rect(src, Rect2i(x, a, 1, b - a), Vector2i(x, a))
	var look: Dictionary = bd.get("lookout", {})
	if look.has("eave_row"):
		var er := float(look.eave_row)
		var ehw := float(look.eave_half_w)
		for x in range(int(cx - ehw - 1), int(cx + ehw + 2)):
			copy.call(x, er + (ehw - absf(x + 0.5 - cx)) * 0.5 - 16.0, 18.0)
	for x in range(int(cx - hw - 1), int(cx + hw + 1) + 1):
		copy.call(x, float(front.call(x + 0.5 - cx)) - 4.0, sink + 26.0)
	var t := ImageTexture.create_from_image(out)
	_front_cache[key] = t
	return t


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
	var puffs: int = [0, 2, 4, 6][clampi(_fx, 0, 3)]
	for k in puffs:
		var ph := fmod(t * 0.45 + k / float(puffs), 1.0)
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
## Spawn points: the flag of each selected building of ours, with a dotted line from the building.
func _draw_spawn_points() -> void:
	var flag := Mods.team_tex("res://mods/core/sprites/ui/rally_flag.png", Mods.team_color(my_slot))
	var shown := 0
	for id in selected:
		var b: Dictionary = sim.ents.get(id, {})
		if b.is_empty() or b.k != "b" or b.owner != my_slot or not sim.bdef(b).has("trains"):
			continue
		var r: Vector2i = b.get("rally", Vector2i(-1, -1))
		if r.x < 0 or shown >= 12:
			continue
		shown += 1
		var n := sim.size_of(b)
		_dotted(iso(b.tx + n / 2.0, b.ty + n / 2.0), iso(r.x + 0.5, r.y + 0.5), Color(1, 1, 0.85, 0.75))
		_flag_at(flag, iso(r.x + 0.5, r.y + 0.5), 1.0)


func _flag_at(flag: Texture2D, foot: Vector2, alpha: float) -> void:
	if flag:
		draw_texture(flag, foot - Vector2(4, 28), Color(1, 1, 1, alpha))


func _dotted(a: Vector2, b: Vector2, col: Color) -> void:
	var len := a.distance_to(b)
	var steps := int(len / 6.0)
	for i in range(1, steps):
		var p := a.lerp(b, float(i) / steps)
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), col)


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
	var act := _work_action(e) if _f_anim else ""
	var rows: Dictionary = d.get("anim_rows", {})
	if act == "fish" and rows.has("hunt"):
		row = int(rows["hunt"])         # holding the rod out (the spear-raised pose)
		f = 0
	elif act != "" and rows.has(act):
		row = int(rows[act])
		f = int(Time.get_ticks_msec() / 140 + e.id * 3) % maxi(1, int(d.get("anim_frames", 4)))
	var region := Rect2(f * fw, row * fh, fw, fh)
	if _f_shadows >= 1:
		draw_texture(_shadow_tex(), p + Vector2(-12, -5))
	# effects: a flash and sparks when hit, dust underfoot when walking
	if _fx >= 2:
		var lh = _last_hp.get(e.id)
		if lh != null and e.hp < int(lh):
			_hit_until[e.id] = Time.get_ticks_msec() + 140
			_spawn_sparks(p + Vector2(0, -fh * 0.45), 5 if _fx == 2 else 9, Color(1.0, 0.85, 0.5))
		_last_hp[e.id] = e.hp
	if _fx >= 3 and e.st in ["move", "attack", "return", "gather", "build"] and not e.path.is_empty() and e.pi < e.path.size():
		var tt: float = Time.get_ticks_msec() / 1000.0 + e.id * 0.37
		for k in 2:
			var ph := fmod(tt * 2.2 + k * 0.5, 1.0)
			draw_circle(p + Vector2(-_face(e) * (4 + ph * 7), -1 - ph * 3), 1.5 + ph * 2.5, Color(0.62, 0.52, 0.38, 0.32 * (1.0 - ph)))
	var cold: bool = e.get("cold", false)      # (below this also means "tinted": mad or just hit)
	var breath := cold                          # breath clouds only in the real cold
	var mad: bool = e.st == "cannibal" or e.st == "feast" or e.get("awol", false)
	if e.st == "feast" and not e.get("body", {}).is_empty():
		if Settings.get_v("blood"):
			var span := maxf(1.0, float(int(e.get("feast_until", 0)) - int(e.get("feast_from", 0))))
			var grow := clampf(float(sim.tick - int(e.get("feast_from", sim.tick))) / span, 0.0, 1.0)
			_draw_blood_pool(iso(float(e.body.x) / Sim.M, float(e.body.y) / Sim.M) + Vector2(0, 5), e.id, 0.8 + 0.4 * grow, 1.0)
		var bd: Dictionary = e.body.duplicate()      # (a copy: drawing never writes into the game state)
		bd["eaten"] = _feast_progress(e)
		_draw_body(bd, e.owner)
	if mad:
		cold = true
		# wild-eyed and flushed while hunting; only faintly while eating (so the blood shows)
		cold_tint = Color(1.3, 0.72, 0.68) if e.st == "cannibal" else Color(1.1, 0.92, 0.9)
	else:
		cold_tint = Color(0.72, 0.86, 1.25)
	# facing left: drawn from a mirrored copy of the sheet (made once), so there's no transform switch
	# between sprites and they stay batched; in the mirrored sheet frame f sits at the other end
	if _hit_until.has(e.id):
		if Time.get_ticks_msec() < int(_hit_until[e.id]):
			cold = true
			cold_tint = Color(1.9, 1.5, 1.4)
		else:
			_hit_until.erase(e.id)
	if _face(e) < 0:
		var ftex := _flipped(tex)
		var mregion := Rect2(tex.get_width() - (f + 1) * fw, row * fh, fw, fh)
		draw_texture_rect_region(ftex, Rect2(p.x - fw / 2.0, p.y - fh + foot, fw, fh), mregion, cold_tint if cold else Color.WHITE)
	else:
		draw_texture_rect_region(tex, Rect2(p.x - fw / 2.0, p.y - fh + foot, fw, fh), region, cold_tint if cold else Color.WHITE)
	if _f_blood and (int(e.get("bloody_until", 0)) > sim.tick or e.st == "feast"):
		_draw_bloodied(e, p, fh, foot)
	if act == "fish":
		_draw_fishing_line(e, p, fh)
	if e.st == "cannibal" or e.st == "feast":
		_cannibal_fx(e, p, fh)
	if breath and not _lod:
		# breath clouds puffing in the cold
		var ph := fmod(Time.get_ticks_msec() / 900.0 + e.id * 0.37, 1.0)
		if ph < 0.6:
			var bp := p + Vector2(5 * _face(e) + ph * 6 * _face(e), -fh * 0.8 - ph * 5)
			draw_circle(bp, 1.5 + ph * 2.0, Color(1, 1, 1, 0.55 * (1.0 - ph / 0.6)))
	# carrying a load home: show it on the shoulder
	if e.carry_n > 0 and act == "" and not _lod and d.has("carry_sprite"):
		var ct := Mods.tex(d.carry_sprite)
		var ci: int = ["food", "wood", "clay", "metal"].find(e.carry_t)
		if ct and ci >= 0:
			var cs := ct.get_height()
			var bob := 1.0 if (e.st in ["move", "return", "retire"] and int(Time.get_ticks_msec() / 200) % 2 == 0) else 0.0
			draw_texture_rect_region(ct, Rect2(p.x - cs / 2.0 - 4.0 * _face(e), p.y - fh * 0.78 + bob, cs, cs), Rect2(ci * cs, 0, cs, cs))
	if (Settings.always_show_health or e.hp < _max_hp_of(e)) and not _sel_set.has(e.id):
		_hp_bar(e)
	var starving: bool = e.owner >= 0 and sim.players[e.owner].get("starving", false)
	if starving:
		_draw_hunger(e, p + Vector2(0, -fh + foot - 9), mad)
	# my villagers with nothing to do: a "?" over their heads until they get an order
	if e.owner == my_slot and e.st == "idle" and d.get("can_build", false) and not e.get("arms", false):
		_draw_question(p + Vector2(0, -fh + foot - (20 if starving else 6)))


var _flip_cache := {}


## The same picture mirrored left-right, made the first time it's needed and kept.
func _flipped(tex: Texture2D) -> Texture2D:
	var t = _flip_cache.get(tex)
	if t == null:
		var img := _img_of(tex)
		if img == null:
			return tex
		img = img.duplicate()
		if img.is_compressed():
			img.decompress()
		img.flip_x()
		t = ImageTexture.create_from_image(img)
		_flip_cache[tex] = t
	return t


var _f_anim := true
var _lod := false
var _f_blood := true
var _mhp_cache := {}
var _sel_set := {}


## A unit's full health: the same for every unit of a type and owner, so worked out once a frame.
func _max_hp_of(e: Dictionary) -> int:
	var k: int = e.owner * 1000003 + hash(e.type)
	var v = _mhp_cache.get(k)
	if v == null:
		v = sim.max_hp(e)
		_mhp_cache[k] = v
	return v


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
	# one of 8 shapes, at sizes in tenths: painted once into a small picture, then one draw each frame
	# (painting it from ~50 dots every frame was slow with a few of these about)
	var sz := clampf(snappedf(size, 0.1), 0.3, 2.0)
	var key := Vector2i(posmod(seed, 8), int(round(sz * 10)))
	var t: Texture2D = _pool_cache.get(key)
	if t == null:
		t = _bake_pool(key.x, sz)
		_pool_cache[key] = t
	var cc := Vector2(floorf(c.x / 2.0) * 2.0, floorf(c.y / 2.0) * 2.0)
	draw_texture(t, cc - t.get_size() / 2.0, Color(1, 1, 1, alpha))


var _pool_cache := {}


func _bake_pool(variant: int, size: float) -> Texture2D:
	var half := int(ceil(30.0 * size)) + 4
	half += half % 2
	var img := Image.create(half * 2, half, false, Image.FORMAT_RGBA8)
	var o := Vector2(half, half / 2.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = variant * 7919 + 17
	var dot := func(q: Vector2, w: int, col: Color) -> void:
		var p := Vector2i(int(floorf(q.x / 2.0) * 2.0 + o.x), int(floorf(q.y / 2.0) * 2.0 + o.y))
		img.fill_rect(Rect2i(p, Vector2i(w, w)).intersection(Rect2i(0, 0, img.get_width(), img.get_height())), col)
	var n := int(44 * size)
	for i in n:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 19.0 * size
		var col: Color = BLOOD[rng.randi() % BLOOD.size()]
		col.a = 0.9 if r < 12.0 * size else 0.7
		dot.call(Vector2(cos(a) * r, sin(a) * r * 0.5), 2 * (1 + rng.randi() % 2), col)
	# a few spatters further out
	for i in 5:
		var a := rng.randf() * TAU
		var r := (20.0 + rng.randf() * 8.0) * size
		var col: Color = BLOOD[rng.randi() % BLOOD.size()]
		col.a = 0.8
		dot.call(Vector2(cos(a) * r, sin(a) * r * 0.5), 2, col)
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- famine: cannibal attack and feast effects
var _beast_px := {}        # wild animal id -> where it's drawn while out of its spot (smoothed)
var _bite_seen := {}      # hunter id -> the tick of the last blow we showed
var _feast_seen := {}     # hunter id -> true once the kill burst was shown
var _gore_t := {}         # hunter id -> next time (ms) to fling blood while eating
var _drops: Array = []    # [world pos, time ms] blood dripped on the ground during the attack


func _feast_progress(e: Dictionary) -> float:
	var span := maxf(1.0, float(int(e.get("feast_until", 0)) - int(e.get("feast_from", 0))))
	return clampf(float(sim.tick - int(e.get("feast_from", sim.tick))) / span, 0.0, 1.0)


func _spawn_blood(at: Vector2, n: int, spread := 1.0) -> void:
	if _sparks.size() > 300:
		return
	var now := Time.get_ticks_msec()
	for i in n:
		var c: Color = BLOOD[randi() % BLOOD.size()]
		_sparks.append([at, now - randi() % 80, c, randi() % 1000, spread])


func _cannibal_fx(e: Dictionary, p: Vector2, fh: float) -> void:
	if not _f_blood:
		return
	var now := Time.get_ticks_msec()
	if e.st == "cannibal":
		_feast_seen.erase(e.id)
		var t: Dictionary = sim.ents.get(int(e.tgt), {})
		# each blow: a spray of blood off the victim, and drops on the ground under them
		if not t.is_empty() and sim.tick - e.act_tick <= 1 and int(_bite_seen.get(e.id, -1)) != e.act_tick:
			_bite_seen[e.id] = e.act_tick
			var tp := unit_screen(t)
			_spawn_blood(tp + Vector2(0, -fh * 0.5), 10, 1.3)
			_hit_until[t.id] = now + 160
			for k in 3:
				_drops.append([tp + Vector2(randf_range(-8, 8), randf_range(-3, 3)), now])
		return
	# the kill: a burst as the body drops
	var bd: Dictionary = e.get("body", {})
	if bd.is_empty():
		return
	var bp := iso(float(bd.x) / Sim.M, float(bd.y) / Sim.M)
	if not _feast_seen.has(e.id):
		_feast_seen[e.id] = true
		_spawn_blood(bp + Vector2(0, -6), 26, 1.8)
	# eating: bits of blood flung up as they tear at it, every so often
	if now >= int(_gore_t.get(e.id, 0)):
		_gore_t[e.id] = now + 260 + randi() % 260
		_spawn_blood(bp + Vector2(_face(e) * -3, -4), 4 + randi() % 4, 0.8)


## Blood dripped on the ground during the attack: dark spots that dry up over 20 seconds.
func _draw_drops() -> void:
	if _drops.is_empty() or not _f_blood:
		return
	var now := Time.get_ticks_msec()
	var keep := []
	for dr in _drops:
		var age := float(now - int(dr[1])) / 20000.0
		if age >= 1.0:
			continue
		keep.append(dr)
		var c: Color = BLOOD[2]
		c.a = 0.85 * (1.0 - age)
		draw_rect(Rect2((dr[0] / 2.0).floor() * 2.0, Vector2(2, 2)), c)
	_drops = keep



## Blood around the mouth, down the chest and on the hands of a villager who ate someone; it fades
## over the last 30 seconds.
func _draw_bloodied(e: Dictionary, p: Vector2, fh: float, foot: float) -> void:
	var left := float(int(e.get("bloody_until", 0)) - sim.tick)
	var a := clampf(left / (30.0 * Sim.TPS), 0.0, 1.0)
	if e.st == "feast":
		a = clampf(0.35 + _feast_progress(e) * 0.8, 0.0, 1.0)     # bloodier with every mouthful
	var top := p.y - fh + foot
	var s: float = float(_face(e))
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
	var side := 1.0 if _face(b) > 0 else -1.0
	draw_set_transform(p + Vector2(0, -3), side * PI / 2.0, Vector2(1, 1))
	draw_texture_rect_region(tex, Rect2(-fw / 2.0, -fh * 0.55, fw, fh), Rect2(0, 0, fw, fh), Color(0.62, 0.6, 0.58, 0.95))
	# torn open where they're being eaten: red patches over the chest and belly that spread
	if _f_blood:
		var g := clampf(float(b.get("eaten", 0.0)), 0.0, 1.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(b.get("x", 0)) * 31 + int(b.get("y", 0))
		for i in int(4 + g * 14):
			var q := Vector2(rng.randf_range(-fw * 0.18, fw * 0.18), rng.randf_range(-fh * 0.3, fh * 0.12))
			var col: Color = BLOOD[rng.randi() % BLOOD.size()]
			col.a = 0.95
			draw_rect(Rect2((q / 2.0).floor() * 2.0, Vector2(2, 2) * (1 + rng.randi() % 2)), col)
		if g > 0.4:
			draw_rect(Rect2(Vector2(-3, -fh * 0.16), Vector2(6, 4)), Color8(70, 8, 10, 230))     # the opened belly
			draw_rect(Rect2(Vector2(-1, -fh * 0.16 + 1), Vector2(3, 2)), Color8(190, 120, 110, 230))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)


## Which job animation a unit should show right now ("" = none).
func _work_action(e: Dictionary) -> String:
	if e.st == "feast":
		return "butcher"     # crouched over the body, tearing at it
	if e.st == "cannibal" and e.path.is_empty() and sim.tick - e.act_tick < 15:
		return "chop"        # clubbing the victim, blow after blow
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


## Fishing: a rod held out over the water, the line sagging down to a bobber that dips now and then.
func _draw_fishing_line(e: Dictionary, p: Vector2, fh: float) -> void:
	var t: Dictionary = sim.ents.get(e.tgt, {})
	if t.is_empty():
		return
	var tip := p + Vector2(14 * _face(e), -fh * 0.72)
	var hand := p + Vector2(4 * _face(e), -fh * 0.42)
	draw_line(hand, tip, Color(0.42, 0.3, 0.18), 1.5)
	var tt: float = Time.get_ticks_msec() / 1000.0 + e.id * 0.9
	var c := iso(float(t.tx) + 0.5, float(t.ty) + 0.5)
	var bob := c + Vector2(sin(e.id * 1.3) * 8.0, cos(e.id * 0.7) * 4.0)
	var dip := 2.0 if fmod(tt, 3.1) < 0.35 else sin(tt * 3.0) * 0.6
	bob.y += dip
	var mid := (tip + bob) / 2 + Vector2(0, 6)
	var pts := PackedVector2Array()
	for i in 9:
		var k := i / 8.0
		pts.append(tip.lerp(mid, k).lerp(mid.lerp(bob, k), k))
	draw_polyline(pts, Color(0.92, 0.92, 0.85, 0.75), 1.0)
	draw_circle(bob, 2.0, Color(0.85, 0.2, 0.15))
	draw_circle(bob + Vector2(0, -1), 1.0, Color(1, 1, 1))
	if dip > 1.0:
		draw_arc(bob + Vector2(0, 1), 5.0, 0, TAU, 12, Color(0.9, 0.96, 1.0, 0.5), 1.0)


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


func _draw_static(e: Dictionary, view: Rect2, shadow_only := false) -> void:
	var n := sim.size_of(e)
	# (the top corner of its footprint, as it would be unturned: from the footprint's middle, so a
	# turned view still stands it in the right place)
	var anchor := iso(e.tx + n * 0.5, e.ty + n * 0.5) - Vector2(0, n * HALF_H)
	if not view.grow(120).has_point(anchor):
		return
	var tex: Texture2D
	_draw_vflip = -1
	_draw_team = Color.WHITE
	_draw_like = ""
	_draw_over = null
	_draw_over_t = 0.0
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
			var mate: Dictionary = sim.ents.get(int(e.pair), {})
			# the half nearer the bottom of the screen draws the whole gate (so it sorts in front)
			var front: bool = e.get("gfront", false) if mate.is_empty() else (dsum(e.tx, e.ty) > dsum(mate.tx, mate.ty) or (dsum(e.tx, e.ty) == dsum(mate.tx, mate.ty) and e.get("gfront", false)))
			if not front or shadow_only:
				return
			if not mate.is_empty():
				var ws: Array = d.wide_sprites
				# a picture from 128 angles about the gate's middle (_c, _c_a1 .. _c_a127): it turns with the view
				var cpath := civ_art(e.owner, str(ws[mini(stage, ws.size() - 1)]).replace("%d", "c"))
				if _art_exists(cpath):
					var gax := int(e.get("gaxis", 0))
					var gp := blend_pair(cpath, gax * (VIEW_ANGLES / 4))
					var vv: Array = gp[0]
					var gt := Mods.tex(vv[0])
					if gt:
						var gmid := Vector2(e.tx + mate.tx + 1, e.ty + mate.ty + 1) / 2.0
						var gat := iso(gmid.x, gmid.y) - Vector2(gt.get_width() / 2.0, gt.get_height() - 2 * HALF_H)
						if shadow_only:
							_draw_cast_shadow(gt, gat, 2, cpath)
						else:
							_blend_draw(gt, Mods.tex(gp[1][0]), gp[2], gat, false, team_mod(e.owner))
					return
				# which way the gate runs on screen picks the picture; it sits over the middle of its two tiles
				var axis := int(e.get("gaxis", 0))
				var adir := iso(e.tx + 0.5 + (1 if axis == 0 else 0), e.ty + 0.5 + (0 if axis == 0 else 1)) - iso(e.tx + 0.5, e.ty + 0.5)
				var art := 0 if adir.x * adir.y > 0 else 1
				var wt := Mods.team_tex_slot(civ_art(e.owner, str(ws[mini(stage, ws.size() - 1)]) % art), e.owner)
				if wt:
					var mid := (iso(e.tx + 0.5, e.ty + 0.5) + iso(mate.tx + 0.5, mate.ty + 0.5)) / 2.0
					var off := Vector2(-HALF_W / 2.0, HALF_H / 2.0) if art == 0 else Vector2(HALF_W / 2.0, HALF_H / 2.0)
					var nimg := wt.get_width() / (2.0 * HALF_W)
					draw_texture(wt, mid + off - Vector2(wt.get_width() / 2.0, wt.get_height() - nimg * HALF_H))
				return
		if d.has("connect_sprites"):
			var cs: Array = d.connect_sprites
			if _draw_wall_turned(e, str(cs[mini(stage, cs.size() - 1)]), shadow_only):
				return
			spath = str(cs[mini(stage, cs.size() - 1)]) % _wall_mask_of(e)
		# farms: the field's colour shows its soil
		if e.has("soil") and stage >= 1:
			var ss: Array = d.get("soil_sprites" if stage == 2 else "soil_sprites_building", [])
			if ss.size() > 0:
				spath = ss[clampi(int(e.soil) * ss.size() / 101, 0, ss.size() - 1)]
		var bpath := civ_art(e.owner, spath)
		if d.get("bridge", false) and _has_turns(bpath):
			# bridge pieces: drawn running along x, turned a quarter for pieces along y, plus the view
			var bb := blend_pair(bpath, int(e.get("rot", 0)) * (VIEW_ANGLES / 4))
			var bv: Array = bb[0]
			_draw_team = team_mod(e.owner)
			_draw_over = Mods.tex(bb[1][0])
			_draw_over_t = bb[2]
			bpath = bv[0]
			_draw_vflip = 1 if bv[1] else 0
		if not d.has("connect_sprites") and not e.has("soil") and not d.get("flat", false) and not d.get("bridge", false):
			# each building has a picture from 128 angles (_a1-_a127.png): the one for the way it faces on screen
			_draw_like = bpath
			var bp := blend_pair(bpath, int(e.get("rot", 0)) * (VIEW_ANGLES / 4))
			var vv: Array = bp[0] if float(bp[2]) < 0.5 else bp[1]
			if bp[0][1] or bp[1][1]:
				vv = view_art(bpath, int(e.get("rot", 0)) * (VIEW_ANGLES / 4) + _va)     # (mirrored art: no blending)
			else:
				vv = bp[0]
				_draw_over = Mods.tex(bp[1][0])
				_draw_over_t = bp[2]
			bpath = vv[0]
			_draw_vflip = 1 if vv[1] else 0
			tex = Mods.tex(bpath)
			_draw_team = team_mod(e.owner)
		else:
			tex = Mods.team_tex_slot(bpath, e.owner)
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
			# a wild animal out of its spot (charging, or walking back): drawn where it is, smoothed
			var face := _face(e)
			if e.has("ax"):
				var want := iso(float(e.ax) / Sim.M, float(e.ay) / Sim.M) - Vector2(0, HALF_H)
				var cur: Vector2 = _beast_px.get(e.id, anchor)
				cur = cur.lerp(want, 0.25)
				_beast_px[e.id] = cur
				anchor = cur
				fi = 0                                   # head up, charging
				if sim.tick - int(e.get("gored", -99)) < 4:
					anchor += Vector2(4 * face, -2)      # the lunge
				elif int(Time.get_ticks_msec() / 120) % 2 == 0:
					anchor.y -= 1.5                      # galloping
			elif _beast_px.has(e.id):
				_beast_px.erase(e.id)
			if shadow_only:
				draw_texture(_shadow_tex(), anchor + Vector2(-12, 2 * HALF_H - 7))
				return
			var lhp = _last_hp.get(e.id)
			if lhp != null and int(e.hp) < int(lhp) and _fx >= 1:
				_spawn_blood(anchor + Vector2(0, HALF_H), 6)
			_last_hp[e.id] = int(e.hp)
			var dst := Rect2(anchor.x - fw / 2.0, anchor.y - (h - 2 * HALF_H), fw, h)
			if face < 0:
				dst = Rect2(dst.position.x + fw, dst.position.y, -fw, h)
			var tint := Color.WHITE
			if e.has("ax") and e.get("alive", false):
				tint = Color(1.25, 0.9, 0.85)             # enraged
			draw_texture_rect_region(st, dst, Rect2(fi * fw, 0, fw, h), tint)
			# wounded big game: a small health bar
			var mhp := int(rd.get("hp", 1))
			if e.get("alive", false) and mhp > 1 and int(e.hp) < mhp:
				var bw := 22.0
				var by := anchor.y - (h - 2 * HALF_H) + 10
				draw_rect(Rect2(anchor.x - bw / 2, by, bw, 3), Color(0, 0, 0, 0.6))
				draw_rect(Rect2(anchor.x - bw / 2, by, bw * float(e.hp) / mhp, 3), Color(0.85, 0.3, 0.2))
			return
		if rd.get("water", false):
			# fish: a shoal drifting under the surface, now and then breaking it
			if shadow_only:
				return
			var sp2: Array = rd.get("sprites", [])
			var ft := Mods.tex(sp2[int(e.get("var", 0)) % sp2.size()]) if sp2.size() > 0 else null
			if ft == null:
				return
			var tt: float = Time.get_ticks_msec() / 1000.0 + e.id * 1.7
			var off := Vector2(sin(tt * 0.8) * 5.0, cos(tt * 0.6) * 2.0)
			var fa := clampf(float(e.amount) / maxf(1.0, float(rd.get("amount", 40))), 0.35, 1.0)
			draw_texture(ft, anchor - Vector2(ft.get_width() / 2.0, ft.get_height() - 2 * HALF_H) + off, Color(1, 1, 1, fa))
			var ph := fmod(tt * 0.45, 1.0)
			if ph < 0.3:
				var c := anchor + Vector2(0, HALF_H) + off
				draw_arc(c, 3.0 + ph * 22.0, 0, TAU, 16, Color(0.9, 0.96, 1.0, 0.5 * (1.0 - ph / 0.3)), 1.0)
			return
		var sp: Array = rd.get("sprites", [])
		if sp.is_empty():
			return
		tex = Mods.tex(sp[e.get("var", 0) % sp.size()])
	if tex:
		var at := sprite_pos(e.tx, e.ty, n, tex) if e.k == "b" else anchor - Vector2(n * HALF_W, tex.get_height() - n * 2 * HALF_H)
		var flip := _flip_of(e) if _draw_vflip < 0 else _draw_vflip == 1
		if shadow_only:
			# things lying flat on the ground (fields, clay pits: "flat" in the data) cast no shadow:
			# one made them look like they float
			if not (bdef_or_res(e).get("flat", false)):
				_draw_cast_shadow(tex if not flip else _flipped(tex), at, n, _draw_like)
			return
		# a building being hit: puffs of dust and grit
		if e.k == "b" and _fx >= 2 and e.owner >= 0:
			var lh = _last_hp.get(e.id)
			if lh != null and e.hp < int(lh):
				_spawn_sparks(anchor + Vector2(0, -tex.get_height() * 0.4), 3 if _fx == 2 else 6, Color(0.75, 0.66, 0.52))
			_last_hp[e.id] = e.hp
		if view_angle != 0.0 and bdef_or_res(e).get("flat", false) and not bdef_or_res(e).get("bridge", false):
			# flat on the ground (fields, clay pits): turned with the ground itself, so the rows and the
			# edges stay on their tiles at any angle
			var c := iso(e.tx + n * 0.5, e.ty + n * 0.5)
			var pj := Transform2D(Vector2(HALF_W, HALF_H), Vector2(-HALF_W, HALF_H), Vector2.ZERO)
			var m := pj * Transform2D(view_angle, Vector2.ZERO) * pj.affine_inverse()
			draw_set_transform_matrix(Transform2D(m.x, m.y, c - m.basis_xform(c)))
			draw_texture(tex, at)
			draw_set_transform_matrix(Transform2D.IDENTITY)
		else:
			_blend_draw(tex, _draw_over, _draw_over_t, at, flip, _draw_team)
		if e.k == "b" and e.done and sim.bdef(e).has("gate_sprites"):
			_draw_bridge_gates(e, at, flip)
		if e.k == "b" and int(e.get("claim", -1)) >= 0:
			_draw_claim_flag(e)
		if e.k == "b" and e.done and e.owner >= 0 and sim.bdef(e).has("firewood_per_min") and sim.season_def().get("cold", false) \
				and not sim.players[e.owner].get("no_firewood", false):
			if Settings.get_v("chimney_smoke") and _fx >= 1:
				_draw_smoke(e)
		if e.k == "b" and e.get("garrison", []).size() > 0 and "tower" in sim.bdef(e).get("tags", []):
			_draw_garrison(e, tex, at)


## Which picture of a building to draw: v = the angle it's seen from, in 128ths of a turn (its own
## turn x 32 + the view's angle), so it turns smoothly with the ground and stays on its tiles. The
## pictures are <name>.png (angle 0) and <name>_a1 .. _a127.png next to it (tools/gen_buildings_all.py).
## Art with only quarter turns (<name>_v1-_v3.png, older mods) uses the nearest of those; art with one
## picture shows it, mirrored for the odd quarters. Returns [path, mirror?]; checked once per path.
var _view_cache: Dictionary = {}
var _draw_vflip := -1        # set while drawing a building: its side's picture is mirrored (1) or not (0)


func view_art(path: String, v: int) -> Array:
	v = posmod(v, VIEW_ANGLES)
	if v == 0:
		return [path, false]
	var key := path + "|" + str(v)
	if not _view_cache.has(key):
		var res: Array = [path, false]
		var ap := path.get_basename() + "_a%d.png" % v
		if _art_exists(path.get_basename() + "_turn.png"):
			res = [path.get_basename() + "_turn.png#%d" % v, false]      # (a frame of the sheet: Mods.tex)
		elif _art_exists(ap):
			res = [ap, false]
		else:
			var q := posmod(int(round(v * 4.0 / VIEW_ANGLES)), 4)
			var vp := path.get_basename() + "_v%d.png" % q
			if q == 0:
				res = [path, false]
			elif _art_exists(vp):
				res = [vp, false]
			else:
				res = [path, q % 2 == 1]
		_view_cache[key] = res
	return _view_cache[key]


## Has this picture its turned versions (a sheet, or loose _a1.. files)?
func _has_turns(p: String) -> bool:
	return _art_exists(p.get_basename() + "_turn.png") or _art_exists(p.get_basename() + "_a1.png")


## A texture's pixels at its drawn size (sheet frames can't use get_image()).
func _img_of(t: Texture2D) -> Image:
	return t.full_image().duplicate() if t is ScaledFrame else t.get_image()


func _art_exists(p: String) -> bool:
	return ResourceLoader.exists(p) if p.begins_with("res://") else FileAccess.file_exists(ProjectSettings.globalize_path(p))


## How many ways a building can be turned while placing it: gates 2 (across or along), others 4.
func rot_steps(type: String) -> int:
	return 2 if int(Mods.data.buildings.get(type, {}).get("span", 1)) > 1 else 4


## Is this building drawn mirrored? Its own turn (placed turned), flipped again on odd quarter turns of
## the view; bridges by which way their span runs on screen.
func _flip_of(e: Dictionary) -> bool:
	if e.k != "b":
		return false
	var d: Dictionary = sim.bdef(e)
	if d.get("bridge", false):
		return _span_dir(e)[1]
	if d.has("connect_sprites"):
		return false          # wall pieces: their joins already point the right way
	if d.get("flat", false) and view_angle != 0.0:
		return false          # (fields turn with the ground instead)
	var own := int(e.get("rot", 0)) == 1
	return own != (_vq % 2 == 1)


## A bridge's span on screen: [the step along the map that points down the screen, mirrored?]
func _span_dir(e: Dictionary) -> Array:
	var step := Vector2i(1, 0) if int(e.get("rot", 0)) == 0 else Vector2i(0, 1)
	var c := Vector2(e.tx + 0.5, e.ty + 0.5)
	var d := iso(c.x + step.x, c.y + step.y) - iso(c.x, c.y)
	if d.y < 0 or (d.y == 0 and d.x < 0):
		step = -step
		d = -d
	return [step, d.x < 0]


## A gated bridge: a gatehouse over each end of the span (the pieces with no more bridge beyond them),
## doors open or shut.
func _draw_bridge_gates(e: Dictionary, at: Vector2, flip: bool) -> void:
	var gs: Dictionary = sim.bdef(e).gate_sprites
	if _has_turns(str(gs.get("a_open", ""))):
		# pictures from 128 angles: "a" is the gatehouse at the -x end of a piece running along x (-y
		# for one along y), "b" the +x end; turned like the deck
		var step := Vector2i(1, 0) if int(e.get("rot", 0)) == 0 else Vector2i(0, 1)
		var stt := "closed" if e.get("locked", false) else "open"
		for end in ["a", "b"]:
			var t: Vector2i = Vector2i(e.tx, e.ty) + (step if end == "b" else -step)
			if sim.inb(t.x, t.y):
				var n: Dictionary = sim.ents.get(sim.occ[sim.idx(t.x, t.y)], {})
				if not n.is_empty() and n.k == "b" and n.type == e.type and n.owner == e.owner:
					continue
			var bp := blend_pair(str(gs.get(end + "_" + stt, "")), int(e.get("rot", 0)) * (VIEW_ANGLES / 4))
			var gt := Mods.tex(bp[0][0])
			if gt:
				_blend_draw(gt, Mods.tex(bp[1][0]), bp[2], at, false, team_mod(e.owner))
		return
	var step: Vector2i = _span_dir(e)[0]          # (points to the "b" end: the one lower on screen)
	var st := "closed" if e.get("locked", false) else "open"
	for end in ["a", "b"]:
		var t: Vector2i = Vector2i(e.tx, e.ty) + (step if end == "b" else -step)
		var more := false
		if sim.inb(t.x, t.y):
			var n: Dictionary = sim.ents.get(sim.occ[sim.idx(t.x, t.y)], {})
			more = not n.is_empty() and n.k == "b" and n.type == e.type and n.owner == e.owner
		if more:
			continue
		var gt := Mods.tex(str(gs.get(end + "_" + st, "")))
		if gt:
			_draw_tex(gt, at, flip)


## A picture at a spot, mirrored (a building turned the other way) if asked.
func _draw_tex(tex: Texture2D, at: Vector2, flip: bool, mod := Color.WHITE) -> void:
	if not flip:
		draw_texture(tex, at, mod)
		return
	# a mirrored copy of the picture (made once): no transform switch, so the sprites stay batched
	draw_texture(_flipped(tex), at, mod)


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
	if sim == null or sim.season_ticks <= 0:
		return
	if sim.disaster.get("active", false) and sim.disaster.id == "blizzard":
		_draw_blizzard(ci)
		return
	if not Settings.get_v("weather") or _fx == 0:
		return
	var sn := sim.season()
	var vp := get_viewport_rect().size
	var t := Time.get_ticks_msec() / 1000.0
	if sn == "winter":
		var gust := sin(t * 0.25) * 30.0
		for i in int(300 * _fxm):
			var sx := fposmod(i * 97.13 + sin(t * 0.7 + i) * 18.0 + t * (12.0 + gust), vp.x)
			var sy := fposmod(i * 53.71 + t * (30.0 + (i % 5) * 11.0), vp.y)
			var r := 1.0 + (i % 4) * 0.55
			ci.draw_circle(Vector2(sx, sy), r, Color(1, 1, 1, 0.5 + (i % 3) * 0.15))
	elif sn == "autumn":
		var cols := [Color8(204, 112, 40), Color8(222, 160, 60), Color8(170, 74, 36)]
		for i in int(45 * _fxm):
			var sx := fmod(i * 211.7 + t * 22.0 + sin(t * 1.3 + i) * 30.0, vp.x)
			var sy := fmod(i * 131.3 + t * (34.0 + (i % 4) * 8.0), vp.y)
			var a := t * 2.0 + i
			var d := Vector2(cos(a), sin(a) * 0.5) * 3.0
			ci.draw_colored_polygon(PackedVector2Array([Vector2(sx, sy) - d, Vector2(sx, sy) + Vector2(-d.y, d.x) * 0.6, Vector2(sx, sy) + d,
				Vector2(sx, sy) - Vector2(-d.y, d.x) * 0.6]), cols[i % 3])


# ---------------------------------------------------------------- natural disasters (drawing)
## 0 -> 1 over the first 5 s of a disaster, back to 0 over the last 5 s.
func disaster_strength() -> float:
	var d: Dictionary = sim.disaster
	if not d.get("active", false):
		return 0.0
	var t := float(sim.tick) + acc * Sim.TPS
	return clampf((t - float(d.start)) / 50.0, 0.0, 1.0) * clampf((float(d.end) - t) / 50.0, 0.0, 1.0) \
		if d.id != "wildfire" else 1.0


var _flood_tex: ImageTexture
var _flood_for := -1

func _draw_flood() -> void:
	if sim.flood_mask.is_empty():
		return
	var n := int(sim.disaster.get("n", 0))
	if _flood_for != n or _flood_tex == null:
		_flood_for = n
		var img := Image.create(sim.N, sim.N, false, Image.FORMAT_RGBA8)
		for y in sim.N:
			for x in sim.N:
				if sim.flood_mask[y * sim.N + x] != 0:
					img.set_pixel(x, y, Color(0.27, 0.56, 0.70, 1.0))
		# 4 pixels a tile, smoothed: rounded shores instead of a staircase of diamonds
		img.resize(sim.N * 4, sim.N * 4, Image.INTERPOLATE_BILINEAR)
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if c.a > 0.0:
					c.a = clampf((c.a - 0.25) * 2.0, 0.0, 1.0)
					img.set_pixel(x, y, Color(0.27, 0.56, 0.70, c.a))
		_flood_tex = ImageTexture.create_from_image(img)
	var f := disaster_strength()
	var t := Time.get_ticks_msec() / 1000.0
	# the muddy water, swelling and shimmering a little
	var a := f * (0.8 + 0.06 * sin(t * 1.7))
	draw_set_transform_matrix(tile_xform())
	draw_texture_rect(_flood_tex, Rect2(0, 0, sim.N, sim.N), false, Color(1, 1, 1, a))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if _lod or f <= 0.05 or _fx == 0:
		return
	# ripples drifting downstream
	var box := visible_tiles(_view_rect().grow(32))
	for ty in range(box[2], box[3] + 1):
		for tx in range(box[0], box[1] + 1):
			if sim.flood_mask[ty * sim.N + tx] == 0:
				continue
			var h := ((tx * 73856093) ^ (ty * 19349663)) & 0xffff
			if h % 5 != 0:
				continue
			var ph := fmod(t * 0.5 + (h % 97) / 97.0, 1.0)
			var c := iso(tx + 0.5, ty + 0.5) + Vector2(-8 + ph * 16, -2 + (h % 7) - 3)
			draw_line(c, c + Vector2(7, 0), Color(0.8, 0.92, 1.0, 0.8 * f * sin(ph * PI)), 1.0)


func _draw_scorch(view: Rect2) -> void:
	for st in sim.scorch:
		var c := iso(float(st.x) + 0.5, float(st.y) + 0.5)
		if not view.has_point(c):
			continue
		var age := float(sim.tick - int(st.tick)) / (300.0 * Sim.TPS)
		var a := clampf(1.0 - age, 0.0, 1.0)
		_ellipse_fill(c + Vector2(0, 2), 15, 7, Color(0.12, 0.09, 0.07, 0.65 * a))
		_ellipse_fill(c + Vector2(2, 1), 9, 4, Color(0.25, 0.2, 0.17, 0.5 * a))
		# a charred stump
		draw_rect(Rect2(c + Vector2(-1, -4), Vector2(3, 5)), Color(0.15, 0.1, 0.07, a))


func _ellipse_fill(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in 24:
		var an := k * TAU / 24.0
		pts.append(c + Vector2(cos(an) * rx, sin(an) * ry))
	draw_colored_polygon(pts, col)


func _draw_disaster_world(view: Rect2) -> void:
	var d: Dictionary = sim.disaster
	if not d.get("active", false):
		return
	match d.id:
		"wildfire":
			_draw_fire(view)
		"locusts":
			_draw_locusts(view)
		"flood":
			_draw_flooded_fields(view)


## Flooded fields: the water over the rows, a few green tips poking out.
func _draw_flooded_fields(view: Rect2) -> void:
	var f := disaster_strength()
	var t := Time.get_ticks_msec() / 1000.0
	for fid in sim.disaster.get("fields", []):
		var e = sim.ents.get(fid)
		if e == null:
			continue
		var n := sim.size_of(e)
		var c := iso(e.tx + n * 0.5, e.ty + n * 0.5)
		if not view.has_point(c):
			continue
		var pts := PackedVector2Array([iso(e.tx, e.ty), iso(e.tx + n, e.ty), iso(e.tx + n, e.ty + n), iso(e.tx, e.ty + n)])
		draw_colored_polygon(pts, Color(0.27, 0.56, 0.70, 0.82 * f))
		if _lod:
			continue
		for k in 9:
			var p := iso(e.tx + 0.4 + (k % 3) * (n - 0.8) / 2.0, e.ty + 0.4 + (k / 3) * (n - 0.8) / 2.0)
			draw_line(p, p + Vector2(0, -3), Color(0.45, 0.65, 0.3, f), 1.0)
		for k in 4:
			var ph := fmod(t * 0.4 + k * 0.25 + fid * 0.13, 1.0)
			var p := c + Vector2(-20 + ph * 40, -10 + k * 6)
			draw_line(p, p + Vector2(8, 0), Color(0.82, 0.93, 1.0, 0.7 * f * sin(ph * PI)), 1.0)


var _f_shadows := 2          # shadow quality: 0 off, 1 units, 2 + buildings and trees, 3 + soft
var _fx := 2                 # effects quality: 0 off .. 3 high
var _fxm := 1.0              # how many particles, relative to Medium
var _bakes_left := 3
var _shadow: Texture2D

## A soft round shadow for under a unit's feet (made once).
func _shadow_tex() -> Texture2D:
	if _shadow == null:
		var img := Image.create(24, 10, false, Image.FORMAT_RGBA8)
		for y in 10:
			for x in 24:
				var dx := (x + 0.5 - 12.0) / 12.0
				var dy := (y + 0.5 - 5.0) / 5.0
				var d := dx * dx + dy * dy
				img.set_pixel(x, y, Color(0.05, 0.04, 0.02, clampf(0.75 * (1.0 - d * d), 0.0, 0.55)))
		_shadow = ImageTexture.create_from_image(img)
	return _shadow


# ---------------------------------------------------------------- scenery and life
## Scenery (tools/gen_decor.py): picked once per tile from the terrain, the soil and the neighbours,
## the same on every computer (from the map seed) though it's only for looks.
var _decor_tex: Texture2D
var _decor_rects: Dictionary = {}     # name -> [Rect2 per frame]
var _decor_names: Array = []
var _decor := PackedInt32Array()      # per tile: index into _decor_names, -1 for none
var _decor_tall := {}                 # names drawn bigger / anchored lower

func _build_decor() -> void:
	_decor_tex = load("res://mods/core/sprites/tiles/decor.png")
	var f := FileAccess.open("res://mods/core/sprites/tiles/decor.json", FileAccess.READ)
	if _decor_tex == null or f == null:
		return
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	for k in data:
		var arr := []
		for r in data[k]:
			arr.append(Rect2(r[0], r[1], r[2], r[3]))
		_decor_rects[k] = arr
	_decor_names = data.keys()
	var idx_of := {}
	for i in _decor_names.size():
		idx_of[_decor_names[i]] = i
	var n: int = sim.N
	_decor.resize(n * n)
	_decor.fill(-1)
	var pick := func(prefix: String, h: int, count: int) -> int:
		return int(idx_of.get("%s_%d" % [prefix, h % count], -1))
	for y in n:
		for x in n:
			var i := y * n + x
			var tr: int = sim.terrain[i]
			var h := ((x * 73856093) ^ (y * 19349663) ^ (sim.map_seed * 83492791)) & 0x7fffffff
			var roll := h % 1000
			var h2 := h / 1000
			var shore := false
			if tr != 3:
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var xx: int = x + d.x
					var yy: int = y + d.y
					if xx >= 0 and yy >= 0 and xx < n and yy < n and sim.terrain[yy * n + xx] == 3:
						shore = true
			var d := -1
			if tr == 3:
				var by_land := false
				for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(2, 0), Vector2i(0, 2)]:
					var xx: int = x + dd.x
					var yy: int = y + dd.y
					if xx >= 0 and yy >= 0 and xx < n and yy < n and sim.terrain[yy * n + xx] != 3:
						by_land = true
				if by_land and roll < 140 and x > 0 and y > 0 and x < n - 1 and y < n - 1:
					d = pick.call("lily", h2, 3)
			elif shore and roll < 520:
				d = pick.call("reeds", h2, 3)
			elif tr == 0:
				var s: int = sim.soil[i]
				if s >= 45:
					if roll < 260: d = pick.call("tuft", h2, 3)
					elif roll < 330: d = pick.call("flowers", h2, 4)
					elif roll < 375: d = pick.call("bush", h2, 2)
					elif roll < 385: d = pick.call("rock", h2, 3)
				else:
					if roll < 170: d = pick.call("tuft_dry", h2, 3)
					elif roll < 200: d = pick.call("bush_dry", h2, 2)
					elif roll < 225: d = pick.call("rock", h2, 3)
					elif roll < 235: d = pick.call("flowers", h2, 4)
			elif tr == 1:
				if roll < 22: d = pick.call("rock", h2, 3)
				elif roll < 70: d = pick.call("scrub", h2, 2)
				elif roll < 77: d = pick.call("boulders", h2, 2)
				elif roll < 105: d = pick.call("tuft_dry", h2, 3)
			elif tr == 2:
				if roll < 40: d = pick.call("rock", h2, 3)
				elif roll < 55: d = pick.call("boulders", h2, 2)
				elif roll < 95: d = pick.call("scrub", h2, 2)
			_decor[i] = d


func _draw_decor(view: Rect2) -> void:
	if _decor.is_empty() or _decor_tex == null or not Settings.get_v("scenery"):
		return
	var box := visible_tiles(view.grow(64))
	var small_ok := not _lod                       # tufts and flowers vanish when zoomed far out
	var t := Time.get_ticks_msec() / 1000.0
	var n: int = sim.N
	var worn: PackedByteArray = ground.worn if ground != null else PackedByteArray()
	# the seasons: flowers in spring and summer (fewer in autumn, none in winter); grass and bushes
	# dry and golden in autumn and winter
	var sn := sim.season() if sim.season_ticks > 0 else "summer"
	var dry := sn == "autumn" or sn == "winter"
	for ty in range(box[2], box[3] + 1):
		var row := ty * n
		for tx in range(box[0], box[1] + 1):
			var di: int = _decor[row + tx]
			if di < 0:
				continue
			var i := row + tx
			if sim.occ[i] != 0:
				continue
			var name: String = _decor_names[di]
			if name.begins_with("flowers") and (sn == "winter" or (sn == "autumn" and (tx + ty) % 3 != 0)):
				continue
			if dry:
				if name.begins_with("tuft_") and not name.begins_with("tuft_dry"):
					name = "tuft_dry_" + name.substr(5)
				elif name.begins_with("bush_") and not name.begins_with("bush_dry"):
					name = "bush_dry_" + name.substr(5)
			var small := name.begins_with("tuft") or name.begins_with("flowers") or name.begins_with("lily")
			if small and not small_ok:
				continue
			if not worn.is_empty() and worn[i] != 0:
				continue      # (the packed ground round buildings is kept clear)
			var frames: Array = _decor_rects[name]
			var fr := 0
			if frames.size() > 1:
				# a gust of wind rolling across the land
				fr = 1 if sin(t * 1.6 - (tx + ty) * 0.45) > 0.35 else 0
			var r: Rect2 = frames[fr]
			var h := ((tx * 2654435761) ^ (ty * 40503)) & 0xffff
			var c := iso(tx + 0.5, ty + 0.5) + Vector2(float(h % 17) - 8.0, float((h >> 5) % 9) - 4.0)
			draw_texture_rect_region(_decor_tex, Rect2(c - Vector2(r.size.x / 2.0, r.size.y - 4.0), r.size), r)


## Birds, butterflies and fish: little things moving about. How many depends on the Effects quality.
var _flocks: Array = []        # [start world pos, velocity, birds, start time]
var _next_flock := 0.0
var _rings: Array = []         # [world pos, start time]
var _next_ring := 0.0

func _draw_life(view: Rect2) -> void:
	if _fx == 0 or not Settings.get_v("scenery"):
		return
	var t := Time.get_ticks_msec() / 1000.0
	# fish rising in the water: a ring spreading out now and then
	if t >= _next_ring:
		_next_ring = t + 0.9 / maxf(_fxm, 0.3)
		var box := visible_tiles(view)
		for k in 12:
			var x := randi_range(box[0], box[1])
			var y := randi_range(box[2], box[3])
			if sim.terrain[y * sim.N + x] == 3:
				_rings.append([iso(x + randf(), y + randf()), t])
				break
	var keep := []
	for rg in _rings:
		var a: float = (t - float(rg[1])) / 1.6
		if a >= 1.0:
			continue
		keep.append(rg)
		var rr := 2.0 + a * 9.0
		var pts := PackedVector2Array()
		for k in 13:
			var an := k * TAU / 12.0
			pts.append(rg[0] + Vector2(cos(an) * rr, sin(an) * rr * 0.5))
		draw_polyline(pts, Color(0.85, 0.95, 1.0, 0.7 * (1.0 - a)), 1.0)
	_rings = keep
	# butterflies over the flowers (Medium effects and up)
	var sn := sim.season() if sim.season_ticks > 0 else "summer"
	if _fx >= 2 and not _lod and (sn == "spring" or sn == "summer"):
		var box := visible_tiles(view)
		var shown := 0
		for ty in range(box[2], box[3] + 1, 2):
			for tx in range(box[0], box[1] + 1, 2):
				var di: int = _decor[ty * sim.N + tx]
				if di < 0 or not str(_decor_names[di]).begins_with("flowers") or ((tx * 7 + ty * 13) % 3) != 0:
					continue
				var ph := t * 0.9 + tx * 1.3 + ty * 0.7
				var p := iso(tx + 0.5, ty + 0.5) + Vector2(sin(ph) * 14.0, cos(ph * 1.3) * 6.0 - 14.0 - sin(ph * 2.1) * 4.0)
				var col: Color = [Color(1, 1, 1), Color(1, 0.85, 0.3), Color(0.95, 0.55, 0.3), Color(0.7, 0.75, 1.0)][(tx + ty) % 4]
				var flap := int(t * 10.0 + tx) % 2 == 0
				draw_rect(Rect2(p + Vector2(-2, 0), Vector2(2 if flap else 1, 2)), col)
				draw_rect(Rect2(p + Vector2(1, 0), Vector2(2 if flap else 1, 2)), col)
				shown += 1
				if shown > int(10 * _fxm):
					break
			if shown > int(10 * _fxm):
				break
	# a flock of birds crossing the sky every so often, with their shadows on the ground
	if t >= _next_flock:
		_next_flock = t + randf_range(14.0, 30.0) / maxf(_fxm, 0.4)
		var dir := Vector2.from_angle(randf_range(-0.5, 0.5) + (PI if randf() < 0.5 else 0.0))
		var start := view.get_center() - dir * (view.size.length() * 0.6) + Vector2(0, randf_range(-view.size.y, view.size.y) * 0.3)
		_flocks.append([start, dir * randf_range(55.0, 80.0), randi_range(4, 9), t])
	var fk := []
	for fl in _flocks:
		var age: float = t - float(fl[3])
		var head: Vector2 = fl[0] + fl[1] * age
		if age > 40.0:
			continue
		fk.append(fl)
		var side: Vector2 = Vector2(-fl[1].y, fl[1].x).normalized()
		var back: Vector2 = -fl[1].normalized()
		for b in int(fl[2]):
			var row := (b + 1) / 2
			var s := 1.0 if b % 2 == 0 else -1.0
			var p := head + back * row * 9.0 + side * s * row * 7.0
			# shadow on the ground below, then the bird (wings up / wings level)
			draw_rect(Rect2(p + Vector2(-2, 60), Vector2(4, 1)), Color(0, 0, 0, 0.18))
			var up := int(t * 7.0 + b * 1.7) % 2 == 0
			var bc := Color(0.18, 0.15, 0.13, 0.9)
			if up:
				draw_rect(Rect2(p + Vector2(-3, -1), Vector2(2, 1)), bc)
				draw_rect(Rect2(p + Vector2(1, -1), Vector2(2, 1)), bc)
				draw_rect(Rect2(p + Vector2(-1, 0), Vector2(2, 1)), bc)
			else:
				draw_rect(Rect2(p + Vector2(-3, 0), Vector2(6, 1)), bc)
	_flocks = fk



## Flames on every burning tree: a glow on the ground, licking tongues of fire, smoke and sparks.
func _draw_fire(view: Rect2) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var burn := float(sim.disaster_def().get("burn_seconds", 14)) * Sim.TPS
	for id in sim.disaster.burning:
		var e = sim.ents.get(id)
		if e == null:
			continue
		var base := iso(e.tx + 0.5, e.ty + 0.5)
		if not view.has_point(base):
			continue
		if vision != null and not vision.reveal_all and not vision.is_explored(e.tx, e.ty):
			continue
		var age := clampf((float(sim.tick) - float(sim.disaster.burning[id])) / burn, 0.0, 1.0)
		var size := 0.6 + 0.6 * sin(minf(age * 1.6, 1.0) * PI * 0.5) * (1.0 - maxf(0.0, age - 0.75) * 2.5)
		var ph := float(id % 13) * 0.7
		_ellipse_fill(base + Vector2(0, 2), 22 * size, 10 * size, Color(1.0, 0.45, 0.1, 0.22 + 0.06 * sin(t * 9 + ph)))
		if not _lod and _fx >= 1:
			# smoke rising and drifting with the wind
			for k in [0, 2, 3, 5][_fx]:
				var s := fmod(t * 0.35 + k / 3.0 + ph, 1.0)
				var p := base + Vector2(sin(s * 4 + ph) * 4 + s * 18, -30 * size - s * 46)
				draw_circle(p, 4 + s * 9, Color(0.22, 0.2, 0.19, 0.45 * (1.0 - s)))
		# tongues of fire: dark red at the back, yellow at the heart
		for layer in 3:
			var col: Color = [Color(0.85, 0.2, 0.06, 0.9), Color(1.0, 0.55, 0.1, 0.92), Color(1.0, 0.88, 0.4, 0.95)][layer]
			var w := (12.0 - layer * 3.5) * size
			var h := (34.0 - layer * 9.0) * size
			for k in 3:
				var off := (k - 1) * w * 0.6
				var fl := sin(t * (11.0 + k * 2.3) + ph + k) * 0.18 + 1.0
				var top := base + Vector2(off + sin(t * 7 + k + ph) * 2.5, -h * fl * (0.75 if k != 1 else 1.0))
				draw_colored_polygon(PackedVector2Array([base + Vector2(off - w * 0.5, 2), top, base + Vector2(off + w * 0.5, 2)]), col)
		if not _lod and _fx >= 1:
			for k in [0, 2, 4, 8][_fx]:
				var s := fmod(t * 0.8 + k * 0.27 + ph, 1.0)
				draw_rect(Rect2(base + Vector2(sin(s * 9 + k) * 10, -10 - s * 50 * size), Vector2(1.5, 1.5)), Color(1, 0.8, 0.3, 1.0 - s))


## The swarm: a shadow on the ground and a seething cloud of insects, drifting with the sim's position.
func _draw_locusts(view: Rect2) -> void:
	var d: Dictionary = sim.disaster
	var r := float(sim.disaster_def().get("radius", 7))
	var c := iso(float(d.x) / Sim.M, float(d.y) / Sim.M)
	# smooth it out between game steps
	if _swarm_draw == Vector2.INF:
		_swarm_draw = c
	_swarm_draw = _swarm_draw.lerp(c, clampf(get_process_delta_time() * 6.0, 0.0, 1.0))
	c = _swarm_draw
	if not view.grow(r * HALF_W * 2).has_point(c):
		return
	var f := disaster_strength()
	var t := Time.get_ticks_msec() / 1000.0
	# the shadow it throws, then a thick cloud (densest in the middle) seething round and round
	_ellipse_fill(c + Vector2(0, 10), r * HALF_W * 0.75, r * HALF_H * 0.75, Color(0.1, 0.08, 0.02, 0.14 * f))
	_ellipse_fill(c + Vector2(0, 10), r * HALF_W * 0.45, r * HALF_H * 0.45, Color(0.1, 0.08, 0.02, 0.12 * f))
	_ellipse_fill(c + Vector2(0, -30), r * HALF_W * 0.5, r * HALF_H * 0.5, Color(0.25, 0.2, 0.08, 0.18 * f))
	var n := int((260 if _lod else 900) * maxf(0.3, _fxm))
	for i in n:
		var a := i * 2.399 + t * (0.6 + (i % 7) * 0.15) * (1 if i % 2 else -1)
		var rr := pow(float((i * 7919) % 1000) / 1000.0, 0.8)
		var p := c + Vector2(cos(a) * rr * r * HALF_W * 0.8, sin(a) * rr * r * HALF_H * 0.8 - 30 - sin(t * 3 + i) * 10)
		var col := Color(0.2, 0.17, 0.06, 0.9 * f) if i % 3 else Color(0.5, 0.47, 0.2, 0.9 * f)
		# wings flicking: every bug is a tiny 2- or 3-pixel dash
		draw_rect(Rect2(p, Vector2(3 if (i + int(t * 20)) % 2 else 2, 2)), col)

var _swarm_draw := Vector2.INF


## A blizzard over the whole screen: thick driving snow, wind streaks and a white-out that comes and goes.
func _draw_blizzard(ci: CanvasItem) -> void:
	var f := disaster_strength()
	var vp := get_viewport_rect().size
	var t := Time.get_ticks_msec() / 1000.0
	var gust := 0.5 + 0.5 * sin(t * 0.6) * sin(t * 0.23 + 1.0)
	# a grey-blue gloom over everything, thickest at the edges, plus a white-out that comes in gusts
	ci.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.55, 0.62, 0.72, f * 0.28))
	var edge := 140.0
	for k in 6:
		var g := edge * (1.0 - k / 6.0)
		var col := Color(0.82, 0.86, 0.93, f * 0.09)
		ci.draw_rect(Rect2(0, 0, vp.x, g), col)
		ci.draw_rect(Rect2(0, vp.y - g, vp.x, g), col)
		ci.draw_rect(Rect2(0, 0, g, vp.y), col)
		ci.draw_rect(Rect2(vp.x - g, 0, g, vp.y), col)
	ci.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.93, 0.96, 1.0, f * 0.22 * gust))
	if not Settings.get_v("weather") or _fx == 0:
		return       # effects turned down: just the gloom
	# driving snow: streaks slanting with the wind, each with a darker edge so it shows against the snow
	var n := int((650 if int(Settings.get_v("detail_level")) != 0 else 280) * _fxm)
	for i in n:
		var spd := 260.0 + (i % 6) * 70.0
		var sx := fposmod(i * 97.13 + t * spd * (1.0 + gust), vp.x + 100) - 50
		var sy := fposmod(i * 53.71 + t * spd * 0.42, vp.y)
		var ln := 4.0 + (i % 4) * 2.5 + gust * 4.0
		var dirv := Vector2(ln, ln * 0.42)
		ci.draw_line(Vector2(sx, sy) + Vector2(0, 1), Vector2(sx, sy) + dirv + Vector2(0, 1), Color(0.45, 0.52, 0.62, f * 0.35), 1.5)
		ci.draw_line(Vector2(sx, sy), Vector2(sx, sy) + dirv, Color(1, 1, 1, f * (0.7 + (i % 3) * 0.1)), 1.5)
	for i in 14:
		var y := fposmod(i * 61.3 + t * 40.0, vp.y)
		var x := fposmod(i * 211.7 + t * (600.0 + i * 20.0), vp.x + 400) - 200
		ci.draw_line(Vector2(x, y), Vector2(x + 140, y + 20), Color(1, 1, 1, f * 0.25 * gust), 2.0)



# ---------------------------------------------------------------- shadows and effects
func bdef_or_res(e: Dictionary) -> Dictionary:
	return sim.bdef(e) if e.k == "b" else sim.D.resources.get(e.type, {})


var _last_hp := {}         # unit/building id -> HP last frame (to notice hits)
var _hit_until := {}       # unit id -> time its hit flash ends
var _sparks: Array = []    # [world position, start ms, colour, seed]
var _cast := {}            # texture -> its cast shadow (or null while waiting to be made)


func _spawn_sparks(at: Vector2, n: int, col: Color) -> void:
	if _sparks.size() > 240:
		return
	var now := Time.get_ticks_msec()
	for i in n:
		_sparks.append([at, now, col, randi() % 1000])


func _draw_sparks() -> void:
	if _sparks.is_empty():
		return
	var now := Time.get_ticks_msec()
	var keep := []
	for sp in _sparks:
		var age := float(now - int(sp[1])) / 380.0
		if age >= 1.0:
			continue
		keep.append(sp)
		var sd: int = sp[3]
		var ang := sd * 0.0251
		var spread: float = sp[4] if sp.size() > 4 else 1.0
		var dist := (6.0 + float(sd % 9)) * age * spread
		var p: Vector2 = sp[0] + Vector2(cos(ang) * dist, sin(ang) * dist * 0.6 - 10.0 * age + 14.0 * age * age)
		var c: Color = sp[2]
		c.a = 1.0 - age
		draw_rect(Rect2(p, Vector2(3, 3)), c)
	_sparks = keep
	# forget HP of things long gone (once in a while)
	if Engine.get_frames_drawn() % 600 == 0:
		for id in _last_hp.keys():
			if not sim.ents.has(id):
				_last_hp.erase(id)


## The shadow a building or tree throws (low sun from the front left): its outline laid down on the
## ground behind it, leaning to the right. Made once per picture at half size (shadows are soft anyway) and
## drawn twice as big; High quality blurs it.
## like: another picture of the same thing (a building's base picture): while turning the view, a
## picture whose shadow isn't made yet borrows the last one made for that building (nearly the same).
var _cast_like: Dictionary = {}


func _draw_cast_shadow(tex: Texture2D, at: Vector2, n := 1, like := "") -> void:
	var sh = _cast.get(tex)
	if sh == null:
		if _bakes_left <= 0:
			sh = _cast_like.get(like) if like != "" else null
			if sh == null:
				return
		else:
			_bakes_left -= 1
			sh = _bake_shadow(tex, _f_shadows >= 3, n)
			_cast[tex] = sh
			if like != "" and sh is Texture2D:
				_cast_like[like] = sh
	if sh is Texture2D:
		draw_texture_rect(sh, Rect2(at, Vector2(sh.get_width() * 2, sh.get_height() * 2)), false)


var _cast_soft := -1

func _bake_shadow(tex: Texture2D, soft: bool, n := 1):
	var img := _img_of(tex)
	if img == null:
		return false
	if img.is_compressed():
		img.decompress()
	img = img.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	var w := maxi(1, img.get_width() / 2)
	var h := maxi(1, img.get_height() / 2)
	img.resize(w, h, Image.INTERPOLATE_NEAREST)
	# Only what stands up above the footprint casts a shadow: the footprint is a diamond (n tiles, its
	# bottom corner at the bottom middle of the picture), and anything painted inside it is ground (the
	# dirt pad, the floor) or hidden by the building anyway. A pixel above the diamond's back edge stands
	# that high over the back edge, and its shadow starts there and falls back and to the right (low
	# sun from the front left): always joined to the building's back, never a band under its front.
	var top_y := float(h - 1) - n * 16.0       # the diamond's top corner (half-size picture)
	var half_w := n * 16.0
	var run_x := 0.85     # shadow length to the right, per pixel of height
	var run_y := 0.38     # and up (away from the viewer)
	var ow := w + int(h * run_x) + 2
	var a := PackedFloat32Array()
	a.resize(ow * h)
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a <= 0.5:
				continue
			var ground_y := top_y + minf(absf(float(x) - w / 2.0), half_w) * 0.5
			var hgt := ground_y - y
			if hgt <= 0.0:
				continue
			var sx := int(round(x + hgt * run_x))
			var sy := int(round(ground_y - hgt * run_y))
			for dy in 2:
				for dx in 2:
					var xx := sx + dx
					var yy := sy + dy
					if xx >= 0 and xx < ow and yy >= 0 and yy < h:
						a[yy * ow + xx] = 1.0
	if soft:
		for pass_i in 2:
			var b := PackedFloat32Array()
			b.resize(ow * h)
			for y in h:
				for x in ow:
					var sum := 0.0
					var cnt := 0
					for dy in range(-1, 2):
						var yy := y + dy
						if yy < 0 or yy >= h:
							continue
						for dx in range(-1, 2):
							var xx := x + dx
							if xx >= 0 and xx < ow:
								sum += a[yy * ow + xx]
								cnt += 1
					b[y * ow + x] = sum / cnt
			a = b
	var out := Image.create(ow, h, false, Image.FORMAT_RGBA8)
	var strength := 0.46 if soft else 0.42
	var col := Color(0.06, 0.05, 0.03, 0)
	for y in h:
		for x in ow:
			var v := a[y * ow + x]
			if v > 0.0:
				col.a = v * strength
				out.set_pixel(x, y, col)
	return ImageTexture.create_from_image(out)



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


## Plunder from a fallen storehouse or Village Center: the haul rises off the ruins for a few
## seconds, gold "+120 wood..." for whoever took it, red "-120 wood..." for whoever lost it.
func _draw_loot(ci: CanvasItem) -> void:
	if sim.loot_fx.is_empty():
		return
	var f := UITheme.font()
	for lf in sim.loot_fx:
		var age := float(sim.tick - int(lf.tick) + acc * Sim.TPS) / Sim.TPS
		if age > 4.0 or age < 0.0:
			continue
		var mine: bool = int(lf.slot) == my_slot
		var theirs: bool = int(lf.from) == my_slot
		if not mine and not theirs and vision != null and not vision.reveal_all \
				and not vision.is_explored(int(lf.x) / Sim.M, int(lf.y) / Sim.M):
			continue
		var txt: String = str(lf.lost) if theirs else str(lf.text)
		var col := Color8(240, 90, 70) if theirs else Color8(250, 214, 90)
		var p := to_screen(iso(float(lf.x) / Sim.M, float(lf.y) / Sim.M)) + Vector2(0, -40 - age * 18.0)
		var a := clampf(4.0 - age, 0.0, 1.0)
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		var r := Rect2(p.x - tw / 2.0 - 8, p.y - 17, tw + 16, 24)
		ci.draw_rect(r, Color(0.12, 0.08, 0.05, 0.8 * a))
		ci.draw_rect(r, Color(col, a), false, 2.0)
		ci.draw_string(f, Vector2(p.x - tw / 2.0, p.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(col.lightened(0.25), a))


## What's under the mouse, explained: after resting on a unit, building, animal or resource for half a
## second, a card by the cursor gives its name, whose it is, its health or what's left, and what it does.
func _draw_hover_card(ci: CanvasItem) -> void:
	if hover_id == 0 or not Settings.get_v("hover_info") or not _over_world:
		_hover_since = {"id": 0, "ms": 0}
		return
	var now := Time.get_ticks_msec()
	if int(_hover_since.id) != hover_id:
		_hover_since = {"id": hover_id, "ms": now}
		return
	if now - int(_hover_since.ms) < 500:
		return
	var e: Dictionary = sim.ents.get(hover_id, {})
	if e.is_empty():
		return
	var title := ""
	var sub := ""
	var stat := ""
	var desc := ""
	var col := UITheme.TEXT
	if e.k == "r":
		var rd: Dictionary = sim.D.resources.get(e.type, {})
		title = str(rd.get("name", e.type))
		desc = str(rd.get("desc", ""))
		if rd.get("obstacle", false):
			sub = "Impassable"
		elif rd.get("huntable", false) and e.get("alive", false):
			sub = "Wild animal" + ("  -  fights back when hurt" if rd.has("aggressive") else "")
			stat = "%d food  -  takes %d spear%s" % [int(e.amount), int(rd.get("hp", 1)), "" if int(rd.get("hp", 1)) == 1 else "s"]
		else:
			stat = "%d %s left" % [int(e.amount), str(rd.get("type", ""))]
	else:
		var d: Dictionary = sim.udef(e) if e.k == "u" else sim.bdef(e)
		title = str(d.get("name", e.type))
		desc = str(d.get("description", ""))
		if e.owner >= 0 and e.owner < sim.players.size():
			var p: Dictionary = sim.players[e.owner]
			sub = "Yours" if e.owner == my_slot else (str(p.name) + ("  (ally)" if not sim.is_enemy(my_slot, e.owner) else "  (enemy)"))
			col = Mods.team_color(e.owner).lightened(0.35)
		stat = "HP %d/%d" % [int(e.hp), int(sim.max_hp(e))]
		if e.k == "b" and not e.done:
			stat += "  -  being built"
		if e.k == "b" and e.get("locked", false):
			stat += "  -  gates closed"
	var f := UITheme.font()
	var w := 330.0
	var lines := []
	if desc != "":
		var words := desc.split(" ")
		var line := ""
		for wd in words:
			var t := wd if line == "" else line + " " + wd
			if f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x > w - 20:
				lines.append(line)
				line = wd
			else:
				line = t
		if line != "":
			lines.append(line)
		if lines.size() > 6:
			lines = lines.slice(0, 6)
			lines[5] = str(lines[5]) + " ..."
	var h := 32.0 + (20.0 if sub != "" else 0.0) + (20.0 if stat != "" else 0.0) + lines.size() * 19.0 + (6.0 if lines.size() > 0 else 0.0)
	var vp := ci.get_viewport_rect().size
	# below-right of the cursor; flipped above / to the left where it would cover the bottom panels
	var cur := ci.get_local_mouse_position()
	var mp := cur + Vector2(22, 22)
	if mp.x + w > vp.x - 6:
		mp.x = cur.x - w - 14
	if mp.y + h > vp.y - 140:
		mp.y = cur.y - h - 14
	mp.x = clampf(mp.x, 6, vp.x - w - 6)
	mp.y = clampf(mp.y, 40, vp.y - h - 6)
	var r := Rect2(mp, Vector2(w, h))
	ci.draw_rect(r, Color(0.13, 0.09, 0.06, 0.93))
	ci.draw_rect(r, UITheme.GOLD, false, 2.0)
	var y := mp.y + 23
	ci.draw_string(f, Vector2(mp.x + 10, y), title, HORIZONTAL_ALIGNMENT_LEFT, w - 20, 19, UITheme.GOLD_TEXT)
	if sub != "":
		y += 20
		ci.draw_string(f, Vector2(mp.x + 10, y), sub, HORIZONTAL_ALIGNMENT_LEFT, w - 20, 15, col)
	if stat != "":
		y += 20
		ci.draw_string(f, Vector2(mp.x + 10, y), stat, HORIZONTAL_ALIGNMENT_LEFT, w - 20, 15, UITheme.TEXT)
	if lines.size() > 0:
		y += 6
		for l in lines:
			y += 19
			ci.draw_string(f, Vector2(mp.x + 10, y), str(l), HORIZONTAL_ALIGNMENT_LEFT, w - 20, 15, UITheme.TEXT_LIGHT)


func _draw_overlay_inner(ci: CanvasItem) -> void:
	_draw_loot(ci)
	_draw_hover_card(ci)
	_draw_worker_slots(ci)
	_draw_soil_label(ci)
	_draw_wall_label(ci)
	_draw_outpost_label(ci)
	_draw_build_lists(ci)
	_draw_building_health(ci)
	_draw_rotate_hint(ci)
	if debug_view:
		_draw_debug(ci)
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


## F10 debug view: "#id state" over everything on screen (what the game thinks each thing is doing),
## and the full data of the one thing selected in a box at the left. Purely visual.
func _draw_debug(ci: CanvasItem) -> void:
	var f := UITheme.font()
	var vp := get_viewport_rect().size
	var view := Rect2(Vector2(-40, -40), vp + Vector2(80, 80))
	var shown := 0
	for id in sim.active:
		var e: Dictionary = sim.ents[id]
		if vision != null and not vision.reveal_all and not vision.can_see(e):
			continue
		var at: Vector2 = to_screen(unit_screen(e)) + Vector2(0, 16) if e.k == "u" else to_screen(_building_top(e)) + Vector2(0, -30)
		if not view.has_point(at):
			continue
		var txt := "#%d %s" % [id, _debug_line(e)]
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		ci.draw_rect(Rect2(at.x - tw / 2 - 2, at.y - 10, tw + 4, 13), Color(0, 0, 0, 0.6))
		ci.draw_string(f, Vector2(at.x - tw / 2, at.y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
			Color(1, 0.9, 0.5) if id in selected else Color(0.85, 0.95, 1.0))
		shown += 1
		if shown >= 400:
			break
	var lines := ["DEBUG VIEW (F10)  tick %d  %d:%02d  entities %d" % [sim.tick, sim.tick / 600, (sim.tick / 10) % 60, sim.ents.size()]]
	if selected.size() == 1 and sim.ents.has(selected[0]):
		var e: Dictionary = sim.ents[selected[0]]
		var keys := e.keys()
		keys.sort()
		for k in keys:
			var v := str(e[k])
			lines.append("%s: %s" % [k, v.left(70) + ("..." if v.length() > 70 else "")])
	var y := 70.0
	var w := 0.0
	for l in lines:
		w = maxf(w, f.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
	ci.draw_rect(Rect2(8, y - 14, w + 12, lines.size() * 15 + 6), Color(0, 0, 0, 0.7))
	for l in lines:
		ci.draw_string(f, Vector2(14, y), l, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.9, 1, 0.8))
		y += 15


func _debug_line(e: Dictionary) -> String:
	if e.k == "u":
		var s := "%s %s" % [e.type, e.st]
		if int(e.get("tgt", 0)) != 0:
			s += ">%d" % int(e.tgt)
		if int(e.get("carry_n", 0)) > 0:
			s += " %d%s" % [int(e.carry_n), str(e.carry_t).left(1)]
		if int(e.get("claim", -1)) >= 0:
			s += " c%d" % int(e.claim)
		return s
	var b := "%s %d/%d" % [e.type, int(e.hp), int(sim.max_hp(e))]
	if not e.get("done", true):
		b += " building"
	if e.get("queue", []).size() > 0:
		b += " q%d" % e.queue.size()
	return b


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


func _turn_placing() -> void:
	if placing == "" or not can_rotate(placing):
		return
	place_rot = (place_rot + 1) % rot_steps(placing)
	_rot_t = Time.get_ticks_msec() / 1000.0
	Sfx.play("ui_click")


## While placing a building that can turn: a little card by the cursor with both ways it can face,
## the one it will be built facing framed in gold, and how to turn it.
func _draw_rotate_hint(ci: CanvasItem) -> void:
	if placing == "" or not can_rotate(placing) or not _over_world:
		return
	var f := UITheme.font()
	var d: Dictionary = Mods.data.buildings.get(placing, {})
	var sprites: Array = d.get("sprites", [])
	var path := ""
	if sprites.size() > 0 and int(d.get("span", 1)) <= 1:
		path = civ_art(my_slot, sprites[sprites.size() - 1])
	var m := get_viewport().get_mouse_position() + Vector2(22, 26)
	var txt := "%s or Shift+wheel: turn" % Settings.key_name("rotate_building")
	var tex: Texture2D = Mods.team_tex(path, Mods.team_color(my_slot)) if path != "" else null
	if tex == null:
		ci.draw_string_outline(f, m + Vector2(0, 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color8(30, 20, 14))
		ci.draw_string(f, m + Vector2(0, 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color8(250, 236, 200))
		return
	# the card: a thumbnail for each way it can face (as it will look from here), then the hint
	var steps := rot_steps(placing)
	var tw := 96.0 if steps == 2 else 72.0
	var th := tw * tex.get_height() / tex.get_width()
	th = clampf(th, 48.0, 96.0)
	var box := Rect2(m, Vector2(maxf(tw * steps + 10 * (steps + 1), 230.0), th + 44))
	var vp := get_viewport_rect().size
	if box.end.x > vp.x - 6:
		box.position.x = vp.x - 6 - box.size.x
	if box.end.y > vp.y - 6:
		box.position.y = get_viewport().get_mouse_position().y - box.size.y - 12
	ci.draw_rect(box, Color8(236, 222, 190, 240))          # light, so dark buildings show up
	ci.draw_rect(box, Color8(150, 104, 40), false, 2.0)
	for k in steps:
		var cell := Rect2(box.position + Vector2(10 + k * (tw + 10), 8), Vector2(tw, th))
		var pv := view_art(path, k * (VIEW_ANGLES / 4) + _va)
		var t2: Texture2D = Mods.team_tex(pv[0], Mods.team_color(my_slot))
		if t2 == null:
			continue
		if pv[1]:
			t2 = _flipped(t2)
		var cur := k == place_rot
		ci.draw_rect(cell.grow(2), Color8(214, 196, 158) if cur else Color8(224, 210, 180))
		var sc := minf(tw / t2.get_width(), th / t2.get_height())
		var sz := Vector2(t2.get_width(), t2.get_height()) * sc
		ci.draw_texture_rect(t2, Rect2(cell.position + (cell.size - sz) / 2.0, sz), false, Color(1, 1, 1, 1.0 if cur else 0.4))
		if cur:
			ci.draw_rect(cell.grow(3), Color8(200, 140, 30), false, 3.0)
			ci.draw_string(f, cell.position + Vector2(4, cell.size.y - 4), "will face", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color8(110, 60, 14))
	var tp := box.position + Vector2(10, th + 30)
	ci.draw_string(f, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 16, 14, Color8(52, 34, 20))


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
	var img := _img_of(t)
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
	var col := Color(0.3, 0.9, 0.3) if e.owner == my_slot else (Color(0.9, 0.3, 0.3) if e.owner < 0 or sim.is_enemy(my_slot, e.owner) \
		else Color(0.35, 0.65, 0.95))   # allies blue
	draw_rect(Rect2(p + Vector2(0.5, 0.5), Vector2((w - 1) * frac, 2)), col)
