//! The copy for drawing (multi-core): sim.gd `snapshot()`'s units, buildings and resources in Rust.
//!
//! The screen reads a copy of the game while the next step is made. That copy is a table of tables, id ->
//! entity, as `sim.ents` is. TWO such tables are kept (sim.gd: `_last_es`, the one on screen, and `_prev_es`,
//! the one it replaced) and taken in turn: the one nobody reads any more is brought up to date with the game.
//! Nothing is thrown away and made again, so there is next to nothing to ask memory for or to clear away.
//!
//! * A UNIT has a table of its own in each. The game's table and the copy's hold the same keys in the same
//!   order (one began as a duplicate of the other), so they are walked side by side, value against value, and
//!   what differs is written. No key is looked up.
//! * A RESOURCE or BUILDING changes seldom: both tables hold the same copy, until it changes; then a new one is made.
//! * Whatever doesn't line up (a key gone or come back, a unit just born) is simply duplicated afresh.
//!
//! WALKING a Dictionary side by side with another needs Godot's HashMap elements: {next, prev, key, value}, in the
//! order the keys were first written. `list_ok` checks at the start, on a Dictionary of its own, that they lie so;
//! if not, `begin` says no and sim.gd's own copying runs. No address is kept from one call of `begin` to the next.
//!
//! Threads: begin and end on the core that steps; `part` on several at once, each with entities of its own.
use crate::key;
use crate::store::raw::{self, Fns, ARRAY, BOOL, DICTIONARY, FLOAT, INT, NIL, STRING, VECTOR2I};
use godot::prelude::*;
use godot::sys;
use godot::sys::GodotFfi;
use std::cell::UnsafeCell;
use std::sync::{Mutex, OnceLock};

const VECTOR2: u32 = 5;
const VALUE: usize = 40; // of an element: next 0, prev 8, key 16, value 40
const KEY: usize = 16;

type P = *const u8;
type Builtin = unsafe extern "C" fn(sys::GDExtensionTypePtr, *const sys::GDExtensionConstTypePtr, sys::GDExtensionTypePtr, std::os::raw::c_int);
static DICT_SIZE: OnceLock<Option<Builtin>> = OnceLock::new();

#[inline(always)]
unsafe fn ptr_at(p: P, off: usize) -> P {
    *(p.add(off) as *const P)
}
#[inline(always)]
unsafe fn next(el: P) -> P {
    ptr_at(el, 0)
}
#[inline(always)]
unsafe fn key_of(el: P) -> P {
    el.add(KEY)
}
#[inline(always)]
unsafe fn val(el: P) -> P {
    el.add(VALUE)
}

/// Do a Dictionary's elements lie as this file takes them to? Only addresses Godot gave out are read, and only
/// compared until all of them fit.
fn list_ok() -> bool {
    static OK: OnceLock<bool> = OnceLock::new();
    *OK.get_or_init(|| {
        if raw::fns().is_none() {
            return false;
        }
        let size = *DICT_SIZE.get_or_init(|| unsafe {
            sys::interface_fn!(variant_get_ptr_builtin_method)(sys::GDEXTENSION_VARIANT_TYPE_DICTIONARY, StringName::from("size").string_sys(), 3173160232)
        });
        if size.is_none() {
            return false;
        }
        let mut d = VarDictionary::new();
        for i in 0..40i64 {
            d.set(&i.to_variant(), &(i * 3).to_variant());
        }
        d.remove(&7i64.to_variant());
        d.set(&7i64.to_variant(), &21i64.to_variant()); // (back again: at the end)
        let order: Vec<i64> = (0..40).filter(|i| *i != 7).chain([7]).collect();
        // SAFETY: a value's own 24 bytes and the 40 before it, of elements of (at least) 64 bytes; see above
        unsafe {
            let els: Vec<P> = order.iter().map(|i| raw::slot(&d, &i.to_variant()).sub(VALUE)).collect();
            for (n, el) in els.iter().enumerate() {
                let k = key_of(*el);
                let before = if n > 0 { els[n - 1] } else { std::ptr::null() };
                let after = if n + 1 < els.len() { els[n + 1] } else { std::ptr::null() };
                if next(*el) != after || ptr_at(*el, 8) != before || raw::ty(k) != INT || raw::int_at(k) != order[n] || raw::int_at(val(*el)) != order[n] * 3 {
                    return false;
                }
            }
            // (a String's letters are 32 bits each, with a 0 at the end; a Vector2 is two 32-bit floats)
            let s = GString::from("xy").to_variant();
            let v = Vector2::new(1.5, -2.0).to_variant();
            let vp = v.var_sys() as P;
            text_is(s.var_sys() as P, "xy") && !text_is(s.var_sys() as P, "x") && !text_is(s.var_sys() as P, "xyz")
                && raw::ty(vp) == VECTOR2 && *(vp.add(8) as *const f32) == 1.5 && *(vp.add(12) as *const f32) == -2.0
        }
    })
}

