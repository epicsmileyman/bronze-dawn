class_name Sim
extends RefCounted
## The whole game rules, deterministic so every player's copy stays identical.
##
## Rules for keeping multiplayer in sync:
##  * positions are integers in milli-tiles (1000 = one tile)
##  * randomness only comes from rand() below
##  * entities are always processed in creation order
##  * the outside world only talks to the sim through apply_cmd()

const TPS := 10          # simulation ticks per second
const M := 1000          # milli-tiles per tile
const UPKEEP_SECONDS := 6     # how often units eat
const REACH := 760       # how close a villager must be to gather / build / drop off
const HUNT_RANGE := 3500 # spear-throwing distance for hunting

var D: Dictionary
var N: int
var terrain := PackedByteArray()   # 0 grass, 1 sand, 2 dirt, 3 water
var tvar := PackedByteArray()
var soil := PackedByteArray()      # soil quality per tile, 0 (barren) .. 100 (rich); farms grow faster on good soil
var map_seed := 1
var occ := PackedInt32Array()      # entity id blocking each tile
var astar := AStarGrid2D.new()

var ents: Dictionary = {}
var order: Array = []
var next_id := 1
var players: Array = []            # by slot
var peer_slot: Dictionary = {}
var tick := 0
var rng_state := 1
var shots: Array = []              # [from_px, to_px, tick] for drawing arrows
var events: Array = []             # {slot, msg}
var claims: Dictionary = {}         # building id -> unit ids gathering there (rebuilt every tick)
var winner := -2                   # -2 still playing, -1 draw, else slot (a member of the winning side)
var winners: Array = []            # every slot on the winning side (teammates win together)
var start_tiles: Array = []
var dying: Dictionary = {}       # ids killed this tick, removed at the end of step()
var profiling := false           # tests turn this on to time each part of step()
var prof: Dictionary = {}
const CELL := 8                  # spatial grid cell size in tiles, for fast searches
var _grid: Dictionary = {}       # cell -> unit ids (rebuilt every tick)
var _bgrid: Dictionary = {}      # cell -> building ids (kept up to date as buildings appear/vanish)
var _rgrid: Dictionary = {}      # resource type -> {cell -> resource ids}
var _owned_b: Dictionary = {}    # player slot -> Array of building ids
var amount_mul := 1.0


## Map choices offered in the lobby. Mods can't add map types yet, but they can
## change resources, start units etc. in game.json.
const MAP_TYPES := {
	"river": "River Valley", "desert": "Desert Oasis", "plains": "Fertile Plains", "lakes": "Twin Lakes", "random": "Random"}
const MAP_SIZES := {"small": 108, "medium": 144, "large": 216, "huge": 288}   # about 5x the area they used to be
const RICHNESS := {   # [how many resource spots, how much each holds]
	"scarce": [0.6, 0.7], "normal": [1.0, 1.0], "rich": [1.4, 1.3], "very_rich": [1.9, 1.6]}
const START_RES := {"low": 0.5, "standard": 1.0, "high": 2.0, "very_high": 4.0}

var map_type := "river"
var settings: Dictionary = {}
var ruins: Array = []        # ids of the abandoned buildings on the map
var stains: Array = []       # blood left where the starving ate: {x, y, tick} (just for drawing)
var active: Array = []       # ids of units and buildings, in creation order (order minus trees, bushes, rocks...)
var season_ticks := 0        # how long each season lasts (0 = seasons off)
var max_pop := 150           # population limit per player (lobby option)


func _init(data: Dictionary, plist: Array, seed_value: int, game_settings: Dictionary = {}) -> void:
	D = data
	settings = game_settings
	rng_state = (seed_value & 0x7fffffff) | 1
	map_seed = seed_value & 0x7fffffff
	N = int(MAP_SIZES.get(str(settings.get("size", "")), int(D.game.get("map_size", 64))))
	map_type = str(settings.get("map", "river"))
	if map_type == "random" or not MAP_TYPES.has(map_type):
		var types := ["river", "desert", "plains", "lakes"]
		map_type = types[rand(types.size())]
	max_pop = int(settings.get("pop_limit", D.game.get("max_pop", 150)))
	var sl := str(settings.get("seasons", "10"))
	season_ticks = 0 if sl == "off" or not D.game.has("seasons") else maxi(1, int(sl)) * 60 * TPS
	var start_mul: float = START_RES.get(str(settings.get("start_res", "standard")), 1.0)
	for i in plist.size():
		var p: Dictionary = plist[i]
		var civ: String = str(D.game.get("start_civ", ""))
		if not D.civs.has(civ):
			civ = p.civ if D.civs.has(p.civ) else (D.civs.keys()[0] if D.civs.size() else "")
		players.append({"peer": p.peer, "name": p.name, "slot": i, "civ": civ, "alive": true,
			"team": int(p.get("team", 0)),     # 0 = no team (everyone else is an enemy)
			"res": _empty_res(), "techs": {}, "cache": {},
			"pop": 0, "pop_cap": 0, "tech_points": 0,
			# food bookkeeping: running totals, so the HUD can show rates per minute
			"food_in": 0, "food_eaten": 0, "food_spent": 0, "upkeep_acc": 0, "upkeep_rate": 0.0, "starving": false,
			"starve_since": -1, "despair_until": 0, "no_firewood": false, "fire_acc": 0,
			"founded": false,    # has had a Village Center (from then on, losing every one is defeat)
			"stats": new_stats()})
		peer_slot[p.peer] = i
	for p in players:
		for r in D.game.get("start_resources", {}):
			p.res[r] = int(round(int(D.game.start_resources[r]) * start_mul))
		recompute(p.slot)
	_generate_map()
	_update_pop()


# ================================================================ helpers
func rand(n: int) -> int:
	rng_state = (rng_state * 1103515245 + 12345) & 0x7fffffff
	return (rng_state >> 8) % maxi(n, 1)


func idx(x: int, y: int) -> int:
	return y * N + x


func inb(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < N and y < N


func isqrt(v: int) -> int:
	return int(sqrt(float(v)))


func tile_of(e: Dictionary) -> Vector2i:
	return Vector2i(e.x / M, e.y / M)


func ent(id) -> Dictionary:
	return ents.get(id, {})


func udef(e: Dictionary) -> Dictionary:
	return D.units[e.type]


func bdef(e: Dictionary) -> Dictionary:
	return D.buildings[e.type]


func key_of(e: Dictionary) -> String:
	return ("unit:" if e.k == "u" else "building:") + e.type


func stat(e: Dictionary, s: String, dflt := 0.0) -> float:
	if e.owner < 0:
		return dflt
	var k = e.get("key")
	if k == null:
		k = key_of(e)      # built once per entity (making the string every call was slow with thousands of units)
		e.key = k
	var c: Dictionary = players[e.owner].cache.get(k, {})
	return float(c.get(s, dflt))


func pstat(slot: int, key: String, s: String, dflt := 0.0) -> float:
	return float(players[slot].cache.get(key, {}).get(s, dflt))


func max_hp(e: Dictionary) -> int:
	return int(round(stat(e, "hp", 1)))


func tags_of(e: Dictionary) -> Array:
	if e.k == "u":
		return udef(e).get("tags", [])
	if e.k == "b":
		return ["building"]
	return []


func is_military(e: Dictionary) -> bool:
	return e.k == "u" and not ("civilian" in tags_of(e))


func size_of(e: Dictionary) -> int:
	if e.k == "b":
		return int(bdef(e).get("size", 1))
	return 1


func center_milli(e: Dictionary) -> Vector2i:
	if e.k == "u":
		return Vector2i(e.x, e.y)
	var n := size_of(e)
	return Vector2i(e.tx * M + n * M / 2, e.ty * M + n * M / 2)


## Distance in milli-tiles from unit e to the nearest point of target t.
func dist_to(e: Dictionary, t: Dictionary) -> int:
	if t.k == "u":
		var dx: int = t.x - e.x
		var dy: int = t.y - e.y
		return isqrt(dx * dx + dy * dy)
	var n := size_of(t)
	var px: int = clampi(e.x, t.tx * M, (t.tx + n) * M)
	var py: int = clampi(e.y, t.ty * M, (t.ty + n) * M)
	var ex: int = px - e.x
	var ey: int = py - e.y
	return isqrt(ex * ex + ey * ey)


## Every material in the game (game.json "resources"), in display order.
## Materials the market deals in (research can't be bought, sold or given away).
func tradeable() -> Array:
	var vals: Dictionary = D.game.get("market", {}).get("values", {})
	return resources().filter(func(r): return vals.has(r))


func resources() -> Array:
	return D.game.get("resources", ["food", "wood", "clay", "metal"])


func _empty_res() -> Dictionary:
	var r := {}
	for k in resources():
		r[k] = 0
	return r


# ---------------------------------------------------------------- market
## Market prices start at each material's value (game.json "market": {"values": ...}) and drift:
## selling a material makes it cheaper, buying it makes it dearer; they creep back over time.
var prices: Dictionary = {}


func market_value(r: String) -> float:
	if not prices.has(r):
		prices[r] = float(D.game.get("market", {}).get("values", {}).get(r, 1.0))
	return prices[r]


## How much of `get_r` you receive for `n` of `give_r`.
func trade_quote(give_r: String, get_r: String, n: int) -> int:
	if give_r == get_r or n <= 0:
		return 0
	var fee := float(D.game.get("market", {}).get("keep", 0.75))
	return int(floor(n * market_value(give_r) / market_value(get_r) * fee))


func has_market(slot: int) -> bool:
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		if b.done and bdef(b).get("market", false):
			return true
	return false


func _drift_prices() -> void:
	var base: Dictionary = D.game.get("market", {}).get("values", {})
	for r in prices.keys():
		var b := float(base.get(r, 1.0))
		prices[r] = lerpf(prices[r], b, 0.05)


func can_afford(slot: int, cost: Dictionary) -> bool:
	for r in cost:
		if players[slot].res.get(r, 0) < int(cost[r]):
			return false
	return true


func pay(slot: int, cost: Dictionary, sign_value := 1) -> void:
	for r in cost:
		players[slot].res[r] = players[slot].res.get(r, 0) - sign_value * int(cost[r])
	if cost.has("food"):
		players[slot].food_spent += sign_value * int(cost.food)


func has_reqs(slot: int, reqs) -> bool:
	if reqs == null:
		return true
	for r in reqs:
		if not players[slot].techs.has(r):
			return false
	return true


## Can this player still pick a civilization, and have they earned enough points?
func can_choose_civ(slot: int) -> bool:
	var p: Dictionary = players[slot]
	return p.civ == str(D.game.get("start_civ", "")) and p.tech_points >= civ_points_needed()


func is_wanderer(slot: int) -> bool:
	return players[slot].civ == str(D.game.get("start_civ", ""))


func civ_points_needed() -> int:
	return int(D.game.get("civ_unlock_points", 500))


func tech_allowed(slot: int, tech: String) -> bool:
	var td: Dictionary = D.techs.get(tech, {})
	return not td.has("civ") or td.civ == players[slot].civ


func emit_event(slot: int, msg: String) -> void:
	events.append({"slot": slot, "msg": msg})


# ================================================================ stats & techs
func recompute(slot: int) -> void:
	var p: Dictionary = players[slot]
	var old: Dictionary = p.cache
	var c := {}
	for t in D.units:
		var d: Dictionary = D.units[t]
		c["unit:" + t] = {
			"hp": float(d.get("hp", 10)), "attack": float(d.get("attack", 0)), "armor": float(d.get("armor", 0)),
			"range": float(d.get("range", 1)), "speed": float(d.get("speed", 1)),
			"attack_cooldown": float(d.get("attack_cooldown", 1.5)), "train_time": float(d.get("train_time", 10)),
			"gather_rate": float(d.get("gather_rate", 1)), "carry": float(d.get("carry", 0)),
			"build_rate": 1.0, "gather_food": 1.0, "gather_wood": 1.0, "gather_clay": 1.0, "gather_metal": 1.0,
			"heal_per_second": float(d.get("heal_per_second", 0)), "pop": float(d.get("pop", 1)),
			"cost_mul": 1.0, "upkeep": float(d.get("upkeep", 0)),
		}
	for t in D.buildings:
		var d: Dictionary = D.buildings[t]
		c["building:" + t] = {
			"hp": float(d.get("hp", 100)), "armor": float(d.get("armor", 0)), "attack": float(d.get("attack", 0)),
			"range": float(d.get("range", 0)), "attack_cooldown": float(d.get("attack_cooldown", 2)),
			"build_time": float(d.get("build_time", 20)), "pop_provided": float(d.get("pop_provided", 0)),
			"resource_amount": float(d.get("resource", {}).get("amount", 0)),
			"farm_rate": 1.0,   # how fast food comes off this field (upgrades raise it)
			"cost_mul": 1.0,
		}
	var effs: Array = []
	if D.civs.has(p.civ):
		effs.append_array(D.civs[p.civ].get("effects", []))
	for tech in p.techs:
		if D.techs.has(tech):
			effs.append_array(D.techs[tech].get("effects", []))
	if p.get("starving", false):
		effs.append_array(D.game.get("starving_effects", []))
	if int(p.get("despair_until", 0)) > tick:
		effs.append_array(D.game.get("hunger", {}).get("despair_effects", []))
	var sd := season_def()
	if not sd.is_empty():
		effs.append_array(sd.get("effects", []))
	for id in ruins_of(slot):
		effs.append_array(bdef(ents[id]).get("ruin", {}).get("effects", []))
	for e in effs:
		var target: String = str(e.get("target", ""))
		var s: String = str(e.get("stat", ""))
		for k in c:
			if _matches(target, k):
				var v: float = float(c[k].get(s, 0.0 if e.has("add") else 1.0))
				if e.has("add"):
					v += float(e.add)
				if e.has("mul"):
					v *= float(e.mul)
				c[k][s] = v
	p.cache = c
	if old.size() > 0:
		for id in active:
			var x: Dictionary = ents[id]
			if x.owner == slot and x.k != "r":
				var k := key_of(x)
				var dh := int(round(c[k].hp)) - int(round(old[k].hp))
				if dh > 0:
					x.hp += dh


func _matches(target: String, key: String) -> bool:
	if target.begins_with("tag:"):
		if key.begins_with("building:"):
			return target.substr(4) in D.buildings.get(key.substr(9), {}).get("tags", [])
		if not key.begins_with("unit:"):
			return false
		return target.substr(4) in D.units[key.substr(5)].get("tags", [])
	if target == "unit:*":
		return key.begins_with("unit:")
	if target == "building:*":
		return key.begins_with("building:")
	return target == key


# ================================================================ map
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
			var v := 6.0 + 94.0 * exp(-(d - 1) / 13.0)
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


## How fast a farm grows on this soil: never below 20% (on 0% soil), up to 150% on 100% soil.
const SOIL_MIN_OUTPUT := 0.2
const SOIL_MAX_OUTPUT := 1.5

func soil_mul(s: int) -> float:
	return SOIL_MIN_OUTPUT + (SOIL_MAX_OUTPUT - SOIL_MIN_OUTPUT) * clampi(s, 0, 100) / 100.0


static func soil_name(s: int) -> String:
	return ["Poor", "Thin", "Average", "Good", "Rich"][clampi(s / 20, 0, 4)]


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
		_:
			_gen_river()

	# start points spread evenly around the edge of the map, then make sure they're dry
	var inset := maxi(6, N / 9)
	var L := N - 1 - 2 * inset
	var ring := 4 * L
	var offset := rand(ring)
	for p in players:
		var t: int = (offset + p.slot * ring / players.size()) % ring
		var side := t / L
		var d := t % L
		var sx: int
		var sy: int
		match side:
			0:
				sx = inset + d; sy = inset
			1:
				sx = N - 1 - inset; sy = inset + d
			2:
				sx = N - 1 - inset - d; sy = N - 1 - inset
			_:
				sx = inset; sy = N - 1 - inset - d
		var dry := _dry_spot(sx, sy, inset)
		sx = dry.x
		sy = dry.y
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

	_ensure_connected()
	_generate_soil()

	var rich: Array = RICHNESS.get(str(settings.get("resources", "normal")), [1.0, 1.0])
	amount_mul = rich[1]
	var type_mul: Dictionary = {
		"desert": {"palm": 0.7, "cedar": 0.0, "bush": 0.5, "clay": 1.6, "metal": 1.6},
		"plains": {"palm": 1.0, "cedar": 1.8, "bush": 2.2, "clay": 0.8, "metal": 0.7},
		"lakes": {"palm": 1.3, "cedar": 0.8, "bush": 1.3, "clay": 1.2, "metal": 1.0},
	}.get(map_type, {})

	var g: Dictionary = D.game
	for p in players:
		var st: Vector2i = start_tiles[p.slot]
		for b in g.get("start_buildings", ["town_center"]):
			if D.buildings.has(b):
				spawn_building(p.slot, b, st.x - 1, st.y - 1, true)
		var su: Dictionary = g.get("start_units", {"villager": 3})
		for u in su:
			if D.units.has(u):
				for i in int(su[u]):
					var spots8 := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
						Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]
					var placed_n: int = 0
					for q in order:
						if ents[q].k == "u" and ents[q].owner == p.slot:
							placed_n += 1
					var off: Vector2i = spots8[placed_n % spots8.size()] * (1 + placed_n / spots8.size())
					var t := nearest_free(st + off, 6)
					spawn_unit(p.slot, u, t.x, t.y)
		var near: Dictionary = g.get("map_resources", {}).get("near_start", {})
		var dirs := [[1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1], [0, -1], [1, -1]]
		var used_dirs := []
		for r in near:
			if not D.resources.has(r):
				continue
			var cnt := int(near[r])
			# cluster each type in its own direction 6-9 tiles away
			var ang := rand(8)
			while ang in used_dirs and used_dirs.size() < 8:
				ang = (ang + 3) % 8
			used_dirs.append(ang)
			var dist := 6 + rand(3)
			var dv: Array = dirs[ang]
			var spins := 0
			while spins < 8 and not (st.x + dv[0] * dist >= 3 and st.x + dv[0] * dist < N - 3 and st.y + dv[1] * dist >= 3 and st.y + dv[1] * dist < N - 3):
				ang = (ang + 1) % 8
				dv = dirs[ang]
				spins += 1
			var cx: int = st.x + dv[0] * dist
			var cy: int = st.y + dv[1] * dist
			var placed := 0
			var tries := 0
			while placed < cnt and tries < 200:
				tries += 1
				var x := cx + rand(5) - 2
				var y := cy + rand(5) - 2
				if _free_for_resource(x, y, 3):
					spawn_resource(r, x, y)
					placed += 1
	var sc: Dictionary = g.get("map_resources", {}).get("scattered", {})
	for r in sc:
		if not D.resources.has(r):
			continue
		var cnt := int(round(float(sc[r]) * N * N / 4096.0 * rich[0] * float(type_mul.get(r, 1.0))))
		var tries := 0
		var placed := 0
		while placed < cnt and tries < cnt * 30:
			tries += 1
			var x := rand(N)
			var y := rand(N)
			if not _free_for_resource(x, y, 10):
				continue
			# desert life gathers around water
			if map_type == "desert" and r in ["palm", "bush"] and not _water_near(x, y, 4):
				continue
			spawn_resource(r, x, y)
			placed += 1
			if D.resources[r].type == "wood":
				for k in 3:
					var x2 := x + rand(3) - 1
					var y2 := y + rand(3) - 1
					if _free_for_resource(x2, y2, 10):
						spawn_resource(r, x2, y2)
						placed += 1
	_place_ruins()


