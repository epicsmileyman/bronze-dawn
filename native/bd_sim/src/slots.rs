//! FIRST SLICE OF "PHASE 3" (native/README.md), OFF unless BD_NATIVE_SLOTS=1: the library remembers WHERE each
//! unit's and building's hot fields are, so the step's loop doesn't look every one up by its name.
//!
//! WHO OWNS A FIELD: the entity's Dictionary, always. Nothing is copied, so there is nothing to write back and
//! nothing that can be out of date: a `Row` holds, for each hot field, the address of the value inside the
//! Dictionary (Godot's HashMap gives every key an element of its own that stays put until that key is erased,
//! whatever else is added). Rust reads and writes the very value GDScript sees, at any moment.
//! What has to hold instead, and who sees to it:
//!  1. A key with a slot is never erased from an entity of the game while its row is in use. `F` lists only
//!     fields nothing erases; the exception (`spd`, `mil`: sim_buildings.gd _retype_unit) drops the row first.
//!     Erasing one of `F` somewhere new: call `_n_core.slot_drop(id)` BEFORE it (BD_SLOT_CHECK=1 finds those).
//!  2. Whoever takes an id out of `ents` drops its row (kill, _do_garrison, _do_retire): `row(id)` answers "gone"
//!     from the row alone. A dropped row's addresses are nulled at once (a caller still holding it falls back to
//!     the Dictionary by name); its Dictionary is let go of at the start of the next step.
//!  3. One thread at a time: the one stepping the game. Route workers and the screen never come here (the
//!     screen's copy of the game is a Sim of its own, with a table of its own).
//!
//! WHY AN ADDRESS STAYS GOOD (Godot 4.8-stable, core/templates/hash_map.h, core/variant/dictionary.cpp): a Dictionary is
//! a HashMap of `HashMapElement *`; `_insert` allocates each element on its own, `_resize_and_rehash`, `_insert_element`
//! and `sort_custom` move only the pointers to them. An element is freed by `erase`, `clear`, `operator=` (GDScript's
//! `assign`) and with the Dictionary itself (which the row keeps alive). There is no copy-on-write: `duplicate`
//! makes other elements. A later Godot could change this, so `stays_put` tries it out when the library starts.
//!
//! GUARDS, for the day somebody forgets a rule (all answer by going back to looking fields up by name, never by guessing):
//!  * `stays_put` fails, or Variants are laid out otherwise (raw::init): the switch stays off.
//!  * another Dictionary became the Sim's `ents`: no row is used (Ctx::slots) and the next step starts afresh.
//!  * every step `audit` holds AUDIT rows against the game (all of them in a small game, in turn in a large one), by
//!    address only: nothing doubtful is read. One wrong: a warning, and this Sim goes on without slots.
//!  * tests/suite/slots_qa reads the sources for an erase without a drop, and BD_SLOT_CHECK=1 holds every row
//!    against the game before and after each step.
//!
//! `U` is an entity with or without a row: the same code runs with the switch on and off.
use crate::key;
use crate::step::St;
use crate::store::{ent_in, raw, Ctx, Ent};
use godot::prelude::*;
use std::cell::{Cell, UnsafeCell};
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};

/// The fields with a slot. (Those that may be absent at first are found when they turn up.)
#[derive(Clone, Copy, PartialEq, Eq)]
#[repr(usize)]
pub enum F {
    Owner, X, Y, Hp, Cd, St, Tgt, Pi, Path, Timer, CarryN, Face, ActTick, Spd, Gt, Cont, ContT, Drop, Mil, Done,
}
pub const NF: usize = 20;
const ALL: [F; NF] = [
    F::Owner, F::X, F::Y, F::Hp, F::Cd, F::St, F::Tgt, F::Pi, F::Path, F::Timer, F::CarryN, F::Face, F::ActTick,
    F::Spd, F::Gt, F::Cont, F::ContT, F::Drop, F::Mil, F::Done,
];

#[inline(always)]
pub fn name(f: F) -> &'static Variant {
    match f {
        F::Owner => key!("owner"),
        F::X => key!("x"),
        F::Y => key!("y"),
        F::Hp => key!("hp"),
        F::Cd => key!("cd"),
        F::St => key!("st"),
        F::Tgt => key!("tgt"),
        F::Pi => key!("pi"),
        F::Path => key!("path"),
        F::Timer => key!("timer"),
        F::CarryN => key!("carry_n"),
        F::Face => key!("face"),
        F::ActTick => key!("act_tick"),
        F::Spd => key!("spd"),
        F::Gt => key!("gt"),
        F::Cont => key!("cont"),
        F::ContT => key!("cont_t"),
        F::Drop => key!("drop"),
        F::Mil => key!("mil"),
        F::Done => key!("done"),
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Unit,
    Building,
    Other,
}
impl Kind {
    fn of(e: &Ent) -> Kind {
        let k = e.get(key!("k"));
        if k == *key!("u") {
            Kind::Unit
        } else if k == *key!("b") {
            Kind::Building
        } else {
            Kind::Other
        }
    }
}

