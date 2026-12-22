//! The data boundary: everything a system module needs to read and write the game.
//!
//! TODAY the game's state lives in Godot (entities are Dictionaries in `sim.ents`, the rest are the Sim
//! object's own variables). Modules never touch `VarDictionary` / `Object.get` for game state directly:
//! they go through `Ent` (one entity) and `Ctx` (the Sim), so that the store can later move into Rust
//! (see native/README.md, "Phase 3") by changing this file only.
//!
//! Threads: every function here may be called on any thread (the sim's own thread, route workers).
//! Only the cached names (`key!`, `sn!`) are shared between threads: read-only, never freed.
use godot::prelude::*;

/// A name used at one place in the code, made on first use and never freed; one copy for all threads
/// (they only read it, and Godot counts references to Strings and StringNames atomically).
/// NOT a `thread_local!`: in the Windows build each of those takes one of the program's 1088 TLS slots, and
/// with a `key!` or `sn!` in ~2000 places the game died mid-match with "out of TLS indexes".
pub struct Once<T>(std::sync::atomic::AtomicPtr<T>);

impl<T> Once<T> {
    pub const fn new() -> Self {
        Self(std::sync::atomic::AtomicPtr::new(std::ptr::null_mut()))
    }

    #[inline(always)]
    pub fn get(&'static self, make: fn() -> T) -> &'static T {
        let p = self.0.load(std::sync::atomic::Ordering::Acquire);
        if !p.is_null() {
            // SAFETY: only ever set to a leaked Box, fully made before it was stored
            return unsafe { &*p };
        }
        self.fill(make)
    }

    #[cold]
    #[inline(never)]
    fn fill(&'static self, make: fn() -> T) -> &'static T {
        use std::sync::atomic::Ordering::{AcqRel, Acquire};
        let mine = Box::into_raw(Box::new(make()));
        // (two threads at once: the first one's copy is kept, the other's freed)
        match self.0.compare_exchange(std::ptr::null_mut(), mine, AcqRel, Acquire) {
            Ok(_) => unsafe { &*mine },
            Err(theirs) => {
                drop(unsafe { Box::from_raw(mine) });
                unsafe { &*theirs }
            }
        }
    }
}

/// A dictionary key (a Godot String, as GDScript's `e["x"]` uses), made once per call site.
/// `key!("x")` gives a `&'static Variant`. Also right for comparing string values: `e.is(key!("st"), key!("gather"))`.
#[macro_export]
macro_rules! key {
    ($s:literal) => {{
        static K: $crate::store::Once<godot::prelude::Variant> = $crate::store::Once::new();
        K.get(|| godot::prelude::ToGodot::to_variant(&godot::prelude::GString::from($s)))
    }};
}

/// A property or method name of the Sim (a StringName), made once per call site.
#[macro_export]
macro_rules! sn {
    ($s:literal) => {{
        static K: $crate::store::Once<godot::prelude::StringName> = $crate::store::Once::new();
        K.get(|| godot::prelude::StringName::from($s))
    }};
}


/// The quick way into a Dictionary: straight through Godot's C interface, no Variant copied for a number.
/// gdext's own `get` makes a copy of the key, a default and the answer, and asks Godot to turn the answer
/// into an i64: ~31 ns a read, the same as GDScript. This is ~9 ns. It reads a number out of a Variant in
/// place (the type in the first 4 bytes, the value at byte 8: the same in every Godot 4), which is checked
/// once when the library starts (`layout_ok`); should a future Godot lay a Variant out otherwise, everything
/// here quietly goes the slow, official way.
pub(crate) mod raw {
    use godot::prelude::*;
    use godot::sys;
    use godot::sys::GodotFfi;
    use std::sync::OnceLock;

    type BuiltinFn = unsafe extern "C" fn(sys::GDExtensionTypePtr, *const sys::GDExtensionConstTypePtr, sys::GDExtensionTypePtr, std::os::raw::c_int);
    pub struct Fns {
        get: BuiltinFn,
        has: BuiltinFn,
        arr_size: BuiltinFn,
    }
    pub const VECTOR2I: u32 = 6;
    pub const ARRAY: u32 = 28;

    /// The Array held by a Variant in place (at byte 8), for arr_len / arr_slot. Null if it isn't one.
    #[inline]
    pub unsafe fn arr_in(p: *const u8) -> *const u8 {
        if ty(p) == ARRAY {
            p.add(8)
        } else {
            std::ptr::null()
        }
    }
    #[inline]
    pub unsafe fn arr_len(f: &Fns, arr: *const u8) -> i64 {
        let mut out = 0i64;
        (f.arr_size)(arr as sys::GDExtensionTypePtr, std::ptr::null(), &mut out as *mut i64 as sys::GDExtensionTypePtr, 0);
        out
    }
    /// `arr[i]` in place (null when out of range).
    #[inline]
    pub unsafe fn arr_slot(arr: *const u8, i: i64) -> *const u8 {
        sys::interface_fn!(array_operator_index_const)(arr as sys::GDExtensionConstTypePtr, i) as *const u8
    }
    /// A Vector2i in place.
    #[inline]
    pub unsafe fn vec2i_at(p: *const u8) -> (i64, i64) {
        (*(p.add(8) as *const i32) as i64, *(p.add(12) as *const i32) as i64)
    }
    static FNS: OnceLock<Option<Fns>> = OnceLock::new();

    pub const NIL: u32 = 0;
    pub const BOOL: u32 = 1;
    pub const INT: u32 = 2;
    pub const FLOAT: u32 = 3;

    fn init() -> Option<Fns> {
        if std::mem::size_of::<Variant>() != 24 {
            return None;
        }
        // SAFETY: reads 16 bytes of Variants we own (24 bytes each, checked above).
        unsafe {
            let i = 0x0123_4567_89ab_i64.to_variant();
            let f = 2.5f64.to_variant();
            let b = true.to_variant();
            let n = Variant::nil();
            let ok = ty(i.var_sys() as *const u8) == INT
                && int_at(i.var_sys() as *const u8) == 0x0123_4567_89ab
                && ty(f.var_sys() as *const u8) == FLOAT
                && float_at(f.var_sys() as *const u8) == 2.5
                && ty(b.var_sys() as *const u8) == BOOL
                && bool_at(b.var_sys() as *const u8)
                && ty(n.var_sys() as *const u8) == NIL;
            if !ok {
                return None;
            }
            let mut probe = VarDictionary::new();
            probe.set(&7i64.to_variant(), &41i64.to_variant());
            let pv = probe.to_variant();
            if ty(pv.var_sys() as *const u8) != DICTIONARY {
                return None;
            }
            let get_name = StringName::from("get");
            let has_name = StringName::from("has");
            let lookup = sys::interface_fn!(variant_get_ptr_builtin_method);
            let get = lookup(sys::GDEXTENSION_VARIANT_TYPE_DICTIONARY, get_name.string_sys(), 2205440559)?;
            let has = lookup(sys::GDEXTENSION_VARIANT_TYPE_DICTIONARY, has_name.string_sys(), 3680194679)?;
            let size_name = StringName::from("size");
            let arr_size = lookup(sys::GDEXTENSION_VARIANT_TYPE_ARRAY, size_name.string_sys(), 3173160232)?;
            let fns = Fns { get, has, arr_size };
            // (an Array inside a Variant, and a Vector2i inside one, are where arr_in / vec2i_at take them to be)
            let mut route = VarArray::new();
            route.push(&Vector2i::new(3, -4).to_variant());
            route.push(&Vector2i::new(70000, 5).to_variant());
            let rv = route.to_variant();
            let ap = arr_in(rv.var_sys() as *const u8);
            if ap.is_null() || arr_len(&fns, ap) != 2 {
                return None;
            }
            let s1 = arr_slot(ap, 1);
            if s1.is_null() || ty(s1) != VECTOR2I || vec2i_at(s1) != (70000, 5) || vec2i_at(arr_slot(ap, 0)) != (3, -4) {
                return None;
            }
            // (the Dictionary inside a Variant is where lookup_dict takes it to be)
            let mut outer = VarDictionary::new();
            outer.set(&1i64.to_variant(), &pv);
            let k = int_key(1);
            let back = lookup_dict(&fns, &outer, k.as_ptr() as sys::GDExtensionConstTypePtr)?;
            if back.get_or_nil(&7i64.to_variant()) != 41i64.to_variant() {
                return None;
            }
            // (a String's text address sits at byte 8, and copies share it: slots.rs)
            let (s1, s2) = (GString::from("one").to_variant(), GString::from("two").to_variant());
            let s1b = s1.clone();
            let at = |v: &Variant| text_addr(v.var_sys() as *const u8);
            if at(&s1).is_null() || at(&s1) != at(&s1b) || at(&s1) == at(&s2) || !same_dict(&outer, &outer.clone()) || same_dict(&outer, &probe) {
                return None;
            }
            Some(fns)
        }
    }

    #[inline]
    pub fn fns() -> Option<&'static Fns> {
        FNS.get_or_init(init).as_ref()
    }
    #[inline]
    pub unsafe fn ty(p: *const u8) -> u32 {
        *(p as *const u32)
    }
    #[inline]
    pub unsafe fn int_at(p: *const u8) -> i64 {
        *(p.add(8) as *const i64)
    }
    #[inline]
    pub unsafe fn float_at(p: *const u8) -> f64 {
        *(p.add(8) as *const f64)
    }
    #[inline]
    pub unsafe fn bool_at(p: *const u8) -> bool {
        *p.add(8) != 0
    }

    /// The value's own place in the dictionary, for a key that IS there (as GDScript's `e["x"]`: a missing
    /// key is an error in Godot's log and a null value, not a crash).
    #[inline]
    pub unsafe fn slot(d: &VarDictionary, k: &Variant) -> *const u8 {
        sys::interface_fn!(dictionary_operator_index_const)(d.sys(), k.var_sys()) as *const u8
    }

    /// The value's place for writing: the key is added (null) at the end if it wasn't there.
    #[inline]
    pub unsafe fn slot_mut(d: &VarDictionary, k: &Variant) -> *mut u8 {
        // (a Dictionary is a reference: writing through a shared handle is what GDScript does too)
        sys::interface_fn!(dictionary_operator_index)(d.sys() as sys::GDExtensionTypePtr, k.var_sys()) as *mut u8
    }

    /// A number written over a slot that holds no object (null, bool, int or float need no clearing up).
    /// False: the slot holds something else, write it the official way.
    #[inline]
    pub unsafe fn put_int(p: *mut u8, v: i64) -> bool {
        if ty(p) > FLOAT {
            return false;
        }
        *(p as *mut u32) = INT;
        *(p.add(8) as *mut i64) = v;
        true
    }
    #[inline]
    pub unsafe fn put_bool(p: *mut u8, v: bool) -> bool {
        if ty(p) > FLOAT {
            return false;
        }
        *(p as *mut u32) = BOOL;
        *(p.add(8) as *mut i64) = v as i64;
        true
    }

    pub enum Val {
        Nil,
        Bool(bool),
        Int(i64),
        Float(f64),
        Other(Variant),
    }

    /// `d.get(k)`: null when the key is absent (no error), numbers without a Variant being made.
    #[inline]
    pub unsafe fn lookup(f: &Fns, d: &VarDictionary, k: &Variant) -> Val {
        let dflt = [0u64; 3]; // (a null Variant)
        let mut out = [0u64; 3];
        let args = [k.var_sys() as sys::GDExtensionConstTypePtr, dflt.as_ptr() as sys::GDExtensionConstTypePtr];
        (f.get)(d.sys() as sys::GDExtensionTypePtr, args.as_ptr(), out.as_mut_ptr() as sys::GDExtensionTypePtr, 2);
        let p = out.as_ptr() as *const u8;
        match ty(p) {
            NIL => Val::Nil,
            BOOL => Val::Bool(bool_at(p)),
            INT => Val::Int(int_at(p)),
            FLOAT => Val::Float(float_at(p)),
            _ => {
                // (a string, an array...: ours to clear up; handed on as a proper Variant)
                let v = Variant::new_from_var_sys(out.as_ptr() as sys::GDExtensionConstVariantPtr);
                sys::interface_fn!(variant_destroy)(out.as_mut_ptr() as sys::GDExtensionVariantPtr);
                Val::Other(v)
            }
        }
    }

    pub const DICTIONARY: u32 = 27;
    pub const STRING: u32 = 4;

    /// Are these two handles of the same Dictionary (not just equal ones)?
    #[inline]
    pub unsafe fn same_dict(a: &VarDictionary, b: &VarDictionary) -> bool {
        // (a Dictionary is one pointer to what it shares)
        *(a.sys() as *const usize) == *(b.sys() as *const usize)
    }
    /// Where the text of a String in a Variant is (shared by all its copies). Null: empty, or not a String.
    #[inline]
    pub unsafe fn text_addr(p: *const u8) -> *const u8 {
        if ty(p) == STRING { *(p.add(8) as *const *const u8) } else { std::ptr::null() }
    }

    /// An int as a Variant, made on the spot (nothing to clear up): a key for `ents`.
    #[inline]
    pub fn int_key(i: i64) -> [u64; 3] {
        [INT as u64, i as u64, 0]
    }

    /// `d.get(k)` where a Dictionary is expected (an entity out of `ents`, a nested table): None when
    /// absent or anything else. `k`: a pointer to a Variant.
    #[inline]
    pub unsafe fn lookup_dict(f: &Fns, d: &VarDictionary, k: sys::GDExtensionConstTypePtr) -> Option<VarDictionary> {
        let dflt = [0u64; 3];
        let mut out = [0u64; 3];
        let args = [k, dflt.as_ptr() as sys::GDExtensionConstTypePtr];
        (f.get)(d.sys() as sys::GDExtensionTypePtr, args.as_ptr(), out.as_mut_ptr() as sys::GDExtensionTypePtr, 2);
        let p = out.as_ptr() as *const u8;
        let t = ty(p);
        if t == DICTIONARY {
            // (the Dictionary sits in the Variant at byte 8; a counted copy of it, then the Variant is let go)
            let dict = VarDictionary::new_from_sys(p.add(8) as sys::GDExtensionConstTypePtr);
            sys::interface_fn!(variant_destroy)(out.as_mut_ptr() as sys::GDExtensionVariantPtr);
            return Some(dict);
        }
        if t > FLOAT {
            sys::interface_fn!(variant_destroy)(out.as_mut_ptr() as sys::GDExtensionVariantPtr);
        }
        None
    }

    /// `d.has(k)`
    #[inline]
    pub unsafe fn has(f: &Fns, d: &VarDictionary, k: &Variant) -> bool {
        let mut out = 0u64;
        let args = [k.var_sys() as sys::GDExtensionConstTypePtr];
        (f.has)(d.sys() as sys::GDExtensionTypePtr, args.as_ptr(), &mut out as *mut u64 as sys::GDExtensionTypePtr, 1);
        (out & 0xff) != 0
    }

    /// `a == b` as GDScript works it out, a being a value in place.
    #[inline]
    pub unsafe fn equal(a: *const u8, b: &Variant) -> bool {
        let mut out = [0u64; 3];
        let mut valid: sys::GDExtensionBool = 0;
        sys::interface_fn!(variant_evaluate)(
            sys::GDEXTENSION_VARIANT_OP_EQUAL,
            a as sys::GDExtensionConstVariantPtr,
            b.var_sys(),
            out.as_mut_ptr() as sys::GDExtensionUninitializedVariantPtr,
            &mut valid,
        );
        let p = out.as_ptr() as *const u8;
        valid != 0 && ty(p) == BOOL && bool_at(p)
    }
}

/// One entity (a unit, building or resource), or any other Dictionary of the game (a player, a
/// definition from the data files). Cloning is cheap and gives the SAME entity (a reference).
#[derive(Clone)]
pub struct Ent(pub VarDictionary);

impl Ent {
    #[inline]
    pub fn from_variant(v: &Variant) -> Option<Ent> {
        if v.is_nil() {
            None
        } else {
            Some(Ent(v.to::<VarDictionary>()))
        }
    }
    /// `e[k]` as a Variant (nil when absent: test with `has` where GDScript does).
    #[inline]
    pub fn get(&self, k: &Variant) -> Variant {
        self.0.get_or_nil(k)
    }
    /// (Writing takes `&self`: an entity is a reference, as in GDScript; a clone of an Ent is the same entity.)
    /// `e[k] = v`. A new key goes at the END of the dictionary, exactly as in GDScript: keep the order of
    /// first writes the same as the GDScript (the checksum and the copies for drawing walk the keys in order).
    #[inline]
    pub fn set(&self, k: &Variant, v: &Variant) {
        self.0.clone().set(k, v);
    }
    #[inline]
    pub fn has(&self, k: &Variant) -> bool {
        if let Some(f) = raw::fns() {
            // SAFETY: see mod raw
            return unsafe { raw::has(f, &self.0, k) };
        }
        self.0.contains_key(k)
    }
    /// `e.erase(k)`
    #[inline]
    pub fn erase(&self, k: &Variant) {
        self.0.clone().remove(k);
    }
    /// `e[k]` where it is known to be there and an int (`var x: int = e["x"]`): the quickest read (~9 ns).
    /// Absent: an error in Godot's log, then a panic (GDScript: an error). May be absent -> `int_or`.
    #[inline]
    pub fn int(&self, k: &Variant) -> i64 {
        if raw::fns().is_some() {
            // SAFETY: see mod raw
            unsafe {
                let p = raw::slot(&self.0, k);
                match raw::ty(p) {
                    raw::INT => return raw::int_at(p),
                    raw::FLOAT => return raw::float_at(p) as i64, // (as GDScript's int(e["hp"]))
                    _ => {}
                }
            }
        }
        let v = self.0.get_or_nil(k);
        if v.get_type() == VariantType::FLOAT {
            return v.to::<f64>() as i64;
        }
        v.to::<i64>()
    }
    /// `int(e.get(k, dflt))`: absent or null -> dflt; a float is truncated as GDScript's int() does; a bool is 0/1.
    #[inline]
    pub fn int_or(&self, k: &Variant, dflt: i64) -> i64 {
        let v = if let Some(f) = raw::fns() {
            // SAFETY: see mod raw
            match unsafe { raw::lookup(f, &self.0, k) } {
                raw::Val::Nil => return dflt,
                raw::Val::Int(i) => return i,
                raw::Val::Float(x) => return x as i64,
                raw::Val::Bool(b) => return b as i64,
                raw::Val::Other(v) => v,
            }
        } else {
            self.0.get_or_nil(k)
        };
        match v.get_type() {
            VariantType::NIL => dflt,
            VariantType::INT => v.to::<i64>(),
            VariantType::FLOAT => v.to::<f64>() as i64,
            VariantType::BOOL => v.to::<bool>() as i64,
            _ => v.to::<i64>(),
        }
    }
    #[inline]
    pub fn set_int(&self, k: &Variant, v: i64) {
        if raw::fns().is_some() {
            // SAFETY: see mod raw
            if unsafe { raw::put_int(raw::slot_mut(&self.0, k), v) } {
                return;
            }
        }
        self.0.clone().set(k, &v.to_variant());
    }
    /// `e[k] += d`, returns the new value.
    #[inline]
    pub fn add_int(&self, k: &Variant, d: i64) -> i64 {
        let n = self.int(k).wrapping_add(d);
        self.set_int(k, n);
        n
    }
    /// `e.get(k, false)` used as a condition: absent/null/false/0 -> false.
    #[inline]
    pub fn flag(&self, k: &Variant) -> bool {
        if let Some(f) = raw::fns() {
            // SAFETY: see mod raw
            return match unsafe { raw::lookup(f, &self.0, k) } {
                raw::Val::Nil => false,
                raw::Val::Bool(b) => b,
                raw::Val::Int(i) => i != 0,
                raw::Val::Float(x) => x != 0.0,
                raw::Val::Other(v) => v.booleanize(),
            };
        }
        self.0.get_or_nil(k).booleanize()
    }
    #[inline]
    pub fn set_bool(&self, k: &Variant, v: bool) {
        if raw::fns().is_some() {
            // SAFETY: see mod raw
            if unsafe { raw::put_bool(raw::slot_mut(&self.0, k), v) } {
                return;
            }
        }
        self.0.clone().set(k, &v.to_variant());
    }
    /// `float(e.get(k, dflt))` (ints become floats exactly as in GDScript).
    #[inline]
    pub fn float_or(&self, k: &Variant, dflt: f64) -> f64 {
        let v = if let Some(f) = raw::fns() {
            // SAFETY: see mod raw
            match unsafe { raw::lookup(f, &self.0, k) } {
                raw::Val::Nil => return dflt,
                raw::Val::Int(i) => return i as f64,
                raw::Val::Float(x) => return x,
                raw::Val::Bool(b) => return b as i64 as f64,
                raw::Val::Other(v) => v,
            }
        } else {
            self.0.get_or_nil(k)
        };
        match v.get_type() {
            VariantType::NIL => dflt,
            VariantType::INT => v.to::<i64>() as f64,
            _ => v.to::<f64>(),
        }
    }
    /// `e[k] == s` for a string field that IS there: `e.is(key!("st"), key!("gather"))`. (No String is built.)
    /// For one that may be absent: `e.get(k) == *key!("...")`.
    #[inline]
    pub fn is(&self, k: &Variant, s: &Variant) -> bool {
        if let Some(f) = raw::fns() {
            // SAFETY: see mod raw
            // (the key may be absent, as in `e.get("stance") == "guard"`: the slot read is only for keys that are there)
            if !unsafe { raw::has(f, &self.0, k) } {
                return s.is_nil();
            }
            return unsafe { raw::equal(raw::slot(&self.0, k), s) };
        }
        self.0.get_or_nil(k) == *s
    }
    /// A string field as a Rust String (slow-ish: it copies; for hot tests use `is`).
    pub fn string(&self, k: &Variant) -> String {
        self.0.get_or_nil(k).to::<GString>().to_string()
    }
    /// `e[k]` as a Dictionary (a nested one, or another entity): None when absent or null.
    #[inline]
    pub fn dict(&self, k: &Variant) -> Option<Ent> {
        if let Some(f) = raw::fns() {
            // SAFETY: see mod raw
            return unsafe { raw::lookup_dict(f, &self.0, k.var_sys() as godot::sys::GDExtensionConstTypePtr) }.map(Ent);
        }
        Ent::from_variant(&self.0.get_or_nil(k))
    }
    /// `e.get(k, {})`: an empty Dictionary when absent (NOT stored into e).
    #[inline]
    pub fn dict_or_empty(&self, k: &Variant) -> Ent {
        self.dict(k).unwrap_or_else(|| Ent(VarDictionary::new()))
    }
    /// `e[k]` as an UNTYPED Array (shared with the game: changes show). Absent: a new empty one, not stored.
    /// A typed array (`e["path"]` is an Array[Vector2i] once set_path has run) is not a VarArray: use
    /// `any_arr`, which reads both.
    #[inline]
    pub fn arr(&self, k: &Variant) -> VarArray {
        let v = self.0.get_or_nil(k);
        if v.is_nil() {
            VarArray::new()
        } else {
            v.try_to::<VarArray>().expect("Ent::arr on a typed array: use any_arr")
        }
    }
    /// `e[k]` as an Array of any kind, typed or not (`e["path"]`): len, at, iter_shared, find, contains,
    /// pop, erase, clear. Absent: an empty one, not stored. To add to it: `any_push`.
    #[inline]
    pub fn any_arr(&self, k: &Variant) -> AnyArray {
        let v = self.0.get_or_nil(k);
        if v.is_nil() {
            VarArray::new().upcast_any_array()
        } else {
            v.to::<AnyArray>()
        }
    }
    /// `e[k].append(v)` for an array of any kind (the key must be there).
    pub fn any_push(&self, k: &Variant, v: &Variant) {
        self.0.get_or_nil(k).call("append", &[v.clone()]);
    }
    /// `e.get(k, []).size()` (or a Dictionary's): 0 when absent.
    pub fn len_of(&self, k: &Variant) -> i64 {
        let v = if let Some(f) = raw::fns() {
            // SAFETY: see mod raw
            match unsafe { raw::lookup(f, &self.0, k) } {
                raw::Val::Other(v) => v,
                _ => return 0,
            }
        } else {
            self.0.get_or_nil(k)
        };
        match v.get_type() {
            VariantType::ARRAY => v.to::<VarArray>().len() as i64,
            VariantType::DICTIONARY => v.to::<VarDictionary>().len() as i64,
            _ => 0,
        }
    }
    #[inline]
    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }
    #[inline]
    pub fn var(&self) -> Variant {
        self.0.to_variant()
    }
    // ---- the fields every system uses
    #[inline]
    pub fn id(&self) -> i64 {
        self.int(key!("id"))
    }
    #[inline]
    pub fn owner(&self) -> i64 {
        self.int(key!("owner"))
    }
    #[inline]
    pub fn x(&self) -> i64 {
        self.int(key!("x"))
    }
    #[inline]
    pub fn y(&self) -> i64 {
        self.int(key!("y"))
    }
    #[inline]
    pub fn is_unit(&self) -> bool {
        self.is(key!("k"), key!("u"))
    }
    #[inline]
    pub fn is_building(&self) -> bool {
        self.is(key!("k"), key!("b"))
    }
    #[inline]
    pub fn is_resource(&self) -> bool {
        self.is(key!("k"), key!("r"))
    }
}

