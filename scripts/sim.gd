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
var _beasts: Array = []          # ids of wild animals charging a hunter (or walking back home)
var dying: Dictionary = {}       # ids killed this tick, removed at the end of step()
var loot_fx: Array = []          # {x, y, tick, text, slot}: plunder shown rising off a fallen storehouse (drawing only)
var quiet_gone: Dictionary = {}  # ids that left the map this tick without dying (into a tower, a Leader settling)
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
	"river": "River Valley", "desert": "Desert Oasis", "plains": "Fertile Plains", "lakes": "Twin Lakes",
	"mountains": "Mountain Ranges", "random": "Random"}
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
var disasters_on := false    # lobby option: one natural disaster per season, 10% chance each
var disaster: Dictionary = {}    # the coming or current disaster: {id, season, start, end, active, n, ...}; {} = none
var disaster_n := 0              # how many have started this game (the HUD pops a box up for each new one)
var flood_mask := PackedByteArray()   # 1 on tiles under the flood (empty when there's no flood)
var scorch: Array = []           # burnt ground where trees burned: {x, y, tick} (just for drawing)


func _init(data: Dictionary, plist: Array, seed_value: int, game_settings: Dictionary = {}) -> void:
	D = data
	settings = game_settings
	rng_state = (seed_value & 0x7fffffff) | 1
	map_seed = seed_value & 0x7fffffff
	N = int(MAP_SIZES.get(str(settings.get("size", "")), int(D.game.get("map_size", 64))))
	map_type = str(settings.get("map", "river"))
	if map_type == "random" or not MAP_TYPES.has(map_type):
		var types := ["river", "desert", "plains", "lakes", "mountains"]
		# picked from the seed without drawing from the generator, so the same seed with the type that
		# came up chosen by name makes exactly the same map
		map_type = types[((seed_value & 0x7fffffff) / 7) % types.size()]
	max_pop = int(settings.get("pop_limit", D.game.get("max_pop", 150)))
	var sl := str(settings.get("seasons", "10"))
	season_ticks = 0 if sl == "off" or not D.game.has("seasons") else maxi(1, int(sl)) * 60 * TPS
	disasters_on = str(settings.get("disasters", "off")) == "on" and season_ticks > 0 and D.game.has("disasters")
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
	if e.k == "r":
		return int(D.resources.get(e.type, {}).get("size", 1))     # mountains are 1-3 tiles
	return 1


func center_milli(e: Dictionary) -> Vector2i:
	if e.k == "u":
		return Vector2i(e.x, e.y)
	if e.has("ax"):
		return Vector2i(e.ax, e.ay)     # a wild animal out of its spot (charging a hunter)
	var n := size_of(e)
	return Vector2i(e.tx * M + n * M / 2, e.ty * M + n * M / 2)


## Distance in milli-tiles from unit e to the nearest point of target t.
func dist_to(e: Dictionary, t: Dictionary) -> int:
	if t.k == "u" or t.has("ax"):
		var c := center_milli(t)
		var dx: int = c.x - e.x
		var dy: int = c.y - e.y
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
## Kept in thousandths (whole numbers), so every computer works them out exactly the same.
var prices: Dictionary = {}


func _base_price(r: String) -> int:
	return int(round(float(D.game.get("market", {}).get("values", {}).get(r, 1.0)) * 1000.0))


func _price(r: String) -> int:
	if not prices.has(r):
		prices[r] = _base_price(r)
	return int(prices[r])


## A material's market value (1.0 = its usual worth), for showing.
func market_value(r: String) -> float:
	return _price(r) / 1000.0


## How much of `get_r` you receive for `n` of `give_r`.
func trade_quote(give_r: String, get_r: String, n: int) -> int:
	if give_r == get_r or n <= 0:
		return 0
	var keep := int(round(float(D.game.get("market", {}).get("keep", 0.75)) * 1000.0))
	return n * _price(give_r) * keep / (_price(get_r) * 1000)


func has_market(slot: int) -> bool:
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		if b.done and bdef(b).get("market", false):
			return true
	return false


func _drift_prices() -> void:
	for r in prices.keys():
		var b := _base_price(r)
		var p := int(prices[r])
		var step := (b - p) / 20          # 5% of the way back each time
		prices[r] = b if step == 0 else p + step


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
	if disaster.get("active", false):
		effs.append_array(disaster_def().get("effects", []))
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
				_raise_hp(x, c, old)
				# (and the troops inside)
				for u in x.get("garrison", []):
					_raise_hp(u, c, old)


func _raise_hp(x: Dictionary, c: Dictionary, old: Dictionary) -> void:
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
## exp(-k / 13) in millionths, by repeated whole-number multiplying (not exp(), whose last digits can
## differ between computers): the same soil on every machine.
var _fall: PackedInt32Array


func _soil_fall(k: int) -> int:
	if _fall.is_empty():
		_fall.resize(N * 2 + 2)
		var v := 1000000
		for i in _fall.size():
			_fall[i] = v
			v = v * 925961 / 1000000
	return _fall[clampi(k, 0, _fall.size() - 1)]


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
		"mountains":
			_gen_mountains()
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
			if not D.resources.has(r) or not _lives_here(r):
				continue
			if D.resources[r].get("water", false):
				_place_fish(r, int(near[r]), st, 16)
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
		if not D.resources.has(r) or not _lives_here(r):
			continue
		if D.resources[r].get("water", false):
			_place_fish(r, int(round(float(sc[r]) * N * N / 4096.0 * rich[0] * float(type_mul.get(r, 1.0)))))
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
			# animals come in herds: the rest graze around the first
			var herd := int(D.resources[r].get("herd", 1))
			var hn := 1
			var htries := 0
			while hn < herd and htries < herd * 8:
				htries += 1
				var hx := x + rand(5) - 2
				var hy := y + rand(5) - 2
				if _free_for_resource(hx, hy, 10):
					spawn_resource(r, hx, hy)
					hn += 1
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
				if not inb(t.x, t.y):
					continue
				# a mountain in the way: a pass is cut through it
				var o: int = occ[idx(t.x, t.y)]
				if o != 0 and ents.has(o) and D.resources.get(ents[o].get("type", ""), {}).get("obstacle", false):
					kill(ents[o])
				if terrain[idx(t.x, t.y)] == 3:
					terrain[idx(t.x, t.y)] = 2
					astar.set_point_solid(t, false)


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
## `wig` tiles off the straight line). r: how wide (0 = one tile, 1 = three). gap: every so many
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
			_blob(q.x, q.y, r, t)
		if t >= 0 and n == 0 and not (gap > 0 and pts.size() % gap < 2):
			_blob(p.x, p.y, r, t)
		prev = p
		pts.append(p)
	return pts


## Shallow crossings (sandbars right across the water) every so often along a river's course;
## r: how wide the river is there (as in _carve_path).
func _fords(pts: Array, every: int, r := 1) -> void:
	var k := every / 2 + rand(every / 2 + 1)
	while k < pts.size():
		var p: Vector2i = pts[k]
		var fr := r + 2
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
	# one to three thin streams, each its own way across, with plenty of crossings
	var streams := 1 + rand(3)
	for st in streams:
		var side := rand(4)
		var a := _edge_pt(side, N / 6 + rand(N * 2 / 3))
		var b := _edge_pt((side + 1 + rand(3)) % 4, N / 6 + rand(N * 2 / 3))
		_carve_path(a, b, 0, 3 + rand(5), 8 + rand(4))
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
		_fords(_carve_path(centres[0], centres[1], 0, 3), 9)
	# and a few little ponds about
	for k in rand(4):
		_blob(8 + rand(N - 16), 8 + rand(N - 16), 2 + rand(2), 3)


