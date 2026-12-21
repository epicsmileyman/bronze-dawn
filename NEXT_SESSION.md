# Where the overnight optimisation stopped (2026-12-21 ~07:15 Arizona)

Released build: v1.36 (commit cf7faa4, Godot 4.8) — on the desktop in Downloads\BronzeDawn-136, benchmarked:
Extreme (8 players, 8,048 units) 100% speed even single-core (step 42-45 ms; v1.35 was 60-80 ms at 53%).
Not pushed to GitHub (GitHub main is still v1.7 ca20682).

Master after v1.36: 08e258a merges the Rust (godot-rust gdext) sim base: native/ crate, loader with GDScript
fallback, build + release packaging. Not built or benchmarked yet.

Branches saved in this repo (all prove identical games, step_ref 22/22 vs /tmp/bd_lead/ref_master.txt):
- r2_rust: base + entity hashes in Rust (WIP may be on top). Next: entity storage owned by Rust + per-step loop
  in Rust — the only path to big gains.
- r2_gpu: combat.rs (25-30% faster per attack, switch ON), buildings.rs (slower, switch OFF).
- r2_stutter: movement.rs/space.rs (grid 17%, units_near 25-30%, free-spot 30-35% faster: ON;
  step_move/_move_near slower: OFF).
- r2_gather: economy.rs (whole step ~20 ms SLOWER through Godot Dictionaries: keep OFF until entities live in Rust).
- r2_engine: seasons.rs (+ maybe spawn/commands WIP).
Known base bugs: tools/native_build.sh PIPESTATUS hides failed cargo builds; Ent::arr panics on typed arrays
(use AnyArray); use one CARGO_TARGET_DIR per clone.

Open problems: multi-core frame stutters (65-135 ms frames; 21 ms drawing copy; gs:build 137 ms hitch when
the view turns) — needs a many-core box to reproduce. TURN=1 mode in render_stress (r2_gpu f3c19c1).
Logs: /tmp/lead_log.md. Rules files: /tmp/r2_common.md, /tmp/rust_team.md.
