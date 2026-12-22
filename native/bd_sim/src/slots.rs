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
//! `U` is an entity with or without a row: the same code runs with the switch on and off.
use crate::key;
use crate::step::St;
use crate::store::{raw, Ctx, Ent};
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

#[derive(Default)]
struct Table {
    ents: Option<VarDictionary>, // (which `ents` the rows are of)
    chunks: Vec<Box<[Row]>>,     // (rows never move: a Row's address is good for as long as the table)
    used: usize,
    free: Vec<u32>,
    at: Vec<u32>, // id -> row + 1; 0 = none
    live: usize,
    dead: Vec<u32>,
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
        self.on.store(on && raw::fns().is_some(), Relaxed);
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

    /// At the start of a step's loop: forget what was dropped, start afresh if `ents` is another Dictionary or
    /// there are more rows than things in the game (somebody took one out without saying so).
    pub fn begin(&self, ents: &VarDictionary, active: usize) {
        let t = self.t();
        let same = t.ents.as_ref().is_some_and(|d| unsafe { raw::same_dict(d, ents) });
        if !same || t.live > active {
            if same {
                godot_warn!("bd_sim slots: {} rows for {} things: made again", t.live, active);
            }
            for i in 0..t.used {
                let r = t.row_at(i as u32);
                r.wipe();
                unsafe { *r.ent.get() = None };
            }
            t.used = 0;
            t.live = 0;
            t.free.clear();
            t.dead.clear();
            t.at.clear();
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
        if id <= 0 || id > 50_000_000 {
            return None;
        }
        let e = cx.ent(id)?;
        let kind = Kind::of(&e);
        let t = self.t();
        // (only for the `ents` this table is of: another one is dealt with at the next step's start)
        if kind == Kind::Other || !t.ents.as_ref().is_some_and(|d| unsafe { raw::same_dict(d, cx.ents()) }) {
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
            let Some(e) = Ent::from_variant(&ents.get_or_nil(&(id as i64).to_variant())) else {
                return format!("#{id} has a row but is not in the game");
            };
            let Some(mine) = r.ent() else { return format!("#{id}: a row with no entity") };
            if r.id.get() != id as i64 || !unsafe { raw::same_dict(&mine.0, &e.0) } || r.kind.get() != Kind::of(&e) {
                return format!("#{id}: the row is another entity's");
            }
            for f in ALL {
                let p = r.p[f as usize].get();
                let now = if e.has(name(f)) { unsafe { raw::slot(&e.0, name(f)) } } else { std::ptr::null() };
                if !p.is_null() && p as *const u8 != now {
                    return format!("#{id}: field '{}' has moved", name(f));
                }
            }
            if e.has(name(F::St)) && r.st(self) != St::of(&e) {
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
