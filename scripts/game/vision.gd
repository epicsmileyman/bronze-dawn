extends RefCounted
class_name Vision
## What this player has explored and can see right now, for the minimap and the full map.
## Purely on this computer (it doesn't touch the game simulation, so it can't cause a desync).
##
## - explored: every tile any of your units or buildings (or your allies') has ever had in sight.
##   Unexplored ground is greyed out on the maps.
## - seen: coarse 4x4-tile cells in sight right now. Enemy units only show on the maps in those.
## Each unit and building sees "sight" tiles around it (units.json / buildings.json); scouts see far.

const CELL := 4

var sim: Sim
var slot := 0
var explored: PackedByteArray
var seen: PackedByteArray
var cells := 0
var base_img: Image        # terrain + resources, refreshed now and then
var base_tex: ImageTexture
var fog_img: Image         # grey over unexplored ground, cleared as you explore
var fog_tex: ImageTexture
var terrain_img: Image
var _last_tile := {}       # entity id -> tile it last revealed from
var _fog_dirty := false
var _base_t := 0.0
var _base_n := -1          # how many resources there were at the last refresh
var _base_age := 0         # skipped refreshes in a row (refreshed anyway every 30 s)
var _t := 0.0
var reveal_all := false    # debug / spectators
var keep_units := true     # lobby "Fog of war": enemy troops stay in view wherever you've explored (else only in sight)
var cell_left: PackedInt32Array   # per 4x4 cell: tiles not explored yet (0 = nothing left to uncover there)

const FOG := Color(0.30, 0.29, 0.27, 1.0)

## The fog over the game world itself (one pixel per tile, drawn as diamonds over the map):
## thick grey fog where you've never been; clear everywhere you've explored (enemy units still only
## show while something of yours can see them - see can_see()).
const DIM := 0            # fog over explored ground that's out of sight (was 120, a faint haze)
const FOG_L := 150        # the fog's grey (0 black .. 255 white)
const FOG_A := 255        # how thick it is over unexplored ground (255 = solid: 250 let rocks and trees shine through)
var vis: PackedByteArray          # per tile: in sight right now (worked out for the part of the map on screen)
var vis_rect := Rect2i()           # the tiles vis covers (last update)
var _vis_list := PackedInt32Array()
var fog_bytes: PackedByteArray     # LA8: black, alpha
var fog_main_img: Image
var fog_main_tex: ImageTexture
var _main_dirty := true
var _view_sig := 0        # what update_view last worked from (to skip it when nothing changed)


var _tint: Callable

# The looks round in Rust (native/bd_sim/src/view.rs): the whole loop in one call. The GDScript below stays as the
# reference (tests/suite/view_native_qa) and the fallback (no library, or one of another version).
const VIEW_ABI := 1
var _nv = null                     # (untyped: the class doesn't exist where the library didn't load)
var _nv_aside = null               # another one, for the helper cores (what only reads: the small map, the counting, the bars)
var _nv_fog = null                 # and one for the fog alone: it remembers who has looked from where, and only one core may hold it at a time
var owned = null                   # (multi-core) owner -> ids of what is theirs, as of the last step taken over; null: not known
var _sight_for := []
var _usight := {}                  # unit type -> how far it sees right now
var _bsight2 := {}                 # finished building type -> Vector2i(how far it sees, its size)


## The library's part for the view, or null (BD_NATIVE as for "draw", see game_units.gd _nat_draw_load).
static func native_view():
	var want := Sim.nat_want if Sim.nat_want != "" else OS.get_environment("BD_NATIVE")
	want = want.trim_suffix("!")
	if want == "off" or want == "0" or (want != "" and want != "all" and want != "1" and not "draw" in want.split(",", false)):
		return null
	if not ClassDB.class_exists(&"BdView"):
		return null
	var v = ClassDB.instantiate(&"BdView")
	return v if v != null and int(v.abi()) == VIEW_ABI else null


