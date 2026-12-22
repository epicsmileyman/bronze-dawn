extends RefCounted
## State, constants and small helpers every other part uses (stats, costs, techs, resources).
## The rules are split into a chain of files that together make ONE class, Sim (scripts/sim/sim.gd):
##   sim_base -> sim_map -> sim_space -> sim_spawn -> sim_move -> sim_commands -> sim_seasons -> sim_combat -> sim_economy -> sim_buildings -> sim.gd
## Each extends the one before, so any function can be called from any file. A function called from
## a file EARLIER in the chain than the one defining it needs a stub in the generated section at the
## end of this file: tools/sim_stubs.py writes them (tools/check.sh runs it).
##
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
var splash_fx: Array = []        # {x, y, tick}: someone fell in the water when a bridge went down (drawing only)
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
var _fine: Dictionary = {}    # small cells of units for close-up searches (sim_combat._close_enemy_unit)
var _fine_tick := -1          # ...filled for the wide cells of this step
var _moved: Array = []         # units that appeared or were put somewhere since the wide cells were filled (_push_out)
var _solid_log = null         # tiles whose way-through may have changed since the last snapshot (sim.gd, the copy for drawing; null: not kept)
var _snap_names: Array = []
var _opened: Array = []       # tiles that became walkable since the dead ends were last looked over (sim_move.set_path)
var _last_es: Dictionary = {}  # the copies of everything made for the last snapshot (what is unchanged is not copied again)
var snap_split_min := 2000    # fewer things than this: one core copies them all (the tests set 0)
var _fine_at := 0             # ...at this step
var _grid_tick := -2          # the step the wide cells (_grid) were last filled
var season_shift := 0        # the year starts this many seasons on (the benchmark's winter scene; 0 in every real game)
var max_pop := 150           # population limit per player (lobby option)
var disasters_on := false    # lobby option: one natural disaster per season, 10% chance each
var slavery_on := false      # hidden lobby option: Slavers can capture enemy villagers as slaves (see _enslave)
const SLAVE_SPEED := 80      # slaves are fed scraps: they walk at 80% speed
const SLAVE_UPKEEP := 1.0    # food a slave eats a minute (a villager eats 3; both x1.5 in winter); each takes 1 house room
const SLAVE_BLIZZARD_SECONDS := 20   # a blizzard kills an unhoused slave in about this long
const SEND_FEE := 10      # % of what a player sends a teammate that's lost on the way (rounded up)
const SEND_MIN := 50      # the least a player can send at a time
const FREE_VILLAGER_SECONDS := 60    # a founded town with no villagers and no way to make one gets a free one this often
const FIRE_CLEAR := 8     # tiles: a wildfire never starts closer than this to a Village Center
const DEFEAT_COLLAPSE_SECONDS := 30   # a defeated player's buildings fall in this long after
const FIRE_AVOID := 30     # seconds a woodcutter whose tree caught fire keeps away from the trees around it...
const FIRE_AVOID_TILES := 4   # ...this many tiles
const FREE_VILLAGER_MAX := 3         # ...at most this many a game
const EXTRA_CAPITALS := ["palace"]   # finished, these keep a founded player in the game as a Village Center does
const CAPITAL_GRACE_SECONDS := 90    # the last capital fallen: time to found again, with a Leader and...
const CAPITAL_GRACE_SOLDIERS := 10   # ...at least this many soldiers
var disaster: Dictionary = {}    # the coming or current disaster: {id, season, start, end, active, n, ...}; {} = none
var disaster_n := 0              # how many have started this game (the HUD pops a box up for each new one)
var flood_mask := PackedByteArray()   # 1 on tiles under the flood (empty when there's no flood)
# ---- roads worn by feet: once a player has the road upgrade, every tile their villagers walk onto gets
# a little more worn; a well-worn tile becomes road (villagers of players with the upgrade walk 10%
# faster on it), and roads nobody uses grass over again
var wear := {}            # tile index -> how worn (only tiles that have any)
var roads := {}           # tile index -> true: a road
var roads_ver := 0        # goes up whenever a road appears or goes (for drawing)
# Paved Roads (needs Beaten Paths): a road a villager of a player with it walks on is paved with brick
# (1 brick a tile from that player; none left = it stays dirt).
# Paving never grows over (until a building stands on it), and that player's (and teammates') villagers
# with Paved Roads walk 20% faster on it (10% on a dirt road; an enemy's paving counts as dirt)
var paved := {}           # tile index -> slot of the player who paved it: a brick road (their side's villagers get the 20%)
# places that can't be reached (walled in, across water): the first search for a way there walks the
# whole map (20-30 ms on a huge one), and a unit sent there tries again every second. So what that search
# found (the nearest spot that can be reached) is kept, per pathing grid, until a blocked tile opens up
# somewhere; the next unit just walks to that spot. Only set_path uses it, and every player's game makes
# the same searches in the same order, so it is the same on every computer.
var _grid_ver := 0             # goes up whenever a blocked tile becomes walkable
var _dead_ends: Dictionary = {}    # pathing grid -> {goal tile -> nearest reachable tile}
var _dead_ver := -1
# a group sent across the map: each unit used to search out its own whole route in the same tick (2-3 ms
# each on a huge map: a hitch for a big army). Now the first long route planned in a tick is kept for
# that tick, and a unit starting near its start and going near its end only searches out a short way onto
# it and a short way off it at the far end, walking the long middle with the others.
var _routes: Array = []            # this tick's long routes: [pathing grid, route]
var _routes_tick := -1
const SHARE_MIN := 30              # routes at least this many tiles long are shared
const SHARE_NEAR := 6              # ...with units starting and ending within this many tiles of them
const SHARE_JOIN := 10             # where a unit joins: this many tiles along (and leaves that many from the end)
# routes worked out ahead on several cores (sim_move.gd: _pf_ahead)
const PF_LOG_MAX := 20000
var path_threads := 0          # cores searching ahead: 0 = by the PC (_pf_k), 1 = none (all as before)
var pf_hits := 0               # routes taken from those worked out ahead (for tests and reports)
var pf_made := 0               # ...routes worked out ahead
var _pf_auto := -1
var _pf_full := true           # look through every unit for the first batch (later ones: _pf_want)
var _pf_want: Array = []       # units likely to ask for a route next step
var _pf_cache: Dictionary = {} # key (_pf_key) -> [grid, start, goal, route]
var _pf_gids: Dictionary = {}  # route grid -> its number in the keys
var _pf_changed: Array = []    # tiles whose way-through changed since the batch
var _pf_log: Array = []        # every such change since the cores' grids were made: [grid, tile, solid]
var _pf_epoch := 0             # goes up when the log is thrown away (the cores make their grids again)
var _pf_slots: Array = []      # for each core: {epoch, at (how far into the log), grids {game's grid -> own copy}}
var _pf_cands: Array = []
var _pf_out: Array = []
var _pf_next := 0
var _pf_mx := Mutex.new()
var _pf_on := false            # cores are searching ahead (the units to look at are noted in _pf_want)
# with thousands of villagers, "where do I take this / where's the next tree" was most of a step: every
# ask walked the player's whole building list and searched the resource grid from each drop-off. Those
# answers only change when a building is added, finished, upgraded or lost (_bver), or a resource of
# that kind appears or moves (_rver; one being used up is seen by its id being gone), so they are kept
# until then. What is kept is exactly what a fresh search would find: asking twice, or from the computer
# players' code on the host only, changes nothing.
var _bver := 0
var _any_paths := false                # has anyone researched the road upgrade? (until then nobody treads paths in)
var _warm := PackedInt32Array()        # winter: per tile, a bit per player whose lit homes warm it
var _warm_key := ""
var _cold_set := false                 # has anyone been marked cold since the last all-clear?
var _rver: Dictionary = {}             # resource kind -> goes up when one appears or moves
var _drop_cache: Dictionary = {}       # resource kind -> {player slot -> [_bver, [drop-off buildings]]}
var _near_cache: Dictionary = {}       # resource kind -> {drop-off id -> [_rver, tiles, resource id or 0]}
var _field_cache: Dictionary = {}      # player slot -> [_bver, [their buildings that can be gathered from]]
const DROWN_SECONDS := 3   # a unit that falls in when its bridge goes struggles this long, then drowns
const STUCK_SECONDS := 15  # a unit that gets nowhere for this long tries another way
const ROAD_AT := 40       # this worn: a road
const ROAD_KEEP := 12     # a road worn down below this (unused for a while) goes back to grass
const ROAD_DECAY := 120   # every so many seconds all wear drops by an eighth
const ROAD_MAX := 100     # wear stops growing here (so an old road left unused fades in ~30 minutes)
var scorch: Array = []           # burnt ground where trees burned: {x, y, tick} (just for drawing)

