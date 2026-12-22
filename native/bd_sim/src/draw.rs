//! Drawing, not the simulation: the loops that fill the graphics card's tables for the units on screen
//! (scripts/game/game_units.gd `_gu_build`, `_gu_work` and `_gu_btab`). One call in with a table of
//! everything needed, packed arrays out. It only READS the game: the only tables written to are the
//! view's own (named in `gu_fill`), at the very end, or not at all when something was missing.
//! The GDScript is the reference and the fallback (tests/suite/draw_native_qa compares the two, bit for bit).
//!
//! Numbers: GDScript's floats are f64 and a Vector2's x and y f32, so the order of the steps and every
//! rounding to f32 (`p`, the areas) are as in the GDScript.
use crate::core::v2;
use crate::key;
use crate::store::*;
use godot::prelude::*;
use std::collections::{HashMap, HashSet};
use std::hash::{BuildHasherDefault, Hasher};

/// Goes up when gu_fill / gu_btab change shape (scripts/game/game_units.gd DRAW_ABI must match).
const DRAW_ABI: i64 = 2;

pub(crate) const HALF_W: f64 = 32.0;
pub(crate) const HALF_H: f64 = 16.0;
const UNIT_H: f64 = 32.0;
const TARGET_DX: f64 = 6.4;
const FLOATS: usize = 16; // per instance (GU_FLOATS)
pub(crate) const VCELL: i64 = 4; // vision.gd's CELL
const K_BAND: u32 = 51;
const K_DEPTH: u32 = 42;
const K_ID: u32 = 17;
const K_MAXI: usize = 65535;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdDraw {
    base: Base<RefCounted>,
}

#[godot_api]
impl BdDraw {
    #[func]
    fn abi(&self) -> i64 {
        DRAW_ABI
    }

    /// The constants this file shares with the GDScript, for the test to compare.
    #[func]
    fn consts(&self) -> VarArray {
        varray![HALF_W, HALF_H, UNIT_H, TARGET_DX, FLOATS as i64, VCELL, M]
    }

    /// `_gu_work` (job["now_main"] false) or `_gu_build`'s loop (true): its results go into `job`. False:
    /// nothing was done, use the GDScript. (Also what Godot gets should this ever panic.)
    #[func]
    fn gu_fill(&self, job: VarDictionary) -> bool {
        gu_fill(&Ent(job)).is_some()
    }

    /// The same ahead of its time, on another core: the units of a step that is made but not shown yet
    /// (game_units.gd `_gu_lead`). job["btab"] is worked out here too; `last` and `hit` are the job's own.
    #[func]
    fn gu_lead(&self, job: VarDictionary) -> bool {
        let job = Ent(job);
        let done = (|| {
            let b = gu_btab(&job.dict(key!("btab_of"))?)?;
            job.set(key!("btab"), &b.to_variant());
            // (and who is on screen, for the sounds: their tables are at hand here)
            crate::view::near(&job.dict(key!("near"))?)?;
            gu_fill(&job)
        })();
        done.is_some()
    }

    /// `_gu_btab`: null if it can't (then the GDScript does it).
    #[func]
    fn gu_btab(&self, job: VarDictionary) -> Variant {
        gu_btab(&Ent(job)).map_or(Variant::nil(), |d| d.to_variant())
    }
}

/// A quick hash for ids and short names (nobody hostile chooses them).
#[derive(Default)]
pub(crate) struct Fx(u64);
impl Hasher for Fx {
    fn finish(&self) -> u64 {
        self.0 ^ (self.0 >> 29)
    }
    fn write(&mut self, b: &[u8]) {
        for c in b {
            self.write_u64(*c as u64);
        }
    }
    fn write_u64(&mut self, v: u64) {
        self.0 = (self.0.rotate_left(5) ^ v).wrapping_mul(0x517c_c1b7_2722_0a95);
    }
    fn write_i64(&mut self, v: i64) {
        self.write_u64(v as u64);
    }
    fn write_u32(&mut self, v: u32) {
        self.write_u64(v as u64);
    }
    fn write_usize(&mut self, v: usize) {
        self.write_u64(v as u64);
    }
}
pub(crate) type Map<K, V> = HashMap<K, V, BuildHasherDefault<Fx>>;
pub(crate) type Set<K> = HashSet<K, BuildHasherDefault<Fx>>;

