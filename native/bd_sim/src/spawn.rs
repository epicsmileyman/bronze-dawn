//! scripts/sim/sim_spawn.gd in Rust. Class: BdSpawn (GDScript: `_n_spawn`, null when not loaded or switched off).
//! Spec: native/spec/spawn.md. Ported so far: the population count (_update_pop, _update_pop_cap) and the
//! "where is the nearest ..." searches the gatherers use (nearest_resource, dropoffs_for, fields_of,
//! resource_near_dropoff). Other systems' Rust calls these directly (`spawn::resource_near_dropoff(&cx, ...)`).
//! The kept answers (_drop_cache, _field_cache, _near_cache) stay in the Sim, in the GDScript's own shape:
//! GDScript and Rust callers share them, and switching native off mid-game changes nothing.
use crate::store::*;
use crate::{core, key, sn};
use godot::prelude::*;

#[inline]
fn v2(x: i64, y: i64) -> Variant {
    Vector2i::new(x as i32, y as i32).to_variant()
}

/// `buildings_of(slot)`: the player's buildings, in creation order (not to be changed).
pub fn buildings_of(cx: &Ctx, slot: i64) -> VarArray {
    let v = cx.get_dict(sn!("_owned_b")).get_or_nil(&slot.to_variant());
    if v.is_nil() {
        VarArray::new()
    } else {
        v.to::<VarArray>()
    }
}

/// `nearest_resource(from, rtype, max_tiles, pred)`: ties go to the lower id. `pred`: None = every one counts.
pub fn nearest_resource(
    cx: &Ctx,
    from: (i64, i64),
    rtype: &Variant,
    max_tiles: i64,
    mut pred: Option<&mut dyn FnMut(&Ent) -> bool>,
) -> Option<Ent> {
    let cells_v = cx.get_dict(sn!("_rgrid")).get_or_nil(rtype);
    if cells_v.is_nil() {
        return None;
    }
    let cells = cells_v.to::<VarDictionary>();
    if cells.is_empty() {
        return None;
    }
    let ents = cx.ents();
    let cx0 = from.0 / (CELL * M);
    let cy0 = from.1 / (CELL * M);
    let mut best: Option<Ent> = None;
    let mut best_id = 0i64;
    let mut best_d = (max_tiles * M) * (max_tiles * M) + 1;
    let max_r = max_tiles / CELL + 1;
    for r in 0..=max_r {
        // once something is found, one more ring can still hold a closer one; stop after that
        if best.is_some() && (r - 1) * CELL * M > core::isqrt(best_d) {
            break;
        }
        for gy in (cy0 - r)..=(cy0 + r) {
            let edge = gy == cy0 - r || gy == cy0 + r;
            let mut gx = cx0 - r;
            while gx <= cx0 + r {
                let lst = cells.get_or_nil(&v2(gx, gy));
                if !lst.is_nil() {
                    for idv in lst.to::<VarArray>().iter_shared() {
                        let Some(t) = Ent::from_variant(&ents.get_or_nil(&idv)) else { continue };
                        if let Some(p) = pred.as_mut() {
                            if !p(&t) {
                                continue;
                            }
                        }
                        let dx = t.int(key!("tx")) * M + M / 2 - from.0;
                        let dy = t.int(key!("ty")) * M + M / 2 - from.1;
                        let d = dx * dx + dy * dy;
                        if d < best_d || (d == best_d && best.is_some() && t.id() < best_id) {
                            best_d = d;
                            best_id = t.id();
                            best = Some(t);
                        }
                    }
                }
                gx += if edge || r == 0 { 1 } else { 2 * r };
            }
        }
    }
    best
}

/// `sim[cache_name][k]`, made (an empty Dictionary) if it isn't there yet.
fn sub_cache(cx: &Ctx, cache_name: &StringName, k: &Variant) -> VarDictionary {
    let mut c = cx.get_dict(cache_name);
    let v = c.get_or_nil(k);
    if v.is_nil() {
        let d = VarDictionary::new();
        c.set(k, &d.to_variant());
        d
    } else {
        v.to::<VarDictionary>()
    }
}

/// `dropoffs_for(slot, rtype)`: the player's finished buildings that take this material (kept until a building changes).
pub fn dropoffs_for(cx: &Ctx, slot: i64, rtype: &Variant) -> VarArray {
    let mut by_slot = sub_cache(cx, sn!("_drop_cache"), rtype);
    let bver = cx.get_int(sn!("_bver"));
    let slot_v = slot.to_variant();
    let kept = by_slot.get_or_nil(&slot_v);
    if !kept.is_nil() {
        let k = kept.to::<VarArray>();
        if k.at(0).to::<i64>() == bver {
            return k.at(1).to::<VarArray>();
        }
    }
    let ents = cx.ents();
    let mut out = VarArray::new();
    for idv in buildings_of(cx, slot).iter_shared() {
        let b = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if b.flag(key!("done")) && core::bdef(cx, &b).arr(key!("dropoff")).contains(rtype) {
            out.push(&b.var());
        }
    }
    let mut entry = VarArray::new();
    entry.push(&bver.to_variant());
    entry.push(&out.to_variant());
    by_slot.set(&slot_v, &entry.to_variant());
    out
}

