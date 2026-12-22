//! sim.gd's step in Rust (PHASE 2, native/README.md): the loop over everything that acts in a step and
//! `_update_unit`'s dispatch, so that nothing of GDScript runs between two units. Owner: r2_rust (the base).
//!
//! Every job a unit can be doing is one small function at the end of this file. TODAY each of them calls the
//! Sim's GDScript function (which hands over to its system's native code if that is switched on): right,
//! and slower than the GDScript loop (a call back into GDScript is ~1 us), so the loop is OFF unless
//! BD_NATIVE_LOOP=1. Once the systems are merged, each of those functions becomes a direct call
//! (`crate::economy::do_gather(cx, e)`) behind `cx.on(...)`, and the loop is switched on for everyone.
use crate::slots::{here, thing, Kind, F, U};
use crate::store::*;
use crate::{core, key, sn};
use godot::prelude::*;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

/// How often each job took its quick way, and how often the whole GDScript function was called instead
/// (for tests/perf/native_cmp STATS=1: where the next quick way is worth writing). Counts only.
pub const STAT_NAMES: [&str; 13] = [
    "units", "buildings", "move quick", "move slow", "gather walk", "gather work", "gather slow", "return walk",
    "return slow", "gathered_one", "attack", "other jobs", "buildings idle",
];
pub static TNS: [AtomicU64; 18] = [const { AtomicU64::new(0) }; 18];
pub static STATS: [AtomicU64; 13] = [const { AtomicU64::new(0) }; 13];
#[inline]
fn count(i: usize) {
    STATS[i].fetch_add(1, Relaxed);
}

/// `step_units`' loop from ids[from] on. `budget_us` > 0: stop (at a multiple of 32, never before some
/// have been done) once that much time has gone by. Returns where it stopped (ids.len() = all done).
pub fn step_units(cx: &mut Ctx, ids: &VarArray, from: usize, budget_us: i64) -> usize {
    let n = ids.len();
    let tick = cx.tick();
    let lane = Lane::new(cx);
    if from == 0 {
        if let Some(s) = cx.slot_table() {
            s.begin(cx.ents(), n);
        }
    }
    let t0 = std::time::Instant::now();
    let mut i = from;
    while i < n {
        if budget_us > 0 && (i & 31) == 0 && i > from && t0.elapsed().as_micros() as i64 >= budget_us {
            return i;
        }
        let id = int_at(ids, i);
        i += 1;
        let Some(e) = thing(cx, id) else { continue };
        // (what it is and `st` read once each: string compares through Godot are the dearest reads here)
        let k = e.kind();
        if k == Kind::Unit {
            let st = e.state(cx);
            // a unit standing idle only looks around (and heals) once a second: skip it the other ticks
            if st == St::Idle && e.n(F::Cd) == 0 && (tick + id) % TPS != 0 {
                continue;
            }
            count(0);
            let tm = timing();
            update_unit(cx, &lane, &e, st);
            timed(tm, st as usize);
        } else if k == Kind::Building {
            count(1);
            let tm = timing();
            update_building(cx, &lane, &e);
            timed(tm, 13);
        }
    }
    n
}