var _ranges: Array = []     # the mountain ranges' courses (map generation only)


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
		_carve_path(_edge_pt(side, N / 5 + rand(N * 3 / 5)), _edge_pt((side + 1 + rand(3)) % 4, N / 5 + rand(N * 3 / 5)), 0, 4, 9)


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
	# foothills and crags all over, in little groups
	for k in N * N / 200:
		var cx := rand(N)
		var cy := rand(N)
		for j in 1 + rand(3):
			var m := 1 if rand(3) > 0 else 2
			var x := cx + rand(5) - 2
			var y := cy + rand(5) - 2
			if _mountain_fits(x, y, m):
				spawn_resource("mountain_%d" % m, x, y)
	_ranges = []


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
	var maps: Array = D.resources[r].get("maps", [])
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
			astar.set_point_solid(Vector2i(x, y), _tile_solid(x, y, id))
			for side in side_grids:
				side_grids[side].set_point_solid(Vector2i(x, y), _solid_for(side, x, y, id))


# ---- gates: each side (a team, or a player on their own) that owns a gate gets its own path grid,
# in which its own gates are open. Everyone else's grid has them as solid as any wall.
var side_grids := {}


func _solid_for(side, x: int, y: int, id: int) -> bool:
	return _tile_solid(x, y, id, side)


## Every piece of the bridge this piece belongs to (joined pieces of the same kind and owner) is done?
func _span_done(b: Dictionary) -> bool:
	var seen := {b.id: true}
	var todo := [b]
	while not todo.is_empty():
		var g: Dictionary = todo.pop_back()
		if not g.done:
			return false
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var t: Vector2i = Vector2i(g.tx, g.ty) + o
			if inb(t.x, t.y):
				var n := ent(occ[idx(t.x, t.y)])
				if not n.is_empty() and n.k == "b" and n.type == b.type and n.owner == b.owner and not seen.has(n.id):
					seen[n.id] = true
					todo.append(n)
	return true


## A fish shoal on this tile (a bridge can go over it: the fish move off)?
func _fish_at(tx: int, ty: int) -> bool:
	var o: int = occ[idx(tx, ty)]
	return o != 0 and ents.has(o) and ents[o].k == "r" and D.resources.get(ents[o].type, {}).get("water", false)


## Can't be walked through? Water and anything standing on a tile block it, except: a finished
## bridge (anyone crosses a plain one; a gated one only its own side, while its gates are open), and
## a gate of the side whose path grid this is (`side`; null = the shared grid), unless it's been closed.
func _tile_solid(x: int, y: int, id: int, side = null) -> bool:
	if id != 0:
		var e: Dictionary = ents.get(id, {})
		if not e.is_empty() and e.k == "b":
			var d: Dictionary = bdef(e)
			if d.get("bridge", false):
				if not e.done:
					return true
				if not d.get("gate", false):
					return false
				if e.get("locked", false) or side == null:
					return true
				return side_of(e.owner) != side
			if d.get("gate", false) and side != null and e.owner >= 0 and side_of(e.owner) == side \
					and not e.get("locked", false) and terrain[idx(x, y)] != 3:
				return false
		return true
	return terrain[idx(x, y)] == 3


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
	# bridges: on open water, one piece at a time
	if d.get("bridge", false):
		return inb(tx, ty) and tx > 0 and ty > 0 and tx < N - 1 and ty < N - 1 \
			and terrain[idx(tx, ty)] == 3 and (occ[idx(tx, ty)] == 0 or _fish_at(tx, ty))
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


## The finished drop-offs (Village Centers, storehouses) of this player that take this material.
func dropoffs_for(slot: int, rtype: String) -> Array:
	var out := []
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		if b.done and rtype in bdef(b).get("dropoff", []):
			out.append(b)
	return out


## The best place to gather a material: the one nearest any drop-off (Village Center or storehouse),
## so every load has the shortest walk home; how far the villager is from it counts only a little.
## Resources more than max_tiles from every drop-off aren't considered ({} if there's none).
func resource_near_dropoff(slot: int, rtype: String, from: Vector2i, max_tiles: int) -> Dictionary:
	var best := {}
	var best_score := 1 << 62
	for d in dropoffs_for(slot, rtype):
		var dc := center_milli(d)
		var t := nearest_resource(dc, rtype, max_tiles)
		if t.is_empty():
			continue
		var home := _dist_pt(dc, t)
		var walk := _dist_pt(from, t)
		var score := home * 4 + walk
		if score < best_score or (score == best_score and t.id < best.get("id", 1 << 30)):
			best_score = score
			best = t
	return best


func spawn_unit(slot: int, type: String, tx: int, ty: int) -> Dictionary:
	var e := {"k": "u", "type": type, "owner": slot, "x": tx * M + M / 2, "y": ty * M + M / 2,
		"st": "idle", "tgt": 0, "path": [], "pi": 0, "goal": Vector2i(tx, ty), "cd": 0, "timer": 0,
		"carry_t": "", "carry_n": 0, "face": 1, "act_tick": -100, "heal_acc": 0, "waiting": false,
		"bq": []}   # building sites still to build after the current one (shift-placed)
	_add(e)
	e.hp = max_hp(e)
	# into the who-is-where grid straight away (it's only rebuilt every 4th tick): a fresh unit is
	# seen by everyone at once
	if not _grid.is_empty():
		var key := Vector2i(e.x / (CELL * M), e.y / (CELL * M))
		if not _grid.has(key):
			_grid[key] = []
		_grid[key].append(e.id)
		_gmask[key] = _gmask.get(key, 0) | (1 << (slot + 1))
	return e


func spawn_building(slot: int, type: String, tx: int, ty: int, done: bool) -> Dictionary:
	var d: Dictionary = D.buildings[type]
	var n := int(d.get("size", 1))
	if d.get("bridge", false):
		if inb(tx, ty) and _fish_at(tx, ty):
			kill(ents[occ[idx(tx, ty)]])          # the fish scatter when a bridge goes over them
		if not (inb(tx, ty) and terrain[idx(tx, ty)] == 3 and occ[idx(tx, ty)] == 0):
			return {}
	elif not area_free(tx, ty, n):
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
		"amount": int(round(int(d.get("amount", 100)) * amount_mul)), "hp": int(d.get("hp", 1)), "var": rand(d.get("sprites", [""]).size()),
		"alive": d.get("huntable", false)}
	_add(e)
	_index_add(e)       # (mountains too, under "mountain": nobody gathers that, but it's how they're found to draw)
	_occupy(tx, ty, int(d.get("size", 1)), e.id)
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
		if e.k == "b" and bdef(e).get("bridge", false):
			_nudge_units(e.tx, e.ty, 1)     # the piece gives way: whoever was on it scrambles off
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


