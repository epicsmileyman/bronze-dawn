//! scripts/sim/sim_buildings.gd in Rust. Class: BdBuildings (GDScript: `_n_buildings`, null when not loaded or switched off).
//! What it must reproduce: native/spec/buildings.md. Ported: _update_building (+ _bflag) and _work_queue.
//! NOT SWITCHED ON YET (sim_buildings.gd has no `_n_buildings` line): proven identical (step_ref 22/22 with
//! the switch in, PATH_THREADS 4), but called once per building per step from GDScript it was SLOWER than the
//! GDScript (battle: 2.2 us a building against 1.7): most buildings only check a few fields and return, and the
//! GDScript -> Rust call plus the Sim reads cost more than that. It pays once step_units calls
//! `update_building` directly from Rust (phase 2): then add the switch lines back to _update_building and
//! _work_queue (`if _n_buildings != null: return _n_buildings.update_building(self, b)` / `.work_queue(self, b)`).
//! Left in GDScript (rare, command-time or once per item): _auto_train, _learn, _apply_unit_upgrade,
//! _retype_unit, upgrade_to, _spawn_spot, demolish and refunds, _add_paid (reached through `cx.call`).
use crate::combat;
use crate::core::{self, round_int};
use crate::store::*;
use crate::{key, sn};
use godot::prelude::*;

pub const GARRISON_HEIGHT: i64 = 1500;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdBuildings {
    base: Base<RefCounted>,
}

#[godot_api]
impl BdBuildings {
    #[func]
    fn update_building(&self, sim: Gd<RefCounted>, b: VarDictionary) {
        let mut cx = Ctx::new(sim);
        update_building(&mut cx, &mut Ent(b));
    }

    #[func]
    fn work_queue(&self, sim: Gd<RefCounted>, b: VarDictionary) {
        let mut cx = Ctx::new(sim);
        work_queue(&mut cx, &mut Ent(b));
    }
}

/// `b.get(k, [])` as an array of any element type (garrisons, queues).
#[inline]
fn any_arr(e: &Ent, k: &Variant) -> AnyArray {
    let v = e.get(k);
    if v.is_nil() {
        VarArray::new().upcast_any_array()
    } else {
        v.to::<AnyArray>()
    }
}

/// `_bflag(type)`: what a kind of building does each step (cached in the Sim's `_bflags`, as the GDScript does).
fn bflag(cx: &Ctx, ty: &Variant) -> i64 {
    let mut cache = cx.get_dict(sn!("_bflags"));
    let f = cache.get_or_nil(ty);
    if !f.is_nil() {
        return f.to::<i64>();
    }
    let blds = Ent(cx.data().get_or_nil(key!("buildings")).to::<VarDictionary>());
    let d = blds.dict(ty).unwrap_or_else(|| Ent(VarDictionary::new()));
    let f = (if d.float_or(key!("attack"), 0.0) > 0.0 { 1 } else { 0 })
        | (if d.has(key!("research_per_min")) || d.has(key!("research_per_worker")) { 2 } else { 0 })
        | (if d.has(key!("generates")) { 4 } else { 0 });
    cache.set(ty, &f.to_variant());
    f
}

/// `pstat(slot, key, s, dflt)`
fn pstat(cx: &Ctx, slot: i64, k: &str, s: &Variant, dflt: f64) -> f64 {
    let cache = cx.player(slot).dict_or_empty(key!("cache"));
    match cache.dict(&GString::from(k).to_variant()) {
        Some(c) => c.float_or(s, dflt),
        None => dflt,
    }
}

/// players[slot]["res"][r] += n (a new material goes at the end, as in GDScript)
fn add_res(cx: &Ctx, slot: i64, r: &Variant, n: i64) {
    let mut res = cx.player(slot).dict_or_empty(key!("res"));
    let was = res.int_or(r, 0);
    res.set_int(r, was + n);
}