pub struct Row {
    p: [Cell<*mut u8>; NF],
    id: Cell<i64>, // 0: not in use
    kind: Cell<Kind>,
    /// the text `st` last pointed at, and what it says (see Table::st_of)
    st_seen: Cell<(*const u8, St)>,
    ent: UnsafeCell<Option<Ent>>,
}

const CHUNK: usize = 512;
/// Rows held against the game at the start of each step (~3,500 instructions each: under 1% of a step).
const AUDIT: usize = 128;
/// The table is a plain list by id (4 bytes each): beyond this, by name.
const MAX_ID: i64 = 4_000_000;

/// Does a value keep its address while its Dictionary grows, shrinks, is sorted, duplicated and overwritten?
fn stays_put() -> bool {
    use std::sync::OnceLock;
    static OK: OnceLock<bool> = OnceLock::new();
    *OK.get_or_init(|| {
        const KEEP: i64 = 40;
        let mut d = VarDictionary::new();
        let k = |i: i64| GString::from(&format!("slot_test_{i}")).to_variant();
        // (the kept keys sit among others that go away again)
        for i in 0..KEEP * 2 {
            d.set(&k(i), &i.to_variant());
        }
        // SAFETY: addresses are only compared; every key asked for is there
        let at = |d: &VarDictionary, i: i64| unsafe { raw::slot(d, &k(i)) };
        let was: Vec<*const u8> = (0..KEEP).map(|i| at(&d, i * 2)).collect();
        let same = |d: &VarDictionary| (0..KEEP).all(|i| at(d, i * 2) == was[i as usize]);
        let mut ok = same(&d);
        for i in 0..KEEP {
            d.remove(&k(i * 2 + 1));
            ok &= same(&d);
        }
        for i in 1000..3000 {
            d.set(&k(i), &Variant::nil());
            if i % 97 == 0 {
                ok &= same(&d);
            }
        }
        for i in 1000..3000 {
            d.remove(&k(i));
        }
        ok &= same(&d);
        d.to_variant().call("sort", &[]);
        let copy = d.duplicate_shallow();
        ok &= same(&d) && (0..KEEP).all(|i| at(&copy, i * 2) != was[i as usize]);
        d.extend_dictionary(&copy, true);
        d.set(&k(0), &GString::from("text").to_variant());
        d.set(&k(0), &7i64.to_variant());
        ok &= same(&d) && unsafe { raw::ty(was[0]) == raw::INT && raw::int_at(was[0]) == 7 };
        if !ok {
            godot_warn!("bd_sim slots: this Godot moves a Dictionary's values about: fields are looked up by name");
        }
        ok
    })
}

#[derive(Default)]
struct Table {
    ents: Option<VarDictionary>, // (which `ents` the rows are of)
    chunks: Vec<Box<[Row]>>,     // (rows never move: a Row's address is good for as long as the table)
    used: usize,
    free: Vec<u32>,
    at: Vec<u32>, // id -> row + 1; 0 = none
    live: usize,
    dead: Vec<u32>,
    next: usize, // (audit: where it goes on)
    /// texts seen in `st`, kept alive so that no other text can ever have the same address (and, being
    /// shared, none of them is changed in place)
    texts: Vec<(*const u8, St, Variant)>,
}

#[derive(Default)]
pub struct Slots {
    on: AtomicBool,
    t: UnsafeCell<Table>,
}
// SAFETY: rule 3 above: only the thread stepping the game comes here, and steps of one Sim never overlap.
unsafe impl Send for Slots {}
unsafe impl Sync for Slots {}

impl Slots {
    pub fn set_on(&self, on: bool) {
        self.on.store(on && raw::fns().is_some() && stays_put(), Relaxed);
    }
    #[inline]
    pub fn is_on(&self) -> bool {
        self.on.load(Relaxed)
    }
    #[allow(clippy::mut_from_ref)]
    #[inline(always)]
    fn t(&self) -> &mut Table {
        // SAFETY: see `unsafe impl Sync`; no reference into the Table is held across a call that may come back here
        unsafe { &mut *self.t.get() }
    }

