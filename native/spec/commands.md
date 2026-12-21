# commands.rs — port spec for scripts/sim/sim_commands.gd (606 lines)

`apply_cmd(peer, c)`: every order a player or computer player can give. Owner: r2_engine.
Read "Rules that apply to all three specs" in spawn.md first.

## The boundary
Commands arrive as GDScript Dictionaries (from the network, replays, the AI) with loosely typed values
(ints may arrive as floats; `ids` may be anything). The port keeps one GDScript-facing entry
`apply_cmd(peer: i64, c: Dictionary)` and parses into a Rust enum at the edge, with EXACTLY the script's
coercions: `int(v)` truncates floats; `str(v)`; `c.get(k, default)`; `typeof(ids) != TYPE_ARRAY` -> no units;
`c["x"]` WITHOUT a default (move, build, rally) is a script error when missing: the command does nothing after
that point (effects before it stay!). Port: treat a missing required key as "stop here", and note below what has
already happened by then.

## Preamble (5-20), for every command
1. peer not in peer_slot -> return. slot = peer_slot[peer]; player not alive -> return.
2. t = str(c.t). us = `_own_units(slot, c.ids)`: for each id in order (duplicates kept!): ent(int(id)) exists,
   k == "u", owner == slot, st != "drown". (Garrisoned units are not in ents: never selected.)
3. t in [move, stop, gather, attack, work] or (t == build and not c.q): every u.bq = [].
4. t in [move, stop, gather, attack, work, build, wall, garrison]: every u.prev = {}.
   (3 and 4 happen BEFORE any validation of the command: an invalid attack still clears bq/prev.)

## Commands
**move** {ids,x,y}: dest; spots = `_formation(dest, n)`; for i: st "move", tgt 0, `set_path(u, spots[i])` (movement; may
use the routes-ahead cache), if stance == "guard": gpt = spots[i].
`_formation`: rings r = 0..9 around dest, dy outer, dx inner, Chebyshev ring only, `walkable(t)` tiles until n; pad with dest.

**stance** {ids,s}: s in ["", guard, aggressive] else return. For military units whose def has no can_build:
stance = s; guard: gpt = tile_of(u) unless (st == "move" and path not empty) -> last path point.

**stop**: st "idle", path [].

**attack** {ids,tgt}: us without slaves (`get("slave", false)`). tg missing or not is_enemy(slot, tg.owner) -> return.
Each: st "attack", tgt, path [].

**gather** {ids,tgt}: tg missing, or a resource whose def.obstacle -> return. For units with def.carry > 0:
st "gather", tgt, gather_t = `_rtype(tg)` if resource or building-with-"resource" else "", path [], timer 0,
erase "field", erase "wx".

**work** {ids,tgt}: tg must be own building. If done and def has "crafts": room = max_workers(1) - (claims[tg.id] ids
that are NOT among `us`).len(); for u in us: skip if room <= 0 or carry <= 0; st "craft", tgt, bq [], path []; room -= 1. Return.
Else for units with can_build: st "build", tgt, bq [], path [].

**build** {ids,b,x,y,r,q}: bt must exist, not a ruin type, not hidden. builders = us with `can_unit_build(u, bt)`; none -> return.
cost = build_cost(slot, bt). Need can_place(slot,bt,x,y) and can_afford. If def.span > 1: gr = r & 1;
gt = gate_tiles(slot,bt,x,y,gr); if < 2 tiles: gate_tiles(..., 1-gr). pay(slot, cost). If def.on_wall:
old = wall_piece_at(slot,x,y); kill(old) if any. b = `_spawn_gate(slot,bt,gt,false)` if gt.len() == 2 else
spawn_building(slot,bt,x,y,false). If b: b.paid = copy of cost. If (r & 3) != 0 and gt.len() < 2 and not def.line and
def has no connect_sprites: b.rot = r & 3. For each builder: if c.q and u.st == "build" and `_is_site(u, ent(u.tgt))`:
u.bq push b.id; else st "build", tgt = b.id, path [].
Hazard (kept, flagged for the lead): if spawn_building returns none after pay (e.g. the on_wall kill did not free
the tile, or a span-2 type with gt.len() != 2 on a tile `can_place` accepted), the cost stays paid with no building and
the script then errors at the first builder: a queued builder at `b["id"]` (nothing changed), any other AFTER its
st was set to "build" (tgt/path untouched); the error ends apply_cmd there, later builders untouched. The port must
leave the same state. Ask the lead whether to keep or fix (fixing changes the rules -> new reference).