/// `_update_building(b)`
pub fn update_building(cx: &mut Ctx, b: &mut Ent) {
    if !b.flag(key!("done")) {
        return;
    }
    let tick = cx.tick();
    let id = b.id();
    // those inside heal too (once a second)
    if (tick + id) % TPS == 0 {
        let g = any_arr(b, key!("garrison"));
        if !g.is_empty() {
            for u in g.iter_shared() {
                cx.call(sn!("_heal"), &[u.clone()]);
                cx.call(sn!("_regen"), &[u]);
            }
        }
    }
    let auto = b.get(key!("auto"));
    if !auto.is_nil() && !auto.stringify().is_empty() && (tick + id) % 5 == 0 {
        cx.call(sn!("_auto_train"), &[b.var()]);
    }
    let flags = bflag(cx, &b.get(key!("type")));
    if flags == 0 {
        if !any_arr(b, key!("queue")).is_empty() {
            work_queue(cx, b);
        }
        return;
    }
    let owner = b.owner();
    // research, in thousandths per minute
    let rpm = if flags & 2 != 0 { cx.call(sn!("research_rate"), &[b.var()]).to::<f64>() } else { 0.0 };
    if rpm > 0.0 && owner >= 0 {
        let mut racc = b.int_or(key!("racc"), 0) + round_int(rpm * 1000.0);
        b.set_int(key!("racc"), racc);
        let per_point = TPS * 60 * 1000;
        while racc >= per_point {
            racc -= per_point;
            b.set_int(key!("racc"), racc);
            add_res(cx, owner, key!("research"), 1);
            cx.call(sn!("stat_add"), &[owner.to_variant(), key!("research").clone()]);
        }
    }
    // landmarks and the like: a steady trickle of something
    if flags & 4 != 0 && owner >= 0 {
        let gen = core::bdef(cx, b).dict_or_empty(key!("generates"));
        if !gen.is_empty() {
            let every = 1i64.max(round_int(gen.float_or(key!("every"), 1.0) * TPS as f64));
            if (tick + id) % every == 0 {
                for (r, v) in gen.0.iter_shared() {
                    if r == *key!("every") {
                        continue;
                    }
                    let n = int_of(&v);
                    add_res(cx, owner, &r, n);
                    cx.call(sn!("stat_res"), &[owner.to_variant(), key!("made").clone(), r.clone(), n.to_variant()]);
                }
            }
        }
    }
    if b.int(key!("cd")) > 0 {
        b.add_int(key!("cd"), -1);
    }
    let bd = core::bdef(cx, b);
    let mut atk = if flags & 1 != 0 { core::stat(cx, b, key!("attack"), 0.0) } else { 0.0 };
    let needs_g = bd.flag(key!("attack_needs_garrison"));
    if atk > 0.0 && needs_g && any_arr(b, key!("garrison")).is_empty() {
        atk = 0.0;
    }
    let half = core::size_of(cx, b) * M / 2;
    if atk > 0.0 && b.int(key!("cd")) <= 0 && (tick + id) % 3 == 0 {
        let r = (core::stat(cx, b, key!("range"), 5.0) * M as f64) as i64 + half;
        let mut foe = combat::find_enemy(cx, b, r, true, false);
        if let Some(mut f) = foe.clone().filter(|f| f.is_unit()) {
            combat::deal_damage(cx, b, &mut f);
            let cd = 1i64.max(round_int(core::stat(cx, b, key!("attack_cooldown"), 2.0) * TPS as f64));
            b.set_int(key!("cd"), cd);
            if needs_g {
                let extra = any_arr(b, key!("garrison")).len() / 2;
                for _ in 0..extra {
                    let gone = match &foe {
                        None => true,
                        Some(f) => f.is_empty() || int_of(&f.get(key!("hp"))) <= 0 || !cx.ents().contains_key(&f.get(key!("id"))),
                    };
                    if gone {
                        let r = (core::stat(cx, b, key!("range"), 5.0) * M as f64) as i64 + half;
                        foe = combat::find_enemy(cx, b, r, true, false);
                        match &foe {
                            Some(f) if f.is_unit() && int_of(&f.get(key!("hp"))) > 0 => {}
                            _ => break,
                        }
                    }
                    let mut f = foe.clone().unwrap();
                    combat::deal_damage(cx, b, &mut f);
                }
            }
        }
    }
    // archers inside shoot too, each with their own bow (villagers in a Village Center don't)
    if atk > 0.0 {
        let tag = bd.get(key!("garrison_tag"));
        let villagers = !tag.is_nil() && tag.stringify() == GString::from("villager");
        let g = any_arr(b, key!("garrison"));
        if !villagers && !g.is_empty() {
            let mut foes: Vec<(i64, Option<Ent>)> = Vec::new();
            for uv in g.iter_shared() {
                let mut u = Ent(uv.to::<VarDictionary>());
                if u.int(key!("cd")) > 0 {
                    u.add_int(key!("cd"), -1);
                    continue;
                }
                let ur = (core::stat(cx, &u, key!("range"), 4.0) * M as f64) as i64 + GARRISON_HEIGHT + half;
                let foe2 = match foes.iter().find(|(r, _)| *r == ur) {
                    Some((_, f)) => f.clone(),
                    None => {
                        let f = combat::find_enemy(cx, b, ur, true, false);
                        foes.push((ur, f.clone()));
                        f
                    }
                };
                let Some(mut foe2) = foe2 else { continue };
                if foe2.is_empty() || !foe2.is_unit() || foe2.int(key!("hp")) <= 0 {
                    continue;
                }
                combat::deal_damage(cx, &mut u, &mut foe2);
                let (fcx, fcy) = core::center_milli(cx, &foe2);
                let s = (fcx - u.x()) - (fcy - u.y());
                if s != 0 {
                    u.set_int(key!("face"), if s > 0 { 1 } else { -1 });
                }
                if foe2.get(key!("tgt")) == u.get(key!("id")) {
                    foe2.set(key!("tgt"), &b.get(key!("id")));
                }
                let cd = 1i64.max(round_int(core::stat(cx, &u, key!("attack_cooldown"), 1.5) * TPS as f64));
                u.set_int(key!("cd"), cd);
                u.set_int(key!("act_tick"), tick);
            }
        }
    }
    if !any_arr(b, key!("queue")).is_empty() {
        work_queue(cx, b);
    }
}

