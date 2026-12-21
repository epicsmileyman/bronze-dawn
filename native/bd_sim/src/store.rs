//! The data boundary: everything a system module needs to read and write the game.
//!
//! TODAY the game's state lives in Godot (entities are Dictionaries in `sim.ents`, the rest are the Sim
//! object's own variables). Modules never touch `VarDictionary` / `Object.get` for game state directly:
//! they go through `Ent` (one entity) and `Ctx` (the Sim), so that the store can later move into Rust
//! (see native/README.md, "Phase 3") by changing this file only.
//!
//! Threads: every function here may be called on any thread (the sim's own thread, route workers).
//! Nothing is shared between threads: the cached keys are per thread and never freed.
use godot::prelude::*;

/// A dictionary key (a Godot String, as GDScript's `e["x"]` uses), made once per thread and call site.
/// `key!("x")` gives a `&'static Variant`. Also right for comparing string values: `e.is(key!("st"), key!("gather"))`.
#[macro_export]
macro_rules! key {
    ($s:literal) => {{
        thread_local! {
            static K: &'static godot::prelude::Variant =
                Box::leak(Box::new(godot::prelude::ToGodot::to_variant(&godot::prelude::GString::from($s))));
        }
        K.with(|k| *k)
    }};
}

/// A property or method name of the Sim (a StringName), made once per thread and call site.
#[macro_export]
macro_rules! sn {
    ($s:literal) => {{
        thread_local! {
            static K: &'static godot::prelude::StringName =
                Box::leak(Box::new(godot::prelude::StringName::from($s)));
        }
        K.with(|k| *k)
    }};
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
    /// `e[k] = v`. A new key goes at the END of the dictionary, exactly as in GDScript: keep the order of
    /// first writes the same as the GDScript (the checksum and the copies for drawing walk the keys in order).
    #[inline]
    pub fn set(&mut self, k: &Variant, v: &Variant) {
        self.0.set(k, v);
    }
    #[inline]
    pub fn has(&self, k: &Variant) -> bool {
        self.0.contains_key(k)
    }
    /// `e.erase(k)`
    #[inline]
    pub fn erase(&mut self, k: &Variant) {
        self.0.remove(k);
    }
    /// `e[k]` where it is known to be there and an int (`var x: int = e["x"]`). Absent: a panic (GDScript: an error).
    #[inline]
    pub fn int(&self, k: &Variant) -> i64 {
        self.0.get_or_nil(k).to::<i64>()
    }
    /// `int(e.get(k, dflt))`: absent or null -> dflt; a float is truncated as GDScript's int() does; a bool is 0/1.
    #[inline]
    pub fn int_or(&self, k: &Variant, dflt: i64) -> i64 {
        let v = self.0.get_or_nil(k);
        match v.get_type() {
            VariantType::NIL => dflt,
            VariantType::INT => v.to::<i64>(),
            VariantType::FLOAT => v.to::<f64>() as i64,
            VariantType::BOOL => v.to::<bool>() as i64,
            _ => v.to::<i64>(),
        }
    }
    #[inline]
    pub fn set_int(&mut self, k: &Variant, v: i64) {
        self.0.set(k, &v.to_variant());
    }
    /// `e[k] += d`, returns the new value.
    #[inline]
    pub fn add_int(&mut self, k: &Variant, d: i64) -> i64 {
        let n = self.int(k).wrapping_add(d);
        self.set_int(k, n);
        n
    }
    /// `e.get(k, false)` used as a condition: absent/null/false/0 -> false.
    #[inline]
    pub fn flag(&self, k: &Variant) -> bool {
        self.0.get_or_nil(k).booleanize()
    }
    #[inline]
    pub fn set_bool(&mut self, k: &Variant, v: bool) {
        self.0.set(k, &v.to_variant());
    }
    /// `float(e.get(k, dflt))` (ints become floats exactly as in GDScript).
    #[inline]
    pub fn float_or(&self, k: &Variant, dflt: f64) -> f64 {
        let v = self.0.get_or_nil(k);
        match v.get_type() {
            VariantType::NIL => dflt,
            VariantType::INT => v.to::<i64>() as f64,
            _ => v.to::<f64>(),
        }
    }
    /// `e[k] == s` for a string field: `e.is(key!("st"), key!("gather"))`. (No String is built.)
    #[inline]
    pub fn is(&self, k: &Variant, s: &Variant) -> bool {
        self.0.get_or_nil(k) == *s
    }
    /// A string field as a Rust String (slow-ish: it copies; for hot tests use `is`).
    pub fn string(&self, k: &Variant) -> String {
        self.0.get_or_nil(k).to::<GString>().to_string()
    }
    /// `e[k]` as a Dictionary (a nested one, or another entity): None when absent or null.
    #[inline]
    pub fn dict(&self, k: &Variant) -> Option<Ent> {
        Ent::from_variant(&self.0.get_or_nil(k))
    }
    /// `e.get(k, {})`: an empty Dictionary when absent (NOT stored into e).
    #[inline]
    pub fn dict_or_empty(&self, k: &Variant) -> Ent {
        self.dict(k).unwrap_or_else(|| Ent(VarDictionary::new()))
    }
    /// `e[k]` as an Array (shared with the game: changes show). Absent: a new empty one, not stored.
    #[inline]
    pub fn arr(&self, k: &Variant) -> VarArray {
        let v = self.0.get_or_nil(k);
        if v.is_nil() {
            VarArray::new()
        } else {
            v.to::<VarArray>()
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

/// The Sim a call is working on. Made at the top of every #[func] from the `sim` argument
/// (`let cx = Ctx::new(sim);`); never kept after the call returns (the Sim owns the native objects:
/// a reference kept here would be a cycle, and the Sim would never be freed).
pub struct Ctx {
    pub sim: Gd<RefCounted>,
    ents: std::cell::OnceCell<VarDictionary>,
    players: std::cell::OnceCell<VarArray>,
    data: std::cell::OnceCell<VarDictionary>,
    tick: std::cell::Cell<i64>,
    n: std::cell::Cell<i64>,
}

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
            data: Default::default(),
            tick: std::cell::Cell::new(i64::MIN),
            n: std::cell::Cell::new(i64::MIN),
        }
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
        Ent::from_variant(&self.ents().get_or_nil(&id.to_variant()))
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
    /// `players[slot]`
    #[inline]
    pub fn player(&self, slot: i64) -> Ent {
        Ent(self.players().at(slot as usize).to::<VarDictionary>())
    }
    /// The game's data files (`D`): D["units"], D["buildings"], D["resources"], D["game"].
    #[inline]
    pub fn data(&self) -> &VarDictionary {
        self.data.get_or_init(|| self.get_dict(sn!("D")))
    }
}