**build_many** {ids,b,spots,r,q}: bt exists and def.drag_row. builders as above. spots non-empty, <= 40.
For each spot (Array, len >= 2): cost = build_cost (re-read each time); can_place && can_afford else skip;
pay; b = spawn_building; none: pay(slot,cost,-1), skip; b.paid = copy; if r & 3: b.rot = r & 3; placed push.
None placed -> return. Every placed: job = placed[0]. For builder k: start = k * placed.len() / builders.len();
mine = placed[start..] + placed[..start]; queued (c.q and building a site): bq extend mine; else st build, tgt mine[0],
bq = mine[1..], path [].

**to_arms** {ids | all}: who = us, or with c.all every own unit in `active` (INCLUDING drowning ones, unlike us).
For each: skip unless "civilian" in tags, carry > 0, not slave. foe = `_find_enemy(u, 14*M, true)` (combat; uses the
spatial grid); none -> skip. If st != "attack" or prev empty: prev = {st, tgt, bq: copy}. st attack, tgt foe.id, path []. called += 1.
Event: "To arms! %d villager%s fighting." (s unless 1) or "No enemies close to your villagers."
(Note the preamble did NOT clear prev for to_arms.)

**back_to_work** {ids | all}: who as above; `_back_to_work(u)` (combat) for those with non-empty prev.

**garrison** {ids,tgt}: tw = ent(tgt or 0); can_garrison(slot, tw) else return; for u with unit_fits(tw,u): st "garrison", tgt, path [], bq [].

**ungarrison** {b,u}: own building; eject(tw, int(c.u or 0)).

**lock** {ids,on}: on = bool(c.on, default true). todo = own gate buildings from c.ids (in order). Stack walk (pop_back),
seen set: locked = on; `_occupy(tx,ty,1,id)`; push pair mate; if bridge: for offsets (1,0),(-1,0),(0,1),(0,-1): the
entity on that tile (occ) if a building of the same type and owner -> push. If any: event "Gates closed: nobody gets
through." / "Gates opened." (`_occupy` order affects path-grid logs, not the checksum; keep the order anyway.)

**wall** {ids,b,pts,q}: bt exists and def.line. builders; none or pts.len() > 300 -> return. Bridge (def.bridge):
keep only Array points len >= 2; none -> return; brot = 0 if |x1-x0| >= |y1-y0| (first vs last point) else 1; keep points on
the first point's row (brot 0) or column; bc = builders[0] position; a0/a1 = first/last point * M (tile corner, not centre);
if |a1-bc|² < |a0-bc|²: reverse. For each pt (Array len >= 2; x,y = int): skip if not can_place; cost = build_cost;
cannot afford: event "Not enough resources for the whole wall: %d pieces placed." and stop the loop; pay; b = spawn_building;
if b: paid, rot = brot if bridge, placed push (if none: the cost stays paid — kept). None placed -> return. job = placed[0] on all.
Bridge: every builder: queued -> bq extend placed; else st build, tgt placed[0], bq placed[1..], path []. Return.
Wall: per builder k the rotated list as in build_many.