## How far each kind sees right now (a blizzard changes it), and who counts as ours: for the library.
func _nat_job() -> Dictionary:
	var now := [sim.disaster.get("active", false), str(sim.disaster.get("id", ""))]
	if now != _sight_for:
		_sight_for = now
		_usight = {}
		_bsight2 = {}
		for t in sim.D["units"]:
			_usight[t] = sight_of({"k": "u", "type": t})
		for t in sim.D["buildings"]:
			_bsight2[t] = Vector2i(sight_of({"k": "b", "type": t, "done": true}), int(sim.D["buildings"][t].get("size", 1)))
	var fr: Array = []
	for p in sim.players:
		fr.append(is_friend(p.slot))
	return {"ents": sim.ents, "N": sim.N, "cells": cells, "friends": fr, "usight": _usight, "bsight": _bsight2, "explored": explored}


## The look round and the look at the screen on a helper core (multi-core, the game's own frames: game_net.gd
## _waiting_jobs), one at a time: begun by update() / update_view(), the answer put in place by take_aside().
var reader = null                  # the game, whose helper cores are used (game_base.gd read_aside)
var aside := false                 # ...for the call being made now
var _aside_job := {}
var _aside_pass := false


static func _aside_run(job: Dictionary, nat, whole: bool) -> void:
	job["ok"] = nat.fog_pass(job) if whole else nat.fog_view(job)


## True while one is under way. `wait`: until it is done (anyone who asks for a look right now goes by the last one).
func take_aside(wait := false) -> bool:
	if _aside_job.is_empty():
		return false
	if reader.aside_state("fog", wait) == 0:
		return true
	var job := _aside_job
	_aside_job = {}
	if job.get("ok", false) == true:
		if _aside_pass:
			_pass_take(job)
		elif job["at_sig"] == _view_sig and job["at_rect"] == vis_rect:      # (else the view has moved on since, and was seen to then)
			_view_take(job, job["rect"])
	reader._drop_later([job])
	return false


func _native_pass() -> bool:
	var job := _nat_job()
	var lists: Array = []
	if owned != null:
		for p in sim.players:
			if job["friends"][p.slot]:
				lists.append(owned.get(p.slot, []))
	else:
		lists.append(sim.active)
	job["lists"] = lists
	job["cell_left"] = cell_left
	if aside:
		_aside_job = job
		_aside_pass = true
		reader.read_aside("fog", _aside_run.bind(job, _nv_fog, true))
		return true
	if _nv_fog.fog_pass(job) != true:
		return false
	return _pass_take(job)


func _pass_take(job: Dictionary) -> bool:
	seen = job["seen"]
	var fresh: PackedInt32Array = job["fresh"]
	if fresh.is_empty():
		return true
	explored = job["explored"]
	cell_left = job["cell_left"]
	var n := sim.N
	for j in fresh:
		if vis[j] == 0:
			fog_bytes[j * 2 + 1] = DIM
			_main_dirty = true
		var p := _px(j % n, j / n)
		fog_img.set_pixel(p.x, p.y, Color(0, 0, 0, 0))
		fog_img.set_pixel(p.x + 1, p.y, Color(0, 0, 0, 0))
	fog_tex.update(fog_img)
	return true


func _native_view(rect: Rect2i) -> bool:
	var job := _nat_job()
	var lists: Array = []
	for p in sim.players:
		if job["friends"][p.slot]:
			lists.append(sim.buildings_of(p.slot))
	job.merge({"grid": sim._grid, "rect": rect, "reach": 16, "lists": lists, "sig": _view_sig, "same_rect": rect == vis_rect,
		"vis": vis, "fog_bytes": fog_bytes, "vis_list": _vis_list, "dim": DIM, "fog_a": FOG_A})
	if aside:
		job["at_sig"] = _view_sig
		job["at_rect"] = vis_rect
		_aside_job = job
		_aside_pass = false
		reader.read_aside("fog", _aside_run.bind(job, _nv_fog, false))
		return true
	if _nv_fog.fog_view(job) != true:
		return false
	return _view_take(job, rect)


func _view_take(job: Dictionary, rect: Rect2i) -> bool:
	_view_sig = int(job["sig"])
	if not job["same"]:
		vis_rect = rect
		vis = job["vis"]
		fog_bytes = job["fog_bytes"]
		_vis_list = job["vis_list"]
		_main_dirty = true
	flush_main()
	return true


