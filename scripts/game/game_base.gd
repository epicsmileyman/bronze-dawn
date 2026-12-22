extends Node2D
## The match on this computer, part 1 of 8: every variable and constant, the shaders, setup, and static helpers.
## One class split over files (each extends the one before; scripts/game/game.gd is the end): any function
## can call any other. tools/sim_stubs.py adds stubs to game_base.gd for ones defined further down.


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
# a heavy step of the game is worked through over a few frames (see Sim.step_units, _slice_step):
## Multi-core (Settings): the game steps on a second processor core while this one draws. Then `sim`
## is a copy for drawing, taken over after every step, and `back` is the real game (see sim.gd, "a copy
## for drawing"). Nothing here may read or change `back` while a step is under way: authority() waits.
var back: Sim = null
const WarmUp := preload("res://scripts/game/warm_up.gd")
var warming := false             # the first frames, behind a cover: everything drawn once (warm_up.gd)
var multi_core_ok := true        # (the tests turn it off: they step the game by hand)
var thread_us := [0, 0, 0, 0, 0]    # the second core's work, summed: orders and computer players, the step, checksums, the snapshot; steps
var slice_steps := true          # (the tests turn it off: they run the game by hand, step by step)
var _step_cost := 0.0            # how long a whole step has been taking lately, in usec
var _step_spent := 0             # ...and this one so far
var _step_edge := 0              # the start and end of this step (not sliced), in usec
var _step_edges := 0.0           # ...and lately (single-core; with multi-core _step_cost already holds the whole step)
var _step_frames := 0            # frames this step has taken so far
var _frame_base := 0.016         # a frame's length without the game's step in it, lately (s)
var _slice_last := 0             # usec of step work in the last frame
var _at_begin: Dictionary = {}   # where every unit stood when the step under way began
var _disp_acc := 0.0             # time since the last finished step (what's drawn eases from the step before to it)
var _disp_tick := 0              # the last finished step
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
var notes_sent := 0          # F1 bug notes saved this game
var brightness: CanvasModulate
var last_alert_pos = null    # world position of the last "under attack" alert
var _last_alert_ms := -100000
var _last_idle_ms := -100000
var _mine: Array = []            # ids of my units and buildings (remade every second; see _after_tick)
var _mine_at := -1
var _builder_types := {}         # unit type -> can it build? (for the idle alert)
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
var _turned_ms := -100000     # when the view angle last changed (is_turning)
var _va := 0                 # nearest picture angle (0 to VIEW_ANGLES - 1): which picture of each building is drawn
const VIEW_ANGLES := 256     # building pictures per full turn (<name>_turn.png; 1.4 degrees apart). A multiple of 32
const SHADOW_ANGLES := 8     # cast shadows per full turn (each is baked once, and stays while the view turns past)
const BLEND_ANGLES := true    # blend the two nearest pictures while turning (a sharp dot-pattern mix: see TEAM_SHADER)
var blend_angles := BLEND_ANGLES   # (tests can switch it on: spin_shot BLEND=1)
var _face_mul := 1           # left/right on screen for a unit facing "east" on the map
var _pan_drag := false       # middle mouse held: dragging the map around
var _alerting := {}           # shortage / housing alerts showing now (UI-1)
var _alert_ms := {}           # when each was last shown
var row_anchor := Vector2i(-1, -1)   # dragging out a row of houses: where the drag started (CON-4)
var _cam_vel := Vector2.ZERO  # edge / key panning speed (eased)
var _mouse_in_window := true
var _sface := {}             # unit id -> which way it last faced on screen: walking, or to what it works on or fights (when the view is turned)
var _aim := {}               # archer inside a tower -> [the step it last shot in, how far that way on the map (x, y)] (see _tower_face)
var _tgt_size := {}          # building / resource type -> its size in tiles (see _tgt_sizes)
var _hover_since := {"id": 0, "ms": 0}    # how long the mouse has rested on it (for the info card)
var _cursor_t := 0.0
var _slot_full: Texture2D    # villager figure for the worker slots shown over farms / building sites
var _slot_empty: Texture2D
var _tile_tex: Dictionary = {}
var terrain_layer: TileMapLayer
var ground            # the natural ground (scripts/game/ground.gd)
var water_layer: TileMapLayer   # the tiled water; it can't turn, so the natural ground draws water while the view is turned