/// sim.gd `_update_unit(e)`
pub fn update_unit(cx: &mut Ctx, lane: &Lane, e: &U, st0: St) {
    let tick = cx.tick();
    if st0 == St::Drown {
        // (fallen in the river: rare, and all of it is other systems' work)
        cx.call(sn!("_update_unit_drown"), &[e.var()]);
        return;
    }
    let cd = e.n(F::Cd);
    if cd > 0 {
        e.put(F::Cd, cd - 1);
    }
    let id = e.id();
    let mut st = st0;
    if e.flag(key!("awol")) && st0 != St::Attack && (tick + id) % 5 == 0 {
        cx.call(sn!("_awol_target"), &[e.var()]);
        st = e.state(cx);
    }
    // healing (Medicine): checked once a second rather than every tick
    if (tick + id) % TPS == 0 {
        heal(cx, e);
        regen(cx, e);
        unstick(cx, e);
        st = e.state(cx); // (a detour may have changed it)
    }
    if st == St::Idle {
        // soldiers standing about look around for enemies once a second
        if (tick + id) % TPS == 0 && core::is_military(cx, e) {
            let stance = e.get(key!("stance"));
            let has_stance = !stance.is_nil() && !stance.stringify().is_empty();
            let foe = if cx.on(NAT_COMBAT) && !lane.profiling {
                if has_stance {
                    crate::combat::next_target(cx, e)
                } else {
                    let radius = (core::stat(cx, e, key!("range"), 1.0) * M as f64) as i64 + 5 * M;
                    crate::combat::find_enemy(cx, e, radius, true, true)
                }
                .unwrap_or_else(|| Ent(VarDictionary::new()))
            } else {
                let foe = if has_stance {
                    cx.call(sn!("_next_target"), &[e.var()])
                } else {
                    let radius = (core::stat(cx, e, key!("range"), 1.0) * M as f64) as i64 + 5 * M;
                    cx.call(sn!("_find_enemy"), &[e.var(), radius.to_variant(), true.to_variant(), true.to_variant()])
                };
                Ent(foe.to::<VarDictionary>())
            };
            if !foe.is_empty() {
                e.set(key!("st"), key!("attack"));
                e.set(key!("tgt"), &foe.get(key!("id")));
                e.set(key!("path"), &VarArray::new().to_variant());
            } else if cx.on(NAT_COMBAT) {
                crate::combat::back_to_post(cx, &mut Ent::clone(e));
            } else {
                cx.call(sn!("_back_to_post"), &[e.var()]);
            }
        }
    } else {
        match st {
            St::Move => {
                if step_move(cx, lane, e) {
                    e.set(key!("st"), key!("idle"));
                }
            }
            St::Gather => do_gather(cx, lane, e),
            St::Return => do_return(cx, lane, e),
            St::Attack => do_attack(cx, e),
            St::Build => do_build(cx, e),
            St::Garrison => do_garrison(cx, e),
            St::Retire => do_retire(cx, e),
            St::Cannibal => do_cannibal(cx, e),
            St::Feast => do_feast(cx, e),
            St::Craft => do_craft(cx, e),
            St::Idle | St::Drown | St::Other => {}
        }
    }
}

/// A unit's `st`, worked out once per visit. The `==` are Godot's own (as GDScript's `e["st"] == "move"`,
/// a StringName equal to its String included); the states can't be equal to two of these at once, so the
/// order they are tried in (most common first) changes nothing.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum St {
    Move,
    Gather,
    Return,
    Idle,
    Attack,
    Build,
    Garrison,
    Retire,
    Cannibal,
    Feast,
    Craft,
    Drown,
    Other,
}

impl St {
    pub fn of(e: &Ent) -> St {
        let v = e.get(key!("st"));
        for (k, st) in [
            (key!("move"), St::Move),
            (key!("gather"), St::Gather),
            (key!("return"), St::Return),
            (key!("idle"), St::Idle),
            (key!("attack"), St::Attack),
            (key!("build"), St::Build),
            (key!("garrison"), St::Garrison),
            (key!("retire"), St::Retire),
            (key!("cannibal"), St::Cannibal),
            (key!("feast"), St::Feast),
            (key!("craft"), St::Craft),
            (key!("drown"), St::Drown),
        ] {
            if v == *k {
                return st;
            }
        }
        St::Other
    }
}

/// Time per job, for finding where the step goes (off: TIMING = false; tests/perf numbers then come out
/// through `loop_stats` as "t ...").
const TIMING: bool = false;
#[inline]
fn timing() -> Option<std::time::Instant> {
    if TIMING { Some(std::time::Instant::now()) } else { None }
}
#[inline]
fn timed(t: Option<std::time::Instant>, slot: usize) {
    if let Some(t) = t {
        TNS[slot].fetch_add(t.elapsed().as_nanos() as u64, Relaxed);
    }
}

/// sim.gd `_heal(e)`: Medicine, a second's worth of healing.
pub fn heal(cx: &Ctx, e: &Ent) {
    let heal = core::stat(cx, e, key!("heal_per_second"), 0.0);
    if heal > 0.0 && e.int(key!("hp")) < core::max_hp(cx, e) {
        let mut acc = e.int(key!("heal_acc")) + core::round_int(heal * 100.0) * TPS;
        e.set_int(key!("heal_acc"), acc);
        while acc >= 100 * TPS {
            acc -= 100 * TPS;
            e.set_int(key!("heal_acc"), acc);
            e.set_int(key!("hp"), (e.int(key!("hp")) + 1).min(core::max_hp(cx, e)));
        }
    }
}

/// sim.gd `regen_active(e)`
pub fn regen_active(cx: &Ctx, e: &Ent) -> bool {
    let rg = cx.game().dict_or_empty(key!("regen"));
    if rg.int_or(key!("percent_per_minute"), 0) <= 0 || e.owner() < 0 || !e.is_unit() || e.flag(key!("slave")) {
        return false; // (slaves are fed nothing)
    }
    if e.int(key!("hp")) >= core::max_hp(cx, e) || cx.player(e.owner()).flag(key!("starving")) {
        return false;
    }
    cx.tick() - e.int_or(key!("hurt"), -100000) >= rg.int_or(key!("after_hit_seconds"), 10) * TPS
}

