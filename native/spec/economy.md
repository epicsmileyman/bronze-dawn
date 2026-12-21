# economy.rs: what a port of scripts/sim/sim_economy.gd must reproduce

Source: scripts/sim/sim_economy.gd at v1.36 (cf7faa4), 608 lines. Owner: r2_gather.
This is the checklist for the port. Anything that changes a value the checksum reads, an RNG call, a list
order or a Dictionary's key order changes the game (step_ref must stay 22/22 against
/tmp/bd_lead/ref_master.txt, native on and off, PATH_THREADS 1 and 4).

## 1. Where the time goes (why port it)

At the population cap (render_stress CAP=1 SIMTICKS=200, this box, PROF on, v1.36):
unit:gather 5,258 ms / 768,233 calls (6.8 us, 36% of the step), unit:return 1,480 ms / 191,262 calls (7.7 us),
grid 20.7 ms a call. Per tick: ~3,840 gather calls, ~960 return calls. Most gather calls take one of the
two early fast paths (walking a planned route, or working the timer down), so the per-call fixed cost
(Dictionary lookups on `e`, `ents.get`) is what matters: the port must make those paths cheap.

## 2. Entry points (called from outside: keep these GDScript names working, natively or as wrappers)

| function | callers outside this file |
|---|---|
| `_do_gather(e)`, `_do_return(e)`, `_do_build(e)`, `_do_craft(e)` | sim.gd `_update_unit` (per unit, in `_step_ids` order) |
| `_update_beasts()` | sim.gd step start (when `_beasts` non-empty) |
| `_is_gatherable(e, t)` | sim_buildings.gd:157, sim_combat.gd:170 |
| `_retarget(e, rtype)`, `_job_t(e, fb)` | sim_combat.gd `_back_to_work` |
| `_rtype(t)` | ai.gd (several), hud_selection.gd, hud_top.gd, sim_commands.gd:64 |
| `has_food_left(t)` | ai.gd:115 |
| `workers_at(b)` | game_input.gd (hover display only) |
| `_is_site(e, t)` | sim_commands.gd (4 places) |
| `_dist_pt(from, t)` | sim_spawn.gd `resource_near_dropoff` |
| `has_room`, `carry_cap`, `_claim`, `_gathered_one`, `_give_up_target`, `_skipped`, `_wound_beast`, `_settle_beast`, `_next_site`, `_next_in_job`, `_gather_ticks` | this file only |

## 3. What it calls in other systems (port must call them, or their Rust ports, at the same moment)

- movement (r2_stutter): `step_move(e)` (returns bool, ignored here), `_move_near(e, t)`, `set_path(e, goal)`;
  `_pf_on` (read) and `_pf_want.append(e)` (order kept: it feeds the route-ahead batch; not game-visible,
  but keep it identical so pf_hits stay the same).
- space/spawn (r2_stutter / r2_engine): `nearest_resource(from, rtype, max_tiles, pred)` (pred = `not _skipped(e, r)`
  only when `e.gskip` is non-empty), `resource_near_dropoff(owner, rtype, from, R)`, `fields_of(owner)`,
  `dropoffs_for(owner, carry_t)`, `buildings_of(owner)`, `kill(t)`, `_index_remove/_index_add`, `_occupy`,
  `_nudge_units`.
- buildings: `_on_complete(t)`; base: `stat`, `cold_mul`, `soil_mul`, `max_hp`, `center_milli`, `dist_to`,
  `size_of`, `tile_of`, `ent`, `bdef`, `emit_event`, `stat_res`, `can_afford`, `pay`, `inb`, `idx`, `isqrt`.
- No RNG calls anywhere in this file (`rand()` is never called). No AStar calls directly.

## 4. Numbers: exact arithmetic rules

- GDScript `int` = i64; `/` on two ints truncates toward zero (Rust `/` on i64: same); `%` is C remainder
  (Rust `%`: same). `(tick + id) % 20`, `% TPS` are always on non-negative values.