## playback: a Dictionary from Replay.load_file() to watch a recorded match instead of playing.
## Buildings are drawn in their owner's colour on the graphics card: their pictures are drawn as they
## are, with the team colour passed in the draw colour (raised by 2.0, which marks it: no other draw
## colour goes above 1), and this shader paints the magenta pixels that colour, keeping their shade.
## So turning the view (a new picture for every building, VIEW_ANGLES per turn) never has to recolour pictures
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


## Smooth turning: the view is usually between two of a building's angles. Both pictures are drawn,
## blended by how far it is between them (the nearer one in full, the other faded over it, so the
## building never goes see-through). base = the building's own turn in VIEW_ANGLES. Returns [lower
## angle's [Texture2D, mirror?], higher angle's, 0-1 how far toward the higher].
func blend_pair(path: String, base: int) -> Array:
	if not blend_angles:
		var near := view_tex(path, base + _va)
		return [near, near, 0.0]
	var f := float(base) + view_angle / (TAU / VIEW_ANGLES)
	var lo := floori(f)
	return [view_tex(path, lo), view_tex(path, lo + 1), f - lo]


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
	ground = preload("res://scripts/game/ground.gd").new()
	add_child(ground)
	ground.setup(self)
	_build_terrain_layer()
	_fish_layer = preload("res://scripts/game/fish_layer.gd").new()
	add_child(_fish_layer)
	_fish_layer.setup(self)
	_wildlife = preload("res://scripts/game/wildlife.gd").new()
	add_child(_wildlife)
	_wildlife.setup(self)
	for rt in Mods.data.resources:
		if Mods.data.resources[rt].get("water", false):
			_fish_types[rt] = true
	_build_decor()

	cam = Camera2D.new()
	add_child(cam)
	get_window().mouse_exited.connect(func(): _mouse_in_window = false)
	get_window().mouse_entered.connect(func(): _mouse_in_window = true)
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

	var fl := preload("res://scripts/game/fog_layer.gd").new()
	fl.game = self
	add_child(fl)
	add_child(preload("res://scripts/game/post_fx.gd").new())     # contrast / saturation / vignette over the world
	var ol := CanvasLayer.new()
	add_child(ol)
	var ov := preload("res://scripts/game/overlay.gd").new()
	ov.game = self
	ol.add_child(ov)
	hud = preload("res://scripts/ui/hud.gd").new()
	hud.game = self
	add_child(hud)
	_snapshot_positions()
	if WarmUp.wanted(get_tree()):
		warming = true
		var wu := WarmUp.new()
		wu.setup(self)
		add_child(wu)