/// The Dictionary at `at` (one pointer; the same Dictionary, counted once more).
unsafe fn dict_at(at: P) -> VarDictionary {
    VarDictionary::new_from_sys(at as sys::GDExtensionConstTypePtr)
}
/// Where the value of a key that is there lies, in the Dictionary at `at`.
#[inline]
unsafe fn slot_at(at: P, k: P) -> P {
    sys::interface_fn!(dictionary_operator_index_const)(at as sys::GDExtensionConstTypePtr, k as sys::GDExtensionConstVariantPtr) as P
}

/// Is this Variant the String `s` (plain letters)?
#[inline]
unsafe fn text_is(p: P, s: &str) -> bool {
    let mut t = raw::text_addr(p) as *const u32;
    if t.is_null() {
        return false;
    }
    for c in s.bytes() {
        if *t != c as u32 {
            return false;
        }
        t = t.add(1);
    }
    *t == 0
}

/// The first element of a Dictionary, given any value in it (null: that key wasn't there).
#[inline]
unsafe fn head_from(v: P) -> P {
    if v.is_null() {
        return v;
    }
    let mut el = v.sub(VALUE);
    while !ptr_at(el, 8).is_null() {
        el = ptr_at(el, 8);
    }
    el
}

/// `at`: where a Dictionary (one pointer) is. Its first element; null when empty.
unsafe fn head(at: P) -> P {
    if dict_len(at) == 0 {
        return std::ptr::null();
    }
    let first = dict_at(at).keys_shared().next();
    match first {
        Some(k) => head_from(slot_at(at, k.var_sys() as P)),
        None => std::ptr::null(),
    }
}
/// The same for an entity, which has a "k" (kind), first or nearly first.
#[inline]
unsafe fn ent_head(at: P) -> P {
    head_from(slot_at(at, key!("k").var_sys() as P))
}

unsafe fn dict_len(at: P) -> i64 {
    let mut out = 0i64;
    if let Some(Some(f)) = DICT_SIZE.get() {
        f(at as sys::GDExtensionTypePtr, std::ptr::null(), &mut out as *mut i64 as sys::GDExtensionTypePtr, 0);
    }
    out
}

/// 0: not a list or table (or not empty).
#[inline]
unsafe fn is_empty(f: &Fns, p: P) -> bool {
    match raw::ty(p) {
        ARRAY => raw::arr_len(f, p.add(8)) == 0,
        DICTIONARY => dict_len(p.add(8)) == 0,
        _ => false,
    }
}

/// Numbers and tile pairs: nothing to count or clear up.
#[inline(always)]
fn plain(t: u32) -> bool {
    t <= FLOAT || t == VECTOR2I || t == VECTOR2
}

/// Two values of the same plain type
#[inline(always)]
unsafe fn plain_same(t: u32, a: P, b: P) -> bool {
    match t {
        NIL => true,
        BOOL => raw::bool_at(a) == raw::bool_at(b),
        _ => raw::int_at(a) == raw::int_at(b), // (8 bytes, whatever they say)
    }
}

/// `*to = from`, any Variants (a list or table: the same one, as GDScript's `=`).
#[inline]
unsafe fn put(to: P, from: P) {
    let (tt, tf) = (raw::ty(to), raw::ty(from));
    if plain(tt) && plain(tf) {
        std::ptr::copy_nonoverlapping(from, to as *mut u8, 24);
        return;
    }
    if !plain(tt) {
        sys::interface_fn!(variant_destroy)(to as sys::GDExtensionVariantPtr);
    }
    sys::interface_fn!(variant_new_copy)(to as sys::GDExtensionUninitializedVariantPtr, from as sys::GDExtensionConstVariantPtr);
}

