//! scripts/sim/sim_combat.gd in Rust. Class: BdCombat (GDScript: `_n_combat`, null when not loaded or switched off).
//! What it must reproduce: native/spec/combat.md. Ported: _find_enemy_in, _close_enemy_unit, _deal_damage
//! (+ _enslave), _do_attack (+ _next_target, _back_to_post, _step_back, _wall_in_way, _back_to_work).
//! Left in GDScript (rare: once per unit going in or out): garrisons, retiring, eject, _die_inside.
use crate::core::{self, isqrt, round_int};
use crate::store::*;
use crate::{key, sn};
use godot::prelude::*;

pub const SPREAD: i64 = 1300;
pub const ARMS_RADIUS: i64 = 14;
pub const AGGRO_RADIUS: i64 = 40;
pub const GUARD_RADIUS: i64 = 8;
pub const GUARD_LEASH: i64 = 13;
pub const FINE_DRIFT: i64 = 350;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdCombat {
    base: Base<RefCounted>,
}

#[godot_api]
impl BdCombat {
    #[func]
    fn find_enemy(&self, sim: Gd<RefCounted>, e: VarDictionary, radius: i64, units_first: bool, spread: bool) -> VarDictionary {
        let cx = Ctx::new(sim);
        find_enemy(&cx, &Ent(e), radius, units_first, spread).map(|t| t.0).unwrap_or_default()
    }

    #[func]
    fn close_enemy_unit(&self, sim: Gd<RefCounted>, e: VarDictionary, radius: i64) -> VarDictionary {
        let mut cx = Ctx::new(sim);
        close_enemy_unit(&mut cx, &Ent(e), radius).map(|t| t.0).unwrap_or_default()
    }

    #[func]
    fn deal_damage(&self, sim: Gd<RefCounted>, a: VarDictionary, t: VarDictionary) {
        let mut cx = Ctx::new(sim);
        deal_damage(&mut cx, &mut Ent(a), &mut Ent(t));
    }

    #[func]
    fn do_attack(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        let mut cx = Ctx::new(sim);
        do_attack(&mut cx, &mut Ent(e));
    }

    #[func]
    fn next_target(&self, sim: Gd<RefCounted>, e: VarDictionary) -> VarDictionary {
        let mut cx = Ctx::new(sim);
        next_target(&mut cx, &Ent(e)).map(|t| t.0).unwrap_or_default()
    }

    #[func]
    fn back_to_post(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        let mut cx = Ctx::new(sim);
        back_to_post(&mut cx, &mut Ent(e));
    }

    #[func]
    fn back_to_work(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        let mut cx = Ctx::new(sim);
        back_to_work(&mut cx, &mut Ent(e));
    }

    #[func]
    fn wall_in_way(&self, sim: Gd<RefCounted>, e: VarDictionary) -> VarDictionary {
        let cx = Ctx::new(sim);
        wall_in_way(&cx, &Ent(e)).map(|t| t.0).unwrap_or_default()
    }
}

// ------------------------------------------------------------------ small helpers (sim.gd / sim_base.gd reads)

#[inline]
fn v2(x: i64, y: i64) -> Variant {
    Vector2i::new(x as i32, y as i32).to_variant()
}

/// `path.is_empty() or pi >= path.size()`
#[inline]
fn path_done(e: &Ent) -> bool {
    // (a path is a typed Array[Vector2i] once set_path has made it, an untyped [] when cleared: AnyArray takes both)
    let p = e.get(key!("path")).to::<AnyArray>();
    p.is_empty() || e.int(key!("pi")) >= p.len() as i64
}

/// `is_enemy(a, b)` (sim.gd)
pub fn is_enemy(cx: &Ctx, a: i64, b: i64) -> bool {
    let n = cx.players().len() as i64;
    if a < 0 || b < 0 || a == b || a >= n || b >= n {
        return false;
    }
    let pa = cx.player(a);
    let pb = cx.player(b);
    if !pa.flag(key!("alive")) || !pb.flag(key!("alive")) {
        return true;
    }
    let ta = pa.int(key!("team"));
    ta == 0 || ta != pb.int_or(key!("team"), 0)
}