# ---------------------------------------------------------------- market
## Market prices start at each material's value (game.json "market": {"values": ...}) and drift:
## selling a material makes it cheaper, buying it makes it dearer; they creep back over time.
## Kept in thousandths (whole numbers), so every computer works them out exactly the same.
var prices: Dictionary = {}


func _base_price(r: String) -> int:
	return int(round(float(D["game"].get("market", {}).get("values", {}).get(r, 1.0)) * 1000.0))


## (Read-only: the market window asks for prices on one player's machine only, so asking must never
## change the game state; that made the players' games drift apart (MP-1). A price is stored the first
## time a trade moves it.)
func _price(r: String) -> int:
	return int(prices[r]) if prices.has(r) else _base_price(r)
## How fast a farm grows on this soil: never below 20% (on 0% soil), up to 150% on 100% soil.
const SOIL_MIN_OUTPUT := 0.2
const SOIL_MAX_OUTPUT := 1.5
# ---- gates: each side (a team, or a player on their own) that owns a gate gets its own path grid,
# in which its own gates are open. Everyone else's grid has them as solid as any wall.
var side_grids := {}
var mil_count := {}          # player -> soldiers they have (refreshed with the grid)
var attackers := {}          # unit id -> how many soldiers are on it right now (refreshed with the grid; CMB-2)
const GUARD_RADIUS := 8      # Guard Area: enemies this close to the spot are taken on (tiles; CMB-1)
const GUARD_LEASH := 13      # ...and chased no further than this from it
const AGGRO_RADIUS := 40     # Aggressive: how far they look for the closest enemy
const SPREAD := 1300         # targets: each soldier already on an enemy makes it count as this much further off
var _gmask := {}             # grid cell -> bit per player with units in it (so searches skip friendly crowds)
var _emask := {}             # player -> bits of their enemies
## Villagers called to arms look this far (tiles) for enemies, and go back to work when none are left.
const ARMS_RADIUS := 14
## How far (tiles) a villager looks for more of the same once their tree, deposit, animal or shoal is
## used up, before giving up and standing idle.
const RETARGET_RADIUS := 20
const GATHER_GIVE_UP := 30   # seconds a gatherer stands unable to reach its target before taking another
const GATHER_SKIP := 120     # seconds a target given up stays out of that villager's choices
## What a kind of building does each tick, worked out once per type: 1 shoots, 2 writes research,
## 4 generates something. Most buildings (houses, walls, farms...) do none of these.
# ---- the native (Rust) simulation: native/README.md. Each system's GDScript functions hand over to its
# native object when there is one (`if _n_economy != null: return _n_economy.do_gather(self, e)`); when
# the library is missing, doesn't load or was built for another boundary, they are all null and the
# GDScript below runs: the same game either way (tests/perf/native_cmp, step_ref).
const NAT_ABI := 1
const NAT_SYSTEMS := {"core": "BdCore", "space": "BdSpace", "spawn": "BdSpawn", "movement": "BdMove",
	"commands": "BdCommands", "seasons": "BdSeasons", "combat": "BdCombat", "economy": "BdEconomy", "buildings": "BdBuildings"}
