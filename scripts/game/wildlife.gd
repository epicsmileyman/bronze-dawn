extends Node2D
## The small life of each map type, only for looks: river - herons, ducks, dragonflies; desert - lizards, a vulture
## sailing round, a dust devil now and then, blown sand; plains - swallows, butterflies, gusts of wind running over
## the grass; lakes - ducks, frogs, dragonflies, mist over the water; mountains - an eagle, marmots at their burrows,
## the shadows of clouds. Nothing here can be clicked, hunted or fought: it is not in the game's rules at all.
##   - Reads the game (g.sim, with multi-core the copy for drawing), never writes to it, and has random numbers of its own.
##   - A few times a second it looks for places for what is missing (LOOK_S), only in view and in sight; what walks or
##     swims shies away from the units on screen, a couple of animals looking round each frame in turn.
##   - None with Effects off or Scenery off, few on Low (LIMIT), none zoomed far out (the game's _lod, FAR), in winter no
##     insects, frogs, lizards, marmots or swallows.
##   - Two layers: this node lies over the ground and the scenery and under everything standing; _sky (what flies, and
##     the clouds' shadows) goes over all that and under the fog.
## Pictures: tools/art/gen_wildlife.py. What a frame costs: perf_us["wildlife"]. Test: tests/suite/wildlife_qa.

# (from VULTURE on: not taken away where it can't be seen, only not drawn there)
enum { DUCK, HERON, DRAGONFLY, BUTTERFLY, FROG, LIZARD, MARMOT, VULTURE, EAGLE, SWALLOW, DEVIL, SAND, GUST, MIST, CLOUD }

const LIMIT := [0, 8, 18, 25]              # things at a time, per "Effects" setting
const SHARE := [0.0, 0.34, 0.75, 1.0]      # ...and how much of each kind's number below
const FAR := 0.75                          # zoomed out further than this: none
const LOOK_S := 0.15
const SHY := 2.6                           # tiles: a unit this near and an animal is off
const WIND := Vector2(0.97, -0.24)         # (tiles) which way the wind blows
## Per map: [kind, how many at most, how many come together, seconds between two comings].
const MAPS := {
	"river": [[HERON, 3, 1, 0.0], [DUCK, 6, 3, 0.0], [DRAGONFLY, 5, 1, 0.0], [BUTTERFLY, 4, 1, 0.0]],
	"desert": [[LIZARD, 6, 1, 0.0], [VULTURE, 1, 1, 14.0], [DEVIL, 1, 1, 16.0], [SAND, 7, 1, 0.35], [DRAGONFLY, 2, 1, 0.0]],
	"plains": [[BUTTERFLY, 8, 1, 0.0], [SWALLOW, 5, 4, 9.0], [GUST, 12, 6, 4.0]],
	"lakes": [[DUCK, 8, 4, 0.0], [FROG, 6, 1, 0.0], [DRAGONFLY, 5, 1, 0.0], [MIST, 4, 1, 1.5], [HERON, 1, 1, 0.0], [BUTTERFLY, 3, 1, 0.0]],
	"mountains": [[CLOUD, 2, 1, 6.0], [EAGLE, 1, 1, 14.0], [MARMOT, 6, 1, 0.0], [DUCK, 3, 3, 0.0], [BUTTERFLY, 4, 1, 0.0]],
}
const NOT_IN_WINTER := [DRAGONFLY, BUTTERFLY, FROG, LIZARD, MARMOT, SWALLOW]

const STILL := [-1, 2, -1, -1, 0, 0, 1]        # DUCK to MARMOT: up to which "st" it doesn't move from its place

enum { LAND, BANK, SHORE, DEEP }           # places: dry tiles; dry by the water; the water's edge; open water


class Thing:
	var k := 0
	var p := Vector2.ZERO         # where (tiles)
	var c := Vector2.ZERO         # what it keeps to: the middle of its circles, its burrow, its place among the others
	var to := Vector2.INF         # dragonflies: where it darts to
	var a := 0.0                  # heading (radians, in tiles)
	var h := 0.0                  # how high (px)
	var st := 0                   # what it is doing (per kind)
	var t := 0.0                  # ...for how much longer (s)
	var age := 0.0
	var life := 1e9
	var f := 1.0                  # faces right (1) or left (-1) on screen
	var al := 0.0                 # how much of it shows (0..1)
	var look := 0                 # which of its pictures, and what sets it apart from its like
	var tile := -1                # the tile it was last on
	var shown := true             # that tile is in sight (and the right ground, for what lies on it)
	var lead: Thing = null        # ducks: who it swims after


var game
var things: Array[Thing] = []
var rng := RandomNumberGenerator.new()
var off := false                  # (tests that compare pictures)
var _sky: Node2D
var _tex: Texture2D
var _pics: Array = []             # name's place in NAMES -> [Rect2, ...]
var _cells := {}                  # 8 x 8 tiles -> its tiles per kind of place
var _due := {}                    # kind -> not before (s)
var _rings: Array = []            # [where (tiles), age]
var _now := 0.0
var _look_t := 0.0
var _turn := 0
var _was_empty := true
var _wait := 0.0                  # time not yet told of
var _drawn_at := INF              # the view's angle at the last drawing