    /// Are the rows of this `ents`? (or is there none yet)
    pub fn fits(&self, ents: &VarDictionary) -> bool {
        self.t().ents.as_ref().is_none_or(|d| unsafe { raw::same_dict(d, ents) })
    }

    /// Some rows held against the game, by address only (nothing is read through them). "" = all right.
    fn audit(&self, ents: &VarDictionary) -> String {
        let t = self.t();
        for _ in 0..t.used.min(AUDIT) {
            t.next = if t.next + 1 >= t.used { 0 } else { t.next + 1 };
            let r = t.row_at(t.next as u32);
            let id = r.id.get();
            if id == 0 {
                continue;
            }
            let why = r.wrong(ents, id);
            if !why.is_empty() {
                return why;
            }
        }
        String::new()
    }

    /// Everything forgotten (nobody may hold a `U`: between steps, or at the start of one).
    pub fn reset(&self) {
        let t = self.t();
        for i in 0..t.used {
            let r = t.row_at(i as u32);
            r.wipe();
            unsafe { *r.ent.get() = None };
        }
        t.used = 0;
        t.live = 0;
        t.next = 0;
        t.free.clear();
        t.dead.clear();
        t.at.clear();
        t.ents = None;
    }

    /// At the start of a step's loop: forget what was dropped, start afresh if `ents` is another Dictionary or
    /// there are more rows than things in the game (somebody took one out without saying so).
    pub fn begin(&self, ents: &VarDictionary, active: usize) {
        if !self.fits(ents) {
            self.reset();
        }
        let mut why = self.audit(ents);
        let t = self.t();
        if why.is_empty() && t.live > active {
            why = format!("{} rows for {} things", t.live, active);
        }
        if !why.is_empty() {
            // (somebody broke rule 1 or 2: the game goes on, by name)
            godot_warn!("bd_sim slots: {why}: switched off for this game");
            self.reset();
            self.on.store(false, Relaxed);
            return;
        }
        if t.ents.is_none() {
            t.ents = Some(ents.clone());
        }
        while let Some(i) = t.dead.pop() {
            unsafe { *t.row_at(i).ent.get() = None };
            t.free.push(i);
        }
    }

    /// This id is leaving `ents`, or one of its slotted keys is about to be erased.
    pub fn drop_id(&self, id: i64) {
        let t = self.t();
        let Some(a) = t.at.get_mut(id as usize) else { return };
        if *a == 0 {
            return;
        }
        let i = *a - 1;
        *a = 0;
        t.live -= 1;
        t.row_at(i).wipe();
        t.dead.push(i);
    }

    /// The row of a unit or building that is in the game. None: gone, or a resource (ask `ents`).
    #[inline]
    fn row(&self, cx: &Ctx, id: i64) -> Option<&'static Row> {
        let t = self.t();
        match t.at.get(id as usize) {
            Some(&a) if a != 0 => Some(t.row_at(a - 1)),
            _ => self.make(cx, id),
        }
    }

    #[inline]
    fn known(&self, id: i64) -> bool {
        self.t().at.get(id as usize).is_some_and(|&a| a != 0)
    }

    #[inline(never)]
    fn make(&self, cx: &Ctx, id: i64) -> Option<&'static Row> {
        if id <= 0 || id > MAX_ID {
            return None;
        }
        let e = cx.ent(id)?;
        let kind = Kind::of(&e);
        let t = self.t();
        // (only for the `ents` this table is of: another one is dealt with at the next step's start)
        // (a read-only Dictionary hands out one shared place for every key)
        if kind == Kind::Other || e.0.is_read_only() || !t.ents.as_ref().is_some_and(|d| unsafe { raw::same_dict(d, cx.ents()) }) {
            return None;
        }
        let i = t.free.pop().unwrap_or_else(|| {
            if t.used == t.chunks.len() * CHUNK {
                t.chunks.push((0..CHUNK).map(|_| Row::empty()).collect());
            }
            t.used += 1;
            t.used as u32 - 1
        });
        let r = t.row_at(i);
        for f in ALL {
            r.find(&e, f);
        }
        r.id.set(id);
        r.kind.set(kind);
        unsafe { *r.ent.get() = Some(e) };
        if t.at.len() <= id as usize {
            t.at.resize(id as usize + 1024, 0);
        }
        t.at[id as usize] = i + 1;
        t.live += 1;
        Some(r)
    }

    /// BD_SLOT_CHECK=1: every row against the game. "" = all right.
    pub fn check(&self, ents: &VarDictionary) -> String {
        let t = self.t();
        for (id, &a) in t.at.iter().enumerate().filter(|(_, a)| **a != 0) {
            let r = t.row_at(a - 1);
            let mut why = r.wrong(ents, id as i64);
            if r.id.get() != id as i64 {
                why = format!("#{id}: the row is another entity's");
            }
            if !why.is_empty() {
                return why;
            }
            let Some(e) = r.ent() else { return format!("#{id}: a row with no entity") };
            if e.has(name(F::St)) && r.st(self) != St::of(e) {
                return format!("#{id}: st read wrong ({})", e.get(name(F::St)));
            }
        }
        String::new()
    }
}