## Native parts that are not the simulation's: BD_NATIVE names them too, the view loads them itself.
const NAT_VIEW := {"draw": "BdDraw"}        # (game_units.gd _nat_draw_load)
## Systems that are ported and proven the same game but measured SLOWER than the GDScript for now (every
## call crosses the boundary: native/README.md "What it costs"): left on the GDScript unless asked for by
## name (BD_NATIVE=economy, or "all!"). Players get the others.
const NAT_DEFAULT_OFF := ["buildings"]
## Which systems run native in the Sims made from now on: "all", "off", or names ("economy,movement").
## "" = what BD_NATIVE in the environment says (unset: all). Tests set it to play the same game both ways.
static var nat_want := ""
var nat_on: Array = []           # the systems this Sim runs native (for reports and tests)
## The step's own loop over the units in Rust too (native/bd_sim/src/step.rs)? "1" / "0"; "" = what
## BD_NATIVE_LOOP says (unset: yes, whenever the library is loaded; BD_NATIVE_LOOP=0 for the GDScript loop).
static var nat_loop_want := ""
var _nat_loop := false
## The library remembers where units' hot fields are instead of looking each up by name (native/bd_sim/src/slots.rs;
## needs the loop above)? "1" / "0"; "" = what BD_NATIVE_SLOTS says (unset: NO, a first slice still on trial).
## Whoever takes an id out of `ents`, or erases a field that has a slot, calls _slot_drop(id) first.
static var nat_slots_want := ""
var _nat_slots := false
# (untyped, and the classes never named in a script: they don't exist on a PC where the library didn't load)
var _n_core = null
var _n_space = null
var _n_spawn = null
var _n_movement = null
var _n_commands = null
var _n_seasons = null
var _n_combat = null
var _n_economy = null
var _n_buildings = null