const NAMES := ["heron", "heron_fly", "duck", "hen", "duckling", "duck_fly", "frog", "lizard", "marmot", "marmot_run", "dragonfly",
	"butterfly_0", "butterfly_1", "butterfly_2", "butterfly_3", "burrow", "vulture", "eagle", "swallow", "swallow_in",
	"ring", "wake", "cloud", "mist", "gust", "sand", "devil"]
enum { P_HERON, P_HERON_FLY, P_DUCK, P_HEN, P_DUCKLING, P_DUCK_FLY, P_FROG, P_LIZARD, P_MARMOT, P_MARMOT_RUN, P_DRAGONFLY,
	P_BUTTERFLY, _B1, _B2, _B3, P_BURROW, P_VULTURE, P_EAGLE, P_SWALLOW, P_SWALLOW_IN,
	P_RING, P_WAKE, P_CLOUD, P_MIST, P_GUST, P_SAND, P_DEVIL }


func setup(g) -> void:
	game = g
	show_behind_parent = true
	rng.seed = hash([g.sim.map_seed, "wildlife"])
	_sky = Node2D.new()
	g.add_child(_sky)
	_sky.draw.connect(_draw_sky)
	_tex = load("res://mods/core/sprites/wildlife.png")
	var f := FileAccess.open("res://mods/core/sprites/wildlife.json", FileAccess.READ)
	if _tex == null or f == null:
		return
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	for n in NAMES:
		_pics.append(data[n].map(func(r): return Rect2(r[0], r[1], r[2], r[3])))


## How many there may be now: 0 = none at all.
func limit() -> int:
	if off or _pics.is_empty() or game.sim == null or game.warming or game._lod or game.zoom_level < FAR or not Settings.get_v("scenery"):
		return 0
	return LIMIT[clampi(int(Settings.get_v("fx_quality")), 0, 3)]


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var most := limit()
	if most == 0:
		if not _was_empty:
			_was_empty = true
			things.clear()
			_rings.clear()
			queue_redraw()
			_sky.queue_redraw()
		return
	_was_empty = false
	# (some 30 times a second will do for things this small: every other frame at 60 a second, one in four at 120. Not
	# while the view turns, or they would lag behind the land)
	_wait += delta
	if _wait < 0.03 and game.view_angle == _drawn_at:
		return
	_drawn_at = game.view_angle
	var dt := minf(_wait, 0.1)
	_wait = 0.0
	_now += dt
	_look_t -= dt
	var view: Rect2 = game._view_rect()
	if _look_t <= 0.0 and dt > 0.0:
		_look_t = LOOK_S
		_look(view, most)
	# in turn: is it still in view and in sight, is somebody coming near?
	for i in mini(2, things.size()):
		_turn = (_turn + 1) % things.size()
		_check(things[_turn], view)
	_move(dt)
	queue_redraw()
	_sky.queue_redraw()
	game._perf("wildlife", t0)


# ================================================================ coming and going


func _look(view: Rect2, most: int) -> void:
	# (the cached scenery's layers come later than this one, and it lies over them)
	for l in [game._road_layer, game._static_layer]:
		if l != null and get_index() < l.get_index():
			game.move_child(self, l.get_index())
	var fx := clampi(int(Settings.get_v("fx_quality")), 0, 3)
	while things.size() > most:            # (the setting was turned down)
		things.pop_back()
	var sim: Sim = game.sim
	var sn := sim.season() if sim.season_ticks > 0 else "summer"
	var have := {}
	for th in things:
		have[th.k] = have.get(th.k, 0) + 1
		if sn == "winter" and th.k in NOT_IN_WINTER:
			th.life = minf(th.life, th.age)
	var room := most - things.size()
	var come := 0
	for row in MAPS.get(sim.map_type, MAPS["river"]):
		var k: int = row[0]
		if room <= 0 or come >= 2:
			return
		if (sn == "winter" and k in NOT_IN_WINTER) or (sn == "autumn" and k == BUTTERFLY) or _now < _due.get(k, 0.0):
			continue
		var want := ceili(row[1] * SHARE[fx]) - int(have.get(k, 0))
		if want <= 0 or (row[2] > 1 and int(have.get(k, 0)) > 0 and want < row[2] and fx == 3):
			continue
		var n := _come(k, mini(mini(want, row[2]), room), view)
		if n > 0:
			come += 1
			room -= n
			if row[3] > 0.0:
				_due[k] = _now + row[3] * rng.randf_range(0.7, 1.4)