## A storehouse or Village Center destroyed by an enemy: the enemy carries off its share of the
## owner's stockpile. Each drop-off building holds an equal share of every material it takes in (the
## stock divided by how many finished drop-offs for it the owner has, this one included), times
## game.json "plunder" "share" (1.0 = all of it). The owner loses it, the destroyer gains it.
func _plunder(b: Dictionary) -> void:
	var by := int(b.get("killer", -1))
	if by < 0 or b.owner < 0 or by == b.owner or not b.done or not is_enemy(by, b.owner):
		return
	var drop: Array = bdef(b).get("dropoff", [])
	if drop.is_empty():
		return
	var share := float(D.game.get("plunder", {}).get("share", 1.0))
	var owner: Dictionary = players[b.owner]
	var taker: Dictionary = players[by]
	var got := {}
	for r in drop:
		var stock := int(owner.res.get(r, 0))
		var n := dropoffs_for(b.owner, r).size()
		if stock <= 0 or n <= 0:
			continue
		var amt := int(stock * share / n)
		if amt <= 0:
			continue
		owner.res[r] = stock - amt
		taker.res[r] = int(taker.res.get(r, 0)) + amt
		got[r] = amt
	if got.is_empty():
		return
	var total := 0
	for r in got:
		total += int(got[r])
	var pl: Dictionary = taker.stats.get("plundered", {})
	for r in got:
		pl[r] = int(pl.get(r, 0)) + int(got[r])
	taker.stats["plundered"] = pl
	var txt := ", ".join(got.keys().map(func(r): return "%d %s" % [got[r], r]))
	var nm: String = bdef(b).get("name", b.type)
	emit_event(by, "You plundered their %s: %s!" % [nm, txt])
	emit_event(b.owner, "The enemy carried off %s from your %s." % [txt, nm])
	var c := center_milli(b)
	loot_fx.append({"x": c.x, "y": c.y, "tick": tick, "text": "+" + txt, "slot": by, "lost": "-" + txt, "from": b.owner})
	if loot_fx.size() > 20:
		loot_fx.pop_front()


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
	if bdef(b).get("bridge", false):
		_occupy(b.tx, b.ty, 1, b.id)      # a finished bridge piece can be walked on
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
	if announce and d.get("bridge", false):
		# a bridge is announced once, when its last piece is done
		if _span_done(b):
			emit_event(b.owner, "%s finished: it can be crossed now." % d.get("name", b.type))
	elif announce:
		emit_event(b.owner, "%s finished." % d.get("name", b.type))
	# the Leader who founded a Village Center moves into it and leaves the map: he isn't needed any more
	# (unless more Village Centers are queued for him). A new Leader can still be trained there.
	if d.get("is_capital", false) and b.owner >= 0:
		for id in active:
			var u: Dictionary = ents[id]
			if u.k == "u" and u.owner == b.owner and u.st == "build" and int(u.get("tgt", 0)) == b.id \
					and "leader" in udef(u).get("tags", []) and u.get("bq", []).is_empty():
				u.st = "retire"
				u.path = []
				emit_event(b.owner, "Your Leader has settled into the %s." % d.get("name", b.type))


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
		var wade := 1.0
		if not flood_mask.is_empty() and flood_mask[idx(clampi(e.x / M, 0, N - 1), clampi(e.y / M, 0, N - 1))] != 0:
			wade = float(disaster_def().get("wade_speed", 1.0))
		spd = maxi(1, int(round(stat(e, "speed", 1) * cold_mul(e, "speed") * wade * M / TPS)))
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
	# troops attacking a building spread out around it: the building remembers which spot each
	# attacker picked (t.spots: unit id -> tile), and a taken spot counts as two tiles further away
	var crowd := {}
	var sieging: bool = e.st == "attack" and t.k == "b"
	if sieging:
		if not t.has("spots"):
			t.spots = {}
		var spots: Dictionary = t.spots
		for uid in spots.keys():
			var o = ents.get(uid)
			if o == null or uid == e.id or o.st != "attack" or int(o.get("tgt", 0)) != t.id:
				spots.erase(uid)
			else:
				crowd[spots[uid]] = int(crowd.get(spots[uid], 0)) + 1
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
			if sieging:
				dd = isqrt(dd) + int(crowd.get(c, 0)) * 2 * M     # straight distance + 2 tiles per attacker there
			if dd < best_d:
				best_d = dd
				best = c
	if best.x < 0:
		return nearest_free(Vector2i(t.tx, t.ty), 6)
	if sieging:
		t.spots[e.id] = best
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
			if tg.is_empty() or (tg.k == "r" and D.resources.get(tg.type, {}).get("obstacle", false)):
				return
			for u in us:
				if udef(u).get("carry", 0) > 0:
					u.st = "gather"
					u.tgt = tg.id
					u.gather_t = _rtype(tg) if tg.k == "r" or bdef(tg).has("resource") else ""      # what they were sent for (if it runs out before they get any)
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
		"lock":
			# close (on = true) or open the gates of a gated bridge or a wall gate: {ids, on}.
			# A whole bridge (and both halves of a gate) open and close together.
			var on := bool(c.get("on", true))
			var todo := []
			for bid in c.get("ids", []):
				var g := ent(int(bid))
				if not g.is_empty() and g.k == "b" and g.owner == slot and bdef(g).get("gate", false):
					todo.append(g)
			var seen := {}
			while not todo.is_empty():
				var g: Dictionary = todo.pop_back()
				if seen.has(g.id):
					continue
				seen[g.id] = true
				g.locked = on
				_occupy(g.tx, g.ty, 1, g.id)
				var mate := ent(int(g.get("pair", 0)))
				if not mate.is_empty():
					todo.append(mate)
				if bdef(g).get("bridge", false):
					for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var nt: Vector2i = Vector2i(g.tx, g.ty) + o
						if inb(nt.x, nt.y):
							var n := ent(occ[idx(nt.x, nt.y)])
							if not n.is_empty() and n.k == "b" and n.type == g.type and n.owner == g.owner:
								todo.append(n)
			if seen.size() > 0:
				emit_event(slot, "Gates %s." % ("closed: nobody gets through" if on else "opened"))
		"wall":
			# a whole line of wall pieces from one click to another: {b, pts: [[x, y], ...]}
			var bt := str(c.get("b", ""))
			if not D.buildings.has(bt) or not D.buildings[bt].get("line", false):
				return
			var builders := us.filter(func(u): return can_unit_build(u, bt))
			var pts: Array = c.get("pts", [])
			if builders.is_empty() or pts.size() > 300:
				return
			var is_bridge: bool = D.buildings[bt].get("bridge", false)
			var brot := 0
			if is_bridge:
				# a bridge runs straight across, along x or along y, and is built from the builders' bank
				pts = pts.filter(func(pt): return pt is Array and pt.size() >= 2)
				if pts.is_empty():
					return
				var p0: Array = pts[0]
				var p1: Array = pts[pts.size() - 1]
				brot = 0 if absi(int(p1[0]) - int(p0[0])) >= absi(int(p1[1]) - int(p0[1])) else 1
				pts = pts.filter(func(pt): return int(pt[1]) == int(p0[1]) if brot == 0 else int(pt[0]) == int(p0[0]))
				var bc := Vector2i(builders[0].x, builders[0].y)
				var a0 := Vector2i(int(pts[0][0]) * M, int(pts[0][1]) * M)
				var a1 := Vector2i(int(pts[pts.size() - 1][0]) * M, int(pts[pts.size() - 1][1]) * M)
				if (a1 - bc).length_squared() < (a0 - bc).length_squared():
					pts.reverse()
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
					if is_bridge:
						b.rot = brot
					placed.append(b.id)
			if placed.is_empty():
				return
			if is_bridge:
				# everyone works on it from the bank outwards, piece by piece (the next piece can only be
				# reached once the one before is done)
				for u in builders:
					if c.get("q", false) and u.st == "build" and _is_site(u, ent(u.tgt)):
						u.bq.append_array(placed)
						continue
					u.st = "build"
					u.tgt = placed[0]
					u.bq = placed.slice(1)
					u.path = []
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
			# each 100 traded moves the prices by "shift" (in thousandths, capped so a price never hits 0)
			var step := mini(900, int(round(float(D.game.get("market", {}).get("shift", 0.03)) * 1000.0)) * n / 100)
			prices[give_r] = maxi(200, _price(give_r) * (1000 - step) / 1000)
			prices[get_r] = mini(10000, _price(get_r) * (1000 + step) / 1000)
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
			# upgrades no building researches (the general ones) are bought straight from the Upgrades window
			if t == "research" and tech_buildings(str(c.get("tech", ""))).is_empty():
				_research_anywhere(slot, str(c.get("tech", "")))
				return
			if b.is_empty() or b.k != "b" or b.owner != slot or not b.done or (t == "train" and b.queue.size() >= 5):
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
				# upgrades cost research points only and take effect at once
				var cost: Dictionary = td.get("cost", {})
				if not can_afford(slot, cost):
					return
				pay(slot, cost)
				_learn(slot, what, cost)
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
				b.rally = Vector2i(int(c.x), int(c.y))     # (-1, -1): no spawn point
				b.rally_i = 0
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
			_go_awol(slot)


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
				for u in e.get("garrison", []):
					if u.type == type:
						n += 1
				for q in e.queue:
					if q.k == "u" and q.id == type:
						n += 1
	return n


## The building types that research this upgrade ([] = none: bought from the Upgrades window).
func tech_buildings(tech: String) -> Array:
	var out := []
	for bt in D.buildings:
		if tech in D.buildings[bt].get("researches", []):
			out.append(bt)
	return out