## Systems asked for by name (BD_NATIVE=economy, or "all!") that the library doesn't have, or "library"
## when it didn't load at all: a test that means to run native must not pass on the GDScript instead
## (tests/perf/step_ref and native_cmp fail on this). Players never ask by name: for them a missing
## library is just the GDScript sim.
static var nat_missing: Array = []


## Called first thing by Sim._init.
func _nat_load() -> void:
	var want := nat_want if nat_want != "" else OS.get_environment("BD_NATIVE")
	if want == "off" or want == "0":
		return
	var must := want.ends_with("!")          # ("all!": every system named in NAT_SYSTEMS has to be there)
	want = want.trim_suffix("!")
	var by_name := want != "" and want != "all" and want != "1"
	var names: PackedStringArray = want.split(",", false)
	var core = ClassDB.instantiate(&"BdCore") if ClassDB.class_exists(&"BdCore") else null
	if core == null or int(core.abi()) != NAT_ABI:
		# (no library, or one from another version of the game left beside this one)
		if (by_name or must) and not "library" in nat_missing:
			nat_missing.append("library")
			printerr("FAIL: BD_NATIVE=%s but the native library %s (tools/native_build.sh)" % [want, "is not loaded" if core == null else "was built for another version of the boundary"])
		return
	for sys in NAT_SYSTEMS:
		if not (sys in names or not by_name):
			continue
		if not by_name and not must and sys in NAT_DEFAULT_OFF:
			continue
		var cls: StringName = NAT_SYSTEMS[sys]
		if ClassDB.class_exists(cls):
			set("_n_" + sys, core if sys == "core" else ClassDB.instantiate(cls))
			nat_on.append(sys)
		elif (by_name or must) and not sys in nat_missing:
			nat_missing.append(sys)
			printerr("FAIL: BD_NATIVE asks for '%s' but the native library has no %s (built from %s)" % [sys, cls, core.src_stamp()])
	_nat_loop = _n_core != null and (nat_loop_want if nat_loop_want != "" else OS.get_environment("BD_NATIVE_LOOP")) != "0"
	if _nat_loop:
		nat_on.append("loop")
		_nat_slots = (nat_slots_want if nat_slots_want != "" else OS.get_environment("BD_NATIVE_SLOTS")) == "1" and _n_core.has_method("slots_on")
		if _nat_slots:
			_n_core.slots_on(true)
			nat_on.append("slots")
			_slot_check = OS.get_environment("BD_SLOT_CHECK") == "1"
	for nm in names:
		if by_name and not NAT_SYSTEMS.has(nm) and not NAT_VIEW.has(nm) and not nm in nat_missing:
			nat_missing.append(nm)
			printerr("FAIL: BD_NATIVE names '%s': no such system (%s)" % [nm, ", ".join(NAT_SYSTEMS.keys())])


## See nat_slots_want.
func _slot_drop(id: int) -> void:
	if _nat_slots: _n_core.slot_drop(id)


var _slot_check := false         # BD_SLOT_CHECK=1: the library's table is compared with the game before and after every step (tests)
func _slots_verify(when: String) -> void:
	var why: String = _n_core.slot_check(self)
	if why != "":
		printerr("FAIL: slots, %s step %d: %s" % [when, tick, why])