## n of a kind come (fewer, or none, when there is no place for them). Returns how many.
func _come(k: int, n: int, view: Rect2) -> int:
	match k:
		VULTURE, EAGLE, SWALLOW:
			# from beyond the edge of the screen, to circle about somewhere near the middle
			var mid: Vector2 = game.world_to_tile(view.get_center() + Vector2(rng.randf_range(-0.25, 0.25) * view.size.x, rng.randf_range(-0.2, 0.3) * view.size.y))
			var from: Vector2 = game.world_to_tile(view.get_center() + Vector2.from_angle(rng.randf() * TAU) * view.size.length() * 0.52)
			for i in n:
				var b := _new(k, from + Vector2(rng.randf_range(-1.2, 1.2), rng.randf_range(-1.2, 1.2)) * (1.0 if i > 0 else 0.0))
				b.c = mid + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * (1.5 if k == SWALLOW else 0.0)
				b.a = (b.c - b.p).angle()
				b.life = rng.randf_range(9.0, 15.0) if k == SWALLOW else rng.randf_range(35.0, 60.0)
				b.f = 1.0 if rng.randf() < 0.5 else -1.0          # (which way round it circles)
				b.h = 20.0 if k == SWALLOW else 92.0
				b.al = 1.0
			return n
		GUST:
			var at := _place(LAND, view.grow(-60), 0)
			if at.x < 0:
				return 0
			var side := WIND.orthogonal()
			for i in n:
				var s := i - (n - 1) * 0.5
				var g := _new(k, at + side * s * 1.35 - WIND * (s * s * 0.16 + rng.randf() * 0.5))
				g.life = rng.randf_range(4.5, 6.0)
				g.age = -absf(s) * 0.12
				g.look = i % 2
			return n
		CLOUD:
			var at: Vector2 = game.world_to_tile(view.position + Vector2(rng.randf(), rng.randf()) * view.size)
			for th in things:
				if th.k == CLOUD and th.p.distance_to(at) < 9.0:
					return 0
			_new(k, at).look = rng.randi() % 2
			return 1
		SAND, DEVIL:
			var at := _place(LAND, view.grow(-20), 1)
			if at.x < 0:
				return 0
			var d := _new(k, at)
			d.life = rng.randf_range(2.2, 3.6) if k == SAND else rng.randf_range(8.0, 13.0)
			d.a = rng.randf() * TAU
			return 1
		MIST:
			var at := _place(DEEP, view, -1)
			if at.x < 0 or not _open_water(at):
				return 0
			for th in things:
				if th.k == MIST and th.p.distance_squared_to(at) < 12.0:
					return 0
			var m := _new(k, at)
			m.life = rng.randf_range(14.0, 24.0)
			m.look = rng.randi() % 2
			return 1
	var where: int = {DUCK: DEEP, HERON: SHORE, DRAGONFLY: SHORE, FROG: BANK}.get(k, LAND)
	var on: int = {BUTTERFLY: 0, MARMOT: 0}.get(k, -1)
	var at := _place(where, view.grow(-30), on)
	if at.x < 0 or _unit_near(at, SHY + 0.6) != Vector2.INF:
		return 0
	if k == HERON or k == LIZARD or k == MARMOT:
		for th in things:              # (not two side by side)
			if th.k == k and th.p.distance_squared_to(at) < 9.0:
				return 0
	var first: Thing = null
	var little := k == DUCK and n >= 3 and rng.randf() < 0.4      # (a duck and her ducklings)
	for i in n:
		var th := _new(k, at)
		th.a = rng.randf() * TAU
		th.f = 1.0 if rng.randf() < 0.5 else -1.0
		th.look = rng.randi() % 4
		th.t = rng.randf_range(0.3, 2.5)
		match k:
			DUCK:
				th.look = (1 if i == 0 else 2) if little else (0 if i % 2 == 0 else 1)
				if first == null:
					first = th
				else:
					th.lead = first
					th.c = Vector2(-0.42 * i, 0.1 * (i % 2)) if little else Vector2(-0.45 * i, 0.55 * (1 if i % 2 else -1))
					th.p = at + th.c.rotated(first.a)
					if not _wet(th.p):
						th.p = at
			HERON, FROG:
				th.p = at + _shoreward(at, k == HERON) * (0.44 if k == HERON else 0.3)
			MARMOT, DRAGONFLY, BUTTERFLY:
				th.c = th.p
				th.life = 1e9 if k == MARMOT else rng.randf_range(16.0, 30.0)
	return n


func _new(k: int, p: Vector2) -> Thing:
	var th := Thing.new()
	th.k = k
	th.p = p
	things.append(th)
	return th


