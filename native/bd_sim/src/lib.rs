//! Bronze Dawn's simulation in Rust (godot-rust / gdext). See native/README.md.
//!
//! One file per system, one owner per file. A system file defines its own Godot class (BdEconomy,
//! BdMove, ...), which registers itself: nothing here needs editing to add a ported function.
use godot::prelude::*;

/// Goes up when the GDScript <-> Rust boundary changes shape (scripts/sim/sim_base.gd NAT_ABI must match).
pub const ABI: i64 = 1;

pub mod store;
pub mod core;

// The systems (scripts/sim/sim_<name>.gd -> src/<name>.rs). An empty file = nothing ported yet.
pub mod buildings;
pub mod combat;
pub mod commands;
pub mod economy;
pub mod movement;
pub mod seasons;
pub mod space;
pub mod spawn;

struct BdSimExtension;

#[gdextension]
unsafe impl ExtensionLibrary for BdSimExtension {}
