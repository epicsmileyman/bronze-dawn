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
const FOG_A := 250        # how thick it is over unexplored ground (255 = solid)
var vis: PackedByteArray          # per tile: in sight right now (worked out for the part of the map on screen)
var vis_rect := Rect2i()           # the tiles vis covers (last update)
var _vis_list := PackedInt32Array()
var fog_bytes: PackedByteArray     # LA8: black, alpha
var fog_main_img: Image
var fog_main_tex: ImageTexture
var _main_dirty := true
var _view_sig := 0        # what update_view last worked from (to skip it when nothing changed)


var _tint: Callable


func _init(s: Sim, my_slot: int, grass_tint: Callable) -> void:
	sim = s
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
func _refresh_base(full := true) -> void:
	if not full:
		for id in _base_px.keys():
			if not sim.ents.has(id):
				var q: Vector2i = _base_px[id]
				base_img.set_pixel(q.x, q.y, terrain_img.get_pixel(q.x, q.y))
				base_img.set_pixel(q.x + 1, q.y, terrain_img.get_pixel(q.x + 1, q.y))
				_base_px.erase(id)
		base_tex.update(base_img)
		return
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


func update(delta: float) -> void:
	_t += delta
	_base_t += delta
	if _base_t > 3.0:
		_base_t = 0.0
		# only when a tree, bush, rock or herd has gone (or appeared): the map has thousands of them
		var rn := sim.order.size() - sim.active.size()
		if rn > _base_n or _base_age >= 10 or _base_px.is_empty():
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
	if _t < 0.25:
		return
	_t = 0.0
	seen.fill(0)
	var n := sim.N
	var friends := {}
	for p in sim.players:
		if is_friend(p.slot):
			friends[p.slot] = true
	var marked := {}      # (a crowd in one place lights the same cells: each block of cells is marked once)
	var sight := {}       # unit type -> how far it sees right now (the same for every one of a kind)
	var ents: Dictionary = sim.ents
	var m: int = Sim.M
	for id in sim.active:
		var e: Dictionary = ents[id]
		if not friends.has(e["owner"]):
			continue
		var r := 0
		var t: Vector2i
		if e["k"] == "u":
			var rr = sight.get(e["type"])
			if rr == null:
				rr = sight_of(e)
				sight[e["type"]] = rr
			r = rr
			if r <= 0:
				continue
			t = Vector2i(e["x"] / m, e["y"] / m)
		else:
			r = sight_of(e)
			if r <= 0:
				continue
			t = Vector2i(e["tx"] + sim.size_of(e) / 2, e["ty"] + sim.size_of(e) / 2)
		# what's in sight right now (coarse)
		var c0 := Vector2i(clampi((t.x - r) / CELL, 0, cells - 1), clampi((t.y - r) / CELL, 0, cells - 1))
		var c1 := Vector2i(clampi((t.x + r) / CELL, 0, cells - 1), clampi((t.y + r) / CELL, 0, cells - 1))
		var mk := (c0.x << 36) | (c0.y << 24) | (c1.x << 12) | c1.y
		if not marked.has(mk):
			marked[mk] = true
			for cy in range(c0.y, c1.y + 1):
				for cx in range(c0.x, c1.x + 1):
					seen[cy * cells + cx] = 1
		# explore: only when it has moved to a new tile (or got further sight)
		var key := Vector3i(t.x, t.y, r)
		if _last_tile.get(id) == key:
			continue
		_last_tile[id] = key
		# walking through ground that's already all uncovered: nothing to do
		var left := 0
		for cy in range(c0.y, c1.y + 1):
			for cx in range(c0.x, c1.x + 1):
				left += cell_left[cy * cells + cx]
		if left == 0:
			continue
		var r2 := r * r
		for dy in range(-r, r + 1):
			var y := t.y + dy
			if y < 0 or y >= n:
				continue
			for dx in range(-r, r + 1):
				var x := t.x + dx
				if x < 0 or x >= n or dx * dx + dy * dy > r2:
					continue
				var i := y * n + x
				if explored[i] == 0:
					explored[i] = 1
					if vis[i] == 0:
						fog_bytes[i * 2 + 1] = DIM
						_main_dirty = true
					cell_left[(y / CELL) * cells + x / CELL] -= 1
					var p := _px(x, y)
					fog_img.set_pixel(p.x, p.y, Color(0, 0, 0, 0))
					fog_img.set_pixel(p.x + 1, p.y, Color(0, 0, 0, 0))
					_fog_dirty = true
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
	# everything of ours that could see into this part of the map
	var srcs := {}
	var reach := 16
	var cs := Sim.CELL
	for gy in range((y0 - reach) / cs - 1, (y1 + reach) / cs + 2):
		for gx in range((x0 - reach) / cs - 1, (x1 + reach) / cs + 2):
			for id in sim._grid.get(Vector2i(gx, gy), []):
				var e = sim.ents.get(id)
				if e != null and friends.has(e["owner"]):
					var t: Vector2i = sim.tile_of(e)
					srcs[Vector3i(t.x, t.y, sight_of(e))] = true
	for slot in friends:
		for id in sim.buildings_of(slot):
			var b: Dictionary = sim.ents[id]
			var m := sim.size_of(b)
			srcs[Vector3i(b["tx"] + m / 2, b["ty"] + m / 2, sight_of(b))] = true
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
	for k in srcs:
		var r: int = k.z
		if r <= 0 or k.x + r < x0 or k.x - r > x1 or k.y + r < y0 or k.y - r > y1:
			continue
		var r2 := r * r
		for y in range(maxi(k.y - r, y0), mini(k.y + r, y1) + 1):
			var dy: int = y - k.y
			var half: int = sim.isqrt(r2 - dy * dy)      # this row of the circle, as one span
			var row := y * n
			for i in range(row + maxi(k.x - half, x0), row + mini(k.x + half, x1) + 1):
				if vis[i] == 0:
					vis[i] = 1
					_vis_list.append(i)
					fog_bytes[i * 2 + 1] = 0
	_main_dirty = true
	flush_main()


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