var _bflags := {}
## The unit types that are villagers (they gather and build): "villager", plus any a mod adds.
var _vtypes: Array = []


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
	var x: int = e["x"]
	var y: int = e["y"]
	return Vector2i(x / M, y / M)


func ent(id) -> Dictionary:
	return ents.get(id, {})


func udef(e: Dictionary) -> Dictionary:
	return D["units"][e["type"]]


func bdef(e: Dictionary) -> Dictionary:
	return D["buildings"][e["type"]]


func key_of(e: Dictionary) -> String:
	var k: String = e["k"]
	var type: String = e["type"]
	return ("unit:" if k == "u" else "building:") + type


## (This and the other small questions below are asked of the game by the core that steps it and of the copy for
## drawing by the core that draws, at the same time: every comparison and sum in them is between values with a
## declared type, and must stay so. See _copy_ents in sim.gd for the crash it otherwise can be.)
func stat(e: Dictionary, s: String, dflt := 0.0) -> float:
	var o: int = e["owner"]
	if o < 0:
		return dflt
	var kv = e.get("key")
	var k: String = ""
	if kv is String:
		k = kv
	else:
		k = key_of(e)      # built once per entity (making the string every call was slow with thousands of units)
		e["key"] = k
	var c: Dictionary = players[o]["cache"].get(k, {})
	return float(c.get(s, dflt))


func pstat(slot: int, key: String, s: String, dflt := 0.0) -> float:
	return float(players[slot]["cache"].get(key, {}).get(s, dflt))


func max_hp(e: Dictionary) -> int:
	return int(round(stat(e, "hp", 1)))


func tags_of(e: Dictionary) -> Array:
	var k: String = e["k"]
	if k == "u":
		return udef(e).get("tags", [])
	if k == "b":
		return ["building"]
	return []


func is_military(e: Dictionary) -> bool:
	var k: String = e["k"]
	return k == "u" and not tags_of(e).has("civilian")


func size_of(e: Dictionary) -> int:
	var k: String = e["k"]
	if k == "b":
		return int(bdef(e).get("size", 1))
	if k == "r":
		return int(D["resources"].get(e["type"], {}).get("size", 1))     # mountains are 1-3 tiles
	return 1


func center_milli(e: Dictionary) -> Vector2i:
	var k: String = e["k"]
	if k == "u":
		return Vector2i(e["x"], e["y"])
	if e.has("ax"):
		return Vector2i(e["ax"], e["ay"])     # a wild animal out of its spot (charging a hunter)
	var n := size_of(e)
	var tx: int = e["tx"]
	var ty: int = e["ty"]
	return Vector2i(tx * M + n * M / 2, ty * M + n * M / 2)


## Distance in milli-tiles from unit e to the nearest point of target t.
func dist_to(e: Dictionary, t: Dictionary) -> int:
	var k: String = t["k"]
	if k == "u" or t.has("ax"):
		var c := center_milli(t)
		var x: int = e["x"]
		var y: int = e["y"]
		var dx: int = c.x - x
		var dy: int = c.y - y
		return isqrt(dx * dx + dy * dy)
	var n := size_of(t)
	var ux: int = e["x"]
	var uy: int = e["y"]
	var tx: int = t["tx"]
	var ty: int = t["ty"]
	var px: int = clampi(ux, tx * M, (tx + n) * M)
	var py: int = clampi(uy, ty * M, (ty + n) * M)
	var ex: int = px - ux
	var ey: int = py - uy
	return isqrt(ex * ex + ey * ey)


## Every material in the game (game.json "resources"), in display order.
## Materials the market deals in (research can't be bought, sold or given away).
func tradeable() -> Array:
	var vals: Dictionary = D["game"].get("market", {}).get("values", {})
	return resources().filter(func(r): return vals.has(r))


func resources() -> Array:
	return D["game"].get("resources", ["food", "wood", "clay", "metal"])


func _empty_res() -> Dictionary:
	var r := {}
	for k in resources():
		r[k] = 0
	return r


## A material's market value (1.0 = its usual worth), for showing.
func market_value(r: String) -> float:
	return _price(r) / 1000.0