func _research_anywhere(slot: int, tech: String) -> void:
	if not D.techs.has(tech) or players[slot].techs.has(tech) or not has_reqs(slot, D.techs[tech].get("requires", [])):
		return
	if not tech_allowed(slot, tech):
		return
	var cost: Dictionary = D.techs[tech].get("cost", {})
	if not can_afford(slot, cost):
		return
	pay(slot, cost)
	_learn(slot, tech, cost)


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
	# the cell lists are emptied and refilled rather than thrown away and made again every tick
	# (cells nobody has stood in for a while are dropped now and then, so the table doesn't grow)
	if tick % 300 == 0:
		_grid.clear()
	else:
		for k in _grid:
			(_grid[k] as Array).clear()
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
		# who is working which farm (in the order they got there: see below). Only buildings (fields)
		# are ever asked about, so trees, bushes and mines aren't recorded (that was most of the cost).
		if e.st == "gather" or e.st == "return":
			var tg = ents.get(e.tgt)
			if tg != null and tg.k == "b":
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
	if disaster.get("active", false) and disaster.id == "blizzard":
		reach = maxi(1, int(round(reach * float(disaster_def().get("warm_radius_mul", 1.0)))))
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


# ================================================================ natural disasters
## Lobby option. At the start of every season (not the first spring) there's a 10% chance
## (game.json "disasters") of that season's disaster some time in the season:
## spring a flood, summer a wildfire, autumn locusts, winter a blizzard.

func disaster_def() -> Dictionary:
	if disaster.is_empty():
		return {}
	return D.game.get("disasters", {}).get("list", {}).get(str(disaster.season), {})


func _roll_disaster() -> void:
	if not disaster.is_empty():
		return
	var sn := season()
	var dd: Dictionary = D.game.disasters.get("list", {}).get(sn, {})
	if dd.is_empty():
		return
	if rand(100) >= int(D.game.disasters.get("chance", 10)):
		return
	# with short seasons (1 or 5 minutes) a disaster is cut down to fit inside its season
	var dur := mini(int(dd.get("duration", 60)) * TPS, season_ticks * 7 / 10)
	var start := tick + season_ticks * (15 + rand(40)) / 100
	start = clampi(start, tick + 1, maxi(tick + 1, tick + season_ticks - dur - TPS))
	disaster = {"id": str(dd.id), "season": sn, "start": start, "end": start + dur, "active": false}


## Start one right away (tests; the "always" lobby value isn't offered).
func force_disaster(sn: String) -> void:
	var dd: Dictionary = D.game.disasters.list[sn]
	disaster = {"id": str(dd.id), "season": sn, "start": tick + 1, "end": tick + 1 + int(dd.get("duration", 60)) * TPS, "active": false}


func _update_disaster() -> void:
	if not disaster.active:
		if tick >= int(disaster.start):
			_start_disaster()
		return
	if tick >= int(disaster.end) or (disaster.id == "wildfire" and disaster.burning.is_empty()):
		_end_disaster()
		return
	match disaster.id:
		"wildfire":
			if tick % TPS == 0:
				_fire_tick()
		"locusts":
			_locust_tick()


func _start_disaster() -> void:
	var dd := disaster_def()
	disaster.active = true
	disaster_n += 1
	disaster.n = disaster_n
	match disaster.id:
		"flood":
			_start_flood(dd)
		"wildfire":
			if not _start_fire():
				disaster = {}       # no trees left anywhere: nothing burns
				return
		"locusts":
			_start_locusts()
		"blizzard":
			disaster.x = N * M / 2
			disaster.y = N * M / 2
	for p in players:
		recompute(p.slot)
		emit_event(p.slot, "%s! %s" % [dd.get("name", ""), str(dd.get("text", "")).split("\n")[0]])
	_update_cold()


func _end_disaster() -> void:
	var dd := disaster_def()
	var id: String = disaster.id
	var msg := "The %s is over." % str(dd.get("name", "")).to_lower()
	match id:
		"flood":
			var silt := int(dd.get("silt", 0))
			for fid in disaster.get("fields", []):
				var f = ents.get(fid)
				if f != null and f.has("soil"):
					f.soil = mini(100, int(f.soil) + silt)
				if f != null:
					f.erase("dz")
			flood_mask = PackedByteArray()
			msg = "The flood waters drain away, leaving rich silt: the flooded fields' soil is better now."
		"wildfire":
			msg = "The wildfire has burned itself out."
		"locusts":
			msg = "The locusts have moved on."
		"blizzard":
			msg = "The blizzard blows over."
	disaster = {}
	for p in players:
		recompute(p.slot)
		emit_event(p.slot, msg)
	_update_cold()


# ---- spring: flood. Land within a few tiles of water goes under; fields there grow nothing.
func _start_flood(dd: Dictionary) -> void:
	var reach := int(dd.get("reach", 3))
	# distance from water (in steps of one tile, diagonals too), two passes over the map
	var big := 1 << 20
	var dist := PackedInt32Array()
	dist.resize(N * N)
	for i in N * N:
		dist[i] = 0 if terrain[i] == 3 else big
	for y in N:
		for x in N:
			var i := y * N + x
			var d := dist[i]
			if x > 0: d = mini(d, dist[i - 1] + 1)
			if y > 0:
				d = mini(d, dist[i - N] + 1)
				if x > 0: d = mini(d, dist[i - N - 1] + 1)
				if x < N - 1: d = mini(d, dist[i - N + 1] + 1)
			dist[i] = d
	for y in range(N - 1, -1, -1):
		for x in range(N - 1, -1, -1):
			var i := y * N + x
			var d := dist[i]
			if x < N - 1: d = mini(d, dist[i + 1] + 1)
			if y < N - 1:
				d = mini(d, dist[i + N] + 1)
				if x < N - 1: d = mini(d, dist[i + N + 1] + 1)
				if x > 0: d = mini(d, dist[i + N - 1] + 1)
			dist[i] = d
	flood_mask = PackedByteArray()
	flood_mask.resize(N * N)
	var any := -1
	for i in N * N:
		if dist[i] > 0 and dist[i] <= reach:
			flood_mask[i] = 1
			if any < 0 or (i * 7919) % 101 == 0:
				any = i
	if any >= 0:
		disaster.x = (any % N) * M + M / 2
		disaster.y = (any / N) * M + M / 2
	var fields := []
	var pct := int(dd.get("damage_pct", 0))
	for id in active:
		var b: Dictionary = ents[id]
		if b.k != "b" or b.owner < 0:
			continue
		var n := size_of(b)
		var wet := false
		for yy in range(b.ty, b.ty + n):
			for xx in range(b.tx, b.tx + n):
				if inb(xx, yy) and flood_mask[idx(xx, yy)] != 0:
					wet = true
		if not wet:
			continue
		if bdef(b).has("resource"):
			b.dz = int(disaster.end)
			fields.append(id)
		elif b.done and pct > 0:
			b.hp = maxi(1, b.hp - max_hp(b) * pct / 100)
	disaster.fields = fields


func flooded(tx: int, ty: int) -> bool:
	return not flood_mask.is_empty() and inb(tx, ty) and flood_mask[idx(tx, ty)] != 0


# ---- summer: wildfire. Starts in a wood and spreads from tree to tree.
func _trees_near(tx: int, ty: int, r: int) -> Array:
	var out := []
	var cells: Dictionary = _rgrid.get("wood", {})
	for gy in range(floori(float(ty - r) / CELL), floori(float(ty + r) / CELL) + 1):
		for gx in range(floori(float(tx - r) / CELL), floori(float(tx + r) / CELL) + 1):
			for id in cells.get(Vector2i(gx, gy), []):
				var t = ents.get(id)
				if t != null and absi(t.tx - tx) <= r and absi(t.ty - ty) <= r:
					out.append(id)
	return out