/// `enemy_mask(slot)` (sim_space.gd), read from its cache `_emask` (filled by the GDScript the first time).
pub fn enemy_mask(cx: &mut Ctx, slot: i64) -> i64 {
    let m = cx.get_dict(sn!("_emask")).get_or_nil(&slot.to_variant());
    if !m.is_nil() {
        return m.to::<i64>();
    }
    cx.call(sn!("enemy_mask"), &[slot.to_variant()]).to::<i64>()
}

/// `tags_of(e)`
fn tags_of(cx: &Ctx, e: &Ent) -> VarArray {
    if e.is_unit() {
        return core::udef(cx, e).arr(key!("tags"));
    }
    if e.is_building() {
        let mut a = VarArray::new();
        a.push(key!("building"));
        return a;
    }
    VarArray::new()
}

/// `ent(id)` with the id as stored (`ent(e["tgt"])`): None for {}.
#[inline]
fn ent_of(cx: &Ctx, e: &Ent, k: &Variant) -> Option<Ent> {
    let v = e.get(k);
    if v.is_nil() {
        return cx.ent(0);
    }
    cx.ent_v(&v)
}

/// Chebyshev distance between a tile and a Vector2i stored in e[k].
#[inline]
fn cheb(a: (i64, i64), v: &Variant) -> i64 {
    let g = v.to::<Vector2i>();
    (a.0 - g.x as i64).abs().max((a.1 - g.y as i64).abs())
}

// ------------------------------------------------------------------ finding enemies

/// `_find_enemy_in(e, radius, units_first, spread)`: the closest enemy (see the spec).
pub fn find_enemy(cx: &Ctx, e: &Ent, radius: i64, units_first: bool, spread: bool) -> Option<Ent> {
    let owner = e.owner();
    let (ex, ey) = core::center_milli(cx, e);
    let cs = CELL * M;
    let reach = ((radius + 2 * M) as f64 / cs as f64).ceil() as i64;
    let gcx = ex / cs;
    let gcy = ey / cs;
    let em = if owner >= 0 {
        // (enemy_mask is filled lazily by the GDScript: same Ctx type, but this function only reads)
        let m = cx.get_dict(sn!("_emask")).get_or_nil(&owner.to_variant());
        if m.is_nil() {
            let mut s = cx.sim.clone();
            s.call(sn!("enemy_mask"), &[owner.to_variant()]).to::<i64>()
        } else {
            m.to::<i64>()
        }
    } else {
        0
    };
    if em == 0 {
        return None;
    }
    let far = radius + 2000;
    let blds = e.is_unit();
    let my_tgt = if spread && e.is(key!("st"), key!("attack")) { e.int_or(key!("tgt"), 0) } else { 0 };
    let grid = cx.get_dict(sn!("_grid"));
    let gmask = cx.get_dict(sn!("_gmask"));
    let bgrid = if blds { Some(cx.get_dict(sn!("_bgrid"))) } else { None };
    let attackers = if spread { Some(cx.get_dict(sn!("attackers"))) } else { None };
    let ents = cx.ents();
    let mut best: Option<Ent> = None;
    let mut best_d = radius + 1;
    let mut best_id = 0i64;
    let mut best_b: Option<Ent> = None;
    let mut best_b_id = 0i64;
    let mut best_bd = radius + 1;
    for r in 0..=reach {
        if best_id != 0 && (r - 1) * cs > best_d {
            break;
        }
        for gy in (gcy - r)..=(gcy + r) {
            let y0 = gy * cs;
            if ey - (y0 + cs) > far || y0 - ey > far {
                continue;
            }
            let edge = (gy - gcy).abs() == r;
            for gx in (gcx - r)..=(gcx + r) {
                if !edge && (gx - gcx).abs() != r {
                    continue;
                }
                let x0 = gx * cs;
                if ex - (x0 + cs) > far || x0 - ex > far {
                    continue;
                }
                let k = v2(gx, gy);
                let mv = gmask.get_or_nil(&k);
                if !mv.is_nil() && mv.to::<i64>() & em != 0 {
                    let cell = grid.get_or_nil(&k).to::<VarArray>();
                    for idv in cell.iter_shared() {
                        let tv = ents.get_or_nil(&idv);
                        if tv.is_nil() {
                            continue;
                        }
                        let t = Ent(tv.to::<VarDictionary>());
                        if (em >> (t.owner() + 1)) & 1 == 0 || t.int(key!("hp")) <= 0 || t.is(key!("st"), key!("drown")) {
                            continue;
                        }
                        let dx = t.x() - ex;
                        let dy = t.y() - ey;
                        if dx > radius || dx < -radius || dy > radius || dy < -radius {
                            continue;
                        }
                        let mut d = isqrt(dx * dx + dy * dy);
                        if d > radius {
                            continue;
                        }
                        let id = idv.to::<i64>();
                        if let Some(att) = &attackers {
                            let a = att.get_or_nil(&idv);
                            let on = if a.is_nil() { 0 } else { a.to::<i64>() } - if my_tgt == id { 1 } else { 0 };
                            if on > 0 {
                                d += on * SPREAD;
                            }
                        }
                        if best_id == 0 || d < best_d || (d == best_d && id < best_id) {
                            best_d = d;
                            best = Some(t);
                            best_id = id;
                        }
                    }
                }
                if let Some(bg) = &bgrid {
                    let bl = bg.get_or_nil(&k);
                    if bl.is_nil() {
                        continue;
                    }
                    for idv in bl.to::<VarArray>().iter_shared() {
                        let tv = ents.get_or_nil(&idv);
                        if tv.is_nil() {
                            continue;
                        }
                        let t = Ent(tv.to::<VarDictionary>());
                        if t.is_empty() || !is_enemy(cx, owner, t.owner()) || t.int(key!("hp")) <= 0 {
                            continue;
                        }
                        let (tcx, tcy) = core::center_milli(cx, &t);
                        if (tcx - ex).abs() > far || (tcy - ey).abs() > far {
                            continue;
                        }
                        let d = isqrt((tcx - ex) * (tcx - ex) + (tcy - ey) * (tcy - ey));
                        let tid = t.id();
                        if d < best_bd || (d == best_bd && best_b.is_some() && tid < best_b_id) {
                            best_bd = d;
                            best_b = Some(t);
                            best_b_id = tid;
                        }
                    }
                }
            }
        }
    }
    if best_id != 0 || !units_first {
        return best;
    }
    best_b
}

