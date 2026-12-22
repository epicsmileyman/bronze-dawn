extends "res://scripts/sim/sim_base.gd"
## Map generation: terrain, water, soil, resources, start positions, ruins.


## Soil quality, 0-100%: water feeds the land, so soil is best right beside rivers, lakes and oases
## and gets poorer the further you go from water, with gentle natural variation on top.
## Built from a hash of the map seed (no random numbers drawn), so it's the same on every computer.
func _generate_soil() -> void:
	soil.resize(N * N)
	# distance (in steps) from every tile to the nearest water
	var dist := PackedInt32Array()
	dist.resize(N * N)
	dist.fill(1 << 20)
	var front: Array = []
	for i in N * N:
		if terrain[i] == 3:
			dist[i] = 0
			front.append(i)
	var step := 0
	while front.size() > 0:
		step += 1
		var nxt: Array = []
		for i in front:
			var x: int = i % N
			var y: int = i / N
			for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var xx: int = x + dd.x
				var yy: int = y + dd.y
				if inb(xx, yy) and dist[idx(xx, yy)] > step:
					dist[idx(xx, yy)] = step
					nxt.append(idx(xx, yy))
		front = nxt
	# a little smooth variation so it isn't perfect rings
	var CELL := 6
	var gw := N / CELL + 2
	var grid := PackedInt32Array()
	grid.resize(gw * gw)
	for gy in gw:
		for gx in gw:
			var h := (map_seed * 374761393 + gx * 668265263 + gy * 2147483647) & 0x7fffffff
			h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
			grid[gy * gw + gx] = h % 17 - 8      # -8 .. +8
	for y in N:
		for x in N:
			var i := idx(x, y)
			var fx := float(x % CELL) / CELL
			var fy := float(y % CELL) / CELL
			fx = fx * fx * (3 - 2 * fx)
			fy = fy * fy * (3 - 2 * fy)
			var gx := x / CELL
			var gy := y / CELL
			var a := lerpf(grid[gy * gw + gx], grid[gy * gw + gx + 1], fx)
			var b := lerpf(grid[(gy + 1) * gw + gx], grid[(gy + 1) * gw + gx + 1], fx)
			var noise := lerpf(a, b, fy)
			# 100% next to water, about 50% ten tiles away, about 20% at twenty-five tiles
			var d: int = maxi(dist[i], 1)
			var v := 6.0 + 94.0 * _soil_fall(d - 1) / 1000000.0
			v += noise * clampf((d - 1) / 3.0, 0.0, 1.0)   # riverbanks stay at the top
			if terrain[i] == 1:
				v -= 10.0   # sand drains water away
			soil[i] = clampi(int(round(v)), 0, 100)


## Fair farmland: a start with no water nearby gets a small pond a few tiles inland,
## so every player has fertile ground (and green grass) close to home.
func _add_start_ponds() -> void:
	var c := Vector2(N / 2.0, N / 2.0)
	for st in start_tiles:
		var near := false
		for y in range(st.y - 9, st.y + 10):
			for x in range(st.x - 9, st.x + 10):
				if inb(x, y) and terrain[idx(x, y)] == 3:
					near = true
		if near:
			continue
		var dir := (c - Vector2(st)).normalized()
		var p := Vector2(st) + dir * 7.0
		for y in range(int(p.y) - 3, int(p.y) + 4):
			for x in range(int(p.x) - 3, int(p.x) + 4):
				if not inb(x, y) or _near_a_start(x, y, 5):
					continue
				# a rounded pond about 4 tiles across
				var dx := x + 0.5 - p.x
				var dy := y + 0.5 - p.y
				if dx * dx + dy * dy <= 3.6:
					terrain[idx(x, y)] = 3


func _near_a_start(x: int, y: int, r: int) -> bool:
	for st in start_tiles:
		if maxi(absi(x - st.x), absi(y - st.y)) <= r:
			return true
	return false


## Average soil over a building's footprint.
func soil_of_area(tx: int, ty: int, n: int) -> int:
	var t := 0
	var c := 0
	for y in range(ty, ty + n):
		for x in range(tx, tx + n):
			if inb(x, y):
				t += soil[idx(x, y)]
				c += 1
	return t / maxi(c, 1)


func soil_mul(s: int) -> float:
	return SOIL_MIN_OUTPUT + (SOIL_MAX_OUTPUT - SOIL_MIN_OUTPUT) * clampi(s, 0, 100) / 100.0


