//! scripts/sim/sim_economy.gd in Rust. Class: BdEconomy (GDScript: `_n_economy`, null when not loaded or
//! switched off). What it must reproduce: native/spec/economy.md. Owner: r2_gather.
//!
//! Every function here is the GDScript function of the same name (without the leading `_`), line for
//! line: the same checks in the same order, the same writes in the same order (new keys land at the end
//! of a Dictionary, as in GDScript). Other systems' functions are reached through the Sim (`cx.call`).
use crate::core::{self, bdef, center_milli, dist_to, isqrt, rdef, round_int, stat};
use crate::store::*;
use crate::{key, sn};
use godot::prelude::*;

const FIRE_AVOID: i64 = 30;
const FIRE_AVOID_TILES: i64 = 4;
const RETARGET_RADIUS: i64 = 20;
const GATHER_GIVE_UP: i64 = 30;
const GATHER_SKIP: i64 = 120;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdEconomy {
    base: Base<RefCounted>,
}

/// `{}` from GDScript (ent() of a missing id) -> None.
#[inline]
fn opt(d: VarDictionary) -> Option<Ent> {
    if d.is_empty() {
        None
    } else {
        Some(Ent(d))
    }
}

#[godot_api]
impl BdEconomy {
    #[func]
    fn do_gather(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        do_gather(&mut Ctx::new(sim), &mut Ent(e));
    }
    #[func]
    fn do_return(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        do_return(&mut Ctx::new(sim), &mut Ent(e));
    }
    #[func]
    fn do_build(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        do_build(&mut Ctx::new(sim), &mut Ent(e));
    }
    #[func]
    fn do_craft(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        do_craft(&mut Ctx::new(sim), &mut Ent(e));
    }
    #[func]
    fn update_beasts(&self, sim: Gd<RefCounted>) {
        update_beasts(&mut Ctx::new(sim));
    }
    #[func]
    fn gather_ticks(&self, sim: Gd<RefCounted>, e: VarDictionary, rtype: Variant) -> i64 {
        gather_ticks(&mut Ctx::new(sim), &Ent(e), &rtype)
    }
    #[func]
    fn is_gatherable(&self, sim: Gd<RefCounted>, e: VarDictionary, t: VarDictionary) -> bool {
        is_gatherable(&Ctx::new(sim), &Ent(e), opt(t).as_ref())
    }
    #[func]
    fn has_food_left(&self, sim: Gd<RefCounted>, t: VarDictionary) -> bool {
        has_food_left(&Ctx::new(sim), &Ent(t))
    }
    #[func]
    fn has_room(&self, sim: Gd<RefCounted>, b: VarDictionary, e: VarDictionary) -> bool {
        has_room(&Ctx::new(sim), &Ent(b), &Ent(e))
    }
    #[func]
    fn claim(&self, sim: Gd<RefCounted>, b: VarDictionary, e: VarDictionary) {
        claim(&Ctx::new(sim), &Ent(b), &Ent(e));
    }
    #[func]
    fn rtype(&self, sim: Gd<RefCounted>, t: VarDictionary) -> Variant {
        rtype(&Ctx::new(sim), &Ent(t))
    }
    #[func]
    fn carry_cap(&self, sim: Gd<RefCounted>, e: VarDictionary, t: VarDictionary, rtype: Variant) -> i64 {
        carry_cap(&Ctx::new(sim), &Ent(e), &Ent(t), &rtype)
    }
    #[func]
    fn wound_beast(&self, sim: Gd<RefCounted>, t: VarDictionary, hunter: VarDictionary) {
        wound_beast(&mut Ctx::new(sim), &mut Ent(t), &Ent(hunter));
    }
    #[func]
    fn settle_beast(&self, sim: Gd<RefCounted>, t: VarDictionary) {
        settle_beast(&mut Ctx::new(sim), &mut Ent(t));
    }
    #[func]
    fn job_t(&self, sim: Gd<RefCounted>, e: VarDictionary, fallback: Variant) -> Variant {
        let _ = sim;
        job_t(&Ent(e), &fallback)
    }
    #[func]
    fn gathered_one(&self, sim: Gd<RefCounted>, e: VarDictionary, t: VarDictionary) {
        gathered_one(&mut Ctx::new(sim), &mut Ent(e), &mut Ent(t));
    }
    #[func]
    fn retarget(&self, sim: Gd<RefCounted>, e: VarDictionary, rtype: Variant) -> bool {
        retarget(&mut Ctx::new(sim), &mut Ent(e), &rtype)
    }
    #[func]
    fn give_up_target(&self, sim: Gd<RefCounted>, e: VarDictionary, t: VarDictionary, rtype: Variant) {
        give_up_target(&mut Ctx::new(sim), &mut Ent(e), &Ent(t), &rtype);
    }
    #[func]
    fn skipped(&self, sim: Gd<RefCounted>, e: VarDictionary, t: VarDictionary) -> bool {
        skipped(&Ctx::new(sim), &Ent(e), &Ent(t))
    }
    #[func]
    fn dist_pt(&self, sim: Gd<RefCounted>, from: Vector2i, t: VarDictionary) -> i64 {
        dist_pt(&Ctx::new(sim), from.x as i64, from.y as i64, &Ent(t))
    }
    #[func]
    fn is_site(&self, sim: Gd<RefCounted>, e: VarDictionary, t: VarDictionary) -> bool {
        let _ = sim;
        is_site(&Ent(e), opt(t).as_ref())
    }
    #[func]
    fn next_site(&self, sim: Gd<RefCounted>, e: VarDictionary) -> bool {
        next_site(&Ctx::new(sim), &mut Ent(e))
    }
    #[func]
    fn next_in_job(&self, sim: Gd<RefCounted>, e: VarDictionary) -> bool {
        next_in_job(&mut Ctx::new(sim), &mut Ent(e))
    }
}