impl Table {
    #[inline(always)]
    fn row_at(&self, i: u32) -> &'static Row {
        // SAFETY: rows sit in boxes that are never moved or freed before the table (which the Sim's BdCore owns,
        // and every caller works inside a call on that Sim)
        unsafe { &*(&self.chunks[i as usize / CHUNK][i as usize % CHUNK] as *const Row) }
    }
}

impl Row {
    fn empty() -> Row {
        Row {
            p: [const { Cell::new(std::ptr::null_mut()) }; NF],
            id: Cell::new(0),
            kind: Cell::new(Kind::Other),
            st_seen: Cell::new((std::ptr::null(), St::Other)),
            ent: UnsafeCell::new(None),
        }
    }
    fn wipe(&self) {
        for p in &self.p {
            p.set(std::ptr::null_mut());
        }
        self.id.set(0);
        self.st_seen.set((std::ptr::null(), St::Other));
    }
    /// "" or why this row, of thing `id`, isn't right any more. By address: nothing is read through it.
    fn wrong(&self, ents: &VarDictionary, id: i64) -> String {
        let Some(e) = ent_in(ents, id) else { return format!("#{id} has a row but is not in the game") };
        let Some(mine) = self.ent() else { return format!("#{id}: a row with no entity") };
        if !unsafe { raw::same_dict(&mine.0, &e.0) } {
            return format!("#{id}: the row is another entity's");
        }
        for f in ALL {
            let p = self.p[f as usize].get();
            // (a key that isn't there any more: an error in Godot's log, and the address of something else)
            if !p.is_null() && p as *const u8 != unsafe { raw::slot(&e.0, name(f)) } {
                return format!("#{id}: field '{}' has moved", name(f));
            }
        }
        String::new()
    }
    #[inline]
    fn ent(&self) -> Option<&'static Ent> {
        // SAFETY: cleared only at the start of a step (begin), when nobody holds one
        unsafe { (*(self.ent.get() as *const Option<Ent>)).as_ref() }
    }
    #[inline]
    fn find(&self, e: &Ent, f: F) -> *mut u8 {
        let p = if e.has(name(f)) { unsafe { raw::slot_mut(&e.0, name(f)) } } else { std::ptr::null_mut() };
        self.p[f as usize].set(p);
        p
    }
    /// `st` without comparing texts: GDScript's constants keep their address, so each is compared once.
    #[inline]
    fn st(&self, s: &Slots) -> St {
        let p = self.p[F::St as usize].get();
        if !p.is_null() {
            // SAFETY: see the top of this file; a String in a Variant is one pointer, at byte 8 (checked in raw::init)
            let a = unsafe { raw::text_addr(p) };
            if !a.is_null() {
                let seen = self.st_seen.get();
                if seen.0 == a {
                    return seen.1;
                }
                let t = s.t();
                let st = match t.texts.iter().find(|x| x.0 == a) {
                    Some(x) => x.1,
                    None => {
                        let Some(e) = self.ent() else { return St::Other };
                        let st = St::of(e);
                        if t.texts.len() >= 256 {
                            return st; // (texts put together on the fly: not worth remembering)
                        }
                        t.texts.push((a, st, e.get(name(F::St))));
                        st
                    }
                };
                self.st_seen.set((a, st));
                return st;
            }
        }
        self.ent().map_or(St::Other, St::of)
    }
}

/// An entity as the step's loop sees it: its Dictionary (it derefs to `Ent`: every other function takes it as
/// before) and, with the switch on, its row.
#[derive(Clone)]
pub struct U {
    own: Option<Ent>,
    r: Option<&'static Row>,
}