func _generate_map() -> void:
	terrain.resize(N * N)
	tvar.resize(N * N)
	occ.resize(N * N)
	occ.fill(0)
	for i in N * N:
		tvar[i] = rand(3)
	match map_type:
		"desert":
			_gen_desert()
		"plains":
			_gen_plains()
		"lakes":
			_gen_lakes()
		"mountains":
			_gen_mountains()
		_:
			_gen_river()

	# start points spread evenly around a circle (every neighbour the same distance away for any
	# number of players), then moved onto dry ground; of a few turns of the circle, the one where
	# that leaves the nearest neighbours most alike
	var inset := maxi(6, N / 12)
	var rad := (N - 1) / 2 - inset
	var offset := rand(360)
	var best: Array = []
	var best_score := -1
	for turn in 8:
		var cand: Array = []
		for p in players:
			var deg: int = (offset + turn * 45 / players.size() + p["slot"] * 360 / players.size()) % 360
			cand.append(_dry_spot((N - 1) / 2 + rad * _isin(deg + 90) / 10000, (N - 1) / 2 + rad * _isin(deg) / 10000, inset))
		var lo := 1 << 30
		var hi := 0
		for i in cand.size():
			var nd := 1 << 30
			for j in cand.size():
				if i != j:
					var dv: Vector2i = cand[j] - cand[i]
					nd = mini(nd, dv.x * dv.x + dv.y * dv.y)
			lo = mini(lo, nd)
			hi = maxi(hi, nd)
		var score := lo * 1000 / maxi(hi, 1)
		if score > best_score:
			best_score = score
			best = cand
	for bt in best:
		var sx: int = bt.x
		var sy: int = bt.y
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				if inb(sx + dx, sy + dy) and terrain[idx(sx + dx, sy + dy)] == 3:
					terrain[idx(sx + dx, sy + dy)] = 2
		start_tiles.append(Vector2i(sx, sy))
	_add_start_ponds()

	astar.region = Rect2i(0, 0, N, N)
	astar.cell_size = Vector2(1, 1)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	for y in N:
		for x in N:
			if terrain[idx(x, y)] == 3:
				astar.set_point_solid(Vector2i(x, y), true)

	if map_type == "mountains":
		_place_mountains()
	_ensure_connected()
	_generate_soil()

	var rich: Array = RICHNESS.get(str(settings.get("resources", "normal")), [1.0, 1.0])
	amount_mul = rich[1]
	var type_mul: Dictionary = {
		"desert": {"palm": 0.7, "cedar": 0.0, "bush": 0.5, "clay": 1.6, "metal": 1.6, "fish": 0.7, "gazelle": 1.4},
		"plains": {"palm": 1.0, "cedar": 1.8, "bush": 2.2, "clay": 0.8, "metal": 0.7, "aurochs": 1.5, "fish": 0.6},
		"lakes": {"palm": 1.3, "cedar": 0.8, "bush": 1.3, "clay": 1.2, "metal": 1.0, "fish": 1.6, "deer": 1.4},
		"mountains": {"palm": 0.4, "cedar": 1.7, "bush": 1.0, "clay": 0.8, "metal": 1.8, "fish": 0.7, "deer": 1.3, "boar": 1.3},
	}.get(map_type, {})

	var g: Dictionary = D["game"]
	for p in players:
		var st: Vector2i = start_tiles[p["slot"]]
		for b in g.get("start_buildings", ["town_center"]):
			if D["buildings"].has(b):
				spawn_building(p["slot"], b, st.x - 1, st.y - 1, true)
		# (tests: BD_TEST_START_BUILDINGS=market,... gives every player these too, finished, next to the
		# start; set the same on every machine of a network test, so their games stay alike)
		for b in OS.get_environment("BD_TEST_START_BUILDINGS").split(",", false):
			if D["buildings"].has(b):
				var sz := int(D["buildings"][b].get("size", 2))
				for k in 40:
					var t := st + Vector2i(4 + (k % 8) * 2, -4 + (k / 8) * 3)
					if area_free(t.x, t.y, sz):
						spawn_building(p["slot"], b, t.x, t.y, true)
						break
		var su: Dictionary = g.get("start_units", {"villager": 3})
		for u in su:
			if D["units"].has(u):
				for i in int(su[u]):
					var spots8 := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
						Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]
					var placed_n: int = 0
					for q in order:
						if ents[q]["k"] == "u" and ents[q]["owner"] == p["slot"]:
							placed_n += 1
					var off: Vector2i = spots8[placed_n % spots8.size()] * (1 + placed_n / spots8.size())
					var t := nearest_free(st + off, 6)
					spawn_unit(p["slot"], u, t.x, t.y)
		var near: Dictionary = g.get("map_resources", {}).get("near_start", {})
		var dirs := [[1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1], [0, -1], [1, -1]]
		var used_dirs := []
		for r in near:
			if not D["resources"].has(r) or not _lives_here(r):
				continue
			if D["resources"][r].get("water", false):
				_place_fish(r, int(near[r]), st, 16)
				continue
			var cnt := int(near[r])
			# cluster each type in its own direction 6-9 tiles away (diagonals as far as straight lines)
			var ang := rand(8)
			while ang in used_dirs and used_dirs.size() < 8:
				ang = (ang + 3) % 8
			var dist := 6 + rand(3)
			var placed := 0
			# a cluster that lands mostly in water moves on to the next free direction
			for turn in 8:
				if ang in used_dirs and used_dirs.size() < 8:
					ang = (ang + 1) % 8
					continue
				used_dirs.append(ang)
				var dv: Array = dirs[ang]
				var dd: int = dist if dv[0] == 0 or dv[1] == 0 else maxi(5, (dist * 71 + 50) / 100)
				var cx: int = st.x + dv[0] * dd
				var cy: int = st.y + dv[1] * dd
				ang = (ang + 1) % 8
				if cx < 3 or cy < 3 or cx >= N - 3 or cy >= N - 3:
					continue
				var tries := 0
				while placed < cnt and tries < 200:
					tries += 1
					var x := cx + rand(5) - 2
					var y := cy + rand(5) - 2
					if _free_for_resource(x, y, 3):
						spawn_resource(r, x, y)
						placed += 1
				if placed >= cnt:
					break
			# still short (water all round): the nearest free ground outward from the start
			var ring := 5
			while placed < cnt and ring < N:
				for k in 8 * ring:
					var t := _ring_pt(st, ring, k)
					if placed < cnt and _free_for_resource(t.x, t.y, 3):
						spawn_resource(r, t.x, t.y)
						placed += 1
				ring += 1
	var sc: Dictionary = g.get("map_resources", {}).get("scattered", {})
	# big herds keep well away from the starts, so no one's food depends on a lucky herd next door
	var far: Dictionary = g.get("map_resources", {}).get("far_from_start", {})
	for r in sc:
		if not D["resources"].has(r) or not _lives_here(r):
			continue
		if D["resources"][r].get("water", false):
			_place_fish(r, int(round(float(sc[r]) * N * N / 4096.0 * rich[0] * float(type_mul.get(r, 1.0)))))
			continue
		var cnt := int(round(float(sc[r]) * N * N / 4096.0 * rich[0] * float(type_mul.get(r, 1.0))))
		var tries := 0
		var placed := 0
		while placed < cnt and tries < cnt * 30:
			tries += 1
			var x := rand(N)
			var y := rand(N)
			var gap := int(far.get(r, 10))
			if not _free_for_resource(x, y, gap):
				continue
			# desert life gathers around water
			if map_type == "desert" and r in ["palm", "bush"] and not _water_near(x, y, 4):
				continue
			spawn_resource(r, x, y)
			placed += 1
			# animals come in herds: the rest graze around the first
			var herd := int(D["resources"][r].get("herd", 1))
			var hn := 1
			var htries := 0
			while hn < herd and htries < herd * 8:
				htries += 1
				var hx := x + rand(5) - 2
				var hy := y + rand(5) - 2
				if _free_for_resource(hx, hy, gap):
					spawn_resource(r, hx, hy)
					hn += 1
					placed += 1
			if D["resources"][r]["type"] == "wood":
				for k in 3:
					var x2 := x + rand(3) - 1
					var y2 := y + rand(3) - 1
					if _free_for_resource(x2, y2, 10):
						spawn_resource(r, x2, y2)
						placed += 1
	_even_out_starts(type_mul)
	_place_ruins()


