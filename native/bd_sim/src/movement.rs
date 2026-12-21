//! scripts/sim/sim_move.gd in Rust. Class: BdMove (GDScript: `_n_movement`, null when not loaded or switched off).
//! What must stay the same: native/spec/movement.md.
//! Ported: step_move (+ _tread, _road_user, _paver), _move_near, approach_tile, _set_path_in, _shared_route,
//! _unstick, _detour, _decay_roads. Kept in GDScript: the routes worked out ahead (_pf_*: engine-bound,
//! reached through `_pf_find`), the profiler wrapper `set_path`.
//! Switched on in sim_move.gd: _set_path_in, approach_tile, _unstick, _detour, _decay_roads. step_move and
//! _move_near are ported and proven identical (step_ref 22/22 with them on) but NOT switched on: through
//! Dictionaries they ran 5-25% slower than the GDScript (tests/perf/nat_micro). Phase 2/3 (no GDScript call
//! per unit, entities in Rust) is where they pay: call `step_move` / `move_near` directly from Rust then.
use crate::space::{grid_for, nearest_free, solid, walkable_for};
use crate::store::*;
use crate::{core, key, sn};
use godot::prelude::*;

const DEAD_NEAR: i32 = 24;
const DEAD_KEEP: i64 = 100;
const SLAVE_SPEED: i64 = 80;
const STUCK_SECONDS: i64 = 15;
const SHARE_MIN: i64 = 30;
const SHARE_NEAR: i64 = 6;
const SHARE_JOIN: i64 = 10;
const ROAD_AT: i64 = 40;
const ROAD_KEEP: i64 = 12;
const ROAD_MAX: i64 = 100;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdMove {
    pub routes: std::sync::Arc<crate::routes::Routes>,
    base: Base<RefCounted>,
}

#[godot_api]
impl BdMove {
    #[func]
    fn step_move(&self, sim: Gd<RefCounted>, e: VarDictionary) -> bool {
        step_move(&mut Ctx::new(sim), &mut Ent(e))
    }
    #[func]
    fn set_path_in(&self, sim: Gd<RefCounted>, e: VarDictionary, goal: Vector2i) -> bool {
        set_path_in(&mut Ctx::new(sim), &mut Ent(e), goal)
    }
    #[func]
    fn move_near(&self, sim: Gd<RefCounted>, e: VarDictionary, t: VarDictionary) {
        move_near(&mut Ctx::new(sim), &mut Ent(e), &mut Ent(t));
    }
    #[func]
    fn approach_tile(&self, sim: Gd<RefCounted>, e: VarDictionary, t: VarDictionary) -> Vector2i {
        approach_tile(&mut Ctx::new(sim), &Ent(e), &mut Ent(t))
    }
    #[func]
    fn unstick(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        unstick(&mut Ctx::new(sim), &mut Ent(e));
    }
    #[func]
    fn detour(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        detour(&mut Ctx::new(sim), &mut Ent(e));
    }
    /// `grid.get_id_path(from, to, partial)` (routes.rs), on any thread: the cores searching ahead
    #[func]
    fn find(&self, grid: Variant, from: Vector2i, to: Vector2i, partial: bool) -> Variant {
        self.routes.find(&grid, from, to, partial)
    }
    /// A tile of a route grid was made solid, or walkable
    #[func]
    fn solid_set(&self, grid: Variant, t: Vector2i, solid: bool) {
        self.routes.set(&grid, t, solid);
    }
    /// The route grids changed wholesale: routes.rs copies them again when next asked
    #[func]
    fn solid_drop(&self) {
        self.routes.drop_all();
    }
    #[func]
    fn decay_roads(&self, sim: Gd<RefCounted>) {
        decay_roads(&mut Ctx::new(sim));
    }
}

#[inline]
fn v2(x: i64, y: i64) -> Vector2i {
    Vector2i::new(x as i32, y as i32)
}

#[inline]
fn tile_of(e: &Ent) -> Vector2i {
    let (x, y) = core::tile_of(e);
    v2(x, y)
}

#[inline]
fn cheb(a: Vector2i, b: Vector2i) -> i64 {
    ((a.x - b.x).abs().max((a.y - b.y).abs())) as i64
}

