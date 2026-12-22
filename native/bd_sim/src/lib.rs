//! Bronze Dawn's simulation in Rust (godot-rust / gdext). See native/README.md.
//!
//! One file per system, one owner per file. A system file defines its own Godot class (BdEconomy,
//! BdMove, ...), which registers itself: nothing here needs editing to add a ported function.
use godot::prelude::*;

/// Goes up when the GDScript <-> Rust boundary changes shape (scripts/sim/sim_base.gd NAT_ABI must match).
pub const ABI: i64 = 1;

/// "bdsrc:<hash of the crate's sources>", put in by tools/native_build.sh: the script looks for it in the
/// built file, so a library built from another clone's sources can't be taken for this one's.
pub const SRC_STAMP: &str = match option_env!("BD_SRC_STAMP") {
    Some(s) => s,
    None => "bdsrc:unknown",
};

pub mod store;
pub mod core;
pub mod step;
pub mod slots;
/// The copy for drawing (multi-core).
pub mod copy;
/// The top bar's head count and the fog of war (scripts/ui/hud_top.gd, scripts/game/vision.gd).
pub mod view;
/// The view's loops (scripts/game/game_units.gd): not a system of the simulation.
pub mod draw;

// The systems (scripts/sim/sim_<name>.gd -> src/<name>.rs). An empty file = nothing ported yet.
pub mod buildings;
pub mod combat;
pub mod commands;
pub mod economy;
pub mod movement;
pub mod routes;
pub mod seasons;
pub mod space;
pub mod spawn;

struct BdSimExtension;

#[gdextension]
unsafe impl ExtensionLibrary for BdSimExtension {}