// ---------------------------------------------------------------- small helpers

/// `e.get(k, [])` as any Array, typed or not (routes are Array[Vector2i]). Shared with the game.
#[inline]
fn aa(e: &Ent, k: &Variant) -> AnyArray {
    let v = e.get(k);
    if v.is_nil() {
        VarArray::new().upcast_any_array()
    } else {
        v.to::<AnyArray>()
    }
}

#[inline]
fn new_arr() -> Variant {
    VarArray::new().to_variant()
}

#[inline]
fn v2(x: i64, y: i64) -> Variant {
    Vector2i::new(x as i32, y as i32).to_variant()
}

/// `ent(id)` for an id in a Variant (`ent(e["tgt"])`).
#[inline]
fn ent_of(cx: &Ctx, id: &Variant) -> Option<Ent> {
    cx.ent_v(id)
}

/// `if _pf_on: _pf_want.append(e)`
#[inline]
fn pf_want(cx: &Ctx, e: &Ent) {
    if cx.get(sn!("_pf_on")).booleanize() {
        cx.get_arr(sn!("_pf_want")).push(&e.var());
    }
}

#[inline]
fn claims(cx: &Ctx) -> VarDictionary {
    cx.get_dict(sn!("claims"))
}

/// `disaster.has("burning") and disaster["burning"].has(id)`
fn burning_has(cx: &Ctx, id: &Variant) -> bool {
    let d = cx.get_dict(sn!("disaster"));
    match Ent::from_variant(&d.get_or_nil(key!("burning"))) {
        Some(b) => b.has(id),
        None => false,
    }
}

/// `bdef(t).resource` (a field's definition of what it gives), or None.
#[inline]
fn bres(cx: &Ctx, t: &Ent) -> Option<Ent> {
    bdef(cx, t).dict(key!("resource"))
}

fn is_huntable(cx: &Ctx, t: &Ent) -> bool {
    t.is_resource() && rdef(cx, t).flag(key!("huntable"))
}

// ---------------------------------------------------------------- gathering

/// `_gather_ticks(e, rtype)`
pub fn gather_ticks(cx: &mut Ctx, e: &Ent, rtype: &Variant) -> i64 {
    let k = GString::from(&format!("gather_{}", rtype.stringify())).to_variant();
    let a = stat(cx, e, key!("gather_rate"), 1.0);
    let b = stat(cx, e, &k, 1.0);
    let c = cold_mul(cx, e, key!("gather"));
    let rate = a * b * c;
    1i64.max(round_int(TPS as f64 / rate.max(0.05)))
}

fn cold_mul(cx: &mut Ctx, e: &Ent, what: &Variant) -> f64 {
    if cx.on(NAT_SEASONS) { crate::seasons::cold_mul(cx, e, what) } else { cx.call(sn!("cold_mul"), &[e.var(), what.clone()]).to::<f64>() }
}

/// `_is_gatherable(e, t)` (t None = `{}`)
pub fn is_gatherable(cx: &Ctx, e: &Ent, t: Option<&Ent>) -> bool {
    let Some(t) = t else { return false };
    if t.is_resource() {
        return true;
    }
    t.is_building()
        && t.flag(key!("done"))
        && t.get(key!("owner")) == e.get(key!("owner"))
        && has_food_left(cx, t)
        && has_room(cx, t, e)
}

/// `has_food_left(t)`
pub fn has_food_left(cx: &Ctx, t: &Ent) -> bool {
    let Some(r) = bres(cx, t) else { return false };
    r.flag(key!("infinite")) || t.int(key!("amount")) > 0
}

/// `has_room(b, e)`
pub fn has_room(cx: &Ctx, b: &Ent, e: &Ent) -> bool {
    let mw = bdef(cx, b).int_or(key!("max_workers"), 0);
    if mw <= 0 {
        return true;
    }
    let cl = claims(cx);
    let lv = cl.get_or_nil(&b.get(key!("id")));
    let n = if lv.is_nil() { VarArray::new() } else { lv.to::<VarArray>() };
    match n.find(&e.get(key!("id")), None) {
        Some(i) => (i as i64) < mw,
        None => (n.len() as i64) < mw,
    }
}

/// `_claim(b, e)`
pub fn claim(cx: &Ctx, b: &Ent, e: &Ent) {
    if !b.is_building() {
        return;
    }
    let mut cl = claims(cx);
    let bid = b.get(key!("id"));
    if !cl.contains_key(&bid) {
        cl.set(&bid, &new_arr());
    }
    let mut lst = cl.get_or_nil(&bid).to::<VarArray>();
    let eid = e.get(key!("id"));
    if !lst.contains(&eid) {
        lst.push(&eid);
    }
}

/// `_rtype(t)`: a String Variant
pub fn rtype(cx: &Ctx, t: &Ent) -> Variant {
    if t.is_resource() {
        return t.get(key!("rtype"));
    }
    let r = bres(cx, t).expect("_rtype: a building with no resource");
    let v = r.get(key!("type"));
    if v.is_nil() {
        return key!("food").clone();
    }
    if v.get_type() == VariantType::STRING {
        v
    } else {
        v.stringify().to_variant()
    }
}