/// `grid.get_id_path(from, to, partial)`: the same route, from routes.rs
fn id_path(cx: &Ctx, grid: &Variant, from: Vector2i, to: Vector2i, partial: bool) -> Variant {
    let p = match cx.routes() {
        Some(r) => r.find(grid, from, to, partial),
        None => return grid.call(sn!("get_id_path"), &[from.to_variant(), to.to_variant(), partial.to_variant()]),
    };
    crate::routes::check(grid, from, to, partial, &p);
    p
}

#[inline]
fn path_len(p: &Variant) -> i64 {
    p.to::<AnyArray>().len() as i64
}

/// `p[-1]` of a non-empty path
#[inline]
fn last(p: &Variant) -> Vector2i {
    p.to::<AnyArray>().back().unwrap().to::<Vector2i>()
}

#[inline]
fn at(p: &Variant, i: i64) -> Vector2i {
    p.to::<AnyArray>().at(i as usize).to::<Vector2i>()
}

/// `a + b` as GDScript adds two arrays
#[inline]
fn cat(a: &Variant, b: &Variant) -> Variant {
    a.evaluate(b, VariantOperator::ADD).expect("array + array")
}

/// `q.slice(from)` / `q.slice(from, to)` as GDScript slices (keeps the array's type)
#[inline]
fn slice(q: &Variant, from: i64, to: Option<i64>) -> Variant {
    match to {
        Some(t) => q.call(sn!("slice"), &[from.to_variant(), t.to_variant()]),
        None => q.call(sn!("slice"), &[from.to_variant()]),
    }
}

/// `[t]`
fn one(t: Vector2i) -> Variant {
    let mut a = VarArray::new();
    a.push(&t.to_variant());
    a.to_variant()
}

/// sim.gd `is_enemy(a, b)` (rare here: paving of a road the unit stands on)
fn is_enemy(cx: &mut Ctx, a: i64, b: i64) -> bool {
    cx.call(sn!("is_enemy"), &[a.to_variant(), b.to_variant()]).to::<bool>()
}

/// A villager of a player with the road upgrade.
fn road_user(cx: &Ctx, e: &Ent) -> bool {
    if !e.is_unit() || e.owner() < 0 {
        return false;
    }
    let g = cx.game().clone();
    let tech = g.get(key!("road_tech"));
    let tech = if tech.is_nil() { key!("beaten_paths").clone() } else { tech.stringify().to_variant() };
    cx.player(e.owner()).dict_or_empty(key!("techs")).has(&tech)
        && core::udef(cx, e).arr(key!("tags")).contains(key!("villager"))
}

/// A villager whose player has Paved Roads.
fn paver(cx: &Ctx, e: &Ent) -> bool {
    let g = cx.game().clone();
    let tech = g.get(key!("paved_tech"));
    let tech = if tech.is_nil() { key!("paved_roads").clone() } else { tech.stringify().to_variant() };
    cx.player(e.owner()).dict_or_empty(key!("techs")).has(&tech)
}

/// sim_seasons `cold_mul(e, "speed")`
fn cold_speed(cx: &Ctx, e: &Ent) -> f64 {
    if !e.flag(key!("cold")) {
        return 1.0;
    }
    cx.game().clone().dict_or_empty(key!("seasons")).dict_or_empty(key!("cold")).float_or(key!("speed"), 1.0)
}