func _init(s: Sim, my_slot: int, grass_tint: Callable) -> void:
	sim = s
	_nv = native_view()
	_nv_aside = native_view()
	_nv_fog = native_view()
	slot = my_slot
	_tint = grass_tint
	var n := sim.N
	explored = PackedByteArray()
	explored.resize(n * n)
	cells = (n + CELL - 1) / CELL
	seen = PackedByteArray()
	seen.resize(cells * cells)
	cell_left = PackedInt32Array()
	cell_left.resize(cells * cells)
	for y in n:
		for x in n:
			cell_left[(y / CELL) * cells + x / CELL] += 1
	_build_terrain()
	base_img = terrain_img.duplicate()
	base_tex = ImageTexture.create_from_image(base_img)
	fog_img = Image.create(n * 2, n, false, Image.FORMAT_RGBA8)
	fog_img.fill(Color(0, 0, 0, 0))
	for y in n:
		for x in n:
			var p := _px(x, y)
			fog_img.set_pixel(p.x, p.y, FOG)
			fog_img.set_pixel(p.x + 1, p.y, FOG)
	fog_tex = ImageTexture.create_from_image(fog_img)
	vis = PackedByteArray()
	vis.resize(n * n)
	fog_bytes = PackedByteArray()
	fog_bytes.resize(n * n * 2)
	for i in n * n:
		fog_bytes[i * 2] = FOG_L
		fog_bytes[i * 2 + 1] = FOG_A
	fog_main_img = Image.create_from_data(n, n, false, Image.FORMAT_LA8, fog_bytes)
	fog_main_tex = ImageTexture.create_from_image(fog_main_img)
	update(1.0)
	_refresh_base()


## Tile -> pixel in the map images (diamond layout, 2 pixels per tile across).
func _px(x: int, y: int) -> Vector2i:
	return Vector2i(x - y + sim.N - 1, (x + y) / 2)


func _build_terrain() -> void:
	var n := sim.N
	terrain_img = Image.create(n * 2, n, false, Image.FORMAT_RGBA8)
	terrain_img.fill(Color(0, 0, 0, 0))
	var cols := [Color8(150, 142, 82), Color8(206, 178, 124), Color8(160, 128, 92), Color8(58, 122, 150)]
	for k in 4:
		cols[k] = preload("res://scripts/game/land_look.gd").map_tone(sim.map_type, k, cols[k])
	for y in n:
		for x in n:
			var c: Color = cols[sim.terrain[sim.idx(x, y)]]
			if sim.terrain[sim.idx(x, y)] == 0:
				var gt: Color = _tint.call(sim.soil[sim.idx(x, y)])
				c = Color(minf(c.r * gt.r, 1.0), minf(c.g * gt.g, 1.0), minf(c.b * gt.b, 1.0))
			var p := _px(x, y)
			terrain_img.set_pixel(p.x, p.y, c)
			terrain_img.set_pixel(p.x + 1, p.y, c)