func _start_fire() -> bool:
	var cells: Dictionary = _rgrid.get("wood", {})
	var keys := cells.keys().filter(func(k): return cells[k].size() > 0)
	if keys.is_empty():
		return false
	# a proper wood: the best of a few random tries
	var best := 0
	var best_n := -1
	for k in 24:
		var cell: Array = cells[keys[rand(keys.size())]]
		var t: Dictionary = ents[cell[rand(cell.size())]]
		var n := _trees_near(t.tx, t.ty, 2).size()
		if n > best_n:
			best_n = n
			best = t.id
	var first: Dictionary = ents[best]
	disaster.burning = {best: tick}
	disaster.lit = 1
	disaster.x = first.tx * M + M / 2
	disaster.y = first.ty * M + M / 2
	return true


func _fire_tick() -> void:
	var dd := disaster_def()
	var burn := int(dd.get("burn_seconds", 14)) * TPS
	var burning: Dictionary = disaster.burning
	var bdps := int(dd.get("building_dps", 5))
	var udps := int(dd.get("unit_dps", 3))
	var spread := tick % (2 * TPS) == 0
	var new_fire := []
	for id in burning.keys():
		var t = ents.get(id)
		if t == null:
			burning.erase(id)        # chopped down meanwhile
			continue
		if tick - int(burning[id]) >= burn:
			burning.erase(id)
			scorch.append({"x": t.tx, "y": t.ty, "tick": tick})
			kill(t)
			continue
		# heat: buildings right next to it, anyone standing in it
		var key := Vector2i(t.tx / CELL, t.ty / CELL)
		for gy in range(key.y - 1, key.y + 2):
			for gx in range(key.x - 1, key.x + 2):
				for bid in _bgrid.get(Vector2i(gx, gy), []):
					var b = ents.get(bid)
					if b == null or b.owner < 0 or dying.has(bid):
						continue
					var n := size_of(b)
					if t.tx >= b.tx - 1 and t.tx <= b.tx + n and t.ty >= b.ty - 1 and t.ty <= b.ty + n:
						b.hp -= bdps
						if b.hp <= 0:
							dying[bid] = true
				for uid in _grid.get(Vector2i(gx, gy), []):
					var u = ents.get(uid)
					if u == null or dying.has(uid):
						continue
					if absi(u.x - (t.tx * M + M / 2)) <= M and absi(u.y - (t.ty * M + M / 2)) <= M:
						u.hp -= udps
						if u.hp <= 0:
							dying[uid] = true
		if spread and int(disaster.lit) < int(dd.get("max_trees", 70)) and rand(100) < int(dd.get("spread_chance", 30)):
			var near := _trees_near(t.tx, t.ty, int(dd.get("spread_range", 2))).filter(func(n): return not burning.has(n) and not new_fire.has(n))
			if near.size() > 0:
				new_fire.append(near[rand(near.size())])
	for id in new_fire:
		burning[id] = tick
		disaster.lit = int(disaster.lit) + 1


# ---- autumn: locusts. A swarm flies from field to field and strips them.
func _start_locusts() -> void:
	# comes in from a random edge of the map
	var side := rand(4)
	var along := rand(N) * M
	var edge: Vector2i = [Vector2i(along, 0), Vector2i(N * M - 1, along), Vector2i(along, N * M - 1), Vector2i(0, along)][side]
	disaster.x = edge.x
	disaster.y = edge.y
	disaster.hover = 0
	disaster.visited = []
	_locust_target()


func _locust_target() -> void:
	var fields := []
	for p in players:
		if not p.alive:
			continue
		for id in buildings_of(p.slot):
			var b: Dictionary = ents[id]
			if b.done and bdef(b).has("resource") and not disaster.visited.has(id):
				fields.append(id)
	if fields.is_empty():
		disaster.tx = rand(N) * M
		disaster.ty = rand(N) * M
		return
	# the closest few fields, one of them at random
	var here := Vector2i(int(disaster.x), int(disaster.y))
	fields.sort_custom(func(a, b):
		var ca := center_milli(ents[a])
		var cb := center_milli(ents[b])
		var da: int = (ca.x - here.x) * (ca.x - here.x) / M + (ca.y - here.y) * (ca.y - here.y) / M
		var db: int = (cb.x - here.x) * (cb.x - here.x) / M + (cb.y - here.y) * (cb.y - here.y) / M
		return da < db or (da == db and a < b))
	var pick: int = fields[rand(mini(3, fields.size()))]
	disaster.visited.append(pick)
	var c := center_milli(ents[pick])
	disaster.tx = c.x
	disaster.ty = c.y


func _locust_tick() -> void:
	var dd := disaster_def()
	var dx: int = int(disaster.tx) - int(disaster.x)
	var dy: int = int(disaster.ty) - int(disaster.y)
	var dist := isqrt(dx * dx + dy * dy)
	var spd := int(float(dd.get("speed", 2.0)) * M / TPS)
	if dist > spd:
		disaster.x = int(disaster.x) + dx * spd / dist
		disaster.y = int(disaster.y) + dy * spd / dist
	else:
		disaster.x = int(disaster.tx)
		disaster.y = int(disaster.ty)
		disaster.hover = int(disaster.hover) + 1
		if int(disaster.hover) >= int(dd.get("hover_seconds", 12)) * TPS:
			disaster.hover = 0
			_locust_target()
	if tick % TPS != 0:
		return
	# eating: fields under the swarm grow nothing, bushes get stripped
	var r := int(dd.get("radius", 7))
	var cx := int(disaster.x) / M
	var cy := int(disaster.y) / M
	for gy in range(floori(float(cy - r) / CELL), floori(float(cy + r) / CELL) + 1):
		for gx in range(floori(float(cx - r) / CELL), floori(float(cx + r) / CELL) + 1):
			for bid in _bgrid.get(Vector2i(gx, gy), []):
				var b = ents.get(bid)
				if b != null and bdef(b).has("resource") and absi(b.tx - cx) <= r and absi(b.ty - cy) <= r:
					b.dz = tick + 2 * TPS
			for rid in _rgrid.get("food", {}).get(Vector2i(gx, gy), []).duplicate():
				var f = ents.get(rid)
				if f == null or D.resources.get(f.type, {}).get("huntable", false) or D.resources.get(f.type, {}).get("water", false) or absi(f.tx - cx) > r or absi(f.ty - cy) > r:
					continue
				f.amount -= int(dd.get("bush_eat", 2))
				if f.amount <= 0:
					kill(f)



func step() -> void:
	tick += 1
	quiet_gone.clear()
	if season_ticks > 0 and tick % season_ticks == 0:
		# a new season: everyone's numbers change, and everyone hears about it
		for p in players:
			recompute(p.slot)
			var sd := season_def()
			emit_event(p.slot, "%s has come. %s" % [sd.get("name", ""), str(sd.get("text", "")).split("\n")[0]])
		if disasters_on:
			_roll_disaster()
		_update_cold()
	elif season_ticks > 0 and tick % 10 == 0:
		_update_cold()
	if not disaster.is_empty():
		_update_disaster()
	# who-is-where grid (for finding enemies, farm workers): every 4th tick is plenty (0.4 s: units
	# move well under a tile in that time and the grid's cells are 8 tiles wide; fields also get their
	# workers recorded straight away by _claim)
	if tick % 4 == 1 or _grid.is_empty():
		var t0 := Time.get_ticks_usec() if profiling else 0
		_build_grid()
		if profiling:
			_prof("grid", t0)
	if not _beasts.is_empty():
		_update_beasts()
	var ids := active.duplicate()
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
				_plunder(t)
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
		scorch = scorch.filter(func(st): return tick - int(st.tick) < 300 * TPS)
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
			# how much of the bill went unpaid decides how many go hungry
			var short := 1.0 if due <= 0 else float(due - eaten) / float(due)
			var food0 := int(p.res.get("food", 0))
			_starve(p, clampf(short, 0.1, 1.0))
			# (if the dead were just eaten there's food: no one goes hunting the living this time)
			if int(p.res.get("food", 0)) <= food0:
				_maybe_hunt(p)
		if int(p.get("despair_until", 0)) > 0 and tick >= int(p.despair_until):
			p.despair_until = 0
			recompute(p.slot)
		_burn_firewood(p)


