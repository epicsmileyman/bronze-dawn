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
    cx.units().dict(&e.get(key!("type"))).expect("udef: no such unit type")
}

/// `bdef(e)`: D["buildings"][e["type"]]
pub fn bdef(cx: &Ctx, e: &Ent) -> Ent {
    cx.buildings().dict(&e.get(key!("type"))).expect("bdef: no such building type")
}

/// `D["resources"].get(e["type"], {})`
pub fn rdef(cx: &Ctx, e: &Ent) -> Ent {
    cx.resources().dict(&e.get(key!("type"))).unwrap_or_else(|| Ent(VarDictionary::new()))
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
        e.set(key!("key"), &k);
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
    pub slots: std::sync::Arc<crate::slots::Slots>,
    copy: crate::copy::Copy,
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

    /// Which sources this library was built from (tools/native_build.sh: a hash of native/bd_sim).
    #[func]
    fn src_stamp(&self) -> GString {
        GString::from(crate::SRC_STAMP)
    }

    /// The hot fields' places remembered from now on, or not (src/slots.rs).
    #[func]
    fn slots_on(&self, on: bool) {
        self.slots.set_on(on);
    }
    /// This entity is leaving `ents`, or is about to lose a field that has a slot.
    #[func]
    fn slot_drop(&self, id: i64) {
        self.slots.drop_id(id);
    }
    /// Every place forgotten: after a wholesale change to `ents` between two steps.
    #[func]
    fn slot_reset(&self) {
        self.slots.reset();
    }
    /// Still in use? (false: never switched on, or a guard switched them off)
    #[func]
    fn slots_in_use(&self) -> bool {
        self.slots.is_on()
    }
    /// "" or what is wrong with the table (tests).
    #[func]
    fn slot_check(&self, sim: Gd<RefCounted>) -> GString {
        GString::from(&self.slots.check(Ctx::new(sim).ents()))
    }

    // ---- the copy for drawing (src/copy.rs; sim.gd snapshot())
    /// The table to fill, or null: not here (sim.gd copies by itself).
    #[func]
    fn copy_begin(&self, ents: VarDictionary, last: VarDictionary, prev: VarDictionary, parts: i64) -> Variant {
        match self.copy.begin(&ents, &last, &prev) {
            Some(d) => {
                self.copy.parts(parts.max(1) as usize);
                d.to_variant()
            }
            None => Variant::nil(),
        }
    }
    /// Part i of k; several cores may each do one at the same time.
    #[func]
    fn copy_part(&self, i: i64, k: i64) {
        self.copy.part(i.max(0) as usize, k.max(1) as usize);
    }
    #[func]
    fn copy_end(&self, active: VarArray) -> VarDictionary {
        self.copy.end(&active)
    }
    /// `v` copied through and through, what is unchanged since `last` shared with it. Null: not here.
    #[func]
    fn shared_copy(&self, v: Variant, last: Variant) -> Variant {
        crate::copy::shared_copy(&v, &last).unwrap_or_default()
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

    #[func]
    fn checksum(&self, sim: Gd<RefCounted>) -> i64 {
        checksum(&Ctx::new(sim))
    }
    #[func]
    fn checksum_by_name(&self, sim: Gd<RefCounted>) -> i64 {
        checksum_by_name(&Ctx::new(sim))
    }

    // ---- the screen's own loops over the game (src/view.rs)
    #[func]
    fn census(&self, sim: Gd<RefCounted>, ids: VarArray, mine: i64) -> VarDictionary {
        crate::view::census(&Ctx::new(sim), &ids, mine)
    }
    #[func]
    fn fog_pass(&self, sim: Gd<RefCounted>, about: VarDictionary) -> VarArray {
        crate::view::fog_pass(&Ctx::new(sim), &Ent(about))
    }
    #[func]
    fn fog_view(&self, sim: Gd<RefCounted>, about: VarDictionary) -> VarArray {
        crate::view::fog_view(&Ctx::new(sim), &Ent(about))
    }

    /// sim.gd `step_units`' loop (src/step.rs): from ids[from]; returns where it stopped.
    #[func]
    fn step_units(&self, sim: Gd<RefCounted>, ids: VarArray, from: i64, budget_us: i64) -> i64 {
        crate::step::step_units(&mut Ctx::new(sim), &ids, from as usize, budget_us) as i64
    }

    /// {what: how many times} since the library started (src/step.rs STATS).
    #[func]
    fn loop_stats(&self) -> VarDictionary {
        let mut d = VarDictionary::new();
        for (i, nm) in crate::step::STAT_NAMES.iter().enumerate() {
            let n = crate::step::STATS[i].load(std::sync::atomic::Ordering::Relaxed) as i64;
            d.set(&GString::from(*nm).to_variant(), &n.to_variant());
        }
        for (i, nm) in ["t move", "t gather", "t return", "t idle", "t attack", "t build", "t garrison", "t retire", "t cannibal", "t feast", "t craft", "t drown", "t other", "t buildings"].iter().enumerate() {
            let n = crate::step::TNS[i].load(std::sync::atomic::Ordering::Relaxed) as i64;
            if n == 0 {
                continue; // (step.rs TIMING off)
            }
            d.set(&GString::from(*nm).to_variant(), &n.to_variant());
        }
        d
    }

    #[func]
    fn entity_hashes(&self, sim: Gd<RefCounted>) -> PackedInt64Array {
        PackedInt64Array::from(entity_hashes(&Ctx::new(sim)).as_slice())
    }
}

fn int_of(v: &Variant) -> i64 {
    match v.get_type() {
        VariantType::FLOAT => v.to::<f64>() as i64,
        _ => v.to::<i64>(),
    }
}

/// `str(v).hash()` for a field holding a String (absent: the hash of "").
fn str_hash(v: &Variant) -> i64 {
    if v.get_type() == VariantType::STRING {
        v.to::<GString>().hash_u32() as i64
    } else {
        v.stringify().hash_u32() as i64
    }
}

/// sim.gd `entity_hashes()`: [id, hash, id, hash...] of units, buildings and players, for desync reports.
pub fn entity_hashes(cx: &Ctx) -> Vec<i64> {
    const MASK: i64 = 0x7fffffffffff;
    let active = ints(&cx.get_arr(sn!("active")));
    let nplayers = cx.players().len();
    let mut out = Vec::with_capacity(active.len() * 2 + nplayers * 2);
    let empty = GString::new().hash_u32() as i64;
    for id in active {
        let e = cx.ent(id).expect("an id in `active` with no entity");
        let x = if e.has(key!("x")) { e.int_or(key!("x"), 0) } else { e.int_or(key!("tx"), 0) };
        let y = if e.has(key!("y")) { e.int_or(key!("y"), 0) } else { e.int_or(key!("ty"), 0) };
        let mut h = x.wrapping_add(y.wrapping_mul(3)).wrapping_add(e.int(key!("hp")).wrapping_mul(11)).wrapping_add(e.int_or(key!("amount"), 0).wrapping_mul(5));
        let st = e.get(key!("st"));
        let sth = if st.is_nil() { empty } else { str_hash(&st) };
        h = h
            .wrapping_mul(31)
            .wrapping_add(e.int_or(key!("owner"), -1).wrapping_mul(7))
            .wrapping_add(sth)
            .wrapping_add(e.int_or(key!("tgt"), 0).wrapping_mul(13))
            .wrapping_add(e.int_or(key!("carry_n"), 0).wrapping_mul(17))
            & MASK;
        h = h
            .wrapping_mul(31)
            .wrapping_add(e.int_or(key!("claim"), -1).wrapping_mul(3))
            .wrapping_add(e.len_of(key!("garrison")) * 19)
            .wrapping_add(e.len_of(key!("queue")) * 23)
            .wrapping_add(e.flag(key!("alive")) as i64)
            .wrapping_add(if e.flag(key!("cold")) { 2 } else { 0 })
            & MASK;
        out.push(id);
        out.push(h);
    }
    for slot in 0..nplayers {
        let p = cx.player(slot as i64);
        let mut h = p.int_or(key!("tech_points"), 0) + p.len_of(key!("techs")) * 7 + str_hash(&p.get(key!("civ")));
        let res = p.dict(key!("res")).expect("player res");
        for v in res.0.values_shared() {
            h = h.wrapping_mul(31).wrapping_add(int_of(&v)) & MASK;
        }
        out.push(-(p.int_or(key!("slot"), 0) + 1));
        out.push(h);
    }
    out
}

/// sim.gd `checksum()`: the number the PCs of a multiplayer game compare.
pub fn checksum(cx: &Ctx) -> i64 {
    match crate::copy::checksum_things(cx.ents(), &cx.get_arr(sn!("order")), cx.tick()) {
        Some(h) => checksum_rest(cx, h),
        None => checksum_by_name(cx),
    }
}

/// The same, every field looked up by its name (tests compare the two).
pub fn checksum_by_name(cx: &Ctx) -> i64 {
    const MASK: i64 = 0x7fffffff;
    let mut h = cx.tick();
    for id in ints(&cx.get_arr(sn!("order"))) {
        let e = cx.ent(id).expect("an id in `order` with no entity");
        let x = if e.has(key!("x")) { e.int_or(key!("x"), 0) } else { e.int_or(key!("tx"), 0) };
        let y = if e.has(key!("y")) { e.int_or(key!("y"), 0) } else { e.int_or(key!("ty"), 0) };
        h = (h * 31
            + id * 7
            + e.owner() * 19
            + if e.flag(key!("slave")) { 23 } else { 0 }
            + x
            + y * 3
            + e.int(key!("hp")) * 11
            + e.int_or(key!("amount"), 0)
            + if e.flag(key!("alive")) { 5 } else { 0 }
            + e.len_of(key!("garrison")) * 13
            + e.int_or(key!("claim"), -1) * 17
            + if e.flag(key!("cold")) { 3 } else { 0 })
            & MASK;
    }
    checksum_rest(cx, h)
}

fn checksum_rest(cx: &Ctx, mut h: i64) -> i64 {
    const MASK: i64 = 0x7fffffff;
    for slot in 0..cx.players().len() {
        let p = cx.player(slot as i64);
        let res = p.dict(key!("res")).expect("player res");
        for v in res.0.values_shared() {
            h = (h * 31 + int_of(&v)) & MASK;
        }
        let civ_len = p.get(key!("civ")).to::<GString>().len() as i64;
        h = (h * 31 + p.int_or(key!("tech_points"), 0) + civ_len * 7 + p.len_of(key!("techs"))) & MASK;
    }
    let prices = Ent(cx.get_dict(sn!("prices")));
    let mut pk = prices.0.keys_array();
    pk.sort_unstable(); // (Godot's own sort, as `pk.sort()`)
    for r in pk.iter_shared() {
        h = (h * 31 + prices.int_or(&r, 0)) & MASK;
    }
    let dis = Ent(cx.get_dict(sn!("disaster")));
    h = (h * 31 + dis.int_or(key!("start"), 0) + dis.int_or(key!("x"), 0) + dis.int_or(key!("y"), 0) + dis.len_of(key!("burning"))) & MASK;
    let paved = cx.get_dict(sn!("paved"));
    let mut pv = 0i64;
    for v in paved.values_shared() {
        pv += v.to::<i64>() + 1;
    }
    h = (h * 31 + cx.get_dict(sn!("roads")).len() as i64 * 7 + cx.get_dict(sn!("wear")).len() as i64 + paved.len() as i64 * 13 + pv) & MASK;
    h
}