## Resources drawn into the base picture (trees, bushes, clay, ore change slowly: a refresh every few seconds).
## The map picture under the fog: the ground with every tree, bush, rock and herd on it. `full`: made
## afresh (thousands of things: a pause of several ms on a huge map). Otherwise only what has gone since
## the last time is taken off it, which is nearly always all that happened.
var _base_px := {}       # resource id -> where it is on the picture
var _base_next := 0      # (fog_spread) ids from here on were not there at the last refresh
const RES_COL := {"wood": Color8(52, 88, 38), "food": Color8(170, 60, 50), "clay": Color8(150, 82, 56), "metal": Color8(190, 190, 190), "mountain": Color8(104, 84, 66)}
func _refresh_base(full := true) -> void:
	if not full:
		for id in _base_px.keys():
			if not sim.ents.has(id):
				var q: Vector2i = _base_px[id]
				base_img.set_pixel(q.x, q.y, terrain_img.get_pixel(q.x, q.y))
				base_img.set_pixel(q.x + 1, q.y, terrain_img.get_pixel(q.x + 1, q.y))
				_base_px.erase(id)
		if bool(Settings.get_v("fog_spread")):
			# and what has appeared since (sim.order is kept in id order, and ids only go up)
			var order: Array = sim.order
			var ents: Dictionary = sim.ents
			var j := order.size() - 1
			while j >= 0 and int(order[j]) >= _base_next:
				var e = ents.get(order[j])
				if e != null and e["k"] == "r" and not _base_px.has(order[j]):
					var p := _px(e["tx"], e["ty"])
					var c: Color = RES_COL.get(e["rtype"], Color.WHITE)
					base_img.set_pixel(p.x, p.y, c)
					base_img.set_pixel(p.x + 1, p.y, c)
					_base_px[order[j]] = p
				j -= 1
			_base_next = int(order[-1]) + 1 if not order.is_empty() else 0
		base_tex.update(base_img)
		return
	_base_next = int(sim.order[-1]) + 1 if not sim.order.is_empty() else 0
	_base_px.clear()
	base_img.copy_from(terrain_img)
	var rc := {"wood": Color8(52, 88, 38), "food": Color8(170, 60, 50), "clay": Color8(150, 82, 56), "metal": Color8(190, 190, 190), "mountain": Color8(104, 84, 66)}
	for id in sim.order:
		var e: Dictionary = sim.ents[id]
		if e["k"] != "r":
			continue
		var p := _px(e["tx"], e["ty"])
		var c: Color = rc.get(e["rtype"], Color.WHITE)
		base_img.set_pixel(p.x, p.y, c)
		base_img.set_pixel(p.x + 1, p.y, c)
		_base_px[id] = p
	base_tex.update(base_img)


## (fog_spread) The map picture made afresh a slice a frame: drawn on a copy of the bare ground going
## through the list of things as it was at the start (each looked up as it stands at its turn), and
## put up in place of the old one when it is done.
var _base_i := -1           # how far it has got (-1: not under way)
var _base_ids: Array = []
var _base_img2: Image
var _base_px2 := {}
var _base_next2 := 0
var _base_turn := true
var _base_spread_done := false


func _start_base() -> void:
	_base_ids = sim.order.duplicate()
	_base_next2 = int(_base_ids[-1]) + 1 if not _base_ids.is_empty() else 0
	_base_img2 = terrain_img.duplicate()
	_base_px2 = {}
	_base_i = 0


func _run_base() -> void:
	var t0 := Time.get_ticks_usec()
	var ents: Dictionary = sim.ents
	var ids := _base_ids
	var img := _base_img2
	var px := _base_px2
	var cnt := ids.size()
	var i := _base_i
	while i < cnt:
		if (i & 63) == 0 and i > _base_i and Time.get_ticks_usec() - t0 > SLICE_US:
			break
		var id = ids[i]
		i += 1
		var e = ents.get(id)
		if e == null or e["k"] != "r":
			continue
		var p := _px(e["tx"], e["ty"])
		var c: Color = RES_COL.get(e["rtype"], Color.WHITE)
		img.set_pixel(p.x, p.y, c)
		img.set_pixel(p.x + 1, p.y, c)
		px[id] = p
	if i < cnt:
		_base_i = i
		return
	_base_i = -1
	_base_ids = []
	base_img = img
	_base_img2 = null
	_base_px = px
	_base_px2 = {}
	_base_next = _base_next2
	_refresh_base(false)     # (whatever went or appeared while it was being made)


func sight_of(e: Dictionary) -> int:
	var r := 0
	if e["k"] == "u":
		r = int(sim.udef(e).get("sight", 7))
	elif e["k"] == "b":
		r = 0 if not e["done"] else int(sim.bdef(e).get("sight", 6))     # a site going up sees nothing (CON-1)
	# a blizzard: everyone sees less far
	if r > 0 and sim.disaster.get("active", false) and sim.disaster.id == "blizzard":
		r = maxi(2, int(round(r * float(sim.disaster_def().get("sight_mul", 1.0)))))
	return r