/// `int(v)` of a stored number (int, or a float from the data files)
#[inline]
fn int_of(v: &Variant) -> i64 {
    match v.get_type() {
        VariantType::FLOAT => v.to::<f64>() as i64,
        VariantType::NIL => 0,
        _ => v.to::<i64>(),
    }
}

/// `_work_queue(b)`: training, workshop goods and upgrades: the front of a building's queue.
pub fn work_queue(cx: &mut Ctx, b: &mut Ent) {
    let mut queue = b.get(key!("queue")).to::<AnyArray>();
    let q = Ent(queue.at(0).to::<VarDictionary>());
    let slot = b.owner();
    let k = q.get(key!("k"));
    if k == *key!("u") {
        let qid = q.get(key!("id"));
        let ukey = format!("unit:{}", qid.stringify());
        let need = 1i64.max(round_int(pstat(cx, slot, &ukey, key!("train_time"), 10.0) * TPS as f64));
        if b.int(key!("qprog")) < need {
            b.add_int(key!("qprog"), 1);
            return;
        }
        let upop = pstat(cx, slot, &ukey, key!("pop"), 1.0) as i64;
        let p = cx.player(slot).clone();
        if p.int(key!("pop")) + upop > p.int(key!("pop_cap")) {
            return; // waits for a house
        }
        let spot = cx.call(sn!("_spawn_spot"), &[b.var()]).to::<Vector2i>();
        let uv = cx.call(sn!("spawn_unit"), &[slot.to_variant(), qid, (spot.x as i64).to_variant(), (spot.y as i64).to_variant()]);
        let mut u = Ent(uv.to::<VarDictionary>());
        let what = if core::is_military(cx, &u) { "troops_trained" } else { "villagers_trained" };
        cx.call(sn!("stat_add"), &[slot.to_variant(), GString::from(what).to_variant()]);
        p.add_int(key!("pop"), upop);
        queue.pop_front();
        b.set_int(key!("qprog"), 0);
        let rally = b.get(key!("rally")).to::<Vector2i>();
        if rally.x >= 0 {
            let (rx, ry) = (rally.x as i64, rally.y as i64);
            let on = if core::inb(cx, rx, ry) {
                let occ = cx.get(sn!("occ")).to::<PackedInt32Array>();
                occ.as_slice()[core::idx(cx, rx, ry) as usize] as i64
            } else {
                0
            };
            let tgt = cx.ent(on);
            let gathers = match &tgt {
                Some(t) if !t.is_empty() => {
                    core::udef(cx, &u).float_or(key!("carry"), 0.0) > 0.0
                        && cx.call(sn!("_is_gatherable"), &[u.var(), t.var()]).booleanize()
                }
                _ => false,
            };
            if gathers {
                u.set(key!("st"), key!("gather"));
                u.set(key!("tgt"), &tgt.unwrap().get(key!("id")));
            } else {
                // to the spawn point, each new one a step aside from the last so they gather round the flag
                let ring = cx.call(sn!("_formation"), &[rally.to_variant(), 9i64.to_variant()]).to::<AnyArray>();
                let skip = if ring.len() > 1 && ring.at(0) == rally.to_variant() { 1 } else { 0 };
                let n = (ring.len() - skip) as i64;
                let k = b.int_or(key!("rally_i"), 0);
                b.set_int(key!("rally_i"), k + 1);
                u.set(key!("st"), key!("move"));
                let to = ring.at(skip + (k % n) as usize);
                cx.call(sn!("set_path"), &[u.var(), to]);
            }
        }
    } else if k == *key!("g") {
        let up = core::bdef(cx, b).dict_or_empty(key!("upgrade"));
        let need = 1i64.max(round_int(up.float_or(key!("time"), 10.0) * TPS as f64));
        let qp = b.add_int(key!("qprog"), 1);
        if qp >= need {
            queue.pop_front();
            b.set_int(key!("qprog"), 0);
            let cost = q.get(key!("cost"));
            let cost = if cost.is_nil() { VarDictionary::new().to_variant() } else { cost };
            cx.call(sn!("_add_paid"), &[b.var(), cost]);
            cx.call(sn!("upgrade_to"), &[b.var(), q.get(key!("id"))]);
        }
    } else if k == *key!("p") {
        let qid = q.get(key!("id"));
        let pd = core::bdef(cx, b).dict_or_empty(key!("produces")).dict(&qid).unwrap_or_else(|| Ent(VarDictionary::new()));
        let rate = core::stat(cx, b, key!("work_rate"), 100.0);
        let need = 1i64.max(round_int(pd.float_or(key!("time"), 6.0) * TPS as f64 * 100.0 / rate.max(1.0)));
        let qp = b.add_int(key!("qprog"), 1);
        if qp >= need {
            let amount = pd.int_or(key!("amount"), 10);
            add_res(cx, slot, &qid, amount);
            cx.call(sn!("stat_res"), &[slot.to_variant(), key!("made").clone(), qid, amount.to_variant()]);
            queue.pop_front();
            b.set_int(key!("qprog"), 0);
        }
    } else {
        // (upgrades are instant now; an old queued one just finishes)
        queue.pop_front();
        b.set_int(key!("qprog"), 0);
        cx.call(sn!("_learn"), &[slot.to_variant(), q.get(key!("id")), q.get(key!("cost"))]);
    }
}