/// `step_move(e)`: one step along the path. True when the path is finished.
pub fn step_move(cx: &mut Ctx, e: &mut Ent) -> bool {
    let path = e.get(key!("path")).to::<AnyArray>();
    let pi = e.int(key!("pi"));
    let size = path.len() as i64;
    if pi >= size {
        return true;
    }
    let nxt = path.at(pi as usize).to::<Vector2i>();
    let n = cx.n();
    let ni = (nxt.y as i64 * n + nxt.x as i64) as usize;
    let occ = cx.get(sn!("occ")).to::<PackedInt32Array>();
    let terrain = cx.get(sn!("terrain")).to::<PackedByteArray>();
    if (occ.as_slice()[ni] != 0 || terrain.as_slice()[ni] == 3) && !walkable_for(cx, e.owner(), nxt) && pi < size - 1 {
        let goal = e.get(key!("goal")).to::<Vector2i>();
        set_path(cx, e, goal);
        return e.get(key!("path")).to::<AnyArray>().is_empty();
    }
    let ex = e.x();
    let ey = e.y();
    let tx = nxt.x as i64 * M + M / 2;
    let ty = nxt.y as i64 * M + M / 2;
    let dx = tx - ex;
    let dy = ty - ey;
    let dist = core::isqrt(dx * dx + dy * dy);
    let mut spd = e.int_or(key!("spd"), 0);
    let tick = cx.tick();
    if spd <= 0 || (tick + e.id()) % TPS == 0 {
        let mut wade = 1.0f64;
        let flood = cx.get(sn!("flood_mask")).to::<PackedByteArray>();
        if !flood.is_empty() {
            let fi = core::clampi(ey / M, 0, n - 1) * n + core::clampi(ex / M, 0, n - 1);
            if flood.as_slice()[fi as usize] != 0 {
                let dd = Ent(cx.call(sn!("disaster_def"), &[]).to::<VarDictionary>());
                wade = dd.float_or(key!("wade_speed"), 1.0);
            }
        }
        let s = core::stat(cx, e, key!("speed"), 1.0) * cold_speed(cx, e) * wade * (M as f64) / (TPS as f64);
        spd = core::round_int(s).max(1);
        if e.flag(key!("slave")) {
            spd = (spd * SLAVE_SPEED / 100).max(1);
        }
        e.set_int(key!("spd"), spd);
    }
    if dx - dy != 0 {
        e.set_int(key!("face"), if dx - dy > 0 { 1 } else { -1 });
    }
    let roads = cx.get_dict(sn!("roads"));
    if !roads.is_empty() {
        let ri = (core::clampi(ey / M, 0, n - 1) * n + core::clampi(ex / M, 0, n - 1)).to_variant();
        if roads.contains_key(&ri) && road_user(cx, e) {
            let paved = cx.get_dict(sn!("paved"));
            let pv = paved.get_or_nil(&ri);
            spd = if !pv.is_nil() && paver(cx, e) && !is_enemy(cx, e.owner(), pv.to::<i64>()) {
                spd * 3 / 2
            } else {
                spd * 6 / 5
            };
        }
    }
    if dist <= spd {
        e.set_int(key!("x"), tx);
        e.set_int(key!("y"), ty);
        e.set_int(key!("pi"), pi + 1);
        if cx.get(sn!("_any_paths")).booleanize() {
            tread(cx, e, nxt);
        }
        return pi + 1 >= size;
    }
    e.set_int(key!("x"), ex + dx * spd / dist);
    e.set_int(key!("y"), ey + dy * spd / dist);
    false
}

/// `_tread(e, t)`: a villager stepped onto t: wear, roads, paving.
fn tread(cx: &mut Ctx, e: &Ent, t: Vector2i) {
    if !road_user(cx, e) {
        return;
    }
    let i = core::idx(cx, t.x as i64, t.y as i64);
    let occ = cx.get(sn!("occ")).to::<PackedInt32Array>();
    let terrain = cx.get(sn!("terrain")).to::<PackedByteArray>();
    if terrain.as_slice()[i as usize] == 3 || occ.as_slice()[i as usize] != 0 {
        return;
    }
    let iv = i.to_variant();
    let mut wear = cx.get_dict(sn!("wear"));
    let w0 = wear.get_or_nil(&iv);
    let w0 = if w0.is_nil() { 0 } else { w0.to::<i64>() };
    let w = ROAD_MAX.min(w0 + 1);
    wear.set(&iv, &w.to_variant());
    let mut roads = cx.get_dict(sn!("roads"));
    if w >= ROAD_AT && !roads.contains_key(&iv) {
        roads.set(&iv, &true.to_variant());
        let rv = cx.get_int(sn!("roads_ver"));
        cx.set(sn!("roads_ver"), &(rv + 1).to_variant());
    }
    let pl = cx.player(e.owner());
    let mut paved = cx.get_dict(sn!("paved"));
    if roads.contains_key(&iv) && !paved.contains_key(&iv) && paver(cx, e) {
        let pave_n = pl.int_or(key!("pave_n"), 0);
        let res = pl.dict(key!("res")).expect("res");
        if pave_n % 2 == 1 || res.int_or(key!("bricks"), 0) > 0 {
            if pave_n % 2 == 0 {
                res.add_int(key!("bricks"), -1);
            }
            pl.set_int(key!("pave_n"), pave_n + 1);
            paved.set(&iv, &e.owner().to_variant());
            let rv = cx.get_int(sn!("roads_ver"));
            cx.set(sn!("roads_ver"), &(rv + 1).to_variant());
        }
    }
}