## No food: people go hungry, grow weaker and die. The hunger is as heavy as the food falls short
## (`short`: the unpaid share of the bill, worth `damage` per person), and it falls on soldiers first,
## then the weakest villagers: a famine thins the town down to what its food can feed (the army
## deserts first) instead of every villager dying in the same minute. After a long famine the survivors, desperate, eat the dead: a little food, but it shakes them
## (they work slower for a while).
func _starve(p: Dictionary, short := 1.0) -> void:
	var hg: Dictionary = D.game.get("hunger", {})
	var dmg := int(hg.get("damage", 2))
	var dead := 0
	var mine := []
	for id in active:
		var e: Dictionary = ents.get(id, {})
		# (one driven to hunt the others, or eating its kill, is getting its food another way)
		if not e.is_empty() and e.k == "u" and e.owner == p.slot and not (e.st in ["cannibal", "feast"]):
			mine.append(e)
		# (those inside a tower or palace go hungry too)
		elif not e.is_empty() and e.k == "b" and e.owner == p.slot:
			mine.append_array(e.get("garrison", []))
	if mine.is_empty():
		return
	# who goes hungry first: soldiers (they grow nothing), then the weakest; ties by id
	mine.sort_custom(func(a, b):
		var va: int = 1 if udef(a).get("can_build", false) else 0
		var vb: int = 1 if udef(b).get("can_build", false) else 0
		if va != vb:
			return va < vb
		if int(a.hp) != int(b.hp):
			return int(a.hp) < int(b.hp)
		return int(a.id) < int(b.id))
	# the hunger falls on as few as it can: soldiers first (an unpaid army deserts), then villagers,
	# so those still working the fields keep their strength as long as possible
	var budget := maxi(dmg, int(ceil(mine.size() * short)) * dmg)
	for e in mine:
		if budget <= 0:
			break
		var hit := mini(mini(budget, int(e.hp)), dmg * 3)     # (no one wastes away in a single meal-time)
		budget -= hit
		e.hp -= hit
		if e.hp <= 0:
			stat_add(p.slot, "units_lost")
			stat_add(p.slot, "starved")
			if ents.has(e.id):
				kill(e)
			else:
				_die_inside(e)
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
	t.hurt = tick
	if t.hp <= 0:
		# where the body lies (drawn under the feast), then crouch right over it to eat
		e.body = {"x": t.x, "y": t.y, "type": t.type, "face": t.get("face", 1)}
		var dx: int = e.x - t.x
		var dy: int = e.y - t.y
		var ln := maxi(1, isqrt(dx * dx + dy * dy))
		e.x = t.x + dx * (M * 50 / 100) / ln
		e.y = t.y + dy * (M * 50 / 100) / ln
		if (t.x - e.x) - (t.y - e.y) != 0:
			e.face = 1 if (t.x - e.x) - (t.y - e.y) > 0 else -1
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


## The Village Center has fallen: the player is out, and everyone they had left goes AWOL. Villagers
## and soldiers alike drop what they're doing and attack whatever is closest (any other player's people
## or buildings), one after another, until they're killed. Buildings stop working; anyone sheltering
## in a tower comes out to join them.
func _go_awol(slot: int) -> void:
	_emask.clear()        # (who counts as an enemy has changed for everyone)
	var n := 0
	for id in active.duplicate():
		var b: Dictionary = ents.get(id, {})
		if b.is_empty() or b.owner != slot or b.k != "b":
			continue
		b.queue = []
		if not b.get("garrison", []).is_empty():
			eject(b)
	for id in active:
		var e: Dictionary = ents[id]
		if e.owner != slot or e.k != "u":
			continue
		e.awol = true
		e.st = "idle"
		e.path = []
		e.prev = {}
		e.bq = []
		e.tgt = 0
		n += 1
	if n > 0:
		emit_event(-1, "With their Village Center gone, %s's %d people have gone AWOL: they attack anything near them!" % [players[slot].name, n])


## An AWOL unit with nothing to attack looks for the nearest victim: first close by, then anywhere.
func _awol_target(e: Dictionary) -> void:
	var foe := _find_enemy(e, 24 * M, true)
	if foe.is_empty() and (tick + e.id) % (3 * TPS) == 0:
		var bd := 1 << 62
		for id in active:
			var t: Dictionary = ents[id]
			if t.owner < 0 or t.owner == e.owner or t.hp <= 0 or t.k == "r":
				continue
			var d := dist_to(e, t)
			if d < bd or (d == bd and t.id < foe.get("id", 1 << 30)):
				bd = d
				foe = t
	if not foe.is_empty():
		e.st = "attack"
		e.tgt = foe.id
		e.path = []


## Medicine: a second's worth of healing.
func _heal(e: Dictionary) -> void:
	var heal := stat(e, "heal_per_second", 0)
	if heal > 0 and e.hp < max_hp(e):
		e.heal_acc += int(round(heal * 100)) * TPS
		while e.heal_acc >= 100 * TPS:
			e.heal_acc -= 100 * TPS
			e.hp = mini(e.hp + 1, max_hp(e))


func _update_unit(e: Dictionary) -> void:
	if e.cd > 0:
		e.cd -= 1
	if e.get("awol", false) and e.st != "attack" and (tick + e.id) % 5 == 0:
		_awol_target(e)
	# healing (Medicine): checked once a second rather than every tick
	if (tick + e.id) % TPS == 0:
		_heal(e)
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
		"retire":
			_do_retire(e)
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
		if not _retarget(e, _job_t(e, "wood")):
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
	var full := int(stat(e, "range", 1) * M)
	var rng := full
	if t.k == "u":
		rng = maxi(rng, 900)
	elif full <= 2 * M:
		rng = mini(rng, REACH)      # hand-to-hand troops walk right up against a building
	var d := dist_to(e, t)
	# (if no spot against it can be reached, they hit it from where they ended up, as before)
	if d > rng and t.k == "b" and d <= full and (e.path.is_empty() or e.pi >= e.path.size()) \
			and tile_of(e) == e.get("goal", Vector2i(-9, -9)) and int(e.get("repath_at", 0)) > tick:
		rng = full
	# ...and they finish walking to their own spot first, so a crowd spreads out around it
	var walking: bool = t.k == "b" and full <= 2 * M and not (e.path.is_empty() or e.pi >= e.path.size())
	if d <= rng and not walking:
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
			# chasing: plan a new route when the old one ran out, or now and then if the target has
			# moved to another tile since (less often while it's still far off)
			var tt := tile_of(t)
			var every := 24 if d > 15 * M else 8
			if e.path.is_empty() or e.pi >= e.path.size() \
					or ((tick + e.id) % every == 0 and tt != e.get("chase_t", Vector2i(-9, -9))):
				set_path(e, tt)
				e.chase_t = tt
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
	quiet_gone[e.id] = true
	e.path = []
	e.cd = 0
	if not t.has("garrison"):
		t.garrison = []
	t.garrison.append(e)


## A Leader walking into the Village Center he founded: once at the door he's gone for good
## (not a death: it doesn't count on the scoreboard).
func _do_retire(e: Dictionary) -> void:
	var t := ent(int(e.get("tgt", 0)))
	if t.is_empty() or t.k != "b" or t.owner != e.owner or not t.done:
		e.st = "idle"
		e.path = []
		return
	if dist_to(e, t) > REACH:
		_move_near(e, t)
		return
	ents.erase(e.id)
	order.erase(e.id)
	active.erase(e.id)
	quiet_gone[e.id] = true
	_update_pop()


