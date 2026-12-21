# seasons.rs — port spec for scripts/sim/sim_seasons.gd (832 lines)

Seasons, winter cold, disasters (flood, wildfire, locusts, blizzard), eating/famine/cannibalism, firewood,
free villagers. Owner: r2_engine. Read "Rules that apply to all three specs" in spawn.md first.

## State
`season_ticks`, `season_shift`, `tick`, `disaster` (a dictionary: id, season, start, end, active, n, x, y and
per kind: fields | burning {tree id -> tick lit, insertion order}, lit | hover, visited [], per {slot -> n}, last, tx, ty),
`disaster_n`, `flood_mask`, `_warm`, `_warm_key`, `_cold_set`, `dying`, `scorch`, `stains`; per player: no_firewood,
upkeep_rate (f64), upkeep_acc, food_eaten, starving, starve_since, despair_until, next_hunt, fire_acc, free_vil, free_n;
per unit: cold, civ (cached bool: "civilian" tag), st, hp, body, feast_*, bloody_until, hurt, face, cd, act_tick.

## Seasons
- season(): "" if season_ticks <= 0 or order empty; else `order[(tick / season_ticks + season_shift) % len]`.
- season_def(): game.seasons.list[season] or {}. season_left(): season_ticks - tick % season_ticks (0 if off).