/// Type names as small numbers, for the length of one call.
#[derive(Default)]
pub(crate) struct Names {
    ids: Map<Vec<char>, u32>,
    names: Vec<String>,
}
impl Names {
    pub(crate) fn of(&mut self, v: &Variant) -> u32 {
        let s = v.stringify();
        if let Some(i) = self.ids.get(s.chars()) {
            return *i;
        }
        let i = self.names.len() as u32;
        self.names.push(s.to_string());
        self.ids.insert(s.chars().to_vec(), i);
        i
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum St {
    Move,
    Gather,
    Return,
    Idle,
    Attack,
    Build,
    Cannibal,
    Craft,
    Special, // drown, feast, retire: always the old path
    Other,
}

pub(crate) fn st_of(e: &Ent) -> St {
    let v = e.get(key!("st")).stringify();
    let c = v.chars();
    let is = |s: &str| c.len() == s.len() && c.iter().copied().eq(s.chars());
    match c.first() {
        Some('m') if is("move") => St::Move,
        Some('g') if is("gather") => St::Gather,
        Some('r') if is("return") => St::Return,
        Some('r') if is("retire") => St::Special,
        Some('i') if is("idle") => St::Idle,
        Some('a') if is("attack") => St::Attack,
        Some('b') if is("build") => St::Build,
        Some('c') if is("cannibal") => St::Cannibal,
        Some('c') if is("craft") => St::Craft,
        Some('d') if is("drown") => St::Special,
        Some('f') if is("feast") => St::Special,
        _ => St::Other,
    }
}

/// A place in thousandths of a tile (a Vector2 or Vector2i of the tables of positions).
fn place(v: &Variant) -> Option<(f64, f64)> {
    match v.get_type() {
        VariantType::VECTOR2 => {
            let p = v.to::<Vector2>();
            Some((p.x as f64, p.y as f64))
        }
        VariantType::VECTOR2I => {
            let p = v.to::<Vector2i>();
            Some((p.x as f64, p.y as f64))
        }
        _ => None,
    }
}

/// `Rect2.has_point`
#[inline]
pub(crate) fn within(r: &Rect2, x: f32, y: f32) -> bool {
    !(x < r.position.x || y < r.position.y || x >= r.position.x + r.size.x || y >= r.position.y + r.size.y)
}

pub(crate) fn bools(v: Variant) -> Option<Vec<bool>> {
    Some(v.try_to::<VarArray>().ok()?.iter_shared().map(|b| b.booleanize()).collect())
}

pub(crate) fn bytes(job: &Ent, k: &Variant) -> Option<PackedByteArray> {
    job.get(k).try_to::<PackedByteArray>().ok()
}

/// What the units of one kind and owner share: an entry of `_gu_wkind`.
struct Kind {
    ok: bool, // drawn from the atlas at all
    frames: i64,
    fw: i64,
    fh: i64,
    foot: f64,
    rows: Option<Ent>,
    nf: i64,
    carry: bool,
    builds: bool,
    mhp: i64,
    cs: f64,
    slot: Vector2i,
    cslot: Vector2i,
    rowc: Vec<Option<Option<i64>>>, // act -> its row in the sheet, None: it has none (looked up as met)
}

impl Kind {
    fn of(v: &Variant) -> Option<Kind> {
        let a = v.try_to::<VarArray>().ok()?;
        let none = Vector2i::new(-1, -1);
        if a.is_empty() {
            return Some(Kind { ok: false, frames: 1, fw: 0, fh: 0, foot: 0.0, rows: None, nf: 1, carry: false, builds: false, mhp: 0, cs: 0.0,
                slot: none, cslot: none, rowc: Vec::new() });
        }
        if a.len() < 15 {
            return None;
        }
        let e = |i: usize| a.at(i);
        let int = |i: usize| num(&e(i)).map(|x| x as i64);
        let slot = e(13).try_to::<Vector2i>().ok()?;
        Some(Kind {
            ok: slot.x >= 0,
            frames: int(1)?,
            fw: int(2)?,
            fh: int(3)?,
            foot: num(&e(4))?,
            rows: Some(Ent(e(5).try_to::<VarDictionary>().ok()?)),
            nf: int(6)?.max(1),
            carry: !e(7).is_nil(),
            builds: e(8).booleanize(),
            mhp: int(9)?,
            cs: num(&e(11))?,
            slot,
            cslot: e(14).try_to::<Vector2i>().ok()?,
            rowc: Vec::new(),
        })
    }
    fn row(&mut self, act: usize, acts: &[Variant]) -> Option<i64> {
        if self.rowc.len() <= act {
            self.rowc.resize(act + 1, None);
        }
        *self.rowc[act].get_or_insert_with(|| {
            let r = self.rows.as_ref()?.get(&acts[act]);
            num(&r).map(|x| x as i64)
        })
    }
}

fn num(v: &Variant) -> Option<f64> {
    match v.get_type() {
        VariantType::INT => Some(v.to::<i64>() as f64),
        VariantType::FLOAT => Some(v.to::<f64>()),
        VariantType::BOOL => Some(v.to::<bool>() as i64 as f64),
        _ => None,
    }
}

/// `_target_dx` (game_view.gd)
fn target_dx(e: &Ent, ents: &VarDictionary, sizes: &Ent, vcos: f64, vsin: f64) -> f64 {
    let Some(t) = ent_in(ents, e.int_or(key!("tgt"), 0)) else { return 0.0 };
    let m = M as f64;
    let (mut dx, mut dy);
    if t.is_unit() {
        dx = t.float_or(key!("x"), 0.0) / m;
        dy = t.float_or(key!("y"), 0.0) / m;
    } else if t.has(key!("ax")) {
        dx = t.float_or(key!("ax"), 0.0) / m;
        dy = t.float_or(key!("ay"), 0.0) / m;
    } else {
        let half = sizes.float_or(&t.get(key!("type")), 1.0) * 0.5;
        dx = t.float_or(key!("tx"), 0.0) + half;
        dy = t.float_or(key!("ty"), 0.0) + half;
    }
    dx -= e.float_or(key!("x"), 0.0) / m;
    dy -= e.float_or(key!("y"), 0.0) / m;
    ((dx * vcos - dy * vsin) - (dx * vsin + dy * vcos)) * HALF_W
}

fn gu_fill(job: &Ent) -> Option<()> {
    // (on the main thread, as _gu_build: the view's own tables are written to, and a kind or target that
    // isn't in the tables stops it, to be called again; else as the worker, _gu_work)
    let main = job.flag(key!("now_main"));
    // (main, but on another core, ahead of time: what the view's own tables are to be told is handed back, and
    // units of a kind not in the tables yet are drawn the old way this once)
    let lead = job.flag(key!("lead"));
    let ents = job.dict(key!("ents"))?.0;
    let grid = job.dict(key!("grid"))?.0;
    let prev = job.dict(key!("prev"))?;
    let at_begin = job.dict(key!("at_begin"))?;
    let stepping = job.flag(key!("stepping"));
    let tick = job.int_or(key!("tick"), 0);
    let now = job.int_or(key!("now"), 0);
    let n = job.int_or(key!("N"), 0);
    let area = job.get(key!("area")).try_to::<Rect2>().ok()?;
    let view = job.get(key!("view")).try_to::<Rect2>().ok()?;
    let kinds = job.dict(key!("kinds"))?;
    let acts_t = job.dict(key!("acts"))?;
    let starving = bools(job.get(key!("starving")))?;
    let friends = bools(job.get(key!("friends")))?;
    let cols: Vec<Color> = job.get(key!("cols")).try_to::<VarArray>().ok()?.iter_shared().filter_map(|c| c.try_to::<Color>().ok()).collect();
    let my_slot = job.int_or(key!("my_slot"), 0);
    let sel: Set<i64> = job.get(key!("sel")).try_to::<VarDictionary>().ok()?.keys_shared().filter_map(|k| k.try_to::<i64>().ok()).collect();
    let lod = job.flag(key!("lod"));
    let anim = job.flag(key!("anim"));
    let fx2 = job.flag(key!("fx2"));
    let want_dust = job.flag(key!("want_dust"));
    let fog = job.flag(key!("fog"));
    let keep_units = job.flag(key!("keep_units"));
    let vis = bytes(job, key!("vis"))?;
    let vis = vis.as_slice();
    let seen_t = bytes(job, key!("seen"))?;
    let seen_t = seen_t.as_slice();
    let explored = bytes(job, key!("explored"))?;
    let explored = explored.as_slice();
    let vr = job.get(key!("vis_rect")).try_to::<Rect2i>().ok()?;
    let cells = job.int_or(key!("cells"), 0);
    let last = job.dict(key!("last"))?;
    let hitd = job.dict(key!("hit"))?;
    let reps = job.dict(key!("reps"))?;
    let vcos = job.float_or(key!("vcos"), 1.0);
    let vsin = job.float_or(key!("vsin"), 0.0);
    let turned = vsin != 0.0 || vcos != 1.0;
    let mid = job.float_or(key!("mid"), 0.0);
    let face_mul = job.int_or(key!("face_mul"), 1);
    let sface = job.dict(key!("sface"))?;
    let sizes = job.dict(key!("sizes"))?;
    let mut btab: Map<i64, Vec<f64>> = Map::default();
    for (k, v) in job.dict(key!("btab"))?.0.iter_shared() {
        btab.insert(k.try_to::<i64>().ok()?, v.try_to::<PackedFloat64Array>().ok()?.to_vec());
    }
    let (gx0, gx1) = (job.int_or(key!("gx0"), 0), job.int_or(key!("gx1"), -1));
    let (gy0, gy1) = (job.int_or(key!("gy0"), 0), job.int_or(key!("gy1"), -1));
    let m = M as f64;

    let mut names = Names::default();
    let mut kt: Vec<Option<Kind>> = Vec::new(); // this call's kinds (None: not in the table), as met...
    let mut krep: Vec<(Variant, i64)> = Vec::new(); // ...their names in the table, and a unit of each
    let mut kidx: Map<(i64, u32), usize> = Map::default();
    let mut acts: Vec<Variant> = vec!["".to_variant(), "build".to_variant()]; // the job animations met
    let mut act_of: Map<(u32, u32, bool), Option<usize>> = Map::default(); // a target's (k, type, alive) -> which

    let mut missing_k = VarDictionary::new();
    let mut missing_a = VarDictionary::new();
    let mut special: Vec<i64> = Vec::new();
    let mut seen: Set<i64> = Set::default();
    let mut ubuf: Vec<f32> = Vec::new();
    let mut keys: Vec<i64> = Vec::new();
    let mut shadow: Vec<f32> = Vec::new();
    let mut dust: Vec<f32> = Vec::new();
    let mut bars: Vec<f32> = Vec::new();
    let mut fills: Vec<f32> = Vec::new();
    let mut hits: Vec<(i64, Vector2)> = Vec::new();
    let mut faced: Vec<(i64, i64)> = Vec::new(); // facings seen now
    let mut hps: Vec<(i64, i64)> = Vec::new(); // hp to be remembered
    let mut flash: Vec<(i64, i64)> = Vec::new(); // unit -> when its flash ends (0: over)
    let mut n_plain = 0i64;

    for gy in gy0..=gy1 {
        for gx in gx0..=gx1 {
            let ul = grid.get_or_nil(&v2(gx, gy));
            if ul.is_nil() {
                continue;
            }
            for id in ints_any(&ul.try_to::<AnyArray>().ok()?) {
                if !seen.insert(id) {
                    continue;
                }
                let Some(e) = ent_in(&ents, id) else { continue };
                if !e.is_unit() {
                    continue;
                }
                let o = e.owner();
                let ty = names.of(&e.get(key!("type")));
                let ki = *kidx.entry((o, ty)).or_insert_with(|| {
                    let name = format!("{}:{}", o, names.names[ty as usize]).to_variant();
                    kt.push(Kind::of(&kinds.get(&name)));
                    krep.push((name, id));
                    kt.len() - 1
                });
                krep[ki].1 = id;
                let Some(kind) = kt[ki].as_mut() else {
                    if !main || !missing_k.contains_key(&krep[ki].0) {
                        missing_k.set(&krep[ki].0, id);
                    }
                    special.push(id);
                    continue;
                };
                if !kind.ok || keys.len() * 2 >= K_MAXI {
                    special.push(id);
                    continue;
                }
                // (as _gu_plain)
                let st = st_of(&e);
                let hp = e.int(key!("hp"));
                if matches!(st, St::Special | St::Cannibal | St::Craft)
                    || e.flag(key!("cold"))
                    || e.flag(key!("awol"))
                    || (hp < kind.mhp && sel.contains(&id))
                    || e.int_or(key!("bloody_until"), 0) > tick
                    || (o >= 0 && starving.get(o as usize).copied().unwrap_or(false))
                    || (st == St::Idle && o == my_slot && kind.builds && !e.flag(key!("arms")))
                {
                    special.push(id);
                    continue;
                }
                let since = if st == St::Idle || st == St::Move { 0 } else { tick - e.int(key!("act_tick")) };
                let mut act = 0usize;
                let mut act_row = 0i64;
                if anim && st != St::Idle && st != St::Move && since <= 3 {
                    if st == St::Build {
                        act = 1;
                    } else if st == St::Gather {
                        let tid = e.int_or(key!("tgt"), 0);
                        if let Some(t) = ent_in(&ents, tid) {
                            let alive = t.flag(key!("alive"));
                            let tk = names.of(&t.get(key!("k")));
                            let tt = names.of(&t.get(key!("type")));
                            let found = *act_of.entry((tk, tt, alive)).or_insert_with(|| {
                                let akey = format!("{}:{}{}", names.names[tk as usize], names.names[tt as usize], if alive { ":a" } else { "" }).to_variant();
                                let a = acts_t.get(&akey);
                                if a.is_nil() {
                                    missing_a.set(&akey, tid);
                                    return None;
                                }
                                Some(acts.iter().position(|x| *x == a).unwrap_or_else(|| {
                                    acts.push(a);
                                    acts.len() - 1
                                }))
                            });
                            let Some(a) = found else {
                                special.push(id);
                                continue;
                            };
                            act = a;
                        }
                    }
                    if act != 0 {
                        // (fishing: the rod and line; a job without its row: as the old path does)
                        match if acts[act] == *key!("fish") { None } else { kind.row(act, &acts) } {
                            Some(r) => act_row = r,
                            None => {
                                special.push(id);
                                continue;
                            }
                        }
                    }
                }
                let (xi, yi) = (e.x(), e.y());
                if fog && !(o >= 0 && friends.get(o as usize).copied().unwrap_or(false)) {
                    let (tx, ty) = (xi / M, yi / M);
                    let mut shown = false;
                    if tx >= 0 && ty >= 0 && tx < n && ty < n {
                        let i = (ty * n + tx) as usize;
                        shown = if keep_units {
                            *explored.get(i)? == 1
                        } else if tx >= vr.position.x as i64 && ty >= vr.position.y as i64 && tx < (vr.position.x + vr.size.x) as i64 && ty < (vr.position.y + vr.size.y) as i64 {
                            *vis.get(i)? == 1
                        } else {
                            *seen_t.get(((ty / VCELL) * cells + tx / VCELL) as usize)? == 1
                        };
                    }
                    if !shown {
                        continue;
                    }
                }
                let idv = id.to_variant();
                let (mut ex, mut ey) = (xi as f64, yi as f64);
                if stepping {
                    if let Some(ab) = place(&at_begin.get(&idv)) {
                        (ex, ey) = ab;
                    }
                }
                let mut tx = ex / m;
                let mut ty = ey / m;
                let (mut px, mut py) = (tx, ty);
                let pp = place(&prev.get(&idv));
                if let Some(pp) = pp {
                    px = pp.0 / m;
                    py = pp.1 / m;
                }
                let path_n = route_len(&e);
                let mut fc = e.int_or(key!("face"), 1);
                if turned {
                    let (mut dx, mut dy) = (tx - mid, ty - mid);
                    tx = mid + dx * vcos - dy * vsin;
                    ty = mid + dx * vsin + dy * vcos;
                    dx = px - mid;
                    dy = py - mid;
                    px = mid + dx * vcos - dy * vsin;
                    py = mid + dx * vsin + dy * vcos;
                }
                let p = Vector2::new(((tx - ty) * HALF_W) as f32, ((tx + ty) * HALF_H) as f32);
                // (the main thread's own way notes no facing for units outside the area)
                if main && !within(&area, p.x, p.y) {
                    continue;
                }
                if turned {
                    // which way it faces: to its target at work or in a fight, else by its move on screen
                    let mut tdx = 0.0;
                    if path_n == 0 && matches!(st, St::Attack | St::Gather | St::Build | St::Craft | St::Cannibal) {
                        tdx = target_dx(&e, &ents, &sizes, vcos, vsin);
                    }
                    let mut now_f = 0;
                    if tdx.abs() > TARGET_DX {
                        now_f = if tdx > 0.0 { 1 } else { -1 };
                    } else if let Some(pp) = pp {
                        let sdx = if main {
                            let (mx, my) = ((ex - pp.0) / m, (ey - pp.1) / m);
                            ((mx * vcos - my * vsin) - (mx * vsin + my * vcos)) * HALF_W
                        } else {
                            ((tx - ty) - (px - py)) * HALF_W
                        };
                        if sdx.abs() > 0.05 {
                            now_f = if sdx > 0.0 { 1 } else { -1 };
                        }
                    }
                    if now_f != 0 {
                        fc = now_f;
                        faced.push((id, fc));
                    } else {
                        fc = sface.int_or(&idv, fc * face_mul);
                    }
                }
                if !main && !within(&area, p.x, p.y) {
                    continue;
                }
                n_plain += 1;
                let (pxs, pys) = (p.x as f64, p.y as f64); // (its feet, as a Vector2 holds them)
                let (fw, fh) = (kind.fw as f64, kind.fh as f64);
                // hit since the last fill: its flash and sparks
                let mut rem = 0i64;
                if fx2 {
                    let lh = last.get(&idv);
                    let mut until = None;
                    if !lh.is_nil() && hp < num(&lh)? as i64 {
                        until = Some(now + 140);
                        flash.push((id, now + 140));
                        if within(&view, p.x, p.y) {
                            hits.push((id, p + Vector2::new(0.0, (-fh * 0.45) as f32)));
                        }
                    }
                    if main && (lh.is_nil() || num(&lh)? != hp as f64) {
                        hps.push((id, hp));
                    }
                    if until.is_none() {
                        until = num(&hitd.get(&idv)).map(|x| x as i64);
                    }
                    if let Some(u) = until {
                        rem = u - now;
                        if rem <= 0 {
                            flash.push((id, 0));
                            rem = 0;
                        }
                    }
                }
                if !main {
                    hps.push((id, hp));
                }
                // how far back it stood (eased away by the shader)
                let ddx = (px - py) * HALF_W - pxs;
                let ddy = (px + py) * HALF_H - pys;
                // its frame, as _draw_unit picks it
                let walk = 1 + (tick / 2 + id) % 2;
                let mut f = match st {
                    St::Move => walk,
                    St::Attack if since < 3 => 3,
                    St::Attack | St::Return if path_n > 0 => walk,
                    St::Gather | St::Build if since < 2 => if (tick / 3 + id) % 2 == 0 { 4 } else { 0 },
                    St::Gather | St::Build if path_n > 0 => walk,
                    _ => 0,
                };
                f = f.min(kind.frames - 1);
                let (mut row, mut code) = (0, 0);
                if act != 0 {
                    row = act_row;
                    f = 0;
                    code = kind.nf.min(15) * 16 + ((id * 3) % kind.nf) % 16;
                }
                let sg = if fc < 0 { -1.0 } else { 1.0 };
                let at = ubuf.len() / FLOATS;
                put(&mut ubuf, [fw, 0.0, ddx, pxs - fw / 2.0, 0.0, fh, ddy, pys - fh + kind.foot,
                    (f * 2 + e.has(key!("slave")) as i64) as f64 / 255.0, code as f64 / 255.0, (rem as f64).clamp(0.0, 255.0) / 255.0, 1.0,
                    kind.slot.x as f64, (kind.slot.y as i64 + row * kind.fh) as f64, sg * fw, fh]);
                // its depth row; behind a building of the same row that stands in front of it and may overlap it
                let mut band = (tx + ty).floor() as i64;
                let ukey = ((tx + ty) * 256.0).floor();
                if let Some(brow) = btab.get(&band) {
                    let across = tx - ty;
                    if brow.chunks_exact(4).any(|q| (q[0] > ukey || (q[0] == ukey && q[1] > id as f64)) && (q[2] - across).abs() < q[3]) {
                        band -= 1;
                    }
                }
                // carrying a load home: on the shoulder, right after the unit
                let mut carried = false;
                if code == 0 && kind.carry && !lod && kind.cslot.x >= 0 && e.int(key!("carry_n")) > 0 {
                    let ct = e.get(key!("carry_t"));
                    let ci = [key!("food"), key!("wood"), key!("clay"), key!("metal")].iter().position(|c| **c == ct);
                    if let Some(ci) = ci {
                        let cs = kind.cs;
                        put(&mut ubuf, [cs, 0.0, ddx, pxs - cs / 2.0 - 4.0 * sg, 0.0, cs, ddy, pys - fh * 0.78,
                            0.0, if st == St::Move || st == St::Return { 1.0 } else { 0.0 }, 0.0, 0.75,
                            kind.cslot.x as f64 + ci as f64 * cs, kind.cslot.y as f64, cs * sg, fh * 0.78]);
                        carried = true;
                    }
                }
                keys.push(((band + 2).clamp(0, 4095) << K_BAND) | ((ukey as i64 - band * 256).clamp(0, 511) << K_DEPTH)
                    | ((id & 0x1FF_FFFF) << K_ID) | ((carried as i64) << 16) | at as i64);
                // hurt: its health bar
                if hp < kind.mhp {
                    let col = cols.get((o + 1) as usize).copied().unwrap_or(Color::from_rgb(0.9, 0.3, 0.3));
                    let bx = pxs - 8.0;
                    let by = pys - UNIT_H - 4.0;
                    let bw = (15.0 * (hp as f64 / (kind.mhp as f64).max(1.0)).clamp(0.0, 1.0)).max(0.01);
                    put(&mut bars, [16.0, 0.0, ddx, bx, 0.0, 3.0, ddy, by, 0.0, 0.0, 0.0, 0.5, 0.7, 8.0, UNIT_H + 4.0, 1.0]);
                    put(&mut fills, [bw, 0.0, ddx, bx + 0.5, 0.0, 2.0, ddy, by + 0.5, col.r as f64, col.g as f64, col.b as f64, 0.5,
                        1.0, 7.5, UNIT_H + 3.5, 1.0]);
                }
                // its ground shadow, and walking dust
                put(&mut shadow, [24.0, 0.0, ddx, pxs - 12.0, 0.0, 10.0, ddy, pys - 5.0, 0.0, 0.0, 0.0, 0.875, 0.0, 0.5, 1.0, 0.5]);
                if want_dust && matches!(st, St::Move | St::Attack | St::Return | St::Gather | St::Build) && e.int(key!("pi")) < path_n {
                    for k in [0.0, 1.0] {
                        put(&mut dust, [1.0, 0.0, ddx, pxs, 0.0, 1.0, ddy, pys, 0.0, 0.0, 0.0, 0.375, k, 0.0, fc as f64, 1.0]);
                    }
                }
            }
        }
    }

    let out = |k: &Variant, v: Variant| job.set(k, &v);
    let missing = !missing_k.is_empty() || !missing_a.is_empty();
    out(key!("missing_k"), missing_k.to_variant());
    out(key!("missing_a"), missing_a.to_variant());
    if main && missing && !lead {
        return Some(()); // (nothing changed: called again once the tables know them)
    }
    // sorted (band, depth, id) and cut into bands, back to front
    keys.sort_unstable();
    let mut bands = VarArray::new();
    let mut buf: Vec<f32> = Vec::new();
    let mut i = 0;
    while i < keys.len() {
        let b = keys[i] >> K_BAND;
        buf.clear();
        while i < keys.len() && keys[i] >> K_BAND == b {
            let k = keys[i];
            let a = (k & 0xFFFF) as usize * FLOATS;
            let len = if k & 0x10000 != 0 { FLOATS * 2 } else { FLOATS };
            buf.extend_from_slice(&ubuf[a..a + len]);
            i += 1;
        }
        bands.push(&varray![b - 2, &PackedFloat32Array::from(buf.as_slice())].to_variant());
    }
    bars.extend_from_slice(&fills);
    out(key!("bands"), bands.to_variant());
    out(key!("shadow"), PackedFloat32Array::from(shadow.as_slice()).to_variant());
    out(key!("dust"), PackedFloat32Array::from(dust.as_slice()).to_variant());
    out(key!("bars"), PackedFloat32Array::from(bars.as_slice()).to_variant());
    let sp: VarArray = special.iter().map(|i| i.to_variant()).collect();
    out(key!("special"), sp.to_variant());
    let hs: VarArray = hits.iter().map(|(i, p)| varray![*i, *p].to_variant()).collect();
    out(key!("hits"), hs.to_variant());
    out(key!("n_plain"), n_plain.to_variant());
    if lead {
        let pairs = |v: &[(i64, i64)]| PackedInt64Array::from(v.iter().flat_map(|(a, b)| [*a, *b]).collect::<Vec<_>>().as_slice()).to_variant();
        out(key!("d_face"), pairs(&faced));
        out(key!("d_hp"), pairs(&hps));
        out(key!("d_flash"), pairs(&flash));
        // (those drawn the old way note their own hits; here only so that one of them hurt meanwhile doesn't
        // flash again the day it is drawn from the meshes)
        for id in &special {
            let Some(e) = ent_in(&ents, *id) else { continue };
            let hp = e.int(key!("hp"));
            if last.int_or(&id.to_variant(), hp + 1) != hp {
                hps.push((*id, hp));
            }
        }
    }
    // the view's own tables: which way units faced, their hp and hit flashes
    for (id, until) in flash {
        if until > 0 {
            hitd.set_int(&id.to_variant(), until);
        } else {
            hitd.erase(&id.to_variant());
        }
    }
    for (name, id) in &krep {
        if !missing_k.contains_key(name) {
            reps.set_int(name, *id);
        }
    }
    let (face_t, hp_t) = if main { (sface, last) } else { (Ent(VarDictionary::new()), Ent(VarDictionary::new())) };
    for (id, f) in faced {
        face_t.set_int(&id.to_variant(), f);
    }
    for (id, hp) in hps {
        hp_t.set_int(&id.to_variant(), hp);
    }
    if !main {
        out(key!("faced"), face_t.var());
        out(key!("new_last"), hp_t.var());
    }
    Some(())
}

#[inline]
fn put(b: &mut Vec<f32>, v: [f64; FLOATS]) {
    b.extend_from_slice(&v.map(|x| x as f32));
}

/// `e["path"].size()`
#[inline]
fn route_len(e: &Ent) -> i64 {
    match route_peek(e, -1) {
        Some((n, _)) => n,
        None => e.any_arr(key!("path")).len() as i64,
    }
}

/// `_gu_btab`: the buildings of each depth row that units may have to be drawn behind.
fn gu_btab(job: &Ent) -> Option<VarDictionary> {
    let bgrid = job.dict(key!("bgrid"))?.0;
    let mut out = VarDictionary::new();
    if bgrid.is_empty() {
        return Some(out);
    }
    let ents = job.dict(key!("ents"))?.0;
    let defs = job.dict(key!("defs"))?;
    let fog = job.flag(key!("fog"));
    let friends = bools(job.get(key!("friends")))?;
    let explored = job.get(key!("explored")).try_to::<PackedByteArray>().ok()?;
    let explored = explored.as_slice();
    let n_map = job.int_or(key!("N"), 0);
    let vcos = job.float_or(key!("vcos"), 1.0);
    let vsin = job.float_or(key!("vsin"), 0.0);
    let turned = vsin != 0.0 || vcos != 1.0;
    let c = job.float_or(key!("mid"), 0.0);
    let known = |x: i64, y: i64| x >= 0 && y >= 0 && x < n_map && y < n_map && explored.get((y * n_map + x) as usize) == Some(&1);
    let mut rows: Vec<(i64, Vec<f64>)> = Vec::new(); // (in the order met)
    let mut at: Map<i64, usize> = Map::default();
    let mut names = Names::default();
    let mut dc: Map<u32, (i64, bool)> = Map::default(); // type -> (size, a bridge)
    for gy in job.int_or(key!("gy0"), 0)..=job.int_or(key!("gy1"), -1) {
        for gx in job.int_or(key!("gx0"), 0)..=job.int_or(key!("gx1"), -1) {
            let bl = bgrid.get_or_nil(&v2(gx, gy));
            if bl.is_nil() {
                continue;
            }
            for bid in ints_any(&bl.try_to::<AnyArray>().ok()?) {
                let Some(e) = ent_in(&ents, bid) else { continue };
                if !e.is_building() {
                    continue;
                }
                let tv = e.get(key!("type"));
                let ty = names.of(&tv);
                let (n, bridge) = match dc.get(&ty) {
                    Some(d) => *d,
                    None => {
                        let d = defs.dict(&tv)?;
                        let v = (d.int_or(key!("size"), 1), d.flag(key!("bridge")));
                        dc.insert(ty, v);
                        v
                    }
                };
                let (bx, by) = (e.int(key!("tx")), e.int(key!("ty")));
                if fog {
                    // (vision.gd can_see: a friend's, or any of where it stands seen)
                    let o = e.owner();
                    let k = n - 1;
                    if !(o >= 0 && friends.get(o as usize).copied().unwrap_or(false))
                        && !(known(bx + k / 2, by + k / 2) || known(bx, by) || known(bx + k, by) || known(bx, by + k) || known(bx + k, by + k))
                    {
                        continue;
                    }
                }
                if bridge {
                    continue;
                }
                let cx = bx as f64 + n as f64 * 0.5;
                let cy = by as f64 + n as f64 * 0.5;
                // dsum(), iso()
                let (mut depth, mut ix) = (cx + cy, (cx - cy) * HALF_W);
                if turned {
                    depth = 2.0 * c + (cx - c) * (vcos + vsin) + (cy - c) * (vcos - vsin);
                    let (dx, dy) = (cx - c, cy - c);
                    ix = ((c + dx * vcos - dy * vsin) - (c + dx * vsin + dy * vcos)) * HALF_W;
                }
                let row = depth.floor() as i64;
                let i = *at.entry(row).or_insert_with(|| {
                    rows.push((row, Vec::new()));
                    rows.len() - 1
                });
                rows[i].1.extend_from_slice(&[(depth * 256.0).floor(), bid as f64, (ix as f32) as f64 / HALF_W, n as f64 + 0.8]);
            }
        }
    }
    for (row, v) in rows {
        out.set(row, &PackedFloat64Array::from(v.as_slice()));
    }
    Some(out)
}