## A unit dying inside a building (of hunger): just gone from the list of those inside.
func _die_inside(u: Dictionary) -> void:
	for id in active:
		var b: Dictionary = ents[id]
		if b.k == "b" and b.get("garrison", []).has(u):
			b.garrison.erase(u)
			return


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
	# mid-load at the same tree / bush / pit / field: just keep working, item after item, until the
	# load's full (everything about the job was checked when the load started: see e.cont below)
	# (e.cont: the item just finished on the previous tick at this very target)
	var going_on: bool = e.timer == 0 and int(e.get("cont", 0)) == e.tgt and int(e.get("cont_t", -9)) == tick - 1
	if e.path.is_empty() and (e.timer > 0 or going_on):
		var w = ents.get(e.tgt)
		if w != null and int(w.get("dz", 0)) > tick:
			e.act_tick = tick       # a flooded field, or locusts on it: nothing to pick
			return
		if w != null and not w.get("alive", false) and (e.timer + 1 < int(e.get("gt", 10)) or going_on or e.get("rt") != null):
			e.timer += 1
			e.act_tick = tick
			if e.timer < int(e.get("gt", 10)):
				return
			_gathered_one(e, w)
			return
	var t := ent(e.tgt)
	if not _is_gatherable(e, t):
		if not _retarget(e, _job_t(e, "food")):
			e.st = "return" if e.carry_n > 0 else "idle"
			e.path = []
		return
	_claim(t, e)
	var rtype := _rtype(t)
	e.gather_t = rtype
	var cap := carry_cap(e, t, rtype)
	if t.k == "b" and bdef(t).get("resource", {}).has("carry"):
		cap = mini(cap, int(bdef(t).resource.carry))     # a farmer brings in a smaller load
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
	if int(t.get("dz", 0)) > tick:
		return          # a flooded field, or locusts on it: the farmer waits for it to come back
	if e.timer == 0:
		e.gt = _gather_ticks(e, rtype)   # worked out once per load, not every tick
		if t.k == "b":
			var mul := stat(t, "farm_rate", 1.0) * (soil_mul(int(t.soil)) if t.has("soil") else 1.0) \
				* float(bdef(t).resource.get("rate", 1.0))     # farms: how fast fields grow (buildings.json)
			e.gt = maxi(1, int(round(e.gt / maxf(mul, 0.05))))
	e.timer += 1
	if hunting:
		if e.timer >= TPS * 2:
			e.timer = 0
			shots.append([Vector2i(e.x, e.y), center_milli(t), tick])
			_wound_beast(t, e)
		return
	# what this load is (so the next items can skip all the checks above)
	e.rt = rtype
	e.cap = cap
	if e.timer >= int(e.get("gt", 10)):
		_gathered_one(e, t)


## How many pieces of this material a villager can carry home: their carrying capacity ("carry", a
## weight) divided by how heavy one piece is (game.json "carry_weights"; meat from a hunt brings its
## hide too). Weights are worked in tenths so it stays whole numbers on every computer.
func carry_cap(e: Dictionary, t: Dictionary, rtype: String) -> int:
	var w: Dictionary = D.game.get("carry_weights", {})
	var cap10 := int(round(stat(e, "carry", 20) * 10))
	var piece := int(round(float(w.get(rtype, 1)) * 10))
	if t.k == "r" and D.resources.get(t.type, {}).get("huntable", false):
		piece += int(round(float(w.get("hide", 0)) * 10))
	return maxi(1, cap10 / maxi(1, piece))


## A spear hits a wild animal. Small game drops at once; big game takes a few (resources.json "hp").
## Animals with "aggressive" turn on whoever hurt them: they charge, gore, and calm down once left alone.
func _wound_beast(t: Dictionary, hunter: Dictionary) -> void:
	t.hp -= 1
	t.hurt = tick
	if t.hp > 0:
		var ag: Dictionary = D.resources.get(t.type, {}).get("aggressive", {})
		if ag.is_empty():
			return
		if not t.has("ax"):
			var c := center_milli(t)
			t.ax = c.x
			t.ay = c.y
		t.angry = hunter.id
		t.calm_at = tick + int(float(ag.get("calm", 6)) * TPS)
		if not _beasts.has(t.id):
			_beasts.append(t.id)
		return
	t.alive = false
	_settle_beast(t)


## Angry animals: run at the one who hurt them and gore them; once that one is gone, dead, far from
## the animal's grazing spot, or has left it alone a while, it walks back and grazes again.
func _update_beasts() -> void:
	for id in _beasts.duplicate():
		var b = ents.get(id)
		if b == null or not b.get("alive", false) or not b.has("ax"):
			_beasts.erase(id)
			continue
		var ag: Dictionary = D.resources[b.type].get("aggressive", {})
		var home := Vector2i(b.tx * M + M / 2, b.ty * M + M / 2)
		var foe = ents.get(int(b.get("angry", 0)))
		var leash := int(ag.get("leash", 8)) * M
		var chasing: bool = foe != null and foe.k == "u" and foe.hp > 0 and tick < int(b.calm_at) \
			and _dist_pt(home, foe) <= leash
		var goal: Vector2i = Vector2i(foe.x, foe.y) if chasing else home
		var dx: int = goal.x - int(b.ax)
		var dy: int = goal.y - int(b.ay)
		var d := isqrt(dx * dx + dy * dy)
		var reach := 560 if chasing else 0
		if d > reach + (40 if chasing else 0):
			var spd := int(float(ag.get("speed", 1.6)) * M / TPS)
			if not chasing:
				spd = spd * 2 / 3          # trots back
			var s := mini(spd, d - reach)
			var nx: int = int(b.ax) + dx * s / d
			var ny: int = int(b.ay) + dy * s / d
			if not chasing or (inb(nx / M, ny / M) and terrain[idx(nx / M, ny / M)] != 3):
				b.ax = nx
				b.ay = ny
			if dx - dy != 0:
				b.face = 1 if dx - dy > 0 else -1
			if not chasing and d - s <= 2:
				b.erase("ax")
				b.erase("ay")
				b.erase("angry")
				b.erase("calm_at")
				_beasts.erase(id)
		elif not chasing:
			# already standing on its own spot (it was charged back to exactly here): settle down
			b.erase("ax")
			b.erase("ay")
			b.erase("angry")
			b.erase("calm_at")
			_beasts.erase(id)
		elif tick >= int(b.get("gore_at", 0)):
			b.gore_at = tick + int(float(ag.get("rate", 1.5)) * TPS)
			b.gored = tick
			foe.hp -= int(ag.get("damage", 3))
			foe.hurt = tick
			if foe.hp <= 0 and not dying.has(foe.id):
				dying[foe.id] = true


## A wild animal falls where it stood: if it was out of its spot, the carcass moves to that tile (if
## free) so butchering happens where the body lies.
func _settle_beast(t: Dictionary) -> void:
	_beasts.erase(t.id)
	if not t.has("ax"):
		return
	var nt := Vector2i(int(t.ax) / M, int(t.ay) / M)
	t.erase("ax")
	t.erase("ay")
	t.erase("angry")
	if nt == Vector2i(t.tx, t.ty) or not inb(nt.x, nt.y) or terrain[idx(nt.x, nt.y)] == 3 or occ[idx(nt.x, nt.y)] != 0:
		return
	_index_remove(t)
	_occupy(t.tx, t.ty, 1, 0)
	t.tx = nt.x
	t.ty = nt.y
	_occupy(t.tx, t.ty, 1, t.id)
	_index_add(t)
	_nudge_units(t.tx, t.ty, 1)


## The material a villager is working on: what they were last gathering (or sent to gather), else
## what they carry. (Their load alone could be from an older job, or empty.)
func _job_t(e: Dictionary, fallback: String) -> String:
	var g := str(e.get("gather_t", ""))
	if g != "":
		return g
	return e.carry_t if e.carry_t != "" else fallback