/// `_close_enemy_unit(e, radius)`: the closest enemy unit within a short way, from the fine cells.
pub fn close_enemy_unit(cx: &mut Ctx, e: &Ent, radius: i64) -> Option<Ent> {
    let owner = e.owner();
    let em = if owner >= 0 { enemy_mask(cx, owner) } else { 0 };
    if em == 0 {
        return None;
    }
    let grid_tick = cx.get_int(sn!("_grid_tick"));
    let mut fine = cx.get_dict(sn!("_fine"));
    if cx.get_int(sn!("_fine_tick")) != grid_tick {
        cx.set(sn!("_fine_tick"), &grid_tick.to_variant());
        let tick = cx.tick();
        cx.set(sn!("_fine_at"), &tick.to_variant());
        fine.clear();
        let grid = cx.get_dict(sn!("_grid"));
        let gmask = cx.get_dict(sn!("_gmask"));
        let ents = cx.ents().clone();
        for (kv, cell) in grid.iter_shared() {
            let key = kv.to::<Vector2i>();
            let mut around = 0i64;
            for oy in -1..=1 {
                for ox in -1..=1 {
                    let m = gmask.get_or_nil(&Vector2i::new(key.x + ox, key.y + oy).to_variant());
                    if !m.is_nil() {
                        around |= m.to::<i64>();
                    }
                }
            }
            if around & (around - 1) == 0 {
                continue;
            }
            for idv in cell.to::<VarArray>().iter_shared() {
                let uv = ents.get_or_nil(&idv);
                if uv.is_nil() {
                    continue;
                }
                let u = Ent(uv.to::<VarDictionary>());
                let fk = (u.y() / M) * 4096 + u.x() / M;
                let fkv = fk.to_variant();
                let c = fine.get_or_nil(&fkv);
                if c.is_nil() {
                    let mut a = VarArray::new();
                    a.push(&idv);
                    fine.set(&fkv, &a.to_variant());
                } else {
                    c.to::<VarArray>().push(&idv);
                }
            }
        }
    }
    if fine.is_empty() {
        return None;
    }
    let ex = e.x();
    let ey = e.y();
    let fine_at = cx.get_int(sn!("_fine_at"));
    let far = radius + (cx.tick() - fine_at + 1) * FINE_DRIFT;
    let ents = cx.ents();
    let mut best: Option<Ent> = None;
    let mut best_d = radius + 1;
    let mut best_id = 0i64;
    for gy in (0.max(ey - far) / M)..=((ey + far) / M) {
        let row = gy * 4096;
        for gx in (0.max(ex - far) / M)..=((ex + far) / M) {
            let c = fine.get_or_nil(&(row + gx).to_variant());
            if c.is_nil() {
                continue;
            }
            for idv in c.to::<VarArray>().iter_shared() {
                let tv = ents.get_or_nil(&idv);
                if tv.is_nil() {
                    continue;
                }
                let t = Ent(tv.to::<VarDictionary>());
                let dx = t.x() - ex;
                if dx > radius || dx < -radius {
                    continue;
                }
                let dy = t.y() - ey;
                if dy > radius || dy < -radius {
                    continue;
                }
                if (em >> (t.owner() + 1)) & 1 == 0 || t.int(key!("hp")) <= 0 || t.is(key!("st"), key!("drown")) {
                    continue;
                }
                let d = isqrt(dx * dx + dy * dy);
                if d > radius {
                    continue;
                }
                let id = idv.to::<i64>();
                if best_id == 0 || d < best_d || (d == best_d && id < best_id) {
                    best_d = d;
                    best = Some(t);
                    best_id = id;
                }
            }
        }
    }
    best
}