/// `fields_of(slot)`: the player's buildings that can be gathered from, in the order they were built.
pub fn fields_of(cx: &Ctx, slot: i64) -> VarArray {
    let mut fc = cx.get_dict(sn!("_field_cache"));
    let bver = cx.get_int(sn!("_bver"));
    let slot_v = slot.to_variant();
    let kept = fc.get_or_nil(&slot_v);
    if !kept.is_nil() {
        let k = kept.to::<VarArray>();
        if k.at(0).to::<i64>() == bver {
            return k.at(1).to::<VarArray>();
        }
    }
    let ents = cx.ents();
    let mut out = VarArray::new();
    for idv in buildings_of(cx, slot).iter_shared() {
        let b = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if core::bdef(cx, &b).has(key!("resource")) {
            out.push(&b.var());
        }
    }
    let mut entry = VarArray::new();
    entry.push(&bver.to_variant());
    entry.push(&out.to_variant());
    fc.set(&slot_v, &entry.to_variant());
    out
}

/// `_dist_pt(from, t)` (sim_economy.gd): from a point to t's centre.
#[inline]
fn dist_pt(cx: &Ctx, from: (i64, i64), t: &Ent) -> i64 {
    let c = core::center_milli(cx, t);
    core::isqrt((c.0 - from.0) * (c.0 - from.0) + (c.1 - from.1) * (c.1 - from.1))
}

/// `resource_near_dropoff(slot, rtype, from, max_tiles)`: the best place to gather a material: the one
/// nearest any drop-off; how far the villager is from it counts only a little. None: nothing within max_tiles.
pub fn resource_near_dropoff(cx: &Ctx, slot: i64, rtype: &Variant, from: (i64, i64), max_tiles: i64) -> Option<Ent> {
    let mut best: Option<Ent> = None;
    let mut best_score = 1i64 << 62;
    let mut best_id = 1i64 << 30;
    let mut near = sub_cache(cx, sn!("_near_cache"), rtype);
    let rv = Ent(cx.get_dict(sn!("_rver"))).int_or(rtype, 0);
    let ents = cx.ents();
    for dv in dropoffs_for(cx, slot, rtype).iter_shared() {
        let d = Ent(dv.to::<VarDictionary>());
        let d_id = d.get(key!("id"));
        let d_type = d.get(key!("type"));
        // the nearest one to this drop-off: the same as last time unless it's gone, or one has appeared
        let kept_v = near.get_or_nil(&d_id);
        let mut kept: Option<VarArray> = None;
        if !kept_v.is_nil() {
            let k = kept_v.to::<VarArray>();
            let tid = k.at(2).to::<i64>();
            if k.at(0).to::<i64>() == rv && k.at(1).to::<i64>() == max_tiles && (tid == 0 || ents.contains_key(&k.at(2))) {
                kept = Some(k);
            }
        }
        let kept = match kept {
            Some(k) => k,
            None => {
                let dc = core::center_milli(cx, &d);
                let mut k = VarArray::new();
                k.push(&rv.to_variant());
                k.push(&max_tiles.to_variant());
                match nearest_resource(cx, dc, rtype, max_tiles, None) {
                    None => k.push(&0i64.to_variant()),
                    Some(nt) => {
                        let c = core::center_milli(cx, &nt);
                        k.push(&nt.id().to_variant());
                        k.push(&dist_pt(cx, dc, &nt).to_variant());
                        k.push(&c.0.to_variant());
                        k.push(&c.1.to_variant());
                        k.push(&nt.has(key!("ax")).to_variant());
                        k.push(&d_type);
                    }
                }
                near.set(&d_id, &k.to_variant());
                k
            }
        };
        let tid = kept.at(2).to::<i64>();
        if tid == 0 {
            continue;
        }
        let t = Ent(ents.get_or_nil(&kept.at(2)).to::<VarDictionary>());
        let mut home = kept.at(3).to::<i64>();
        let mut cx_ = kept.at(4).to::<i64>();
        let mut cy_ = kept.at(5).to::<i64>();
        if kept.at(6).booleanize() || t.has(key!("ax")) || d_type != kept.at(7) {
            // (a wild animal out of its spot, now or when it was kept, or the drop-off upgraded since: measured afresh)
            home = dist_pt(cx, core::center_milli(cx, &d), &t);
            let c2 = core::center_milli(cx, &t);
            cx_ = c2.0;
            cy_ = c2.1;
        }
        let walk = core::isqrt((cx_ - from.0) * (cx_ - from.0) + (cy_ - from.1) * (cy_ - from.1));
        let score = home * 4 + walk;
        if score < best_score || (score == best_score && tid < best_id) {
            best_score = score;
            best = Some(t);
            best_id = tid;
        }
    }
    best
}

