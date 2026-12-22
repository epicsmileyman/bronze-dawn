//! The screen's own loops over the game's things: the top bar's head count (scripts/ui/hud_top.gd `_census`) and
//! the fog of war (scripts/game/vision.gd `_run_pass`, `update_view`). They only read the game; each GDScript
//! function stays beside its call as the fallback and must give the same (tests/suite/view_native_qa).
use crate::core::{isqrt, udef};
use crate::key;
use crate::store::{ent_in, int_at, Ctx, Ent, CELL, M};
use godot::prelude::*;

const FOG_CELL: i64 = 4; // vision.gd CELL

/// Things told apart by a text (a unit's type, a resource's name), in the order they first turn up.
struct Names<T>(Vec<(Variant, T)>);
impl<T> Names<T> {
    fn at(&mut self, k: &Variant, make: impl FnOnce() -> T) -> &mut T {
        let i = match self.0.iter().position(|n| n.0 == *k) {
            Some(i) => i,
            None => {
                self.0.push((k.clone(), make()));
                self.0.len() - 1
            }
        };
        &mut self.0[i].1
    }
}

fn counts(n: Names<i64>) -> Variant {
    let mut d = VarDictionary::new();
    for (k, v) in n.0 {
        d.set(&k, &v.to_variant());
    }
    d.to_variant()
}

/// hud_top.gd `_census`: `ids`: my things (or everyone's).
pub fn census(cx: &Ctx, ids: &VarArray, mine: i64) -> VarDictionary {
    struct Kind {
        n: i64,
        carries: bool,
        soldier: bool,
    }
    let mut kinds: Names<Kind> = Names(Vec::new());
    let mut on: Names<i64> = Names(Vec::new());
    let mut idle = VarArray::new();
    let (mut vills, mut soldiers, mut cold) = (0i64, 0i64, 0i64);
    for i in 0..ids.len() {
        let id = int_at(ids, i);
        let Some(e) = cx.ent(id) else { continue };
        if e.owner() != mine || !e.is_unit() {
            continue;
        }
        let k = kinds.at(&e.get(key!("type")), || Kind { n: 0, carries: udef(cx, &e).int_or(key!("carry"), 0) > 0, soldier: crate::core::is_military(cx, &e) });
        k.n += 1;
        if k.carries {
            vills += 1;
            if e.is(key!("st"), key!("idle")) {
                idle.push(&id.to_variant());
            } else if e.is(key!("st"), key!("gather")) || e.is(key!("st"), key!("return")) {
                let rt = match cx.ent(e.int_or(key!("tgt"), 0)) {
                    Some(t) if t.is_resource() => t.get(key!("rtype")),
                    Some(t) => GString::from(&crate::economy::rtype(cx, &t).stringify()).to_variant(),
                    None => e.get(key!("carry_t")).stringify().to_variant(),
                };
                *on.at(&rt, || 0) += 1;
            }
        }
        soldiers += k.soldier as i64;
        cold += e.flag(key!("cold")) as i64;
    }
    let mut d = VarDictionary::new();
    d.set(key!("groups"), &counts(Names(kinds.0.into_iter().map(|(k, v)| (k, v.n)).collect())));
    d.set(key!("on"), &counts(on));
    d.set(key!("idle"), &idle.to_variant());
    d.set(key!("vills"), &vills.to_variant());
    d.set(key!("soldiers"), &soldiers.to_variant());
    d.set(key!("cold"), &cold.to_variant());
    d
}

