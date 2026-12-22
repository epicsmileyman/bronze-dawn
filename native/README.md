# Bronze Dawn's simulation in Rust

The rules of the game (scripts/sim/, one GDScript class `Sim` in a chain of files) run in Rust, system by
system, as a GDExtension made with godot-rust (gdext). Drawing, UI, networking and the computer players
stay GDScript. The GDScript sim stays in the game as the fallback: a PC where the library doesn't load plays
on it, and both must give EXACTLY the same game (multiplayer compares checksums between PCs, and a PC on
the library must stay in step with one that is not).

    native/bd_sim/            the crate (one dependency: godot = 0.5.6, api-4-7, experimental-threads)
      src/lib.rs              entry point + the list of modules
      src/store.rs            THE DATA BOUNDARY: Ent (an entity), Ctx (the Sim), key!() / sn!()
      src/core.rs             sim_base.gd's helpers (dist_to, stat, isqrt, rand...) + class BdCore
      src/economy.rs          sim_economy.gd   -> class BdEconomy
      src/movement.rs         sim_move.gd      -> class BdMove
      src/routes.rs           Godot's AStarGrid2D.get_id_path, tile for tile, for movement.rs
      src/space.rs            sim_space.gd     -> class BdSpace
      src/combat.rs           sim_combat.gd    -> class BdCombat
      src/buildings.rs        sim_buildings.gd -> class BdBuildings
      src/spawn.rs seasons.rs commands.rs      -> BdSpawn, BdSeasons, BdCommands
      src/step.rs             the step's own loop over units and buildings (BdCore.step_units)
      src/slots.rs            BD_NATIVE_SLOTS: where units' hot fields are (on trial, see the end)
      src/copy.rs             the copy of the game for drawing (sim.gd snapshot(), multi-core)
      src/draw.rs             NOT the sim: the view's loops (game_units.gd) -> class BdDraw (see "Drawing" below)
      src/view.rs             the same for fog, the corner map, the top bar, bars over buildings -> class BdView
    native/bd_sim.gdextension where Godot finds the library: native/bin/libbd_sim.so, native/bin/bd_sim.dll
    native/bin/               the built libraries (not in git: tools/native_build.sh makes them)
    native/spec/<system>.md   what each port must reproduce
    tools/native_build.sh     builds the .so (and with `windows`, the .dll) into native/bin/

## Build

    flock /tmp/godot_a.lock tools/native_build.sh            # Linux .so (first build in a clone ~1-2 min, then ~20 s)
    flock /tmp/godot_a.lock tools/native_build.sh windows    # + native/bin/bd_sim.dll (x86_64-pc-windows-gnu, mingw-w64)

It builds in `native/target`, this clone's own folder, and does NOT use `CARGO_TARGET_DIR`: clones sharing a
target folder take each other's `libbd_sim.so` (cargo calls it "Fresh"), and the game then runs on a library
made from other sources, or quietly on none. The script puts a fingerprint of the crate's sources into the
library (`bdsrc:<hash>`, `BdCore.src_stamp()`), looks for it in the built file before copying it to
native/bin, prints it, and skips cargo altogether when native/bin already holds a library with it.

The script also adds `res://native/bd_sim.gdextension` to `.godot/extension_list.cfg` (Godot only loads the
extensions listed there; the editor writes that file, a test clone has none). Godot prints
`Initialize godot-rust (API v4.7..., runtime v4.8...)` when the library loaded. gdext has no api-4-8 yet;
an extension built for 4.7 loads in 4.8 (`compatibility_minimum = 4.7`).

## Switching native on and off

`sim_base.gd` `_nat_load()` (called first thing by `Sim._init`) makes one native object per system that
(a) exists in the loaded library and (b) is wanted, and keeps it in `_n_<system>`:

    _n_core _n_space _n_spawn _n_movement _n_commands _n_seasons _n_combat _n_economy _n_buildings

They are `null` when the library is missing, was built for another boundary (`NAT_ABI` != the library's
`ABI`), or switched off. What is wanted:

    BD_NATIVE unset or "all"        every system but those in NAT_DEFAULT_OFF (buildings)   (what players get)
    BD_NATIVE=off                   none: all GDScript
    BD_NATIVE=economy,movement      only these (to find which system differs when a checksum does)
    Sim.nat_want = "off" / "all" / "economy"    the same from a script, for the Sims made after it (tests)

    BD_NATIVE=all!                  every system in NAT_SYSTEMS, and it is an error if one is missing

    BD_NATIVE_LOOP=0                not the step's own loop over the units (src/step.rs; needs core; on by default).
                                    From a script: Sim.nat_loop_want = "0".

