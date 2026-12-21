//! scripts/sim/sim_space.gd in Rust. Class: BdSpace (GDScript: `_n_space`, null when not loaded or switched off).
//! Nothing ported yet. Pattern (native/README.md):
//!
//! use crate::store::*;
//! use crate::{core, key, sn};
//! use godot::prelude::*;
//!
//! #[derive(GodotClass)]
//! #[class(base=RefCounted, init)]
//! pub struct BdSpace { base: Base<RefCounted> }
//!
//! #[godot_api]
//! impl BdSpace {
//!     #[func]
//!     fn some_function(&self, sim: Gd<RefCounted>, e: VarDictionary) -> bool {
//!         let mut cx = Ctx::new(sim);
//!         some_function(&mut cx, &mut Ent(e))
//!     }
//! }
//!
//! pub fn some_function(cx: &mut Ctx, e: &mut Ent) -> bool { ... }