/// An Array of ints (`active`, `order`, a cell of the grid) as a Vec: a copy, taken once, to loop over.
pub fn ints(a: &VarArray) -> Vec<i64> {
    a.iter_shared().map(|v| v.to::<i64>()).collect()
}

/// A unit's route read in place: (how many tiles, tile `pi` if there is one). None: read it the slow way
/// (`any_arr`), the quick way isn't to be had. Nothing is kept: ask again after anything may have replaced e["path"].
#[inline]
pub fn route_peek(e: &Ent, pi: i64) -> Option<(i64, Option<(i64, i64)>)> {
    raw::fns()?;
    // SAFETY: see mod raw
    route_peek_at(unsafe { raw::slot(&e.0, key!("path")) }, pi)
}

/// The same for a route whose place is known (slots.rs). `p`: a Variant.
#[inline]
pub(crate) fn route_peek_at(p: *const u8, pi: i64) -> Option<(i64, Option<(i64, i64)>)> {
    let f = raw::fns()?;
    // SAFETY: see mod raw; the route is only read while nothing else runs
    unsafe {
        let arr = raw::arr_in(p);
        if arr.is_null() {
            return None;
        }
        let n = raw::arr_len(f, arr);
        if pi < 0 || pi >= n {
            return Some((n, None));
        }
        let t = raw::arr_slot(arr, pi);
        if t.is_null() || raw::ty(t) != raw::VECTOR2I {
            return None;
        }
        Some((n, Some(raw::vec2i_at(t))))
    }
}