/// How far each kind of unit sees, and each finished kind of building with half its size (vision.gd `_sights`).
struct Sights {
    units: Vec<(Variant, i64)>,
    buildings: Vec<(Variant, i64, i64)>,
}
impl Sights {
    fn new(about: &Ent) -> Sights {
        let u = about.dict_or_empty(key!("sight"));
        let b = about.dict_or_empty(key!("bsight"));
        Sights {
            units: u.0.iter_shared().map(|(k, v)| (k, v.to::<i64>())).collect(),
            buildings: b.0.iter_shared().map(|(k, v)| { let v = v.to::<Vector2i>(); (k, v.x as i64, v.y as i64) }).collect(),
        }
    }
    /// Where it looks from and how far: (tile x, tile y, tiles). None: it sees nothing.
    /// (Its kind is looked for from the last one found on: a crowd is mostly one kind after another.)
    #[inline]
    fn of(&self, e: &Ent, last: &mut (usize, usize)) -> Option<(i64, i64, i64)> {
        let t = e.get(key!("type"));
        if e.is_unit() {
            if !self.units.get(last.0).is_some_and(|k| k.0 == t) {
                last.0 = self.units.iter().position(|k| k.0 == t)?;
            }
            let r = self.units[last.0].1;
            return (r > 0).then(|| (e.x() / M, e.y() / M, r));
        }
        if !e.is_building() || !e.flag(key!("done")) {
            return None; // (a site going up sees nothing)
        }
        if !self.buildings.get(last.1).is_some_and(|k| k.0 == t) {
            last.1 = self.buildings.iter().position(|k| k.0 == t)?;
        }
        let (_, r, half) = self.buildings[last.1];
        (r > 0).then(|| (e.int(key!("tx")) + half, e.int(key!("ty")) + half, r))
    }
}

fn friends(about: &Ent) -> Vec<i64> {
    about.0.get_or_nil(key!("friends")).to::<VarDictionary>().keys_shared().map(|k| k.to::<i64>()).collect()
}

/// vision.gd `_run_pass`, whole: [which coarse cells are in sight, the tiles newly explored].
pub fn fog_pass(cx: &Ctx, about: &Ent) -> VarArray {
    let n = cx.n();
    let cl = about.int(key!("cells"));
    let left = about.get(key!("cell_left")).to::<PackedInt32Array>();
    let left = left.as_slice();
    let mut explored = about.get(key!("explored")).to::<PackedByteArray>().to_vec();
    let mut seen = vec![0u8; (cl * cl) as usize];
    let mut fresh: Vec<i32> = Vec::new();
    let friends = friends(about);
    let sights = Sights::new(about);
    let mut last = (0, 0);
    let ids = about.arr(key!("ids"));
    let mut spots: Vec<(i64, i64, i64)> = Vec::new();
    for i in 0..ids.len() {
        if let Some(e) = cx.ent(int_at(&ids, i)) {
            if friends.contains(&e.owner()) {
                spots.extend(sights.of(&e, &mut last));
            }
        }
    }
    spots.sort_unstable(); // (a crowd stands on few tiles)
    spots.dedup();
    let cell = |v: i64| (v / FOG_CELL).clamp(0, cl - 1);
    for (tx, ty, r) in spots {
        let (c0x, c0y, c1x, c1y) = (cell(tx - r), cell(ty - r), cell(tx + r), cell(ty + r));
        let mut to_find = 0i64;
        for cy in c0y..=c1y {
            for c in (cy * cl + c0x)..=(cy * cl + c1x) {
                seen[c as usize] = 1;
                to_find += left[c as usize] as i64;
            }
        }
        if to_find == 0 {
            continue;
        }
        for y in (ty - r).max(0)..=(ty + r).min(n - 1) {
            for x in (tx - r).max(0)..=(tx + r).min(n - 1) {
                let j = (y * n + x) as usize;
                if explored[j] == 0 && (x - tx) * (x - tx) + (y - ty) * (y - ty) <= r * r {
                    explored[j] = 1;
                    fresh.push(j as i32);
                }
            }
        }
    }
    varray![&PackedByteArray::from(seen).to_variant(), &PackedInt32Array::from(fresh).to_variant()]
}