/// `a == b` as GDScript works it out
unsafe fn equal(a: P, b: P) -> bool {
    raw::equal(a, &*(b as *const Variant)) // (a Variant in place: gdext's is the same 24 bytes, checked in raw::init)
}

/// The same key? (Nearly always the very same text, one being a copy of the other.)
#[inline(always)]
unsafe fn key_same(a: P, b: P) -> bool {
    let (ta, tb) = (raw::ty(a), raw::ty(b));
    if ta != tb {
        return false;
    }
    if plain(ta) {
        return plain_same(ta, a, b);
    }
    ta == STRING && raw::int_at(a) == raw::int_at(b) || equal(a, b)
}

/// Lists and tables through and through, texts, numbers: the same (and of the same types)?
unsafe fn deep_same(f: &Fns, a: P, b: P) -> bool {
    let t = raw::ty(a);
    if t != raw::ty(b) {
        return false;
    }
    if plain(t) {
        return plain_same(t, a, b);
    }
    match t {
        STRING => raw::int_at(a) == raw::int_at(b) || equal(a, b),
        ARRAY => {
            let (aa, ab) = (a.add(8), b.add(8));
            let n = raw::arr_len(f, aa);
            if n != raw::arr_len(f, ab) {
                return false;
            }
            if n == 0 {
                return true;
            }
            // (a list's values lie one after another)
            let (mut x, mut y) = (raw::arr_slot(aa, 0), raw::arr_slot(ab, 0));
            for _ in 0..n {
                if !deep_same(f, x, y) {
                    return false;
                }
                x = x.add(24);
                y = y.add(24);
            }
            true
        }
        DICTIONARY => {
            let (mut x, mut y) = (head(a.add(8)), head(b.add(8)));
            while !x.is_null() && !y.is_null() {
                if !key_same(key_of(x), key_of(y)) || !deep_same(f, val(x), val(y)) {
                    return false;
                }
                x = next(x);
                y = next(y);
            }
            x.is_null() && y.is_null()
        }
        _ => equal(a, b),
    }
}

/// `v` through and through, but every part that is still as it was in `last` (the copy made before) is that very
/// part again: nothing is copied for it. (A copy is never changed, so two may share.)
unsafe fn share(f: &Fns, v: P, last: P) -> Variant {
    if !last.is_null() && deep_same(f, v, last) {
        return (*(last as *const Variant)).clone();
    }
    if raw::ty(v) == DICTIONARY {
        let out = dict_at(v.add(8)).duplicate_shallow();
        let od = out.sys() as P;
        let (mut x, mut o) = (head(v.add(8)), head(od));
        let ld = if !last.is_null() && raw::ty(last) == DICTIONARY { Some(dict_at(last.add(8))) } else { None };
        let mut l = if ld.is_some() { head(last.add(8)) } else { std::ptr::null() };
        while !x.is_null() && !o.is_null() {
            let is_table = matches!(raw::ty(val(x)), ARRAY | DICTIONARY);
            let mut was: P = std::ptr::null();
            if !l.is_null() {
                if key_same(key_of(l), key_of(x)) {
                    was = val(l);
                    l = next(l);
                } else if is_table {
                    // (something came or went: looked up by name from here on)
                    let k = &*(key_of(x) as *const Variant);
                    if let Some(d) = ld.as_ref().filter(|d| d.contains_key(k)) {
                        was = raw::slot(d, k);
                        l = next(was.sub(VALUE));
                    }
                }
            }
            if is_table {
                let c = share(f, val(x), was);
                put(val(o), c.var_sys() as P);
            }
            x = next(x);
            o = next(o);
        }
        return out.to_variant();
    }
    let vv = &*(v as *const Variant);
    if raw::ty(v) == ARRAY {
        return vv.call("duplicate", &[true.to_variant()]);
    }
    vv.clone()
}