## A free spot of this kind in view and in sight, or (-1, -1). on: the ground it must be (0 grass, 1 sand), -1 any.
func _place(where: int, view: Rect2, on: int) -> Vector2:
	if view.size.x <= 0.0 or view.size.y <= 0.0:      # (a window too small to come into view in)
		return Vector2(-1, -1)
	var sim: Sim = game.sim
	for i in 5:
		var q: Vector2 = game.world_to_tile(view.position + Vector2(rng.randf(), rng.randf()) * view.size)
		var x := floori(q.x)
		var y := floori(q.y)
		if not sim.inb(x, y):
			continue
		if where != LAND:
			var l: PackedInt32Array = _cell(x >> 3, y >> 3)[where]
			if l.is_empty():
				continue
			var j := l[rng.randi() % l.size()]
			x = j % sim.N
			y = j / sim.N
			q = Vector2(x + 0.5, y + 0.5)
			if not view.has_point(game.iso(q.x, q.y)):
				continue
		var t: int = sim.terrain[y * sim.N + x]
		if sim.occ[y * sim.N + x] != 0 or (where == LAND and t == 3) or (on >= 0 and t != on) or sim.roads.has(y * sim.N + x):
			continue
		if game.vision != null and not game.vision.visible_tile(x, y):
			continue
		return q
	return Vector2(-1, -1)


## The tiles of a bucket of 8 x 8 by kind of place, worked out once (the land and the water never change).
func _cell(cx: int, cy: int) -> Array:
	var key := cy * 4096 + cx
	var c = _cells.get(key)
	if c != null:
		return c
	var sim: Sim = game.sim
	var n := sim.N
	var bank := PackedInt32Array()
	var shore := PackedInt32Array()
	var deep := PackedInt32Array()
	for y in range(maxi(1, cy * 8), mini(n - 1, cy * 8 + 8)):
		for x in range(maxi(1, cx * 8), mini(n - 1, cx * 8 + 8)):
			var i := y * n + x
			var w := int(sim.terrain[i - 1] == 3) + int(sim.terrain[i + 1] == 3) + int(sim.terrain[i - n] == 3) + int(sim.terrain[i + n] == 3)
			if sim.terrain[i] == 3:
				if w == 4:
					deep.append(i)
				elif w == 3:
					shore.append(i)
			elif w == 1:
				bank.append(i)
	c = [null, bank, shore, deep]
	_cells[key] = c
	return c


func _wet(p: Vector2) -> bool:
	var sim: Sim = game.sim
	var x := floori(p.x)
	var y := floori(p.y)
	return x >= 0 and y >= 0 and x < sim.N and y < sim.N and sim.terrain[y * sim.N + x] == 3 and sim.occ[y * sim.N + x] == 0


## Water all along a strip of mist lying here (it is long on the screen, whichever way the view is turned)?
func _open_water(p: Vector2) -> bool:
	var at: Vector2 = game.iso(p.x, p.y)
	for d in [Vector2(-150, 0), Vector2(150, 0), Vector2(-75, 0), Vector2(75, 0), Vector2(0, -24), Vector2(0, 24)]:
		if not _wet(game.world_to_tile(at + d)):
			return false
	return true


func _dry(p: Vector2) -> bool:
	var sim: Sim = game.sim
	var x := floori(p.x)
	var y := floori(p.y)
	return x >= 0 and y >= 0 and x < sim.N and y < sim.N and sim.terrain[y * sim.N + x] != 3 and sim.occ[y * sim.N + x] == 0


## From the middle of this tile, the way to the land (or the water) next to it.
func _shoreward(p: Vector2, to_land: bool) -> Vector2:
	var sim: Sim = game.sim
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var q: Vector2 = p + d
		if sim.inb(floori(q.x), floori(q.y)) and (sim.terrain[floori(q.y) * sim.N + floori(q.x)] != 3) == to_land:
			return d
	return Vector2.ZERO


## The nearest thing to run from within r tiles (INF: none): any unit the player can see.
func _unit_near(p: Vector2, r: float) -> Vector2:
	var sim: Sim = game.sim
	var best := Vector2.INF
	var d2 := r * r
	var m := float(Sim.M)
	for gy in range(floori((p.y - r) / Sim.CELL), floori((p.y + r) / Sim.CELL) + 1):
		for gx in range(floori((p.x - r) / Sim.CELL), floori((p.x + r) / Sim.CELL) + 1):
			var l = sim._grid.get(Vector2i(gx, gy))
			if l == null:
				continue
			var n := 0
			for id in l:
				n += 1
				if n > 30:                  # (a crowd: no need to know who is nearest)
					break
				var e = sim.ents.get(id)
				if e == null:
					continue
				var q := Vector2(e["x"] / m, e["y"] / m)
				var d := q.distance_squared_to(p)
				if d < d2 and (game.vision == null or game.vision.can_see(e)):
					d2 = d
					best = q
	return best