// ------------------------------------------------------------------ hitting

/// `_enslave(t, slot)`
fn enslave(cx: &mut Ctx, t: &mut Ent, slot: i64) {
    let was = t.owner();
    let listed = cx.call(sn!("_own_remove"), &[t.var()]).booleanize();
    t.set_int(key!("owner"), slot);
    if listed {
        cx.call(sn!("_own_add"), &[t.var()]);
    }
    t.set_bool(key!("slave"), true);
    t.set(key!("st"), key!("idle"));
    t.set(key!("path"), &VarArray::new().to_variant());
    t.set_int(key!("tgt"), 0);
    t.set(key!("bq"), &VarArray::new().to_variant());
    t.set(key!("prev"), &VarDictionary::new().to_variant());
    t.set_int(key!("carry_n"), 0);
    for k in [key!("job"), key!("bjob"), key!("awol"), key!("kiting"), key!("gpt"), key!("stance"), key!("sk_t")] {
        t.erase(k);
    }
    cx.call(sn!("emit_event"), &[slot.to_variant(), GString::from("Your slaver captured a villager.").to_variant()]);
    cx.call(sn!("emit_event"), &[was.to_variant(), GString::from("A slaver carried off one of your villagers!").to_variant()]);
}

/// `_deal_damage(a, t)`
pub fn deal_damage(cx: &mut Ctx, a: &mut Ent, t: &mut Ent) {
    if a.flag(key!("slave")) {
        return;
    }
    let atk = core::stat(cx, a, key!("attack"), 0.0);
    let mut bonus = 0.0f64;
    let a_unit = a.is_unit();
    let t_tags = tags_of(cx, t);
    if a_unit {
        let bd = core::udef(cx, a).dict_or_empty(key!("bonus"));
        for tag in t_tags.iter_shared() {
            bonus += bd.float_or(&tag, 0.0);
        }
    }
    let dmg = 1i64.max(round_int(atk + bonus - core::stat(cx, t, key!("armor"), 0.0)));
    let tick = cx.tick();
    if a_unit && t.is_unit() && cx.get(sn!("slavery_on")).booleanize() {
        let ud = core::udef(cx, a);
        let cap = ud.float_or(key!("captures"), 0.0);
        if cap > 0.0 && t_tags.contains(key!("villager")) && t.owner() >= 0 && a.owner() != t.owner() {
            let pa = cx.player(a.owner());
            if pa.int(key!("pop")) < pa.int(key!("pop_cap"))
                && t.int(key!("hp")) - dmg <= (core::max_hp(cx, t) as f64 * cap) as i64
            {
                let hp = 1i64.max(t.int(key!("hp")) - dmg);
                t.set_int(key!("hp"), hp);
                enslave(cx, t, a.owner());
                a.set(key!("st"), key!("idle"));
                a.set_int(key!("tgt"), 0);
                a.set(key!("path"), &VarArray::new().to_variant());
                return;
            }
        }
    }
    let hp = t.int(key!("hp")) - dmg;
    t.set_int(key!("hp"), hp);
    t.set_int(key!("hurt"), tick);
    t.set(key!("killer"), &a.get(key!("owner")));
    let rng = core::stat(cx, a, key!("range"), 1.0);
    if rng > 2.0 {
        let (ax, ay) = core::center_milli(cx, a);
        let (tx, ty) = core::center_milli(cx, t);
        let mut shot = VarArray::new();
        shot.push(&v2(ax, ay));
        shot.push(&v2(tx, ty));
        shot.push(&tick.to_variant());
        cx.get_arr(sn!("shots")).push(&shot.to_variant());
    }
    if hp <= 0 {
        let mut dying = cx.get_dict(sn!("dying"));
        let idv = t.get(key!("id"));
        if !dying.contains_key(&idv) {
            dying.set(&idv, &true.to_variant());
        }
        return;
    }
    if t.is_unit() && a_unit && core::is_military(cx, t) {
        let st = t.get(key!("st"));
        let busy_on_building = st == *key!("attack") && ent_of(cx, t, key!("tgt")).is_some_and(|b| b.is_building());
        if st == *key!("idle") || st == *key!("gather") || st == *key!("return") || st == *key!("build") || busy_on_building {
            t.set(key!("st"), key!("attack"));
            t.set(key!("tgt"), &a.get(key!("id")));
            t.set(key!("path"), &VarArray::new().to_variant());
        }
    }
}