/// sim.gd `_regen(e)`: fed units slowly get their health back. Once a second.
pub fn regen(cx: &Ctx, e: &Ent) {
    if !regen_active(cx, e) {
        e.erase(key!("regen_acc"));
        return;
    }
    let mx = core::max_hp(cx, e);
    // per second: mx * pct / 60 HP, kept in 1/6000ths of an HP so small units heal smoothly
    let pct = cx.game().dict_or_empty(key!("regen")).int_or(key!("percent_per_minute"), 0);
    let acc = e.int_or(key!("regen_acc"), 0) + mx * pct;
    let gain = acc / 6000;
    e.set_int(key!("regen_acc"), acc - gain * 6000);
    if gain > 0 {
        e.set_int(key!("hp"), (e.int(key!("hp")) + gain).min(mx));
    }
}

/// What the quick ways below read of the Sim, looked up once for the whole step (none of it is replaced
/// while the units are worked through: seasons and disasters are dealt with before, in step_begin).
pub struct Lane {
    /// a wildfire is burning: every gatherer takes the long way (it asks whether its tree is on fire)
    burning: bool,
    /// a flood is on the map (walking through it is slower)
    flood: bool,
    roads: VarDictionary,
    /// what each type of building does in a step (sim_buildings.gd _bflag; filled in as the types turn up)
    bflags: VarDictionary,
    /// the profiler is on: calls that it times (`_find_enemy`) go through the Sim
    profiling: bool,
}

impl Lane {
    pub fn new(cx: &Ctx) -> Lane {
        Lane {
            burning: cx.get_dict(sn!("disaster")).contains_key(key!("burning")),
            flood: !cx.get(sn!("flood_mask")).to::<PackedByteArray>().is_empty(),
            roads: cx.get_dict(sn!("roads")),
            bflags: cx.get_dict(sn!("_bflags")),
            profiling: cx.get(sn!("profiling")).booleanize(),
        }
    }
}

// ---- the three jobs most units are doing most of the time, on their quick ways: walking along a route
// already planned, and working on at the same tree. Each quick way does exactly what the GDScript does in
// that case (sim_economy.gd _do_gather / _do_return, sim_move.gd step_move, as of v1.36) and is taken only
// when it is certain to be that case; anything else, the whole of the GDScript function is called, before
// anything has been changed.

/// sim_move.gd `step_move(e)`: one tick along the route. True when the route is finished.
fn step_move(cx: &mut Ctx, lane: &Lane, e: &U) -> bool {
    match step_move_quick(cx, lane, e) {
        Some(done) => {
            count(2);
            done
        }
        None => {
            count(3);
            sys_step_move(cx, e)
        }
    }
}

/// The plain case: the next tile is open ground and the unit is not on a road. None: not that case (nothing changed).
fn step_move_quick(cx: &mut Ctx, lane: &Lane, e: &U) -> Option<bool> {
    let pi = e.n(F::Pi);
    let (len, nxt) = e.route(pi)?;
    let Some((nx, ny)) = nxt else {
        return if pi >= len { Some(true) } else { None };
    };
    let n = cx.n();
    let ni = ny * n + nx;
    if cx.occ_at(ni) != 0 || cx.terrain_at(ni) == 3 {
        return None; // (something on it, or water: the player's own route grid is asked, maybe a new route)
    }
    let tick = cx.tick();
    // walking speed: refreshed once a second (upgrades, hunger, cold change it), not worked out every step
    let mut spd = e.n_or(F::Spd, 0);
    if spd <= 0 || (tick + e.id()) % TPS == 0 {
        if lane.flood || e.flag(key!("cold")) || e.flag(key!("slave")) {
            return None; // (wading, the cold's and a slave's slower step: the GDScript works those out)
        }
        // stat * cold_mul (1.0) * wade (1.0) * M / TPS, in that order
        spd = core::round_int(core::stat(cx, e, key!("speed"), 1.0) * M as f64 / TPS as f64).max(1);
        e.put(F::Spd, spd);
    }
    let ex = e.n(F::X);
    let ey = e.n(F::Y);
    if !lane.roads.is_empty() {
        let ri = core::clampi(ey / M, 0, n - 1) * n + core::clampi(ex / M, 0, n - 1);
        if lane.roads.contains_key(&ri.to_variant()) {
            return None; // (on a road: faster for some)
        }
    }
    let tx = nx * M + M / 2;
    let ty = ny * M + M / 2;
    let dx = tx - ex;
    let dy = ty - ey;
    let dist = core::isqrt(dx * dx + dy * dy);
    if dx - dy != 0 {
        e.put(F::Face, if dx - dy > 0 { 1 } else { -1 });
    }
    if dist <= spd {
        e.put(F::X, tx);
        e.put(F::Y, ty);
        e.put(F::Pi, pi + 1);
        if cx.get(sn!("_any_paths")).booleanize() {
            cx.call(sn!("_tread"), &[e.var(), Vector2i::new(nx as i32, ny as i32).to_variant()]);
        }
        return Some(pi + 1 >= len);
    }
    e.put(F::X, ex + dx * spd / dist);
    e.put(F::Y, ey + dy * spd / dist);
    Some(false)
}