## Scattered piles fall where they fall, and in two-player test games the side with more wood (or food,
## clay, metal) within 15-30 tiles won nearly every game on that map. So for each kind, within 20 tiles
## then 20, then 30, every start poorer than the richest gets piles of it added in that ring, on its
## own side (well nearer to it than to any other start), until it is within half a pile of the richest.
func _even_out_starts(type_mul: Dictionary) -> void:
	if start_tiles.size() < 2:
		return
	var sc: Dictionary = D["game"].get("map_resources", {}).get("scattered", {})
	for kind in ["wood", "food", "clay", "metal"]:
		# the kind's most common pile on this map that stays put (not an animal, not fish)
		var pick := ""
		var pick_w := 0.0
		for r in sc:
			var rd: Dictionary = D["resources"].get(r, {})
			if rd.get("type", "") != kind or rd.get("huntable", false) or rd.get("water", false) or not _lives_here(r):
				continue
			var w := float(sc[r]) * float(type_mul.get(r, 1.0))
			if w > pick_w:
				pick_w = w
				pick = r
		if pick == "":
			continue
		var unit := maxi(1, int(round(int(D["resources"][pick].get("amount", 100)) * amount_mul)))
		for rad in [15, 20, 30]:
			var have := []
			var most := 0
			for st in start_tiles:
				have.append(_kind_near(st, kind, rad))
				most = maxi(most, have[-1])
			for i in start_tiles.size():
				var st: Vector2i = start_tiles[i]
				var tries := 0
				while have[i] + unit / 2 < most and tries < 300:
					tries += 1
					var deg := rand(360)
					var d := maxi(8, rad - 9 + rand(9))
					var x: int = st.x + d * _isin(deg + 90) / 10000
					var y: int = st.y + d * _isin(deg) / 10000
					var own_side := true
					for o in start_tiles:
						if o != st and (o.x - x) * (o.x - x) + (o.y - y) * (o.y - y) < (d + 10) * (d + 10):
							own_side = false
					if not own_side or not _free_for_resource(x, y, 7):
						continue
					spawn_resource(pick, x, y)
					if kind == "wood":
						for k in 2:
							var x2 := x + rand(3) - 1
							var y2 := y + rand(3) - 1
							if _free_for_resource(x2, y2, 7) and (x2 - st.x) * (x2 - st.x) + (y2 - st.y) * (y2 - st.y) <= rad * rad:
								spawn_resource(pick, x2, y2)
					have[i] = _kind_near(st, kind, rad)