/// `_do_gather(e)`
pub fn do_gather(cx: &mut Ctx, e: &mut Ent) {
    let tick = cx.tick();
    // the tree being worked (or walked to) has caught fire
    let tgt = e.get(key!("tgt"));
    if burning_has(cx, &tgt) && cx.ents().contains_key(&tgt) {
        let ft = cx.ent_v(&tgt).unwrap();
        e.set_int(key!("timer"), 0);
        let mut fa = VarArray::new();
        fa.push(&ft.get(key!("tx")));
        fa.push(&ft.get(key!("ty")));
        fa.push(&(tick + FIRE_AVOID * TPS).to_variant());
        e.set(key!("fire_at"), &fa.to_variant());
        let rt = rtype(cx, &ft);
        give_up_target(cx, e, &ft, &rt);
        if e.is(key!("st"), key!("idle")) {
            let (tx, ty) = core::tile_of(e);
            let (fx, fy) = (ft.int(key!("tx")), ft.int(key!("ty")));
            let (mut ax, mut ay) = (tx - fx, ty - fy);
            if ax == 0 && ay == 0 {
                ax = 1;
                ay = 0;
            }
            let n = ax.abs().max(ay.abs());
            e.set(key!("st"), key!("move"));
            let (tx2, ty2) = core::tile_of(e);
            cx.call(sn!("set_path"), &[e.var(), v2(tx2 + ax * 6 / n, ty2 + ay * 6 / n)]);
        }
        return;
    }
    // (read once: this runs for every gatherer every tick)
    let timer = e.int(key!("timer"));
    let path = aa(e, key!("path"));
    let mut going_on = false;
    if timer == 0 {
        let pi = e.int(key!("pi"));
        if pi > 0 && (pi as usize) < path.len() && cx.ents().contains_key(&tgt) {
            crate::step::sys_step_move(cx, e);
            return;
        }
        going_on = e.int_or(key!("cont"), 0).to_variant() == tgt && e.int_or(key!("cont_t"), -9) == tick - 1;
    }
    if path.is_empty() && (timer > 0 || going_on) {
        if let Some(mut w) = cx.ent_v(&tgt) {
            if w.int_or(key!("dz"), 0) > tick {
                e.set_int(key!("act_tick"), tick);
                return;
            }
            if !w.flag(key!("alive")) {
                let gt = e.int_or(key!("gt"), 10);
                if timer + 1 < gt || going_on || !e.get(key!("rt")).is_nil() {
                    let timer = timer + 1;
                    e.set_int(key!("timer"), timer);
                    e.set_int(key!("act_tick"), tick);
                    if timer < gt {
                        return;
                    }
                    gathered_one(cx, e, &mut w);
                    return;
                }
            }
        }
    }
    let t = ent_of(cx, &e.get(key!("tgt")));
    if !is_gatherable(cx, e, t.as_ref()) {
        let jt = job_t(e, key!("food"));
        if !retarget(cx, e, &jt) {
            if e.int(key!("carry_n")) > 0 {
                e.set(key!("st"), key!("return"));
            } else {
                e.set(key!("st"), key!("idle"));
            }
            e.set(key!("path"), &new_arr());
        }
        pf_want(cx, e);
        return;
    }
    let mut t = t.unwrap();
    claim(cx, &t, e);
    let rt = rtype(cx, &t);
    e.set(key!("gather_t"), &rt);
    let mut cap = carry_cap(cx, e, &t, &rt);
    if t.is_building() {
        if let Some(r) = bres(cx, &t) {
            if r.has(key!("carry")) {
                cap = cap.min(r.int_or(key!("carry"), 0)); // a farmer brings in a smaller load
            }
        }
    }
    let carry_n = e.int(key!("carry_n"));
    if (carry_n > 0 && e.get(key!("carry_t")) != rt) || carry_n >= cap {
        e.set(key!("st"), key!("return"));
        e.set(key!("path"), &new_arr());
        pf_want(cx, e);
        return;
    }
    // a live animal is hunted from a distance first, then butchered up close
    let hunting = t.is_resource() && t.flag(key!("alive"));
    let working = e.int(key!("timer")) > 0 && aa(e, key!("path")).is_empty() && !hunting;
    if !working && dist_to(cx, e, &t) > (if hunting { HUNT_RANGE } else { REACH }) {
        let tg = e.get(key!("tgt"));
        if e.int_or(key!("gw"), 0) != tg.to::<i64>() {
            e.set(key!("gw"), &tg);
            e.set_int(key!("gw_n"), 0);
        }
        let pi = e.int(key!("pi"));
        if pi >= aa(e, key!("path")).len() as i64 || pi == 0 {
            let n = e.int_or(key!("gw_n"), 0) + 1;
            e.set_int(key!("gw_n"), n);
            if n >= GATHER_GIVE_UP * TPS {
                give_up_target(cx, e, &t, &rt);
                return;
            }
        }
        crate::step::sys_move_near(cx, e, &t);
        return;
    }
    e.set_int(key!("gw_n"), 0);
    e.set(key!("path"), &new_arr());
    e.set_int(key!("act_tick"), tick);
    let (tcx, tcy) = center_milli(cx, &t);
    e.set_int(key!("wx"), tcx);
    e.set_int(key!("wy"), tcy);
    if t.is_building() {
        e.set(key!("field"), &t.get(key!("id")));
    }
    let f = (tcx - e.x()) - (tcy - e.y());
    if f != 0 {
        e.set_int(key!("face"), if f > 0 { 1 } else { -1 });
    }
    if t.int_or(key!("dz"), 0) > tick {
        return; // a flooded field, or locusts on it
    }
    if e.int(key!("timer")) == 0 {
        let gt = gather_ticks(cx, e, &rt);
        e.set_int(key!("gt"), gt);
        if t.is_building() {
            let fr = stat(cx, &t, key!("farm_rate"), 1.0);
            let soil = if t.has(key!("soil")) {
                let s = t.int(key!("soil"));
                cx.call(sn!("soil_mul"), &[s.to_variant()]).to::<f64>()
            } else {
                1.0
            };
            let rate = bres(cx, &t).unwrap().float_or(key!("rate"), 1.0);
            let mul = fr * soil * rate;
            let g = e.int(key!("gt"));
            e.set_int(key!("gt"), 1i64.max(round_int(g as f64 / mul.max(0.05))));
        }
    }
    let timer = e.add_int(key!("timer"), 1);
    if hunting {
        if timer >= TPS * 2 {
            e.set_int(key!("timer"), 0);
            let (cxx, cyy) = center_milli(cx, &t);
            let mut shot = VarArray::new();
            shot.push(&v2(e.x(), e.y()));
            shot.push(&v2(cxx, cyy));
            shot.push(&tick.to_variant());
            cx.get_arr(sn!("shots")).push(&shot.to_variant());
            wound_beast(cx, &mut t, e);
        }
        return;
    }
    // what this load is (so the next items can skip all the checks above)
    e.set(key!("rt"), &rt);
    e.set_int(key!("cap"), cap);
    if e.int(key!("timer")) >= e.int_or(key!("gt"), 10) {
        gathered_one(cx, e, &mut t);
    }
}