## One item gathered (a piece of fruit, a log, a lump of clay...). With room for more the villager
## carries straight on at the same spot (e.cont); with a full load they head for the drop-off.
func _gathered_one(e: Dictionary, t: Dictionary) -> void:
	e.timer = 0
	e.carry_t = str(e.get("rt", "food"))
	e.carry_n += 1
	if t.k == "r" and D.resources.get(t.type, {}).get("huntable", false):
		e.hides = int(e.get("hides", 0)) + 1     # meat from a hunt: its hide comes home too
	if e.carry_n >= int(e.get("cap", 10)):
		e.cont = 0
		e.st = "return"
		e.path = []
	else:
		e.cont = t.id
		e.cont_t = tick
	# permanent farms never run down
	if t.k == "b" and bdef(t).resource.get("infinite", false):
		return
	t.amount -= 1
	if t.amount <= 0:
		if t.k == "b":
			emit_event(t.owner, "A farm ran out of food.")
		e.cont = 0
		kill(t)


## How far (tiles) a villager looks for more of the same once their tree, deposit, animal or shoal is
## used up, before giving up and standing idle.
const RETARGET_RADIUS := 20


func _retarget(e: Dictionary, rtype: String) -> bool:
	# a farmer goes back to their own field whenever there's room on it
	var field := ent(int(e.get("field", 0)))
	if not field.is_empty() and _rtype(field) == rtype and _is_gatherable(e, field):
		e.tgt = field.id
		e.path = []
		_claim(field, e)
		return true
	# otherwise: what's nearest a drop-off (shortest trips home), then the nearest of the kind around
	# where they were working (then around where they are)
	var best := {}
	if int(e.get("field", 0)) == 0:
		var nd := resource_near_dropoff(e.owner, rtype, Vector2i(e.x, e.y), RETARGET_RADIUS)
		if not nd.is_empty() and _dist_pt(Vector2i(e.x, e.y), nd) <= RETARGET_RADIUS * M:
			e.tgt = nd.id
			e.path = []
			_claim(nd, e)
			return true
	var origins := [Vector2i(e.x, e.y)]
	if e.has("wx"):
		origins.push_front(Vector2i(int(e.wx), int(e.wy)))
	for from in origins:
		best = nearest_resource(from, rtype, RETARGET_RADIUS)
		var best_d := _dist_pt(from, best) if not best.is_empty() else RETARGET_RADIUS * M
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
		# hides from hunted animals come back as leather (counted per piece of meat in the load,
		# so a load topped up with berries still brings its hides)
		var hides := int(e.get("hides", 0))
		if hides > 0:
			var per := int(D.game.get("leather_per_food", 3))
			players[e.owner].res["leather"] = players[e.owner].res.get("leather", 0) + (hides + per - 1) / per
			stat_res(e.owner, "made", "leather", (hides + per - 1) / per)
	var rt: String = e.carry_t
	e.carry_n = 0
	e.hides = 0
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
	# how much this builder adds each tick, and the site's total and full HP: worked out when they
	# start on a site and refreshed every 2 s (upgrades, the cold), not looked up every tick
	if int(e.get("bsite", 0)) != t.id or tick >= int(e.get("brefresh", 0)):
		e.bsite = t.id
		e.brefresh = tick + 20
		e.badd = maxi(1, int(round(1000 * stat(e, "build_rate", 1) * cold_mul(e, "build"))))
		e.btotal = maxi(1, int(round(stat(t, "build_time", 20) * TPS * 1000)))
		e.bmhp = max_hp(t)
	var add: int = e.badd
	var total: int = e.btotal
	var mhp: int = e.bmhp
	t.prog += add
	t.hp = mini(mhp, t.hp + maxi(1, mhp * add / total))
	# a two-piece gate goes up as one: both halves share the work done and the health it has so far
	# (else builders on opposite halves each built their own, and the untouched half sat at 1 HP)
	if t.has("pair"):
		var mate = ents.get(int(t.pair))
		if mate != null and not mate.done:
			mate.prog = t.prog
			mate.hp = t.hp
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
	# those inside heal too (once a second)
	if (tick + b.id) % TPS == 0 and not b.get("garrison", []).is_empty():
		for u in b.garrison:
			_heal(u)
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
				# to the spawn point, each new one a step aside from the last so they gather round the flag
				var ring := _formation(b.rally, 9)
				if ring.size() > 1 and ring[0] == b.rally:
					ring.pop_front()      # (the flag's own tile stays clear, so you can see it)
				var k := int(b.get("rally_i", 0))
				b.rally_i = k + 1
				u.st = "move"
				set_path(u, ring[k % ring.size()])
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
		# (upgrades are instant now; an old queued one just finishes)
		b.queue.pop_front()
		b.qprog = 0
		_learn(slot, q.id, q.cost)


## A player gets an upgrade: its effects apply at once, and the research spent on it counts
## towards founding a civilization.
func _learn(slot: int, tech: String, cost: Dictionary) -> void:
	players[slot].techs[tech] = true
	var was_ready := can_choose_civ(slot)
	players[slot].tech_points += int(cost.get("research", 0))
	recompute(slot)
	emit_event(slot, "Researched %s." % D.techs[tech].get("name", tech))
	if not was_ready and can_choose_civ(slot):
		emit_event(slot, "You can now found a civilization! Open the Upgrades window (T).")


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
	# a beaten player's people have gone AWOL: they attack anyone, and everyone fights them
	if not players[a].alive or not players[b].alive:
		return true
	var ta: int = players[a].team
	return ta == 0 or ta != int(players[b].team)


func side_of(slot: int):
	var t: int = players[slot].team
	return t if t > 0 else -1 - slot


## Did this player win (alone or with their team)?
func is_winner(slot: int) -> bool:
	return winner >= 0 and slot in winners


## The unit types that are villagers (they gather and build): "villager", plus any a mod adds.
var _vtypes: Array = []


func _villager_types() -> Array:
	if _vtypes.is_empty():
		for t in D.units:
			var d: Dictionary = D.units[t]
			if "civilian" in d.get("tags", []) and int(d.get("carry", 0)) > 0:
				_vtypes.append(t)
	return _vtypes


## Has this player a villager (outside or inside a building), one in training, or a way to make one:
## a finished building that trains them and the price of one (or, with a Market, enough of something
## else to trade for the one material they're short of)?
func _has_or_can_make_villager(p: Dictionary) -> bool:
	var slot: int = p.slot
	var vt := _villager_types()
	for id in active:
		var e: Dictionary = ents[id]
		if e.owner == slot and _is_villager(e):
			return true
	var trainers := []
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		for u in b.get("garrison", []):
			if _is_villager(u):
				return true
		if not b.done:
			continue
		for q in b.queue:
			if q.k == "u" and q.id in vt:
				return true
		for t in bdef(b).get("trains", []):
			if t in vt and not t in trainers:
				trainers.append(t)
	trainers.sort()
	for t in trainers:
		var cost := unit_cost(slot, t)
		if can_afford(slot, cost):
			return true
		if not has_market(slot):
			continue
		# short of exactly one material: could the market make it up?
		var short := []
		for r in cost:
			var miss := int(cost[r]) - int(p.res.get(r, 0))
			if miss > 0:
				short.append([r, miss])
		if short.size() != 1 or not str(short[0][0]) in tradeable():
			continue
		var want_r: String = short[0][0]
		var want_n: int = short[0][1]
		for give_r in tradeable():
			if give_r == want_r:
				continue
			var spare := mini(10000, int(p.res.get(give_r, 0)) - int(cost.get(give_r, 0)))
			if spare > 0 and trade_quote(give_r, want_r, spare) >= want_n:
				return true
	return false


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
			_go_awol(p.slot)
		# a founded town with no villagers left and no way to make another is finished too
		elif p.get("founded", false) and not _has_or_can_make_villager(p):
			p.alive = false
			emit_event(-1, "%s has been defeated (no villagers left)!" % p.name)
			_go_awol(p.slot)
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
	var pk := prices.keys()
	pk.sort()
	for r in pk:
		h = (h * 31 + int(prices[r])) & 0x7fffffff
	h = (h * 31 + int(disaster.get("start", 0)) + int(disaster.get("x", 0)) + int(disaster.get("y", 0)) + disaster.get("burning", {}).size()) & 0x7fffffff
	return h
