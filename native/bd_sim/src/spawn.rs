//! scripts/sim/sim_spawn.gd in Rust. Class: BdSpawn (GDScript: `_n_spawn`, null when not loaded or switched off).
//! Nothing ported yet. Pattern (native/README.md):
//!
//! use crate::store::*;
//! use crate::{core, key, sn};
//! use godot::prelude::*;
//!
//! #[derive(GodotClass)]
//! #[class(base=RefCounted, init)]
//! pub struct BdSpawn { base: Base<RefCounted> }
//!
//! #[godot_api]
//! impl BdSpawn {
//!     #[func]
//!     fn some_function(&self, sim: Gd<RefCounted>, e: VarDictionary) -> bool {
//!         let mut cx = Ctx::new(sim);
//!         some_function(&mut cx, &mut Ent(e))
//!     }
//! }
//!
//! pub fn some_function(cx: &mut Ctx, e: &mut Ent) -> bool { ... }