**upgrade** {ids}: > 500 ids -> return. For each id: own done building with empty queue; skip if `taken` has it or
(has pair and mate's queue non-empty); if has pair: taken[pair] = true; up = def.upgrade; skip if empty or target type
unknown; skip if up.requires set and not researched; if up.one_at_a_time and started > 0: BREAK; ucost = up.cost;
cannot afford: event "Not enough resources to upgrade them all (%d started)." BREAK; pay; queue push {k "g", id: to, cost: ucost};
qprog = 0; started += 1.

**trade** {give,get,n}: both in tradeable(), different, 0 < n <= 10000; has_market(slot); res[give] >= n.
tr = `_trade_run(give, get, n)` (base; integer thousandths); out = tr[0] <= 0 -> return. res[give] -= n;
res[get] += out (creates key: res key order!); prices[give] = tr[1]; prices[get] = tr[2] (prices: checksum, sorted keys).

**send** {to,r,n}: to valid, != slot, alive, r tradeable else return. Enemy: event "You can only send materials to a teammate."
return. n <= 0 or > 10000 or no market or res[r] < n -> return. n < 50: event "Send at least %d at a time." return.
fee = (n*10 + 99) / 100. res[r] -= n; to.res[r] += n - fee. Events: to: "%s sent you %d %s." [sender name, n-fee, resource
name lower-cased]; slot: "Sent %d %s to %s (%d lost on the way)."

**produce** {b,what}: own done building, queue.len() < 5; pd = def.produces[what], non-empty; can_afford(pd.cost or {});
pay(pd.cost); queue push {k "p", id what, cost}.

**train** {b,u} / **research** {b,tech}:
research with `tech_buildings(tech)` empty (no building type lists it in "researches"; D.buildings insertion order):
`_research_anywhere(slot, tech)`: tech exists, not known, has_reqs, tech_allowed, can_afford -> pay, `_learn(slot, tech, cost)`. Return.
Else own done building (train: queue.len() < 5).
train: base = units[what].upgraded_from or what; base in def.trains and units has base; what = unit_for(slot, base);
has_reqs(ud.requires), rule_allows(ud) ("" ok; "slavery" needs slavery_on; anything else no); ud.max: `_count_units(slot, what)`
< max (counts own units in active of that type + garrisoned of that type + queued {k "u"} of that type in own buildings);
cost = unit_cost; can_afford; pay; queue push {k "u", id what, cost}.
research: what in def.researches and techs has it; not known, not `_tech_queued` (any own building queue has {k "t", id}),
has_reqs, tech_allowed; can_afford; pay; `_learn(slot, what, cost)` (immediate).

**auto_train** {b,u}: own done building; base == "" or in def.trains; auto = base; auto_wait = "".

**cancel** {b,i}: own building with a queue; i = clamp(int(c.i or last), 0, last); pay(slot, queue_refund(b,i), -1);
queue.remove(i); if i == 0: qprog = 0.

**rally** {b,x,y}: own building: rally = (x,y); rally_i = 0.

**delete** {ids}: for each id (c.ids, raw, in order): entity exists and owner == slot: building: nm; got = demolish(slot, e)
(buildings); if got non-empty or the building is gone: names push; back[r] += got[r] (insertion order). Unit (or anything
else owned... resources have owner -1, so never): if freev: free_n = 3; kill(e) (immediately, not via dying; no
_count_death). If names: event "%s demolished%s." [one name or "%d buildings"; ": got back %d %s, ..." or ""].
Note: `e["owner"] == slot` with a drowning unit: can be deleted (not filtered like us).

**choose_civ** {civ}: can_choose_civ(slot), civ exists and selectable; civ set; recompute; event to all (-1) "%s founded the %s!".

**resign**: alive = false; event -1 "%s resigned."; `_go_awol(slot)` (sim.gd).

Unknown t: nothing (after the preamble).

## Helpers
`_queue_need(b, q)` (596): "u": max(1, int(round(pstat(slot,"unit:"+id,"train_time",10) * TPS)));
"g": max(1, int(round(f64(upgrade.time or 10) * TPS))); "p": max(1, int(round(f64(pd.time or 6) * TPS * 100.0 / max(1.0, stat(b,"work_rate",100.0)))));
other 1. (Float op order as written: ((time*TPS)*100.0)/max.)
`tech_buildings`, `_tech_queued`, `_count_units`, `rule_allows`, `_own_units`, `_formation`: as above.

## No rand() anywhere in this file.

## Calls out
spawn: kill, spawn_building, _spawn_gate, buildings_of; move: set_path; space: walkable, can_unit_build, build_cost, unit_cost,
can_place, gate_tiles, wall_piece_at, _occupy; base: can_afford, pay, has_reqs, unit_for, tech_allowed, tradeable, has_market,
_trade_run, can_choose_civ, recompute, emit_event, stat, pstat; combat: _find_enemy, _back_to_work, can_garrison, unit_fits, eject;
economy: _rtype, _is_site; buildings: demolish, queue_refund, _learn; sim.gd: is_enemy, _go_awol.

## Port order suggested
commands.rs is glue over every other system and runs a few times a second at most (orders+AI: 4 ms of a 100 ms step
budget, almost all of it the AI's thinking, not apply_cmd). It gains nothing in speed; it must move only when entities
live in Rust (so orders can write them). Port it LAST, behind the storage boundary; until then apply_cmd stays in
GDScript and reaches Rust-owned entities through the base's accessors.

## Test checklist
step_ref (the AI issues move/gather/build/train/research/wall/attack constantly); tests/suite command tests
(construction_qa, gate/bridge, market, garrison, arms_qa, auto_qa, demolish_qa, nettest replays); a fuzz test:
random valid+invalid commands on a small game for 2,000 ticks, native vs script, checksum each tick + events equal.