impl std::ops::Deref for U {
    type Target = Ent;
    #[inline]
    fn deref(&self) -> &Ent {
        match &self.own {
            Some(e) => e,
            // (one or the other is always there: see unit_of / U::plain)
            None => self.r.and_then(|r| r.ent()).expect("U without an entity"),
        }
    }
}

/// `ents.get(id)` for the hot loops.
#[inline]
pub fn thing(cx: &Ctx, id: i64) -> Option<U> {
    if let Some(s) = cx.slots() {
        if let Some(r) = s.row(cx, id) {
            return Some(U { own: None, r: Some(r) });
        }
    }
    cx.ent(id).map(U::plain)
}

/// `ents.has(id)`
#[inline]
pub fn here(cx: &Ctx, id: i64) -> bool {
    match cx.slots() {
        Some(s) if s.known(id) => true,
        _ => cx.has_ent(id),
    }
}

impl U {
    #[inline]
    pub fn plain(e: Ent) -> U {
        U { own: Some(e), r: None }
    }
    #[inline]
    pub fn kind(&self) -> Kind {
        match self.r {
            Some(r) => r.kind.get(),
            None => Kind::of(self),
        }
    }
    #[inline]
    pub fn state(&self, cx: &Ctx) -> St {
        match (self.r, cx.slots()) {
            (Some(r), Some(s)) => r.st(s),
            _ => St::of(self),
        }
    }
    /// Fallen in the river? (Without a row one comparison, not `state`'s up to twelve: asked of everyone
    /// near a soldier who looks round, that was most of what this file cost with the switch off.)
    #[inline]
    pub fn drowning(&self, cx: &Ctx) -> bool {
        match (self.r, cx.slots()) {
            (Some(r), Some(s)) => r.st(s) == St::Drown,
            _ => self.is(key!("st"), key!("drown")),
        }
    }
    /// The value's place, if it has a row and the field is there.
    #[inline(always)]
    fn at(&self, f: F) -> *mut u8 {
        match self.r {
            Some(r) => r.p[f as usize].get(),
            None => std::ptr::null_mut(),
        }
    }
    /// The same, looking once more for a field that may have turned up since. (A dropped row has id 0: by name.)
    #[inline]
    fn at_opt(&self, f: F) -> *mut u8 {
        let p = self.at(f);
        match self.r {
            Some(r) if p.is_null() && r.id.get() != 0 => r.find(self, f),
            _ => p,
        }
    }
    /// `e[f]`, an int that is always there (Ent::int)
    #[inline]
    pub fn n(&self, f: F) -> i64 {
        let p = self.at(f);
        // SAFETY (here and below): see the top of this file
        if !p.is_null() && unsafe { raw::ty(p) } == raw::INT {
            return unsafe { raw::int_at(p) };
        }
        self.int(name(f))
    }
    /// `e.get(f)` if it is an int, None if it is anything else
    #[inline]
    pub fn int_only(&self, f: F) -> Option<i64> {
        let p = self.at(f);
        if !p.is_null() {
            return if unsafe { raw::ty(p) } == raw::INT { Some(unsafe { raw::int_at(p) }) } else { None };
        }
        let v = self.get(name(f));
        if v.get_type() == VariantType::INT { Some(v.to::<i64>()) } else { None }
    }
    /// `int(e.get(f, dflt))` (Ent::int_or)
    #[inline]
    pub fn n_or(&self, f: F, dflt: i64) -> i64 {
        let p = self.at_opt(f);
        if !p.is_null() && unsafe { raw::ty(p) } == raw::INT {
            return unsafe { raw::int_at(p) };
        }
        self.int_or(name(f), dflt)
    }
    /// `e.get(f)` when it holds a bool; None: absent or anything else
    #[inline]
    pub fn yes(&self, f: F) -> Option<bool> {
        let p = self.at_opt(f);
        if !p.is_null() && unsafe { raw::ty(p) } == raw::BOOL {
            return Some(unsafe { raw::bool_at(p) });
        }
        let v = self.get(name(f));
        if v.is_nil() { None } else { Some(v.booleanize()) }
    }
    /// `e[f] = v`
    #[inline]
    pub fn put(&self, f: F, v: i64) {
        let p = self.at(f);
        if !p.is_null() && unsafe { raw::put_int(p, v) } {
            return;
        }
        self.set_int(name(f), v);
    }
    /// store::route_peek
    #[inline]
    pub fn route(&self, pi: i64) -> Option<(i64, Option<(i64, i64)>)> {
        let p = self.at(F::Path);
        if p.is_null() {
            return crate::store::route_peek(self, pi);
        }
        crate::store::route_peek_at(p, pi)
    }
}
