//! Drawing, not the simulation: the jobs that come round a few times a second and go through hundreds or
//! thousands of units each time: the fog of war (scripts/game/vision.gd), the map in the corner
//! (scripts/ui/minimap.gd), the top bar's counting (scripts/ui/hud_top.gd) and the lists of buildings with a
//! bar over them (scripts/game/game_overlay.gd). As draw.rs: one call in with a table of everything needed,
//! packed arrays out; the game is only READ. The GDScript stays as the reference and the fallback
//! (tests/suite/view_native_qa compares the two).
use crate::draw::{bools, st_of, within, Fx, Map, Names, Set, St, HALF_H, HALF_W};
use crate::key;
use crate::store::*;
use godot::classes::RefCounted;
use godot::prelude::*;
use std::hash::Hasher;

/// Goes up when a call here changes shape (scripts/game/vision.gd VIEW_ABI must match).
const VIEW_ABI: i64 = 1;
const VCELL: i64 = 4; // vision.gd's CELL

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdView {
    base: Base<RefCounted>,
    last: Map<i64, (i64, i64, i64)>, // thing -> the tile it last revealed from, and how far it saw (vision.gd `_last_tile`)
}

#[godot_api]
impl BdView {
    #[func]
    fn abi(&self) -> i64 {
        VIEW_ABI
    }
    /// `_run_pass` of vision.gd, the whole of it. False: nothing was done.
    #[func]
    fn fog_pass(&mut self, job: VarDictionary) -> bool {
        fog_pass(&Ent(job), &mut self.last).is_some()
    }
    /// `update_view` of vision.gd from the units on. False: nothing was done.
    #[func]
    fn fog_view(&self, job: VarDictionary) -> bool {
        fog_view(&Ent(job)).is_some()
    }
    /// The map's buildings and units as triangles (minimap.gd `_gather` and the rectangles `_draw_inner` makes of it).
    #[func]
    fn map_shapes(&self, job: VarDictionary) -> bool {
        map_shapes(&Ent(job)).is_some()
    }
    /// `_census` of hud_top.gd.
    #[func]
    fn census(&self, job: VarDictionary) -> bool {
        census(&Ent(job)).is_some()
    }
    /// The units on screen, and which of them struck or worked since `last` (game_input.gd `_screen_sounds`).
    #[func]
    fn near(&self, job: VarDictionary) -> bool {
        near(&Ent(job)).is_some()
    }
    /// `_overlay_lists` of game_overlay.gd.
    #[func]
    fn bar_lists(&self, job: VarDictionary) -> bool {
        bar_lists(&Ent(job)).is_some()
    }
}

fn bytes(job: &Ent, k: &Variant) -> Option<PackedByteArray> {
    job.get(k).try_to::<PackedByteArray>().ok()
}

fn list(v: Variant) -> Option<Vec<i64>> {
    Some(ints_any(&v.try_to::<AnyArray>().ok()?))
}

/// How far things see: units by type, finished buildings by type with their size.
struct Sight {
    names: Names,
    units: Ent,
    blds: Ent,
    u: Map<u32, i64>,
    b: Map<u32, (i64, i64)>,
}

impl Sight {
    fn of(job: &Ent) -> Option<Sight> {
        Some(Sight { names: Names::default(), units: job.dict(key!("usight"))?, blds: job.dict(key!("bsight"))?, u: Map::default(), b: Map::default() })
    }
    fn unit(&mut self, e: &Ent) -> i64 {
        let tv = e.get(key!("type"));
        let t = self.names.of(&tv);
        let units = &self.units;
        *self.u.entry(t).or_insert_with(|| units.int_or(&tv, 0))
    }
    /// (how far, size); a site going up sees nothing
    fn building(&mut self, e: &Ent) -> (i64, i64) {
        let tv = e.get(key!("type"));
        let t = self.names.of(&tv);
        let blds = &self.blds;
        let (r, n) = *self.b.entry(t).or_insert_with(|| match blds.get(&tv).try_to::<Vector2i>() {
            Ok(v) => (v.x as i64, v.y as i64),
            Err(_) => (0, 1),
        });
        (if e.flag(key!("done")) { r } else { 0 }, n)
    }
    /// Where a thing looks from (tiles) and how far.
    fn from(&mut self, e: &Ent) -> (i64, i64, i64) {
        if e.is_unit() {
            (e.x() / M, e.y() / M, self.unit(e))
        } else {
            let (r, n) = self.building(e);
            (e.int(key!("tx")) + n / 2, e.int(key!("ty")) + n / 2, r)
        }
    }
}