## One thing looks round: gone when out of view, out of sight or built over; off when a unit comes near.
func _check(th: Thing, view: Rect2) -> void:
	var at: Vector2 = game.iso(th.p.x, th.p.y)
	var big := th.k == CLOUD or th.k == MIST
	if not view.grow(330.0 if big else (480.0 if th.k >= VULTURE and th.k <= SWALLOW and th.age < 12.0 else 140.0)).has_point(at):
		things.erase(th)
		if _due.has(th.k) and th.age < th.life:      # (the player looked elsewhere: there it may come soon)
			_due[th.k] = minf(_due[th.k], _now + rng.randf_range(0.5, 3.0))
		return
	if not _see(th):
		return
	if th.k > MARMOT or th.k == DRAGONFLY or th.k == BUTTERFLY or th.st >= 8:
		return
	var foe := _unit_near(th.p, SHY)
	if foe == Vector2.INF:
		return
	th.a = (th.p - foe).angle()
	th.lead = null
	match th.k:
		DUCK, HERON:
			th.st = 9
			th.t = 0.0
			if th.k == DUCK and th.look == 2:      # (ducklings can't fly: they dive)
				things.erase(th)
				_ring(th.p)
		FROG:
			var d := _shoreward(Vector2(floorf(th.p.x) + 0.5, floorf(th.p.y) + 0.5), false)
			th.st = 9
			th.t = 0.36
			th.c = d * 2.2
		LIZARD:
			th.st = 9
			th.t = 0.75
		MARMOT:
			th.st = 8


## Is what this thing is on in sight (and free)? Takes it away, or hides it, if not. False: it is gone.
func _see(th: Thing) -> bool:
	var sim: Sim = game.sim
	var x := floori(th.p.x)
	var y := floori(th.p.y)
	th.tile = y * sim.N + x
	var ok: bool = sim.inb(x, y) and (game.vision == null or game.vision.visible_tile(x, y))
	if th.k >= VULTURE:
		if ok:
			match th.k:
				SAND, DEVIL: ok = sim.terrain[th.tile] == 1 and sim.occ[th.tile] == 0
				GUST: ok = sim.terrain[th.tile] == 0 and sim.occ[th.tile] == 0
				MIST: ok = _open_water(th.p)
		th.shown = ok
		return true
	if ok and th.st < 8 and th.k != DRAGONFLY and th.k != BUTTERFLY:
		ok = sim.occ[th.tile] == 0
	if not ok:
		things.erase(th)
	return ok


func _ring(p: Vector2) -> void:
	if _rings.size() < 8:
		_rings.append([p, 0.0])


# ================================================================ moving