/// What is remembered of each thing between two copies, by its id.
#[derive(Clone, Copy)]
struct Was {
    seen: u64,  // the number of the last copy it was in
    table: P,   // its table in that copy (alive as long as that copy is: `_last_es`)
    x: i64,
    y: i64,
    hp: i64,
    owner: i64,
    st: P,      // the text of its state (alive with `table`)
    works: bool, // ...which is gather, build or return
}
const NEVER: Was = Was { seen: 0, table: std::ptr::null(), x: 0, y: 0, hp: 0, owner: 0, st: std::ptr::null(), works: false };

struct Job {
    id: i64,
    e: P,    // the game's: where its Dictionary is
    to: P,   // its place (a Variant) in the copy being made
}

#[derive(Default)]
struct News {
    moved: Vec<(i64, f32, f32)>,
    hurt: Vec<i64>,
    idled: Vec<i64>,
}

#[derive(Default)]
struct State {
    n: u64,
    last: usize, // which table the copy before was (only compared, never followed)
    was: Vec<Was>,
    jobs: Vec<Job>,
    news: Vec<Mutex<News>>,
}

#[derive(Default)]
pub struct Copy(UnsafeCell<State>);
// SAFETY: begin and end are only called by the core that steps, between steps; the cores inside `part` at one time have
// jobs of their own (each id is in one job), and only read the rest.
unsafe impl Send for Copy {}
unsafe impl Sync for Copy {}

/// The few values of a unit or building looked at on the way through its table.
#[derive(Clone, Copy)]
struct Seen {
    x: P,
    y: P,
    hp: P,
    owner: P,
    st: P,
}

impl Seen {
    const NONE: Seen = Seen { x: std::ptr::null(), y: std::ptr::null(), hp: std::ptr::null(), owner: std::ptr::null(), st: std::ptr::null() };
    #[inline(always)]
    unsafe fn look(&mut self, el: P) {
        let t = raw::text_addr(key_of(el));
        if t.is_null() {
            return;
        }
        // (the first two letters; a text of one letter has its closing 0 there)
        match (t as *const u64).read_unaligned() {
            0x78 => self.x = val(el),
            0x79 => self.y = val(el),
            0x70_0000_0068 if *(t as *const u32).add(2) == 0 => self.hp = val(el),
            0x74_0000_0073 if *(t as *const u32).add(2) == 0 => self.st = val(el),
            0x77_0000_006f if text_is(key_of(el), "owner") => self.owner = val(el),
            _ => {}
        }
    }
    unsafe fn all(e: P) -> Seen {
        let mut s = Seen::NONE;
        let mut el = ent_head(e);
        while !el.is_null() {
            s.look(el);
            el = next(el);
        }
        s
    }
    #[inline]
    unsafe fn int(p: P) -> i64 {
        if p.is_null() {
            return 0;
        }
        match raw::ty(p) {
            INT => raw::int_at(p),
            FLOAT => raw::float_at(p) as i64,
            _ => 0,
        }
    }
}

/// A unit's "bq" (sites still to build, added to in place) and "prev" (an order set aside, which holds one): the
/// copy's are its own. (An empty "prev" is only ever replaced: that one is shared.) True: `to` is right as it is.
unsafe fn own_list(f: &Fns, from: P, to: P) -> bool {
    if is_empty(f, from) {
        return raw::ty(from) == raw::ty(to) && is_empty(f, to);
    }
    raw::ty(from) == raw::ty(to) && raw::int_at(from) != raw::int_at(to) && deep_same(f, from, to)
}
unsafe fn give_own(f: &Fns, from: P, to: P, is_bq: bool) {
    let v = &*(from as *const Variant);
    if is_empty(f, from) {
        if is_bq && raw::ty(from) == ARRAY {
            // (never the game's own empty list: that one is added to)
            put(to, VarArray::new().to_variant().var_sys() as P);
        } else {
            put(to, from);
        }
    } else {
        let c = v.call("duplicate", &[(!is_bq).to_variant()]);
        put(to, c.var_sys() as P);
    }
}

/// Is this key "bq" (1) or "prev" (2)?
#[inline(always)]
unsafe fn own_kind(k: P) -> u8 {
    let t = raw::text_addr(k);
    if t.is_null() {
        return 0;
    }
    match (t as *const u64).read_unaligned() {
        0x71_0000_0062 if *(t as *const u32).add(2) == 0 => 1,
        0x72_0000_0070 if text_is(k, "prev") => 2,
        _ => 0,
    }
}