/// `_back_to_work(e)`
pub fn back_to_work(cx: &mut Ctx, e: &mut Ent) {
    let p = e.dict_or_empty(key!("prev"));
    e.set(key!("prev"), &VarDictionary::new().to_variant());
    e.set(key!("path"), &VarArray::new().to_variant());
    let st = p.get(key!("st"));
    let stv = if st.is_nil() { key!("idle").clone() } else { st.stringify().to_variant() };
    e.set(key!("st"), &stv);
    e.set_int(key!("tgt"), p.int_or(key!("tgt"), 0));
    let bq = p.get(key!("bq"));
    e.set(key!("bq"), &if bq.is_nil() { VarArray::new().to_variant() } else { bq });
    if stv == *key!("attack") || stv == *key!("move") || stv == *key!("garrison") {
        e.set(key!("st"), key!("idle"));
    }
    if e.is(key!("st"), key!("gather")) {
        let tgt = cx.ent(e.int(key!("tgt"))).map(|t| t.var()).unwrap_or_else(|| VarDictionary::new().to_variant());
        if !cx.call(sn!("_is_gatherable"), &[e.var(), tgt]).booleanize() {
            let job = cx.call(sn!("_job_t"), &[e.var(), key!("wood").clone()]);
            if !cx.call(sn!("_retarget"), &[e.var(), job]).booleanize() {
                e.set(key!("st"), key!("idle"));
            }
        }
    }
}

/// Whether t is still worth attacking (`not t.is_empty() and is_enemy(...) and t["k"] != "r" and t["hp"] > 0`).
#[inline]
fn valid_target(cx: &Ctx, e: &Ent, t: &Option<Ent>) -> bool {
    match t {
        Some(t) => !t.is_empty() && is_enemy(cx, e.owner(), t.owner()) && !t.is_resource() && t.int(key!("hp")) > 0,
        None => false,
    }
}