## _update_cold() (24)
winter = season_def.cold. reach = int(game.seasons.warm_radius or 7); active blizzard:
reach = max(1, int(round(reach as f64 * f64(disaster_def.warm_radius_mul or 1.0)))).
Not winter: if `_cold_set`: clear it and set cold = false on every unit that HAS the key "cold" (active order). Return.
Winter: `_cold_set = true`. key = "{_bver}|{reach}" + "1"/"0" per player (no_firewood). If changed: `_warm` = N*N zeros;
for each player without no_firewood: bit = 1 << slot; each done building with def.warm: fill rows
y in max(0, ty-reach) .. min(N, ty+n+reach) (end exclusive), columns likewise.
Then for units in `active` order with owner >= 0: `civ` cached on the unit ("civilian" in tags); civilians only:
cold = (`_warm[clamp(y/M,0,N-1)*N + clamp(x/M,0,N-1)] & (1 << owner)) == 0`. (cold is in the checksum.)
Soldiers never get the key. Garrisoned units are dictionaries inside the building's `garrison` list, not in
`active`: they keep whatever `cold` they had.

cold_mul(e, what): 1.0 unless e.cold; else f64 game.seasons.cold[what] or 1.0.

## Disasters
disaster_def(): {} if no disaster else game.disasters.list[disaster.season].

### _roll_disaster() (93) — called by sim.gd at each season start
Return if a disaster exists; dd = list[season()], return if none. **rand(100)** >= chance(10): return.
dur = min(int(dd.duration or 60) * TPS, season_ticks * 7 / 10). start = tick + season_ticks * (15 + **rand(40)**) / 100,
clamped to [tick+1, max(tick+1, tick + season_ticks - dur - TPS)]. disaster = {id, season, start, end: start+dur, active: false}.
(rand calls: 1, or 2 when it happens.)

### _update_disaster() (115) — every tick while a disaster exists
Not active: if tick >= start: `_start_disaster()`; return. If tick >= end or (wildfire and burning empty): `_end_disaster()`; return.
wildfire: tick % TPS == 0 -> `_fire_tick`; blizzard: tick % TPS == 0 -> `_freeze_slaves`; locusts: `_locust_tick` every tick.

### _start_disaster() (134)
active = true; disaster_n += 1; n = disaster_n (even if a wildfire then finds nothing: disaster = {} and return,
disaster_n stays raised). flood -> `_start_flood`; wildfire -> `_start_fire` (false: clear, return, no events);
locusts -> `_start_locusts`; blizzard: x = y = N*M/2. Then for each player in slot order: recompute(slot), event
"%s! %s" [dd.name, first line of dd.text]. Then `_update_cold()`.

### _end_disaster() (157)
flood: silt = int(dd.silt or 0); for each id in disaster.fields: if exists and has soil: soil = min(100, soil + silt);
if exists: erase "dz". flood_mask = empty. Messages: flood "The flood waters drain away, leaving rich silt: the flooded
fields' soil is better now."; wildfire "The wildfire has burned itself out."; locusts "The locusts have moved on.";
blizzard "The blizzard blows over."; other "The %s is over." (name lower-cased). disaster = {}; each player:
recompute, event; `_update_cold()`.

### _start_flood(dd) (186)
reach = int(dd.reach or 3). Chamfer distance (8-neighbour, cost 1) from water (terrain == 3), two passes exactly as
written (forward: W, N, NW, NE; backward: E, S, SE, SW), big = 1 << 20. flood_mask[i] = 1 where 0 < dist <= reach.
Marker tile `any`: the first flooded i, then replaced by every later flooded i with (i * 7919) % 101 == 0 (so: the LAST
such i, or the first flooded tile if none). x = (any % N)*M + 500, y = (any / N)*M + 500 (these are in the checksum).
Buildings in `active` order, owner >= 0, any tile of the footprint in bounds and flooded: has "resource":
dz = disaster.end, add to fields; else if done and pct > 0: hp = max(1, hp - max_hp(b) * pct / 100).
No rand.

### _trees_near(tx, ty, r) (252)
Cells gy from floor((ty-r)/8) to floor((ty+r)/8), gx likewise (FLOOR division here: div_euclid), each `_rgrid["wood"]`
cell in list order; keep existing trees with |tx diff| <= r and |ty diff| <= r. Order of the result matters
(`_fire_tick` picks by index with rand).

### _start_fire() (264)
No rand. keys = wood cells with non-empty lists; none -> false. caps = center_milli of every building in `active`
whose def.is_capital (done or not, any owner). ids = all wood ids, sorted ascending. `at` = tile -> id (later id
overwrites an earlier one on the same tile). Clumps: flood fill over ids in order with a STACK (pop_back), neighbours
dy, dx in -sr..=sr through `at`; comp_n[c] = size. Choose over ids ascending: skip if within FIRE_CLEAR (8) tiles of a
capital centre (squared distance of tile centre < 64*M*M); cs = clump size; skip if cs < best_c; n = `_trees_near(tx,ty,2).len()`;
take if cs > best_c or n > best_n (ties keep the EARLIER id). None -> false. burning = {best: tick}; lit = 1; x,y = tile centre.

### _fire_tick() (337) — once a second
burn = int(burn_seconds or 14) * TPS; bdps (5), udps (3); spread = tick % 20 == 0. Iterate a COPY of burning's keys
(insertion order):
- tree gone: erase; continue. Burned (tick - lit >= burn): erase, scorch push {x: tx, y: ty, tick}, kill(tree); continue.
- heat: cells (tx/8 ± 1, ty/8 ± 1) (truncating; tiles are >= 0), gy outer, gx inner; in each cell FIRST buildings of
  `_bgrid` then units of `_grid`: building (exists, owner >= 0, not dying) with tree tile within its footprint grown by 1:
  hp -= bdps; hp <= 0 -> dying[id] = true. Unit (exists, not dying) with |x - cx| <= M and |y - cy| <= M: hp -= udps; dying likewise.
  (A building spanning several of the 9 cells is listed in one cell only: no double hit. `dying` is insertion-ordered
  and walked by sim.gd at step end: insertion order matters.)
- if spread and lit < int(max_trees or 70) and **rand(100)** < int(spread_chance or 30): near = `_trees_near(tx,ty,spread_range or 2)`
  minus burning and minus this tick's new_fire; if non-empty: new_fire push near[**rand(near.len())**].
  Short-circuit order matters: rand(100) is only called when spread and lit < max (lit does NOT grow during the loop).
After the loop: for each new fire: burning[id] = tick; lit += 1.

### Locusts
`_start_locusts` (386): side = **rand(4)**, along = **rand(N)** * M; edge = [(along,0), (N*M-1, along), (along, N*M-1), (0, along)][side];
x,y = edge; hover 0; visited []; `_locust_target()`.
`_locust_target` (398): fields = for alive players in slot order, their buildings (creation order) done, with "resource",
not visited. None: tx = **rand(N)** * M, ty = **rand(N)** * M; return. per = disaster.per, last = disaster.last (-1).
owners = set of field owners (insertion order). least = min per[o] over owners with (o != last or only one owner).
Pick `go`: over fields, skipping (o == last and several owners) or per[o] != least: c = center_milli;
d = ((c.x - x)/100)² + ((c.y - y)/100)² (truncating /100 BEFORE squaring); best if d < gd or (d == gd and id < gid).
fields = those of owner go; per[go] += 1; last = go. Sort by da = (dx²)/M + (dy²)/M (each term divided separately), ties by id.
pick = fields[**rand(min(3, len))**]; visited push; tx,ty = center_milli(pick).
(If every candidate is skipped `go` stays -1 and fields becomes empty -> the script would error on rand index; cannot
happen: `least` is always reached by some owner.)
`_locust_tick` (454): dx,dy to target; dist = isqrt; spd = int(f64(speed or 2.0) * M / TPS) (float then trunc);
if dist > int(radius or 7) * M: spd *= 2. dist > spd: x += dx*spd/dist; y += dy*spd/dist. Else: x,y = target; hover += 1;
hover >= int(hover_seconds or 12) * TPS: hover = 0, `_locust_target()`. Then only when tick % TPS == 0: r = radius;
cx = x / M, cy = y / M; cells by FLOOR division of (c ± r) / 8, gy outer: buildings of `_bgrid` cell (exists, has resource,
|tx-cx| <= r, |ty-cy| <= r): dz = tick + 20. Food resources of `_rgrid["food"]` cell (a COPY of the list, since kill edits it):
skip missing, huntable, water, or out of r; amount -= int(bush_eat or 2); amount <= 0 -> kill(f) (immediately, not via dying).

### _freeze_slaves() (823) — once a second in a blizzard
Units in `active` order with slave true, not dying: hp -= max(1, int(ceil(max_hp as f64 / 20.0))); cold = true;
`_cold_set = true`; hp <= 0 -> dying[id] = true.

## Eating
### _slave_upkeep_milli() (495)
m = 1000; for each season effect with stat "upkeep", target in ["unit:*", "tag:villager"], has mul:
m = m * int(round(f64(mul) * 1000.0)) / 1000.

### _eat() (506) — every UPKEEP_SECONDS (6 s), called by sim.gd
per_min: f64 per player. `active` order: unit with owner >= 0: `has("slave")` -> slaves[o] += 1; else per_min[o] += stat(e,"upkeep",0)
(memo by type: the first unit of a type sets the value for the rest in this call). Building with owner >= 0:
each garrisoned u: per_min += stat(u,"upkeep",0) (no memo). Then for each player index o with slaves:
per_min[o] += (slaves*1000*smul/1000) as f64 / 1000.0 (integer division inside).
FLOAT SUM ORDER MATTERS: same order of additions as `active`.
For each ALIVE player in slot order:
 rate = per_min; upkeep_rate = rate; upkeep_acc += int(round(rate * 100.0 * 6 / 60.0)) [evaluated left to right:
 ((rate*100.0)*6)/60.0]; due = acc / 100; acc -= due*100; have = res.food or 0;
 starving = have < due or (have <= 0 and rate > 0.0); eaten = min(have, due); res.food = have - eaten (creates key);
 food_eaten += eaten. If starving changed: starving, starve_since = tick or -1, recompute(slot), event
 "Your people are starving! Gather more food or build farms - or they will die." / "Your people have food again."
 If starving: short = 1.0 if due <= 0 else (due - eaten) as f64 / due as f64; food0 = res.food;
 `_starve(p, clamp(short, 0.1, 1.0))`; if res.food <= food0: `_maybe_hunt(p)`.
 If despair_until > 0 and tick >= despair_until: despair_until = 0; recompute.
 `_burn_firewood(p)`.

### _starve(p, short) (576)
dmg = int(hunger.damage or 2). mine = `active` order: own units with st not in [cannibal, feast]; own buildings ->
their garrison dicts appended. Empty -> return. Sort: can_build (0 first = soldiers first), then hp ascending, then id.
budget = max(dmg, int(ceil(len as f64 * short)) * dmg). For e in order while budget > 0: hit = min(min(budget, hp), dmg*3);
budget -= hit; hp -= hit; hp <= 0: stat_add units_lost, starved; kill(e) if in ents else `_die_inside(e)` (combat); dead += 1.
dead == 0 -> return. `_update_pop()`; event "%d of your people starved to death." (dead > 1) / "One of your people starved to death."
If tick - starve_since >= int(desperate_after or 90) * TPS: food = dead * int(flesh_food or 20); res.food += food;
was = despair_until > tick; despair_until = tick + int(despair_seconds or 180) * TPS; if not was: recompute;
event "Starving for so long, your people ate the dead to survive (+%d food). They are shaken: working 15% slower for a while."
Note: a kill inside the loop can remove later members of `mine` from the map (a tower... no: kill of a unit only);
entries are entity references: a unit killed earlier in the loop is not hit twice (each appears once).

### is_desperate(slot), _is_villager(e) (633, 638) — as written.

### _free_villager(p) -> bool (646) — once a second per founded player, from _check_victory
1. food <= 0: for each own building (creation order), each garrisoned villager (copy of the list): eject(gb, u.id).
2. `_has_or_can_make_villager(p)` (sim.gd): free_vil = 0; true.
3. free_n >= 3: true iff any unit in active with owner == slot and not slave. 4. due = free_vil; <= 0: free_vil = tick + 600; true.
5. tick < due: true. 6. first done capital in buildings_of order: what = first of def.trains that is in `_villager_types()`
   else "villager"; spot = `_spawn_spot(b)` (buildings); nu = spawn_unit; nu.freev = true; pop += int(pstat(slot,"unit:"+what,"pop",1));
   free_vil = tick + 600; free_n += 1; event "With no villagers left, your Village Center has called in a new one (%d of %d)."; true.
   No capital: true.

### _maybe_hunt(p) (693)
Needs is_desperate and tick >= next_hunt. hunter = lowest hp (first in `active` order on ties: strict <) own villager,
st not cannibal/feast, not slave. prey = nearest (dist_to(hunter, e), strict <) other own villager not cannibal/feast
(slaves can be prey). hunter: st "cannibal", tgt prey.id, path [], prev {}, bq []; next_hunt = tick + int(hunt_every or 25) * TPS;
event "Mad with hunger, one of your villagers has turned on another!"

### _do_cannibal(e) (729) / _do_feast(e) (772) — unit states, called from the unit loop
cannibal: t = ent(tgt). Owner not starving or t missing or not a unit: st idle, path []. dist_to(e,t) > REACH (760):
if path empty or pi >= len or (tick + id) % 8 == 0: set_path(e, tile_of(t)); step_move(e); return.
Else path = []; face from sign of (tc.x - x) - (tc.y - y) (unchanged when 0); cd > 0 -> return;
cd = max(1, int(round(stat(e,"attack_cooldown",1.5) * TPS))); act_tick = tick; t.hp -= int(hunt_damage or 4); t.hurt = tick.
t.hp <= 0: body = {x,y,type,face}; dx = e.x - t.x, dy likewise; ln = max(1, isqrt(dx²+dy²)); e.x = t.x + dx*500/ln;
e.y = t.y + dy*500/ln; face again from (t.x - e.x) - (t.y - e.y); stat_add(t.owner, units_lost), (eaten); kill(t);
`_update_pop()`; st "feast"; tgt 0; feast_from = tick; feast_until = tick + feast_seconds(8)*TPS;
bloody_until = feast_until + bloody_seconds(120)*TPS. (e.x/e.y change: checksum.)
feast: act_tick = tick; until feast_until nothing. Then res.food += int(feast_food or 25); hp = min(max_hp, hp + 10);
stains push {x,y of body, tick, seed: id} if body; body = {}; bloody_until = tick + bloody*TPS; st idle; despair as in
_starve; event "A villager ate one of their own (+%d food). Your people are shaken."

### _burn_firewood(p) (795) / firewood_per_min(slot) (813)
Not a cold season: no_firewood true -> false (no event). Else rate = sum over own done buildings (creation order) of
f64(def.firewood_per_min or 0); fire_acc += int(round(rate*100.0*6/60.0)); due = acc/100; acc -= due*100;
have = res.wood or 0; out = rate > 0.0 and (have < due or have <= 0); res.wood = have - min(have, due) (creates key);
if out != no_firewood: set; event "Out of firewood! Your homes are cold - gather wood." / "The fires are lit again: your homes are warm."

## Calls out
spawn: kill, spawn_unit, buildings_of, _update_pop; base: stat, pstat, max_hp, size_of, center_milli, dist_to, tile_of, recompute,
emit_event, rand, isqrt; space: stat_add, inb, idx; move: set_path, step_move; combat: eject, _die_inside; buildings: _spawn_spot;
sim.gd: _villager_types, _has_or_can_make_villager.

## Test checklist
step_ref (extreme runs the eating path; disasters are off in the benchmark games), tests/suite: disaster_qa, food_qa,
fog/seasons tests, slavery tests; a direct test per disaster with force_disaster comparing checksums each tick,
native vs script, for 2 seeds.