/// `ents.get(id)` in a table of entities held by itself (the drawing's jobs have no Sim): None when it is gone.
#[inline]
pub fn ent_in(ents: &VarDictionary, id: i64) -> Option<Ent> {
    if let Some(f) = raw::fns() {
        let k = raw::int_key(id);
        // SAFETY: see mod raw
        return unsafe { raw::lookup_dict(f, ents, k.as_ptr() as godot::sys::GDExtensionConstTypePtr) }.map(Ent);
    }
    Ent::from_variant(&ents.get_or_nil(&id.to_variant()))
}

/// `a[i]` of an Array of ints, without a Variant being made (`active[i]`).
#[inline]
pub fn int_at(a: &VarArray, i: usize) -> i64 {
    if raw::fns().is_some() {
        use godot::sys::GodotFfi;
        // SAFETY: see mod raw; Godot gives null for an index out of range
        unsafe {
            let p = godot::sys::interface_fn!(array_operator_index_const)(a.sys(), i as i64) as *const u8;
            if !p.is_null() && raw::ty(p) == raw::INT {
                return raw::int_at(p);
            }
        }
    }
    a.at(i).to::<i64>()
}

/// The same for an array of any kind (an Array[int]).
pub fn ints_any(a: &AnyArray) -> Vec<i64> {
    a.iter_shared().map(|v| v.to::<i64>()).collect()
}