- `isqrt(v)` = `int(sqrt(float(v)))`: Rust `((v as f64).sqrt()) as i64`. Do NOT use an integer sqrt
  (differs for large v where f64 rounds up to a perfect square).
- Floats are f64. `round()` = half away from zero (Rust `f64::round`: same). `int(f)` truncates
  (Rust `as i64`). `maxf`, `maxi`, `mini`, `clampi` as usual.
- `stat(e, s, dflt)` returns `float(players[owner].cache[key].get(s, dflt))`, `dflt` if owner < 0. Keep the
  float multiplications in the same order (f64 multiplication is not associative):
  - `_gather_ticks`: `rate = stat(gather_rate,1) * stat("gather_"+rtype,1) * cold_mul(e,"gather")`;
    `max(1, int(round(TPS / max(rate, 0.05))))` (TPS as f64 10.0).
  - farm multiplier: `mul = stat(t,"farm_rate",1.0) * (soil_mul(int(t.soil)) if t has "soil" else 1.0) * float(bdef(t).resource.get("rate",1.0))`;
    `gt = max(1, int(round(gt_int as f64 / max(mul, 0.05))))`.
  - `soil_mul(s) = 0.2 + (1.5 - 0.2) * clampi(s,0,100) / 100.0` (evaluated left to right: `(1.3 * c) / 100.0`).
  - `cold_mul(e, w)` = 1.0 unless `e.cold`, else `float(D.game.seasons.cold[w] or 1.0)`.
  - `carry_cap`: `cap10 = int(round(stat(e,"carry",20) * 10))`; `piece = int(round(float(w.get(rtype,1)) * 10))`
    (+ `int(round(float(w.get("hide",0)) * 10))` if t is a resource whose type is `huntable`);
    `max(1, cap10 / max(1, piece))` (integer division). `w` = `D.game.carry_weights`.
  - build: `badd = max(1, int(round(1000 * stat(e,"build_rate",1) * cold_mul(e,"build"))))` (1000 as float
    first: `(1000.0 * a) * b`), `btotal = max(1, int(round(stat(t,"build_time",20) * TPS * 1000)))`
    (`(x * 10.0) * 1000.0`), hp add `max(1, mhp * add / total)` (ints).
  - craft: `int(round(float(cd.time or 6) * TPS))`.
  - beasts: `calm_at = tick + int(float(ag.calm or 6) * TPS)`; `spd = int(float(ag.speed or 1.6) * M / TPS)`
    = `int((s * 1000.0) / 10.0)`; trotting back `spd * 2 / 3` (ints); gore `int(float(ag.rate or 1.5) * TPS)`.
  - Every other value is an integer.

## 5. Entity fields

Unit `e` reads: id, owner, type, k, st, tgt, timer, path, pi, x, y, carry_n, carry_t, gather_t, cont, cont_t,
gt, rt, cap, gw, gw_n, gskip, fire_at, field, wx, wy, hides, drop, waiting, cold, key (stat cache), bq, bjob,
bsite, brefresh, badd, btotal, bmhp.
Unit `e` writes (may ADD keys: see 7): timer, fire_at, st, path (always a NEW empty Array `[]`, never cleared
in place: the drawing snapshot may share the old one), act_tick, gather_t, gw, gw_n, wx, wy (erased on going
idle after a return), field, face, gt, rt, cap, carry_t, carry_n, hides, cont, cont_t, gskip (always a new
Array), tgt, drop, waiting, bjob, bsite, brefresh, badd, btotal, bmhp, bq (pop_front in place).
Target resource `t` (k "r"): reads k, rtype, type, alive, dz, tx, ty, ax, ay, amount, id; writes amount, hp,
hurt, alive, ax, ay, angry, calm_at, gore_at, gored, face, tx, ty (beasts).
Target building (k "b"): reads k, done, owner, type, amount, soil, dz, id, pair, job, prog, hp;
writes amount, prog, hp, cbatch, cprog, cwait, ctick; the pair mate's prog and hp.
Foe of a beast (unit): hp, hurt; `dying[foe.id] = true` when hp <= 0 and not already there.
Shared state: `claims` (building id -> Array of unit ids, IN ORDER), `_beasts` (Array of ids), `shots`
(append `[Vector2i(e.x,e.y), center_milli(t), tick]`), `events` (via emit_event), `disaster.burning`
(read), `players[o].res`, `.food_in`, `.warned_drop`, `.stats` (via stat_res), `tick`, `D`.