func _move(dt: float) -> void:
	var cs: float = game._vcos - game._vsin
	var sc: float = game._vcos + game._vsin
	var n: int = game.sim.N
	for i in range(_rings.size() - 1, -1, -1):
		_rings[i][1] += dt
		if _rings[i][1] > 0.9:
			_rings.remove_at(i)
	for i in range(things.size() - 1, -1, -1):
		var th := things[i]
		th.age += dt
		th.t -= dt
		var k := th.k
		if k <= MARMOT and th.t > 0.0 and th.st <= STILL[k] and th.al >= 1.0:
			continue                 # (sits or stands still: nothing to work out)
		var was := th.p
		var fade := 2.5
		var on := 1.0
		if k == GUST:
			if th.age > 0.0:
				th.p += WIND * dt * 2.0
			on = 1.0 if th.age > 0.0 and th.age < th.life - 1.2 else 0.0
			fade = 0.9
		elif k == BUTTERFLY:
			var ph := th.age * 0.9 + th.look
			th.p = th.c + Vector2(sin(ph) + sin(ph * 0.37) * 1.6, cos(ph * 1.27) - cos(ph * 0.31) * 1.2) * 0.45
			th.h = 9.0 + sin(ph * 2.7) * 4.0 + sin(th.age * 9.0) * 1.5
		elif k == DUCK:
			_duck(th, dt)
		elif k == DRAGONFLY:
			if th.t <= 0.0:
				th.t = rng.randf_range(0.4, 1.7)
				var d := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.3, 1.3)
				if (th.p + d).distance_squared_to(th.c) > 4.0:
					d = (th.c - th.p) * 0.8
				th.to = th.p + d
			if th.to != Vector2.INF:
				th.p = th.p.lerp(th.to, 1.0 - exp(-7.0 * dt))
			th.h = 11.0 + sin(th.age * 3.1 + th.look) * 2.0
		elif k == SAND:
			th.p += WIND * dt * 2.9
			on = 1.0 if th.age < th.life - 0.9 else 0.0
			fade = 1.3
		elif k == SWALLOW:
			_sail(th, dt, 4.6 + sin(th.age * 1.7 + th.f) * 0.8, 2.5, 2.1)
			th.h = 19.0 + sin(th.age * 1.9 + i) * 9.0
		elif k == LIZARD:
			if th.st == 0:
				if th.t <= 0.0:
					th.st = 1
					th.t = rng.randf_range(0.15, 0.5)
					th.a += rng.randf_range(-1.1, 1.1)
			else:
				var q := th.p + Vector2.from_angle(th.a) * dt * (4.6 if th.st == 9 else 2.7)
				if _dry(q):
					th.p = q
				else:
					th.a += 2.0
				if th.st == 9:
					on = 1.0 if th.t > 0.2 else 0.0
					fade = 5.0
					if th.t <= 0.0:
						things.remove_at(i)
						continue
				elif th.t <= 0.0:
					th.st = 0
					th.t = rng.randf_range(0.15, 0.4) if rng.randf() < 0.5 else rng.randf_range(1.0, 4.5)
		elif k == FROG:
			if th.st == 0:
				if th.t <= 0.0:
					# a hop along the bank (sometimes only a turn)
					th.st = 1
					th.t = 0.36
					var d := Vector2.from_angle(rng.randf() * TAU) * 1.3
					var q := th.p + d * 0.36
					th.c = d if _dry(q) and _shoreward(Vector2(floorf(q.x) + 0.5, floorf(q.y) + 0.5), false) != Vector2.ZERO else Vector2.ZERO
			else:
				th.p += th.c * dt
				th.h = maxf(0.0, sin(clampf(1.0 - th.t / 0.36, 0.0, 1.0) * PI)) * (8.0 if th.c != Vector2.ZERO else 3.0)
				if th.t <= 0.0:
					th.h = 0.0
					if th.st == 9:
						_ring(th.p)
						things.remove_at(i)
						continue
					th.st = 0
					th.t = rng.randf_range(0.2, 0.5) if rng.randf() < 0.4 else rng.randf_range(1.5, 6.0)
		elif k == MARMOT:
			_marmot(th, dt)
		elif k == HERON:
			if th.st == 9:
				_fly_off(th, dt, 2.6)
			elif th.t <= 0.0:
				# standing, neck down, a stab at the water, or a few steps' rest
				th.st = [1, 0, 0][th.st] if th.st != 1 or rng.randf() < 0.45 else 2
				th.t = [rng.randf_range(2.0, 6.0), rng.randf_range(0.8, 2.6), 0.35][th.st]
				if th.st == 2:
					_ring(th.p - _shoreward(Vector2(floorf(th.p.x) + 0.5, floorf(th.p.y) + 0.5), true) * 0.35)
				elif th.st == 0 and rng.randf() < 0.3:
					th.f = -th.f
		elif k == VULTURE or k == EAGLE:
			_sail(th, dt, 1.7, 0.75, 2.8)
		elif k == MIST:
			th.p += WIND * dt * 0.16
			on = 1.0 if th.age < th.life - 4.0 else 0.0
			fade = 0.28
		elif k == CLOUD:
			th.p += WIND * dt * 0.55
			fade = 0.35
		elif k == DEVIL:
			th.a += sin(th.age * 1.3) * dt * 1.6
			th.p += (WIND * 0.55 + Vector2.from_angle(th.a) * 0.45) * dt
			on = 1.0 if th.age < th.life - 1.6 else 0.0
			fade = 0.7
			if not th.shown:
				th.life = minf(th.life, th.age + 1.6)
		if th.age > th.life and (th.al <= 0.0 or th.k < VULTURE):
			if th.k < VULTURE:
				on = 0.0
			if th.al <= 0.0:
				things.remove_at(i)
				continue
		# which way it faces on screen, by how it moves there
		if k <= MARMOT and k != BUTTERFLY:
			var d := th.p - was
			var dx := d.x * cs - d.y * sc
			if absf(dx) > 0.12 * dt:
				th.f = 1.0 if dx > 0.0 else -1.0
		if th.st == 9 and th.h > 58.0:
			on = 0.0
			if th.al <= 0.0:
				things.remove_at(i)
				continue
		if int(th.p.y) * n + int(th.p.x) != th.tile and not _see(th):
			continue
		if not th.shown:
			on = 0.0
			if th.k >= VULTURE and th.k <= SWALLOW or th.k == CLOUD:
				fade = 4.0
		if th.al != on:
			th.al = move_toward(th.al, on, fade * dt)


func _duck(th: Thing, dt: float) -> void:
	if th.st == 9:
		_fly_off(th, dt, 3.4)
		return
	if th.st == 1:                      # head under water
		if th.t <= 0.0:
			th.st = 0
			th.t = rng.randf_range(3.0, 9.0)
			_ring(th.p)
		return
	if th.t <= 0.0:
		if th.look != 2 and rng.randf() < 0.45:
			th.st = 1
			th.t = rng.randf_range(0.8, 1.8)
			_ring(th.p)
			return
		th.t = rng.randf_range(2.0, 6.0)
	if th.lead == null:
		var ahead := Vector2.from_angle(th.a)
		if _wet(th.p + ahead * 0.95) and _wet(th.p + ahead.rotated(0.6) * 0.8):
			th.a += sin(th.age * 0.5 + th.look * 2.0) * dt * 0.35
			th.p += ahead * dt * 0.36
		else:
			th.a += dt * 1.5
			if _wet(th.p + ahead * 0.5):
				th.p += ahead * dt * 0.14
		return
	if not th.lead in things:
		th.lead = null
		return
	var to: Vector2 = th.lead.p + th.c.rotated(th.lead.a) - th.p
	var far := to.length()
	if far > 0.08:
		var q := th.p + to / far * minf(far * 1.2, 0.6) * dt
		if _wet(q):
			th.p = q