## How much of one kind (wood, food, clay, metal) lies within `rad` tiles of a start.
func _kind_near(st: Vector2i, kind: String, rad: int) -> int:
	var n := 0
	for id in ents:
		var e: Dictionary = ents[id]
		if e["k"] == "r" and e["rtype"] == kind and (e["tx"] - st.x) * (e["tx"] - st.x) + (e["ty"] - st.y) * (e["ty"] - st.y) <= rad * rad:
			n += int(e["amount"])
	return n


## Abandoned buildings: every kind once per 64x64 of map, away from the start points and from each
## other, each with clear ground around it so an Outpost can go right beside it. Every start has
## one within reach ("near_start" tiles).
func _place_ruins() -> void:
	var cfg: Dictionary = D["game"].get("ruins", {})
	var kinds := []
	for b in D["buildings"]:
		if D["buildings"][b].has("ruin"):
			kinds.append(b)
	if kinds.is_empty():
		return
	var per := maxi(1, int(round(float(cfg.get("per_type", 1)) * float(cfg.get("per_64x64", 1.0)) * N * N / 4096.0)))
	var want := []
	for i in per:
		for k in kinds:
			want.append(k)
	var min_start := int(cfg.get("min_from_start", 13))
	var spacing := int(cfg.get("spacing", 9))
	# every start first gets one within `near_start` tiles (taken from the list, more if it runs short)
	var near := int(cfg.get("near_start", 30))
	var homes := []
	for i in start_tiles.size():
		homes.append(i)
		if want.size() < start_tiles.size():
			want.append(kinds[rand(kinds.size())])
	for i in range(want.size() - 1, 0, -1):
		var j := rand(i + 1)
		var w: String = want[i]
		want[i] = want[j]
		want[j] = w
	for i in want.size() - homes.size():
		homes.append(-1)
	var spots := []
	for wi in want.size():
		var kind: String = want[wi]
		var home: int = homes[wi]
		if home >= 0:
			var hs: Vector2i = start_tiles[home]
			var got := false
			for sp in spots:
				if (sp.x - hs.x) * (sp.x - hs.x) + (sp.y - hs.y) * (sp.y - hs.y) <= near * near:
					got = true
			if got:
				home = -1
		# small or crowded maps: ease off on the spacing until it fits
		var placed := false
		for ease in 4:
			var ms := maxi(7, min_start - ease * 2)
			var spc := maxi(4, spacing - ease * 2)
			for tries in 500:
				var x := 3 + rand(N - 8)
				var y := 3 + rand(N - 8)
				if home >= 0:
					var hs: Vector2i = start_tiles[home]
					x = hs.x + rand(2 * near + 1) - near
					y = hs.y + rand(2 * near + 1) - near
					if x < 3 or y < 3 or x > N - 6 or y > N - 6 or (x - hs.x) * (x - hs.x) + (y - hs.y) * (y - hs.y) > (near - 2) * (near - 2):
						continue
				if not area_free(x - 1, y - 1, 4) or (ease < 2 and not area_free(x - 2, y - 2, 6)):
					continue
				var ok := true
				for st in start_tiles:
					if maxi(absi(st.x - x), absi(st.y - y)) < ms:
						ok = false
				for sp in spots:
					if maxi(absi(sp.x - x), absi(sp.y - y)) < spc:
						ok = false
				if not ok:
					continue
				var r := spawn_building(-1, kind, x, y, true)
				if not r.is_empty():
					r["claim"] = -1
					r["site"] = 0
					ruins.append(r["id"])
					spots.append(Vector2i(x, y))
					placed = true
				break
			if placed:
				break


## The ruin an Outpost on this tile would claim: the nearest one within reach with no outpost yet.
func ruin_for_outpost(tx: int, ty: int) -> Dictionary:
	var reach := int(D["game"].get("ruins", {}).get("claim_range", 2))
	var best := {}
	var bd := 1 << 30
	for id in ruins:
		var r: Dictionary = ents.get(id, {})
		if r.is_empty() or not ent(int(r.get("site", 0))).is_empty():
			continue
		var n := size_of(r)
		var dx := maxi(maxi(r["tx"] - tx, tx - (r["tx"] + n - 1)), 0)
		var dy := maxi(maxi(r["ty"] - ty, ty - (r["ty"] + n - 1)), 0)
		var d := maxi(dx, dy)
		if d <= reach and d < bd:
			bd = d
			best = r
	return best


## The ruins a player holds (has a finished Outpost beside).
func ruins_of(slot: int) -> Array:
	return ruins.filter(func(id): return ents.has(id) and int(ents[id].get("claim", -1)) == slot)