/// The unit's table `t` made the same as the game's `e`, walked side by side. False: they don't line up.
#[inline]
unsafe fn sync(f: &Fns, e: P, t: P, s: &mut Seen) -> bool {
    let (mut a, mut b) = (ent_head(e), ent_head(t));
    while !a.is_null() && !b.is_null() {
        let (ka, kb) = (key_of(a), key_of(b));
        if !key_same(ka, kb) {
            return false;
        }
        s.look(a);
        let (va, vb) = (val(a), val(b));
        let ty = raw::ty(va);
        if plain(ty) {
            if raw::ty(vb) != ty || !plain_same(ty, va, vb) {
                put(vb, va);
            }
        } else if ty == ARRAY || ty == DICTIONARY {
            let own = own_kind(ka);
            if own != 0 {
                if !own_list(f, va, vb) {
                    give_own(f, va, vb, own == 1);
                }
            } else if raw::ty(vb) != ty || raw::int_at(va) != raw::int_at(vb) {
                put(vb, va);
            }
        } else if raw::ty(vb) != ty || raw::int_at(va) != raw::int_at(vb) {
            put(vb, va);
        }
        a = next(a);
        b = next(b);
    }
    if !b.is_null() {
        return false;
    }
    while !a.is_null() {
        // (a field the unit has got since: added at the end, as in the game's)
        s.look(a);
        let to = sys::interface_fn!(dictionary_operator_index)(t as sys::GDExtensionTypePtr, key_of(a) as sys::GDExtensionConstVariantPtr) as P;
        let own = own_kind(key_of(a));
        if own != 0 {
            give_own(f, val(a), to, own == 1);
        } else {
            put(to, val(a));
        }
        a = next(a);
    }
    true
}

/// Is the copy `t` (which may be on screen: only read) still the same as the game's `e`?
#[inline]
unsafe fn unchanged(f: &Fns, e: P, t: P, unit: bool) -> bool {
    let (mut a, mut b) = (ent_head(e), ent_head(t));
    while !a.is_null() && !b.is_null() {
        let (ka, va, vb) = (key_of(a), val(a), val(b));
        let ty = raw::ty(va);
        if raw::ty(vb) != ty || !key_same(ka, key_of(b)) {
            return false;
        }
        let ok = if plain(ty) {
            plain_same(ty, va, vb)
        } else if ty == ARRAY || ty == DICTIONARY {
            if unit {
                if own_kind(ka) != 0 { own_list(f, va, vb) } else { raw::int_at(va) == raw::int_at(vb) }
            } else {
                deep_same(f, va, vb)
            }
        } else {
            raw::int_at(va) == raw::int_at(vb) || equal(va, vb)
        };
        if !ok {
            return false;
        }
        a = next(a);
        b = next(b);
    }
    a.is_null() && b.is_null()
}

/// A new copy of the game's `e` put at `to`.
unsafe fn fresh(f: &Fns, e: P, to: P, unit: bool, deep: bool) {
    let d = dict_at(e);
    let c = if deep { d.duplicate_deep() } else { d.duplicate_shallow() };
    if unit {
        let mut a = ent_head(e);
        while !a.is_null() {
            let own = own_kind(key_of(a));
            if own != 0 {
                give_own(f, val(a), raw::slot(&c, &*(key_of(a) as *const Variant)), own == 1);
            }
            a = next(a);
        }
    }
    put(to, c.to_variant().var_sys() as P);
}

impl Copy {
    #[allow(clippy::mut_from_ref)]
    fn s(&self) -> &mut State {
        // SAFETY: see `unsafe impl Sync`
        unsafe { &mut *self.0.get() }
    }