## Up and away over the screen's edge.
func _fly_off(th: Thing, dt: float, speed: float) -> void:
	if th.h == 0.0 and th.k == DUCK:
		_ring(th.p)
	th.p += Vector2.from_angle(th.a) * dt * speed
	th.h += dt * 24.0


## Marmots: 0 upright and looking about, 1 nibbling, 2 off to another spot, 3 home, 8 startled: home at a run,
## 10 in the burrow.
func _marmot(th: Thing, dt: float) -> void:
	if th.st == 10:
		th.h = 0.0
		if th.t <= 0.0:
			if _unit_near(th.c, SHY + 1.0) == Vector2.INF:
				th.st = 0
			th.t = rng.randf_range(2.0, 5.0)
		return
	if th.st == 2 or th.st == 3 or th.st == 8:
		var to: Vector2 = (th.p + Vector2.from_angle(th.a)) if th.st == 2 else th.c
		var step := dt * (3.6 if th.st == 8 else 1.5)
		var q := th.p.move_toward(to, step)
		if th.st == 2:
			if not _dry(q) or th.t <= 0.0:
				th.st = 1
				th.t = rng.randf_range(1.5, 4.0)
			else:
				th.p = q
		else:
			th.p = q
			if q.distance_squared_to(to) < 0.002:
				if th.st == 8:
					th.st = 10
					th.t = rng.randf_range(6.0, 11.0)
				else:
					th.st = 0
					th.t = rng.randf_range(2.0, 6.0)
		return
	if th.t <= 0.0:
		if th.st == 0:
			th.st = 1 if rng.randf() < 0.6 else 2
		elif th.p.distance_squared_to(th.c) > 0.4:
			th.st = 3
		else:
			th.st = 0
		th.a = rng.randf() * TAU
		th.t = rng.randf_range(0.4, 0.8) if th.st == 2 else rng.randf_range(2.0, 6.0)


## Birds: to their place, round it in circles of r tiles, and away when their time is up.
func _sail(th: Thing, dt: float, speed: float, turn: float, r: float) -> void:
	var out := th.p - th.c
	var d := out.length()
	var want := out.angle()
	if th.age < th.life:
		if d > r * 1.6:
			want += PI
		else:
			want += th.f * (PI * 0.5 + clampf((d - r) / r, -0.7, 0.9))
	th.a = rotate_toward(th.a, want, turn * dt)
	th.p += Vector2.from_angle(th.a) * dt * speed


# ================================================================ drawing


## (all of this node's and _sky's pictures come from one sheet: one batch each)
func _pic(ci: Node2D, at: Vector2, name_: int, frame: int, col: Color, face: float, foot: bool, size := 1.0) -> void:
	var r: Rect2 = _pics[name_][frame]
	var z := r.size * size
	at.x -= z.x * 0.5
	at.y -= z.y if foot else z.y * 0.5
	at = at.round()
	if face < 0.0:
		z.x = -z.x
	ci.draw_texture_rect_region(_tex, Rect2(at, z), r, col)


## Which of 16 pictures shows something heading this way (radians, in tiles) on the view as it is turned.
func _heading(a: float) -> int:
	var b: float = a + atan2(game._vsin, game._vcos)
	return posmod(roundi(atan2(cos(b) + sin(b), cos(b) - sin(b)) / (TAU / 16.0)), 16)