/// `carry_cap(e, t, rtype)`
pub fn carry_cap(cx: &Ctx, e: &Ent, t: &Ent, rtype: &Variant) -> i64 {
    let w = cx.game().dict_or_empty(key!("carry_weights"));
    let cap10 = round_int(stat(cx, e, key!("carry"), 20.0) * 10.0);
    let mut piece = round_int(w.float_or(rtype, 1.0) * 10.0);
    if t.is_resource() && cx_resources_flag(cx, t, key!("huntable")) {
        piece += round_int(w.float_or(key!("hide"), 0.0) * 10.0);
    }
    1i64.max(cap10 / 1i64.max(piece))
}

/// `D["resources"].get(t["type"], {}).get(k, false)` as a condition
#[inline]
fn cx_resources_flag(cx: &Ctx, t: &Ent, k: &Variant) -> bool {
    rdef(cx, t).flag(k)
}

/// `_wound_beast(t, hunter)`
pub fn wound_beast(cx: &mut Ctx, t: &mut Ent, hunter: &Ent) {
    let tick = cx.tick();
    let hp = t.add_int(key!("hp"), -1);
    t.set_int(key!("hurt"), tick);
    if hp > 0 {
        let ag = rdef(cx, t).dict_or_empty(key!("aggressive"));
        if ag.is_empty() {
            return;
        }
        if !t.has(key!("ax")) {
            let (x, y) = center_milli(cx, t);
            t.set_int(key!("ax"), x);
            t.set_int(key!("ay"), y);
        }
        t.set(key!("angry"), &hunter.get(key!("id")));
        t.set_int(key!("calm_at"), tick + (ag.float_or(key!("calm"), 6.0) * TPS as f64) as i64);
        let mut beasts = cx.get_arr(sn!("_beasts"));
        let id = t.get(key!("id"));
        if !beasts.contains(&id) {
            beasts.push(&id);
        }
        return;
    }
    t.set_bool(key!("alive"), false);
    settle_beast(cx, t);
}

/// `_update_beasts()`
pub fn update_beasts(cx: &mut Ctx) {
    let tick = cx.tick();
    let n = cx.n();
    let mut beasts = cx.get_arr(sn!("_beasts"));
    let ids = beasts.duplicate_shallow();
    for id in ids.iter_shared() {
        let b = cx.ent_v(&id);
        let mut b = match b {
            Some(b) if b.flag(key!("alive")) && b.has(key!("ax")) => b,
            _ => {
                beasts.erase(&id);
                continue;
            }
        };
        let ag = Ent(
            cx.data()
                .get_or_nil(key!("resources"))
                .to::<VarDictionary>()
                .get_or_nil(&b.get(key!("type")))
                .to::<VarDictionary>(),
        )
        .dict_or_empty(key!("aggressive"));
        let hx = b.int(key!("tx")) * M + M / 2;
        let hy = b.int(key!("ty")) * M + M / 2;
        let foe = cx.ent(b.int_or(key!("angry"), 0));
        let leash = ag.int_or(key!("leash"), 8) * M;
        let chasing = match &foe {
            Some(f) => {
                f.is_unit()
                    && f.int(key!("hp")) > 0
                    && tick < b.int_or(key!("calm_at"), 0)
                    && dist_pt(cx, hx, hy, f) <= leash
            }
            None => false,
        };
        let (gx, gy) = if chasing {
            let f = foe.as_ref().unwrap();
            (f.x(), f.y())
        } else {
            (hx, hy)
        };
        let dx = gx - b.int(key!("ax"));
        let dy = gy - b.int(key!("ay"));
        let d = isqrt(dx * dx + dy * dy);
        let reach = if chasing { 560 } else { 0 };
        if d > reach + (if chasing { 40 } else { 0 }) {
            let mut spd = (ag.float_or(key!("speed"), 1.6) * M as f64 / TPS as f64) as i64;
            if !chasing {
                spd = spd * 2 / 3; // trots back
            }
            let s = spd.min(d - reach);
            let nx = b.int(key!("ax")) + dx * s / d;
            let ny = b.int(key!("ay")) + dy * s / d;
            let ok = !chasing || {
                let (tx, ty) = (nx / M, ny / M);
                core::inb(cx, tx, ty) && {
                    let terrain = cx.get(sn!("terrain")).to::<PackedByteArray>();
                    terrain.as_slice()[(ty * n + tx) as usize] != 3
                }
            };
            if ok {
                b.set_int(key!("ax"), nx);
                b.set_int(key!("ay"), ny);
            }
            if dx - dy != 0 {
                b.set_int(key!("face"), if dx - dy > 0 { 1 } else { -1 });
            }
            if !chasing && d - s <= 2 {
                b.erase(key!("ax"));
                b.erase(key!("ay"));
                b.erase(key!("angry"));
                b.erase(key!("calm_at"));
                beasts.erase(&id);
            }
        } else if !chasing {
            b.erase(key!("ax"));
            b.erase(key!("ay"));
            b.erase(key!("angry"));
            b.erase(key!("calm_at"));
            beasts.erase(&id);
        } else if tick >= b.int_or(key!("gore_at"), 0) {
            b.set_int(key!("gore_at"), tick + (ag.float_or(key!("rate"), 1.5) * TPS as f64) as i64);
            b.set_int(key!("gored"), tick);
            let mut f = foe.unwrap();
            f.add_int(key!("hp"), -ag.int_or(key!("damage"), 3));
            f.set_int(key!("hurt"), tick);
            if f.int(key!("hp")) <= 0 {
                let mut dying = cx.get_dict(sn!("dying"));
                let fid = f.get(key!("id"));
                if !dying.contains_key(&fid) {
                    dying.set(&fid, &true.to_variant());
                }
            }
        }
    }
}