## Mine or an ally's (they share what they see).
func is_friend(owner: int) -> bool:
	return owner == slot or (owner >= 0 and not sim.is_enemy(slot, owner))


## Does update() have more than a clock to move on, `delta` from now?
func has_work(delta: float) -> bool:
	return _t + delta >= 0.25 or _base_t + delta > 3.0 or _pass_i >= 0 or _base_i >= 0 or not _view_later.is_empty()


var one_job := false        # (the game's own frame: the map picture and the look round never in one call)
func update(delta: float) -> void:
	_t += delta
	_base_t += delta
	if _base_t > 3.0:
		_base_t = 0.0
		# only when a tree, bush, rock or herd has gone (or appeared): the map has thousands of them
		var rn := sim.order.size() - sim.active.size()
		if bool(Settings.get_v("fog_spread")):
			# (fog_spread) what appeared and what went are both put right on the picture as it is; it is
			# only made afresh every 30 s (for the herds that wander off), a slice a frame
			if _base_px.is_empty() and _base_i < 0 and not _base_spread_done:
				_refresh_base()
				_base_spread_done = true
			elif _base_age >= 10:
				_base_age = 0
				_start_base()
			elif rn != _base_n and _base_i < 0:
				_base_age += 1
				_refresh_base(false)
			else:
				_base_age += 1
			_base_n = rn
		elif rn > _base_n or _base_age >= 10 or _base_px.is_empty():
			_base_n = rn
			_base_age = 0
			_refresh_base()
		elif rn < _base_n:
			# (some have gone, none new: just those are taken off the picture)
			_base_n = rn
			_base_age += 1
			_refresh_base(false)
		else:
			_base_age += 1
		if one_job:
			return             # (the look round is due as before: next time)
	if not _view_later.is_empty():
		# (fog_spread) the look at the screen put off from the last frame, done now instead of a slice
		var a := _view_later
		_view_later = PackedInt32Array()
		update_view(a[0], a[1], a[2], a[3])
		return
	if _base_i >= 0 and (_pass_i < 0 or _base_turn):
		# (fog_spread) the map picture being made afresh: the next slice of it (taking turns with the
		# look round when both are under way)
		_base_turn = false
		_slice_frame = Engine.get_process_frames()
		_run_base()
		return
	_base_turn = true
	if _pass_i >= 0:
		# (fog_spread) a pass already under way: the next slice of it
		_slice_frame = Engine.get_process_frames()
		_pass_age += delta
		_run_pass(SLICE_US if _pass_age < 0.25 else SLICE_US * 4)
		return
	if _t < 0.25:
		return
	_t = 0.0
	take_aside(true)
	if _nv != null and _native_pass():
		_slice_frame = Engine.get_process_frames()
		return
	_start_pass(bool(Settings.get_v("fog_spread")))
	_slice_frame = Engine.get_process_frames()
	_run_pass(-1 if not _spread else SLICE_US)


## One look round at everything of ours: which coarse cells are in sight (seen) and which tiles are
## newly explored. Without fog_spread it is done whole in one go; with it, a slice of about SLICE_US
## per frame, going through the list of things as it was when it began (copied: without multi_core
## it changes in place as the game steps), each looked up as it stands at its turn, and the cells in
## sight only swapped in when it is all done.
const SLICE_US := 500
var _spread := false
var _pass_i := -1           # where the pass under way has got to (-1: none)
var _pass_age := 0.0
var _pass_ids: Array = []
var _pass_seen: PackedByteArray
var _slice_frame := -1      # the frame the last slice was done in
var _view_later := PackedInt32Array()   # update_view put off to the next frame (x0, y0, x1, y1)
var _friends := {}
var _marked := {}           # (a crowd in one place lights the same cells: each block of cells is marked once)
var _sight := {}            # unit type -> how far it sees right now (the same for every one of a kind)
var _bsight := {}           # finished building type -> [how far it sees, its size]