/// sim_economy.gd `_do_gather(e)`
fn do_gather(cx: &mut Ctx, lane: &Lane, e: &U) {
    if !do_gather_quick(cx, lane, e) {
        count(6);
        if cx.on(NAT_ECONOMY) {
            crate::economy::do_gather(cx, &mut Ent::clone(e));
        } else {
            cx.call(sn!("_do_gather"), &[e.var()]);
        }
    }
}

/// On the way there along a planned route, or mid-load at the same tree / bush / pit / field. False: neither
/// (nothing changed).
fn do_gather_quick(cx: &mut Ctx, lane: &Lane, e: &U) -> bool {
    if lane.burning {
        return false;
    }
    let Some(tgt) = e.int_only(F::Tgt) else { return false };
    let timer = e.n(F::Timer);
    let tick = cx.tick();
    let Some((len, _)) = e.route(-1) else { return false };
    let mut going_on = false;
    if timer == 0 {
        let pi = e.n(F::Pi);
        if pi > 0 && pi < len && here(cx, tgt) {
            count(4);
            step_move(cx, lane, e);
            return true;
        }
        going_on = e.n_or(F::Cont, 0) == tgt && e.n_or(F::ContT, -9) == tick - 1;
    }
    if len == 0 && (timer > 0 || going_on) {
        if let Some(w) = cx.ent(tgt) {
            if w.int_or(key!("dz"), 0) > tick {
                e.put(F::ActTick, tick); // a flooded field, or locusts on it: nothing to pick
                return true;
            }
            if !w.flag(key!("alive")) {
                let gt = e.n_or(F::Gt, 10);
                if timer + 1 < gt || going_on || !e.get(key!("rt")).is_nil() {
                    count(5);
                    let timer = timer + 1;
                    e.put(F::Timer, timer);
                    e.put(F::ActTick, tick);
                    if timer < gt {
                        return true;
                    }
                    count(9);
                    if cx.on(NAT_ECONOMY) {
                        crate::economy::gathered_one(cx, &mut Ent::clone(e), &mut w.clone());
                    } else {
                        cx.call(sn!("_gathered_one"), &[e.var(), w.var()]);
                    }
                    return true;
                }
            }
        }
    }
    false
}

/// sim_economy.gd `_do_return(e)`
fn do_return(cx: &mut Ctx, lane: &Lane, e: &U) {
    // carrying it home along a planned route: just walk (the drop-off is checked when the route ends)
    if e.n(F::CarryN) > 0 {
        let pi = e.n(F::Pi);
        if pi > 0 {
            if let Some((len, _)) = e.route(-1) {
                if pi < len && here(cx, e.n_or(F::Drop, 0)) {
                    count(7);
                    step_move(cx, lane, e);
                    return;
                }
            }
        }
    }
    count(8);
    if cx.on(NAT_ECONOMY) {
        crate::economy::do_return(cx, &mut Ent::clone(e));
    } else {
        cx.call(sn!("_do_return"), &[e.var()]);
    }
}

