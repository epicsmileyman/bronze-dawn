# Port spec: scripts/sim/sim_buildings.gd -> native/bd_sim/src/buildings.rs

Checklist for a bit-identical port (step_ref 22/22, native on/off, PATH_THREADS 1/4). GDScript int = i64,
float = f64; integer `/` and `%` truncate toward zero. Shared primitives (stat, pstat, max_hp, size_of,
center_milli, isqrt, round, ...) as in combat.md. Line numbers v1.36 (cf7faa4).

## Where it runs
`_update_building(b)` is called from sim.step_units for every id in `_step_ids` (= active.duplicate() at
step_begin, creation order) whose entity still exists and has k == "b", interleaved with units in that order
(a building's arrows land before units later in the list act). Same for both the sliced and whole-step paths.

## _bflag(type) (cached per type in `_bflags`, never invalidated: D is fixed per game)
bit 1: float(D.buildings[type].attack or 0) > 0 (from the DATA, not the player's stat cache);
bit 2: has "research_per_min" or "research_per_worker"; bit 4: has "generates".

## _update_building(b), in this exact order
1. not b.done -> return.
2. Heal those inside, once a second: if (tick + id) % TPS == 0 and garrison non-empty: for u in garrison (order):
   _heal(u) then _regen(u) (sim.gd; both read the unit's own stat cache and tick).
3. If str(b.auto or "") != "" and (tick + id) % 5 == 0: _auto_train(b).
4. flags = _bflag(type). flags == 0: if queue non-empty: _work_queue(b). return.
5. Research (flags & 2): rpm = research_rate(b) (f64: float(research_per_min or 0.0) + float(research_per_worker
   or 0.0) * garrison.size(); 0.0 if not building or not done). If rpm > 0.0 and owner >= 0: b.racc = int(b.racc
   or 0) + int(round(rpm * 1000.0)); per_point = TPS*60*1000 = 600000; while racc >= per_point: racc -= per_point;
   players[owner].res["research"] = res.get("research", 0) + 1 (NB: may INSERT "research" into res: Dictionary
   insertion order feeds the checksum); stat_add(owner, "research").
6. Generates (flags & 4): gen = bdef.generates; if non-empty and owner >= 0: every = max(1, int(round(float(
   gen.every or 1.0) * TPS))); if (tick + id) % every == 0: for r in gen (JSON key order) except "every":
   res[r] = res.get(r, 0) + int(gen[r]) (insertion order again); stat_res(owner, "made", r, int(gen[r])).
7. if b.cd > 0: b.cd -= 1.
8. atk = stat(b, "attack", 0) if flags & 1 else 0.0. If atk > 0 and bdef.attack_needs_garrison and garrison empty:
   atk = 0.0.
9. half = size_of(b) * M / 2.
10. Tower shot: if atk > 0 and b.cd <= 0 and (tick + id) % 3 == 0: foe = _find_enemy(b, int(stat(b, "range", 5) *
    M) + half, true) — b is a building, so units only (blds false) and units_first true -> a unit or {}.
    If foe is a unit: _deal_damage(b, foe); b.cd = max(1, int(round(stat(b, "attack_cooldown", 2) * TPS))).
    If bdef.attack_needs_garrison: for k in garrison.size() / 2: if foe empty or foe.hp <= 0 or not ents.has(foe.id)
    (dying units are still in ents: only hp decides): foe = _find_enemy(same radius); if empty or not unit or hp <= 0:
    break. _deal_damage(b, foe). (The same foe can be hit again while hp > 0.)
11. Archers inside: g = garrison if atk > 0 and str(bdef.garrison_tag or "") != "villager" else []. foes = {}
    (cache by radius, lookup only). For u in g (order):
    - if u.cd > 0: u.cd -= 1; continue. (Garrisoned units are not in active: their cd only ticks here.)
    - ur = int(stat(u, "range", 4) * M) + GARRISON_HEIGHT(1500) + half. foes[ur] = _find_enemy(b, ur, true) on first
      use of that ur (searched from the BUILDING, b's owner's enemy mask; cached result is reused even after an
      earlier archer killed it -> next check skips it by hp).
    - foe2 empty, not a unit, or hp <= 0: continue.
    - _deal_damage(u, foe2) (attacker = the unit: its own attack/bonus/slave rules; shots from u's x,y = tower
      centre; fight-back makes foe2 target u.id — then the next line may redirect it).
    - fc = center_milli(foe2); s = (fc.x - u.x) - (fc.y - u.y); if s != 0: u.face = sign(s).
    - if foe2.tgt (default 0) == u.id: foe2.tgt = b.id.
    - u.cd = max(1, int(round(stat(u, "attack_cooldown", 1.5) * TPS))); u.act_tick = tick.
12. If queue non-empty: _work_queue(b).

## _auto_train(b)
Return if queue non-empty. slot = owner; what = unit_for(slot, str(b.auto)) (sim_base: civ unit swap);
ud = D.units[what] or {}. If ud empty or not has_reqs(slot, ud.requires or []): auto_wait = "locked"; return.
If ud has "max" and _count_units(slot, what) >= int(max): auto_wait = "max"; return.
queued = sum over buildings_of(slot) (order irrelevant: a sum) of, for each queue item with k == "u",
int(pstat(slot, "unit:" + q.id, "pop", 1)). upop = int(pstat(slot, "unit:" + what, "pop", 1)).
If pop + queued + upop > pop_cap: auto_wait = "housing"; return.
cost = unit_cost(slot, what); for r in cost (order): if int(res.get(r, 0)) < int(cost[r]): auto_wait = r; return
(first short material in cost order). pay(slot, cost); queue.append({"k": "u", "id": what, "cost": cost});
auto_wait = "".

## _work_queue(b) — front item q = queue[0], slot = owner
- "u": need = max(1, int(round(pstat(slot, "unit:" + q.id, "train_time", 10) * TPS))). If qprog < need: qprog += 1;
  return. upop = int(pstat(.., "pop", 1)); if pop + upop > pop_cap: return (waits, qprog stays at need).
  spot = _spawn_spot(b); u = spawn_unit(slot, q.id, spot.x, spot.y) (spawn); stat_add(slot, "troops_trained" if
  is_military(u) else "villagers_trained"); pop += upop; queue.pop_front(); qprog = 0.
  Rally (b.rally is Vector2i, x >= 0 means set): on = occ[idx(rally)] if inb else 0; tgt = ent(on); if tgt
  non-empty and int(udef(u).carry or 0) > 0 and _is_gatherable(u, tgt) (economy): u.st = "gather"; u.tgt = tgt.id.
  Else: ring = _formation(rally, 9) (commands); if ring.size() > 1 and ring[0] == rally: ring.pop_front();
  k = int(b.rally_i or 0); b.rally_i = k + 1; u.st = "move"; set_path(u, ring[k % ring.size()]).
- "g": need = max(1, int(round(float(bdef.upgrade.time or 10) * TPS))); qprog += 1; if qprog >= need: pop_front;
  qprog = 0; _add_paid(b, q.cost or {}); upgrade_to(b, q.id).
- "p": pd = bdef.produces[q.id] or {}; need = max(1, int(round(float(pd.time or 6) * TPS * 100.0 / maxf(1.0,
  stat(b, "work_rate", 100.0))))) — f64 evaluated left to right: ((time * 10) * 100.0) / max(1.0, rate).
  qprog += 1; if qprog >= need: res[q.id] += int(pd.amount or 10) (insertion order!); stat_res(slot, "made", q.id,
  same); pop_front; qprog = 0.
- else (old "t" tech items): pop_front; qprog = 0; _learn(slot, q.id, q.cost).
(Must agree with sim_commands._queue_need, which the refund uses.)

## _learn(slot, tech, cost)
techs[tech] = true; was_ready = can_choose_civ(slot); tech_points += int(cost.research or 0); recompute(slot)
(rebuilds the stat cache: everything stat() returns may change); emit_event(slot, "Researched %s." % (D.techs[tech]
.name or tech)); _apply_unit_upgrade(slot, tech); if not was_ready and can_choose_civ(slot): emit_event(slot, "You
can now found a civilization! Open the Upgrades window (T)."). Also called from sim_commands.

## _apply_unit_upgrade(slot, tech)
up = D.techs[tech].upgrades_unit or {}; from/to strings; return if from == "" or D.units lacks to. n = 0; for id in
active (order): e owned by slot: unit of type from -> _retype_unit(e, to), n++; building -> for g in garrison:
type from -> _retype_unit, n++; for q in queue: k == "u" and q.id == from -> q.id = to. If n > 0: emit_event(slot,
"%d %s upgraded to %s." % [n, D.units[from].name or from, D.units[to].name or to]).

## _retype_unit(e, to)
old_max = max(1, max_hp(e)) (with OLD type); type = to; _bver += 1; erase "key", "spd", "mil"; hp = clampi(hp *
max_hp(e) / old_max, 1, max_hp(e)) — integer multiply then truncating divide, new max_hp.

## upgrade_to(b, to)
Return if D.buildings lacks to or type == to. frac = float(hp) / maxf(1.0, max_hp(b)) (old type, f64); type = to;
_bver += 1; key = key_of(b); hp = max(1, int(round(frac * max_hp(b)))). mate = ents[b.pair or 0]; if exists:
upgrade_to(mate, to) (recursion ends because mate.type == to on the way back).

## _spawn_spot(b)
n = size_of(b); first walkable of [(tx + n/2, ty + n), (tx + n, ty + n/2), (tx + n, ty + n)] (space.walkable);
else nearest_free((tx+n, ty+n), 10). Also used by sim_seasons.

## demolish_refund(b) / demolish(slot, b) / queue_refund(b, i) / _add_paid(b, cost)
- demolish_refund: paid = merge of b.paid and ent(b.pair or 0).paid (in that order, insertion order of first
  appearance), summed per resource; back[r] = paid[r] / 2 for those with paid[r] / 2 > 0.
- demolish: reject (return {}) if b empty, not building, owner != slot, or bdef has "ruin". back = refund; for e in
  [b, mate]: for i in queue indices: pay(slot, queue_refund(e, i), -1). If b.cbatch and bdef has "crafts":
  pay(slot, crafts.values()[0].cost or {}, -1). pay(slot, back, -1); kill(b) (spawn). Return back.
- queue_refund: back = queue[i].cost or {}; if i == 0 and qprog > 0: need = max(1, _queue_need(b, queue[0]));
  left = max(0, need - qprog); part[r] = int(back[r]) * left / need (integer). Return back.
- _add_paid: cost empty -> nothing; else p = b.paid or {}; p[r] += int(cost[r]); b.paid = p.
- pay(slot, cost, sign) (sim_base): res[r] = res.get(r, 0) - sign * int(cost[r]) for r in cost order; food_spent
  += sign * cost.food if present.
These are command-time (sim_commands) and rare: good candidates to leave in GDScript unless the base design moves
players' resources into Rust.

## State touched
Building: done, id, type, owner, garrison (Array of unit Dictionaries), auto, auto_wait, queue (Array of
{k, id, cost}), qprog, racc, cd, rally, rally_i, pair, paid, cbatch, hp, key, tx, ty. Garrisoned units: cd, face,
act_tick, hp (heal/regen), type/key/spd/mil (retype). Players: res (insertion order is checksummed), stats, pop,
pop_cap, techs, tech_points, food_spent, cache (via recompute). Sim: _bflags, _bver, events, occ (read).
Calls out: _find_enemy/_deal_damage (combat), _heal/_regen (sim.gd), spawn_unit/kill/buildings_of (spawn),
_is_gatherable (economy), _formation/_count_units/_queue_need (commands), set_path (movement), walkable/
nearest_free/research_rate/stat_add/stat_res/unit_cost (space), recompute/has_reqs/unit_for/can_choose_civ/pay
(base).

## Hot path assessment (for porting priority)
At the Extreme cap the "building" profiler key was 1.1 ms/step (of ~58): buildings are cheap. The costly part of
this file is the tower/garrison searches, which are _find_enemy (combat.rs). Port _update_building's per-tick
skeleton (steps 1-12) only once the entity storage is native; queue/learn/upgrade/demolish are rare and touch
player tables, data and events — keep them as GDScript callbacks at first.