## How much of `get_r` you receive for `n` of `give_r`.
func trade_quote(give_r: String, get_r: String, n: int) -> int:
	return _trade_run(give_r, get_r, n)[0]


## A trade worked out in slices worth about 100 (at the usual food price): each slice is paid at the
## prices of the moment and then moves them by "shift" (seller's price down, bought price up), so a big
## trade pays its own slippage and no round trip of any size gives back more than went in.
## Returns [amount received, give price after, get price after]. Changes nothing.
func _trade_run(give_r: String, get_r: String, n: int) -> Array:
	var pg := _price(give_r)
	var pr := _price(get_r)
	if give_r == get_r or n <= 0:
		return [0, pg, pr]
	var mk: Dictionary = D["game"].get("market", {})
	var keep := int(round(float(mk.get("keep", 0.75)) * 1000.0))
	var shift := int(round(float(mk.get("shift", 0.03)) * 1000.0))
	var lo := int(round(float(mk.get("min_price", 0.5)) * 1000.0))
	var hi := int(round(float(mk.get("max_price", 10.0)) * 1000.0))
	var acc := 0          # received, in millionths
	var left := n
	while left > 0:
		var sl := mini(left, maxi(1, 100000 / pg))
		acc += sl * pg * keep * 1000 / pr
		# rounded up, and the bought price rounded up too, so no trade is too small to move the prices
		# (tiny trades used to move nothing: 333 trades of 3 food got 666 wood where one of 1000 got 595)
		var step := mini(900, (shift * sl * pg + 99999) / 100000)
		# (never moved the wrong way by the limits, should a price already be outside them)
		pg = mini(pg, maxi(lo, pg * (1000 - step) / 1000))
		pr = maxi(pr, mini(hi, (pr * (1000 + step) + 999) / 1000))
		left -= sl
	return [acc / 1000000, pg, pr]


func has_market(slot: int) -> bool:
	for id in buildings_of(slot):
		var b: Dictionary = ents[id]
		if b["done"] and bdef(b).get("market", false):
			return true
	return false


func _drift_prices() -> void:
	for r in prices.keys():
		var b := _base_price(r)
		var p := int(prices[r])
		# "recover" of the way back each time (every 10 s)
		var step := (b - p) * int(round(float(D["game"].get("market", {}).get("recover", 0.15)) * 1000.0)) / 1000
		prices[r] = b if step == 0 else p + step


func can_afford(slot: int, cost: Dictionary) -> bool:
	for r in cost:
		var have: int = players[slot]["res"].get(r, 0)
		if have < int(cost[r]):
			return false
	return true


func pay(slot: int, cost: Dictionary, sign_value := 1) -> void:
	for r in cost:
		players[slot]["res"][r] = players[slot]["res"].get(r, 0) - sign_value * int(cost[r])
	if cost.has("food"):
		players[slot]["food_spent"] += sign_value * int(cost["food"])


func has_reqs(slot: int, reqs) -> bool:
	if not (reqs is Array):
		return true
	var techs: Dictionary = players[slot]["techs"]
	for r in reqs:
		if not techs.has(r):
			return false
	return true


## Can this player still pick a civilization, and have they earned enough points?
func can_choose_civ(slot: int) -> bool:
	var p: Dictionary = players[slot]
	var civ: String = p["civ"]
	var pts: int = p["tech_points"]
	return civ == str(D["game"].get("start_civ", "")) and pts >= civ_points_needed()


func is_wanderer(slot: int) -> bool:
	var civ: String = players[slot]["civ"]
	return civ == str(D["game"].get("start_civ", ""))


func civ_points_needed() -> int:
	return int(D["game"].get("civ_unlock_points", 500))


## Tier 2: which unit a player actually gets for `type` (an Elite version once its upgrade is
## researched, see "upgrades_unit" in techs.json), else `type` itself.
func unit_for(slot: int, type: String) -> String:
	return players[slot].get("tier2", {}).get(type, type)


func tech_allowed(slot: int, tech: String) -> bool:
	var td: Dictionary = D["techs"].get(tech, {})
	if not td.has("civ"):
		return true
	var want: String = td["civ"]
	var civ: String = players[slot]["civ"]
	return want == civ


func emit_event(slot: int, msg: String) -> void:
	events.append({"slot": slot, "msg": msg})