## 6. Behaviour, function by function (order of checks is part of the behaviour)

### _do_gather(e)
1. Fire: if `disaster` has "burning" and `burning` has `e.tgt` and `ents` has it: `timer=0`,
   `fire_at=[ft.tx, ft.ty, tick + 30*TPS]`, `_give_up_target(e, ft, _rtype(ft))`; if then `st == "idle"`:
   `away = tile_of(e) - (ft.tx,ft.ty)` ((1,0) if zero), `n = max(|ax|,|ay|)`, `st="move"`,
   `set_path(e, tile_of(e) + (away.x*6/n, away.y*6/n))`. Return.
2. `tgt=e.tgt, timer=e.timer, path=e.path`. If `timer == 0`: if `0 < pi < path.size()` and `ents` has tgt:
   `step_move(e)`, return (walking). Else `going_on = int(e.cont or 0) == tgt and int(e.cont_t or -9) == tick-1`.
3. Fast work path: if `path` empty and (`timer > 0` or going_on): `w = ents.get(tgt)`; if w exists:
   - `int(w.dz or 0) > tick`: `act_tick = tick`, return.
   - if `not w.alive` (missing = false; buildings have no "alive" so fields take this path too):
     `gt = int(e.gt or 10)`; if `timer+1 < gt or going_on or e has non-null "rt"`: `timer += 1`, write it,
     `act_tick = tick`; if `timer < gt` return; else `_gathered_one(e, w)`, return.
   (otherwise fall through to the full path)
4. Full path: `t = ent(e.tgt)`. If not `_is_gatherable(e,t)`: if not `_retarget(e, _job_t(e,"food"))`:
   `st = "return" if carry_n > 0 else "idle"`, `path = []`. Then (either way) `_pf_want.append(e)` if `_pf_on`.
   Return.
5. `_claim(t, e)`; `rtype=_rtype(t)`; `gather_t=rtype`; `cap = carry_cap(e,t,rtype)`, lowered to
   `int(bdef(t).resource.carry)` if t is a building whose def's resource has "carry".
6. `carry_n > 0 and carry_t != rtype` -> `st="return"`, `path=[]`, pf_want, return. `carry_n >= cap` -> same.
7. `hunting = t.k == "r" and t.alive`; `working = timer > 0 and path empty and not hunting`. If not working
   and `dist_to(e,t) > (HUNT_RANGE 3500 if hunting else REACH 760)`: if `int(e.gw or 0) != int(e.tgt)`:
   `gw=tgt, gw_n=0`; if `pi >= path.size() or pi == 0`: `gw_n += 1`, if `gw_n >= 30*TPS`:
   `_give_up_target(e,t,rtype)`, return. `_move_near(e,t)`, return.
8. At it: `gw_n=0`, `path=[]`, `act_tick=tick`, `tc=center_milli(t)`, `wx=tc.x, wy=tc.y`, `field=t.id` if a
   building; face: `v=(tc.x-x)-(tc.y-y)`, if v != 0 `face = 1 if v > 0 else -1`.
   If `int(t.dz or 0) > tick` return. If `timer == 0`: `gt = _gather_ticks(e,rtype)` (farm multiplier if a
   building). `timer += 1`. Hunting: if `timer >= 2*TPS`: `timer=0`, append shot, `_wound_beast(t,e)`; return.
   Else `rt=rtype`, `cap=cap`; if `timer >= int(e.gt or 10)`: `_gathered_one(e,t)`.
   (Steps 4-8 read `e.timer` / `e.path` afresh; nothing before them writes either when the fast path falls
   through, so the values equal those read in step 2. `_is_gatherable`/`_retarget` in step 4 may change
   `e.path`/`e.tgt` before steps 5-8 are skipped by the return.)