/// `_do_attack(e)`
pub fn do_attack(cx: &mut Ctx, e: &mut Ent) {
    let t = ent_of(cx, e, key!("tgt"));
    if !valid_target(cx, e, &t) {
        e.set(key!("path"), &VarArray::new().to_variant());
        // called to arms: keep defending while there are enemies around, then back to work
        if e.dict(key!("prev")).is_some_and(|p| !p.is_empty()) {
            match find_enemy(cx, e, ARMS_RADIUS * M, true, false) {
                None => back_to_work(cx, e),
                Some(n) => e.set(key!("tgt"), &n.get(key!("id"))),
            }
            return;
        }
        let after = cx.ent(e.int_or(key!("after"), 0));
        e.set_int(key!("after"), 0);
        if valid_target(cx, e, &after) {
            e.set(key!("tgt"), &after.unwrap().get(key!("id")));
            return;
        }
        match next_target(cx, e) {
            None => {
                e.set(key!("st"), key!("idle"));
                back_to_post(cx, e);
            }
            Some(n) => e.set(key!("tgt"), &n.get(key!("id"))),
        }
        return;
    }
    let mut t = t.unwrap();
    let tick = cx.tick();
    let id = e.id();
    let t_unit = t.is_unit();
    // Guard Area: don't chase off too far from the spot (CMB-1)
    if t_unit && e.is(key!("stance"), key!("guard")) && e.has(key!("gpt")) {
        if cheb(core::tile_of(&t), &e.get(key!("gpt"))) > GUARD_LEASH {
            match next_target(cx, e) {
                Some(o) if o.id() != t.id() => e.set(key!("tgt"), &o.get(key!("id"))),
                _ => {
                    e.set(key!("st"), key!("idle"));
                    back_to_post(cx, e);
                }
            }
            return;
        }
    }
    let full = (core::stat(cx, e, key!("range"), 1.0) * M as f64) as i64;
    let mut rng = full;
    if t_unit {
        rng = rng.max(900);
    } else if full <= 2 * M {
        rng = rng.min(REACH);
    }
    let d = core::dist_to(cx, e, &t);
    let t_bld = t.is_building();
    if d > rng && t_bld && d <= full && path_done(e) && e.int_or(key!("repath_at"), 0) > tick {
        let (tx, ty) = core::tile_of(e);
        let g = e.get(key!("goal"));
        if !g.is_nil() && g == v2(tx, ty) {
            rng = full;
        }
    }
    let walking = t_bld && full <= 2 * M && !path_done(e);
    if e.int_or(key!("kiting"), 0) > tick && !path_done(e) {
        cx.call(sn!("step_move"), &[e.var()]);
        return;
    }
    if full > 2 * M && t_unit && e.int(key!("cd")) > 0 && tick >= e.int_or(key!("kite_at"), 0) {
        if step_back(cx, e, &t, full) {
            return;
        }
    }
    if d <= rng && !walking {
        e.set(key!("path"), &VarArray::new().to_variant());
        let (tcx, tcy) = core::center_milli(cx, &t);
        let side = (tcx - e.x()) - (tcy - e.y());
        if side.abs() > 200 {
            e.set_int(key!("face"), if side > 0 { 1 } else { -1 });
        }
        if e.int(key!("cd")) <= 0 {
            deal_damage(cx, e, &mut t);
            let cd = 1i64.max(round_int(core::stat(cx, e, key!("attack_cooldown"), 1.5) * TPS as f64));
            e.set_int(key!("cd"), cd);
            e.set_int(key!("act_tick"), tick);
        }
        return;
    }
    if t_unit {
        if full <= 2 * M
            && tick - e.int_or(key!("act_tick"), 0) > 4 * TPS
            && (tick + id) % TPS == 0
            && {
                let a = cx.get_dict(sn!("attackers")).get_or_nil(&t.get(key!("id")));
                !a.is_nil() && a.to::<i64>() > 2
            }
        {
            if let Some(alt) = find_enemy(cx, e, 6 * M, true, true) {
                if alt.id() != t.id() && alt.is_unit() {
                    e.set(key!("tgt"), &alt.get(key!("id")));
                    e.set(key!("path"), &VarArray::new().to_variant());
                    e.set_int(key!("act_tick"), tick);
                    return;
                }
            }
        }
        let (ttx, tty) = core::tile_of(&t);
        let tt = v2(ttx, tty);
        let every = if d > 15 * M { 24 } else { 8 };
        if path_done(e) || ((tick + id) % every == 0 && e.get(key!("chase_t")) != tt) {
            cx.call(sn!("set_path"), &[e.var(), tt.clone()]);
            e.set(key!("chase_t"), &tt);
        }
        cx.call(sn!("step_move"), &[e.var()]);
    } else {
        cx.call(sn!("_move_near"), &[e.var(), t.var()]);
    }
    // can't get any closer: a wall is in the way, so knock a hole in it
    let stuck = path_done(e) && (tick + id) % 5 == 0;
    if stuck && !(t_bld && core::bdef(cx, &t).flag(key!("wall"))) {
        if let Some(w) = wall_in_way(cx, e) {
            if w.id() != t.id() {
                e.set(key!("after"), &t.get(key!("id")));
                e.set(key!("tgt"), &w.get(key!("id")));
                e.set(key!("path"), &VarArray::new().to_variant());
            }
        }
    }
}