/// `_settle_beast(t)`
pub fn settle_beast(cx: &mut Ctx, t: &mut Ent) {
    cx.get_arr(sn!("_beasts")).erase(&t.get(key!("id")));
    if !t.has(key!("ax")) {
        return;
    }
    let (ntx, nty) = (t.int(key!("ax")) / M, t.int(key!("ay")) / M);
    t.erase(key!("ax"));
    t.erase(key!("ay"));
    t.erase(key!("angry"));
    let (ox, oy) = (t.int(key!("tx")), t.int(key!("ty")));
    if (ntx == ox && nty == oy) || !core::inb(cx, ntx, nty) {
        return;
    }
    let i = core::idx(cx, ntx, nty) as usize;
    let terrain = cx.get(sn!("terrain")).to::<PackedByteArray>();
    let occ = cx.get(sn!("occ")).to::<PackedInt32Array>();
    if terrain.as_slice()[i] == 3 || occ.as_slice()[i] != 0 {
        return;
    }
    let tv = t.var();
    cx.call(sn!("_index_remove"), &[tv.clone()]);
    cx.call(sn!("_occupy"), &[ox.to_variant(), oy.to_variant(), 1.to_variant(), 0.to_variant()]);
    t.set_int(key!("tx"), ntx);
    t.set_int(key!("ty"), nty);
    cx.call(sn!("_occupy"), &[ntx.to_variant(), nty.to_variant(), 1.to_variant(), t.get(key!("id"))]);
    cx.call(sn!("_index_add"), &[tv]);
    cx.call(sn!("_nudge_units"), &[ntx.to_variant(), nty.to_variant(), 1.to_variant()]);
}

/// `_job_t(e, fallback)`
pub fn job_t(e: &Ent, fallback: &Variant) -> Variant {
    let g = e.get(key!("gather_t"));
    if !g.is_nil() {
        let s = if g.get_type() == VariantType::STRING { g } else { g.stringify().to_variant() };
        if s != *key!("") {
            return s;
        }
    }
    let ct = e.get(key!("carry_t"));
    if ct != *key!("") {
        ct
    } else {
        fallback.clone()
    }
}

/// `_gathered_one(e, t)`
pub fn gathered_one(cx: &mut Ctx, e: &mut Ent, t: &mut Ent) {
    let tick = cx.tick();
    e.set_int(key!("timer"), 0);
    let rt = e.get(key!("rt"));
    let ct = if rt.is_nil() {
        key!("food").clone()
    } else if rt.get_type() == VariantType::STRING {
        rt
    } else {
        rt.stringify().to_variant()
    };
    e.set(key!("carry_t"), &ct);
    let cn = e.add_int(key!("carry_n"), 1);
    if is_huntable(cx, t) {
        let h = e.int_or(key!("hides"), 0) + 1;
        e.set_int(key!("hides"), h); // meat from a hunt: its hide comes home too
    }
    if cn >= e.int_or(key!("cap"), 10) {
        e.set_int(key!("cont"), 0);
        e.set(key!("st"), key!("return"));
        e.set(key!("path"), &new_arr());
        pf_want(cx, e);
    } else {
        e.set(key!("cont"), &t.get(key!("id")));
        e.set_int(key!("cont_t"), tick);
    }
    // permanent farms never run down
    if t.is_building() && bres(cx, t).map_or(false, |r| r.flag(key!("infinite"))) {
        return;
    }
    let left = t.add_int(key!("amount"), -1);
    if left <= 0 {
        if t.is_building() {
            cx.call(
                sn!("emit_event"),
                &[t.get(key!("owner")), GString::from("A farm ran out of food.").to_variant()],
            );
        }
        e.set_int(key!("cont"), 0);
        cx.call(sn!("kill"), &[t.var()]);
    }
}

/// `nearest_resource(from, rtype, R)` or, when e has given up on some, the same skipping those.
fn nearest(cx: &mut Ctx, fx: i64, fy: i64, rtype: &Variant, e: &Ent, skips: bool) -> Option<Ent> {
    let r = if skips {
        cx.call(sn!("_nearest_unskipped"), &[v2(fx, fy), rtype.clone(), RETARGET_RADIUS.to_variant(), e.var()])
    } else {
        cx.call(sn!("nearest_resource"), &[v2(fx, fy), rtype.clone(), RETARGET_RADIUS.to_variant()])
    };
    opt(r.to::<VarDictionary>())
}

fn take(cx: &Ctx, e: &mut Ent, t: &Ent) {
    e.set(key!("tgt"), &t.get(key!("id")));
    e.set(key!("path"), &new_arr());
    claim(cx, t, e);
}