## The k-th tile (0 .. 8r-1) of the square ring r tiles out from c, going round.
func _ring_pt(c: Vector2i, r: int, k: int) -> Vector2i:
	var side := k / (2 * r)
	var d := k % (2 * r)
	match side:
		0:
			return Vector2i(c.x - r + d, c.y - r)
		1:
			return Vector2i(c.x + r, c.y - r + d)
		2:
			return Vector2i(c.x + r - d, c.y + r)
	return Vector2i(c.x - r, c.y + r - d)


## Sine of a whole number of degrees, times 10000, in integers only (Bhaskara's formula, within
## 0.2%), so every computer works out the same start points.
func _isin(deg: int) -> int:
	deg = posmod(deg, 360)
	var neg := deg >= 180
	var x := deg % 180
	var v := 40000 * x * (180 - x) / (40500 - x * (180 - x))
	return -v if neg else v


## Nearest spot with no water within 5 tiles, staying near the map edge band.
func _dry_spot(sx: int, sy: int, inset: int) -> Vector2i:
	var lo := maxi(4, inset / 2)
	for r in range(0, N / 2):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var x := sx + dx
				var y := sy + dy
				if x < lo or y < lo or x > N - 1 - lo or y > N - 1 - lo:
					continue
				if not _water_near(x, y, 5):
					return Vector2i(x, y)
	return Vector2i(sx, sy)


## If water cuts any base off, dig a land bridge to the first base.
func _ensure_connected() -> void:
	if start_tiles.size() < 2:
		return
	var a: Vector2i = start_tiles[0]
	for i in range(1, start_tiles.size()):
		var b: Vector2i = start_tiles[i]
		if not astar.get_id_path(a, b).is_empty():
			continue
		var n := maxi(absi(b.x - a.x), absi(b.y - a.y))
		for k in n + 1:
			var x := a.x + (b.x - a.x) * k / n
			var y := a.y + (b.y - a.y) * k / n
			for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				var t: Vector2i = Vector2i(x, y) + d
				if not inb(t.x, t.y):
					continue
				# a mountain in the way: a pass is cut through it
				var o: int = occ[idx(t.x, t.y)]
				if o != 0 and ents.has(o) and D["resources"].get(ents[o].get("type", ""), {}).get("obstacle", false):
					kill(ents[o])
				if terrain[idx(t.x, t.y)] == 3:
					terrain[idx(t.x, t.y)] = 2
					_set_solid(astar, t, false)


# ---- map types
# Every map type keeps its character, but the seed (the lobby's "New Map" button) decides the layout:
# which way the river runs and whether it forks or takes a tributary, where the lakes lie and how
# they're shaped, how many streams cross the plains, how many oases the desert has and how big.

## A point on the map's edge: side 0 top, 1 right, 2 bottom, 3 left, `along` 0..N-1 along it.
func _edge_pt(side: int, along: int) -> Vector2i:
	along = clampi(along, 0, N - 1)
	match side:
		0:
			return Vector2i(along, 0)
		1:
			return Vector2i(N - 1, along)
		2:
			return Vector2i(along, N - 1)
	return Vector2i(0, along)


## Carves a winding watercourse from a to b: it heads for b but drifts from side to side (up to
## `wig` tiles off the straight line). r: how wide (0 = one tile, -1 = two, 1 = three). gap: every so many
## tiles it's left dry for a few (streams with crossings; 0 = none). Returns the points it went through.
func _carve_path(a: Vector2i, b: Vector2i, r: int, wig: int, gap := 0, t := 3) -> Array:
	var d := b - a
	var steps := maxi(maxi(absi(d.x), absi(d.y)), 1)
	var perp := Vector2i(-signi(d.y), signi(d.x))
	if perp.x != 0 and perp.y != 0:
		perp = Vector2i(perp.x, 0) if rand(2) == 0 else Vector2i(0, perp.y)
	var o := 0
	var v := rand(3) - 1
	var pts := []
	var prev := a
	for i in steps + 1:
		if rand(5) == 0:
			v = clampi(v + rand(3) - 1, -1, 1)
		o += v
		if absi(o) >= wig:
			o = clampi(o, -wig, wig)
			v = -signi(o)
		var p: Vector2i = a + d * i / steps + perp * o
		# fill between this point and the last, so the water never breaks
		var n := maxi(absi(p.x - prev.x), absi(p.y - prev.y))
		for k in range(1, n + 1):
			var q: Vector2i = prev + (p - prev) * k / n
			if t < 0 or (gap > 0 and (pts.size() + k) % gap < 2):
				continue
			_dab(q.x, q.y, r, t)
		if t >= 0 and n == 0 and not (gap > 0 and pts.size() % gap < 2):
			_dab(p.x, p.y, r, t)
		prev = p
		pts.append(p)
	return pts


## One spot of a watercourse: a round blob, or a 2x2 square for a two-wide stream (r = -1).
func _dab(x: int, y: int, r: int, t: int) -> void:
	if r >= 0:
		_blob(x, y, r, t)
		return
	for dy in 2:
		for dx in 2:
			if inb(x + dx, y + dy):
				terrain[idx(x + dx, y + dy)] = t