## Abandoned buildings: every kind once per 64x64 of map, away from the start points and from each
## other, each with clear ground around it so an Outpost can go right beside it.
func _place_ruins() -> void:
	var cfg: Dictionary = D.game.get("ruins", {})
	var kinds := []
	for b in D.buildings:
		if D.buildings[b].has("ruin"):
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
	var spots := []
	for kind in want:
		# small or crowded maps: ease off on the spacing until it fits
		var placed := false
		for ease in 4:
			var ms := maxi(7, min_start - ease * 2)
			var spc := maxi(4, spacing - ease * 2)
			for tries in 500:
				var x := 3 + rand(N - 8)
				var y := 3 + rand(N - 8)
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
					r.claim = -1
					r.site = 0
					ruins.append(r.id)
					spots.append(Vector2i(x, y))
					placed = true
				break
			if placed:
				break


## The ruin an Outpost on this tile would claim: the nearest one within reach with no outpost yet.
func ruin_for_outpost(tx: int, ty: int) -> Dictionary:
	var reach := int(D.game.get("ruins", {}).get("claim_range", 2))
	var best := {}
	var bd := 1 << 30
	for id in ruins:
		var r: Dictionary = ents.get(id, {})
		if r.is_empty() or not ent(int(r.get("site", 0))).is_empty():
			continue
		var n := size_of(r)
		var dx := maxi(maxi(r.tx - tx, tx - (r.tx + n - 1)), 0)
		var dy := maxi(maxi(r.ty - ty, ty - (r.ty + n - 1)), 0)
		var d := maxi(dx, dy)
		if d <= reach and d < bd:
			bd = d
			best = r
	return best


## The ruins a player holds (has a finished Outpost beside).
func ruins_of(slot: int) -> Array:
	return ruins.filter(func(id): return ents.has(id) and int(ents[id].get("claim", -1)) == slot)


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
				if inb(t.x, t.y) and terrain[idx(t.x, t.y)] == 3:
					terrain[idx(t.x, t.y)] = 2
					astar.set_point_solid(t, false)


# ---- map types
func _gen_river() -> void:
	terrain.fill(0)
	for _b in N * N / 180:
		_blob(rand(N), rand(N), 2 + rand(4), 1)
	for _b in N * N / 500:
		_blob(rand(N), rand(N), 1 + rand(3), 2)
	var river_x := []
	var rx := N / 2
	for y in N:
		rx = clampi(rx + rand(3) - 1, N / 2 - 4, N / 2 + 3)
		river_x.append(rx)
		for w in 2:
			terrain[idx(rx + w, y)] = 3
	var fords := maxi(4, N / 16)
	for k in fords:
		var fy := N * (k * 2 + 1) / (fords * 2) + rand(3) - 1
		for yy in range(fy - 1, fy + 2):
			if yy >= 0 and yy < N:
				for xx in range(river_x[yy] - 1, river_x[yy] + 3):
					if inb(xx, yy) and terrain[idx(xx, yy)] == 3:
						terrain[idx(xx, yy)] = 2


func _gen_desert() -> void:
	terrain.fill(1)
	for _b in N * N / 400:
		_blob(rand(N), rand(N), 1 + rand(3), 2)
	# oases: a pond ringed with grass
	for k in maxi(4, N * N / 900):
		var cx := 6 + rand(N - 12)
		var cy := 6 + rand(N - 12)
		_blob(cx, cy, 4 + rand(3), 0)
		_blob(cx, cy, 1 + rand(2), 3)


func _gen_plains() -> void:
	terrain.fill(0)
	for _b in N * N / 600:
		_blob(rand(N), rand(N), 1 + rand(3), 1)
	for _b in N * N / 400:
		_blob(rand(N), rand(N), 1 + rand(2), 2)
	# two thin streams with plenty of crossings
	for s in 2:
		var x := N / 3 + s * N / 3 + rand(5) - 2
		for y in N:
			x = clampi(x + rand(3) - 1, 4, N - 5)
			if (y + s * 5) % 9 > 1:
				terrain[idx(x, y)] = 3


func _gen_lakes() -> void:
	terrain.fill(0)
	for _b in N * N / 220:
		_blob(rand(N), rand(N), 2 + rand(3), 1)
	var r := maxi(5, N / 8)
	for cy in [N / 3, N - N / 3]:
		var cx := N / 2 + rand(5) - 2
		_blob(cx, cy, r + 2, 1)          # sandy shore
		_blob(cx, cy, r, 3)
		for k in 4:
			_blob(cx + rand(r) - r / 2, cy + rand(r) - r / 2, r / 2, 3)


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


# ================================================================ occupancy
func area_free(tx: int, ty: int, n: int) -> bool:
	for y in range(ty, ty + n):
		for x in range(tx, tx + n):
			if not inb(x, y) or terrain[idx(x, y)] == 3 or occ[idx(x, y)] != 0:
				return false
	return true


func _occupy(tx: int, ty: int, n: int, id: int) -> void:
	for y in range(ty, ty + n):
		for x in range(tx, tx + n):
			occ[idx(x, y)] = id
			astar.set_point_solid(Vector2i(x, y), id != 0 or terrain[idx(x, y)] == 3)
			for side in side_grids:
				side_grids[side].set_point_solid(Vector2i(x, y), _solid_for(side, x, y, id))


# ---- gates: each side (a team, or a player on their own) that owns a gate gets its own path grid,
# in which its own gates are open. Everyone else's grid has them as solid as any wall.
var side_grids := {}


func _solid_for(side, x: int, y: int, id: int) -> bool:
	if terrain[idx(x, y)] == 3:
		return true
	if id == 0:
		return false
	var e: Dictionary = ents.get(id, {})
	if not e.is_empty() and e.k == "b" and e.owner >= 0 and bdef(e).get("gate", false) and side_of(e.owner) == side:
		return false
	return true


func _new_side_grid(side) -> void:
	var g := AStarGrid2D.new()
	g.region = astar.region
	g.cell_size = astar.cell_size
	g.diagonal_mode = astar.diagonal_mode
	g.default_compute_heuristic = astar.default_compute_heuristic
	g.default_estimate_heuristic = astar.default_estimate_heuristic
	g.update()
	for y in N:
		for x in N:
			if astar.is_point_solid(Vector2i(x, y)):
				g.set_point_solid(Vector2i(x, y), _solid_for(side, x, y, occ[idx(x, y)]))
	side_grids[side] = g


func grid_for(slot: int) -> AStarGrid2D:
	if slot < 0 or side_grids.is_empty():
		return astar
	return side_grids.get(side_of(slot), astar)


## Can a unit of this player stand on / walk through this tile? (their own side's gates are open)
func walkable_for(slot: int, t: Vector2i) -> bool:
	return inb(t.x, t.y) and not grid_for(slot).is_point_solid(t)


