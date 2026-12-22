//! scripts/sim/sim_spawn.gd in Rust. Class: BdSpawn (GDScript: `_n_spawn`, null when not loaded or switched off).
//! Spec: native/spec/spawn.md. The whole file is ported: making and removing units, buildings and resources,
//! the lists of who owns what and what is where, the kept "nearest ..." answers the gatherers use, what
//! happens when a building is finished, and the population count. Other systems' Rust may call the `pub fn`s
//! directly (`spawn::kill(&mut cx, &e)`).
//! The kept answers (_drop_cache, _field_cache, _near_cache) and the lists stay in the Sim, in the GDScript's
//! own shape: GDScript and Rust share them, and a Sim with native off reads the same things.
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

fn emit(cx: &mut Ctx, slot: i64, msg: &str) {
    cx.call(sn!("emit_event"), &[slot.to_variant(), GString::from(msg).to_variant()]);
}

/// `str(v)` of a value from the data files (a name).
fn text(v: &Variant) -> String {
    v.stringify().to_string()
}

/// `d.get(k, dflt)` as text.
fn text_or(d: &Ent, k: &Variant, dflt: &Variant) -> String {
    let v = d.get(k);
    text(if v.is_nil() { dflt } else { &v })
}

fn stat_add(cx: &mut Ctx, slot: i64, what: &Variant) {
    cx.call(sn!("stat_add"), &[slot.to_variant(), what.clone()]);
}

fn occupy(cx: &mut Ctx, tx: i64, ty: i64, n: i64, id: i64) {
    cx.call(sn!("_occupy"), &[tx.to_variant(), ty.to_variant(), n.to_variant(), id.to_variant()]);
}

/// `dict[k]` as an Array, put there (empty) first if the key is new.
fn list_at(d: &mut VarDictionary, k: &Variant) -> VarArray {
    let v = d.get_or_nil(k);
    if v.is_nil() {
        let a = VarArray::new();
        d.set(k, &a.to_variant());
        a
    } else {
        v.to::<VarArray>()
    }
}

/// `_add(e)`: gives e its id and puts it into the game's lists.
pub fn add(cx: &mut Ctx, e: &mut Ent) {
    let id = cx.get_int(sn!("next_id"));
    let idv = id.to_variant();
    e.set(key!("id"), &idv);
    cx.set(sn!("next_id"), &(id + 1).to_variant());
    cx.ents().clone().set(&idv, &e.var());
    cx.get_arr(sn!("order")).push(&idv);
    if !e.is_resource() {
        cx.get_arr(sn!("active")).push(&idv);
        own_add(cx, e);
        if e.is_unit() {
            cx.get_arr(sn!("_moved")).push(&idv);
        }
    }
}

/// `owned_active(slot)`: the player's units and buildings in `active`, in its order. Not to be changed.
pub fn owned_active(cx: &mut Ctx, slot: i64) -> VarArray {
    let active = cx.get_arr(sn!("active"));
    let mut owned = cx.get_dict(sn!("_owned_a"));
    if cx.get_int(sn!("_owned_n")) != active.len() as i64 {
        owned.clear();
        let ents = cx.ents().clone();
        for idv in active.iter_shared() {
            let o = Ent(ents.get_or_nil(&idv).to::<VarDictionary>()).get(key!("owner"));
            list_at(&mut owned, &o).push(&idv);
        }
        cx.set(sn!("_owned_n"), &(active.len() as i64).to_variant());
    }
    let v = owned.get_or_nil(&slot.to_variant());
    if v.is_nil() {
        VarArray::new()
    } else {
        v.to::<VarArray>()
    }
}

/// `_own_add(e)`: e has just been put into `active`.
pub fn own_add(cx: &mut Ctx, e: &Ent) {
    let n = cx.get_int(sn!("_owned_n"));
    if n < 0 {
        return;
    }
    let id = e.id();
    let idv = id.to_variant();
    let mut owned = cx.get_dict(sn!("_owned_a"));
    let o = e.get(key!("owner"));
    let lv = owned.get_or_nil(&o);
    if lv.is_nil() {
        let mut l = VarArray::new();
        l.push(&idv);
        owned.set(&o, &l.to_variant());
    } else {
        let mut l = lv.to::<VarArray>();
        if l.is_empty() || l.at(l.len() - 1).to::<i64>() < id {
            l.push(&idv);
        } else {
            let at = l.bsearch(&idv);
            l.insert(at, &idv);
        }
    }
    cx.set(sn!("_owned_n"), &(n + 1).to_variant());
}