## Shallow crossings (sandbars right across the water) every so often along a river's course;
## r: how wide the river is there (as in _carve_path).
func _fords(pts: Array, every: int, r := 1) -> void:
	var k := every / 2 + rand(every / 2 + 1)
	while k < pts.size():
		var p: Vector2i = pts[k]
		var fr := maxi(r, 0) + 2
		for dy in range(-fr, fr + 1):
			for dx in range(-fr, fr + 1):
				if dx * dx + dy * dy <= fr * fr and inb(p.x + dx, p.y + dy) and terrain[idx(p.x + dx, p.y + dy)] == 3:
					terrain[idx(p.x + dx, p.y + dy)] = 1
		k += every - 3 + rand(7)


## A lake of irregular shape: a main blob with smaller ones round its edge; `long` stretches it one way.
func _lake(cx: int, cy: int, r: int, shore: int) -> void:
	var ax := rand(3) - 1
	var ay := rand(3) - 1
	var long := rand(3)
	if shore >= 0:
		_blob(cx, cy, r + 2, shore)
		for k in long:
			_blob(cx + ax * r * (k + 1) / 2, cy + ay * r * (k + 1) / 2, r + 1, shore)
	_blob(cx, cy, r, 3)
	for k in long:
		_blob(cx + ax * r * (k + 1) / 2, cy + ay * r * (k + 1) / 2, r - 1, 3)
	for k in 3 + rand(4):
		_blob(cx + rand(r + 1) - r / 2, cy + rand(r + 1) - r / 2, maxi(2, r / 2 + rand(3) - 1), 3)


func _gen_river() -> void:
	terrain.fill(0)
	for _b in N * N / 180:
		_blob(rand(N), rand(N), 2 + rand(4), 1)
	for _b in N * N / 500:
		_blob(rand(N), rand(N), 1 + rand(3), 2)
	# the main river: from one side of the map to the other, straight across or corner to corner
	var side := rand(4)
	var a := _edge_pt(side, N / 4 + rand(N / 2))
	var b := _edge_pt((side + 2) % 4, N / 4 + rand(N / 2))
	if rand(3) == 0:      # corner to corner
		var c := rand(2)
		a = Vector2i(rand(N / 5), rand(N / 5)) if c == 0 else Vector2i(N - 1 - rand(N / 5), rand(N / 5))
		b = Vector2i(N - 1 - rand(N / 5), N - 1 - rand(N / 5)) if c == 0 else Vector2i(rand(N / 5), N - 1 - rand(N / 5))
	var wig := 3 + rand(N / 12 + 1)
	var shape := rand(4)
	# a broad river: only a few shallow fords, so bridges matter (three or so along its length)
	var fords := maxi(14, N / 3)
	if shape == 2:
		# forks: one river comes in, two go out (a delta)
		var mid: Vector2i = a + (b - a) * (40 + rand(20)) / 100
		var main := _carve_path(a, mid, 3, wig)
		var spread := N / 4 + rand(N / 6)
		var perp := Vector2i(-signi(b.y - a.y), signi(b.x - a.x))
		var b1 := Vector2i(clampi(b.x + perp.x * spread / 2, 0, N - 1), clampi(b.y + perp.y * spread / 2, 0, N - 1))
		var b2 := Vector2i(clampi(b.x - perp.x * spread / 2, 0, N - 1), clampi(b.y - perp.y * spread / 2, 0, N - 1))
		_fords(main, fords, 3)
		_fords(_carve_path(mid, b1, 2, wig), fords, 2)
		_fords(_carve_path(mid, b2, 2, wig), fords, 2)
	elif shape == 3:
		# a wide, slow river with a few islands in it
		var wide := _carve_path(a, b, 4, wig)
		for k in 2 + rand(3):
			var ip: Vector2i = wide[wide.size() / 6 + rand(wide.size() * 2 / 3)]
			_blob(ip.x, ip.y, 2, 0)
		_fords(wide, fords, 4)
	else:
		var main := _carve_path(a, b, 3, wig)
		_fords(main, fords, 3)
		if shape == 1 and main.size() > 10:
			# a tributary from one of the other sides joins it
			var join: Vector2i = main[main.size() / 4 + rand(main.size() / 2)]
			var ts := (side + 1 + 2 * rand(2)) % 4
			var src := _edge_pt(ts, N / 5 + rand(N * 3 / 5))
			_fords(_carve_path(src, join, 1, 2 + rand(4)), fords, 1)


func _gen_desert() -> void:
	terrain.fill(1)
	for _b in N * N / 400:
		_blob(rand(N), rand(N), 1 + rand(3), 2)
	# sometimes a dry riverbed (a wadi) winds across the sand
	if rand(2) == 0:
		var side := rand(4)
		_carve_path(_edge_pt(side, rand(N)), _edge_pt((side + 2) % 4, rand(N)), 1, 4 + rand(6), 0, 2)
	# sometimes one great oasis in the middle
	if rand(3) == 0:
		var cx := N / 2 + rand(N / 5) - N / 10
		var cy := N / 2 + rand(N / 5) - N / 10
		_blob(cx, cy, N / 9 + 4, 0)
		_lake(cx, cy, N / 14 + 1, -1)
	# oases: a pond ringed with grass; how many and how big changes map to map
	var count := maxi(3, N * N / (650 + rand(600)))
	for k in count:
		var cx := 6 + rand(N - 12)
		var cy := 6 + rand(N - 12)
		var big := rand(4) == 0
		_blob(cx, cy, (6 if big else 4) + rand(3), 0)
		_blob(cx, cy, (2 if big else 1) + rand(2), 3)