func _start_pass(spread: bool) -> void:
	_spread = spread
	_pass_i = 0
	_pass_age = 0.0
	_friends = {}
	for p in sim.players:
		if is_friend(p.slot):
			_friends[p.slot] = true
	_marked = {}
	_sight = {}
	_bsight = {}
	if spread:
		_pass_ids = sim.active.duplicate()     # (without multi_core the list changes in place as the game steps)
		_pass_seen = PackedByteArray()
		_pass_seen.resize(cells * cells)
	else:
		_pass_ids = sim.active
		seen.fill(0)


## Go on with the pass for about `budget` microseconds (-1: to the end).
func _run_pass(budget: int) -> void:
	var t0 := Time.get_ticks_usec()
	var n := sim.N
	# (the tables as they are now, not as they were when the pass began: with multi_core, holding on to
	# an old copy's tables means letting go of thousands of entities here later, a pause of many ms)
	var ents: Dictionary = sim.ents
	var ids := _pass_ids
	var friends := _friends
	var marked := _marked
	var sight := _sight
	var bsight := _bsight
	var sn: PackedByteArray = _pass_seen if _spread else seen
	var m: int = Sim.M
	var cl := cells
	var i := _pass_i
	var cnt := ids.size()
	while i < cnt:
		if budget >= 0 and (i & 15) == 0 and i > _pass_i and Time.get_ticks_usec() - t0 > budget:
			break
		var id = ids[i]
		i += 1
		var e = ents.get(id)
		if e == null or not friends.has(e["owner"]):
			continue
		var r := 0
		var tx := 0
		var ty := 0
		if e["k"] == "u":
			var rr = sight.get(e["type"])
			if rr == null:
				rr = sight_of(e)
				sight[e["type"]] = rr
			r = rr
			if r <= 0:
				continue
			tx = int(e["x"]) / m
			ty = int(e["y"]) / m
		else:
			var bs = bsight.get(e["type"]) if e["done"] else null
			if bs == null:
				bs = [sight_of(e), sim.size_of(e)]
				if e["done"]:
					bsight[e["type"]] = bs
			r = bs[0]
			if r <= 0:
				continue
			var half: int = bs[1] / 2
			tx = e["tx"] + half
			ty = e["ty"] + half
		# what's in sight right now (coarse)
		var c0x := clampi((tx - r) / CELL, 0, cl - 1)
		var c0y := clampi((ty - r) / CELL, 0, cl - 1)
		var c1x := clampi((tx + r) / CELL, 0, cl - 1)
		var c1y := clampi((ty + r) / CELL, 0, cl - 1)
		var mk := (c0x << 36) | (c0y << 24) | (c1x << 12) | c1y
		if not marked.has(mk):
			marked[mk] = true
			for cy in range(c0y, c1y + 1):
				for cx in range(c0x, c1x + 1):
					sn[cy * cl + cx] = 1
		# explore: only when it has moved to a new tile (or got further sight)
		var key := Vector3i(tx, ty, r)
		if _last_tile.get(id) == key:
			continue
		_last_tile[id] = key
		# walking through ground that's already all uncovered: nothing to do
		var left := 0
		for cy in range(c0y, c1y + 1):
			for cx in range(c0x, c1x + 1):
				left += cell_left[cy * cl + cx]
		if left == 0:
			continue
		var r2 := r * r
		for dy in range(-r, r + 1):
			var y := ty + dy
			if y < 0 or y >= n:
				continue
			for dx in range(-r, r + 1):
				var x := tx + dx
				if x < 0 or x >= n or dx * dx + dy * dy > r2:
					continue
				var j := y * n + x
				if explored[j] == 0:
					explored[j] = 1
					if vis[j] == 0:
						fog_bytes[j * 2 + 1] = DIM
						_main_dirty = true
					cell_left[(y / CELL) * cl + x / CELL] -= 1
					var p := _px(x, y)
					fog_img.set_pixel(p.x, p.y, Color(0, 0, 0, 0))
					fog_img.set_pixel(p.x + 1, p.y, Color(0, 0, 0, 0))
					_fog_dirty = true
	if _spread:
		_pass_seen = sn
	else:
		seen = sn
	if i < cnt:
		_pass_i = i
		return
	# the pass is done
	_pass_i = -1
	_pass_ids = []
	if _spread:
		seen = _pass_seen
		_pass_seen = PackedByteArray()
	if _fog_dirty:
		_fog_dirty = false
		fog_tex.update(fog_img)