fn fog_pass(job: &Ent, last: &mut Map<i64, (i64, i64, i64)>) -> Option<()> {
    let ents = job.dict(key!("ents"))?.0;
    let friends = bools(job.get(key!("friends")))?;
    let n = job.int_or(key!("N"), 0);
    let cl = job.int_or(key!("cells"), 0);
    let mut sight = Sight::of(job)?;
    let mut explored = bytes(job, key!("explored"))?;
    let mut left = job.get(key!("cell_left")).try_to::<PackedInt32Array>().ok()?.to_vec();
    if explored.len() as i64 != n * n || left.len() as i64 != cl * cl || cl <= 0 {
        return None;
    }
    let mut seen = vec![0u8; (cl * cl) as usize];
    let mut fresh: Vec<i32> = Vec::new(); // tiles uncovered now
    let mut marked: Set<(i64, i64, i64, i64)> = Set::default();
    for l in job.get(key!("lists")).try_to::<VarArray>().ok()?.iter_shared() {
        for id in list(l)? {
            let Some(e) = ent_in(&ents, id) else { continue };
            let o = e.owner();
            if o < 0 || !friends.get(o as usize).copied().unwrap_or(false) {
                continue;
            }
            let (tx, ty, r) = sight.from(&e);
            if r <= 0 {
                continue;
            }
            let c = |v: i64| (v / VCELL).clamp(0, cl - 1);
            let (c0x, c0y, c1x, c1y) = (c(tx - r), c(ty - r), c(tx + r), c(ty + r));
            if marked.insert((c0x, c0y, c1x, c1y)) {
                for cy in c0y..=c1y {
                    seen[(cy * cl + c0x) as usize..=(cy * cl + c1x) as usize].fill(1);
                }
            }
            if last.insert(id, (tx, ty, r)) == Some((tx, ty, r)) {
                continue;
            }
            // (walking through ground that's already all uncovered: nothing to do)
            if (c0y..=c1y).all(|cy| (c0x..=c1x).all(|cx| left[(cy * cl + cx) as usize] == 0)) {
                continue;
            }
            for y in (ty - r).max(0)..=(ty + r).min(n - 1) {
                for x in (tx - r).max(0)..=(tx + r).min(n - 1) {
                    let j = (y * n + x) as usize;
                    if (x - tx) * (x - tx) + (y - ty) * (y - ty) <= r * r && explored.as_slice()[j] == 0 {
                        explored.as_mut_slice()[j] = 1;
                        left[((y / VCELL) * cl + x / VCELL) as usize] -= 1;
                        fresh.push(j as i32);
                    }
                }
            }
        }
    }
    job.set(key!("seen"), &PackedByteArray::from(seen.as_slice()).to_variant());
    job.set(key!("fresh"), &PackedInt32Array::from(fresh.as_slice()).to_variant());
    if !fresh.is_empty() {
        job.set(key!("explored"), &explored.to_variant());
        job.set(key!("cell_left"), &PackedInt32Array::from(left.as_slice()).to_variant());
    }
    Some(())
}