## The ground never changes during a match, so it goes into a TileMapLayer once:
## Godot then draws only the visible part, in big batches on the graphics card.
## All the tile pictures (ground and shoreline) are packed into ONE sheet first: with a texture per
## picture, neighbouring tiles rarely shared one, so nearly every tile was its own draw call, and zooming
## out (several times the tiles in view) cost several times the draw calls.
func _build_terrain_layer() -> void:
	var ts := TileSet.new()
	ts.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	ts.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	ts.tile_size = Vector2i(int(HALF_W * 2), int(HALF_H * 2))
	# every picture to pack: [kind or shore mask, texture]
	var pics := []
	for kind in _tile_tex:
		for tx in _tile_tex[kind]:
			if tx != null:
				pics.append([kind, tx])
	var shore_ok := true
	for mask in range(1, 16):
		var found := 0
		for v in 6:
			var path := "res://mods/core/sprites/tiles/shore/shore_%d_%d.png" % [mask, v]
			if not ResourceLoader.exists(path):
				break
			pics.append([mask, load(path)])
			found += 1
		if found == 0:
			shore_ok = false
	var tiles := _pack_tiles(ts, pics)       # kind or mask -> [[source id, where in the sheet], ...]
	for cell in tiles.get("grass", []):
		# tinted copies: lush green on fertile ground, pale and dry far from water
		var src: TileSetAtlasSource = ts.get_source(cell[0])
		for lv in range(1, GRASS_LEVELS):
			var alt := src.create_alternative_tile(cell[1])
			src.get_tile_data(cell[1], alt).modulate = grass_tint(lv * 100.0 / (GRASS_LEVELS - 1))
		src.get_tile_data(cell[1], 0).modulate = grass_tint(0)
	terrain_layer = TileMapLayer.new()
	terrain_layer.tile_set = ts
	terrain_layer.show_behind_parent = true
	terrain_layer.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE    # sharp or smoothed: Pixel look option
	var kinds := ["grass", "sand", "dirt", "water"]
	var shore := {}
	if shore_ok:
		for mask in range(1, 16):
			shore[mask] = tiles.get(mask, [])
	for y in sim.N:
		for x in sim.N:
			var i := sim.idx(x, y)
			var kind: String = kinds[sim.terrain[i]]
			# with rounded shores, water is drawn on its own layer over a sandy bed
			# (except on the map's edge, where rivers run off the map)
			var edge := x == 0 or y == 0 or x == sim.N - 1 or y == sim.N - 1
			if kind == "water" and not shore.is_empty() and not edge:
				kind = "sand"
			var ids: Array = tiles.get(kind, [])
			if ids.size() > 0:
				var alt := 0
				if kind == "grass":
					alt = clampi(int(round(sim.soil[i] * (GRASS_LEVELS - 1) / 100.0)), 0, GRASS_LEVELS - 1)
				var cell: Array = ids[sim.tvar[i] % ids.size()]
				terrain_layer.set_cell(Vector2i(x, y), cell[0], cell[1], alt)
	add_child(terrain_layer)
	# line the tile map up with our own iso() coordinates
	terrain_layer.position = iso(0.5, 0.5) - terrain_layer.map_to_local(Vector2i.ZERO)
	if not shore.is_empty():
		_build_water_layer(ts, shore)


## Packs tile pictures ([key, texture] each) into one sheet in the tile set. Returns key -> [[source id,
## place in the sheet], ...] in the order given. Each picture gets a border of its own edge pixels, so
## smoothing (the Pixel look option) reads the same at the edges as it did from a picture of its own.
## A picture that isn't tile-sized (a mod's) keeps a texture to itself, as before.
func _pack_tiles(ts: TileSet, pics: Array) -> Dictionary:
	var out := {}
	var tw := ts.tile_size.x
	var th := ts.tile_size.y
	const COLS := 8
	var fit := pics.filter(func(p): return p[1].get_width() == tw and p[1].get_height() == th)
	var sheet_id := -1
	if not fit.is_empty():
		var rows := ceili(fit.size() / float(COLS))
		var sheet := Image.create(COLS * (tw + 2), rows * (th + 2), false, Image.FORMAT_RGBA8)
		for k in fit.size():
			var im: Image = fit[k][1].get_image()
			if im.is_compressed():
				im.decompress()
			im.convert(Image.FORMAT_RGBA8)
			var at := Vector2i(1 + (k % COLS) * (tw + 2), 1 + (k / COLS) * (th + 2))
			sheet.blit_rect(im, Rect2i(0, 0, tw, th), at)
			sheet.blit_rect(im, Rect2i(0, 0, tw, 1), at + Vector2i(0, -1))
			sheet.blit_rect(im, Rect2i(0, th - 1, tw, 1), at + Vector2i(0, th))
			sheet.blit_rect(im, Rect2i(0, 0, 1, th), at + Vector2i(-1, 0))
			sheet.blit_rect(im, Rect2i(tw - 1, 0, 1, th), at + Vector2i(tw, 0))
		var src := TileSetAtlasSource.new()
		src.texture = ImageTexture.create_from_image(sheet)
		src.margins = Vector2i(1, 1)
		src.separation = Vector2i(2, 2)
		src.texture_region_size = Vector2i(tw, th)
		for k in fit.size():
			src.create_tile(Vector2i(k % COLS, k / COLS))
		sheet_id = ts.add_source(src)
	var k2 := 0
	for p in pics:
		if not out.has(p[0]):
			out[p[0]] = []
		var tx: Texture2D = p[1]
		if tx.get_width() == tw and tx.get_height() == th:
			out[p[0]].append([sheet_id, Vector2i(k2 % COLS, k2 / COLS)])
			k2 += 1
		else:
			var own := TileSetAtlasSource.new()
			own.texture = tx
			own.texture_region_size = Vector2i(tx.get_width(), tx.get_height())
			own.create_tile(Vector2i.ZERO)
			out[p[0]].append([ts.add_source(own), Vector2i.ZERO])
	return out