/// A tile out of a route (`path[i]`, a Vector2i) as (x, y).
#[inline]
pub fn tile_at(path: &AnyArray, i: usize) -> (i64, i64) {
    let t = path.at(i).to::<Vector2i>();
    (t.x as i64, t.y as i64)
}

/// The Sim a call is working on. Made at the top of every #[func] from the `sim` argument
/// (`let cx = Ctx::new(sim);`); never kept after the call returns (the Sim owns the native objects:
/// a reference kept here would be a cycle, and the Sim would never be freed).
pub struct Ctx {
    pub sim: Gd<RefCounted>,
    ents: std::cell::OnceCell<VarDictionary>,
    players: std::cell::OnceCell<VarArray>,
    player_list: std::cell::OnceCell<Vec<Ent>>,
    terrain: std::cell::OnceCell<PackedByteArray>,
    data: std::cell::OnceCell<VarDictionary>,
    defs: [std::cell::OnceCell<Ent>; 4],
    tick: std::cell::Cell<i64>,
    n: std::cell::Cell<i64>,
    nat: std::cell::Cell<u32>,
    routes: std::cell::OnceCell<Option<std::sync::Arc<crate::routes::Routes>>>,
    slots: std::cell::OnceCell<Option<std::sync::Arc<crate::slots::Slots>>>,
}