func _gen_plains() -> void:
	terrain.fill(0)
	for _b in N * N / 600:
		_blob(rand(N), rand(N), 1 + rand(3), 1)
	for _b in N * N / 400:
		_blob(rand(N), rand(N), 1 + rand(2), 2)
	# one to three small rivers (two tiles wide), each its own way across, with plenty of crossings
	var streams := 1 + rand(3)
	for st in streams:
		var side := rand(4)
		var a := _edge_pt(side, N / 6 + rand(N * 2 / 3))
		var b := _edge_pt((side + 1 + rand(3)) % 4, N / 6 + rand(N * 2 / 3))
		_fords(_carve_path(a, b, -1, 3 + rand(5)), 12 + rand(4), -1)
	# ponds and meres
	for k in 2 + rand(N / 24 + 1):
		var cx := 8 + rand(N - 16)
		var cy := 8 + rand(N - 16)
		_blob(cx, cy, 2 + rand(3), 3)


func _gen_lakes() -> void:
	terrain.fill(0)
	for _b in N * N / 220:
		_blob(rand(N), rand(N), 2 + rand(3), 1)
	# the two lakes: either side of a line through the middle (any direction), each its own size and shape
	var r := maxi(5, N / 8)
	var dir: Vector2i = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, -1)][rand(4)]
	var off := N / 5 + rand(N / 10)
	var centres := []
	for s in [-1, 1]:
		var cx := clampi(N / 2 + dir.x * off * s + rand(N / 8) - N / 16, r + 6, N - r - 7)
		var cy := clampi(N / 2 + dir.y * off * s + rand(N / 8) - N / 16, r + 6, N - r - 7)
		var lr := r * (75 + rand(50)) / 100
		_lake(cx, cy, lr, 1)
		centres.append(Vector2i(cx, cy))
	# sometimes a stream joins them
	if rand(3) == 0:
		_fords(_carve_path(centres[0], centres[1], -1, 3), 12, -1)
	# and a few little ponds about
	for k in rand(4):
		_blob(8 + rand(N - 16), 8 + rand(N - 16), 2 + rand(2), 3)


## Mountain Ranges: grassland with rocky ground along several long ranges of peaks (with passes
## through them), foothills and crags scattered everywhere, and a few mountain lakes and streams.
## The terrain is laid here; the mountains themselves go in once the start points are known.
func _gen_mountains() -> void:
	terrain.fill(0)
	for _b in N * N / 300:
		_blob(rand(N), rand(N), 1 + rand(3), 1)
	for _b in N * N / 350:
		_blob(rand(N), rand(N), 1 + rand(3), 2)
	_ranges = []
	for k in 4 + rand(3):
		var a := Vector2i(N / 8 + rand(N * 3 / 4), N / 8 + rand(N * 3 / 4))
		var len := N / 3 + rand(N / 3)
		var dirs := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]
		var dv: Vector2i = dirs[rand(4)]
		var b := Vector2i(clampi(a.x + dv.x * len, 4, N - 5), clampi(a.y + dv.y * len, 4, N - 5))
		var pts := _carve_path(a, b, 0, 3 + rand(5), 0, -1)
		_ranges.append(pts)
		for p in pts:
			_blob(p.x, p.y, 3, 2)       # stony ground along the range
	for k in 2 + rand(3):
		_lake(8 + rand(N - 16), 8 + rand(N - 16), 3 + rand(3), 1)
	for k in 1 + rand(2):
		var side := rand(4)
		_fords(_carve_path(_edge_pt(side, N / 5 + rand(N * 3 / 5)), _edge_pt((side + 1 + rand(3)) % 4, N / 5 + rand(N * 3 / 5)), -1, 4), 13, -1)


## Can a mountain of size n go with its corner here (dry, free, well away from every start)?
func _mountain_fits(x: int, y: int, n: int) -> bool:
	if x < 1 or y < 1 or x + n >= N - 1 or y + n >= N - 1:
		return false
	for st in start_tiles:
		if x + n > st.x - 10 and x < st.x + 11 and y + n > st.y - 10 and y < st.y + 11:
			return false
	return area_free(x, y, n)