const GRASS_LEVELS := 10


## Grass colour for a soil quality: pale, dry and yellowish at 0%, deep green at 100%.
static func grass_tint(s: float) -> Color:
	var t := clampf(s / 100.0, 0.0, 1.0)
	return Color(1.12, 1.07, 0.93).lerp(Color(0.66, 0.97, 0.58), t)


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
			var cell: Array = ids[posmod(i * 7 + j * 13, ids.size())]
			water.set_cell(Vector2i(i, j), cell[0], cell[1])
	water.modulate = preload("res://scripts/game/land_look.gd").ground(sim.map_type, "water")
	add_child(water)
	water_layer = water
	# cell (i, j) sits centred on the corner shared by map tiles (i-1, j-1) .. (i, j)
	water.position = iso(0, 0) - water.map_to_local(Vector2i.ZERO)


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


## The season on the ground: snow drifts in winter, fallen leaves in autumn, flowers in spring,
## dry grass in summer. Picked per tile from a fixed pattern, so they stay put; they fade in as the season comes.
var _detail_tex := {}

## The seasonal specks (snow, leaves, flowers, dry grass) baked into chunks of the map, made once a
## season: Godot only draws the chunks on screen, and nothing here loops over tiles each frame.
var _detail_layer: Node2D


## One chunk of the baked seasonal specks: draws its list once (Godot keeps the drawing until it changes).
class DetailChunk extends Node2D:
	var items: Array = []
	var cx := 0             # its first tile
	var cy := 0

	func _draw() -> void:
		for it in items:
			draw_texture(it[0], it[1])
var _detail_chunks: Array = []
## ("gpu_static" setting) cached snow tint, roads and scenery under the world: scripts/game/static_layer.gd
var _static_layer: Node2D
## roads and trodden ground (the Beaten Paths upgrade): scripts/game/road_layer.gd
var _road_layer: Node2D
var _detail_key := ""
const DETAIL_CHUNK := 24


static func _log_noise(l: String) -> bool:
	for n in ["leaked", "audio", "ALSA", "V-Sync", "vsync", "pulseaudio", "WASAPI"]:
		if l.containsn(n):
			return true
	return false


# ================================================================ cursor and worker slots
const TOOL_CURSORS := {"chop": "axe", "mine": "pickaxe", "dig": "shovel", "pick": "sickle", "farm": "sickle",
	"hunt": "spear", "butcher": "spear"}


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


## A wall piece drawn from parts, so it turns smoothly with the view: its post (the middle of the tile)
## and an arm toward each neighbouring wall, each a picture from every angle (<kind>_<stage>_post.png,
## _arm.png and their _turn.png; the arm picture runs toward +x). Arms behind the post first.
## False if the art has no parts (older mods): then the 16 joined pieces are used.
const _WALL_DIRS := [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]

## A placed wall piece's joins, remembered: they only change when a building goes up or comes down
## (or the view turns), so they aren't looked up from the 4 neighbours for every piece every frame.
var _wmask := {}
var _wmask_key := -1

# ================================================================ one heavy job a frame
## The work that comes round a few times a second (the fog, the map in the corner, counting people, sounds,
## the panel) and the work a new step brings with it are each a millisecond or more; what a player
## feels is the frame in which several of them meet. So a job that can wait asks here first: not in
## the frame a step is taken over in, and no two of them in one frame. A job that has waited WAIT_MAX_US
## goes ahead whatever else there is (a slow PC with a step in every other frame must not starve it).
const WAIT_MAX_US := 100000
var _land_frame := -10            # the last frame a step was taken over in (or, stepping on this core, finished)...
var _land_before := -10           # ...and the one before it
var _heavy_frame := -10           # the last frame one of these jobs was done in
var _asked := {}                  # job -> when it first asked and had to wait (us)
## For the test (tests/suite/frames_qa) and the benchmark: jobs done; those that went ahead because they
## had waited too long; frames with two jobs, or a job and a step, in them.
var heavy_n := {"jobs": 0, "forced": 0, "shared": 0}