/// `_update_pop_cap(slot)`: a building finished: its owner's house room, from their buildings alone.
pub fn update_pop_cap(cx: &Ctx, slot: i64) {
    if slot < 0 {
        return;
    }
    let ents = cx.ents();
    let mut cap = 0i64;
    for idv in buildings_of(cx, slot).iter_shared() {
        if let Some(e) = Ent::from_variant(&ents.get_or_nil(&idv)) {
            if e.flag(key!("done")) {
                cap += core::stat(cx, &e, key!("pop_provided"), 0.0) as i64;
            }
        }
    }
    let max_pop = cx.get_int(sn!("max_pop"));
    cx.player(slot).set_int(key!("pop_cap"), cap.min(max_pop));
}

/// `_update_pop()`: everyone's population and house room, counted from everything on the map.
/// (What one of a kind counts for is looked up once per player and kind, as the GDScript does: `stat`
/// writes e["key"] the first time it's asked about an entity, so who gets asked must be the same.)
pub fn update_pop(cx: &Ctx) {
    let players = cx.players();
    let np = players.len();
    let mut pop = vec![0i64; np];
    let mut cap = vec![0i64; np];
    let mut memo: Vec<Vec<(Variant, i64)>> = vec![Vec::new(); np];
    let mut bmemo: Vec<Vec<(Variant, i64)>> = vec![Vec::new(); np];
    let ents = cx.ents();
    for idv in cx.get_arr(sn!("active")).iter_shared() {
        let e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        let o = e.owner();
        if o < 0 {
            continue;
        }
        let o = o as usize;
        if e.is_unit() {
            if e.has(key!("slave")) {
                pop[o] += 1; // a slave takes 1 house room
            } else {
                let ty = e.get(key!("type"));
                let v = match memo[o].iter().find(|m| m.0 == ty) {
                    Some(m) => m.1,
                    None => {
                        let v = core::stat(cx, &e, key!("pop"), 1.0) as i64;
                        memo[o].push((ty, v));
                        v
                    }
                };
                pop[o] += v;
            }
        } else if e.is_building() && e.flag(key!("done")) {
            let ty = e.get(key!("type"));
            let c = match bmemo[o].iter().find(|m| m.0 == ty) {
                Some(m) => m.1,
                None => {
                    let c = core::stat(cx, &e, key!("pop_provided"), 0.0) as i64;
                    bmemo[o].push((ty, c));
                    c
                }
            };
            cap[o] += c;
            let g = e.get(key!("garrison"));
            if !g.is_nil() {
                for uv in g.to::<VarArray>().iter_shared() {
                    pop[o] += core::stat(cx, &Ent(uv.to::<VarDictionary>()), key!("pop"), 1.0) as i64;
                }
            }
        }
    }
    let max_pop = cx.get_int(sn!("max_pop"));
    for pv in players.iter_shared() {
        let mut p = Ent(pv.to::<VarDictionary>());
        let s = p.int(key!("slot")) as usize;
        p.set_int(key!("pop"), pop[s]);
        p.set_int(key!("pop_cap"), cap[s].min(max_pop));
    }
}

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdSpawn {
    base: Base<RefCounted>,
}

#[godot_api]
impl BdSpawn {
    #[func]
    fn update_pop(&self, sim: Gd<RefCounted>) {
        update_pop(&Ctx::new(sim));
    }

    #[func]
    fn update_pop_cap(&self, sim: Gd<RefCounted>, slot: i64) {
        update_pop_cap(&Ctx::new(sim), slot);
    }

    /// `pred`: a Callable taking the resource, or an invalid one (`Callable()`) for none.
    #[func]
    fn nearest_resource(&self, sim: Gd<RefCounted>, from: Vector2i, rtype: Variant, max_tiles: i64, pred: Callable) -> VarDictionary {
        let cx = Ctx::new(sim);
        let from = (from.x as i64, from.y as i64);
        let found = if pred.is_valid() {
            let mut f = |t: &Ent| pred.call(&[t.var()]).booleanize();
            nearest_resource(&cx, from, &rtype, max_tiles, Some(&mut f))
        } else {
            nearest_resource(&cx, from, &rtype, max_tiles, None)
        };
        found.map(|e| e.0).unwrap_or_default()
    }

    #[func]
    fn dropoffs_for(&self, sim: Gd<RefCounted>, slot: i64, rtype: Variant) -> VarArray {
        dropoffs_for(&Ctx::new(sim), slot, &rtype)
    }

    #[func]
    fn fields_of(&self, sim: Gd<RefCounted>, slot: i64) -> VarArray {
        fields_of(&Ctx::new(sim), slot)
    }

    #[func]
    fn resource_near_dropoff(&self, sim: Gd<RefCounted>, slot: i64, rtype: Variant, from: Vector2i, max_tiles: i64) -> VarDictionary {
        resource_near_dropoff(&Ctx::new(sim), slot, &rtype, (from.x as i64, from.y as i64), max_tiles)
            .map(|e| e.0)
            .unwrap_or_default()
    }
}