fn fog_view(job: &Ent) -> Option<()> {
    let ents = job.dict(key!("ents"))?.0;
    let grid = job.dict(key!("grid"))?.0;
    let friends = bools(job.get(key!("friends")))?;
    let n = job.int_or(key!("N"), 0);
    let rect = job.get(key!("rect")).try_to::<Rect2i>().ok()?;
    let (x0, y0) = (rect.position.x as i64, rect.position.y as i64);
    let (w, h) = (rect.size.x as i64, rect.size.y as i64);
    let (x1, y1) = (x0 + w - 1, y0 + h - 1);
    if w <= 0 || h <= 0 || x0 < 0 || y0 < 0 || x1 >= n || y1 >= n {
        return None;
    }
    let reach = job.int_or(key!("reach"), 16);
    let mut sight = Sight::of(job)?;
    let mut srcs: Vec<(i64, i64, i64)> = Vec::new();
    let mut met: Set<(i64, i64, i64)> = Set::default();
    let friend = |o: i64| o >= 0 && friends.get(o as usize).copied().unwrap_or(false);
    for gy in (y0 - reach) / CELL - 1..(y1 + reach) / CELL + 2 {
        for gx in (x0 - reach) / CELL - 1..(x1 + reach) / CELL + 2 {
            let ul = grid.get_or_nil(&Vector2i::new(gx as i32, gy as i32).to_variant());
            if ul.is_nil() {
                continue;
            }
            for id in list(ul)? {
                let Some(e) = ent_in(&ents, id) else { continue };
                if !friend(e.owner()) {
                    continue;
                }
                let r = if e.is_unit() { sight.unit(&e) } else { sight.building(&e).0 };
                let s = (e.x() / M, e.y() / M, r);
                if met.insert(s) {
                    srcs.push(s);
                }
            }
        }
    }
    for l in job.get(key!("lists")).try_to::<VarArray>().ok()?.iter_shared() {
        for id in list(l)? {
            let e = ent_in(&ents, id)?;
            let s = sight.from(&e);
            if met.insert(s) {
                srcs.push(s);
            }
        }
    }
    // nothing of ours moved (or changed how far it sees) and the view is where it was: as last time
    let mut hs = Fx::default();
    for v in [x0, y0, w, h, srcs.len() as i64] {
        hs.write_i64(v);
    }
    for (x, y, r) in &srcs {
        hs.write_i64(x << 40 | y << 16 | r);
    }
    let sig = (hs.finish() & 0x7fff_ffff_ffff_ffff) as i64;
    let same = sig == job.int_or(key!("sig"), 0) && job.flag(key!("same_rect"));
    job.set(key!("sig"), &sig.to_variant());
    job.set(key!("same"), &same.to_variant());
    if same {
        return Some(());
    }
    let explored = bytes(job, key!("explored"))?;
    let explored = explored.as_slice();
    let mut vis = bytes(job, key!("vis"))?;
    let mut fog = bytes(job, key!("fog_bytes"))?;
    let old = job.get(key!("vis_list")).try_to::<PackedInt32Array>().ok()?;
    let nn = (n * n) as usize;
    if explored.len() != nn || vis.len() != nn || fog.len() != nn * 2 {
        return None;
    }
    let (dim, dark) = (job.int_or(key!("dim"), 0) as u8, job.int_or(key!("fog_a"), 250) as u8);
    // (each row keeps, for every tile a span starts on, the furthest any span starting there reaches: one sweep
    // along the row then lights each tile once, however many circles overlap)
    let mut ends = vec![-1i64; (w * h) as usize];
    let mut halves: Map<i64, Vec<i64>> = Map::default();
    for &(kx, ky, r) in &srcs {
        if r <= 0 || kx + r < x0 || kx - r > x1 || ky + r < y0 || ky - r > y1 {
            continue;
        }
        let hs = halves.entry(r).or_insert_with(|| (0..=r).map(|dy| ((r * r - dy * dy) as f64).sqrt() as i64).collect());
        for y in (ky - r).max(y0)..=(ky + r).min(y1) {
            let half = hs[(y - ky).unsigned_abs() as usize];
            let a = (kx - half).max(x0) - x0;
            let z = (kx + half).min(x1) - x0;
            if a <= z {
                let j = ((y - y0) * w + a) as usize;
                ends[j] = ends[j].max(z);
            }
        }
    }
    let vs = vis.as_mut_slice();
    let fs = fog.as_mut_slice();
    for &i in old.as_slice() {
        let i = i as usize;
        *vs.get_mut(i)? = 0;
        fs[i * 2 + 1] = if explored[i] == 1 { dim } else { dark };
    }
    let mut lit: Vec<i32> = Vec::new();
    for ry in 0..h {
        let mut cur = -1;
        for xx in 0..w {
            cur = cur.max(ends[(ry * w + xx) as usize]);
            if xx <= cur {
                let i = ((ry + y0) * n + x0 + xx) as usize;
                vs[i] = 1;
                fs[i * 2 + 1] = 0;
                lit.push(i as i32);
            }
        }
    }
    job.set(key!("vis"), &vis.to_variant());
    job.set(key!("fog_bytes"), &fog.to_variant());
    job.set(key!("vis_list"), &PackedInt32Array::from(lit.as_slice()).to_variant());
    Some(())
}