func may_run(job: String) -> bool:
	var f := Engine.get_process_frames()
	# (the frame after a step's is the still things' (gs:): what the step changed among them shows first)
	if f == _land_frame or f == _heavy_frame or (f == _land_frame + 1 and _gs_first):
		var now := Time.get_ticks_usec()
		if now - int(_asked.get_or_add(job, now)) < WAIT_MAX_US:
			return false
		heavy_n["forced"] += 1
	_heavy_ran(job)
	return true


## A job that had to be done now, asked or not (new ground come into view).
func _heavy_ran(job: String) -> void:
	var f := Engine.get_process_frames()
	heavy_n["jobs"] += 1
	if f == _land_frame or f == _heavy_frame:
		heavy_n["shared"] += 1
	_heavy_frame = f
	_asked.erase(job)


var _gs_first := false            # the still things are drawn from cached meshes (game_static.gd)


## Multi-core: going through thousands of units' tables that another core has just written costs this core
## several times what the sums do (each is fetched from the other core's cache), so what counts them only reads
## them on a helper core, and this one takes the answer in a later frame. `run` must touch nothing but what is
## bound to it. A reader still at work when the next copy for drawing is made is asked about there (game_net.gd
## _copy_read_elsewhere).
var _readers := {}                # name -> its task


func can_read_aside() -> bool:
	return back != null and vision != null and vision._nv != null


func read_aside(name: String, run: Callable) -> void:
	_readers[name] = WorkerThreadPool.add_task(run, false, name)


## -1: not under way. 0: under way. 1: done (told once).
func aside_state(name: String, wait := false) -> int:
	var t: int = _readers.get(name, -1)
	if t < 0:
		return -1
	if not wait and not WorkerThreadPool.is_task_completed(t):
		return 0
	WorkerThreadPool.wait_for_task_completion(t)
	_readers.erase(name)
	return 1


## A step was taken over this frame: what only follows it on screen a frame later unnoticed (the still
## meshes, the bars' lists, worn ground) waits for the next one. (Not two frames running.)
func just_landed() -> bool:
	return _land_frame == Engine.get_process_frames() and _land_before != _land_frame - 1


# ================================================================ drawing
var perf_us: Dictionary = {}
var _f_ground := true
var _ground_min_zoom := 0.8

## The archers inside a tower, drawn with their own sprites standing on the roof. The front
## battlements are drawn again over their legs, so they look out from behind the parapet.
## They turn towards what they shoot at and draw their bows when they fire.
var _roof_cache: Dictionary = {}

## The parts of a tower picture that go in front of the archers on its roof, cut out once per picture
## (the rest see-through). Drawing them a pixel column at a time cost 40-60 draws per tower per frame.
var _front_cache := {}
var _flip_cache := {}
var _f_anim := true
var _lod := false
var _f_blood := true
var _sel_set := {}

## Hunger above a starving unit's head: a bread icon and a bar that fills as the famine drags on
## (full = desperate). Those driven mad by it show it in red, pulsing.
var _food_icon: Texture2D

## Pixelated blood: a ragged pool of dark-red squares, the same shape every frame for the same seed.
const BLOOD := [Color8(120, 14, 16), Color8(150, 22, 24), Color8(96, 10, 12), Color8(176, 34, 32)]
var _pool_cache := {}

# ---------------------------------------------------------------- famine: cannibal attack and feast effects
var _beast_px := {}        # wild animal id -> where on the map (tiles) it's drawn while out of its spot (smoothed)
var _bite_seen := {}      # hunter id -> the tick of the last blow we showed
var _feast_seen := {}     # hunter id -> true once the kill burst was shown
var _gore_t := {}         # hunter id -> next time (ms) to fling blood while eating
var _drops: Array = []    # [world pos, time ms] blood dripped on the ground during the attack

