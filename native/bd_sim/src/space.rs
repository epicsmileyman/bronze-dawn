//! scripts/sim/sim_space.gd in Rust. Class: BdSpace (GDScript: `_n_space`, null when not loaded or switched off).
//! What must stay the same: native/spec/space.md.
//! Ported: grid_for, walkable_for, walkable, nearest_free, area_free, _build_grid, units_near.
//! Switched on in sim_space.gd: area_free, nearest_free, _build_grid, units_near (17-35% quicker, nat_micro).
//! grid_for / walkable_for / walkable: Rust versions for the Rust callers only; from GDScript they were 2x slower
//! (one engine call each, plus the call into Rust), so GDScript keeps its own.
//! Not ported (engine-bound or rare): _occupy, _tile_solid, _new_side_grid, _span_done, the rule helpers.
use crate::store::*;
use crate::{core, key, sn};
use godot::prelude::*;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdSpace {
    base: Base<RefCounted>,
}

#[godot_api]
impl BdSpace {
    #[func]
    fn grid_for(&self, sim: Gd<RefCounted>, slot: i64) -> Variant {
        grid_for(&Ctx::new(sim), slot)
    }
    #[func]
    fn walkable_for(&self, sim: Gd<RefCounted>, slot: i64, t: Vector2i) -> bool {
        walkable_for(&Ctx::new(sim), slot, t)
    }
    #[func]
    fn walkable(&self, sim: Gd<RefCounted>, t: Vector2i) -> bool {
        walkable(&Ctx::new(sim), t)
    }
    #[func]
    fn nearest_free(&self, sim: Gd<RefCounted>, from: Vector2i, max_r: i64, slot: i64) -> Vector2i {
        nearest_free(&Ctx::new(sim), from, max_r, slot)
    }
    #[func]
    fn area_free(&self, sim: Gd<RefCounted>, tx: i64, ty: i64, n: i64) -> bool {
        area_free(&Ctx::new(sim), tx, ty, n)
    }
    #[func]
    fn build_grid(&self, sim: Gd<RefCounted>) {
        build_grid(&mut Ctx::new(sim));
    }
    #[func]
    fn units_near(&self, sim: Gd<RefCounted>, c: Vector2i, r: i64) -> VarArray {
        units_near(&Ctx::new(sim), c, r)
    }
}

/// sim.gd `side_of(slot)`: the team (> 0), or -1 - slot for a player on their own.
#[inline]
fn side_of(cx: &Ctx, slot: i64) -> i64 {
    let t = cx.player(slot).int(key!("team"));
    if t > 0 {
        t
    } else {
        -1 - slot
    }
}

/// `grid_for(slot)`: the AStarGrid2D this player's units find their way on (as a Variant).
pub fn grid_for(cx: &Ctx, slot: i64) -> Variant {
    let astar = cx.get(sn!("astar"));
    if slot < 0 {
        return astar;
    }
    let sides = cx.get_dict(sn!("side_grids"));
    if sides.is_empty() {
        return astar;
    }
    let g = sides.get_or_nil(&side_of(cx, slot).to_variant());
    if g.is_nil() {
        astar
    } else {
        g
    }
}

#[inline]
pub fn solid(grid: &Variant, t: Vector2i) -> bool {
    grid.call(sn!("is_point_solid"), &[t.to_variant()]).to::<bool>()
}

/// `walkable_for(slot, t)`
#[inline]
pub fn walkable_for(cx: &Ctx, slot: i64, t: Vector2i) -> bool {
    core::inb(cx, t.x as i64, t.y as i64) && !solid(&grid_for(cx, slot), t)
}

/// `walkable(t)`: on the shared grid
#[inline]
pub fn walkable(cx: &Ctx, t: Vector2i) -> bool {
    core::inb(cx, t.x as i64, t.y as i64) && !solid(&cx.get(sn!("astar")), t)
}