/// `_own_remove(e)`: e has just been taken out of `active` (or is about to change hands). True if it was listed.
pub fn own_remove(cx: &mut Ctx, e: &Ent) -> bool {
    let n = cx.get_int(sn!("_owned_n"));
    if n < 0 {
        return false;
    }
    let lv = cx.get_dict(sn!("_owned_a")).get_or_nil(&e.int_or(key!("owner"), 0).to_variant());
    if lv.is_nil() {
        return false;
    }
    let mut l = lv.to::<VarArray>();
    let id = e.id();
    let i = l.bsearch(&id.to_variant());
    if i >= l.len() || l.at(i).to::<i64>() != id {
        return false;
    }
    l.remove(i);
    cx.set(sn!("_owned_n"), &(n - 1).to_variant());
    true
}

/// `_cell_of(e)`: the wide cell e's centre is in.
pub fn cell_of(cx: &Ctx, e: &Ent) -> Variant {
    let c = core::center_milli(cx, e);
    v2(c.0 / (CELL * M), c.1 / (CELL * M))
}

/// `_index_add(e)`: a building or resource into the lists of what is where (and whose).
pub fn index_add(cx: &mut Ctx, e: &Ent) {
    let idv = e.get(key!("id"));
    if e.is_building() {
        let cell = cell_of(cx, e);
        list_at(&mut cx.get_dict(sn!("_bgrid")), &cell).push(&idv);
        list_at(&mut cx.get_dict(sn!("_owned_b")), &e.get(key!("owner"))).push(&idv);
        let bver = cx.get_int(sn!("_bver"));
        cx.set(sn!("_bver"), &(bver + 1).to_variant());
    } else if e.is_resource() {
        let rt = e.get(key!("rtype"));
        let mut rver = Ent(cx.get_dict(sn!("_rver")));
        let nv = rver.int_or(&rt, 0) + 1;
        rver.set_int(&rt, nv);
        let mut rgrid = cx.get_dict(sn!("_rgrid"));
        let cv = rgrid.get_or_nil(&rt);
        let mut cells = if cv.is_nil() {
            let d = VarDictionary::new();
            rgrid.set(&rt, &d.to_variant());
            d
        } else {
            cv.to::<VarDictionary>()
        };
        let cell = cell_of(cx, e);
        list_at(&mut cells, &cell).push(&idv);
    }
}

/// `_index_remove(e)`
pub fn index_remove(cx: &mut Ctx, e: &Ent) {
    let idv = e.get(key!("id"));
    if e.is_building() {
        let cell = cell_of(cx, e);
        let lv = cx.get_dict(sn!("_bgrid")).get_or_nil(&cell);
        if !lv.is_nil() {
            lv.to::<VarArray>().erase(&idv);
        }
        let ov = cx.get_dict(sn!("_owned_b")).get_or_nil(&e.get(key!("owner")));
        if !ov.is_nil() {
            ov.to::<VarArray>().erase(&idv);
        }
        let bver = cx.get_int(sn!("_bver"));
        cx.set(sn!("_bver"), &(bver + 1).to_variant());
    } else if e.is_resource() {
        let cv = cx.get_dict(sn!("_rgrid")).get_or_nil(&e.get(key!("rtype")));
        if !cv.is_nil() {
            let lv = cv.to::<VarDictionary>().get_or_nil(&cell_of(cx, e));
            if !lv.is_nil() {
                lv.to::<VarArray>().erase(&idv);
            }
        }
    }
}