func walkable(t: Vector2i) -> bool:
	return inb(t.x, t.y) and not astar.is_point_solid(t)


func nearest_free(from: Vector2i, max_r := 20, slot := -1) -> Vector2i:
	if slot >= 0:
		if walkable_for(slot, from):
			return from
		for r in range(1, max_r + 1):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if maxi(absi(dx), absi(dy)) == r and walkable_for(slot, Vector2i(from.x + dx, from.y + dy)):
						return Vector2i(from.x + dx, from.y + dy)
		return from
	if walkable(from):
		return from
	for r in range(1, max_r + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t := Vector2i(from.x + dx, from.y + dy)
				if walkable(t):
					return t
	return from


## Can this unit construct this building type? (unit "builds" list, building "built_by" tags)
func can_unit_build(u: Dictionary, type: String) -> bool:
	var ud: Dictionary = udef(u)
	if not ud.get("can_build", false):
		return false
	if ud.has("builds") and not type in ud.builds:
		return false
	var bd: Dictionary = D.buildings.get(type, {})
	if bd.has("built_by"):
		for tag in bd.built_by:
			if tag in ud.get("tags", []):
				return true
		return false
	return true


## Running totals for the end-of-game scoreboard.
static func new_stats() -> Dictionary:
	return {"gathered": {}, "made": {}, "research": 0, "villagers_trained": 0, "troops_trained": 0,
		"villagers_killed": 0, "troops_killed": 0, "buildings_destroyed": 0, "buildings_built": 0,
		"units_lost": 0, "buildings_lost": 0, "starved": 0, "eaten": 0}


func stat_add(slot: int, key: String, n := 1) -> void:
	if slot < 0 or slot >= players.size():
		return
	var st: Dictionary = players[slot].stats
	st[key] = int(st.get(key, 0)) + n


func stat_res(slot: int, key: String, r: String, n: int) -> void:
	if slot < 0 or slot >= players.size() or n <= 0:
		return
	var d: Dictionary = players[slot].stats[key]
	d[r] = int(d.get(r, 0)) + n


func has_capital(slot: int) -> bool:
	for id in buildings_of(slot):
		if bdef(ents[id]).get("is_capital", false):
			return true
	return false


## Cost to place a building now (a building marked first_free costs nothing until you own one).
func build_cost(slot: int, type: String) -> Dictionary:
	var bd: Dictionary = D.buildings.get(type, {})
	if bd.get("first_free", false) and bd.get("is_capital", false) and not has_capital(slot):
		return {}
	return _scaled(bd.get("cost", {}), pstat(slot, "building:" + type, "cost_mul", 1.0))


## Unit cost after upgrades that make units cheaper.
func unit_cost(slot: int, type: String) -> Dictionary:
	return _scaled(D.units.get(type, {}).get("cost", {}), pstat(slot, "unit:" + type, "cost_mul", 1.0))


func _scaled(cost: Dictionary, mul: float) -> Dictionary:
	if is_equal_approx(mul, 1.0):
		return cost
	var out := {}
	for r in cost:
		out[r] = int(round(int(cost[r]) * mul))
	return out


func can_place(slot: int, type: String, tx: int, ty: int) -> bool:
	if not D.buildings.has(type):
		return false
	var d: Dictionary = D.buildings[type]
	if not has_reqs(slot, d.get("requires", [])):
		return false
	if d.has("limit") and slot >= 0 and count_of(slot, type) >= int(d.limit):
		return false
	# gates are two tiles wide: both have to be free ground or your own wall
	if int(d.get("span", 1)) > 1:
		return gate_tiles(slot, type, tx, ty).size() == 2 or gate_tiles(slot, type, tx, ty, 1).size() == 2
	# gates and towers can go onto a piece of your own wall (it's replaced)
	if d.get("on_wall", false) and int(d.get("size", 1)) == 1 and not wall_piece_at(slot, tx, ty).is_empty():
		return true
	if d.get("needs_ruin", false):
		return area_free(tx, ty, int(d.get("size", 1))) and not ruin_for_outpost(tx, ty).is_empty()
	return area_free(tx, ty, int(d.get("size", 1)))


## Research this building writes per minute (finished buildings only).
func research_rate(b: Dictionary) -> float:
	if b.k != "b" or not b.done:
		return 0.0
	var d: Dictionary = bdef(b)
	return float(d.get("research_per_min", 0.0)) + float(d.get("research_per_worker", 0.0)) * b.get("garrison", []).size()


## Research a player writes per minute, all buildings together.
func research_per_min(slot: int) -> float:
	var t := 0.0
	for id in buildings_of(slot):
		t += research_rate(ents[id])
	return t


## How many of this building a player has (finished or going up).
func count_of(slot: int, type: String) -> int:
	return buildings_of(slot).filter(func(id): return ents[id].type == type).size()


## The two tiles a gate placed at (tx, ty) would take, in order (or [] if it doesn't fit). On a wall it
## runs along the wall (into the next piece, or the one before); on open ground across x, or along y
## when turned (rot 1).
func gate_tiles(slot: int, type: String, tx: int, ty: int, rot := 0) -> Array:
	var on_wall := not wall_piece_at(slot, tx, ty).is_empty()
	var free_here := area_free(tx, ty, 1)
	if not on_wall and not free_here:
		return []
	var axes := [Vector2i(1, 0), Vector2i(0, 1)]
	if on_wall:
		# the way the wall runs here
		var along_y: bool = not wall_at_any(slot, tx + 1, ty) and not wall_at_any(slot, tx - 1, ty) \
			and (wall_at_any(slot, tx, ty + 1) or wall_at_any(slot, tx, ty - 1))
		axes = [Vector2i(0, 1)] if along_y else [Vector2i(1, 0)]
	elif rot == 1:
		axes = [Vector2i(0, 1)]
	else:
		axes = [Vector2i(1, 0)]
	for ax in axes:
		for dir in [1, -1]:
			var o: Vector2i = Vector2i(tx, ty) + ax * dir
			var fits := (not wall_piece_at(slot, o.x, o.y).is_empty()) if on_wall else area_free(o.x, o.y, 1)
			if fits:
				return [Vector2i(tx, ty), o] if dir == 1 else [o, Vector2i(tx, ty)]
	return []


## Any wall-type building of this player's (wall, gate or tower) on this tile?
func wall_at_any(slot: int, tx: int, ty: int) -> bool:
	if not inb(tx, ty):
		return false
	var w := ent(occ[idx(tx, ty)])
	return not w.is_empty() and w.k == "b" and w.owner == slot and bdef(w).get("wall", false)


## A plain wall piece (not a gate or tower) of this player's on this tile, or {}.
func wall_piece_at(slot: int, tx: int, ty: int) -> Dictionary:
	if not inb(tx, ty):
		return {}
	var w := ent(occ[idx(tx, ty)])
	if w.is_empty() or w.k != "b" or w.owner != slot or not bdef(w).get("line", false):
		return {}
	return w


# ================================================================ spawning
func _add(e: Dictionary) -> Dictionary:
	e.id = next_id
	next_id += 1
	ents[e.id] = e
	order.append(e.id)
	if e.k != "r":
		active.append(e.id)
	return e


func _cell_of(e: Dictionary) -> Vector2i:
	var c := center_milli(e)
	return Vector2i(c.x / (CELL * M), c.y / (CELL * M))


func _index_add(e: Dictionary) -> void:
	if e.k == "b":
		var key := _cell_of(e)
		if not _bgrid.has(key):
			_bgrid[key] = []
		_bgrid[key].append(e.id)
		if not _owned_b.has(e.owner):
			_owned_b[e.owner] = []
		_owned_b[e.owner].append(e.id)
	elif e.k == "r":
		if not _rgrid.has(e.rtype):
			_rgrid[e.rtype] = {}
		var key := _cell_of(e)
		if not _rgrid[e.rtype].has(key):
			_rgrid[e.rtype][key] = []
		_rgrid[e.rtype][key].append(e.id)


func _index_remove(e: Dictionary) -> void:
	if e.k == "b":
		var key := _cell_of(e)
		if _bgrid.has(key):
			_bgrid[key].erase(e.id)
		if _owned_b.has(e.owner):
			_owned_b[e.owner].erase(e.id)
	elif e.k == "r" and _rgrid.has(e.rtype):
		var key := _cell_of(e)
		if _rgrid[e.rtype].has(key):
			_rgrid[e.rtype][key].erase(e.id)


## Buildings owned by a player (in creation order).
func buildings_of(slot: int) -> Array:
	return _owned_b.get(slot, [])


## Nearest resource node of a type to a point (milli-tiles), within max_tiles. Ties go to the lower id.
func nearest_resource(from: Vector2i, rtype: String, max_tiles: int, pred := Callable()) -> Dictionary:
	var cells: Dictionary = _rgrid.get(rtype, {})
	if cells.is_empty():
		return {}
	var cx := from.x / (CELL * M)
	var cy := from.y / (CELL * M)
	var best := {}
	var best_d := (max_tiles * M) * (max_tiles * M) + 1
	var max_r := max_tiles / CELL + 1
	for r in range(0, max_r + 1):
		# once something is found, one more ring can still hold a closer node; stop after that
		if not best.is_empty() and (r - 1) * CELL * M > isqrt(best_d):
			break
		for gy in range(cy - r, cy + r + 1):
			for gx in range(cx - r, cx + r + 1):
				if maxi(absi(gx - cx), absi(gy - cy)) != r:
					continue
				for id in cells.get(Vector2i(gx, gy), []):
					var t: Dictionary = ents.get(id, {})
					if t.is_empty() or (pred.is_valid() and not pred.call(t)):
						continue
					var dx: int = t.tx * M + M / 2 - from.x
					var dy: int = t.ty * M + M / 2 - from.y
					var d := dx * dx + dy * dy
					if d < best_d or (d == best_d and t.id < best.id):
						best_d = d
						best = t
	return best


func spawn_unit(slot: int, type: String, tx: int, ty: int) -> Dictionary:
	var e := {"k": "u", "type": type, "owner": slot, "x": tx * M + M / 2, "y": ty * M + M / 2,
		"st": "idle", "tgt": 0, "path": [], "pi": 0, "goal": Vector2i(tx, ty), "cd": 0, "timer": 0,
		"carry_t": "", "carry_n": 0, "face": 1, "act_tick": -100, "heal_acc": 0, "waiting": false,
		"bq": []}   # building sites still to build after the current one (shift-placed)
	_add(e)
	e.hp = max_hp(e)
	return e


func spawn_building(slot: int, type: String, tx: int, ty: int, done: bool) -> Dictionary:
	var d: Dictionary = D.buildings[type]
	var n := int(d.get("size", 1))
	if not area_free(tx, ty, n):
		return {}
	var e := {"k": "b", "type": type, "owner": slot, "tx": tx, "ty": ty, "done": done, "prog": 0,
		"queue": [], "qprog": 0, "rally": Vector2i(-1, -1), "cd": 0, "amount": 0}
	if d.has("resource"):
		e.soil = soil_of_area(tx, ty, n)
	_add(e)
	_index_add(e)
	if d.get("gate", false) and slot >= 0 and not side_grids.has(side_of(slot)):
		_new_side_grid(side_of(slot))
	if d.get("needs_ruin", false):
		var rn := ruin_for_outpost(tx, ty)
		if not rn.is_empty():
			rn.site = e.id
			e.ruin = rn.id
	_occupy(tx, ty, n, e.id)
	_nudge_units(tx, ty, n)
	if done:
		e.hp = max_hp(e)
		_on_complete(e, false)
	else:
		e.hp = 1
	return e


func spawn_resource(type: String, tx: int, ty: int) -> Dictionary:
	var d: Dictionary = D.resources[type]
	var e := {"k": "r", "type": type, "owner": -1, "tx": tx, "ty": ty, "rtype": d.get("type", "wood"),
		"amount": int(round(int(d.get("amount", 100)) * amount_mul)), "hp": 1, "var": rand(d.get("sprites", [""]).size()),
		"alive": d.get("huntable", false)}
	_add(e)
	_index_add(e)
	_occupy(tx, ty, 1, e.id)
	return e


func _nudge_units(tx: int, ty: int, n: int) -> void:
	for id in active:
		var e: Dictionary = ents[id]
		if e.k != "u":
			continue
		var t := tile_of(e)
		if t.x >= tx and t.x < tx + n and t.y >= ty and t.y < ty + n:
			var f := nearest_free(t)
			e.x = f.x * M + M / 2
			e.y = f.y * M + M / 2
			e.path = []


func kill(e: Dictionary) -> void:
	if not ents.has(e.id):
		return
	ents.erase(e.id)
	# half a gate can't stand on its own
	var mate = ents.get(int(e.get("pair", 0)))
	if mate != null:
		mate.erase("pair")
		e.erase("pair")
		kill(mate)
	order.erase(e.id)
	if e.k != "r":
		active.erase(e.id)
	_index_remove(e)
	if e.k != "u":
		var n := size_of(e)
		_occupy(e.tx, e.ty, n, 0)
	if e.k == "b" and e.get("garrison", []).size() > 0:
		eject(e)          # the tower falls: the archers climb out
	var rn := ent(int(e.get("ruin", 0)))
	if not rn.is_empty():
		rn.site = 0
		if int(rn.get("claim", -1)) == e.owner and e.owner >= 0:
			rn.claim = -1
			recompute(e.owner)
			emit_event(e.owner, "Your Outpost fell: you lost the %s (%s)." % [bdef(rn).get("name", ""), bdef(rn).ruin.get("bonus", "")])
	if e.k == "b" and e.done and e.owner >= 0:
		_update_pop()


## Both halves of a gate: g0 on the first tile, g1 on the second. They're built, upgraded and
## destroyed together; g1 (the one in front) draws the whole wide gate. Returns g0.
func _spawn_gate(slot: int, type: String, tiles: Array, done: bool) -> Dictionary:
	for t in tiles:
		var w := wall_piece_at(slot, t.x, t.y)
		if not w.is_empty():
			kill(w)
	var g0 := spawn_building(slot, type, tiles[0].x, tiles[0].y, done)
	var g1 := spawn_building(slot, type, tiles[1].x, tiles[1].y, done)
	g0.pair = g1.id
	g1.pair = g0.id
	g1.gfront = true
	g0.gaxis = 0 if tiles[1].x != tiles[0].x else 1
	g1.gaxis = g0.gaxis
	return g0


## The scoreboard: who killed what, who lost what.
func _count_death(t: Dictionary) -> void:
	var by := int(t.get("killer", -1))
	if t.k == "u":
		stat_add(t.owner, "units_lost")
		if by >= 0 and by != t.owner:
			stat_add(by, "troops_killed" if is_military(t) else "villagers_killed")
	elif t.k == "b" and t.owner >= 0:
		stat_add(t.owner, "buildings_lost")
		if by >= 0 and by != t.owner:
			stat_add(by, "buildings_destroyed")


func _on_complete(b: Dictionary, announce := true) -> void:
	b.done = true
	var mate = ents.get(int(b.get("pair", 0)))
	if mate != null and not mate.done:
		mate.prog = b.prog
		_on_complete(mate, false)
	if announce:
		stat_add(b.owner, "buildings_built")
	b.hp = max_hp(b)
	var d: Dictionary = bdef(b)
	# an Outpost finished beside a ruin: its bonus is yours while the outpost stands
	var rn := ent(int(b.get("ruin", 0)))
	if not rn.is_empty() and b.owner >= 0:
		rn.claim = b.owner
		recompute(b.owner)
		emit_event(b.owner, "Your Outpost claimed the %s: %s." % [bdef(rn).get("name", ""), bdef(rn).ruin.get("bonus", "")])
	if d.has("resource"):
		b.amount = int(round(stat(b, "resource_amount", 0)))
	_update_pop()
	if announce:
		emit_event(b.owner, "%s finished." % d.get("name", b.type))


func _update_pop() -> void:
	for p in players:
		p.pop = 0
		p.pop_cap = 0
	for id in active:
		var e: Dictionary = ents[id]
		if e.owner < 0:
			continue
		if e.k == "u":
			players[e.owner].pop += int(stat(e, "pop", 1))
		elif e.k == "b" and e.done:
			players[e.owner].pop_cap += int(stat(e, "pop_provided", 0))
			for u in e.get("garrison", []):
				players[e.owner].pop += int(stat(u, "pop", 1))
	var mx := max_pop
	for p in players:
		p.pop_cap = mini(p.pop_cap, mx)


# ================================================================ movement
func set_path(e: Dictionary, goal: Vector2i) -> bool:
	var start := tile_of(e)
	var sl: int = e.owner
	if not walkable_for(sl, start):
		start = nearest_free(start, 4, sl)
	if not walkable_for(sl, goal):
		goal = nearest_free(goal, 8, sl)
	e.goal = goal
	if start == goal:
		e.path = [goal]
		e.pi = 0
		return true
	var p: Array = grid_for(sl).get_id_path(start, goal, true)
	if p.is_empty():
		e.path = []
		return false
	e.path = p
	e.pi = 1
	return true


## Moves one tick along the path. Returns true when the path is finished.
func step_move(e: Dictionary) -> bool:
	if e.pi >= e.path.size():
		return true
	var nxt: Vector2i = e.path[e.pi]
	if not walkable_for(e.owner, nxt) and e.pi < e.path.size() - 1:
		set_path(e, e.goal)
		return e.path.is_empty()
	var tx: int = nxt.x * M + M / 2
	var ty: int = nxt.y * M + M / 2
	var dx: int = tx - e.x
	var dy: int = ty - e.y
	var dist := isqrt(dx * dx + dy * dy)
	# walking speed: refreshed once a second (upgrades, hunger, cold change it), not worked out every step
	var spd: int = e.get("spd", 0)
	if spd <= 0 or (tick + e.id) % TPS == 0:
		spd = maxi(1, int(round(stat(e, "speed", 1) * cold_mul(e, "speed") * M / TPS)))
		e.spd = spd
	if dx - dy != 0:
		e.face = 1 if dx - dy > 0 else -1
	if dist <= spd:
		e.x = tx
		e.y = ty
		e.pi += 1
		return e.pi >= e.path.size()
	e.x += dx * spd / dist
	e.y += dy * spd / dist
	return false


## The walkable tile next to t that is closest to unit e.
func approach_tile(e: Dictionary, t: Dictionary) -> Vector2i:
	if t.k == "u":
		return tile_of(t)
	var n := size_of(t)
	var best := Vector2i(-1, -1)
	var best_d := 1 << 60
	for y in range(t.ty - 1, t.ty + n + 1):
		for x in range(t.tx - 1, t.tx + n + 1):
			if x >= t.tx and x < t.tx + n and y >= t.ty and y < t.ty + n:
				continue
			var c := Vector2i(x, y)
			if not walkable_for(e.owner, c):
				continue
			var dx: int = x * M + M / 2 - e.x
			var dy: int = y * M + M / 2 - e.y
			var dd := dx * dx + dy * dy
			if dd < best_d:
				best_d = dd
				best = c
	if best.x < 0:
		return nearest_free(Vector2i(t.tx, t.ty), 6)
	return best


func _move_near(e: Dictionary, t: Dictionary) -> void:
	# the target stands still: plan the route once. Only plan again if the route ran out or failed,
	# and then no more than once a second (a blocked route is re-planned by step_move as it walks).
	if (e.path.is_empty() or e.pi >= e.path.size()) and tick >= int(e.get("repath_at", 0)):
		set_path(e, approach_tile(e, t))
		e.repath_at = tick + TPS
	step_move(e)


# ================================================================ commands
func apply_cmd(peer: int, c: Dictionary) -> void:
	if not peer_slot.has(peer):
		return
	var slot: int = peer_slot[peer]
	if not players[slot].alive:
		return
	var t: String = str(c.get("t", ""))
	var us := _own_units(slot, c.get("ids", []))
	# any new order (except queueing another building) forgets the villager's build list
	if t in ["move", "stop", "gather", "attack", "work"] or (t == "build" and not c.get("q", false)):
		for u in us:
			u.bq = []
	# any order you give yourself replaces a call to arms (they won't wander back to the old job)
	if t in ["move", "stop", "gather", "attack", "work", "build", "wall", "garrison"]:
		for u in us:
			u.prev = {}
	match t:
		"move":
			var dest := Vector2i(int(c.x), int(c.y))
			var spots := _formation(dest, us.size())
			for i in us.size():
				var u: Dictionary = us[i]
				u.st = "move"
				u.tgt = 0
				set_path(u, spots[i])
		"stop":
			for u in us:
				u.st = "idle"
				u.path = []
		"attack":
			var tg := ent(int(c.tgt))
			if tg.is_empty() or not is_enemy(slot, tg.owner):
				return
			for u in us:
				u.st = "attack"
				u.tgt = tg.id
				u.path = []
		"gather":
			var tg := ent(int(c.tgt))
			if tg.is_empty():
				return
			for u in us:
				if udef(u).get("carry", 0) > 0:
					u.st = "gather"
					u.tgt = tg.id
					u.path = []
					u.timer = 0
					u.erase("field")
					u.erase("wx")
		"work":
			var tg := ent(int(c.tgt))
			if tg.is_empty() or tg.k != "b" or tg.owner != slot:
				return
			for u in us:
				if udef(u).get("can_build", false):
					u.st = "build"
					u.tgt = tg.id
					u.path = []
		"build":
			var bt: String = str(c.get("b", ""))
			if not D.buildings.has(bt) or D.buildings[bt].has("ruin"):
				return
			var builders := us.filter(func(u): return can_unit_build(u, bt))
			if builders.is_empty():
				return
			var cost: Dictionary = build_cost(slot, bt)
			if not can_place(slot, bt, int(c.x), int(c.y)) or not can_afford(slot, cost):
				return
			# a gate: two tiles, worked out before anything is pulled down
			var gt: Array = []
			if int(D.buildings[bt].get("span", 1)) > 1:
				var gr := int(c.get("r", 0)) & 1
				gt = gate_tiles(slot, bt, int(c.x), int(c.y), gr)
				if gt.size() < 2:
					gt = gate_tiles(slot, bt, int(c.x), int(c.y), 1 - gr)
			pay(slot, cost)
			var old := wall_piece_at(slot, int(c.x), int(c.y)) if D.buildings[bt].get("on_wall", false) else {}
			if not old.is_empty():
				kill(old)
			var b: Dictionary
			if gt.size() == 2:
				b = _spawn_gate(slot, bt, gt, false)
			else:
				b = spawn_building(slot, bt, int(c.x), int(c.y), false)
			# which way it faces (0 or 1: the picture mirrored), chosen with R while placing
			if int(c.get("r", 0)) & 1 and not D.buildings[bt].get("line", false) and not D.buildings[bt].has("connect_sprites"):
				b.rot = 1
			for u in builders:
				# shift-placed while already building: add it to the list, build it next
				if c.get("q", false) and u.st == "build" and _is_site(u, ent(u.tgt)):
					u.bq.append(b.id)
					continue
				u.st = "build"
				u.tgt = b.id
				u.path = []
		"to_arms":
			# call to arms: villagers drop what they're doing and fight the nearest enemies, then go
			# back to work once it's clear. {ids} = these villagers, or {all: true} = every villager.
			var who := us
			if c.get("all", false):
				who = []
				for id in active:
					var e: Dictionary = ents[id]
					if e.k == "u" and e.owner == slot:
						who.append(e)
			var called := 0
			for u in who:
				if not "civilian" in udef(u).get("tags", []) or int(udef(u).get("carry", 0)) <= 0:
					continue
				var foe := _find_enemy(u, ARMS_RADIUS * M, true)
				if foe.is_empty():
					continue
				if u.st != "attack" or u.get("prev", {}).is_empty():
					u.prev = {"st": u.st, "tgt": u.tgt, "bq": u.get("bq", []).duplicate()}
				u.st = "attack"
				u.tgt = foe.id
				u.path = []
				called += 1
			emit_event(slot, "To arms! %d villager%s fighting." % [called, "" if called == 1 else "s"] if called > 0 else "No enemies close to your villagers.")
		"back_to_work":
			var who := us
			if c.get("all", false):
				who = []
				for id in active:
					var e: Dictionary = ents[id]
					if e.k == "u" and e.owner == slot:
						who.append(e)
			for u in who:
				if not u.get("prev", {}).is_empty():
					_back_to_work(u)
		"garrison":
			# archers into a tower: {ids, tgt}
			var tw := ent(int(c.get("tgt", 0)))
			if not can_garrison(slot, tw):
				return
			for u in us:
				if unit_fits(tw, u):
					u.st = "garrison"
					u.tgt = tw.id
					u.path = []
					u.bq = []
		"ungarrison":
			# let one (u = its id) or everyone (no u) out of a tower
			var tw := ent(int(c.get("b", 0)))
			if tw.is_empty() or tw.k != "b" or tw.owner != slot:
				return
			var who := int(c.get("u", 0))
			eject(tw, who)
		"wall":
			# a whole line of wall pieces from one click to another: {b, pts: [[x, y], ...]}
			var bt := str(c.get("b", ""))
			if not D.buildings.has(bt) or not D.buildings[bt].get("line", false):
				return
			var builders := us.filter(func(u): return can_unit_build(u, bt))
			var pts: Array = c.get("pts", [])
			if builders.is_empty() or pts.size() > 300:
				return
			var placed := []
			for pt in pts:
				if not (pt is Array) or pt.size() < 2:
					continue
				var x := int(pt[0])
				var y := int(pt[1])
				if not can_place(slot, bt, x, y):
					continue
				var cost: Dictionary = build_cost(slot, bt)
				if not can_afford(slot, cost):
					emit_event(slot, "Not enough resources for the whole wall: %d pieces placed." % placed.size())
					break
				pay(slot, cost)
				var b := spawn_building(slot, bt, x, y, false)
				if not b.is_empty():
					placed.append(b.id)
			if placed.is_empty():
				return
			# each builder starts at a different spot along the line and works round it
			for k in builders.size():
				var u: Dictionary = builders[k]
				var start := k * placed.size() / builders.size()
				var mine := placed.slice(start) + placed.slice(0, start)
				if c.get("q", false) and u.st == "build" and _is_site(u, ent(u.tgt)):
					u.bq.append_array(mine)
					continue
				u.st = "build"
				u.tgt = mine[0]
				u.bq = mine.slice(1)
				u.path = []
		"upgrade":
			# wooden walls, gates and towers -> brick (one or many at once)
			var ids: Array = c.get("ids", [])
			if ids.size() > 500:
				return
			var started := 0
			var taken := {}
			for bid in ids:
				var b := ent(int(bid))
				if b.is_empty() or b.k != "b" or b.owner != slot or not b.done or not b.queue.is_empty():
					continue
				# a gate is upgraded once, both halves together
				if taken.has(b.id) or (b.has("pair") and not ent(int(b.pair)).get("queue", []).is_empty()):
					continue
				if b.has("pair"):
					taken[int(b.pair)] = true
				var up: Dictionary = bdef(b).get("upgrade", {})
				if up.is_empty() or not D.buildings.has(str(up.get("to", ""))):
					continue
				var ucost: Dictionary = up.get("cost", {})
				if not can_afford(slot, ucost):
					emit_event(slot, "Not enough resources to upgrade them all (%d started)." % started)
					break
				pay(slot, ucost)
				b.queue.append({"k": "g", "id": str(up.to), "cost": ucost})
				b.qprog = 0
				started += 1
		"trade":
			# swap one material for another at a market
			var give_r := str(c.get("give", ""))
			var get_r := str(c.get("get", ""))
			var n := int(c.get("n", 0))
			if not give_r in tradeable() or not get_r in tradeable() or give_r == get_r or n <= 0 or n > 10000:
				return
			if not has_market(slot) or players[slot].res.get(give_r, 0) < n:
				return
			var out := trade_quote(give_r, get_r, n)
			if out <= 0:
				return
			players[slot].res[give_r] -= n
			players[slot].res[get_r] = players[slot].res.get(get_r, 0) + out
			var step := float(D.game.get("market", {}).get("shift", 0.03)) * n / 100.0
			prices[give_r] = maxf(0.2, market_value(give_r) * (1.0 - step))
			prices[get_r] = minf(10.0, market_value(get_r) * (1.0 + step))
		"send":
			# give materials to another player (needs a market)
			var to := int(c.get("to", -1))
			var r := str(c.get("r", ""))
			var n := int(c.get("n", 0))
			if to < 0 or to >= players.size() or to == slot or not players[to].alive or not r in tradeable():
				return
			if n <= 0 or n > 10000 or not has_market(slot) or players[slot].res.get(r, 0) < n:
				return
			players[slot].res[r] -= n
			players[to].res[r] = players[to].res.get(r, 0) + n
			var rn: String = D.game.get("resource_info", {}).get(r, {}).get("name", r)
			emit_event(to, "%s sent you %d %s." % [players[slot].name, n, rn.to_lower()])
			emit_event(slot, "Sent %d %s to %s." % [n, rn.to_lower(), players[to].name])
		"produce":
			# make goods at a workshop (e.g. bricks at a kiln)
			var b := ent(int(c.get("b", 0)))
			if b.is_empty() or b.k != "b" or b.owner != slot or not b.done or b.queue.size() >= 5:
				return
			var what := str(c.get("what", ""))
			var pd: Dictionary = bdef(b).get("produces", {}).get(what, {})
			if pd.is_empty() or not can_afford(slot, pd.get("cost", {})):
				return
			pay(slot, pd.cost)
			b.queue.append({"k": "p", "id": what, "cost": pd.cost})
		"train", "research":
			var b := ent(int(c.get("b", 0)))
			if b.is_empty() or b.k != "b" or b.owner != slot or not b.done or b.queue.size() >= 5:
				return
			var d: Dictionary = bdef(b)
			var what: String = str(c.get("u" if t == "train" else "tech", ""))
			if t == "train":
				if not what in d.get("trains", []) or not D.units.has(what):
					return
				var ud: Dictionary = D.units[what]
				if not has_reqs(slot, ud.get("requires", [])):
					return
				if ud.has("max") and _count_units(slot, what) >= int(ud.max):
					return
				var cost: Dictionary = unit_cost(slot, what)
				if not can_afford(slot, cost):
					return
				pay(slot, cost)
				b.queue.append({"k": "u", "id": what, "cost": cost})
			else:
				if not what in d.get("researches", []) or not D.techs.has(what):
					return
				var td: Dictionary = D.techs[what]
				if players[slot].techs.has(what) or _tech_queued(slot, what) or not has_reqs(slot, td.get("requires", [])):
					return
				if not tech_allowed(slot, what):
					return
				var cost: Dictionary = td.get("cost", {})
				if not can_afford(slot, cost):
					return
				pay(slot, cost)
				b.queue.append({"k": "t", "id": what, "cost": cost})
		"cancel":
			var b := ent(int(c.get("b", 0)))
			if b.is_empty() or b.k != "b" or b.owner != slot or b.queue.is_empty():
				return
			var i := clampi(int(c.get("i", b.queue.size() - 1)), 0, b.queue.size() - 1)
			pay(slot, b.queue[i].cost, -1)
			b.queue.remove_at(i)
			if i == 0:
				b.qprog = 0
		"rally":
			var b := ent(int(c.get("b", 0)))
			if not b.is_empty() and b.k == "b" and b.owner == slot:
				b.rally = Vector2i(int(c.x), int(c.y))
		"delete":
			for id in c.get("ids", []):
				var e := ent(int(id))
				if not e.is_empty() and e.owner == slot:
					kill(e)
		"choose_civ":
			var civ: String = str(c.get("civ", ""))
			if not can_choose_civ(slot) or not D.civs.has(civ) or not D.civs[civ].get("selectable", true):
				return
			players[slot].civ = civ
			recompute(slot)
			emit_event(-1, "%s founded the %s!" % [players[slot].name, D.civs[civ].get("name", civ)])
		"resign":
			players[slot].alive = false
			emit_event(-1, "%s resigned." % players[slot].name)


func _own_units(slot: int, ids) -> Array:
	var out := []
	if typeof(ids) != TYPE_ARRAY:
		return out
	for id in ids:
		var e := ent(int(id))
		if not e.is_empty() and e.k == "u" and e.owner == slot:
			out.append(e)
	return out


func _formation(dest: Vector2i, n: int) -> Array:
	var out := []
	var r := 0
	while out.size() < n and r < 10:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t := Vector2i(dest.x + dx, dest.y + dy)
				if walkable(t) and out.size() < n:
					out.append(t)
		r += 1
	while out.size() < n:
		out.append(dest)
	return out


func _count_units(slot: int, type: String) -> int:
	var n := 0
	for id in active:
		var e: Dictionary = ents[id]
		if e.owner == slot:
			if e.k == "u" and e.type == type:
				n += 1
			elif e.k == "b":
				for q in e.queue:
					if q.k == "u" and q.id == type:
						n += 1
	return n


func _tech_queued(slot: int, tech: String) -> bool:
	for id in buildings_of(slot):
		for q in ents[id].queue:
			if q.k == "t" and q.id == tech:
				return true
	return false


# ================================================================ main step
var mil_count := {}          # player -> soldiers they have (refreshed with the grid)


var _gmask := {}             # grid cell -> bit per player with units in it (so searches skip friendly crowds)
var _emask := {}             # player -> bits of their enemies


func enemy_mask(slot: int) -> int:
	var m = _emask.get(slot)
	if m == null:
		m = 0
		for p in players:
			if is_enemy(slot, p.slot):
				m |= 1 << (p.slot + 1)
		_emask[slot] = m
	return m


func _build_grid() -> void:
	_grid.clear()
	_gmask.clear()
	var old_claims := claims
	claims = {}
	mil_count.clear()
	for id in active:
		var e: Dictionary = ents[id]
		if e.k != "u":
			continue
		var m = e.get("mil")
		if m == null:
			m = is_military(e)
			e.mil = m
		if m:
			mil_count[e.owner] = mil_count.get(e.owner, 0) + 1
		# who is working which farm (in the order they got there: see below)
		if e.st == "gather" or e.st == "return":
			if not claims.has(e.tgt):
				claims[e.tgt] = []
			claims[e.tgt].append(id)
		var key := Vector2i(e.x / (CELL * M), e.y / (CELL * M))
		if not _grid.has(key):
			_grid[key] = []
		_grid[key].append(id)
		_gmask[key] = _gmask.get(key, 0) | (1 << (e.owner + 1))
	# whoever already had a place at a field keeps it (a farmer off at the drop-off isn't bumped
	# by a villager sent there meanwhile): earlier claimants first, newcomers after them
	for tgt in claims:
		var now: Array = claims[tgt]
		var before: Array = old_claims.get(tgt, [])
		if now.size() < 2 or before.is_empty():
			continue
		var keep := before.filter(func(i): return i in now)
		if keep.size() == now.size() and keep == now:
			continue
		for i in now:
			if not i in keep:
				keep.append(i)
		claims[tgt] = keep


# ================================================================ seasons
## Units (by id) within r milli-tiles (square) of a point, from the grid.
func units_near(c: Vector2i, r: int) -> Array:
	var out := []
	var cell := CELL * M
	for gy in range((c.y - r) / cell, (c.y + r) / cell + 1):
		for gx in range((c.x - r) / cell, (c.x + r) / cell + 1):
			for id in _grid.get(Vector2i(gx, gy), []):
				var u = ents.get(id)
				if u != null and absi(u.x - c.x) < r and absi(u.y - c.y) < r:
					out.append(id)
	return out


## Spring, summer, autumn, winter, each season_ticks long, round and round. "" when seasons are off.
func season() -> String:
	if season_ticks <= 0:
		return ""
	var order_s: Array = D.game.seasons.get("order", [])
	return str(order_s[(tick / season_ticks) % order_s.size()]) if order_s.size() else ""


func season_def() -> Dictionary:
	var sn := season()
	return {} if sn == "" else D.game.seasons.list.get(sn, {})


## Ticks until the next season.
func season_left() -> int:
	return 0 if season_ticks <= 0 else season_ticks - tick % season_ticks


## Winter: villagers far from a Village Center, house or Palace of their own get cold.
func _update_cold() -> void:
	var winter: bool = season_def().get("cold", false)
	var reach := int(D.game.get("seasons", {}).get("warm_radius", 7))
	var warm := {}
	if winter:
		for p in players:
			# no firewood: the homes are cold, nobody gets warm
			warm[p.slot] = [] if p.get("no_firewood", false) else buildings_of(p.slot).filter(func(id): return ents[id].done and bdef(ents[id]).get("warm", false))
	for id in active:
		var e: Dictionary = ents[id]
		if e.k != "u" or e.owner < 0 or not "civilian" in udef(e).get("tags", []):
			continue
		if not winter:
			e.cold = false
			continue
		var t := tile_of(e)
		var near := false
		for bid in warm.get(e.owner, []):
			var b: Dictionary = ents[bid]
			var n := size_of(b)
			var dx := maxi(maxi(b.tx - t.x, t.x - (b.tx + n - 1)), 0)
			var dy := maxi(maxi(b.ty - t.y, t.y - (b.ty + n - 1)), 0)
			if maxi(dx, dy) <= reach:
				near = true
				break
		e.cold = not near


## How much a cold villager is slowed at something ("gather", "build", "speed"): 1.0 when warm.
func cold_mul(e: Dictionary, what: String) -> float:
	if not e.get("cold", false):
		return 1.0
	return float(D.game.get("seasons", {}).get("cold", {}).get(what, 1.0))


func step() -> void:
	tick += 1
	if season_ticks > 0 and tick % season_ticks == 0:
		# a new season: everyone's numbers change, and everyone hears about it
		for p in players:
			recompute(p.slot)
			var sd := season_def()
			emit_event(p.slot, "%s has come. %s" % [sd.get("name", ""), str(sd.get("text", "")).split("\n")[0]])
		_update_cold()
	elif season_ticks > 0 and tick % 10 == 0:
		_update_cold()
	# who-is-where grid (for finding enemies, farm workers): every other tick is plenty
	if not profiling and (tick % 2 == 1 or _grid.is_empty()):
		_build_grid()
	var ids := active.duplicate()
	if profiling:
		var t0 := Time.get_ticks_usec()
		_build_grid()
		_prof("grid", t0)
	for id in ids:
		var e = ents.get(id)
		if e == null:
			continue
		# a unit standing idle only looks around (and heals) once a second: skip it the other ticks
		if e.k == "u" and e.st == "idle" and e.cd == 0 and (tick + e.id) % TPS != 0:
			continue
		if profiling:
			var t1 := Time.get_ticks_usec()
			if e.k == "u":
				var st0: String = e.st
				_update_unit(e)
				_prof("unit:" + st0, t1)
			elif e.k == "b":
				_update_building(e)
				_prof("building", t1)
			continue
		if e.k == "u":
			_update_unit(e)
		elif e.k == "b":
			_update_building(e)
	for id in dying:
		var t: Dictionary = ents.get(id, {})
		if not t.is_empty():
			if t.k == "b":
				emit_event(t.owner, "Your %s was destroyed!" % bdef(t).get("name", t.type))
			_count_death(t)
			kill(t)
	dying.clear()
	if tick % TPS == 0:
		_update_pop()
		_check_victory()
	if tick % (UPKEEP_SECONDS * TPS) == 0:
		_eat()
	if tick % (10 * TPS) == 0:
		_drift_prices()
		var keep := int(D.game.get("hunger", {}).get("stain_seconds", 120)) * TPS
		stains = stains.filter(func(st): return tick - int(st.tick) < keep)
	# forget old arrows
	while shots.size() > 0 and tick - shots[0][2] > 6:
		shots.pop_front()


## Everyone eats. Every few seconds each player pays for what their units ate since last time.
## Kept in whole hundredths of food so every computer gets exactly the same numbers.
## Can't pay: food hits 0 and the people starve (slower, weaker, slower to work) until fed again.
func _eat() -> void:
	var per_min: Array = []
	per_min.resize(players.size())
	per_min.fill(0.0)
	for id in active:
		var e: Dictionary = ents[id]
		if e.k == "u" and e.owner >= 0:
			per_min[e.owner] += stat(e, "upkeep", 0)
		elif e.k == "b" and e.owner >= 0:
			for u in e.get("garrison", []):
				per_min[e.owner] += stat(u, "upkeep", 0)
	for p in players:
		if not p.alive:
			continue
		var rate: float = per_min[p.slot]
		p.upkeep_rate = rate
		p.upkeep_acc += int(round(rate * 100.0 * UPKEEP_SECONDS / 60.0))
		var due: int = p.upkeep_acc / 100
		p.upkeep_acc -= due * 100
		var have: int = p.res.get("food", 0)
		# out of food (even in a cycle where the bill rounds down to nothing) = starving
		var starving: bool = have < due or (have <= 0 and rate > 0.0)
		var eaten := mini(have, due)
		p.res.food = have - eaten
		p.food_eaten += eaten
		if starving != p.starving:
			p.starving = starving
			p.starve_since = tick if starving else -1
			recompute(p.slot)
			if starving:
				emit_event(p.slot, "Your people are starving! Gather more food or build farms - or they will die.")
			else:
				emit_event(p.slot, "Your people have food again.")
		if starving:
			_starve(p)
			_maybe_hunt(p)
		if int(p.get("despair_until", 0)) > 0 and tick >= int(p.despair_until):
			p.despair_until = 0
			recompute(p.slot)
		_burn_firewood(p)


## No food: everyone grows weaker and the weakest die. After a long famine the survivors, desperate,
## eat the dead: a little food, but it shakes them (they work slower for a while).
func _starve(p: Dictionary) -> void:
	var hg: Dictionary = D.game.get("hunger", {})
	var dmg := int(hg.get("damage", 2))
	var dead := 0
	for id in active.duplicate():
		var e: Dictionary = ents.get(id, {})
		if e.is_empty() or e.k != "u" or e.owner != p.slot:
			continue
		e.hp -= dmg
		if e.hp <= 0:
			stat_add(p.slot, "units_lost")
			stat_add(p.slot, "starved")
			kill(e)
			dead += 1
	if dead == 0:
		return
	_update_pop()
	emit_event(p.slot, "%d of your people starved to death." % dead if dead > 1 else "One of your people starved to death.")
	if tick - int(p.get("starve_since", tick)) >= int(hg.get("desperate_after", 90)) * TPS:
		var food := dead * int(hg.get("flesh_food", 20))
		p.res.food = p.res.get("food", 0) + food
		var was := int(p.get("despair_until", 0)) > tick
		p.despair_until = tick + int(hg.get("despair_seconds", 180)) * TPS
		if not was:
			recompute(p.slot)
		emit_event(p.slot, "Starving for so long, your people ate the dead to survive (+%d food). They are shaken: working 15%% slower for a while." % food)


## Deep in a famine (past "desperate_after"), every so often the weakest starving villager turns on
## the nearest other villager: chases them down, kills them and eats.
func is_desperate(slot: int) -> bool:
	var p: Dictionary = players[slot]
	return p.get("starving", false) and tick - int(p.get("starve_since", tick)) >= int(D.game.get("hunger", {}).get("desperate_after", 90)) * TPS


func _is_villager(e: Dictionary) -> bool:
	return e.k == "u" and "civilian" in udef(e).get("tags", []) and int(udef(e).get("carry", 0)) > 0


func _maybe_hunt(p: Dictionary) -> void:
	if not is_desperate(p.slot) or tick < int(p.get("next_hunt", 0)):
		return
	var hg: Dictionary = D.game.get("hunger", {})
	# the hunter: the hungriest (weakest) villager not already hunting or feasting
	var hunter := {}
	for id in active:
		var e: Dictionary = ents[id]
		if e.owner != p.slot or not _is_villager(e) or e.st in ["cannibal", "feast"]:
			continue
		if hunter.is_empty() or e.hp < hunter.hp:
			hunter = e
	if hunter.is_empty():
		return
	# the prey: the nearest other villager
	var prey := {}
	var bd := 1 << 60
	for id in active:
		var e: Dictionary = ents[id]
		if e.owner != p.slot or e.id == hunter.id or not _is_villager(e) or e.st in ["cannibal", "feast"]:
			continue
		var d := dist_to(hunter, e)
		if d < bd:
			bd = d
			prey = e
	if prey.is_empty():
		return
	hunter.st = "cannibal"
	hunter.tgt = prey.id
	hunter.path = []
	hunter.prev = {}
	hunter.bq = []
	p.next_hunt = tick + int(hg.get("hunt_every", 25)) * TPS
	emit_event(p.slot, "Mad with hunger, one of your villagers has turned on another!")


func _do_cannibal(e: Dictionary) -> void:
	var t := ent(e.tgt)
	# fed again, or the prey is gone: they come to their senses
	if not players[e.owner].get("starving", false) or t.is_empty() or t.k != "u":
		e.st = "idle"
		e.path = []
		return
	if dist_to(e, t) > REACH:
		if e.path.is_empty() or e.pi >= e.path.size() or (tick + e.id) % 8 == 0:
			set_path(e, tile_of(t))
		step_move(e)
		return
	e.path = []
	var tc := center_milli(t)
	if (tc.x - e.x) - (tc.y - e.y) != 0:
		e.face = 1 if (tc.x - e.x) - (tc.y - e.y) > 0 else -1
	if e.cd > 0:
		return
	e.cd = maxi(1, int(round(stat(e, "attack_cooldown", 1.5) * TPS)))
	e.act_tick = tick
	t.hp -= int(D.game.get("hunger", {}).get("hunt_damage", 4))
	if t.hp <= 0:
		# where the body lies (drawn under the feast), then sit down to eat
		e.body = {"x": t.x, "y": t.y, "type": t.type, "face": t.get("face", 1)}
		stat_add(t.owner, "units_lost")
		stat_add(t.owner, "eaten")
		kill(t)
		_update_pop()
		e.st = "feast"
		e.tgt = 0
		e.feast_from = tick
		e.feast_until = tick + int(D.game.get("hunger", {}).get("feast_seconds", 8)) * TPS
		e.bloody_until = e.feast_until + int(D.game.get("hunger", {}).get("bloody_seconds", 120)) * TPS


func _do_feast(e: Dictionary) -> void:
	e.act_tick = tick
	if tick < int(e.get("feast_until", 0)):
		return
	var hg: Dictionary = D.game.get("hunger", {})
	var p: Dictionary = players[e.owner]
	var food := int(hg.get("feast_food", 25))
	p.res.food = p.res.get("food", 0) + food
	e.hp = mini(max_hp(e), e.hp + 10)
	var bd: Dictionary = e.get("body", {})
	if not bd.is_empty():
		stains.append({"x": int(bd.x), "y": int(bd.y), "tick": tick, "seed": e.id})
	e.body = {}
	e.bloody_until = tick + int(hg.get("bloody_seconds", 120)) * TPS
	e.st = "idle"
	var was := int(p.get("despair_until", 0)) > tick
	p.despair_until = tick + int(hg.get("despair_seconds", 180)) * TPS
	if not was:
		recompute(e.owner)
	emit_event(e.owner, "A villager ate one of their own (+%d food). Your people are shaken." % food)


## Winter: homes burn firewood. Paid from wood like food is from food; when it runs out, the homes go cold.
func _burn_firewood(p: Dictionary) -> void:
	if not season_def().get("cold", false):
		if p.get("no_firewood", false):
			p.no_firewood = false
		return
	var rate := firewood_per_min(p.slot)
	p.fire_acc = int(p.get("fire_acc", 0)) + int(round(rate * 100.0 * UPKEEP_SECONDS / 60.0))
	var due: int = p.fire_acc / 100
	p.fire_acc -= due * 100
	var have: int = p.res.get("wood", 0)
	var out := rate > 0.0 and (have < due or have <= 0)
	p.res.wood = have - mini(have, due)
	if out != p.get("no_firewood", false):
		p.no_firewood = out
		emit_event(p.slot, "Out of firewood! Your homes are cold - gather wood." if out else "The fires are lit again: your homes are warm.")


## Wood a minute this player's homes burn in winter.
func firewood_per_min(slot: int) -> float:
	var t := 0.0
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		if b.done:
			t += float(bdef(b).get("firewood_per_min", 0))
	return t


func _prof(key: String, t0: int) -> void:
	var d: int = Time.get_ticks_usec() - t0
	if not prof.has(key):
		prof[key] = [0, 0]
	prof[key][0] += d
	prof[key][1] += 1


func _update_unit(e: Dictionary) -> void:
	if e.cd > 0:
		e.cd -= 1
	# healing (Medicine): checked once a second rather than every tick
	if (tick + e.id) % TPS == 0:
		var heal := stat(e, "heal_per_second", 0)
		if heal > 0 and e.hp < max_hp(e):
			e.heal_acc += int(round(heal * 100)) * TPS
			while e.heal_acc >= 100 * TPS:
				e.heal_acc -= 100 * TPS
				e.hp = mini(e.hp + 1, max_hp(e))
	match e.st:
		"idle":
			# soldiers standing about look around for enemies once a second
			if (tick + e.id) % TPS == 0 and is_military(e):
				var foe := _find_enemy(e, int(stat(e, "range", 1) * M) + 5 * M, true)
				if not foe.is_empty():
					e.st = "attack"
					e.tgt = foe.id
					e.path = []
		"move":
			if step_move(e):
				e.st = "idle"
		"attack":
			_do_attack(e)
		"garrison":
			_do_garrison(e)
		"cannibal":
			_do_cannibal(e)
		"feast":
			_do_feast(e)
		"gather":
			_do_gather(e)
		"return":
			_do_return(e)
		"build":
			_do_build(e)


func _find_enemy(e: Dictionary, radius: int, units_first: bool) -> Dictionary:
	var best := {}
	var best_d := radius + 1
	var best_b := {}
	var best_bd := radius + 1
	var c := center_milli(e)
	# cells to look in: just enough to cover the radius (plus a building's size) from anywhere in our cell
	var cs := CELL * M
	var reach := ceili(float(radius + 2 * M) / cs)
	var cx := c.x / cs
	var cy := c.y / cs
	var em := enemy_mask(e.owner) if e.owner >= 0 else 0
	# ring by ring outward from our own cell: once a unit is found, a ring further out can't hold a closer one
	for r in reach + 1:
		if not best.is_empty() and (r - 1) * cs > best_d:
			break
		for gy in range(cy - r, cy + r + 1):
			for gx in range(cx - r, cx + r + 1):
				if maxi(absi(gx - cx), absi(gy - cy)) != r:
					continue
				var key := Vector2i(gx, gy)
				for grid in [_grid, _bgrid]:
					# a cell with no enemy units in it (just our own crowd): nothing to look at
					if grid == _grid and (int(_gmask.get(key, 0)) & em) == 0:
						continue
					for id in grid.get(key, []):
						var t: Dictionary = ents.get(id, {})
						if t.is_empty() or not is_enemy(e.owner, t.owner) or t.hp <= 0:
							continue
						if t.k == "b" and e.k != "u":
							continue
						var tc := center_milli(t)
						if absi(tc.x - c.x) > radius + 2000 or absi(tc.y - c.y) > radius + 2000:
							continue
						var d := isqrt((tc.x - c.x) * (tc.x - c.x) + (tc.y - c.y) * (tc.y - c.y))
						# ties go to the lower id so every machine picks the same target
						if t.k == "u":
							if d < best_d or (d == best_d and not best.is_empty() and t.id < best.id):
								best_d = d
								best = t
						elif d < best_bd or (d == best_bd and not best_b.is_empty() and t.id < best_b.id):
							best_bd = d
							best_b = t
	if not best.is_empty() or not units_first:
		return best
	return best_b


func _deal_damage(a: Dictionary, t: Dictionary) -> void:
	var atk := stat(a, "attack", 0)
	var bonus := 0.0
	if a.k == "u":
		var bd: Dictionary = udef(a).get("bonus", {})
		for tag in tags_of(t):
			bonus += float(bd.get(tag, 0))
	var dmg := maxi(1, int(round(atk + bonus - stat(t, "armor", 0))))
	t.hp -= dmg
	t.hurt = tick       # for the health bar shown while it's under attack
	t.killer = a.owner
	var rng := stat(a, "range", 1)
	if rng > 2.0:
		shots.append([center_milli(a), center_milli(t), tick])
	if t.hp <= 0:
		# removed at the end of the tick, so both sides' blows in the same tick land
		if not dying.has(t.id):
			dying[t.id] = true
		return
	# fight back: idle/working soldiers, and soldiers busy hitting a building, turn on a unit that hurts them
	if t.k == "u" and is_military(t) and a.k == "u":
		var busy_on_building: bool = t.st == "attack" and ent(t.tgt).get("k", "") == "b"
		if t.st in ["idle", "gather", "return", "build"] or busy_on_building:
			t.st = "attack"
			t.tgt = a.id
			t.path = []


## Villagers called to arms look this far (tiles) for enemies, and go back to work when none are left.
const ARMS_RADIUS := 14


func _back_to_work(e: Dictionary) -> void:
	var p: Dictionary = e.prev
	e.prev = {}
	e.path = []
	e.st = str(p.get("st", "idle"))
	e.tgt = int(p.get("tgt", 0))
	e.bq = p.get("bq", [])
	if e.st in ["attack", "move", "garrison"]:
		e.st = "idle"
	if e.st == "gather" and not _is_gatherable(e, ent(e.tgt)):
		# their tree/bush ran out meanwhile: the nearest of the same
		var rt: String = e.carry_t if e.carry_t != "" else "wood"
		if not _retarget(e, rt):
			e.st = "idle"


func _do_attack(e: Dictionary) -> void:
	var t := ent(e.tgt)
	if t.is_empty() or not is_enemy(e.owner, t.owner) or t.k == "r" or t.hp <= 0:
		e.path = []
		# called to arms: keep defending while there are enemies around, then back to work
		if not e.get("prev", {}).is_empty():
			var nxt := _find_enemy(e, ARMS_RADIUS * M, true)
			if nxt.is_empty():
				_back_to_work(e)
			else:
				e.tgt = nxt.id
			return
		# broke through a wall on the way: go back to what they were after
		var after := ent(int(e.get("after", 0)))
		e.after = 0
		if not after.is_empty() and is_enemy(e.owner, after.owner) and after.k != "r" and after.hp > 0:
			e.tgt = after.id
			return
		var next := _find_enemy(e, int(stat(e, "range", 1) * M) + 5 * M, true)
		if next.is_empty():
			e.st = "idle"
		else:
			e.tgt = next.id
		return
	var rng := int(stat(e, "range", 1) * M)
	if t.k == "u":
		rng = maxi(rng, 900)
	if dist_to(e, t) <= rng:
		e.path = []
		var tc := center_milli(t)
		if (tc.x - e.x) - (tc.y - e.y) != 0:
			e.face = 1 if (tc.x - e.x) - (tc.y - e.y) > 0 else -1
		if e.cd <= 0:
			_deal_damage(e, t)
			e.cd = maxi(1, int(round(stat(e, "attack_cooldown", 1.5) * TPS)))
			e.act_tick = tick
	else:
		if t.k == "u":
			if e.path.is_empty() or e.pi >= e.path.size() or (tick + e.id) % 8 == 0:
				set_path(e, tile_of(t))
			step_move(e)
		else:
			_move_near(e, t)
		# can't get any closer: a wall is in the way, so knock a hole in it
		var stuck: bool = (e.path.is_empty() or e.pi >= e.path.size()) and (tick + e.id) % 5 == 0
		if stuck and not (t.k == "b" and bdef(t).get("wall", false)):
			var w := _wall_in_way(e)
			if not w.is_empty() and w.id != t.id:
				e.after = t.id
				e.tgt = w.id
				e.path = []


# ---- towers with archers inside
## Can this player put units in this building (their own finished tower with room)?
func can_garrison(slot: int, b: Dictionary) -> bool:
	return not b.is_empty() and b.k == "b" and b.owner == slot and b.done and int(bdef(b).get("garrison", 0)) > 0 \
		and b.get("garrison", []).size() < int(bdef(b).get("garrison", 0))


func unit_fits(b: Dictionary, u: Dictionary) -> bool:
	var tag := str(bdef(b).get("garrison_tag", ""))
	return u.k == "u" and u.owner == b.owner and (tag == "" or tag in udef(u).get("tags", []))


func _do_garrison(e: Dictionary) -> void:
	var t := ent(e.tgt)
	if not can_garrison(e.owner, t) or not unit_fits(t, e):
		e.st = "idle"
		e.path = []
		return
	if dist_to(e, t) > REACH:
		_move_near(e, t)
		return
	# in they go: off the map, into the tower's list
	ents.erase(e.id)
	order.erase(e.id)
	active.erase(e.id)
	var c := center_milli(t)
	e.x = c.x
	e.y = c.y
	e.st = "inside"
	e.path = []
	e.cd = 0
	if not t.has("garrison"):
		t.garrison = []
	t.garrison.append(e)


## Put units back outside next to the tower. who = a unit id, or 0 for everyone.
func eject(b: Dictionary, who := 0) -> void:
	var g: Array = b.get("garrison", [])
	var out := []
	for u in g:
		if who == 0 or u.id == who:
			out.append(u)
	for u in out:
		g.erase(u)
		var n := size_of(b)
		var spot := nearest_free(Vector2i(b.tx + n, b.ty + n), 8, u.owner)
		u.x = spot.x * M + M / 2
		u.y = spot.y * M + M / 2
		u.st = "idle"
		u.tgt = 0
		u.path = []
		ents[u.id] = u
		order.append(u.id)
		active.append(u.id)


## The nearest enemy wall, gate or tower right next to this unit.
func _wall_in_way(e: Dictionary) -> Dictionary:
	var at := tile_of(e)
	var best := {}
	var bd := 1 << 60
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var x := at.x + dx
			var y := at.y + dy
			if not inb(x, y) or occ[idx(x, y)] == 0:
				continue
			var w := ent(occ[idx(x, y)])
			if w.is_empty() or w.k != "b" or not is_enemy(e.owner, w.owner) or not bdef(w).get("wall", false):
				continue
			var d := dist_to(e, w)
			if d < bd:
				bd = d
				best = w
	return best


func _gather_ticks(e: Dictionary, rtype: String) -> int:
	var rate := stat(e, "gather_rate", 1) * stat(e, "gather_" + rtype, 1) * cold_mul(e, "gather")
	return maxi(1, int(round(TPS / maxf(rate, 0.05))))


func _is_gatherable(e: Dictionary, t: Dictionary) -> bool:
	if t.is_empty():
		return false
	if t.k == "r":
		return true
	return t.k == "b" and t.done and t.owner == e.owner and has_food_left(t) and has_room(t, e)


## A field with food in it. Farms marked "infinite" never run out.
func has_food_left(t: Dictionary) -> bool:
	if not bdef(t).has("resource"):
		return false
	return bdef(t).resource.get("infinite", false) or t.amount > 0


## Farms (anything with max_workers) only take that many villagers. Villagers already working
## there keep their place; newcomers get in only if there's a free spot.
func has_room(b: Dictionary, e: Dictionary) -> bool:
	var mw := int(bdef(b).get("max_workers", 0))
	if mw <= 0:
		return true
	var lst: Array = claims.get(b.id, [])
	var i := lst.find(e.id)
	return i < mw if i >= 0 else lst.size() < mw


func _claim(b: Dictionary, e: Dictionary) -> void:
	if b.k != "b":
		return
	if not claims.has(b.id):
		claims[b.id] = []
	if not e.id in claims[b.id]:
		claims[b.id].append(e.id)


## Villagers on their way to or working at a building, for the hover display.
func workers_at(b: Dictionary) -> Array:
	var out := []
	if b.done:
		out = claims.get(b.id, []).duplicate()
	else:
		for id in active:
			var u: Dictionary = ents[id]
			if u.k == "u" and u.st == "build" and u.tgt == b.id:
				out.append(id)
	return out


func _rtype(t: Dictionary) -> String:
	if t.k == "r":
		return t.rtype
	return str(bdef(t).resource.get("type", "food"))


func _do_gather(e: Dictionary) -> void:
	# on the way there along a planned route: just walk (arrival is checked when the route ends)
	if e.timer == 0 and e.pi < e.path.size() and e.pi > 0 and ents.has(e.tgt):
		step_move(e)
		return
	# mid-load at the same tree / bush / pit / field: just keep working until the load's done
	if e.timer > 0 and e.path.is_empty() and e.timer + 1 < int(e.get("gt", 10)):
		var w = ents.get(e.tgt)
		if w != null and not w.get("alive", false):
			e.timer += 1
			e.act_tick = tick
			return
	var t := ent(e.tgt)
	if not _is_gatherable(e, t):
		if not _retarget(e, e.carry_t if e.carry_t != "" else "food"):
			e.st = "return" if e.carry_n > 0 else "idle"
			e.path = []
		return
	_claim(t, e)
	var rtype := _rtype(t)
	var cap := int(stat(e, "carry", 10))
	if e.carry_n > 0 and e.carry_t != rtype:
		e.st = "return"
		e.path = []
		return
	if e.carry_n >= cap:
		e.st = "return"
		e.path = []
		return
	# a live animal is hunted from a distance first, then butchered up close
	var hunting: bool = t.k == "r" and t.get("alive", false)
	# already standing at it and working: no need to measure the distance again
	var working: bool = e.timer > 0 and e.path.is_empty() and not hunting
	if not working and dist_to(e, t) > (HUNT_RANGE if hunting else REACH):
		_move_near(e, t)
		return
	e.path = []
	e.act_tick = tick
	var tc := center_milli(t)
	# where this villager works: after a trip to the drop-off they look for more around here,
	# not around the Village Center (a used-up bush, a field taken by someone else...)
	e.wx = tc.x
	e.wy = tc.y
	if t.k == "b":
		e.field = t.id
	if (tc.x - e.x) - (tc.y - e.y) != 0:
		e.face = 1 if (tc.x - e.x) - (tc.y - e.y) > 0 else -1
	if e.timer == 0:
		e.gt = _gather_ticks(e, rtype)   # worked out once per load, not every tick
		if t.k == "b":
			var mul := stat(t, "farm_rate", 1.0) * (soil_mul(int(t.soil)) if t.has("soil") else 1.0)
			e.gt = maxi(1, int(round(e.gt / maxf(mul, 0.05))))
	e.timer += 1
	if hunting:
		if e.timer >= TPS * 2:
			e.timer = 0
			t.alive = false
			shots.append([Vector2i(e.x, e.y), center_milli(t), tick])
		return
	if e.timer >= int(e.get("gt", 10)):
		e.timer = 0
		e.carry_t = rtype
		e.carry_n += 1
		e.hunted = t.k == "r" and D.resources.get(t.type, {}).get("huntable", false)
		# permanent farms never run down
		if t.k == "b" and bdef(t).resource.get("infinite", false):
			return
		t.amount -= 1
		if t.amount <= 0:
			if t.k == "b":
				emit_event(t.owner, "A farm ran out of food.")
			kill(t)


func _retarget(e: Dictionary, rtype: String) -> bool:
	# a farmer goes back to their own field whenever there's room on it
	var field := ent(int(e.get("field", 0)))
	if not field.is_empty() and _rtype(field) == rtype and _is_gatherable(e, field):
		e.tgt = field.id
		e.path = []
		_claim(field, e)
		return true
	# otherwise the nearest of the kind around where they were working (then around where they are)
	var best := {}
	var origins := [Vector2i(e.x, e.y)]
	if e.has("wx"):
		origins.push_front(Vector2i(int(e.wx), int(e.wy)))
	for from in origins:
		best = nearest_resource(from, rtype, 12)
		var best_d := _dist_pt(from, best) if not best.is_empty() else 12 * M
		for id in buildings_of(e.owner):
			var t: Dictionary = ents[id]
			if _is_gatherable(e, t) and _rtype(t) == rtype:
				var d := _dist_pt(from, t)
				if d < best_d:
					best_d = d
					best = t
		if not best.is_empty():
			break
	if best.is_empty():
		return false
	e.tgt = best.id
	e.path = []
	_claim(best, e)
	return true


func _dist_pt(from: Vector2i, t: Dictionary) -> int:
	var c := center_milli(t)
	return isqrt((c.x - from.x) * (c.x - from.x) + (c.y - from.y) * (c.y - from.y))


func _do_return(e: Dictionary) -> void:
	# carrying it home along a planned route: just walk (the drop-off is checked when the route ends)
	if e.carry_n > 0 and e.pi < e.path.size() and e.pi > 0 and ents.has(int(e.get("drop", 0))):
		step_move(e)
		return
	if e.carry_n <= 0:
		e.st = "gather" if _is_gatherable(e, ent(e.tgt)) else "idle"
		return
	# re-pick the nearest drop-off only now and then (or when the old one is gone)
	var drop := ent(e.get("drop", 0))
	if drop.is_empty() or not drop.done or (tick + e.id) % 20 == 0 or not e.carry_t in bdef(drop).get("dropoff", []):
		# nowhere to go yet: only look again every second
		if e.get("waiting", false) and (tick + e.id) % TPS != 0:
			return
		drop = {}
		var bd := 1 << 60
		for id in buildings_of(e.owner):
			var b: Dictionary = ents[id]
			if b.done and e.carry_t in bdef(b).get("dropoff", []):
				var d := dist_to(e, b)
				if d < bd:
					bd = d
					drop = b
		e.drop = drop.get("id", 0)
	var best_d := dist_to(e, drop) if not drop.is_empty() else 0
	if drop.is_empty():
		# keep the load and wait: as soon as a Village Center (or other drop-off) is finished,
		# they carry it there and go back to work
		e.path = []
		if not e.get("waiting", false):
			e.waiting = true
			var p: Dictionary = players[e.owner]
			if tick - int(p.get("warned_drop", -1000)) > 30 * TPS:
				p.warned_drop = tick
				emit_event(e.owner, "Villagers have nowhere to drop off %s. Build a Village Center!" % e.carry_t)
		return
	e.waiting = false
	if best_d > REACH:
		_move_near(e, drop)
		return
	players[e.owner].res[e.carry_t] = players[e.owner].res.get(e.carry_t, 0) + e.carry_n
	stat_res(e.owner, "gathered", e.carry_t, e.carry_n)
	if e.carry_t == "food":
		players[e.owner].food_in += e.carry_n
		# hides from hunted animals come back as leather
		if e.get("hunted", false):
			var per := int(D.game.get("leather_per_food", 3))
			players[e.owner].res["leather"] = players[e.owner].res.get("leather", 0) + (e.carry_n + per - 1) / per
			stat_res(e.owner, "made", "leather", (e.carry_n + per - 1) / per)
	var rt: String = e.carry_t
	e.carry_n = 0
	e.path = []
	if _is_gatherable(e, ent(e.tgt)) or _retarget(e, rt):
		e.st = "gather"
	else:
		e.st = "idle"
		e.erase("wx")


## An unfinished building of this unit's owner.
func _is_site(e: Dictionary, t: Dictionary) -> bool:
	return not t.is_empty() and t.k == "b" and t.owner == e.owner and not t.done


## Move on to the next site in the build list. False when the list is empty.
func _next_site(e: Dictionary) -> bool:
	var q: Array = e.get("bq", [])
	while q.size() > 0:
		var nxt := ent(int(q.pop_front()))
		if _is_site(e, nxt):
			e.tgt = nxt.id
			e.path = []
			return true
	return false


func _do_build(e: Dictionary) -> void:
	var t := ent(e.tgt)
	if not _is_site(e, t) and _next_site(e):
		return
	if t.is_empty() or t.k != "b" or t.owner != e.owner:
		e.st = "idle"
		return
	if t.done:
		if bdef(t).has("resource") and _is_gatherable(e, t):
			e.st = "gather"
			e.timer = 0
		elif bdef(t).has("dropoff"):
			e.st = "idle"
			if _retarget(e, "wood"):
				e.st = "gather"
		else:
			e.st = "idle"
		e.path = []
		return
	if dist_to(e, t) > REACH:
		_move_near(e, t)
		return
	e.path = []
	e.act_tick = tick
	var add := maxi(1, int(round(1000 * stat(e, "build_rate", 1) * cold_mul(e, "build"))))
	var total := maxi(1, int(round(stat(t, "build_time", 20) * TPS * 1000)))
	t.prog += add
	t.hp = mini(max_hp(t), t.hp + maxi(1, max_hp(t) * add / total))
	if t.prog >= total:
		_on_complete(t)


## What a kind of building does each tick, worked out once per type: 1 shoots, 2 writes research,
## 4 generates something. Most buildings (houses, walls, farms...) do none of these.
var _bflags := {}


func _bflag(type: String) -> int:
	var f = _bflags.get(type)
	if f == null:
		var d: Dictionary = D.buildings.get(type, {})
		f = (1 if float(d.get("attack", 0)) > 0 else 0) \
			| (2 if d.has("research_per_min") or d.has("research_per_worker") else 0) \
			| (4 if d.has("generates") else 0)
		_bflags[type] = f
	return f


func _update_building(b: Dictionary) -> void:
	if not b.done:
		return
	var flags := _bflag(b.type)
	if flags == 0:
		if not b.queue.is_empty():
			_work_queue(b)
		return
	# Research: Village Centers write it slowly, the Palace faster, more with scholars inside.
	# Counted in thousandths per minute so it comes out the same on every computer.
	var rpm := research_rate(b) if flags & 2 else 0.0
	if rpm > 0.0 and b.owner >= 0:
		b.racc = int(b.get("racc", 0)) + int(round(rpm * 1000.0))
		var per_point := TPS * 60 * 1000
		while b.racc >= per_point:
			b.racc -= per_point
			players[b.owner].res["research"] = players[b.owner].res.get("research", 0) + 1
			stat_add(b.owner, "research")
	# landmarks and the like: a steady trickle of something
	var gen: Dictionary = bdef(b).get("generates", {}) if flags & 4 else {}
	if not gen.is_empty() and b.owner >= 0:
		var every := maxi(1, int(round(float(gen.get("every", 1.0)) * TPS)))
		if (tick + b.id) % every == 0:
			for r in gen:
				if r != "every":
					players[b.owner].res[r] = players[b.owner].res.get(r, 0) + int(gen[r])
					stat_res(b.owner, "made", r, int(gen[r]))
	if b.cd > 0:
		b.cd -= 1
	var atk := stat(b, "attack", 0) if flags & 1 else 0.0
	if atk > 0 and b.cd <= 0 and (tick + b.id) % 3 == 0:
		var foe := _find_enemy(b, int(stat(b, "range", 5) * M), true)
		if not foe.is_empty() and foe.k == "u":
			_deal_damage(b, foe)
			b.cd = maxi(1, int(round(stat(b, "attack_cooldown", 2) * TPS)))
	# archers inside shoot too, each with their own bow, out to the tower's range
	var g: Array = b.get("garrison", []) if atk > 0 else []
	if g.size() > 0:
		var foe2 := {}
		var looked := false
		for u in g:
			if u.cd > 0:
				u.cd -= 1
				continue
			if not looked:
				foe2 = _find_enemy(b, int(stat(b, "range", 5) * M), true)
				looked = true
			if foe2.is_empty() or foe2.k != "u" or foe2.hp <= 0:
				continue
			_deal_damage(u, foe2)
			var fc := center_milli(foe2)
			if (fc.x - u.x) - (fc.y - u.y) != 0:
				u.face = 1 if (fc.x - u.x) - (fc.y - u.y) > 0 else -1
			if foe2.get("tgt", 0) == u.id:
				foe2.tgt = b.id       # they can't reach the archer: they go for the tower
			u.cd = maxi(1, int(round(stat(u, "attack_cooldown", 1.5) * TPS)))
			u.act_tick = tick
	if b.queue.is_empty():
		return
	_work_queue(b)


## Training, research, workshop goods and upgrades: the front of a building's queue.
func _work_queue(b: Dictionary) -> void:
	var q: Dictionary = b.queue[0]
	var slot: int = b.owner
	if q.k == "u":
		var need := maxi(1, int(round(pstat(slot, "unit:" + q.id, "train_time", 10) * TPS)))
		if b.qprog < need:
			b.qprog += 1
			return
		var upop := int(pstat(slot, "unit:" + q.id, "pop", 1))
		if players[slot].pop + upop > players[slot].pop_cap:
			return   # waits for a house
		var spot := _spawn_spot(b)
		var u := spawn_unit(slot, q.id, spot.x, spot.y)
		stat_add(slot, "troops_trained" if is_military(u) else "villagers_trained")
		players[slot].pop += upop
		b.queue.pop_front()
		b.qprog = 0
		if b.rally.x >= 0:
			var on := occ[idx(b.rally.x, b.rally.y)] if inb(b.rally.x, b.rally.y) else 0
			var tgt := ent(on)
			if not tgt.is_empty() and udef(u).get("carry", 0) > 0 and _is_gatherable(u, tgt):
				u.st = "gather"
				u.tgt = tgt.id
			else:
				u.st = "move"
				set_path(u, b.rally)
	elif q.k == "g":
		var need := maxi(1, int(round(float(bdef(b).get("upgrade", {}).get("time", 10)) * TPS)))
		b.qprog += 1
		if b.qprog >= need:
			b.queue.pop_front()
			b.qprog = 0
			upgrade_to(b, q.id)
	elif q.k == "p":
		var pd: Dictionary = bdef(b).get("produces", {}).get(q.id, {})
		var need := maxi(1, int(round(float(pd.get("time", 6)) * TPS * 100.0 / maxf(1.0, stat(b, "work_rate", 100.0)))))
		b.qprog += 1
		if b.qprog >= need:
			players[slot].res[q.id] = players[slot].res.get(q.id, 0) + int(pd.get("amount", 10))
			stat_res(slot, "made", q.id, int(pd.get("amount", 10)))
			b.queue.pop_front()
			b.qprog = 0
	else:
		var need := maxi(1, int(round(float(D.techs[q.id].get("time", 20)) * TPS)))
		b.qprog += 1
		if b.qprog >= need:
			players[slot].techs[q.id] = true
			var was_ready := can_choose_civ(slot)
			for r in q.cost:
				players[slot].tech_points += int(q.cost[r])
			b.queue.pop_front()
			b.qprog = 0
			recompute(slot)
			emit_event(slot, "Researched %s." % D.techs[q.id].get("name", q.id))
			if not was_ready and can_choose_civ(slot):
				emit_event(slot, "You can now found a civilization! Select your Town Center.")


## Turn a building into its upgraded version in place, keeping how damaged it is.
func upgrade_to(b: Dictionary, to: String) -> void:
	if not D.buildings.has(to) or b.type == to:
		return
	var frac := float(b.hp) / maxf(1.0, max_hp(b))
	b.type = to
	b.key = key_of(b)
	b.hp = maxi(1, int(round(frac * max_hp(b))))
	var mate = ents.get(int(b.get("pair", 0)))
	if mate != null:
		upgrade_to(mate, to)


func _spawn_spot(b: Dictionary) -> Vector2i:
	var n := size_of(b)
	# prefer the front (bottom) side of the building
	for c in [Vector2i(b.tx + n / 2, b.ty + n), Vector2i(b.tx + n, b.ty + n / 2), Vector2i(b.tx + n, b.ty + n)]:
		if walkable(c):
			return c
	return nearest_free(Vector2i(b.tx + n, b.ty + n), 10)


## Teams: players on the same (non-zero) team are allies; team 0 means "on your own".
func is_enemy(a: int, b: int) -> bool:
	if a < 0 or b < 0 or a == b or a >= players.size() or b >= players.size():
		return false
	var ta: int = players[a].team
	return ta == 0 or ta != int(players[b].team)


func side_of(slot: int):
	var t: int = players[slot].team
	return t if t > 0 else -1 - slot


## Did this player win (alone or with their team)?
func is_winner(slot: int) -> bool:
	return winner >= 0 and slot in winners


func _check_victory() -> void:
	for p in players:
		if not p.alive:
			continue
		# once you've had a Village Center, losing every finished one is the end (a new foundation
		# doesn't save you); before that (still wandering) your leader keeps you in the game
		var has_cap := false
		for id in buildings_of(p.slot):
			var b: Dictionary = ents[id]
			if bdef(b).get("is_capital", false) and (b.done or not p.get("founded", false)):
				has_cap = true
				if b.done:
					p.founded = true
				break
		if not has_cap and not p.get("founded", false):
			for id in active:
				var e: Dictionary = ents[id]
				if e.owner == p.slot and e.k == "u" and "leader" in udef(e).get("tags", []):
					has_cap = true
					break
		if not has_cap:
			p.alive = false
			emit_event(-1, "%s has been defeated!" % p.name)
	if players.size() > 1 and winner == -2:
		# the game is over when everyone still standing is on one side
		var sides := {}
		for p in players:
			if p.alive:
				sides[side_of(p.slot)] = true
		if sides.size() == 1:
			var side = sides.keys()[0]
			winners = players.filter(func(p): return side_of(p.slot) == side).map(func(p): return p.slot)
			winner = players.filter(func(p): return p.alive)[0].slot
		elif sides.is_empty():
			winner = -1


func remove_peer(peer: int) -> void:
	if peer_slot.has(peer):
		var s: int = peer_slot[peer]
		if players[s].alive:
			emit_event(-1, "%s disconnected." % players[s].name)


func checksum() -> int:
	var h := tick
	for id in order:
		var e: Dictionary = ents[id]
		h = (h * 31 + id * 7 + int(e.get("x", e.get("tx", 0))) + int(e.get("y", e.get("ty", 0))) * 3 + int(e.hp) * 11 + int(e.get("amount", 0)) + (5 if e.get("alive", false) else 0) + e.get("garrison", []).size() * 13 + int(e.get("claim", -1)) * 17 + (3 if e.get("cold", false) else 0)) & 0x7fffffff
	for p in players:
		for r in p.res:
			h = (h * 31 + int(p.res[r])) & 0x7fffffff
		h = (h * 31 + int(p.tech_points) + p.civ.length() * 7 + p.techs.size()) & 0x7fffffff
	return h