/// vision.gd `update_view`'s work: what of ours sees into the part of the map on screen, and that part's fog.
/// [signature] when nothing changed since `sig`; else [signature, vis, fog_bytes, the tiles in sight].
pub fn fog_view(cx: &Ctx, about: &Ent) -> VarArray {
    let n = cx.n();
    let (x0, y0, x1, y1) = (about.int(key!("x0")), about.int(key!("y0")), about.int(key!("x1")), about.int(key!("y1")));
    let reach = 16;
    let friends = friends(about);
    let sights = Sights::new(about);
    let mut last = (0, 0);
    let grid = cx.get_dict(crate::sn!("_grid"));
    let mut srcs: Vec<(i64, i64, i64)> = Vec::new();
    for gy in (y0 - reach) / CELL - 1..(y1 + reach) / CELL + 2 {
        for gx in (x0 - reach) / CELL - 1..(x1 + reach) / CELL + 2 {
            let Some(ids) = grid.get(&Vector2i::new(gx as i32, gy as i32).to_variant()) else { continue };
            let Ok(ids) = ids.try_to::<VarArray>() else { continue };
            for i in 0..ids.len() {
                if let Some(e) = ent_in(cx.ents(), int_at(&ids, i)) {
                    if friends.contains(&e.owner()) {
                        srcs.extend(sights.of(&e, &mut last));
                    }
                }
            }
        }
    }
    for list in about.arr(key!("buildings")).iter_shared() {
        let list = list.to::<VarArray>();
        for i in 0..list.len() {
            if let Some(b) = cx.ent(int_at(&list, i)) {
                srcs.extend(sights.of(&b, &mut last));
            }
        }
    }
    srcs.sort_unstable();
    srcs.dedup();
    let mut sig = 0xcbf2_9ce4_8422_2325u64;
    for v in [x0, y0, x1, y1].into_iter().chain(srcs.iter().flat_map(|s| [s.0, s.1, s.2])) {
        sig = (sig ^ v as u64).wrapping_mul(0x100_0000_01b3);
    }
    let sig = (sig >> 1) as i64;
    if sig == about.int(key!("sig")) {
        return varray![&sig.to_variant()];
    }
    let mut vis = about.get(key!("vis")).to::<PackedByteArray>();
    let mut fog = about.get(key!("fog_bytes")).to::<PackedByteArray>();
    let explored = about.get(key!("explored")).to::<PackedByteArray>();
    let (dim, dark) = (about.int(key!("dim")) as u8, about.int(key!("dark")) as u8);
    let mut lit: Vec<i32> = Vec::new();
    {
        let (vis, fog, explored) = (vis.as_mut_slice(), fog.as_mut_slice(), explored.as_slice());
        for &i in about.get(key!("list")).to::<PackedInt32Array>().as_slice() {
            let i = i as usize;
            vis[i] = 0;
            fog[i * 2 + 1] = if explored[i] == 1 { dim } else { dark };
        }
        // (each circle is one span a row; for each tile the furthest that a span starting there reaches)
        let (w, h) = (x1 - x0 + 1, y1 - y0 + 1);
        let mut ends = vec![-1i32; (w * h) as usize];
        for (kx, ky, r) in srcs {
            for y in (ky - r).max(y0)..=(ky + r).min(y1) {
                let half = isqrt(r * r - (y - ky) * (y - ky));
                let (a, z) = ((kx - half).max(x0) - x0, (kx + half).min(x1) - x0);
                if a <= z {
                    let at = &mut ends[((y - y0) * w + a) as usize];
                    *at = (*at).max(z as i32);
                }
            }
        }
        for ry in 0..h {
            let mut cur = -1i32;
            for xx in 0..w {
                cur = cur.max(ends[(ry * w + xx) as usize]);
                if xx as i32 <= cur {
                    let i = ((ry + y0) * n + x0 + xx) as usize;
                    vis[i] = 1;
                    fog[i * 2 + 1] = 0;
                    lit.push(i as i32);
                }
            }
        }
    }
    varray![&sig.to_variant(), &vis.to_variant(), &fog.to_variant(), &PackedInt32Array::from(lit).to_variant()]
}