/// `_decay_roads()`: all wear drops by an eighth (at least 1); roads worn below ROAD_KEEP go.
pub fn decay_roads(cx: &mut Ctx) {
    let mut wear = cx.get_dict(sn!("wear"));
    let mut paved = cx.get_dict(sn!("paved"));
    let mut roads = cx.get_dict(sn!("roads"));
    let occ = cx.get(sn!("occ")).to::<PackedInt32Array>();
    let mut ver = cx.get_int(sn!("roads_ver"));
    let mut gone: Vec<Variant> = Vec::new();
    let keys: Vec<(Variant, Variant)> = wear.iter_shared().collect();
    for (i, wv) in keys {
        if paved.contains_key(&i) {
            if occ.as_slice()[i.to::<i64>() as usize] == 0 {
                continue;
            }
            paved.remove(&i);
            ver += 1;
        }
        let mut w = wv.to::<i64>();
        w -= (w / 8).max(1);
        if w <= 0 {
            gone.push(i.clone());
        } else {
            wear.set(&i, &w.to_variant());
        }
        if roads.contains_key(&i) && w < ROAD_KEEP {
            roads.remove(&i);
            ver += 1;
        }
    }
    for i in gone {
        wear.remove(&i);
    }
    cx.set(sn!("roads_ver"), &ver.to_variant());
}

/// `set_path(e, goal)` as the game calls it: through the Sim (the profiler's timer sits there).
fn set_path(cx: &mut Ctx, e: &Ent, goal: Vector2i) -> bool {
    cx.call(sn!("set_path"), &[e.var(), goal.to_variant()]).to::<bool>()
}

/// `_set_path_in(e, goal)`: plans e's way to goal (see movement.md, set_path).
pub fn set_path_in(cx: &mut Ctx, e: &mut Ent, goal_in: Vector2i) -> bool {
    let mut start = tile_of(e);
    let sl = e.owner();
    let mut goal = goal_in;
    if !walkable_for(cx, sl, start) {
        start = nearest_free(cx, start, 4, sl);
    }
    if !walkable_for(cx, sl, goal) {
        goal = nearest_free(cx, goal, 8, sl);
    }
    e.set(key!("goal"), &goal.to_variant());
    if start == goal {
        e.set(key!("path"), &one(goal));
        e.set_int(key!("pi"), 0);
        return true;
    }
    let grid = grid_for(cx, sl);
    let tick = cx.tick();
    let mut dead = cx.get_dict(sn!("_dead_ends"));
    let mut opened = cx.get_arr(sn!("_opened"));
    if !opened.is_empty() {
        let ops: Vec<Vector2i> = opened.iter_shared().map(|o| o.to::<Vector2i>()).collect();
        for (_, knv) in dead.iter_shared() {
            let kn = knv.to::<VarDictionary>();
            for dgv in kn.keys_array().iter_shared() {
                let dg = dgv.to::<Vector2i>();
                if ops.iter().any(|o| (o.x - dg.x).abs() <= DEAD_NEAR && (o.y - dg.y).abs() <= DEAD_NEAR) {
                    kn.get_or_nil(&dgv).to::<VarArray>().set(1, &(-1000000i64).to_variant());
                }
            }
        }
        opened.clear();
    }
    let kv = dead.get_or_nil(&grid);
    let mut known = if kv.is_nil() { VarDictionary::new() } else { kv.to::<VarDictionary>() };
    let mut p = Variant::nil();
    let mut near: Option<Vector2i> = None;
    let goalv = goal.to_variant();
    let rec = known.get_or_nil(&goalv);
    if !rec.is_nil() {
        let mut rec = rec.to::<VarArray>();
        near = Some(rec.at(0).to::<Vector2i>());
        if tick - rec.at(1).to::<i64>() > DEAD_KEEP {
            if solid(&grid, goal) || path_len(&id_path(cx, &grid, goal, start, false)) == 0 {
                rec.set(1, &tick.to_variant());
            } else {
                known.remove(&goalv);
                near = None;
            }
        }
    }
    if let Some(nr) = near {
        if start == nr {
            e.set(key!("path"), &one(start));
            e.set_int(key!("pi"), 0);
            return true;
        }
        p = id_path(cx, &grid, start, nr, true);
        if path_len(&p) == 0 || last(&p) != nr {
            p = Variant::nil();
        }
    }
    let mut routes = cx.get_arr(sn!("_routes"));
    if cx.get_int(sn!("_routes_tick")) != tick {
        routes.clear();
        cx.set(sn!("_routes_tick"), &tick.to_variant());
    }
    let empty = |p: &Variant| p.is_nil() || path_len(p) == 0;
    if empty(&p) && cheb(start, goal) >= SHARE_MIN - SHARE_NEAR {
        p = shared_route(cx, &routes, &grid, start, goal);
    }
    if empty(&p) {
        p = if cx.get_dict(sn!("_pf_cache")).is_empty() {
            id_path(cx, &grid, start, goal, true)
        } else {
            let p = cx.call(sn!("_pf_find"), &[grid.clone(), start.to_variant(), goal.to_variant()]);
            crate::routes::check(&grid, start, goal, true, &p);
            p
        };
        if path_len(&p) > 0 && last(&p) != goal {
            if known.is_empty() {
                dead.set(&grid, &known.to_variant());
            }
            let mut r = VarArray::new();
            r.push(&last(&p).to_variant());
            r.push(&tick.to_variant());
            known.set(&goalv, &r.to_variant());
        } else if path_len(&p) >= SHARE_MIN && routes.len() < 12 {
            let mut r = VarArray::new();
            r.push(&grid);
            r.push(&p);
            routes.push(&r.to_variant());
        }
    }
    if empty(&p) {
        e.set(key!("path"), &VarArray::new().to_variant());
        return false;
    }
    e.set(key!("path"), &p);
    e.set_int(key!("pi"), 1);
    true
}