func is_explored(x: int, y: int) -> bool:
	if reveal_all:
		return true
	return sim.inb(x, y) and explored[y * sim.N + x] == 1


## In sight right now (by the 4x4 cell)?
func in_sight(x: int, y: int) -> bool:
	if reveal_all:
		return true
	if not sim.inb(x, y):
		return false
	return seen[(y / CELL) * cells + x / CELL] == 1


func explored_fraction() -> float:
	var c := 0
	for v in explored:
		c += v
	return float(c) / explored.size()


## What's in sight right now, tile by tile, over the part of the map on screen (x0..x1, y0..y1):
## clears the fog there and dims what fell out of sight. Called a few times a second.
func update_view(x0: int, y0: int, x1: int, y1: int) -> void:
	var n := sim.N
	x0 = clampi(x0, 0, n - 1)
	y0 = clampi(y0, 0, n - 1)
	x1 = clampi(x1, 0, n - 1)
	y1 = clampi(y1, 0, n - 1)
	var friends := {}
	for p in sim.players:
		if is_friend(p.slot):
			friends[p.slot] = true
	# (fog_spread) a slice of the look round was done this frame and the view is where it was: this is
	# only the regular refresh, so it waits for the next frame (the two never land in the same one)
	if _spread and _slice_frame == Engine.get_process_frames() and vis_rect == Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1):
		_view_later = PackedInt32Array([x0, y0, x1, y1])
		return
	_view_later = PackedInt32Array()
	take_aside(true)
	if _nv != null and _native_view(Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)):
		return
	# everything of ours that could see into this part of the map
	var srcs := {}
	var reach := 16
	var cs := Sim.CELL
	var m: int = Sim.M
	var ents: Dictionary = sim.ents
	var grid: Dictionary = sim._grid
	var sight := {}       # unit type -> how far it sees right now
	for gy in range((y0 - reach) / cs - 1, (y1 + reach) / cs + 2):
		for gx in range((x0 - reach) / cs - 1, (x1 + reach) / cs + 2):
			var ids = grid.get(Vector2i(gx, gy))
			if ids == null:
				continue
			for id in ids:
				var e = ents.get(id)
				if e != null and friends.has(e["owner"]):
					var r = sight.get(e["type"]) if e["k"] == "u" else null
					if r == null:
						r = sight_of(e)
						if e["k"] == "u":
							sight[e["type"]] = r
					srcs[Vector3i(int(e["x"]) / m, int(e["y"]) / m, r)] = true
	var bsight := {}      # finished building type -> [how far it sees, its size]
	for slot in friends:
		for id in sim.buildings_of(slot):
			var b: Dictionary = ents[id]
			var bs = bsight.get(b["type"]) if b["done"] else null
			if bs == null:
				bs = [sight_of(b), sim.size_of(b)]
				if b["done"]:
					bsight[b["type"]] = bs
			var half: int = bs[1] / 2
			srcs[Vector3i(b["tx"] + half, b["ty"] + half, bs[0])] = true
	# nothing of ours moved (or changed how far it sees) and the view is where it was: the same as last
	# time, so no redrawing the fog and no new picture for the graphics card
	var rect := Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)
	var sig := hash([rect, srcs.keys()])
	if sig == _view_sig and rect == vis_rect:
		flush_main()      # (newly explored ground may still need showing)
		return
	_view_sig = sig
	for i in _vis_list:
		vis[i] = 0
		fog_bytes[i * 2 + 1] = DIM if explored[i] == 1 else FOG_A
	_vis_list = PackedInt32Array()
	vis_rect = rect
	# Each circle in sight is one span per row. A crowd's circles overlap many times over, so rather
	# than filling every span tile by tile, each row keeps (for every tile a span starts on) the
	# furthest that any span starting there reaches, and one sweep along the row then lights each
	# tile once.
	var w := rect.size.x
	var h := rect.size.y
	var ends := _ends
	var row_lo := _row_lo
	var row_hi := _row_hi
	_ends = PackedInt32Array()      # (so that the local ones are not shared, and are not copied on writing)
	_row_lo = PackedInt32Array()
	_row_hi = PackedInt32Array()
	ends.resize(w * h)
	ends.fill(-1)
	row_lo.resize(h)
	row_hi.resize(h)
	row_lo.fill(w)
	row_hi.fill(-1)
	for k in srcs:
		var r: int = k.z
		if r <= 0 or k.x + r < x0 or k.x - r > x1 or k.y + r < y0 or k.y - r > y1:
			continue
		var hs = _halves.get(r)
		if hs == null:
			hs = PackedInt32Array()
			for dy in r + 1:
				hs.append(sim.isqrt(r * r - dy * dy))     # each row of the circle, as one span
			_halves[r] = hs
		var kx: int = k.x
		var ky: int = k.y
		for y in range(maxi(ky - r, y0), mini(ky + r, y1) + 1):
			var half: int = hs[absi(y - ky)]
			var a: int = maxi(kx - half, x0) - x0
			var z: int = mini(kx + half, x1) - x0
			if a > z:
				continue
			var ry: int = y - y0
			var j: int = ry * w + a
			if ends[j] < z:
				ends[j] = z
			if a < row_lo[ry]:
				row_lo[ry] = a
			if z > row_hi[ry]:
				row_hi[ry] = z
	var lst := PackedInt32Array()
	for ry in h:
		var hi: int = row_hi[ry]
		if hi < 0:
			continue
		var base: int = ry * w
		var tile: int = (ry + y0) * n + x0
		var cur := -1
		for xx in range(row_lo[ry], hi + 1):
			var en: int = ends[base + xx]
			if en > cur:
				cur = en
			if xx <= cur:
				var i := tile + xx
				vis[i] = 1
				lst.append(i)
				fog_bytes[i * 2 + 1] = 0
	_ends = ends
	_row_lo = row_lo
	_row_hi = row_hi
	_vis_list = lst
	_main_dirty = true
	flush_main()