/// The systems a Sim runs native (`cx.on(NAT_ECONOMY)`): read from its `_n_*` variables once per Ctx. A
/// system's function reached from Rust is called directly when its bit is on, through the Sim otherwise
/// (`BD_NATIVE=movement` and the like must play the GDScript of the others).
pub const NAT_MOVEMENT: u32 = 1;
pub const NAT_ECONOMY: u32 = 2;
pub const NAT_COMBAT: u32 = 4;
pub const NAT_SEASONS: u32 = 8;
const NAT_READ: u32 = 1 << 31;

pub const M: i64 = 1000; // milli-tiles per tile
pub const TPS: i64 = 10; // steps per second
pub const REACH: i64 = 760;
pub const HUNT_RANGE: i64 = 3500;
pub const CELL: i64 = 8;

impl Ctx {
    pub fn new(sim: Gd<RefCounted>) -> Ctx {
        Ctx {
            sim,
            ents: Default::default(),
            players: Default::default(),
            player_list: Default::default(),
            terrain: Default::default(),
            data: Default::default(),
            defs: Default::default(),
            tick: std::cell::Cell::new(i64::MIN),
            n: std::cell::Cell::new(i64::MIN),
            nat: std::cell::Cell::new(0),
            routes: Default::default(),
            slots: Default::default(),
        }
    }
    /// The route finder of this Sim (kept by its BdMove; None: movement is not native).
    #[inline]
    pub fn routes(&self) -> Option<&crate::routes::Routes> {
        self.routes
            .get_or_init(|| self.get(sn!("_n_movement")).try_to::<Gd<crate::movement::BdMove>>().ok().map(|m| m.bind().routes.clone()))
            .as_deref()
    }
    /// Where this Sim's units keep their hot fields (slots.rs). None: the switch is off, or the table is of
    /// another `ents` than the Sim has now (the next step makes it again).
    #[inline]
    pub fn slots(&self) -> Option<&crate::slots::Slots> {
        self.slots.get_or_init(|| self.slot_table().filter(|s| s.fits(self.ents()))).as_deref()
    }
    /// The table itself, if switched on: for the step's start, before anything asks `slots()`.
    pub fn slot_table(&self) -> Option<std::sync::Arc<crate::slots::Slots>> {
        let core = self.get(sn!("_n_core")).try_to::<Gd<crate::core::BdCore>>().ok()?;
        let s = core.bind().slots.clone();
        s.is_on().then_some(s)
    }
    /// Is this system native in this Sim (its `_n_*` variable set)? Read once per Ctx.
    #[inline]
    pub fn on(&self, sys: u32) -> bool {
        let mut b = self.nat.get();
        if b & NAT_READ == 0 {
            b = NAT_READ;
            for (bit, name) in [
                (NAT_MOVEMENT, sn!("_n_movement")),
                (NAT_ECONOMY, sn!("_n_economy")),
                (NAT_COMBAT, sn!("_n_combat")),
                (NAT_SEASONS, sn!("_n_seasons")),
            ] {
                if !self.get(name).is_nil() {
                    b |= bit;
                }
            }
            self.nat.set(b);
        }
        b & sys != 0
    }
    /// Any variable of the Sim: `cx.get(sn!("claims"))`. About 0.1 us: read once per call, not per loop turn.
    /// Dictionaries and Arrays come as references (changes show in the game). Packed arrays (occ, terrain)
    /// come as copy-on-write handles: READ them freely; to change one, call the GDScript function that does
    /// (`cx.call(sn!("_occupy"), ...)`) or write it back whole with `cx.set`.
    #[inline]
    pub fn get(&self, name: &StringName) -> Variant {
        self.sim.get(name)
    }
    #[inline]
    pub fn set(&mut self, name: &StringName, v: &Variant) {
        self.sim.set(name, v);
    }
    #[inline]
    pub fn get_int(&self, name: &StringName) -> i64 {
        self.sim.get(name).to::<i64>()
    }
    #[inline]
    pub fn get_dict(&self, name: &StringName) -> VarDictionary {
        self.sim.get(name).to::<VarDictionary>()
    }
    #[inline]
    pub fn get_arr(&self, name: &StringName) -> VarArray {
        self.sim.get(name).to::<VarArray>()
    }
    /// Calls a function of the Sim, in GDScript or (through its switch) native: THE way to reach another
    /// system's function, ported or not: `cx.call(sn!("kill"), &[t.var()])`.
    #[inline]
    pub fn call(&mut self, method: &StringName, args: &[Variant]) -> Variant {
        self.sim.call(method, args)
    }
    /// The step number (read once per call; `step_begin` is the only thing that changes it).
    #[inline]
    pub fn tick(&self) -> i64 {
        if self.tick.get() == i64::MIN {
            self.tick.set(self.get_int(sn!("tick")));
        }
        self.tick.get()
    }
    /// The map's side in tiles.
    #[inline]
    pub fn n(&self) -> i64 {
        if self.n.get() == i64::MIN {
            self.n.set(self.get_int(sn!("N")));
        }
        self.n.get()
    }
    #[inline]
    pub fn ents(&self) -> &VarDictionary {
        self.ents.get_or_init(|| self.get_dict(sn!("ents")))
    }
    /// `ents.get(id)`: None when it is gone.
    #[inline]
    pub fn ent(&self, id: i64) -> Option<Ent> {
        if let Some(f) = raw::fns() {
            let k = raw::int_key(id);
            // SAFETY: see mod raw
            return unsafe { raw::lookup_dict(f, self.ents(), k.as_ptr() as godot::sys::GDExtensionConstTypePtr) }.map(Ent);
        }
        Ent::from_variant(&self.ents().get_or_nil(&id.to_variant()))
    }
    /// `ents.has(id)`
    #[inline]
    pub fn has_ent(&self, id: i64) -> bool {
        Ent(self.ents().clone()).has(&id.to_variant())
    }
    /// `occ[i]`: what stands on a tile. Read from the game each time (it changes inside a step).
    #[inline]
    pub fn occ_at(&self, i: i64) -> i64 {
        self.get(sn!("occ")).to::<PackedInt32Array>().as_slice()[i as usize] as i64
    }
    /// `terrain[i]` (0 grass, 1 sand, 2 dirt, 3 water): fixed once the map is made.
    #[inline]
    pub fn terrain_at(&self, i: i64) -> i64 {
        self.terrain.get_or_init(|| self.get(sn!("terrain")).to::<PackedByteArray>()).as_slice()[i as usize] as i64
    }
    /// `ents.get(v)` for an id held in a Variant (`e["tgt"]`).
    #[inline]
    pub fn ent_v(&self, id: &Variant) -> Option<Ent> {
        Ent::from_variant(&self.ents().get_or_nil(id))
    }
    #[inline]
    pub fn players(&self) -> &VarArray {
        self.players.get_or_init(|| self.get_arr(sn!("players")))
    }
    /// `players[slot]` (the list is read once per call: players are only added when the game is made)
    #[inline]
    pub fn player(&self, slot: i64) -> &Ent {
        &self.player_list.get_or_init(|| self.players().iter_shared().map(|p| Ent(p.to::<VarDictionary>())).collect())[slot as usize]
    }
    fn def(&self, i: usize, k: &Variant) -> &Ent {
        self.defs[i].get_or_init(|| Ent(self.data().get_or_nil(k).to::<VarDictionary>()))
    }
    /// `D["units"]`
    #[inline]
    pub fn units(&self) -> &Ent {
        self.def(0, key!("units"))
    }
    /// `D["buildings"]`
    #[inline]
    pub fn buildings(&self) -> &Ent {
        self.def(1, key!("buildings"))
    }
    /// `D["resources"]`
    #[inline]
    pub fn resources(&self) -> &Ent {
        self.def(2, key!("resources"))
    }
    /// `D["game"]`
    #[inline]
    pub fn game(&self) -> &Ent {
        self.def(3, key!("game"))
    }
    /// The game's data files (`D`): D["units"], D["buildings"], D["resources"], D["game"].
    #[inline]
    pub fn data(&self) -> &VarDictionary {
        self.data.get_or_init(|| self.get_dict(sn!("D")))
    }
}