/// `_shared_route(grid, start, goal)`: a way made from one of this step's long routes, or nil.
fn shared_route(cx: &Ctx, routes: &VarArray, grid: &Variant, start: Vector2i, goal: Vector2i) -> Variant {
    let j = SHARE_JOIN;
    for recv in routes.iter_shared() {
        let rec = recv.to::<VarArray>();
        if rec.at(0) != *grid {
            continue;
        }
        let q = rec.at(1);
        let a = at(&q, 0);
        let z = last(&q);
        if cheb(a, start) > SHARE_NEAR || cheb(z, goal) > SHARE_NEAR {
            continue;
        }
        let qj = at(&q, j);
        let head = id_path(cx, grid, start, qj, true);
        let hn = path_len(&head);
        if hn == 0 || last(&head) != qj || hn > 3 * j {
            continue;
        }
        if z == goal {
            return cat(&head, &slice(&q, j + 1, None));
        }
        let m = path_len(&q) - 1 - j;
        let tail = id_path(cx, grid, at(&q, m), goal, true);
        let tn = path_len(&tail);
        if tn == 0 || last(&tail) != goal || tn > 3 * j {
            continue;
        }
        return cat(&cat(&head, &slice(&q, j + 1, Some(m))), &tail);
    }
    Variant::nil()
}

/// `_unstick(e)`: once a second; a unit stuck for STUCK_SECONDS tries another way.
pub fn unstick(cx: &mut Ctx, e: &mut Ent) {
    let path = e.get(key!("path")).to::<AnyArray>();
    if path.is_empty() || e.int(key!("pi")) >= path.len() as i64 {
        if e.has(key!("sk_t")) {
            e.erase(key!("sk_t"));
        }
        return;
    }
    let x = e.x();
    let y = e.y();
    let tick = cx.tick();
    if !e.has(key!("sk_t")) || (x - e.int(key!("sk_x"))).abs() > M || (y - e.int(key!("sk_y"))).abs() > M {
        e.set_int(key!("sk_x"), x);
        e.set_int(key!("sk_y"), y);
        e.set_int(key!("sk_t"), tick);
        return;
    }
    if tick - e.int(key!("sk_t")) < STUCK_SECONDS * TPS {
        return;
    }
    e.set_int(key!("sk_t"), tick);
    detour(cx, e);
}