    /// Lines the table `prev` up with the game's `ents` (same ids, same order) and notes what there is to do.
    /// `last`: the copy made before this one ({}: none). `prev`: the one before that, IF nobody reads it any
    /// more; else {} (then a new table is begun, which shares all it holds with `last`).
    /// Returns the table the parts fill; None: not possible here (sim.gd does it itself).
    pub fn begin(&self, ents: &VarDictionary, last: &VarDictionary, prev: &VarDictionary) -> Option<VarDictionary> {
        if !list_ok() {
            return None;
        }
        let s = self.s();
        // SAFETY: `ents` isn't changed while the copy is made (the step is over); `out` is read by nobody (see `prev`)
        unsafe {
            let which = |d: &VarDictionary| *(d.sys() as *const usize);
            s.n += 1;
            if last.is_empty() || s.last != which(last) {
                s.n += 1; // (nothing remembered is of `last`)
                if !last.is_empty() {
                    s.last = 0;
                    return self.begin(ents, &VarDictionary::new(), &VarDictionary::new());
                }
            }
            let mut out = if last.is_empty() {
                VarDictionary::new()
            } else if prev.is_empty() || which(prev) == which(last) || which(prev) == which(ents) {
                last.duplicate_shallow()
            } else {
                prev.clone()
            };
            s.jobs.clear();
            let mut top = 0i64;
            let mut a = head(ents.sys() as P);
            let mut b = head(out.sys() as P);
            while !a.is_null() {
                let id = raw::int_at(key_of(a));
                while !b.is_null() && raw::int_at(key_of(b)) != id {
                    // (gone from the game, or gone and come back: then it is at the end of the list)
                    let gone = raw::int_at(key_of(b));
                    b = next(b);
                    out.remove(&gone.to_variant());
                }
                let to = if b.is_null() {
                    let k = raw::int_key(id);
                    sys::interface_fn!(dictionary_operator_index)(out.sys() as sys::GDExtensionTypePtr, k.as_ptr() as sys::GDExtensionConstVariantPtr) as P
                } else {
                    let v = val(b);
                    b = next(b);
                    v
                };
                if raw::ty(val(a)) == DICTIONARY && raw::ty(key_of(a)) == INT && id >= 0 {
                    s.jobs.push(Job { id, e: val(a).add(8), to });
                    top = top.max(id);
                } else {
                    put(to, val(a));
                }
                a = next(a);
            }
            while !b.is_null() {
                let gone = raw::int_at(key_of(b));
                b = next(b);
                out.remove(&gone.to_variant());
            }
            if s.was.len() <= top as usize {
                s.was.resize(top as usize + 1024, NEVER);
            }
            s.last = which(&out);
            s.news.clear();
            Some(out)
        }
    }

    /// How many parts `part` will be called for (the same number each time).
    pub fn parts(&self, k: usize) {
        self.s().news = (0..k).map(|_| Mutex::new(News::default())).collect();
    }

    /// Part i of k: may run at the same time as the others.
    pub fn part(&self, i: usize, k: usize) {
        // SAFETY: only shared parts are read, and `was` / the tables written are those of this part's own ids
        let st: &State = unsafe { &*self.0.get() };
        let (Some(f), Some(out)) = (raw::fns(), st.news.get(i)) else { return };
        let len = st.jobs.len();
        let was_at = st.was.as_ptr() as *mut Was;
        let mut news = News::default();
        for j in &st.jobs[len * i / k..len * (i + 1) / k] {
            unsafe { one(f, st.n, j, &mut *was_at.add(j.id as usize), &mut news) };
        }
        if let Ok(mut o) = out.lock() {
            *o = news;
        }
    }