`sim.nat_on` lists what a Sim runs native ("loop" among them when the loop is). A system asked for BY NAME (or with `all!`) that the library
doesn't have, or no library at all, is never a quiet fallback: `FAIL: BD_NATIVE asks for ...` on stderr,
`Sim.nat_missing` is filled, and step_ref / native_cmp fail. (Unset or plain `all` is what players have:
there a missing library just means the GDScript sim.) step_ref prints `step_ref <scene>: native [...]`.

## How a system plugs in

1. In `src/<system>.rs`, the system's class and its functions. Every `#[func]` takes `&self` (never
   `&mut self`: calls come from the sim's own thread and from route workers, at the same time) and the Sim as
   its first argument. The real work is in a plain `pub fn` beside it, so that other modules
   can call it without going through Godot:

        use crate::store::*;
        use crate::{core, key, sn};
        use godot::prelude::*;

        #[derive(GodotClass)]
        #[class(base=RefCounted, init)]
        pub struct BdEconomy { base: Base<RefCounted> }

        #[godot_api]
        impl BdEconomy {
            #[func]
            fn do_return(&self, sim: Gd<RefCounted>, e: VarDictionary) {
                do_return(&mut Ctx::new(sim), &mut Ent(e));
            }
        }

        pub fn do_return(cx: &mut Ctx, e: &mut Ent) {
            if e.int(key!("carry_n")) <= 0 { ... }
            let tick = cx.tick();
            if (tick + e.id()) % 20 == 0 { ... }
            let d = core::dist_to(cx, e, &drop);                       // base helpers: direct
            cx.call(sn!("_move_near"), &[e.var(), drop.var()]);        // another system: through the Sim
        }

2. In the GDScript file, ONE line at the top of each ported function (nothing else changes; the GDScript
   body stays as the fallback and the reference):

        func _do_return(e: Dictionary) -> void:
        	if _n_economy != null: return _n_economy.do_return(self, e)
        	...

   Never write a native class's name (`BdEconomy`) in a script: on a PC without the library the script would
   not load. `_n_*` are untyped on purpose.

3. Calling another system's function: `cx.call(sn!("name"), &[args])`. It goes to the Sim's GDScript function,
   whose first line sends it on to Rust if that system is native. Slower than a direct call (~1 us), always
   right. In hot code: directly, behind `cx.on(NAT_...)` (as step.rs does). `core::*` and your own file: direct.

4. Port whole functions, hottest first, and their private helpers with them. A function is either ported
   whole or not at all: no half-native paths with a "not handled, do it in GDScript" return.

## The data boundary (store.rs)

The state stays where it is. Entities are Godot Dictionaries in `sim.ents` (id -> entity),
players are Dictionaries in `sim.players`, everything else is a variable of the Sim. The UI, the drawing copy
(`snapshot`), the checksum, replays, the computer players and everything not ported read those, so they
are the truth. Rust reads and writes the same objects:

* `Ent` wraps one Dictionary (an entity, a player, a definition). `e.int(key!("x"))`, `e.int_or(key!("gw"), 0)`
  (= `int(e.get("gw", 0))`), `e.set_int`, `e.add_int`, `e.flag(key!("waiting"))` (= `e.get("waiting", false)`),
  `e.is(key!("st"), key!("gather"))`, `e.has`, `e.erase`, `e.dict(key!("stats"))`, `e.arr(key!("path"))`,
  `e.float_or`, `e.get` / `e.set` for anything else (Variants: Vector2i, arrays...). Shortcuts: `e.id()`,
  `e.owner()`, `e.x()`, `e.y()`, `e.is_unit()`, `e.is_building()`, `e.is_resource()`.
* `key!("name")` is a dictionary key or a string value (a Godot String made once per thread; GDScript's
  `e["x"]` uses Strings too, and a key Rust adds must be the same type). `sn!("name")` is a Sim variable or
  function name.
* `Ctx` is the Sim for the length of one call: `cx.tick()`, `cx.n()`, `cx.ent(id)` / `cx.ent_v(&variant_id)`
  (None = gone, as `ents.get(id) == null`), `cx.player(slot)`, `cx.data()` (= `D`), `cx.get(sn!("claims"))` /
  `cx.get_dict` / `cx.get_arr` / `cx.get_int` / `cx.set` for any other variable, `cx.call`. Never keep a Ctx,
  the Sim or an entity in a Rust static or in the class: the Sim owns the native objects (a cycle would leak
  every game), and two Sims live at once (the game and its copy for drawing; tests run two games).