#[derive(Default)]
struct Shapes {
    pts: Vec<Vector2>,
    cols: Vec<Color>,
    idx: Vec<i32>,
}
impl Shapes {
    /// A filled rectangle (draw_rect with these numbers: Rect2 holds a place and a size, as f32).
    fn rect(&mut self, x: f64, y: f64, w: f64, h: f64, c: Color) {
        let i = self.pts.len() as i32;
        let (x, y, w, h) = (x as f32, y as f32, w as f32, h as f32);
        self.pts.extend_from_slice(&[Vector2::new(x, y), Vector2::new(x + w, y), Vector2::new(x + w, y + h), Vector2::new(x, y + h)]);
        self.cols.extend_from_slice(&[c; 4]);
        self.idx.extend_from_slice(&[i, i + 1, i + 2, i, i + 2, i + 3]);
    }
}

fn map_shapes(job: &Ent) -> Option<()> {
    let ents = job.dict(key!("ents"))?.0;
    let friends = bools(job.get(key!("friends")))?;
    let colors = |k: &Variant| Some(job.get(k).try_to::<PackedColorArray>().ok()?.to_vec());
    let (cols, light) = (colors(key!("cols"))?, colors(key!("light"))?);
    let edge = job.get(key!("edge")).try_to::<Color>().ok()?;
    let bsize = job.dict(key!("bsize"))?;
    let f = job.get(key!("f")).try_to::<Rect2>().ok()?;
    let unit_px = job.float_or(key!("unit_px"), 3.0);
    let n = job.int_or(key!("n"), 0);
    let all = job.flag(key!("all"));
    let keep = job.flag(key!("keep"));
    let explored = bytes(job, key!("explored"))?;
    let explored = explored.as_slice();
    let seen = bytes(job, key!("seen"))?;
    let seen = seen.as_slice();
    let cells = job.int_or(key!("cells"), 0);
    let nf = n as f64;
    let m = M as f64;
    let sx = f.size.x as f64 / (2.0 * nf);
    let sy = f.size.y as f64 / (2.0 * nf);
    let ox = f.position.x as f64 + nf * sx;
    let oy = f.position.y as f64;
    let tile_px = f.size.x as f64 / nf;
    let known = |x: i64, y: i64| x >= 0 && y >= 0 && x < n && y < n && explored.get((y * n + x) as usize) == Some(&1);
    let mut names = Names::default();
    let mut sizes: Map<u32, i64> = Map::default();
    let mut blds: Vec<(f64, f64, f64, usize)> = Vec::new();
    let mut dots: Vec<(i64, i64, usize)> = Vec::new();
    let mut taken: Set<(i64, i64)> = Set::default();
    for id in list(job.get(key!("active")))? {
        let Some(e) = ent_in(&ents, id) else { continue };
        let o = e.owner();
        if o < 0 || o as usize >= friends.len() {
            continue;
        }
        let o = o as usize;
        if e.is_building() {
            let tv = e.get(key!("type"));
            let ty = names.of(&tv);
            let k = *sizes.entry(ty).or_insert_with(|| bsize.int_or(&tv, 1));
            let (tx, ty) = (e.int(key!("tx")), e.int(key!("ty")));
            let q = k - 1;
            if !all && !friends[o] && !(known(tx + q / 2, ty + q / 2) || known(tx, ty) || known(tx + q, ty) || known(tx, ty + q) || known(tx + q, ty + q)) {
                continue;
            }
            let bx = tx as f64 + k as f64 / 2.0;
            let by = ty as f64 + k as f64 / 2.0;
            blds.push((ox + (bx - by) * sx, oy + (bx + by) * sy, tile_px * k as f64 * 0.5 + 1.0, o));
        } else {
            let (xi, yi) = (e.x(), e.y());
            if !all && !friends[o] {
                let (tx, ty) = (xi / M, yi / M);
                if xi < 0 || yi < 0 || tx >= n || ty >= n {
                    continue;
                }
                let shown = if keep { *explored.get((ty * n + tx) as usize)? } else { *seen.get(((ty / VCELL) * cells + tx / VCELL) as usize)? };
                if shown != 1 {
                    continue;
                }
            }
            let (ux, uy) = (xi as f64 / m, yi as f64 / m);
            let kx = ((ox + (ux - uy) * sx) / unit_px) as i64;
            let ky = ((oy + (ux + uy) * sy) / unit_px) as i64;
            if taken.insert((kx, ky)) {
                dots.push((kx, ky, o));
            }
        }
    }
    let mut s = Shapes::default();
    for (x, y, r, _) in &blds {
        s.rect(x - r - 1.0, y - r / 2.0 - 1.0, r * 2.0 + 2.0, r + 2.0, edge);
    }
    for (x, y, r, o) in &blds {
        s.rect(x - r, y - r / 2.0, r * 2.0, *r, *cols.get(*o)?);
    }
    for (x, y, o) in &dots {
        s.rect(*x as f64 * unit_px, *y as f64 * unit_px, unit_px, unit_px, *light.get(*o)?);
    }
    job.set(key!("n_dots"), &(dots.len() as i64).to_variant());
    job.set(key!("n_blds"), &(blds.len() as i64).to_variant());
    job.set(key!("pts"), &PackedVector2Array::from(s.pts.as_slice()).to_variant());
    job.set(key!("colors"), &PackedColorArray::from(s.cols.as_slice()).to_variant());
    job.set(key!("idx"), &PackedInt32Array::from(s.idx.as_slice()).to_variant());
    Some(())
}