func recompute(slot: int) -> void:
	if not _any_paths and players[slot]["techs"].has(str(D["game"].get("road_tech", "beaten_paths"))):
		_any_paths = true       # (from now on villagers' steps are counted: see _tread)
	var p: Dictionary = players[slot]
	var old: Dictionary = p["cache"]
	var c := {}
	for t in D["units"]:
		var d: Dictionary = D["units"][t]
		c["unit:" + t] = {
			"hp": float(d.get("hp", 10)), "attack": float(d.get("attack", 0)), "armor": float(d.get("armor", 0)),
			"range": float(d.get("range", 1)), "speed": float(d.get("speed", 1)),
			"attack_cooldown": float(d.get("attack_cooldown", 1.5)), "train_time": float(d.get("train_time", 10)),
			"gather_rate": float(d.get("gather_rate", 1)), "carry": float(d.get("carry", 0)),
			"build_rate": 1.0, "gather_food": 1.0, "gather_wood": 1.0, "gather_clay": 1.0, "gather_metal": 1.0,
			"heal_per_second": float(d.get("heal_per_second", 0)), "pop": float(d.get("pop", 1)),
			"cost_mul": 1.0, "upkeep": float(d.get("upkeep", 0)),
		}
	for t in D["buildings"]:
		var d: Dictionary = D["buildings"][t]
		c["building:" + t] = {
			"hp": float(d.get("hp", 100)), "armor": float(d.get("armor", 0)), "attack": float(d.get("attack", 0)),
			"range": float(d.get("range", 0)), "attack_cooldown": float(d.get("attack_cooldown", 2)),
			"build_time": float(d.get("build_time", 20)), "pop_provided": float(d.get("pop_provided", 0)),
			"resource_amount": float(d.get("resource", {}).get("amount", 0)),
			"farm_rate": 1.0,   # how fast food comes off this field (upgrades raise it)
			"cost_mul": 1.0,
		}
	var effs: Array = []
	if D["civs"].has(p["civ"]):
		effs.append_array(D["civs"][p["civ"]].get("effects", []))
	var tier2 := {}
	for tech in p["techs"]:
		if D["techs"].has(tech):
			effs.append_array(D["techs"][tech].get("effects", []))
			var up: Dictionary = D["techs"][tech].get("upgrades_unit", {})
			if up.has("from") and D["units"].has(str(up.get("to", ""))):
				tier2[str(up["from"])] = str(up["to"])
	p["tier2"] = tier2
	if p.get("starving", false):
		effs.append_array(D["game"].get("starving_effects", []))
	if int(p.get("despair_until", 0)) > tick:
		effs.append_array(D["game"].get("hunger", {}).get("despair_effects", []))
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
					v += float(e["add"])
				if e.has("mul"):
					v *= float(e["mul"])
				c[k][s] = v
	p["cache"] = c
	if old.size() > 0:
		for id in active:
			var x: Dictionary = ents[id]
			if x["owner"] == slot and x["k"] != "r":
				_raise_hp(x, c, old)
				# (and the troops inside)
				for u in x.get("garrison", []):
					_raise_hp(u, c, old)


func _raise_hp(x: Dictionary, c: Dictionary, old: Dictionary) -> void:
	var k := key_of(x)
	var dh := int(round(c[k]["hp"])) - int(round(old[k]["hp"]))
	if dh > 0:
		x["hp"] += dh


func _matches(target: String, key: String) -> bool:
	if target.begins_with("tag:"):
		if key.begins_with("building:"):
			return target.substr(4) in D["buildings"].get(key.substr(9), {}).get("tags", [])
		if not key.begins_with("unit:"):
			return false
		return target.substr(4) in D["units"][key.substr(5)].get("tags", [])
	if target == "unit:*":
		return key.begins_with("unit:")
	if target == "building:*":
		return key.begins_with("building:")
	if target == key:
		return true
	# an upgrade for a unit also counts for its Elite version ("upgraded_from")
	return target.begins_with("unit:") and key.begins_with("unit:") and \
		str(D["units"].get(key.substr(5), {}).get("upgraded_from", "")) == target.substr(5)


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


static func soil_name(s: int) -> String:
	return ["Poor", "Thin", "Average", "Good", "Rich"][clampi(s / 20, 0, 4)]