// ---- the other jobs: other systems' functions, through the Sim (GDScript, which hands over to the
// system's native code when it is on). After the merges: direct calls (see the top of this file).
fn update_building(cx: &mut Ctx, lane: &Lane, b: &U) {
    if !b.yes(F::Done).unwrap_or(false) {
        return; // (a site going up does nothing of its own: sim_buildings.gd _update_building's first line)
    }
    if idle_building(cx, lane, b) {
        count(12);
        return;
    }
    cx.call(sn!("_update_building"), &[b.var()]);
}
/// Most buildings (houses, farms, walls, storehouses) have nothing to do in a step: sim_buildings.gd
/// _update_building gets to its `return` having changed nothing. False: anything else.
fn idle_building(cx: &Ctx, lane: &Lane, b: &U) -> bool {
    // (what its type does each tick: 0 nothing; not worked out yet: the GDScript does that)
    if !matches!(lane.bflags.get_or_nil(&b.get(key!("type"))).try_to::<i64>(), Ok(0)) || b.len_of(key!("queue")) != 0 {
        return false;
    }
    if b.has(key!("auto")) && b.get(key!("auto")) != *key!("") {
        return false;
    }
    // (those inside heal once a second)
    (cx.tick() + b.id()) % TPS != 0 || b.len_of(key!("garrison")) == 0
}
/// sim_move.gd `_unstick(e)`, once a second: a unit that has somewhere to go but hasn't got more than a tile
/// from the same spot in STUCK_SECONDS tries another way (`_detour`, GDScript).
fn unstick(cx: &mut Ctx, e: &U) {
    const STUCK_SECONDS: i64 = 15;
    let pi = e.n(F::Pi);
    let Some((len, _)) = e.route(-1) else {
        if cx.on(NAT_MOVEMENT) {
            crate::movement::unstick(cx, &mut Ent::clone(e));
        } else {
            cx.call(sn!("_unstick"), &[e.var()]);
        }
        return;
    };
    if len == 0 || pi >= len {
        if e.has(key!("sk_t")) {
            e.erase(key!("sk_t"));
        }
        return;
    }
    let x = e.n(F::X);
    let y = e.n(F::Y);
    let tick = cx.tick();
    if !e.has(key!("sk_t")) || (x - e.int_or(key!("sk_x"), 0)).abs() > M || (y - e.int_or(key!("sk_y"), 0)).abs() > M {
        e.set_int(key!("sk_x"), x);
        e.set_int(key!("sk_y"), y);
        e.set_int(key!("sk_t"), tick);
        return;
    }
    if tick - e.int_or(key!("sk_t"), 0) < STUCK_SECONDS * TPS {
        return;
    }
    e.set_int(key!("sk_t"), tick);
    if cx.on(NAT_MOVEMENT) {
        crate::movement::detour(cx, &mut Ent::clone(e));
    } else {
        cx.call(sn!("_detour"), &[e.var()]);
    }
}
fn do_attack(cx: &mut Ctx, e: &Ent) {
    count(10);
    if cx.on(NAT_COMBAT) {
        crate::combat::do_attack(cx, &mut e.clone());
    } else {
        cx.call(sn!("_do_attack"), &[e.var()]);
    }
}
fn do_garrison(cx: &mut Ctx, e: &Ent) {
    count(11);
    cx.call(sn!("_do_garrison"), &[e.var()]);
}
fn do_retire(cx: &mut Ctx, e: &Ent) {
    count(11);
    cx.call(sn!("_do_retire"), &[e.var()]);
}
fn do_cannibal(cx: &mut Ctx, e: &Ent) {
    count(11);
    if cx.on(NAT_SEASONS) {
        crate::seasons::do_cannibal(cx, &mut e.clone());
    } else {
        cx.call(sn!("_do_cannibal"), &[e.var()]);
    }
}
fn do_feast(cx: &mut Ctx, e: &Ent) {
    count(11);
    if cx.on(NAT_SEASONS) {
        crate::seasons::do_feast(cx, &mut e.clone());
    } else {
        cx.call(sn!("_do_feast"), &[e.var()]);
    }
}
fn do_build(cx: &mut Ctx, e: &Ent) {
    count(11);
    if cx.on(NAT_ECONOMY) {
        crate::economy::do_build(cx, &mut e.clone());
    } else {
        cx.call(sn!("_do_build"), &[e.var()]);
    }
}
fn do_craft(cx: &mut Ctx, e: &Ent) {
    count(11);
    if cx.on(NAT_ECONOMY) {
        crate::economy::do_craft(cx, &mut e.clone());
    } else {
        cx.call(sn!("_do_craft"), &[e.var()]);
    }
}

/// sim_move.gd `step_move(e)` from Rust: the native one when movement is on in this Sim.
pub fn sys_step_move(cx: &mut Ctx, e: &Ent) -> bool {
    if cx.on(NAT_MOVEMENT) {
        crate::movement::step_move(cx, &mut e.clone())
    } else {
        cx.call(sn!("step_move"), &[e.var()]).to::<bool>()
    }
}

/// sim_move.gd `_move_near(e, t)` from Rust: the native one when movement is on in this Sim.
pub fn sys_move_near(cx: &mut Ctx, e: &Ent, t: &Ent) {
    if cx.on(NAT_MOVEMENT) {
        crate::movement::move_near(cx, &mut e.clone(), &mut t.clone());
    } else {
        cx.call(sn!("_move_near"), &[e.var(), t.var()]);
    }
}