## Which picture of a building to draw: v = the angle it's seen from, in VIEW_ANGLES per turn (its own
## turn x VIEW_ANGLES / 4 + the view's angle), so it turns smoothly with the ground and stays on its tiles. The
## pictures are <name>.png (angle 0) and the sheet <name>_turn.png next to it (tools/art/gen_buildings_all.py);
## a sheet with fewer angles (a mod's of 128), or loose <name>_a1 .. _a127.png, gives its nearest one.
## Art with only quarter turns (<name>_v1-_v3.png, older mods) uses the nearest of those; art with one
## picture shows it, mirrored for the odd quarters. Returns [path, mirror?]; checked once per path.
var _view_cache: Dictionary = {}
var _draw_vflip := -1        # set while drawing a building: its side's picture is mirrored (1) or not (0)
var _flood_tex: ImageTexture
var _flood_for := -1
var _f_shadows := 2          # shadow quality: 0 off, 1 units, 2 + buildings and trees, 3 + soft
var _fx := 2                 # effects quality: 0 off .. 3 high
var _fxm := 1.0              # how many particles, relative to Medium
var _bakes_left := 3
var _shadow: Texture2D

# ---------------------------------------------------------------- scenery and life
## Scenery (tools/art/gen_decor.py): picked once per tile from the terrain, the soil and the neighbours,
## the same on every computer (from the map seed) though it's only for looks.
var _decor_tex: Texture2D
var _decor_rects: Dictionary = {}     # name -> [Rect2 per frame]
var _decor_names: Array = []
var _decor_flower: Array = []         # per kind (same order as _decor_names): a flower?
var _decor_small: Array = []          # per kind: [small?, small when dry?]
var _decor_frames: Array = []         # per kind: its pictures
var _decor_dry: Array = []            # per kind: its pictures in autumn and winter
var _decor := PackedInt32Array()      # per tile: index into _decor_names, -1 for none
var _decor_off := PackedVector2Array()  # per tile: how far from its middle the scenery stands (screen px)

var _fish_layer: Node2D               # (scripts/game/fish_layer.gd)
var _wildlife: Node2D                 # the small life of each map type (scripts/game/wildlife.gd)
var _fish_types: Dictionary = {}      # the resource types that live in water
## Tall scenery (bushes, reeds, stones) right by a wall, gate, wall tower or bridge stands in
## the sorted pass, so one behind it doesn't cut its top off; all other scenery lies under everything.
## Kept up to date by _stand_update() (game_fx.gd) when a building comes or goes.
var _decor_tall: Array = []           # per kind: 0 low, 1 tall enough to reach a wall in the next tile, 2 (boulders) in the one after it
var _stand := PackedByteArray()       # per tile: 1 = its scenery stands in the sorted pass
var _stand_ver := 0                   # counts the changes of _stand
var _stand_near: Dictionary = {}      # tile index (one with tall scenery) -> {id of a wall or bridge near it: is it a bridge?}
var _stand_b: Dictionary = {}         # building id -> [tile index, ...] (the tiles it is near)
const BRIDGE_BACK := 1.5              # a bridge is drawn this much further back than it stands (tiles): under whoever is on it
var _stand_geo: Dictionary = {}       # wall id -> where it stands (_stand_wall)
var _stand_kind: Dictionary = {}      # building type -> 0 neither, 1 wall, 2 bridge
var _stand_bver := -1                 # buildings_ver() at the last _stand_update()
var _stand_sim = null
var _stand_keys := PackedInt64Array() # what is in view, in drawing order: (depth << 32) | tile index
var _stand_for: Array = []            # what _stand_keys was made for: [angle, buildings_ver()]
var _stand_box := Rect2i()            # ...and the tiles it covers

## Birds, butterflies and fish: little things moving about. How many depends on the Effects quality.
var _flocks: Array = []        # [start world pos, velocity, birds, start time]
var _next_flock := 0.0
var _rings: Array = []         # [world pos, start time]
var _next_ring := 0.0
var _swarm_draw := Vector2.INF
var _last_hp := {}         # unit/building id -> HP last frame (to notice hits)
var _hit_until := {}       # unit id -> time its hit flash ends
var _sparks: Array = []    # [world position, start ms, colour, seed]
var _cast := {}            # texture -> its cast shadow (or null while waiting to be made)