/// `spawn_unit(slot, type, tx, ty)`
pub fn spawn_unit(cx: &mut Ctx, slot: i64, ty_name: &Variant, tx: i64, ty: i64) -> Ent {
    let mut e = Ent(VarDictionary::new());
    e.set(key!("k"), key!("u"));
    e.set(key!("type"), ty_name);
    e.set_int(key!("owner"), slot);
    e.set_int(key!("x"), tx * M + M / 2);
    e.set_int(key!("y"), ty * M + M / 2);
    e.set(key!("st"), key!("idle"));
    e.set_int(key!("tgt"), 0);
    e.set(key!("path"), &VarArray::new().to_variant());
    e.set_int(key!("pi"), 0);
    e.set(key!("goal"), &v2(tx, ty));
    e.set_int(key!("cd"), 0);
    e.set_int(key!("timer"), 0);
    e.set(key!("carry_t"), key!(""));
    e.set_int(key!("carry_n"), 0);
    e.set_int(key!("face"), 1);
    e.set_int(key!("act_tick"), -100);
    e.set_int(key!("heal_acc"), 0);
    e.set_bool(key!("waiting"), false);
    e.set(key!("bq"), &VarArray::new().to_variant()); // building sites still to build after the current one
    add(cx, &mut e);
    let hp = core::max_hp(cx, &e);
    e.set_int(key!("hp"), hp);
    // into the who-is-where grid straight away (it's only rebuilt every 4th tick): seen by everyone at once
    let mut grid = cx.get_dict(sn!("_grid"));
    if !grid.is_empty() {
        let cell = v2(e.x() / (CELL * M), e.y() / (CELL * M));
        list_at(&mut grid, &cell).push(&e.get(key!("id")));
        let mut gmask = Ent(cx.get_dict(sn!("_gmask")));
        let m = gmask.int_or(&cell, 0) | (1i64 << (slot + 1));
        gmask.set_int(&cell, m);
    }
    e
}

fn occ_at(cx: &Ctx, tx: i64, ty: i64) -> i64 {
    cx.get(sn!("occ")).to::<PackedInt32Array>().as_slice()[core::idx(cx, tx, ty) as usize] as i64
}

/// `spawn_building(slot, type, tx, ty, done)`: None when it can't stand there.
pub fn spawn_building(cx: &mut Ctx, slot: i64, ty_name: &Variant, tx: i64, ty: i64, done: bool) -> Option<Ent> {
    let d = Ent(cx.data().get_or_nil(key!("buildings")).to::<VarDictionary>().get_or_nil(ty_name).to::<VarDictionary>());
    let n = d.int_or(key!("size"), 1);
    let txv = tx.to_variant();
    let tyv = ty.to_variant();
    if d.flag(key!("bridge")) {
        if core::inb(cx, tx, ty) && cx.call(sn!("_fish_at"), &[txv.clone(), tyv.clone()]).booleanize() {
            // the fish scatter when a bridge goes over them
            let fish = Ent(cx.ents().get_or_nil(&occ_at(cx, tx, ty).to_variant()).to::<VarDictionary>());
            kill(cx, &fish);
        }
        if !(core::inb(cx, tx, ty)
            && cx.get(sn!("terrain")).to::<PackedByteArray>().as_slice()[core::idx(cx, tx, ty) as usize] == 3
            && occ_at(cx, tx, ty) == 0)
        {
            return None;
        }
    } else if !cx.call(sn!("area_free"), &[txv.clone(), tyv.clone(), n.to_variant()]).booleanize() {
        return None;
    }
    let mut e = Ent(VarDictionary::new());
    e.set(key!("k"), key!("b"));
    e.set(key!("type"), ty_name);
    e.set_int(key!("owner"), slot);
    e.set_int(key!("tx"), tx);
    e.set_int(key!("ty"), ty);
    e.set_bool(key!("done"), done);
    e.set_int(key!("prog"), 0);
    e.set(key!("queue"), &VarArray::new().to_variant());
    e.set_int(key!("qprog"), 0);
    e.set(key!("rally"), &v2(-1, -1));
    e.set_int(key!("cd"), 0);
    e.set_int(key!("amount"), 0);
    if d.has(key!("resource")) {
        let soil = cx.call(sn!("soil_of_area"), &[txv.clone(), tyv.clone(), n.to_variant()]);
        e.set(key!("soil"), &soil);
    }
    add(cx, &mut e);
    index_add(cx, &e);
    let id = e.id();
    if d.flag(key!("gate")) && slot >= 0 {
        let side = cx.call(sn!("side_of"), &[slot.to_variant()]);
        if !cx.get_dict(sn!("side_grids")).contains_key(&side) {
            cx.call(sn!("_new_side_grid"), &[side]);
        }
    }
    if d.flag(key!("needs_ruin")) {
        let rn = cx.call(sn!("ruin_for_outpost"), &[txv.clone(), tyv.clone()]).to::<VarDictionary>();
        if !rn.is_empty() {
            let mut rn = Ent(rn);
            rn.set_int(key!("site"), id);
            e.set(key!("ruin"), &rn.get(key!("id")));
        }
    }
    occupy(cx, tx, ty, n, id);
    nudge_units(cx, tx, ty, n);
    if done {
        let hp = core::max_hp(cx, &e);
        e.set_int(key!("hp"), hp);
        on_complete(cx, &mut e, false);
    } else {
        e.set_int(key!("hp"), 1);
    }
    Some(e)
}