func _draw() -> void:
	if things.is_empty() and _rings.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	var xf: Transform2D = game.tile_xform()       # (the same as iso(), without a call for each)
	var wind := _heading(WIND.angle())
	for rg in _rings:
		var a: float = rg[1] / 0.9
		_pic(self, xf * (rg[0] as Vector2), P_RING, mini(2, int(a * 3.0)), Color(1, 1, 1, 0.75 * (1.0 - a)), 1.0, false)
	var shade := Color(0, 0, 0, 0.2)
	for th in things:
		if th.al <= 0.0:
			continue
		var k := th.k
		if k == CLOUD:
			continue
		var at := xf * th.p
		var col := Color(1, 1, 1, th.al)
		shade.a = 0.2 * th.al
		if k == DUCK:
			if th.st == 9:
				draw_rect(Rect2((at + Vector2(-4, -1)).round(), Vector2(8, 2)), shade)
			else:
				if th.st == 0 and th.look != 2:
					_pic(self, at + Vector2(-9.0 * th.f, -1), P_WAKE, 0, Color(1, 1, 1, 0.42 * th.al), th.f, false)
				var bob := int(th.age * 1.6 + th.look * 0.5) & 1
				_pic(self, at + Vector2(0, 2), P_DUCK + th.look, 2 if th.st == 1 else bob, col, th.f, true)
		elif k == HERON:
			if th.st == 9:
				draw_rect(Rect2((at + Vector2(-5, -1)).round(), Vector2(10, 2)), shade)
			else:
				draw_rect(Rect2((at + Vector2(-3, -1)).round(), Vector2(11, 2)), shade)
				_pic(self, at + Vector2(0, 1), P_HERON, th.st, col, th.f, true)
		elif k == LIZARD:
			_pic(self, at, P_LIZARD, (int(th.age * 14.0) & 1) if th.st > 0 else 0, col, th.f, true)
		elif k == FROG:
			draw_rect(Rect2((at + Vector2(-3, -1)).round(), Vector2(8, 2)), shade)
			_pic(self, at - Vector2(0, th.h), P_FROG, 1 if th.h > 1.0 else 0, col, th.f, true)
		elif k == MARMOT:
			_pic(self, xf * th.c + Vector2(0, 1), P_BURROW, 0, Color(1, 1, 1, 0.85 * th.al), 1.0, true)
			if th.st == 10:
				if th.t < 1.2:            # (a look out before it comes)
					_pic(self, at + Vector2(0, 4), P_MARMOT, 3, col, th.f, true)
			elif th.st == 2 or th.st == 3 or th.st == 8:
				draw_rect(Rect2((at + Vector2(-5, -1)).round(), Vector2(12, 2)), shade)
				_pic(self, at, P_MARMOT_RUN, int(th.age * 10.0) & 1, col, th.f, true)
			else:
				draw_rect(Rect2((at + Vector2(-4, -1)).round(), Vector2(11, 2)), shade)
				_pic(self, at, P_MARMOT, 2 if th.st == 1 else int(th.age * 0.7 + th.look) & 1, col, th.f, true)
		elif k == GUST:
			_pic(self, at, P_GUST, wind, Color(1, 1, 1, 0.42 * th.al), 1.0, false, 2.0)
		elif k == SAND:
			_pic(self, at, P_SAND, wind % 8, Color(1, 1, 1, 0.5 * th.al), 1.0, false, 2.0)
		elif k == VULTURE or k == EAGLE:
			_pic(self, at + Vector2(16, 0), P_VULTURE if k == VULTURE else P_EAGLE, _heading(th.a), Color(0, 0, 0, 0.24 * th.al), 1.0, false)
		elif k == SWALLOW:
			_pic(self, at + Vector2(4, 0), P_SWALLOW, _heading(th.a), Color(0, 0, 0, 0.2 * th.al), 1.0, false)
		elif k == MIST:
			_pic(self, at, P_MIST, th.look, Color(1, 1, 1, 0.2 * th.al), 1.0, false, 2.0)
		elif k == DEVIL:
			draw_rect(Rect2((at + Vector2(-5, -1)).round(), Vector2(14, 2)), shade)
		else:
			draw_rect(Rect2((at + Vector2(-2, -1)).round(), Vector2(4, 1)), shade)
	game._perf("wildlife", t0)


func _draw_sky() -> void:
	if things.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	var xf: Transform2D = game.tile_xform()
	for th in things:
		var k := th.k
		if th.al <= 0.0 or k == GUST or k == SAND or k == MIST or k == LIZARD or k == FROG or k == MARMOT or (th.st != 9 and k <= HERON):
			continue
		var at := xf * th.p
		at.y -= th.h
		var col := Color(1, 1, 1, th.al)
		if k == BUTTERFLY:
			_pic(_sky, at, P_BUTTERFLY + th.look, int(th.age * 9.0) & 1, col, 1.0, false)
		elif k == DRAGONFLY:
			_pic(_sky, at, P_DRAGONFLY, int(th.age * 24.0) & 1, col, th.f, false)
		elif k == SWALLOW:
			var glide := sin(th.age * 2.3 + th.c.x) > 0.35
			_pic(_sky, at, P_SWALLOW if glide or int(th.age * 14.0) & 1 else P_SWALLOW_IN, _heading(th.a), col, 1.0, false)
		elif k == VULTURE or k == EAGLE:
			_pic(_sky, at, P_VULTURE if k == VULTURE else P_EAGLE, _heading(th.a), col, 1.0, false)
		elif k == DUCK or k == HERON:
			_pic(_sky, at, P_DUCK_FLY if k == DUCK else P_HERON_FLY, int(th.age * (9.0 if k == DUCK else 4.5)) & 1, col, th.f, false)
		elif k == DEVIL:
			_pic(_sky, at, P_DEVIL, int(th.age * 9.0) & 3, Color(1, 1, 1, 0.8 * th.al), 1.0, true)
		elif k == CLOUD:
			_pic(_sky, at, P_CLOUD, th.look, Color(1, 1, 1, 0.15 * th.al), 1.0, false, 3.0)
	game._perf("wildlife", t0)