/// `_retarget(e, rtype)`
pub fn retarget(cx: &mut Ctx, e: &mut Ent, rtype: &Variant) -> bool {
    // a farmer goes back to their own field whenever there's room on it
    let fid = e.int_or(key!("field"), 0);
    let field = cx.ent(fid);
    let skips = !aa(e, key!("gskip")).is_empty();
    if let Some(f) = &field {
        if rtype_eq(cx, f, rtype) && is_gatherable(cx, e, Some(f)) && !(skips && skipped(cx, e, f)) {
            take(cx, e, f);
            return true;
        }
    }
    let (ex, ey) = (e.x(), e.y());
    if fid == 0 {
        let nd = cx
            .call(
                sn!("resource_near_dropoff"),
                &[e.get(key!("owner")), rtype.clone(), v2(ex, ey), RETARGET_RADIUS.to_variant()],
            )
            .to::<VarDictionary>();
        if let Some(nd) = opt(nd) {
            if dist_pt(cx, ex, ey, &nd) <= RETARGET_RADIUS * M && !(skips && skipped(cx, e, &nd)) {
                take(cx, e, &nd);
                return true;
            }
        }
    }
    let mut origins: Vec<(i64, i64)> = Vec::with_capacity(2);
    if e.has(key!("wx")) {
        origins.push((e.int_or(key!("wx"), 0), e.int_or(key!("wy"), 0)));
    }
    origins.push((ex, ey));
    let mut best: Option<Ent> = None;
    for (fx, fy) in origins {
        best = nearest(cx, fx, fy, rtype, e, skips);
        let mut best_d = match &best {
            Some(b) => dist_pt(cx, fx, fy, b),
            None => RETARGET_RADIUS * M,
        };
        let fields = cx.call(sn!("fields_of"), &[e.get(key!("owner"))]).to::<AnyArray>();
        for tv in fields.iter_shared() {
            let t = Ent(tv.to::<VarDictionary>());
            if !rtype_eq(cx, &t, rtype) {
                continue;
            }
            let d = dist_pt(cx, fx, fy, &t);
            if d < best_d && is_gatherable(cx, e, Some(&t)) && !(skips && skipped(cx, e, &t)) {
                best_d = d;
                best = Some(t);
            }
        }
        if best.is_some() {
            break;
        }
    }
    match best {
        None => false,
        Some(b) => {
            take(cx, e, &b);
            true
        }
    }
}

#[inline]
fn rtype_eq(cx: &Ctx, t: &Ent, rt: &Variant) -> bool {
    rtype(cx, t) == *rt
}

/// `_give_up_target(e, t, rtype)`
pub fn give_up_target(cx: &mut Ctx, e: &mut Ent, t: &Ent, rtype: &Variant) {
    let tick = cx.tick();
    let mut keep = VarArray::new();
    let old = aa(e, key!("gskip"));
    let n = old.len() as i64;
    let mut i = 0i64;
    while i < n - 1 {
        let until = old.at((i + 1) as usize);
        if variant_int(&until) > tick && keep.len() < 14 {
            keep.push(&variant_int(&old.at(i as usize)).to_variant());
            keep.push(&variant_int(&until).to_variant());
        }
        i += 2;
    }
    keep.push(&variant_int(&t.get(key!("id"))).to_variant());
    keep.push(&(tick + GATHER_SKIP * TPS).to_variant());
    e.set(key!("gskip"), &keep.to_variant());
    e.set_int(key!("gw_n"), 0);
    let tid = t.get(key!("id"));
    if t.is_building() {
        let cl = claims(cx);
        if cl.contains_key(&tid) {
            cl.get_or_nil(&tid).to::<VarArray>().erase(&e.get(key!("id")));
        }
    }
    if e.int_or(key!("field"), 0) == variant_int(&tid) {
        e.set_int(key!("field"), 0);
    }
    if !retarget(cx, e, rtype) {
        if e.int(key!("carry_n")) > 0 {
            e.set(key!("st"), key!("return"));
        } else {
            e.set(key!("st"), key!("idle"));
        }
        e.set(key!("path"), &new_arr());
    }
}

/// GDScript's `int(v)` for an int or float Variant.
#[inline]
fn variant_int(v: &Variant) -> i64 {
    match v.get_type() {
        VariantType::FLOAT => v.to::<f64>() as i64,
        VariantType::BOOL => v.to::<bool>() as i64,
        _ => v.to::<i64>(),
    }
}

/// `_skipped(e, t)`
pub fn skipped(cx: &Ctx, e: &Ent, t: &Ent) -> bool {
    let tick = cx.tick();
    let tid = t.get(key!("id"));
    if burning_has(cx, &tid) {
        return true; // (a tree on fire)
    }
    let fa = aa(e, key!("fire_at"));
    if fa.len() == 3
        && variant_int(&fa.at(2)) > tick
        && t.is_resource()
        && (t.int(key!("tx")) - variant_int(&fa.at(0))).abs() <= FIRE_AVOID_TILES
        && (t.int(key!("ty")) - variant_int(&fa.at(1))).abs() <= FIRE_AVOID_TILES
    {
        return true;
    }
    let sk = aa(e, key!("gskip"));
    let n = sk.len() as i64;
    let id = variant_int(&tid);
    let mut i = 0i64;
    while i < n - 1 {
        if variant_int(&sk.at(i as usize)) == id && variant_int(&sk.at((i + 1) as usize)) > tick {
            return true;
        }
        i += 2;
    }
    false
}

/// `_dist_pt(from, t)`
pub fn dist_pt(cx: &Ctx, fx: i64, fy: i64, t: &Ent) -> i64 {
    let (x, y) = center_milli(cx, t);
    isqrt((x - fx) * (x - fx) + (y - fy) * (y - fy))
}

// ---------------------------------------------------------------- carrying home