    /// {moved, hurt, idled, owned}: see sim.gd snapshot().
    pub fn end(&self, active: &VarArray) -> VarDictionary {
        let s = self.s();
        let moved = VarDictionary::new();
        let mut hurt = VarArray::new();
        let mut idled = VarArray::new();
        for n in &s.news {
            let Ok(n) = n.lock() else { continue };
            for &(id, x, y) in &n.moved {
                let k = raw::int_key(id);
                // SAFETY: a new key's place holds null
                unsafe {
                    let p = sys::interface_fn!(dictionary_operator_index)(moved.sys() as sys::GDExtensionTypePtr, k.as_ptr() as sys::GDExtensionConstVariantPtr) as *mut u8;
                    *(p.add(8) as *mut f32) = x;
                    *(p.add(12) as *mut f32) = y;
                    *(p as *mut u32) = VECTOR2;
                }
            }
            n.hurt.iter().for_each(|i| hurt.push(&i.to_variant()));
            n.idled.iter().for_each(|i| idled.push(&i.to_variant()));
        }
        // whose is what: players in the order they first turn up, ids in the order of `active`
        let mut lists: Vec<(i64, Vec<i64>)> = Vec::new();
        let mut at = 0;
        for i in 0..active.len() {
            let id = crate::store::int_at(active, i);
            let Some(w) = s.was.get(id as usize) else { continue };
            if lists.get(at).is_none_or(|l| l.0 != w.owner) {
                at = lists.iter().position(|l| l.0 == w.owner).unwrap_or_else(|| {
                    lists.push((w.owner, Vec::new()));
                    lists.len() - 1
                });
            }
            lists[at].1.push(id);
        }
        let mut owned = VarDictionary::new();
        for (o, ids) in &lists {
            let mut l = VarArray::new();
            l.resize(ids.len(), &Variant::nil());
            // SAFETY: a list's values lie one after another; these are null
            unsafe {
                let mut p = sys::interface_fn!(array_operator_index)(l.sys() as sys::GDExtensionTypePtr, 0) as *mut u8;
                for &id in ids {
                    raw::put_int(p, id);
                    p = p.add(24);
                }
            }
            owned.set(&o.to_variant(), &l.to_variant());
        }
        s.jobs.clear();
        s.news.clear();
        let mut d = VarDictionary::new();
        d.set(&GString::from("moved").to_variant(), &moved.to_variant());
        d.set(&GString::from("hurt").to_variant(), &hurt.to_variant());
        d.set(&GString::from("idled").to_variant(), &idled.to_variant());
        d.set(&GString::from("owned").to_variant(), &owned.to_variant());
        d
    }
}

/// One entity brought up to date in the copy being made (copy number n).
#[inline]
unsafe fn one(f: &Fns, n: u64, j: &Job, w: &mut Was, news: &mut News) {
    let had = w.seen + 1 == n;
    let last: P = if had { w.table } else { std::ptr::null() };
    let to = j.to;
    let mine: P = if raw::ty(to) == DICTIONARY { ptr_at(to, 8) } else { std::ptr::null() };
    let h = ent_head(j.e);
    let kind = if !h.is_null() {
        let k = slot_at(j.e, key!("k").var_sys() as P);
        let t = raw::text_addr(k);
        if t.is_null() { 0 } else { *(t as *const u32) }
    } else {
        0
    };
    let unit = kind == b'u' as u32;
    let building = kind == b'b' as u32;
    let mut s = Seen::NONE;
    let last_at = &last as *const P as P; // (as a Dictionary: one pointer)
    if unit && !mine.is_null() && mine != last && sync(f, j.e, to.add(8), &mut s) {
        // (brought up to date in place)
    } else if had && unchanged(f, j.e, last_at, unit) && (!unit || mine == last) {
        if mine != last {
            let v = [DICTIONARY as u64, last as u64, 0u64];
            put(to, v.as_ptr() as P);
        }
        w.seen = n;
        return;
    } else {
        fresh(f, j.e, to, unit, building);
        if unit || building {
            s = Seen::all(j.e);
        }
    }
    if unit || building {
        let (x, y, hp) = (Seen::int(s.x), Seen::int(s.y), Seen::int(s.hp));
        if had && hp < w.hp {
            news.hurt.push(j.id);
        }
        w.hp = hp;
        w.owner = Seen::int(s.owner);
        if unit {
            if had && (x != w.x || y != w.y) {
                news.moved.push((j.id, w.x as f32, w.y as f32));
            }
            w.x = x;
            w.y = y;
            let st = if s.st.is_null() { s.st } else { raw::text_addr(s.st) };
            if !had || st != w.st || st.is_null() {
                if had && w.works && !st.is_null() && text_is(s.st, "idle") {
                    news.idled.push(j.id);
                }
                w.works = !st.is_null() && (text_is(s.st, "gather") || text_is(s.st, "build") || text_is(s.st, "return"));
                w.st = st;
            }
        }
    }
    w.table = ptr_at(to, 8);
    w.seen = n;
}

/// `v` copied through and through, sharing with `last` (the copy made of it before) every part that hasn't changed.
pub fn shared_copy(v: &Variant, last: &Variant) -> Option<Variant> {
    if !list_ok() {
        return None;
    }
    let f = raw::fns()?;
    // SAFETY: see the top of this file; both are only read
    Some(unsafe { share(f, v.var_sys() as P, last.var_sys() as P) })
}