pub(crate) fn near(job: &Ent) -> Option<()> {
    let ents = job.dict(key!("ents"))?.0;
    let grid = job.dict(key!("grid"))?.0;
    let view = job.get(key!("view")).try_to::<Rect2>().ok()?;
    let last = job.int_or(key!("last"), 0);
    let (vcos, vsin) = (job.float_or(key!("vcos"), 1.0), job.float_or(key!("vsin"), 0.0));
    let mid = job.float_or(key!("mid"), 0.0);
    let m = M as f64;
    let mut on: Vec<i64> = Vec::new();
    let mut acts: Vec<i64> = Vec::new(); // id, 1 struck / 2 worked, ...
    for gy in job.int_or(key!("gy0"), 0)..=job.int_or(key!("gy1"), -1) {
        for gx in job.int_or(key!("gx0"), 0)..=job.int_or(key!("gx1"), -1) {
            let ul = grid.get_or_nil(&Vector2i::new(gx as i32, gy as i32).to_variant());
            if ul.is_nil() {
                continue;
            }
            for id in list(ul)? {
                let Some(e) = ent_in(&ents, id) else { continue };
                if !e.is_unit() {
                    continue;
                }
                let (dx, dy) = (e.x() as f64 / m - mid, e.y() as f64 / m - mid);
                let (tx, ty) = (mid + dx * vcos - dy * vsin, mid + dx * vsin + dy * vcos);
                if !within(&view, ((tx - ty) * HALF_W) as f32, ((tx + ty) * HALF_H) as f32) {
                    continue;
                }
                on.push(id);
                if e.int_or(key!("act_tick"), 0) <= last {
                    continue;
                }
                match st_of(&e) {
                    St::Attack => acts.extend_from_slice(&[id, 1]),
                    St::Gather | St::Build | St::Craft => acts.extend_from_slice(&[id, 2]),
                    _ => {}
                }
            }
        }
    }
    job.set(key!("on"), &PackedInt64Array::from(on.as_slice()).to_variant());
    job.set(key!("acts"), &PackedInt64Array::from(acts.as_slice()).to_variant());
    Some(())
}