/// `spawn_resource(type, tx, ty)`
pub fn spawn_resource(cx: &mut Ctx, ty_name: &Variant, tx: i64, ty: i64) -> Ent {
    let d = Ent(cx.data().get_or_nil(key!("resources")).to::<VarDictionary>().get_or_nil(ty_name).to::<VarDictionary>());
    let mut e = Ent(VarDictionary::new());
    e.set(key!("k"), key!("r"));
    e.set(key!("type"), ty_name);
    e.set_int(key!("owner"), -1);
    e.set_int(key!("tx"), tx);
    e.set_int(key!("ty"), ty);
    let rt = d.get(key!("type"));
    e.set(key!("rtype"), if rt.is_nil() { key!("wood") } else { &rt });
    let amount_mul = cx.get(sn!("amount_mul")).to::<f64>();
    e.set_int(key!("amount"), core::round_int(d.int_or(key!("amount"), 100) as f64 * amount_mul));
    e.set_int(key!("hp"), d.int_or(key!("hp"), 1));
    let sprites = d.get(key!("sprites"));
    let n_sprites = if sprites.is_nil() { 1 } else { sprites.to::<VarArray>().len() as i64 };
    let var = core::rand(cx, n_sprites);
    e.set_int(key!("var"), var);
    let hv = d.get(key!("huntable"));
    e.set(key!("alive"), &(if hv.is_nil() { false.to_variant() } else { hv }));
    add(cx, &mut e);
    index_add(cx, &e); // (mountains too, under "mountain": nobody gathers that, but it's how they're found to draw)
    occupy(cx, tx, ty, d.int_or(key!("size"), 1), e.id());
    e
}

/// `_nudge_units(tx, ty, n)`: units standing where a building has just been put step aside.
pub fn nudge_units(cx: &mut Ctx, tx: i64, ty: i64, n: i64) {
    let ents = cx.ents().clone();
    let active = cx.get_arr(sn!("active"));
    let mut moved = cx.get_arr(sn!("_moved"));
    for idv in active.iter_shared() {
        let mut e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if !e.is_unit() {
            continue;
        }
        let t = core::tile_of(&e);
        if t.0 >= tx && t.0 < tx + n && t.1 >= ty && t.1 < ty + n {
            let f = cx.call(sn!("nearest_free"), &[v2(t.0, t.1)]).to::<Vector2i>();
            e.set_int(key!("x"), f.x as i64 * M + M / 2);
            e.set_int(key!("y"), f.y as i64 * M + M / 2);
            e.set(key!("path"), &VarArray::new().to_variant());
            moved.push(&idv);
        }
    }
}

/// `_drown_on(b)`: a bridge piece has gone: everyone standing on it falls in.
pub fn drown_on(cx: &mut Ctx, b: &Ent) {
    let ents = cx.ents().clone();
    let at = (b.int(key!("tx")), b.int(key!("ty")));
    let tick = cx.tick();
    let mut lost: Vec<Ent> = Vec::new();
    for idv in cx.get_arr(sn!("active")).iter_shared() {
        let u = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if u.is_unit() && !u.flag(key!("garrisoned")) && core::tile_of(&u) == at && !u.is(key!("st"), key!("drown")) {
            lost.push(u);
        }
    }
    let mut splash = cx.get_arr(sn!("splash_fx"));
    let mut per: Vec<(i64, i64)> = Vec::new();
    for u in lost.iter_mut() {
        let mut fx = VarDictionary::new();
        fx.set(key!("x"), &u.x().to_variant());
        fx.set(key!("y"), &u.y().to_variant());
        fx.set(key!("tick"), &tick.to_variant());
        splash.push(&fx.to_variant());
        u.set(key!("st"), key!("drown"));
        u.set_int(key!("drown_at"), tick);
        u.set(key!("path"), &VarArray::new().to_variant());
        u.set_int(key!("tgt"), 0);
        u.set(key!("bq"), &VarArray::new().to_variant());
        u.set(key!("prev"), &VarDictionary::new().to_variant());
        let o = u.owner();
        if o >= 0 {
            match per.iter_mut().find(|p| p.0 == o) {
                Some(p) => p.1 += 1,
                None => per.push((o, 1)),
            }
        }
    }
    for (o, n) in per {
        if n > 1 {
            emit(cx, o, &format!("{n} of your people fell in the river when a bridge went down."));
        } else {
            emit(cx, o, "One of your people fell in the river when a bridge went down.");
        }
    }
    while splash.len() > 30 {
        splash.pop_front();
    }
}