/// `nearest_free(from, max_r, slot)`: rings outwards, dy outer, dx inner; the first walkable tile.
pub fn nearest_free(cx: &Ctx, from: Vector2i, max_r: i64, slot: i64) -> Vector2i {
    // (one grid for the whole search: grid_for gives the same grid for every tile)
    let grid = if slot >= 0 { grid_for(cx, slot) } else { cx.get(sn!("astar")) };
    let ok = |t: Vector2i| core::inb(cx, t.x as i64, t.y as i64) && !solid(&grid, t);
    if ok(from) {
        return from;
    }
    for r in 1..=max_r {
        for dy in -r..=r {
            for dx in -r..=r {
                if dx.abs().max(dy.abs()) != r {
                    continue;
                }
                let t = Vector2i::new(from.x + dx as i32, from.y + dy as i32);
                if ok(t) {
                    return t;
                }
            }
        }
    }
    from
}

/// `area_free(tx, ty, n)`: the n*n square on the map, dry and empty.
pub fn area_free(cx: &Ctx, tx: i64, ty: i64, n: i64) -> bool {
    let terrain = cx.get(sn!("terrain")).to::<PackedByteArray>();
    let occ = cx.get(sn!("occ")).to::<PackedInt32Array>();
    let (t, o) = (terrain.as_slice(), occ.as_slice());
    for y in ty..ty + n {
        for x in tx..tx + n {
            if !core::inb(cx, x, y) {
                return false;
            }
            let i = core::idx(cx, x, y) as usize;
            if t[i] == 3 || o[i] != 0 {
                return false;
            }
        }
    }
    true
}