fn census(job: &Ent) -> Option<()> {
    let ents = job.dict(key!("ents"))?.0;
    let mine = job.int_or(key!("mine"), 0);
    let kinds = job.dict(key!("kinds"))?; // unit type -> 1 a villager + 2 a soldier
    let gives = job.dict(key!("gives"))?; // building type -> the material worked there
    let mut names = Names::default();
    let mut groups: Vec<(Variant, i64, i64)> = Vec::new(); // (type, kind, how many), as met
    let mut gi: Map<u32, usize> = Map::default();
    let mut on: Vec<(Variant, i64)> = Vec::new();
    let mut idle: Vec<Variant> = Vec::new();
    let (mut vills, mut soldiers, mut cold) = (0i64, 0i64, 0i64);
    for id in list(job.get(key!("ids")))? {
        let Some(e) = ent_in(&ents, id) else { continue };
        if e.owner() != mine || !e.is_unit() {
            continue;
        }
        let tv = e.get(key!("type"));
        let g = *gi.entry(names.of(&tv)).or_insert_with(|| {
            groups.push((tv.clone(), kinds.int_or(&tv, 0), 0));
            groups.len() - 1
        });
        groups[g].2 += 1;
        let kind = groups[g].1;
        if kind & 1 != 0 {
            vills += 1;
            if e.is(key!("st"), key!("idle")) {
                idle.push(id.to_variant());
            } else if e.is(key!("st"), key!("gather")) || e.is(key!("st"), key!("return")) {
                let r = match ent_in(&ents, e.int_or(key!("tgt"), 0)) {
                    Some(t) if t.is_empty() => e.get(key!("carry_t")),
                    Some(t) if t.is_resource() => t.get(key!("rtype")),
                    Some(t) => gives.get(&t.get(key!("type"))),
                    None => e.get(key!("carry_t")),
                };
                match on.iter_mut().find(|x| x.0 == r) {
                    Some(x) => x.1 += 1,
                    None => on.push((r, 1)),
                }
            }
        }
        soldiers += (kind >> 1) & 1;
        cold += e.flag(key!("cold")) as i64;
    }
    let mut gd = VarDictionary::new();
    for (t, _, k) in &groups {
        gd.set(t, *k);
    }
    let mut od = VarDictionary::new();
    for (r, k) in &on {
        od.set(r, *k);
    }
    job.set(key!("groups"), &gd.to_variant());
    job.set(key!("on"), &od.to_variant());
    job.set(key!("idle"), &idle.into_iter().collect::<VarArray>().to_variant());
    job.set(key!("vills"), &vills.to_variant());
    job.set(key!("soldiers"), &soldiers.to_variant());
    job.set(key!("cold"), &cold.to_variant());
    Some(())
}

fn bar_lists(job: &Ent) -> Option<()> {
    let ents = job.dict(key!("ents"))?.0;
    let tick = job.int_or(key!("tick"), 0);
    let recent = job.int_or(key!("recent"), 0);
    let my_slot = job.int_or(key!("my_slot"), 0);
    let owned = job.dict(key!("owned"))?;
    let mut bars: Vec<Variant> = Vec::new();
    let mut hurt: Vec<Variant> = Vec::new();
    for p in job.get(key!("players")).try_to::<AnyArray>().ok()?.iter_shared() {
        let p = Ent::from_variant(&p)?;
        let slot = p.int_or(key!("slot"), 0);
        let l = owned.get(&slot.to_variant());
        if l.is_nil() {
            continue;
        }
        let cache = p.dict(key!("cache"))?;
        let mut names = Names::default();
        let mut full: Map<u32, i64> = Map::default();
        for id in list(l)? {
            let Some(e) = ent_in(&ents, id) else { continue };
            if e.is_empty() {
                continue;
            }
            let done = e.flag(key!("done"));
            let o = e.owner();
            if !done || (o == my_slot && e.len_of(key!("queue")) > 0) {
                bars.push(id.to_variant());
            }
            if !done {
                continue;
            }
            let tv = e.get(key!("type"));
            // (Sim.max_hp)
            let mhp = if o != slot {
                return None; // (a list out of step with its owner: the GDScript sorts it out)
            } else {
                *full.entry(names.of(&tv)).or_insert_with(|| {
                    let k = GString::from(format!("building:{}", tv.stringify()).as_str()).to_variant();
                    cache.dict_or_empty(&k).float_or(key!("hp"), 1.0).round() as i64
                })
            };
            if tick - e.int_or(key!("hurt"), -100000) < recent || e.int(key!("hp")) < mhp {
                hurt.push(id.to_variant());
            }
        }
    }
    job.set(key!("bars"), &bars.into_iter().collect::<VarArray>().to_variant());
    job.set(key!("hurts"), &hurt.into_iter().collect::<VarArray>().to_variant());
    Some(())
}