/// A number as `int(e.get(k, dflt))` gives it; None: something else is there.
#[inline(always)]
unsafe fn num(p: P, dflt: i64) -> Option<i64> {
    if p.is_null() {
        return Some(dflt);
    }
    match raw::ty(p) {
        NIL => Some(dflt),
        INT => Some(raw::int_at(p)),
        BOOL => Some(raw::bool_at(p) as i64),
        FLOAT => Some(raw::float_at(p) as i64),
        _ => None,
    }
}

/// core.rs `checksum`'s part over all entities (its first loop), from `h`: the same number, each entity's table
/// walked once instead of eleven fields looked up. None: something isn't as expected, work it out by name.
pub fn checksum_things(ents: &VarDictionary, order: &VarArray, mut h: i64) -> Option<i64> {
    if !list_ok() {
        return None;
    }
    const MASK: i64 = 0x7fffffff;
    let f = raw::fns()?;
    let none: P = std::ptr::null();
    // SAFETY: see the top of this file; only read, and nothing changes the game meanwhile
    unsafe {
        let mut at = head(ents.sys() as P);
        for i in 0..order.len() {
            let id = crate::store::int_at(order, i);
            // (`order` and `ents` nearly always run in step: whoever comes or goes does so in both)
            if at.is_null() || raw::int_at(key_of(at)) != id {
                let k = raw::int_key(id);
                if !raw::has(f, ents, &*(k.as_ptr() as *const Variant)) {
                    return None;
                }
                at = slot_at(ents.sys() as P, k.as_ptr() as P).sub(VALUE);
            }
            if raw::ty(val(at)) != DICTIONARY {
                return None;
            }
            let mut el = ent_head(val(at).add(8));
            at = next(at);
            let (mut x, mut tx, mut y, mut ty, mut hp, mut owner) = (none, none, none, none, none, none);
            let (mut slave, mut amount, mut alive, mut garrison, mut claim, mut cold) = (none, none, none, none, none, none);
            while !el.is_null() {
                let k = key_of(el);
                let t = raw::text_addr(k);
                if !t.is_null() {
                    let to = match (t as *const u64).read_unaligned() {
                        0x78 => Some((&mut x, "x")),
                        0x79 => Some((&mut y, "y")),
                        0x78_0000_0074 => Some((&mut tx, "tx")),
                        0x79_0000_0074 => Some((&mut ty, "ty")),
                        0x70_0000_0068 => Some((&mut hp, "hp")),
                        0x77_0000_006f => Some((&mut owner, "owner")),
                        0x6c_0000_0073 => Some((&mut slave, "slave")),
                        0x6d_0000_0061 => Some((&mut amount, "amount")),
                        0x6c_0000_0061 => Some((&mut alive, "alive")),
                        0x61_0000_0067 => Some((&mut garrison, "garrison")),
                        0x6c_0000_0063 => Some((&mut claim, "claim")),
                        0x6f_0000_0063 => Some((&mut cold, "cold")),
                        _ => None,
                    };
                    if let Some((p, name)) = to {
                        if text_is(k, name) {
                            *p = val(el);
                        }
                    }
                }
                el = next(el);
            }
            if hp.is_null() || owner.is_null() || raw::ty(hp) == NIL || raw::ty(owner) == NIL {
                return None;
            }
            let inside = if garrison.is_null() {
                0
            } else {
                match raw::ty(garrison) {
                    ARRAY => raw::arr_len(f, garrison.add(8)),
                    DICTIONARY => dict_len(garrison.add(8)),
                    _ => 0,
                }
            };
            h = (h * 31
                + id * 7
                + num(owner, 0)? * 19
                + if num(slave, 0)? != 0 { 23 } else { 0 }
                + num(if x.is_null() { tx } else { x }, 0)?
                + num(if y.is_null() { ty } else { y }, 0)? * 3
                + num(hp, 0)? * 11
                + num(amount, 0)?
                + if num(alive, 0)? != 0 { 5 } else { 0 }
                + inside * 13
                + num(claim, -1)? * 17
                + if num(cold, 0)? != 0 { 3 } else { 0 })
                & MASK;
        }
    }
    Some(h)
}