/// `_build_grid()`: who is where (cells of CELL tiles), soldiers per player, attackers per target, and who
/// works which field (claims, earlier claimants first). See space.md.
pub fn build_grid(cx: &mut Ctx) {
    let tick = cx.tick();
    let mut grid = cx.get_dict(sn!("_grid"));
    if tick % 300 == 0 {
        grid.clear();
    } else {
        for (_, v) in grid.iter_shared() {
            v.to::<VarArray>().clear();
        }
    }
    let mut gmask = cx.get_dict(sn!("_gmask"));
    gmask.clear();
    cx.get_arr(sn!("_moved")).clear();
    cx.set(sn!("_grid_tick"), &tick.to_variant());
    let old_claims = cx.get_dict(sn!("claims"));
    let mut claims = VarDictionary::new();
    cx.set(sn!("claims"), &claims.to_variant());
    let mut mil_count = cx.get_dict(sn!("mil_count"));
    mil_count.clear();
    let mut attackers = cx.get_dict(sn!("attackers"));
    attackers.clear();
    let cm = CELL * M;
    let active = cx.get_arr(sn!("active"));
    let ents = cx.ents().clone();
    // (counted here, written to the game's dictionaries at the end in the order their keys first came
    // up: the same dictionaries the GDScript's inserts make, with far fewer calls into Godot)
    let mut cells: std::collections::HashMap<(i64, i64), (VarArray, i64)> = std::collections::HashMap::new();
    let mut cell_order: Vec<(i64, i64)> = Vec::new();
    let mut mil: Vec<(i64, i64)> = Vec::new();
    let mut att: Vec<(Variant, i64)> = Vec::new();
    let mut att_index: std::collections::HashMap<i64, usize> = std::collections::HashMap::new();
    let mut cl_index: std::collections::HashMap<i64, usize> = std::collections::HashMap::new();
    let mut cl_list: Vec<(Variant, VarArray)> = Vec::new();
    for idv in active.iter_shared() {
        let mut e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if !is_str(&e.get(key!("k")).to::<GString>(), "u") {
            continue;
        }
        let mv = e.get(key!("mil"));
        let m = if mv.is_nil() {
            let m = core::is_military(cx, &e);
            e.set_bool(key!("mil"), m);
            m
        } else {
            mv.booleanize()
        };
        let o = e.owner();
        let stg = e.get(key!("st")).to::<GString>();
        let st = stg.chars();
        if m {
            match mil.iter_mut().find(|(k, _)| *k == o) {
                Some((_, c)) => *c += 1,
                None => mil.push((o, 1)),
            }
            if is_chars(st, "attack") {
                let at = e.get(key!("tgt"));
                let ak = at.to::<i64>();
                match att_index.get(&ak) {
                    Some(&i) => att[i].1 += 1,
                    None => {
                        att_index.insert(ak, att.len());
                        att.push((at, 1));
                    }
                }
            }
        }
        if is_chars(st, "gather") || is_chars(st, "return") || is_chars(st, "craft") {
            let tid = e.get(key!("tgt"));
            if let Some(tg) = Ent::from_variant(&ents.get_or_nil(&tid)) {
                if tg.is_building() {
                    let ti = tid.to::<i64>();
                    match cl_index.get(&ti) {
                        Some(&i) => cl_list[i].1.push(&idv),
                        None => {
                            let mut a = VarArray::new();
                            a.push(&idv);
                            cl_index.insert(ti, cl_list.len());
                            cl_list.push((tid, a));
                        }
                    }
                }
            }
        }
        let k = (e.x() / cm, e.y() / cm);
        match cells.get_mut(&k) {
            Some((a, mask)) => {
                a.push(&idv);
                *mask |= 1i64 << (o + 1);
            }
            None => {
                let kv = Vector2i::new(k.0 as i32, k.1 as i32).to_variant();
                let cell = grid.get_or_nil(&kv);
                let mut a = if cell.is_nil() {
                    let a = VarArray::new();
                    grid.set(&kv, &a.to_variant());
                    a
                } else {
                    cell.to::<VarArray>()
                };
                a.push(&idv);
                cells.insert(k, (a, 1i64 << (o + 1)));
                cell_order.push(k);
            }
        }
    }
    for k in cell_order {
        let mask = cells[&k].1;
        gmask.set(&Vector2i::new(k.0 as i32, k.1 as i32).to_variant(), &mask.to_variant());
    }
    for (o, c) in mil {
        mil_count.set(&o.to_variant(), &c.to_variant());
    }
    for (at, c) in att {
        attackers.set(&at, &c.to_variant());
    }
    for (tid, a) in cl_list {
        claims.set(&tid, &a.to_variant());
    }
    // whoever already had a place at a field keeps it: earlier claimants first, newcomers after them
    let tgts: Vec<(Variant, Variant)> = claims.iter_shared().collect();
    for (tgt, nowv) in tgts {
        let now = nowv.to::<VarArray>();
        let bv = old_claims.get_or_nil(&tgt);
        if now.len() < 2 || bv.is_nil() {
            continue;
        }
        let before = bv.to::<VarArray>();
        if before.is_empty() {
            continue;
        }
        let mut keep = VarArray::new();
        for i in before.iter_shared() {
            if now.contains(&i) {
                keep.push(&i);
            }
        }
        if keep.len() == now.len() && keep == now {
            continue;
        }
        for i in now.iter_shared() {
            if !keep.contains(&i) {
                keep.push(&i);
            }
        }
        claims.set(&tgt, &keep.to_variant());
    }
}

#[inline]
fn is_chars(c: &[char], s: &str) -> bool {
    c.len() == s.len() && c.iter().copied().eq(s.chars())
}

#[inline]
fn is_str(g: &GString, s: &str) -> bool {
    is_chars(g.chars(), s)
}

/// `units_near(c, r)`: ids of units within r milli-tiles (square, strict) of c, cell by cell.
pub fn units_near(cx: &Ctx, c: Vector2i, r: i64) -> VarArray {
    let mut out = VarArray::new();
    let cell = CELL * M;
    let grid = cx.get_dict(sn!("_grid"));
    let (cxm, cym) = (c.x as i64, c.y as i64);
    for gy in (cym - r) / cell..(cym + r) / cell + 1 {
        for gx in (cxm - r) / cell..(cxm + r) / cell + 1 {
            let l = grid.get_or_nil(&Vector2i::new(gx as i32, gy as i32).to_variant());
            if l.is_nil() {
                continue;
            }
            for id in l.to::<VarArray>().iter_shared() {
                if let Some(u) = cx.ent_v(&id) {
                    if (u.x() - cxm).abs() < r && (u.y() - cym).abs() < r {
                        out.push(&id);
                    }
                }
            }
        }
    }
    out
}