/// `_next_target(e)`
pub fn next_target(cx: &mut Ctx, e: &Ent) -> Option<Ent> {
    if e.is(key!("stance"), key!("aggressive")) {
        return find_enemy(cx, e, AGGRO_RADIUS * M, true, true).filter(|f| f.is_unit());
    }
    if e.is(key!("stance"), key!("guard")) && e.has(key!("gpt")) {
        let f = find_enemy(cx, e, (GUARD_RADIUS + 4) * M, true, true)?;
        let ft = if f.is_unit() { core::tile_of(&f) } else { (f.int(key!("tx")), f.int(key!("ty"))) };
        return if cheb(ft, &e.get(key!("gpt"))) <= GUARD_RADIUS { Some(f) } else { None };
    }
    let r = ((core::stat(cx, e, key!("range"), 1.0) * M as f64) as i64 + 5 * M).max(7 * M);
    find_enemy(cx, e, r, true, true)
}

/// `_back_to_post(e)`
pub fn back_to_post(cx: &mut Ctx, e: &mut Ent) {
    if !e.is(key!("stance"), key!("guard")) || !e.has(key!("gpt")) {
        return;
    }
    let gp = e.get(key!("gpt"));
    if cheb(core::tile_of(e), &gp) > 1 {
        e.set(key!("st"), key!("move"));
        e.set_int(key!("tgt"), 0);
        cx.call(sn!("set_path"), &[e.var(), gp]);
    }
}

const DIRS8: [(i64, i64); 8] = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)];

/// `_step_back(e, t, full)`
fn step_back(cx: &mut Ctx, e: &mut Ent, t: &Ent, full: i64) -> bool {
    let close = match close_enemy_unit(cx, e, 1500) {
        Some(c) => c,
        None => return false,
    };
    if core::stat(cx, &close, key!("range"), 1.0) > 2.0 {
        return false;
    }
    let (ccx, ccy) = core::center_milli(cx, &close);
    let ax = e.x() - ccx;
    let ay = e.y() - ccy;
    let mut sx = if ax.abs() * 2 < ay.abs() { 0 } else { ax.signum() };
    let sy = if ay.abs() * 2 < ax.abs() { 0 } else { ay.signum() };
    if sx == 0 && sy == 0 {
        sx = 1;
    }
    let (hx, hy) = core::tile_of(e);
    let (tcx, tcy) = core::center_milli(cx, t);
    let k0 = DIRS8.iter().position(|&d| d == (sx, sy)).unwrap();
    let owner = e.get(key!("owner"));
    for turn in [0usize, 1, 7] {
        let (dx_, dy_) = DIRS8[(k0 + turn) % 8];
        let to = (hx + dx_ * 2, hy + dy_ * 2);
        if !cx.call(sn!("walkable_for"), &[owner.clone(), v2(to.0, to.1)]).booleanize()
            || !cx.call(sn!("walkable_for"), &[owner.clone(), v2(hx + dx_, hy + dy_)]).booleanize()
        {
            continue;
        }
        let dx = to.0 * M + M / 2 - tcx;
        let dy = to.1 * M + M / 2 - tcy;
        if isqrt(dx * dx + dy * dy) > full {
            continue;
        }
        let tick = cx.tick();
        e.set_int(key!("kite_at"), tick + 3 * TPS);
        e.set_int(key!("kiting"), tick + 2 * TPS);
        cx.call(sn!("set_path"), &[e.var(), v2(to.0, to.1)]);
        cx.call(sn!("step_move"), &[e.var()]);
        return true;
    }
    false
}

/// `_wall_in_way(e)`: the nearest enemy wall, gate or tower right next to this unit.
pub fn wall_in_way(cx: &Ctx, e: &Ent) -> Option<Ent> {
    let (ax, ay) = core::tile_of(e);
    let occ = cx.get(sn!("occ")).to::<PackedInt32Array>();
    let occ = occ.as_slice();
    let mut best: Option<Ent> = None;
    let mut bd = 1i64 << 60;
    for dy in -2..=2 {
        for dx in -2..=2 {
            let x = ax + dx;
            let y = ay + dy;
            if !core::inb(cx, x, y) {
                continue;
            }
            let o = occ[core::idx(cx, x, y) as usize] as i64;
            if o == 0 {
                continue;
            }
            let Some(w) = cx.ent(o) else { continue };
            if w.is_empty() || !w.is_building() || !is_enemy(cx, e.owner(), w.owner()) || !core::bdef(cx, &w).flag(key!("wall")) {
                continue;
            }
            let d = core::dist_to(cx, e, &w);
            if d < bd {
                bd = d;
                best = Some(w);
            }
        }
    }
    best
}