var _halves := {}                   # sight radius -> half the width of each row of its circle
var _ends := PackedInt32Array()     # (update_view's scratch rows)
var _row_lo := PackedInt32Array()
var _row_hi := PackedInt32Array()


func flush_main() -> void:
	if not _main_dirty:
		return
	_main_dirty = false
	fog_main_img.set_data(sim.N, sim.N, false, Image.FORMAT_LA8, fog_bytes)
	fog_main_tex.update(fog_main_img)


## In sight right now, by the tile where we have that (on screen), else by the coarse cell.
func visible_tile(x: int, y: int) -> bool:
	if reveal_all:
		return true
	if not sim.inb(x, y):
		return false
	if vis_rect.has_point(Vector2i(x, y)):
		return vis[y * sim.N + x] == 1
	return seen[(y / CELL) * cells + x / CELL] == 1


## Would an enemy unit standing here show? Anywhere explored with the lobby's "explored stays
## visible" fog, else only while something of yours can see it.
func unit_shown(x: int, y: int) -> bool:
	if keep_units:
		return is_explored(x, y)
	return visible_tile(x, y)


## Can I see this unit/building now? Mine and my allies' always; others only in sight.
func can_see(e: Dictionary) -> bool:
	if reveal_all or e.is_empty():
		return true
	if e["k"] == "r" or is_friend(e["owner"]):
		return true
	if e["k"] == "u":
		var t: Vector2i = sim.tile_of(e)
		return unit_shown(t.x, t.y)
	# buildings: once you've seen where they stand
	return building_known(e)


## Have I seen any of where this building stands (its corners or middle)?
func building_known(e: Dictionary) -> bool:
	if reveal_all:
		return true
	var n := sim.size_of(e) - 1
	return is_explored(e["tx"] + n / 2, e["ty"] + n / 2) or is_explored(e["tx"], e["ty"]) or is_explored(e["tx"] + n, e["ty"]) \
		or is_explored(e["tx"], e["ty"] + n) or is_explored(e["tx"] + n, e["ty"] + n)