/// `_do_return(e)`
pub fn do_return(cx: &mut Ctx, e: &mut Ent) {
    let tick = cx.tick();
    let carry_n = e.int(key!("carry_n"));
    // carrying it home along a planned route: just walk
    let pi = e.int(key!("pi"));
    if carry_n > 0 && pi < aa(e, key!("path")).len() as i64 && pi > 0 && cx.ents().contains_key(&e.int_or(key!("drop"), 0).to_variant()) {
        crate::step::sys_step_move(cx, e);
        return;
    }
    if carry_n <= 0 {
        let t = ent_of(cx, &e.get(key!("tgt")));
        if is_gatherable(cx, e, t.as_ref()) {
            e.set(key!("st"), key!("gather"));
        } else {
            e.set(key!("st"), key!("idle"));
        }
        return;
    }
    let id = e.id();
    let carry_t = e.get(key!("carry_t"));
    // re-pick the nearest drop-off only now and then (or when the old one is gone)
    let dv = e.get(key!("drop"));
    let mut drop = if dv.is_nil() { cx.ent(0) } else { cx.ent_v(&dv) };
    let repick = match &drop {
        None => true,
        Some(d) => {
            !d.flag(key!("done")) || (tick + id) % 20 == 0 || !aa(&bdef(cx, d), key!("dropoff")).contains(&carry_t)
        }
    };
    if repick {
        // nowhere to go yet: only look again every second
        if e.flag(key!("waiting")) && (tick + id) % TPS != 0 {
            return;
        }
        drop = None;
        let mut bd = 1i64 << 60;
        let list = cx.call(sn!("dropoffs_for"), &[e.get(key!("owner")), carry_t.clone()]).to::<AnyArray>();
        for bv in list.iter_shared() {
            let b = Ent(bv.to::<VarDictionary>());
            let d = dist_to(cx, e, &b);
            if d < bd {
                bd = d;
                drop = Some(b);
            }
        }
        match &drop {
            Some(d) => e.set(key!("drop"), &d.get(key!("id"))),
            None => e.set_int(key!("drop"), 0),
        }
    }
    let Some(drop) = drop else {
        // keep the load and wait for a drop-off to be finished
        e.set(key!("path"), &new_arr());
        if !e.flag(key!("waiting")) {
            e.set_bool(key!("waiting"), true);
            let mut p = cx.player(e.owner());
            if tick - p.int_or(key!("warned_drop"), -1000) > 30 * TPS {
                p.set_int(key!("warned_drop"), tick);
                let msg = format!("Villagers have nowhere to drop off {}. Build a Village Center!", carry_t.stringify());
                cx.call(sn!("emit_event"), &[e.get(key!("owner")), GString::from(&msg).to_variant()]);
            }
        }
        return;
    };
    let best_d = dist_to(cx, e, &drop);
    e.set_bool(key!("waiting"), false);
    if best_d > REACH {
        crate::step::sys_move_near(cx, e, &drop);
        return;
    }
    let owner = e.get(key!("owner"));
    let p = cx.player(e.owner()).clone();
    let mut res = p.dict(key!("res")).expect("player res");
    add_res(&mut res, &carry_t, carry_n);
    cx.call(sn!("stat_res"), &[owner.clone(), key!("gathered").clone(), carry_t.clone(), carry_n.to_variant()]);
    if carry_t == *key!("food") {
        p.add_int(key!("food_in"), carry_n);
        // hides from hunted animals come back as leather
        let hides = e.int_or(key!("hides"), 0);
        if hides > 0 {
            let per = cx.game().int_or(key!("leather_per_food"), 3);
            let n = (hides + per - 1) / per;
            add_res(&mut res, key!("leather"), n);
            cx.call(sn!("stat_res"), &[owner.clone(), key!("made").clone(), key!("leather").clone(), n.to_variant()]);
        }
    }
    e.set_int(key!("carry_n"), 0);
    e.set_int(key!("hides"), 0);
    e.set(key!("path"), &new_arr());
    let t = ent_of(cx, &e.get(key!("tgt")));
    if is_gatherable(cx, e, t.as_ref()) || retarget(cx, e, &carry_t) {
        e.set(key!("st"), key!("gather"));
        pf_want(cx, e);
    } else {
        e.set(key!("st"), key!("idle"));
        e.erase(key!("wx"));
    }
}

/// `res[k] = res.get(k, 0) + n` (keeping a float a float, as GDScript would)
fn add_res(res: &mut Ent, k: &Variant, n: i64) {
    let v = res.get(k);
    match v.get_type() {
        VariantType::NIL => res.set_int(k, n),
        VariantType::FLOAT => res.set(k, &(v.to::<f64>() + n as f64).to_variant()),
        _ => res.set_int(k, v.to::<i64>() + n),
    }
}

// ---------------------------------------------------------------- building sites and workshops

/// `_is_site(e, t)`
pub fn is_site(e: &Ent, t: Option<&Ent>) -> bool {
    match t {
        Some(t) => t.is_building() && t.get(key!("owner")) == e.get(key!("owner")) && !t.flag(key!("done")),
        None => false,
    }
}

/// `_next_site(e)`
pub fn next_site(cx: &Ctx, e: &mut Ent) -> bool {
    let mut q = aa(e, key!("bq"));
    while !q.is_empty() {
        let v = q.pop_front().unwrap();
        let nxt = cx.ent(variant_int(&v));
        if is_site(e, nxt.as_ref()) {
            e.set(key!("tgt"), &nxt.unwrap().get(key!("id")));
            e.set(key!("path"), &new_arr());
            return true;
        }
    }
    false
}

/// `_next_in_job(e)`
pub fn next_in_job(cx: &mut Ctx, e: &mut Ent) -> bool {
    let job = e.int_or(key!("bjob"), 0);
    if job == 0 {
        return false;
    }
    let mut best: Option<Ent> = None;
    let mut bd = 1i64 << 62;
    let ids = cx.call(sn!("buildings_of"), &[e.get(key!("owner"))]).to::<AnyArray>();
    let (ex, ey) = (e.x(), e.y());
    for id in ids.iter_shared() {
        let b = cx.ent_v(&id).expect("buildings_of: a building not in ents");
        if b.int_or(key!("job"), 0) != job || !is_site(e, Some(&b)) {
            continue;
        }
        let (cx_, cy_) = center_milli(cx, &b);
        let d = (cx_ - ex) * (cx_ - ex) + (cy_ - ey) * (cy_ - ey);
        if d < bd {
            bd = d;
            best = Some(b);
        }
    }
    match best {
        None => {
            e.set_int(key!("bjob"), 0);
            false
        }
        Some(b) => {
            e.set(key!("tgt"), &b.get(key!("id")));
            e.set(key!("path"), &new_arr());
            true
        }
    }
}