## The shadow a building or tree throws (low sun from the front left): its outline laid down on the
## ground behind it, leaning to the right. Made once per picture at half size (shadows are soft anyway) and
## drawn twice as big; High quality blurs it.
## like: another picture of the same thing (a building's base picture): while turning the view, a
## picture whose shadow isn't made yet borrows the last one made for that building (nearly the same).
var _cast_like: Dictionary = {}
var _cast_soft := -1

## The sprite in this player's civilization style (Egyptian, Babylonian...), once they've founded one.
var _art_cache: Dictionary = {}   # slot -> [civ, {path -> civ path}] (called for every unit, every frame)


## Red (poor) through yellow (average) to green (rich).
static func soil_color(s: int, alpha: float) -> Color:
	var t := clampf(s / 100.0, 0.0, 1.0)
	var c := Color(0.86, 0.32, 0.2).lerp(Color(0.95, 0.82, 0.3), t * 2.0) if t < 0.5 \
		else Color(0.95, 0.82, 0.3).lerp(Color(0.3, 0.82, 0.3), (t - 0.5) * 2.0)
	c.a = alpha
	return c


var _top_cache: Dictionary = {}


# ---- generated stubs (tools/sim_stubs.py) - real versions are further down the chain ----
func _apply_brightness() -> void:   # -> game_net.gd
	pass
func _apply_zoom() -> void:   # -> game_net.gd
	pass
func _on_checksum(peer: int, t: int, v: int) -> void:   # -> game_net.gd
	pass
func _on_cmds(peer: int, t: int, cmds: Array) -> void:   # -> game_net.gd
	pass
func _on_hashes(peer: int, t: int, theirs: PackedInt64Array) -> void:   # -> game_net.gd
	pass
func _on_peer_left(peer: int) -> void:   # -> game_net.gd
	pass
func _snapshot_positions() -> void:   # -> game_net.gd
	pass
func _camera_input(delta: float) -> void:   # -> game_view.gd
	pass
func _update_view_turn(delta: float) -> void:   # -> game_view.gd
	pass
func iso(x: float, y: float) -> Vector2:   # -> game_view.gd
	return Vector2()
func world_to_tile(p: Vector2) -> Vector2:   # -> game_view.gd
	return Vector2()
func _after_tick() -> void:   # -> game_input.gd
	pass
func _event_sound(ev: Dictionary) -> void:   # -> game_input.gd
	pass
func _make_slot_icons() -> void:   # -> game_input.gd
	pass
func _screen_sounds(view: Rect2, combat: bool, work: bool) -> void:   # -> game_input.gd
	pass
func _shortage_alerts(now: int) -> void:   # -> game_input.gd
	pass
func _update_cursor() -> void:   # -> game_input.gd
	pass
func _view_rect() -> Rect2:   # -> game_input.gd
	return Rect2()
func _view_tiles() -> Rect2i:   # -> game_input.gd
	return Rect2i()
func _draw() -> void:   # -> game_draw.gd
	pass
func _perf(key: String, t0: int) -> void:   # -> game_draw.gd
	pass
func _art_exists(p: String) -> bool:   # -> game_static.gd
	return false
func _draw_field(path: String, whole: Texture2D, at: Vector2, c: Vector2, flip: bool, owner_slot: int, ghost := Color.TRANSPARENT) -> void:   # -> game_static.gd
	pass
func _draw_fish(e: Dictionary) -> void:   # -> game_static.gd
	pass
func _draw_static(e: Dictionary, view: Rect2, shadow_only := false) -> void:   # -> game_static.gd
	pass
func _draw_tex(tex: Texture2D, at: Vector2, flip: bool, mod := Color.WHITE) -> void:   # -> game_static.gd
	pass
func _gs_emit(si: int, view: Rect2) -> void:   # -> game_static.gd
	pass
func _gs_prepare(big: Rect2) -> bool:   # -> game_static.gd
	return false
func _img_of(t: Texture2D) -> Image:   # -> game_static.gd
	return null
func _rc_make(id: int) -> Array:   # -> game_static.gd
	return []