/// `kill(e)`: takes e out of the game (e itself stays readable for whoever called).
pub fn kill(cx: &mut Ctx, e: &Ent) {
    let mut ents = cx.ents().clone();
    let idv = e.get(key!("id"));
    if !ents.contains_key(&idv) {
        return;
    }
    if let Some(s) = cx.slots() {
        s.drop_id(e.id());
    }
    ents.remove(&idv);
    let mut e = e.clone();
    // half a gate can't stand on its own: the other half goes too, once this one is fully removed
    let mate = Ent::from_variant(&ents.get_or_nil(&e.int_or(key!("pair"), 0).to_variant()));
    if let Some(m) = &mate {
        m.clone().erase(key!("pair"));
        e.erase(key!("pair"));
    }
    cx.get_arr(sn!("order")).erase(&idv);
    if !e.is_resource() {
        cx.get_arr(sn!("active")).erase(&idv);
        own_remove(cx, &e);
    }
    index_remove(cx, &e);
    let is_b = e.is_building();
    let owner = e.owner();
    if !e.is_unit() {
        let n = core::size_of(cx, &e);
        occupy(cx, e.int(key!("tx")), e.int(key!("ty")), n, 0);
        if is_b && core::bdef(cx, &e).flag(key!("bridge")) && e.flag(key!("done")) {
            drown_on(cx, &e); // the piece gives way: whoever was on it falls in and drowns
        }
    }
    if is_b && !e.arr(key!("garrison")).is_empty() {
        cx.call(sn!("eject"), &[e.var()]); // the tower falls: the archers climb out
    }
    if let Some(mut rn) = Ent::from_variant(&ents.get_or_nil(&e.int_or(key!("ruin"), 0).to_variant())) {
        rn.set_int(key!("site"), 0);
        if rn.int_or(key!("claim"), -1) == owner && owner >= 0 {
            rn.set_int(key!("claim"), -1);
            cx.call(sn!("recompute"), &[owner.to_variant()]);
            let rd = core::bdef(cx, &rn);
            let msg = format!(
                "Your Outpost fell: you lost the {} ({}).",
                text_or(&rd, key!("name"), key!("")),
                text_or(&rd.dict(key!("ruin")).expect("ruin def"), key!("bonus"), key!(""))
            );
            emit(cx, owner, &msg);
        }
    }
    if is_b && e.flag(key!("done")) && owner >= 0 {
        update_pop(cx);
    }
    if let Some(m) = mate {
        kill(cx, &m);
    }
}

/// `_spawn_gate(slot, type, tiles, done)`: both halves of a gate. Returns the first.
pub fn spawn_gate(cx: &mut Ctx, slot: i64, ty_name: &Variant, tiles: &VarArray, done: bool) -> Option<Ent> {
    let t0 = tiles.at(0).to::<Vector2i>();
    let t1 = tiles.at(1).to::<Vector2i>();
    for tv in tiles.iter_shared() {
        let t = tv.to::<Vector2i>();
        let w = cx.call(sn!("wall_piece_at"), &[slot.to_variant(), (t.x as i64).to_variant(), (t.y as i64).to_variant()]).to::<VarDictionary>();
        if !w.is_empty() {
            kill(cx, &Ent(w));
        }
    }
    let g0 = spawn_building(cx, slot, ty_name, t0.x as i64, t0.y as i64, done);
    let g1 = spawn_building(cx, slot, ty_name, t1.x as i64, t1.y as i64, done);
    // (gate_tiles only offers two tiles both halves fit on; the GDScript stops with an error otherwise)
    let (mut a, mut b) = (g0?, g1?);
    a.set(key!("pair"), &b.get(key!("id")));
    b.set(key!("pair"), &a.get(key!("id")));
    b.set_bool(key!("gfront"), true);
    let axis = if t1.x != t0.x { 0 } else { 1 };
    a.set_int(key!("gaxis"), axis);
    b.set_int(key!("gaxis"), axis);
    Some(a)
}