/// `_do_build(e)`
pub fn do_build(cx: &mut Ctx, e: &mut Ent) {
    let tick = cx.tick();
    let t = ent_of(cx, &e.get(key!("tgt")));
    if !is_site(e, t.as_ref()) && (next_site(cx, e) || next_in_job(cx, e)) {
        return;
    }
    if is_site(e, t.as_ref()) {
        e.set_int(key!("bjob"), t.as_ref().unwrap().int_or(key!("job"), 0));
    }
    let mut t = match t {
        Some(t) if t.is_building() && t.get(key!("owner")) == e.get(key!("owner")) => t,
        _ => {
            e.set(key!("st"), key!("idle"));
            return;
        }
    };
    if t.flag(key!("done")) {
        if bdef(cx, &t).has(key!("resource")) && is_gatherable(cx, e, Some(&t)) {
            e.set(key!("st"), key!("gather"));
            e.set_int(key!("timer"), 0);
        } else if bdef(cx, &t).has(key!("dropoff")) {
            e.set(key!("st"), key!("idle"));
            if retarget(cx, e, key!("wood")) {
                e.set(key!("st"), key!("gather"));
            }
        } else {
            e.set(key!("st"), key!("idle"));
        }
        e.set(key!("path"), &new_arr());
        return;
    }
    if dist_to(cx, e, &t) > REACH {
        crate::step::sys_move_near(cx, e, &t);
        return;
    }
    e.set(key!("path"), &new_arr());
    e.set_int(key!("act_tick"), tick);
    let tid = t.int(key!("id"));
    if e.int_or(key!("bsite"), 0) != tid || tick >= e.int_or(key!("brefresh"), 0) {
        e.set_int(key!("bsite"), tid);
        e.set_int(key!("brefresh"), tick + 20);
        let br = stat(cx, e, key!("build_rate"), 1.0);
        let cm = cold_mul(cx, e, key!("build"));
        e.set_int(key!("badd"), 1i64.max(round_int(1000.0 * br * cm)));
        let bt = stat(cx, &t, key!("build_time"), 20.0);
        e.set_int(key!("btotal"), 1i64.max(round_int(bt * TPS as f64 * 1000.0)));
        e.set_int(key!("bmhp"), core::max_hp(cx, &t));
    }
    let add = e.int(key!("badd"));
    let total = e.int(key!("btotal"));
    let mhp = e.int(key!("bmhp"));
    let prog = t.add_int(key!("prog"), add);
    let hp = mhp.min(t.int(key!("hp")) + 1i64.max(mhp * add / total));
    t.set_int(key!("hp"), hp);
    // a two-piece gate goes up as one
    if t.has(key!("pair")) {
        if let Some(mut mate) = cx.ent(t.int_or(key!("pair"), 0)) {
            if !mate.flag(key!("done")) {
                mate.set(key!("prog"), &t.get(key!("prog")));
                mate.set(key!("hp"), &t.get(key!("hp")));
            }
        }
    }
    if prog >= total {
        cx.call(sn!("_on_complete"), &[t.var()]);
    }
}

/// `_do_craft(e)`
pub fn do_craft(cx: &mut Ctx, e: &mut Ent) {
    let tick = cx.tick();
    let t = ent_of(cx, &e.get(key!("tgt")));
    let mut t = match t {
        Some(t)
            if t.is_building()
                && t.get(key!("owner")) == e.get(key!("owner"))
                && t.flag(key!("done"))
                && bdef(cx, &t).has(key!("crafts")) =>
        {
            t
        }
        _ => {
            e.set(key!("st"), key!("idle"));
            return;
        }
    };
    if !has_room(cx, &t, e) {
        e.set(key!("st"), key!("idle"));
        return;
    }
    if dist_to(cx, e, &t) > REACH {
        crate::step::sys_move_near(cx, e, &t);
        return;
    }
    e.set(key!("path"), &new_arr());
    let crafts = bdef(cx, &t).dict(key!("crafts")).unwrap();
    let what_v = crafts.0.keys_array().at(0);
    let what = what_v.stringify().to_variant();
    let cd = Ent(crafts.get(&what_v).to::<VarDictionary>());
    let owner = e.get(key!("owner"));
    if !t.flag(key!("cbatch")) {
        let cost = cd.get(key!("cost"));
        let cost = if cost.is_nil() { VarDictionary::new().to_variant() } else { cost };
        if !cx.call(sn!("can_afford"), &[owner.clone(), cost.clone()]).booleanize() {
            t.set_bool(key!("cwait"), true);
            return;
        }
        cx.call(sn!("pay"), &[owner.clone(), cost]);
        t.set_bool(key!("cbatch"), true);
        t.set_int(key!("cprog"), 0);
        t.set_bool(key!("cwait"), false);
    }
    e.set_int(key!("act_tick"), tick);
    t.set_int(key!("ctick"), tick);
    let cp = t.int_or(key!("cprog"), 0) + 1;
    t.set_int(key!("cprog"), cp);
    if cp >= round_int(cd.float_or(key!("time"), 6.0) * TPS as f64) {
        let amount = cd.int_or(key!("amount"), 10);
        let p = cx.player(e.owner());
        let mut res = p.dict(key!("res")).expect("player res");
        let have = res.int_or(&what, 0);
        res.set_int(&what, have + amount);
        cx.call(sn!("stat_res"), &[owner, key!("made").clone(), what, amount.to_variant()]);
        t.set_bool(key!("cbatch"), false);
        t.set_int(key!("cprog"), 0);
    }
}