func _span_dir(e: Dictionary) -> Array:   # -> game_static.gd
	return []
func civ_art(slot: int, path: String) -> String:   # -> game_static.gd
	return ""
func sprite_pos(tx: float, ty: float, n: int, tex: Texture2D) -> Vector2:   # -> game_static.gd
	return Vector2()
func view_art(path: String, v: int) -> Array:   # -> game_static.gd
	return []
func view_tex(path: String, v: int) -> Array:   # -> game_static.gd
	return []
func _disc(at: Vector2, r: float, col: Color) -> void:   # -> game_units.gd
	pass
func _dot_tex() -> Texture2D:   # -> game_units.gd
	return null
func _draw_unit(e: Dictionary, p: Vector2, fc: int) -> void:   # -> game_units.gd
	pass
func _flipped(tex: Texture2D) -> Texture2D:   # -> game_units.gd
	return null
func _graze_frame(id: int, frames: int) -> int:   # -> game_units.gd
	return 0
func _gu_emit(bi: int, view: Rect2) -> void:   # -> game_units.gd
	pass
func _gu_fill(mm: MultiMesh, buf: PackedFloat32Array) -> void:   # -> game_units.gd
	pass
func _gu_lead(snap: Dictionary, busy: bool) -> bool:   # -> game_units.gd
	return false
func _gu_lead_end() -> void:   # -> game_units.gd
	pass
func _gu_new_mm() -> MultiMesh:   # -> game_units.gd
	return null
func _gu_prepare() -> bool:   # -> game_units.gd
	return false
func _gu_white() -> Texture2D:   # -> game_units.gd
	return null
func _units_over() -> void:   # -> game_units.gd
	pass
func _units_under(keys: PackedInt64Array, view: Rect2) -> void:   # -> game_units.gd
	pass
func _work_action(e: Dictionary) -> String:   # -> game_units.gd
	return ""
func _build_decor() -> void:   # -> game_fx.gd
	pass
func _cannibal_fx(e: Dictionary, p: Vector2, fh: float) -> void:   # -> game_fx.gd
	pass
func _draw_bloodied(e: Dictionary, p: Vector2, fh: float, foot: float) -> void:   # -> game_fx.gd
	pass
func _draw_body(b: Dictionary, owner: int) -> void:   # -> game_fx.gd
	pass
func _draw_decor(view: Rect2) -> void:   # -> game_fx.gd
	pass
func _draw_disaster_world(view: Rect2) -> void:   # -> game_fx.gd
	pass
func _draw_drops() -> void:   # -> game_fx.gd
	pass
func _draw_flood() -> void:   # -> game_fx.gd
	pass
func _draw_life(view: Rect2) -> void:   # -> game_fx.gd
	pass
func _draw_scorch(view: Rect2) -> void:   # -> game_fx.gd
	pass
func _draw_sparks() -> void:   # -> game_fx.gd
	pass
func _draw_stains(view: Rect2) -> void:   # -> game_fx.gd
	pass
func _draw_standing(i: int) -> void:   # -> game_fx.gd
	pass
func _feast_progress(e: Dictionary) -> float:   # -> game_fx.gd
	return 0.0
func _shadow_tex() -> Texture2D:   # -> game_fx.gd
	return null
func _spawn_blood(at: Vector2, n: int, spread := 1.0) -> void:   # -> game_fx.gd
	pass
func _spawn_sparks(at: Vector2, n: int, col: Color) -> void:   # -> game_fx.gd
	pass
func _stand_list(x0: int, x1: int, y0: int, y1: int) -> PackedInt64Array:   # -> game_fx.gd
	return PackedInt64Array()
func _stand_update() -> void:   # -> game_fx.gd
	pass
func _thick_lines(ci: CanvasItem, pts: PackedVector2Array, cols: PackedColorArray, width: float) -> void:   # -> game_fx.gd
	pass
func _building_top(e: Dictionary) -> Vector2:   # -> game_overlay.gd
	return Vector2()
func _hp_bar(e: Dictionary) -> void:   # -> game_overlay.gd
	pass
func to_screen(world: Vector2) -> Vector2:   # -> game_overlay.gd
	return Vector2()
# ---- end of generated stubs ----