### _gathered_one(e, t)
`timer=0`, `carry_t = str(e.rt or "food")`, `carry_n += 1`; huntable resource: `hides = int(hides or 0)+1`.
If `carry_n >= int(e.cap or 10)`: `cont=0`, `st="return"`, `path=[]`, pf_want; else `cont=t.id`, `cont_t=tick`.
Infinite farm (building, def.resource.infinite): return. `t.amount -= 1`; if `<= 0`: building ->
`emit_event(t.owner, "A farm ran out of food.")`; `cont=0`; `kill(t)`.

### _is_gatherable(e, t), has_food_left(t), has_room(b, e), _claim(b, e), _rtype(t)
- gatherable: t non-empty and (k=="r", or k=="b" and done and owner == e.owner and has_food_left and has_room).
- has_food_left: def has "resource" and (resource.infinite or amount > 0).
- has_room: `mw=int(def.max_workers or 0)`; `mw<=0` true; `lst=claims.get(b.id, [])`; `i=lst.find(e.id)`;
  `i < mw` if found else `lst.size() < mw`.
- _claim: buildings only; creates `claims[b.id]=[]` if missing (INSERTION into claims), appends e.id if absent.
- _rtype: resource -> t.rtype; building -> `str(def.resource.type or "food")` (def.resource must exist:
  callers only pass fields; a non-field building would error in GDScript too).

### _retarget(e, rtype) -> bool
1. `field = ent(int(e.field or 0))`; `skips = e.gskip non-empty`. If field non-empty, `_rtype(field)==rtype`,
   gatherable, and not (skips and skipped): `tgt=field.id`, `path=[]`, `_claim`, true.
2. If `int(e.field or 0) == 0`: `nd = resource_near_dropoff(owner, rtype, (x,y), 20)`; if non-empty and
   `_dist_pt((x,y), nd) <= 20*M` and not (skips and skipped): take it (tgt, path=[], _claim), true.
3. `origins = [(wx,wy)] + [(x,y)]` if e has "wx" else `[(x,y)]`. For each origin in order:
   `best = nearest_resource(from, rtype, 20, pred if skips)`; `best_d = _dist_pt(from,best)` or `20*M`;
   for t in `fields_of(owner)` (build order): skip `_rtype(t) != rtype`; `d=_dist_pt(from,t)`; if `d < best_d`
   (strict) and gatherable and not (skips and skipped): best = t. Stop at the first origin with a best.
4. None: false. Else take best (tgt, path=[], _claim), true.

### _give_up_target(e, t, rtype)
`keep=[]`; walk old gskip in pairs `(id, until)` for `i in range(0, size-1, 2)`: keep pairs with
`until > tick` while `keep.size() < 14`; append `(t.id, tick + 120*TPS)`; `e.gskip = keep` (new Array);
`gw_n=0`; building with claims entry: `claims[t.id].erase(e.id)` (first occurrence); if `int(e.field or 0)
== t.id`: `field=0`; if not `_retarget(e, rtype)`: `st = return/idle`, `path=[]`.

### _skipped(e, t)
burning has t.id -> true; `fa = e.fire_at or []`: size 3, `fa[2] > tick`, t is resource,
`|t.tx-fa[0]| <= 4 and |t.ty-fa[1]| <= 4` -> true; any gskip pair with id == t.id and until > tick -> true.

### _dist_pt(from, t) = isqrt of squared distance from `from` to `center_milli(t)`.

### _do_return(e)
1. `carry_n > 0 and pi < path.size() and pi > 0 and ents has int(e.drop or 0)`: `step_move`, return.
2. `carry_n <= 0`: `st = "gather" if gatherable(ent(tgt)) else "idle"`, return.
3. `drop = ent(e.drop or 0)`; if empty or not done or `(tick+id) % 20 == 0` or `carry_t not in
   def(drop).dropoff or []`: if `e.waiting` and `(tick+id) % TPS != 0` return; scan `dropoffs_for(owner,
   carry_t)` in order, strict `<` on `dist_to` (first wins ties); `e.drop = best.id or 0`.
   (`bdef(drop)` is only evaluated when drop is non-empty and done: `or` short-circuits.)
