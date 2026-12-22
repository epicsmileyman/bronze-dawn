//! Bronze Dawn's simulation in Rust (godot-rust / gdext). See native/README.md.
//!
//! One file per system, which defines its own Godot class (BdEconomy, BdMove, ...); the class registers itself.
use godot::prelude::*;

/// Goes up when the GDScript <-> Rust boundary changes shape (scripts/sim/sim_base.gd NAT_ABI must match).
pub const ABI: i64 = 1;

/// "bdsrc:<hash of the crate's sources>", put in by tools/native_build.sh: the script looks for it in the
/// built file, so a library built from another clone's sources can't be taken for this one's.
pub const SRC_STAMP: &str = match option_env!("BD_SRC_STAMP") {
    Some(s) => s,
    None => "bdsrc:unknown",
};

mod store;
mod core;
mod step;
mod slots;
/// The copy for drawing (multi-core).
mod copy;
/// The view's loops (scripts/game/game_units.gd): not a system of the simulation.
mod draw;
mod view;

// The systems (scripts/sim/sim_<name>.gd -> src/<name>.rs).
mod buildings;
mod combat;
mod commands;
mod economy;
mod movement;
mod routes;
mod seasons;
mod space;
mod spawn;

struct BdSimExtension;

#[gdextension]
unsafe impl ExtensionLibrary for BdSimExtension {}