/// `_plunder(b)`: a storehouse or Village Center destroyed by an enemy: they carry off its share of the stock.
pub fn plunder(cx: &mut Ctx, b: &Ent) {
    let by = b.int_or(key!("killer"), -1);
    let owner_slot = b.owner();
    if by < 0 || owner_slot < 0 || by == owner_slot || !b.flag(key!("done"))
        || !cx.call(sn!("is_enemy"), &[by.to_variant(), owner_slot.to_variant()]).booleanize()
    {
        return;
    }
    let bd = core::bdef(cx, b);
    let drop = bd.arr(key!("dropoff"));
    if drop.is_empty() {
        return;
    }
    let share = cx.game().dict_or_empty(key!("plunder")).float_or(key!("share"), 1.0);
    let mut ores = cx.player(owner_slot).dict(key!("res")).expect("res");
    let taker = cx.player(by);
    let mut tres = taker.dict(key!("res")).expect("res");
    let mut got: Vec<(Variant, i64)> = Vec::new();
    for r in drop.iter_shared() {
        let stock = ores.int_or(&r, 0);
        let n = dropoffs_for(cx, owner_slot, &r).len() as i64;
        if stock <= 0 || n <= 0 {
            continue;
        }
        let amt = (stock as f64 * share / n as f64) as i64;
        if amt <= 0 {
            continue;
        }
        ores.set_int(&r, stock - amt);
        let have = tres.int_or(&r, 0);
        tres.set_int(&r, have + amt);
        match got.iter_mut().find(|g| g.0 == r) {
            Some(g) => g.1 = amt,
            None => got.push((r, amt)),
        }
    }
    if got.is_empty() {
        return;
    }
    let mut stats = taker.dict(key!("stats")).expect("stats");
    let mut pl = stats.dict_or_empty(key!("plundered"));
    for (r, amt) in &got {
        let v = pl.int_or(r, 0) + amt;
        pl.set_int(r, v);
    }
    stats.set(key!("plundered"), &pl.var());
    let txt = got.iter().map(|(r, amt)| format!("{} {}", amt, text(r))).collect::<Vec<_>>().join(", ");
    let nm = text_or(&bd, key!("name"), &b.get(key!("type")));
    emit(cx, by, &format!("You plundered their {nm}: {txt}!"));
    emit(cx, owner_slot, &format!("The enemy carried off {txt} from your {nm}."));
    let c = core::center_milli(cx, b);
    let mut fx = VarDictionary::new();
    fx.set(key!("x"), &c.0.to_variant());
    fx.set(key!("y"), &c.1.to_variant());
    fx.set(key!("tick"), &cx.tick().to_variant());
    fx.set(key!("text"), &GString::from(&format!("+{txt}")).to_variant());
    fx.set(key!("slot"), &by.to_variant());
    fx.set(key!("lost"), &GString::from(&format!("-{txt}")).to_variant());
    fx.set(key!("from"), &owner_slot.to_variant());
    let mut loot = cx.get_arr(sn!("loot_fx"));
    loot.push(&fx.to_variant());
    if loot.len() > 20 {
        loot.pop_front();
    }
}

/// `_count_death(t)`: the scoreboard: who killed what, who lost what.
pub fn count_death(cx: &mut Ctx, t: &Ent) {
    let by = t.int_or(key!("killer"), -1);
    let owner = t.owner();
    if t.is_unit() {
        stat_add(cx, owner, key!("units_lost"));
        if by >= 0 && by != owner {
            let what = if core::is_military(cx, t) { key!("troops_killed") } else { key!("villagers_killed") };
            stat_add(cx, by, what);
        }
    } else if t.is_building() && owner >= 0 {
        stat_add(cx, owner, key!("buildings_lost"));
        if by >= 0 && by != owner {
            stat_add(cx, by, key!("buildings_destroyed"));
        }
    }
}