/// `_detour(e)`: out to a free tile 3-6 tiles to one side, then on to the goal.
pub fn detour(cx: &mut Ctx, e: &mut Ent) {
    let from = tile_of(e);
    let gv = e.get(key!("goal"));
    let goal = if gv.is_nil() { from } else { gv.to::<Vector2i>() };
    let d = goal - from;
    let mut side = Vector2i::new(-d.y, d.x);
    if side == Vector2i::ZERO {
        side = Vector2i::new(1, 0);
    }
    let n = side.x.abs().max(side.y.abs()) as i64;
    let tick = cx.tick();
    let id = e.id();
    let sgns: [i64; 2] = if (id + tick / TPS) % 2 == 0 { [1, -1] } else { [-1, 1] };
    let mut tries = Vec::with_capacity(6);
    for r in [4i64, 6, 3] {
        for sgn in sgns {
            tries.push(from + v2(side.x as i64 * r * sgn / n, side.y as i64 * r * sgn / n));
        }
    }
    let owner = e.owner();
    let grid = grid_for(cx, owner);
    for w in tries {
        if !core::inb(cx, w.x as i64, w.y as i64) || !walkable_for(cx, owner, w) {
            continue;
        }
        let s = if walkable_for(cx, owner, from) { from } else { nearest_free(cx, from, 4, owner) };
        let a = id_path(cx, &grid, s, w, false);
        let b = id_path(cx, &grid, w, goal, true);
        if path_len(&a) < 2 || path_len(&b) == 0 {
            continue;
        }
        e.set(key!("path"), &cat(&a, &slice(&b, 1, None)));
        e.set_int(key!("pi"), 1);
        let dn = e.int_or(key!("detours"), 0);
        e.set_int(key!("detours"), dn + 1);
        return;
    }
    set_path(cx, e, goal);
}

/// `approach_tile(e, t)`: the walkable tile next to t closest to e (attackers of a building spread out).
pub fn approach_tile(cx: &mut Ctx, e: &Ent, t: &mut Ent) -> Vector2i {
    if t.is_unit() {
        return tile_of(t);
    }
    let n = core::size_of(cx, t);
    let mut best = Vector2i::new(-1, -1);
    let mut best_d: i64 = 1 << 60;
    let mut crowd: Vec<(Vector2i, i64)> = Vec::new();
    let sieging = e.is(key!("st"), key!("attack")) && t.is_building();
    let eid = e.id();
    let tid = t.get(key!("id"));
    if sieging {
        if !t.has(key!("spots")) {
            t.set(key!("spots"), &VarDictionary::new().to_variant());
        }
        let mut spots = t.dict(key!("spots")).unwrap().0;
        for uid in spots.keys_array().iter_shared() {
            let o = cx.ent_v(&uid);
            let drop = match &o {
                None => true,
                Some(o) => {
                    uid.to::<i64>() == eid || !o.is(key!("st"), key!("attack")) || o.int_or(key!("tgt"), 0) != tid.to::<i64>()
                }
            };
            if drop {
                spots.remove(&uid);
            } else {
                let c = spots.get_or_nil(&uid).to::<Vector2i>();
                match crowd.iter_mut().find(|(k, _)| *k == c) {
                    Some((_, v)) => *v += 1,
                    None => crowd.push((c, 1)),
                }
            }
        }
    }
    let ttx = t.int(key!("tx"));
    let tty = t.int(key!("ty"));
    let (ex, ey) = (e.x(), e.y());
    let owner = e.owner();
    let grid = grid_for(cx, owner);
    for y in tty - 1..tty + n + 1 {
        for x in ttx - 1..ttx + n + 1 {
            if x >= ttx && x < ttx + n && y >= tty && y < tty + n {
                continue;
            }
            let c = v2(x, y);
            if !(core::inb(cx, x, y) && !solid(&grid, c)) {
                continue;
            }
            let dx = x * M + M / 2 - ex;
            let dy = y * M + M / 2 - ey;
            let mut dd = dx * dx + dy * dy;
            if sieging {
                let k = crowd.iter().find(|(k, _)| *k == c).map(|(_, v)| *v).unwrap_or(0);
                dd = core::isqrt(dd) + k * 2 * M;
            }
            if dd < best_d {
                best_d = dd;
                best = c;
            }
        }
    }
    if best.x < 0 {
        return nearest_free(cx, v2(ttx, tty), 6, -1);
    }
    if sieging {
        t.dict(key!("spots")).unwrap().set(&eid.to_variant(), &best.to_variant());
    }
    best
}

/// `_move_near(e, t)`: plan once (no more than once a second), then step.
pub fn move_near(cx: &mut Ctx, e: &mut Ent, t: &mut Ent) {
    let path = e.get(key!("path")).to::<AnyArray>();
    let tick = cx.tick();
    if (path.is_empty() || e.int(key!("pi")) >= path.len() as i64) && tick >= e.int_or(key!("repath_at"), 0) {
        let goal = approach_tile(cx, e, t);
        set_path(cx, e, goal);
        e.set_int(key!("repath_at"), tick + TPS);
    }
    step_move(cx, e);
}