* Dictionaries and Arrays are references: what Rust changes, GDScript sees. Packed arrays (`occ`, `terrain`,
  `flood_mask`) are copy-on-write: read them from `cx.get`, change them only through the GDScript function
  that owns them (`_occupy`) until that function is ported with a `cx.set` of the whole array.
* Arrays: `e.arr(k)` is for untyped arrays; a typed one (`e["path"]` is an `Array[Vector2i]` after set_path)
  is read with `e.any_arr(k)` (len, at, iter, find, pop...), `route_peek(&e, pi)` reads a route in place;
  `ints(&arr)` / `ints_any(&arr)` copy a list of ids.
* Setters take `&self` (an entity is a reference, as in GDScript): `e.set_int(key!("timer"), 0)`.
* `e.int(k)` and `e.is(k, s)` are for fields that are always there (GDScript's `e["x"]`); for one that may
  be absent use `int_or` / `flag` / `has` / `e.get(k) == *key!("...")`.
* The route grids (AStarGrid2D) stay Godot's, but native code finds its ways with `cx.routes()` (routes.rs), which
  keeps a copy of their solid tiles: whoever calls `set_point_solid` on one must tell it (`solid_set`, or
  `_pf_drop()` after a wholesale change). BD_ROUTE_CHECK=1 compares every route with Godot's as the game runs.

What it costs (measured on this box, tests/perf/native_bench; GDScript reads a field in ~35 ns):

    a number read / written in an entity (e.int, e.set_int, e.has)      6-22 ns   (store.rs goes straight to
                                                                                  Godot's C interface)
    e.is(k, "gather")                                                   ~19 ns
    e.get(k) of a string / array (a Variant is copied)                  ~50 ns
    cx.ent(id), e.dict(k), core::udef/bdef (a Dictionary handle)        80-130 ns
    cx.get(sn!("tick")) (any Sim variable; tick/N/ents/players/D are kept for the call)   ~65 ns
    core::stat ~220 ns, core::dist_to ~250 ns (GDScript: 630, 1250)
    GDScript -> Rust call: ~200 ns + ~150 ns for the `sim` argument + ~45 ns per Dictionary argument
    cx.call back into GDScript: ~1 us

So: a small helper called across the boundary gains nothing (dist_to: 1.1 us native from GDScript against
1.25 us in GDScript) and is NOT switched; a whole per-unit function (GDScript: 3-7 us) run in Rust in one
call gains 2-3x; a loop over everything (checksum(): 1.2 ms -> 0.43 ms on 1,263 things) nearly 3x. Port
at the level of `_do_gather(e)`, `step_move(e)`, `_build_grid()`, never one-liners.

### Rules that keep the game identical

* Integers: GDScript `int` is i64. `/` and `%` on ints truncate toward zero in both languages. Use
  `wrapping_*` where GDScript relies on overflow (`rand`). `isqrt` is `core::isqrt` (float sqrt, truncated),
  never an integer square root of your own.
* Floats (stats, rates): f64 in both; keep the SAME order of operations (a*b*c is (a*b)*c). `round()` is
  `f64::round` (halves away from zero), `int(x)` is `x as i64`. `core::round_int(v)` = `int(round(v))`.
* Dictionary order is game state: keys are kept in the order they were first written, and the checksum,
  snapshots and `for k in dict` walk that order. Write new keys in the same order as the GDScript does, erase
  where it erases, and build shared dictionaries (`claims`, `_grid`...) by the same inserts in the same order.
* `e["tgt"]` and such can hold an int in one place and be compared as Variants in another: read them the way
  the GDScript does (`e.get` + `==`, or `int_or`), don't tidy.
* Random numbers only through `core::rand(cx, n)`; every draw the GDScript makes, in the same order.
* Iterate what the GDScript iterates, in its order (`active`, `buildings_of(slot)`, `dict.keys()`), and break
  ties the same way (`<` vs `<=`).
* Side lists other code reads (`_pf_want`, `_moved`, `shots`, events) get the same appends in the same order.

## Drawing (src/draw.rs, class BdDraw)

The filling of the units' meshes (game_units.gd `_gu_build` on the main thread, `_gu_work` on a worker with
view_threads, and `_gu_btab`) is a loop over every unit round the view, once a game step. In Rust it is ONE call:
the table of `_gu_job_of` in, packed arrays out. It only reads the game; what it writes are the view's own tables
(facings, hp seen, flashes), at the very end. A kind of unit or target not in the tables yet: on the main thread
nothing is changed, the names come back, and it is called again. The view loads it itself (`_nat_draw_load`, in
`_n_draw`; its own `DRAW_ABI`); BD_NATIVE names it `draw` (`off`, or a list without it: the GDScript).

    FILL=20 CAP=1 ... res://tests/perf/render_stress.tscn     both on the same moment: 8.4-13.8 ms -> 1.9-2.8 ms
                                                              (8,048 units; 2,448: 3.2-5.3 -> 1.0-1.5; this box)
    tools/check.sh draw_native_qa                             both compared bit for bit, and on screen

Change `_gu_build` or `_gu_work` and draw.rs has to change with them: draw_native_qa fails until it does.

## Proving it

    tools/native_build.sh
    # the same games as the reference, native on (default) and off; PATH_THREADS 1 and 4
    flock /tmp/godot_a.lock env XDG_DATA_HOME=/tmp/<me>_ud PATH_THREADS=1 REF=/tmp/bd_lead/ref_master.txt \
        SCENES=battle,large,extreme $G --headless --path . res://tests/perf/step_ref.tscn      # REF MATCH (22 of 22)
    ... BD_NATIVE=off ...   and   ... BD_NATIVE=<mine> ...   (only your system native)
    # the same game twice in one run, native against GDScript, checksums compared every 10 steps; on a
    # difference it names the first entity and field that differ
    flock /tmp/godot_a.lock env SCENES=battle STEPS=300 $G --headless --path . res://tests/perf/native_cmp.tscn

step_ref prints `native: [...]` (the systems in use) so a run that silently fell back can't pass for a native one.

## Release (Windows)

`tools/build_release.sh` runs `tools/native_build.sh windows`, exports, and packs `bd_sim.dll` beside
`BronzeDawn.exe` (Godot's export copies the libraries a .gdextension names next to the exe; the script checks
it is there). If cargo or mingw is missing the release build stops (set `NATIVE=0` to make a GDScript-only
release on purpose).

## Where it stands

What was learnt (2-core box, extreme = 8,040 units at the population cap, step_ref):

* Porting functions one by one gains little, and loses where one is called per unit: every call pays the boundary
  (~0.4 us), a new Ctx and its `sim.get`s, and ~1 us for each call back into GDScript. The gain is in having no
  GDScript and no boundary between units: the step's loop in Rust (step.rs), ONE Ctx for the whole step, and quick
  lanes for what most units do on most ticks.
* 9/10 of route finding was searches for places that can't be reached (12-16 ms each: the whole map). routes.rs knows
  from the start which tiles are joined up, and finds the same routes as Godot (tests/suite/routes_qa): ~0.55 ms a
  step. Searching ahead on other cores costs more than it saves and is off with native movement (`_pf_k`); keeping
  finished routes for reuse would save under 0.2 ms a step.
* What is left is mostly Dictionary reads and writes with String keys (each hashes the key).

`BD_NATIVE_SLOTS=1` (or `Sim.nat_slots_want = "1"`; needs the loop; shows as "slots" in `nat_on`), src/slots.rs, is the
first cut at that: ON TRIAL, OFF by default. The library remembers the ADDRESS of each unit's 20 hot fields inside its
Dictionary; it is not a copy.

* Who owns a field: the Dictionary, always. Rust reads and writes the value GDScript sees, so there is no
  write-back and nothing to go stale (UI, drawing, AI, checksums, replays, desync reports: unchanged).
* What must hold: whoever takes an id out of `ents`, or erases a key listed in slots.rs `F`, calls
  `_slot_drop(id)` BEFORE it (done in kill, _do_garrison, _do_retire, _retype_unit). Forgetting it is a read of
  freed memory, not a wrong number. BD_SLOT_CHECK=1 compares the whole table with the game before and after each step.
* It relies on Godot's Dictionary giving each key an element that never moves (HashMap, checked in the source of
  the 4.8 release used here): look again at every Godot upgrade.
* It does not make units plain data: stepping them on several cores needs the state to live in Rust, with every
  GDScript reader of `e["x"]` served from there.

Measured, ms a step off -> on (4 alternated runs each): large (2,500 units) 11.7 -> 5.9 and 10.2 -> 6.1; extreme
18.7 -> 10.5 and 19.1 -> 14.8; render_stress CAP=1 (8,048) 33.9 -> 17.7. Not settled: with the switch OFF,
render_stress was ~8% slower than the library without slots.rs (34.0 against 31.6 ms, ranges overlap), while step_ref
was ~10-14% quicker.

Not ported or not switched on: `_update_building` (buildings.rs: proven, slower when called from GDScript; it would be
called from step.rs), ai.gd, sim_map.gd (once per game), sim_checks.gd.