/// `_on_complete(b, announce)`: a building is finished.
pub fn on_complete(cx: &mut Ctx, b: &mut Ent, announce: bool) {
    b.set_bool(key!("done"), true);
    let bver = cx.get_int(sn!("_bver"));
    cx.set(sn!("_bver"), &(bver + 1).to_variant());
    // finished: now it blocks the way (a bridge piece: now it can be walked on). Anyone standing where
    // it now stands is moved to the nearest free ground.
    let d = core::bdef(cx, b);
    let n = core::size_of(cx, b);
    let id = b.id();
    let owner = b.owner();
    occupy(cx, b.int(key!("tx")), b.int(key!("ty")), n, id);
    if !d.flag(key!("bridge")) && !d.flag(key!("walkable")) {
        push_out(cx, b);
    }
    if let Some(mut mate) = Ent::from_variant(&cx.ents().get_or_nil(&b.int_or(key!("pair"), 0).to_variant())) {
        if !mate.flag(key!("done")) {
            mate.set(key!("prog"), &b.get(key!("prog")));
            on_complete(cx, &mut mate, false);
        }
    }
    if announce {
        stat_add(cx, owner, key!("buildings_built"));
    }
    let hp = core::max_hp(cx, b);
    b.set_int(key!("hp"), hp);
    // an Outpost finished beside a ruin: its bonus is yours while the outpost stands
    if let Some(mut rn) = Ent::from_variant(&cx.ents().get_or_nil(&b.int_or(key!("ruin"), 0).to_variant())) {
        if owner >= 0 {
            rn.set_int(key!("claim"), owner);
            cx.call(sn!("recompute"), &[owner.to_variant()]);
            let rd = core::bdef(cx, &rn);
            let msg = format!(
                "Your Outpost claimed the {}: {}.",
                text_or(&rd, key!("name"), key!("")),
                text_or(&rd.dict(key!("ruin")).expect("ruin def"), key!("bonus"), key!(""))
            );
            emit(cx, owner, &msg);
        }
    }
    if d.has(key!("resource")) {
        let amount = core::round_int(core::stat(cx, b, key!("resource_amount"), 0.0));
        b.set_int(key!("amount"), amount);
    }
    update_pop_cap(cx, owner);
    let name = text_or(&d, key!("name"), &b.get(key!("type")));
    if announce && d.flag(key!("bridge")) {
        // a bridge is announced once, when its last piece is done
        if cx.call(sn!("_span_done"), &[b.var()]).booleanize() {
            emit(cx, owner, &format!("{name} finished: it can be crossed now."));
        }
    } else if announce {
        emit(cx, owner, &format!("{name} finished."));
    }
    // the Leader who founded a Village Center moves into it and leaves the map (unless more are queued for him)
    if d.flag(key!("is_capital")) && owner >= 0 {
        let ents = cx.ents().clone();
        for idv in cx.get_arr(sn!("active")).iter_shared() {
            let mut u = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
            if u.is_unit() && u.owner() == owner && u.is(key!("st"), key!("build")) && u.int_or(key!("tgt"), 0) == id
                && core::udef(cx, &u).arr(key!("tags")).contains(key!("leader"))
                && u.arr(key!("bq")).is_empty()
            {
                u.set(key!("st"), key!("retire"));
                u.set(key!("path"), &VarArray::new().to_variant());
                emit(cx, owner, &format!("Your Leader has settled into the {name}."));
            }
        }
    }
}