func _place_mountains() -> void:
	for pts in _ranges:
		var since_pass := 0
		var next_pass := 12 + rand(10)
		var i := 0
		while i < pts.size():
			var p: Vector2i = pts[i]
			since_pass += 1
			if since_pass >= next_pass:
				# a pass through the range
				since_pass = 0
				next_pass = 12 + rand(10)
				i += 4 + rand(3)
				continue
			var n := 3 if rand(10) < 6 else (2 if rand(3) < 2 else 1)
			var placed := false
			while n >= 1 and not placed:
				var x := p.x - n / 2 + rand(3) - 1
				var y := p.y - n / 2 + rand(3) - 1
				if _mountain_fits(x, y, n):
					spawn_resource("mountain_%d" % n, x, y)
					placed = true
				n -= 1
			# the range is a few peaks thick in places
			if rand(3) == 0:
				var q := p + Vector2i(rand(5) - 2, rand(5) - 2) * 2
				var m := 1 + rand(2)
				if _mountain_fits(q.x, q.y, m):
					spawn_resource("mountain_%d" % m, q.x, q.y)
			i += 2
	# short runs of peaks: four to seven in a row, wandering off at an angle now and then
	var dirs := [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]
	for k in N * N / 1400:
		var p := Vector2i(rand(N), rand(N))
		var di := rand(8)
		for j in 4 + rand(4):
			var m := _hill_size()
			if _mountain_fits(p.x - m / 2, p.y - m / 2, m):
				spawn_resource("mountain_%d" % m, p.x - m / 2, p.y - m / 2)
				_stony(p, 2)
			if rand(3) == 0:
				di = (di + (1 if rand(2) == 0 else 7)) % 8      # bends by 45 degrees
			var d: Vector2i = dirs[di]
			p += d * (2 + rand(2)) + Vector2i(rand(3) - 1, rand(3) - 1) * rand(2)
	# foothills and crags all over, in little groups
	for k in N * N / 230:
		var cx := rand(N)
		var cy := rand(N)
		for j in 1 + rand(3):
			var m := _hill_size()
			var x := cx + rand(5) - 2
			var y := cy + rand(5) - 2
			if _mountain_fits(x, y, m):
				spawn_resource("mountain_%d" % m, x, y)
	_ranges = []


## How big a lone hill is: mostly two tiles, sometimes three, sometimes a little crag of one.
func _hill_size() -> int:
	var r := rand(20)
	return 2 if r < 10 else (3 if r < 15 else 1)


## Stony ground round a peak (not over water).
func _stony(c: Vector2i, r: int) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var t := c + Vector2i(dx, dy)
			if dx * dx + dy * dy <= r * r + 1 and inb(t.x, t.y) and terrain[idx(t.x, t.y)] != 3:
				terrain[idx(t.x, t.y)] = 2


func _blob(cx: int, cy: int, r: int, t: int) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r and inb(cx + dx, cy + dy):
				terrain[idx(cx + dx, cy + dy)] = t


func _water_near(x: int, y: int, r: int) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if not inb(x + dx, y + dy) or terrain[idx(x + dx, y + dy)] == 3:
				return true
	return false


## Animals keep to their own lands (resources.json "maps": which map types they live on; none = all).
func _lives_here(r: String) -> bool:
	var maps: Array = D["resources"][r].get("maps", [])
	return maps.is_empty() or map_type in maps


## Fish: shoals in water right off the shore, worked from the bank. With `around` given, only within
## `r` tiles of it (a few near each start, when there's water close by); otherwise anywhere.
func _place_fish(r: String, cnt: int, around := Vector2i(-1, -1), rad := 0) -> void:
	var placed := 0
	var tries := 0
	while placed < cnt and tries < cnt * 60 + 200:
		tries += 1
		var x := rand(N) if around.x < 0 else around.x + rand(2 * rad + 1) - rad
		var y := rand(N) if around.x < 0 else around.y + rand(2 * rad + 1) - rad
		if not _shore_water(x, y):
			continue
		var ok := true
		for s in start_tiles:
			if absi(s.x - x) <= 4 and absi(s.y - y) <= 4:
				ok = false
		# shoals spread out along the shore, not stacked on each other
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if inb(x + dx, y + dy) and occ[idx(x + dx, y + dy)] != 0 and ents.get(occ[idx(x + dx, y + dy)], {}).get("type", "") == r:
					ok = false
		if ok:
			spawn_resource(r, x, y)
			placed += 1


## Open water with dry, free ground right next to it (where a villager can stand and fish).
func _shore_water(x: int, y: int) -> bool:
	if not inb(x, y) or x < 2 or y < 2 or x >= N - 2 or y >= N - 2:
		return false
	if terrain[idx(x, y)] != 3 or occ[idx(x, y)] != 0:
		return false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var c: Vector2i = Vector2i(x, y) + d
		if terrain[idx(c.x, c.y)] != 3 and occ[idx(c.x, c.y)] == 0:
			return true
	return false


func _free_for_resource(x: int, y: int, start_gap: int) -> bool:
	if not inb(x, y) or x < 1 or y < 1 or x >= N - 1 or y >= N - 1:
		return false
	if terrain[idx(x, y)] == 3 or occ[idx(x, y)] != 0:
		return false
	for s in start_tiles:
		if absi(s.x - x) <= start_gap and absi(s.y - y) <= start_gap:
			if start_gap > 3 or (absi(s.x - x) <= 3 and absi(s.y - y) <= 3):
				return false
	return true
