//! sim_base.gd's small helpers, exactly as the GDScript works them out. Every system module uses these
//! directly (`core::dist_to(&cx, &e, &t)`): they are the one part of another file a module may call
//! without going through `cx.call`. Owner: r2_rust (the base). Also the BdCore class: what the
//! GDScript core (sim.gd / sim_base.gd) hands over to Rust.
use crate::store::*;
use crate::{key, sn};
use godot::prelude::*;

/// `isqrt(v)`: int(sqrt(float(v)))
#[inline]
pub fn isqrt(v: i64) -> i64 {
    (v as f64).sqrt() as i64
}

/// GDScript's `int(round(v))`: halves away from zero (f64::round does the same).
#[inline]
pub fn round_int(v: f64) -> i64 {
    v.round() as i64
}

/// GDScript's clampi
#[inline]
pub fn clampi(v: i64, lo: i64, hi: i64) -> i64 {
    if v < lo {
        lo
    } else if v > hi {
        hi
    } else {
        v
    }
}

#[inline]
pub fn idx(cx: &Ctx, x: i64, y: i64) -> i64 {
    y * cx.n() + x
}

#[inline]
pub fn inb(cx: &Ctx, x: i64, y: i64) -> bool {
    let n = cx.n();
    x >= 0 && y >= 0 && x < n && y < n
}

/// `tile_of(e)`
#[inline]
pub fn tile_of(e: &Ent) -> (i64, i64) {
    (e.x() / M, e.y() / M)
}

/// `udef(e)`: D["units"][e["type"]]
pub fn udef(cx: &Ctx, e: &Ent) -> Ent {
    let units = cx.data().get_or_nil(key!("units")).to::<VarDictionary>();
    Ent(units.get_or_nil(&e.get(key!("type"))).to::<VarDictionary>())
}

/// `bdef(e)`: D["buildings"][e["type"]]
pub fn bdef(cx: &Ctx, e: &Ent) -> Ent {
    let b = cx.data().get_or_nil(key!("buildings")).to::<VarDictionary>();
    Ent(b.get_or_nil(&e.get(key!("type"))).to::<VarDictionary>())
}

/// `D["resources"].get(e["type"], {})`
pub fn rdef(cx: &Ctx, e: &Ent) -> Ent {
    let r = cx.data().get_or_nil(key!("resources")).to::<VarDictionary>();
    Ent::from_variant(&r.get_or_nil(&e.get(key!("type")))).unwrap_or_else(|| Ent(VarDictionary::new()))
}

/// `D["game"]`
pub fn game(cx: &Ctx) -> Ent {
    Ent(cx.data().get_or_nil(key!("game")).to::<VarDictionary>())
}

/// `stat(e, s, dflt)`: the player's worked-out number for this kind of unit/building. `s` is a `key!`.
/// (Writes e["key"] the first time, as the GDScript does: the same key order in the entity.)
pub fn stat(cx: &Ctx, e: &Ent, s: &Variant, dflt: f64) -> f64 {
    let owner = e.owner();
    if owner < 0 {
        return dflt;
    }
    let mut k = e.get(key!("key"));
    if k.is_nil() {
        let ty = e.get(key!("type")).to::<GString>().to_string();
        let ks = if e.is_unit() { format!("unit:{ty}") } else { format!("building:{ty}") };
        k = GString::from(&ks).to_variant();
        e.clone().set(key!("key"), &k);
    }
    let cache = cx.player(owner).dict(key!("cache")).expect("player cache");
    match cache.dict(&k) {
        Some(c) => c.float_or(s, dflt),
        None => dflt,
    }
}

/// `max_hp(e)`
pub fn max_hp(cx: &Ctx, e: &Ent) -> i64 {
    round_int(stat(cx, e, key!("hp"), 1.0))
}

/// `is_military(e)`: a unit without the "civilian" tag
pub fn is_military(cx: &Ctx, e: &Ent) -> bool {
    if !e.is_unit() {
        return false;
    }
    !udef(cx, e).arr(key!("tags")).contains(key!("civilian"))
}

/// `size_of(e)`
pub fn size_of(cx: &Ctx, e: &Ent) -> i64 {
    if e.is_building() {
        return bdef(cx, e).int_or(key!("size"), 1);
    }
    if e.is_resource() {
        return rdef(cx, e).int_or(key!("size"), 1);
    }
    1
}

/// `center_milli(e)`
pub fn center_milli(cx: &Ctx, e: &Ent) -> (i64, i64) {
    if e.is_unit() {
        return (e.x(), e.y());
    }
    if e.has(key!("ax")) {
        return (e.int(key!("ax")), e.int(key!("ay")));
    }
    let n = size_of(cx, e);
    (e.int(key!("tx")) * M + n * M / 2, e.int(key!("ty")) * M + n * M / 2)
}

/// `dist_to(e, t)`: milli-tiles from unit e to the nearest point of t
pub fn dist_to(cx: &Ctx, e: &Ent, t: &Ent) -> i64 {
    if t.is_unit() || t.has(key!("ax")) {
        let (cx_, cy_) = center_milli(cx, t);
        let dx = cx_ - e.x();
        let dy = cy_ - e.y();
        return isqrt(dx * dx + dy * dy);
    }
    let n = size_of(cx, t);
    let ux = e.x();
    let uy = e.y();
    let tx = t.int(key!("tx"));
    let ty = t.int(key!("ty"));
    let px = clampi(ux, tx * M, (tx + n) * M);
    let py = clampi(uy, ty * M, (ty + n) * M);
    let ex = px - ux;
    let ey = py - uy;
    isqrt(ex * ex + ey * ey)
}

/// `rand(n)`: THE game's random numbers. Reads and writes sim.rng_state, so GDScript and Rust draws
/// interleave exactly as before.
pub fn rand(cx: &mut Ctx, n: i64) -> i64 {
    let s = (cx.get_int(sn!("rng_state")).wrapping_mul(1103515245).wrapping_add(12345)) & 0x7fffffff;
    cx.set(sn!("rng_state"), &s.to_variant());
    (s >> 8) % n.max(1)
}

/// What sim.gd / sim_base.gd hand over. (Functions take `&self` only: they may run on any thread.)
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdCore {
    base: Base<RefCounted>,
}

#[godot_api]
impl BdCore {
    /// The version of the boundary: sim_base.gd refuses a library built for another (an old .dll left
    /// beside a new .exe) and plays on the GDScript.
    #[func]
    fn abi(&self) -> i64 {
        crate::ABI
    }

    #[func]
    fn dist_to(&self, sim: Gd<RefCounted>, e: VarDictionary, t: VarDictionary) -> i64 {
        dist_to(&Ctx::new(sim), &Ent(e), &Ent(t))
    }

    #[func]
    fn stat(&self, sim: Gd<RefCounted>, e: VarDictionary, s: Variant, dflt: f64) -> f64 {
        stat(&Ctx::new(sim), &Ent(e), &s, dflt)
    }

    #[func]
    fn is_military(&self, sim: Gd<RefCounted>, e: VarDictionary) -> bool {
        is_military(&Ctx::new(sim), &Ent(e))
    }

    #[func]
    fn center_milli(&self, sim: Gd<RefCounted>, e: VarDictionary) -> Vector2i {
        let (x, y) = center_milli(&Ctx::new(sim), &Ent(e));
        Vector2i::new(x as i32, y as i32)
    }

    #[func]
    fn rand(&self, sim: Gd<RefCounted>, n: i64) -> i64 {
        rand(&mut Ctx::new(sim), n)
    }
}