/// `_push_out(b)`: units standing inside a building that has just been finished step out to the nearest free tile.
pub fn push_out(cx: &mut Ctx, b: &Ent) {
    // (who might be standing there: the units in the wide cells around it, and those that have appeared
    // or been put somewhere since the cells were last filled)
    let n = core::size_of(cx, b);
    let tx = b.int(key!("tx"));
    let ty = b.int(key!("ty"));
    let grid = cx.get_dict(sn!("_grid"));
    let mut moved = cx.get_arr(sn!("_moved"));
    let mut near: Vec<Variant> = Vec::new();
    let mut seen: std::collections::HashSet<i64> = std::collections::HashSet::new();
    for gy in ((ty - 3) / CELL - if ty < 3 { 1 } else { 0 })..((ty + n + 3) / CELL + 1) {
        for gx in ((tx - 3) / CELL - if tx < 3 { 1 } else { 0 })..((tx + n + 3) / CELL + 1) {
            let lv = grid.get_or_nil(&v2(gx, gy));
            if !lv.is_nil() {
                for idv in lv.to::<VarArray>().iter_shared() {
                    if seen.insert(idv.to::<i64>()) {
                        near.push(idv);
                    }
                }
            }
        }
    }
    for idv in moved.iter_shared() {
        if seen.insert(idv.to::<i64>()) {
            near.push(idv);
        }
    }
    let (x0, y0, x1, y1) = (tx * M, ty * M, (tx + n) * M, (ty + n) * M);
    let ents = cx.ents().clone();
    for idv in near {
        let Some(mut u) = Ent::from_variant(&ents.get_or_nil(&idv)) else { continue };
        if !u.is_unit() || u.flag(key!("garrisoned")) {
            continue;
        }
        let (ux, uy) = (u.x(), u.y());
        if ux < x0 || uy < y0 || ux >= x1 || uy >= y1 {
            continue;
        }
        let t = core::tile_of(&u);
        let to = cx.call(sn!("nearest_free"), &[v2(t.0, t.1), 12i64.to_variant(), u.get(key!("owner"))]).to::<Vector2i>();
        if (to.x as i64, to.y as i64) == t {
            continue;
        }
        u.set_int(key!("x"), to.x as i64 * M + M / 2);
        u.set_int(key!("y"), to.y as i64 * M + M / 2);
        u.set(key!("path"), &VarArray::new().to_variant());
        moved.push(&idv);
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
    #[func]
    fn add(&self, sim: Gd<RefCounted>, e: VarDictionary) -> VarDictionary {
        let mut e = Ent(e);
        add(&mut Ctx::new(sim), &mut e);
        e.0
    }

    #[func]
    fn owned_active(&self, sim: Gd<RefCounted>, slot: i64) -> VarArray {
        owned_active(&mut Ctx::new(sim), slot)
    }

    #[func]
    fn own_add(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        own_add(&mut Ctx::new(sim), &Ent(e));
    }

    #[func]
    fn own_remove(&self, sim: Gd<RefCounted>, e: VarDictionary) -> bool {
        own_remove(&mut Ctx::new(sim), &Ent(e))
    }

    #[func]
    fn index_add(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        index_add(&mut Ctx::new(sim), &Ent(e));
    }

    #[func]
    fn index_remove(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        index_remove(&mut Ctx::new(sim), &Ent(e));
    }

    #[func]
    fn spawn_unit(&self, sim: Gd<RefCounted>, slot: i64, type_name: Variant, tx: i64, ty: i64) -> VarDictionary {
        spawn_unit(&mut Ctx::new(sim), slot, &type_name, tx, ty).0
    }

    #[func]
    fn spawn_building(&self, sim: Gd<RefCounted>, slot: i64, type_name: Variant, tx: i64, ty: i64, done: bool) -> VarDictionary {
        spawn_building(&mut Ctx::new(sim), slot, &type_name, tx, ty, done).map(|e| e.0).unwrap_or_default()
    }

    #[func]
    fn spawn_resource(&self, sim: Gd<RefCounted>, type_name: Variant, tx: i64, ty: i64) -> VarDictionary {
        spawn_resource(&mut Ctx::new(sim), &type_name, tx, ty).0
    }

    #[func]
    fn nudge_units(&self, sim: Gd<RefCounted>, tx: i64, ty: i64, n: i64) {
        nudge_units(&mut Ctx::new(sim), tx, ty, n);
    }

    #[func]
    fn drown_on(&self, sim: Gd<RefCounted>, b: VarDictionary) {
        drown_on(&mut Ctx::new(sim), &Ent(b));
    }

    #[func]
    fn kill(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        kill(&mut Ctx::new(sim), &Ent(e));
    }

    #[func]
    fn spawn_gate(&self, sim: Gd<RefCounted>, slot: i64, type_name: Variant, tiles: VarArray, done: bool) -> VarDictionary {
        spawn_gate(&mut Ctx::new(sim), slot, &type_name, &tiles, done).map(|e| e.0).unwrap_or_default()
    }

    #[func]
    fn plunder(&self, sim: Gd<RefCounted>, b: VarDictionary) {
        plunder(&mut Ctx::new(sim), &Ent(b));
    }

    #[func]
    fn count_death(&self, sim: Gd<RefCounted>, t: VarDictionary) {
        count_death(&mut Ctx::new(sim), &Ent(t));
    }

    #[func]
    fn on_complete(&self, sim: Gd<RefCounted>, b: VarDictionary, announce: bool) {
        on_complete(&mut Ctx::new(sim), &mut Ent(b), announce);
    }

    #[func]
    fn push_out(&self, sim: Gd<RefCounted>, b: VarDictionary) {
        push_out(&mut Ctx::new(sim), &Ent(b));
    }
}