4. No drop: `path=[]`; if not waiting: `waiting=true`; if `tick - int(p.warned_drop or -1000) > 30*TPS`:
   `warned_drop=tick`, emit "Villagers have nowhere to drop off %s. Build a Village Center!" % carry_t. Return.
5. `waiting=false`. `dist_to(e,drop) > REACH` -> `_move_near(e,drop)`, return.
6. Deliver: `res[carry_t] = res.get(carry_t,0) + carry_n` (may INSERT a key into res: checksum iterates res
   in key order!); `stat_res(owner,"gathered",carry_t,carry_n)`; food: `food_in += carry_n`; `hides>0`:
   `per = int(D.game.leather_per_food or 3)`, `res.leather = res.get("leather",0) + (hides+per-1)/per`,
   `stat_res(owner,"made","leather",same)`. Then `carry_n=0`, `hides=0`, `path=[]`.
   If gatherable(ent(tgt)) or `_retarget(e, old carry_t)`: `st="gather"`, pf_want; else `st="idle"`, erase wx
   (NOT wy).

### _do_build, _next_site, _next_in_job, _is_site, _do_craft
As in the source, check order kept. `_next_in_job`: buildings_of order, `d = dx**2 + dy**2` (ints), strict `<`.
`_do_build` refresh every 20 ticks or new site (keys bsite/brefresh/badd/btotal/bmhp). Gate pair: mate's prog,
hp copied when mate exists and not done. `prog >= total` -> `_on_complete(t)`.
`_do_craft`: the FIRST key of `def.crafts` (JSON order); batch start pays cost via can_afford/pay.

### _update_beasts, _wound_beast, _settle_beast
Iterate a COPY of `_beasts`; see source for leash/chase/gore; `_dist_pt(home, foe)` (foe is a unit:
center = x,y); `inb`/terrain water test only while chasing; erases ax/ay/angry/calm_at keys (key order!).
`_settle_beast`: moves the carcass tile only if free, non-water, in bounds and different;
`_index_remove`, `_occupy(old,1,0)`, set tx/ty, `_occupy(new,1,id)`, `_index_add`, `_nudge_units`.

## 7. Dictionary key order (GDScript Dictionaries keep insertion order)

Entity dicts gain keys lazily (`gw`, `gw_n`, `fire_at`, `rt`, `cap`, `gt`, `cont`, `cont_t`, `hides`, `drop`,
`waiting`, `field`, `wx`, `wy`, `face`, `act_tick`, `bsite`...). The checksum reads entity fields by name only,
so their order in `e` does not affect it; but save files / snapshots copy dicts, so a native port that keeps
units in Rust storage must give the same values back when asked. `players[o].res` order IS checksummed:
a resource first delivered here must be appended at the end, exactly when GDScript would. `claims` order is
read by has_room (index in its list) and rebuilt by `_build_grid` every 4th tick (earlier claimants first).

## 8. Things that look like bugs but must be kept

- `_do_gather` fast path also serves fields (no "alive" key) and stops at `dz` before the `alive` test.
- Step 4 appends to `_pf_want` even when `_retarget` succeeded.
- `_do_return` erases `wx` but not `wy` on going idle; `e.has("wx")` decides retarget origins.
- `_give_up_target` keeps at most 7 old pairs (`keep.size() < 14` tested before appending 2).
- `carry_cap` floors at 1; a field's `resource.carry` only lowers the cap.
- `dist_to` uses the nearest point of a building/resource footprint; `_dist_pt` the centre.

## 9. Port plan (after native/README.md lands)

Hot first: the two fast paths of `_do_gather` (walk / work timer) and `_do_return`'s walking test, natively,
reading the unit's columns from the shared storage; everything that touches shared state or other systems
(retarget, deliver, kill, events) either ported in the same order or handed back to GDScript. Prove with
step_ref (22/22, native on/off, PATH_THREADS=1/4) and measure render_stress CAP=1 SIMTICKS=200 (PROF and NOPROF).