var _ranges: Array = []     # the mountain ranges' courses (map generation only)


## Running totals for the end-of-game scoreboard.
static func new_stats() -> Dictionary:
	return {"gathered": {}, "made": {}, "research": 0, "villagers_trained": 0, "troops_trained": 0,
		"villagers_killed": 0, "troops_killed": 0, "buildings_destroyed": 0, "buildings_built": 0,
		"units_lost": 0, "buildings_lost": 0, "starved": 0, "eaten": 0}


# ---- generated stubs (tools/sim_stubs.py) - real versions are further down the chain ----
func ruins_of(slot: int) -> Array:   # -> sim_map.gd
	return []
func area_free(tx: int, ty: int, n: int) -> bool:   # -> sim_space.gd
	return false
func nearest_free(from: Vector2i, max_r := 20, slot := -1) -> Vector2i:   # -> sim_space.gd
	return Vector2i()
func buildings_of(slot: int) -> Array:   # -> sim_spawn.gd
	return []
func kill(e: Dictionary) -> void:   # -> sim_spawn.gd
	pass
func spawn_building(slot: int, type: String, tx: int, ty: int, done: bool) -> Dictionary:   # -> sim_spawn.gd
	return {}
func spawn_resource(type: String, tx: int, ty: int) -> Dictionary:   # -> sim_spawn.gd
	return {}
func spawn_unit(slot: int, type: String, tx: int, ty: int) -> Dictionary:   # -> sim_spawn.gd
	return {}
func cold_mul(e: Dictionary, what: String) -> float:   # -> sim_seasons.gd
	return 0.0
func disaster_def() -> Dictionary:   # -> sim_seasons.gd
	return {}
func season_def() -> Dictionary:   # -> sim_seasons.gd
	return {}
func _back_to_work(e: Dictionary) -> void:   # -> sim_combat.gd
	pass
func _die_inside(u: Dictionary) -> void:   # -> sim_combat.gd
	pass
func _find_enemy(e: Dictionary, radius: int, units_first: bool, spread := false) -> Dictionary:   # -> sim_combat.gd
	return {}
func can_garrison(slot: int, b: Dictionary) -> bool:   # -> sim_combat.gd
	return false
func eject(b: Dictionary, who := 0) -> void:   # -> sim_combat.gd
	pass
func unit_fits(b: Dictionary, u: Dictionary) -> bool:   # -> sim_combat.gd
	return false
func _dist_pt(from: Vector2i, t: Dictionary) -> int:   # -> sim_economy.gd
	return 0
func _is_gatherable(e: Dictionary, t: Dictionary) -> bool:   # -> sim_economy.gd
	return false
func _is_site(e: Dictionary, t: Dictionary) -> bool:   # -> sim_economy.gd
	return false
func _job_t(e: Dictionary, fallback: String) -> String:   # -> sim_economy.gd
	return ""
func _retarget(e: Dictionary, rtype: String) -> bool:   # -> sim_economy.gd
	return false
func _rtype(t: Dictionary) -> String:   # -> sim_economy.gd
	return ""
func _learn(slot: int, tech: String, cost: Dictionary) -> void:   # -> sim_buildings.gd
	pass
func _spawn_spot(b: Dictionary) -> Vector2i:   # -> sim_buildings.gd
	return Vector2i()
func demolish(slot: int, b: Dictionary) -> Dictionary:   # -> sim_buildings.gd
	return {}
func queue_refund(b: Dictionary, i: int) -> Dictionary:   # -> sim_buildings.gd
	return {}
func _go_awol(slot: int) -> void:   # -> sim.gd
	pass
func _has_or_can_make_villager(p: Dictionary) -> bool:   # -> sim.gd
	return false
func _heal(e: Dictionary) -> void:   # -> sim.gd
	pass
func _prof(key: String, t0: int) -> void:   # -> sim.gd
	pass
func _regen(e: Dictionary) -> void:   # -> sim.gd
	pass
func _villager_types() -> Array:   # -> sim.gd
	return []
func is_enemy(a: int, b: int) -> bool:   # -> sim.gd
	return false
func side_of(slot: int):   # -> sim.gd
	pass
func step() -> void:   # -> sim.gd
	pass
# ---- end of generated stubs ----
