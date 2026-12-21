//! scripts/sim/sim_commands.gd in Rust. Class: BdCommands (GDScript: `_n_commands`, null when not loaded or switched off).
//! Spec: native/spec/commands.md. The whole file: apply_cmd (every order a player or computer player can
//! give) and its helpers. Orders are glue over every other system, so most lines here call the Sim
//! (`cx.call`): what moves to Rust is the reading of the order and the bookkeeping on the units.
//! An order arrives as the same Dictionary as before (from the network, a replay, a computer player) and
//! is read with the GDScript's own conversions (`int(c["x"])`, `str(c.get("b", ""))`, `c.get("q", false)`).
//! Where the GDScript would stop with an error on a missing field (`c["x"]`), this stops at the same point.
use crate::spawn;
use crate::store::*;
use crate::{core, key, sn};
use godot::prelude::*;

/// `D["game"]`
fn game(cx: &Ctx) -> Ent {
    Ent(cx.data().get_or_nil(key!("game")).to::<VarDictionary>())
}

const ARMS_RADIUS: i64 = 14;
const SEND_FEE: i64 = 10;
const SEND_MIN: i64 = 50;
const FREE_VILLAGER_MAX: i64 = 3;

fn emit(cx: &mut Ctx, slot: i64, msg: &str) {
    cx.call(sn!("emit_event"), &[slot.to_variant(), GString::from(msg).to_variant()]);
}

fn text(v: &Variant) -> String {
    v.stringify().to_string()
}

fn gs(s: &str) -> Variant {
    GString::from(s).to_variant()
}

fn new_list() -> Variant {
    VarArray::new().to_variant()
}

fn v2(x: i64, y: i64) -> Variant {
    Vector2i::new(x as i32, y as i32).to_variant()
}

/// GDScript's `int(v)` for what an order can hold. None: null (the GDScript stops with an error).
fn to_int(v: &Variant) -> Option<i64> {
    match v.get_type() {
        VariantType::NIL => None,
        VariantType::INT => Some(v.to::<i64>()),
        VariantType::FLOAT => Some(v.to::<f64>() as i64),
        VariantType::BOOL => Some(v.to::<bool>() as i64),
        VariantType::STRING | VariantType::STRING_NAME => {
            // (String.to_int: the digits, a leading minus)
            let s = text(v);
            let digits: String = s.chars().filter(|c| c.is_ascii_digit()).collect();
            let n = digits.parse::<i64>().unwrap_or(0);
            Some(if s.trim_start().starts_with('-') { -n } else { n })
        }
        _ => None,
    }
}

/// `int(c.get(k, dflt))`
fn int_or(c: &Ent, k: &Variant, dflt: i64) -> i64 {
    to_int(&c.get(k)).unwrap_or(dflt)
}

/// `str(c.get(k, ""))` as a String Variant (a key of the data files).
fn str_or_empty(c: &Ent, k: &Variant) -> Variant {
    let v = c.get(k);
    if v.is_nil() {
        key!("").clone()
    } else if v.get_type() == VariantType::STRING {
        v
    } else {
        gs(&text(&v))
    }
}

fn is_empty_str(v: &Variant) -> bool {
    *v == *key!("")
}

fn data(cx: &Ctx, what: &Variant) -> VarDictionary {
    cx.data().get_or_nil(what).to::<VarDictionary>()
}

/// `D[what].get(name)` as a definition, None when there is none of that name.
fn def_of(cx: &Ctx, what: &Variant, name: &Variant) -> Option<Ent> {
    Ent::from_variant(&data(cx, what).get_or_nil(name))
}

fn ent_or_empty(cx: &Ctx, id: i64) -> Variant {
    match cx.ent(id) {
        Some(e) => e.var(),
        None => VarDictionary::new().to_variant(),
    }
}

fn truthy(cx: &mut Ctx, f: &StringName, args: &[Variant]) -> bool {
    cx.call(f, args).booleanize()
}

fn can_afford(cx: &mut Ctx, slot: i64, cost: &Variant) -> bool {
    truthy(cx, sn!("can_afford"), &[slot.to_variant(), cost.clone()])
}

fn pay(cx: &mut Ctx, slot: i64, cost: &Variant) {
    cx.call(sn!("pay"), &[slot.to_variant(), cost.clone()]);
}

fn refund(cx: &mut Ctx, slot: i64, cost: &Variant) {
    cx.call(sn!("pay"), &[slot.to_variant(), cost.clone(), (-1i64).to_variant()]);
}

fn can_place(cx: &mut Ctx, slot: i64, bt: &Variant, x: i64, y: i64) -> bool {
    truthy(cx, sn!("can_place"), &[slot.to_variant(), bt.clone(), x.to_variant(), y.to_variant()])
}

fn copy_of(cost: &Variant) -> Variant {
    cost.to::<VarDictionary>().duplicate_shallow().to_variant()
}

/// `c.get("q", false) and u["st"] == "build" and _is_site(u, ent(u["tgt"]))`: shift-placed while already building.
fn queued_on_site(cx: &mut Ctx, q: bool, u: &Ent) -> bool {
    if !q || !u.is(key!("st"), key!("build")) {
        return false;
    }
    let t = match cx.ent_v(&u.get(key!("tgt"))) {
        Some(t) => t.var(),
        None => VarDictionary::new().to_variant(),
    };
    truthy(cx, sn!("_is_site"), &[u.var(), t])
}

fn builders_of(cx: &mut Ctx, us: &[Ent], bt: &Variant) -> Vec<Ent> {
    let mut out = Vec::new();
    for u in us {
        if truthy(cx, sn!("can_unit_build"), &[u.var(), bt.clone()]) {
            out.push(u.clone());
        }
    }
    out
}

fn ids_array(ids: &[i64]) -> VarArray {
    let mut a = VarArray::new();
    for id in ids {
        a.push(&id.to_variant());
    }
    a
}

/// One drag = one job: each builder starts at a different spot along it and works round it.
fn share_out(cx: &mut Ctx, builders: &mut [Ent], placed: &[i64], q: bool) {
    let nb = builders.len();
    for k in 0..nb {
        let start = k * placed.len() / nb;
        let mut mine: Vec<i64> = placed[start..].to_vec();
        mine.extend_from_slice(&placed[..start]);
        if queued_on_site(cx, q, &builders[k]) {
            builders[k].arr(key!("bq")).extend_array(&ids_array(&mine));
            continue;
        }
        let u = &mut builders[k];
        u.set(key!("st"), key!("build"));
        u.set_int(key!("tgt"), mine[0]);
        u.set(key!("bq"), &ids_array(&mine[1..]).to_variant());
        u.set(key!("path"), &new_list());
    }
}

/// `rule_allows(ud)`: units that only exist under a lobby rule.
pub fn rule_allows(cx: &Ctx, ud: &Ent) -> bool {
    let rule = str_or_empty(ud, key!("rule"));
    if is_empty_str(&rule) {
        return true;
    }
    if rule == *key!("slavery") {
        return cx.get(sn!("slavery_on")).booleanize();
    }
    false
}

/// `_own_units(slot, ids)`: the player's own units among these ids (not the drowning).
pub fn own_units(cx: &Ctx, slot: i64, ids: &Variant) -> Vec<Ent> {
    let mut out = Vec::new();
    if ids.get_type() != VariantType::ARRAY {
        return out;
    }
    for idv in ids.to::<AnyArray>().iter_shared() {
        let Some(id) = to_int(&idv) else { continue };
        if let Some(e) = cx.ent(id) {
            if e.is_unit() && e.owner() == slot && !e.is(key!("st"), key!("drown")) {
                out.push(e);
            }
        }
    }
    out
}

/// `_formation(dest, n)`: a walkable tile for each of n units, in rings round dest.
pub fn formation(cx: &mut Ctx, dest: (i64, i64), n: usize) -> Vec<(i64, i64)> {
    let mut out = Vec::new();
    let mut r: i64 = 0;
    while out.len() < n && r < 10 {
        for dy in -r..=r {
            for dx in -r..=r {
                if dx.abs().max(dy.abs()) != r {
                    continue;
                }
                let t = (dest.0 + dx, dest.1 + dy);
                if truthy(cx, sn!("walkable"), &[v2(t.0, t.1)]) && out.len() < n {
                    out.push(t);
                }
            }
        }
        r += 1;
    }
    while out.len() < n {
        out.push(dest);
    }
    out
}

/// `_count_units(slot, type)`: on the map, inside buildings, and in training.
pub fn count_units(cx: &Ctx, slot: i64, ty: &Variant) -> i64 {
    let ents = cx.ents();
    let mut n = 0;
    for idv in cx.get_arr(sn!("active")).iter_shared() {
        let e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if e.owner() != slot {
            continue;
        }
        if e.is_unit() && e.get(key!("type")) == *ty {
            n += 1;
        } else if e.is_building() {
            for uv in e.arr(key!("garrison")).iter_shared() {
                if Ent(uv.to::<VarDictionary>()).get(key!("type")) == *ty {
                    n += 1;
                }
            }
            for qv in e.arr(key!("queue")).iter_shared() {
                let q = Ent(qv.to::<VarDictionary>());
                if q.is(key!("k"), key!("u")) && q.get(key!("id")) == *ty {
                    n += 1;
                }
            }
        }
    }
    n
}

/// `tech_buildings(tech)`: the building types that research this upgrade.
pub fn tech_buildings(cx: &Ctx, tech: &Variant) -> VarArray {
    let mut out = VarArray::new();
    for (bt, d) in data(cx, key!("buildings")).iter_shared() {
        if Ent(d.to::<VarDictionary>()).arr(key!("researches")).contains(tech) {
            out.push(&bt);
        }
    }
    out
}

fn knows(cx: &Ctx, slot: i64, tech: &Variant) -> bool {
    cx.player(slot).dict(key!("techs")).map(|t| t.has(tech)).unwrap_or(false)
}

fn has_reqs(cx: &mut Ctx, slot: i64, d: &Ent) -> bool {
    let r = d.get(key!("requires"));
    let r = if r.is_nil() { new_list() } else { r };
    truthy(cx, sn!("has_reqs"), &[slot.to_variant(), r])
}

fn cost_of(d: &Ent) -> Variant {
    let c = d.get(key!("cost"));
    if c.is_nil() {
        VarDictionary::new().to_variant()
    } else {
        c
    }
}

/// `_research_anywhere(slot, tech)`: an upgrade no building researches, bought from the Upgrades window.
pub fn research_anywhere(cx: &mut Ctx, slot: i64, tech: &Variant) {
    let Some(td) = def_of(cx, key!("techs"), tech) else { return };
    if knows(cx, slot, tech) || !has_reqs(cx, slot, &td) {
        return;
    }
    if !truthy(cx, sn!("tech_allowed"), &[slot.to_variant(), tech.clone()]) {
        return;
    }
    let cost = cost_of(&td);
    if !can_afford(cx, slot, &cost) {
        return;
    }
    pay(cx, slot, &cost);
    cx.call(sn!("_learn"), &[slot.to_variant(), tech.clone(), cost]);
}

/// `_tech_queued(slot, tech)`
pub fn tech_queued(cx: &Ctx, slot: i64, tech: &Variant) -> bool {
    let ents = cx.ents();
    for idv in spawn::buildings_of(cx, slot).iter_shared() {
        for qv in Ent(ents.get_or_nil(&idv).to::<VarDictionary>()).arr(key!("queue")).iter_shared() {
            let q = Ent(qv.to::<VarDictionary>());
            if q.is(key!("k"), key!("t")) && q.get(key!("id")) == *tech {
                return true;
            }
        }
    }
    false
}

/// `_queue_need(b, q)`: how many ticks the first item in a building's queue takes.
pub fn queue_need(cx: &Ctx, b: &Ent, q: &Ent) -> i64 {
    let k = str_or_empty(q, key!("k"));
    if k == *key!("u") {
        let ukey = gs(&format!("unit:{}", text(&q.get(key!("id")))));
        let t = cx.player(b.owner()).dict_or_empty(key!("cache")).dict_or_empty(&ukey).float_or(key!("train_time"), 10.0);
        return core::round_int(t * TPS as f64).max(1);
    }
    if k == *key!("g") {
        let t = core::bdef(cx, b).dict_or_empty(key!("upgrade")).float_or(key!("time"), 10.0);
        return core::round_int(t * TPS as f64).max(1);
    }
    if k == *key!("p") {
        let pd = core::bdef(cx, b).dict_or_empty(key!("produces")).dict_or_empty(&gs(&text(&q.get(key!("id")))));
        let t = pd.float_or(key!("time"), 6.0);
        return core::round_int(t * TPS as f64 * 100.0 / core::stat(cx, b, key!("work_rate"), 100.0).max(1.0)).max(1);
    }
    1
}

fn own_building(cx: &Ctx, slot: i64, id: i64) -> Option<Ent> {
    cx.ent(id).filter(|b| b.is_building() && b.owner() == slot)
}

/// Every unit of the player in `active` (to_arms / back_to_work with {all: true}).
fn all_units(cx: &Ctx, slot: i64) -> Vec<Ent> {
    let ents = cx.ents();
    let mut who = Vec::new();
    for idv in cx.get_arr(sn!("active")).iter_shared() {
        let e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if e.is_unit() && e.owner() == slot {
            who.push(e);
        }
    }
    who
}

/// `apply_cmd(peer, c)`
pub fn apply_cmd(cx: &mut Ctx, peer: i64, c: &Ent) {
    let ps = cx.get_dict(sn!("peer_slot")).get_or_nil(&peer.to_variant());
    if ps.is_nil() {
        return;
    }
    let slot = ps.to::<i64>();
    if !cx.player(slot).flag(key!("alive")) {
        return;
    }
    let t = text(&str_or_empty(c, key!("t")));
    let t = t.as_str();
    let ids_v = { let v = c.get(key!("ids")); if v.is_nil() { new_list() } else { v } };
    let mut us = own_units(cx, slot, &ids_v);
    let q = c.flag(key!("q"));
    // any new order (except queueing another building) forgets the villager's build list
    if matches!(t, "move" | "stop" | "gather" | "attack" | "work") || (t == "build" && !q) {
        for u in us.iter_mut() {
            u.set(key!("bq"), &new_list());
        }
    }
    // any order you give yourself replaces a call to arms (they won't wander back to the old job)
    if matches!(t, "move" | "stop" | "gather" | "attack" | "work" | "build" | "wall" | "garrison") {
        for u in us.iter_mut() {
            u.set(key!("prev"), &VarDictionary::new().to_variant());
        }
    }
    match t {
        "move" => {
            let (Some(x), Some(y)) = (to_int(&c.get(key!("x"))), to_int(&c.get(key!("y")))) else { return };
            let spots = formation(cx, (x, y), us.len());
            for (i, u) in us.iter_mut().enumerate() {
                u.set(key!("st"), key!("move"));
                u.set_int(key!("tgt"), 0);
                let spot = v2(spots[i].0, spots[i].1);
                cx.call(sn!("set_path"), &[u.var(), spot.clone()]);
                if text(&str_or_empty(u, key!("stance"))) == "guard" {
                    u.set(key!("gpt"), &spot); // guarding: wherever they're sent is the spot they guard
                }
            }
        }
        "stance" => {
            let st = str_or_empty(c, key!("s"));
            let sts = text(&st);
            if !matches!(sts.as_str(), "" | "guard" | "aggressive") {
                return;
            }
            for u in us.iter_mut() {
                if !core::is_military(cx, u) || core::udef(cx, u).flag(key!("can_build")) {
                    continue;
                }
                u.set(key!("stance"), &st);
                if sts == "guard" {
                    let path = u.get(key!("path")).to::<AnyArray>();
                    let gpt = if !u.is(key!("st"), key!("move")) || path.is_empty() {
                        let tl = core::tile_of(u);
                        v2(tl.0, tl.1)
                    } else {
                        path.at(path.len() - 1)
                    };
                    u.set(key!("gpt"), &gpt);
                }
            }
        }
        "stop" => {
            for u in us.iter_mut() {
                u.set(key!("st"), key!("idle"));
                u.set(key!("path"), &new_list());
            }
        }
        "attack" => {
            us.retain(|u| !u.flag(key!("slave"))); // (slaves can't fight)
            let Some(id) = to_int(&c.get(key!("tgt"))) else { return };
            let Some(tg) = cx.ent(id) else { return };
            if !truthy(cx, sn!("is_enemy"), &[slot.to_variant(), tg.get(key!("owner"))]) {
                return;
            }
            for u in us.iter_mut() {
                u.set(key!("st"), key!("attack"));
                u.set(key!("tgt"), &tg.get(key!("id")));
                u.set(key!("path"), &new_list());
            }
        }
        "gather" => {
            let Some(id) = to_int(&c.get(key!("tgt"))) else { return };
            let Some(tg) = cx.ent(id) else { return };
            if tg.is_resource() && core::rdef(cx, &tg).flag(key!("obstacle")) {
                return;
            }
            for u in us.iter_mut() {
                if core::udef(cx, u).float_or(key!("carry"), 0.0) > 0.0 {
                    u.set(key!("st"), key!("gather"));
                    u.set(key!("tgt"), &tg.get(key!("id")));
                    // what they were sent for (if it runs out before they get any)
                    let gt = if tg.is_resource() || core::bdef(cx, &tg).has(key!("resource")) {
                        cx.call(sn!("_rtype"), &[tg.var()])
                    } else {
                        key!("").clone()
                    };
                    u.set(key!("gather_t"), &gt);
                    u.set(key!("path"), &new_list());
                    u.set_int(key!("timer"), 0);
                    u.erase(key!("field"));
                    u.erase(key!("wx"));
                }
            }
        }
        "work" => {
            let Some(id) = to_int(&c.get(key!("tgt"))) else { return };
            let Some(tg) = own_building(cx, slot, id) else { return };
            let bd = core::bdef(cx, &tg);
            let tgid = tg.get(key!("id"));
            // a finished workshop (the kiln): villagers go and work it, as many as it has room for
            if tg.flag(key!("done")) && bd.has(key!("crafts")) {
                let mut busy = 0;
                for wid in Ent(cx.get_dict(sn!("claims"))).arr(&tgid).iter_shared() {
                    if !us.iter().any(|u| u.get(key!("id")) == wid) {
                        busy += 1;
                    }
                }
                let mut room = bd.int_or(key!("max_workers"), 1) - busy;
                for u in us.iter_mut() {
                    if room <= 0 || core::udef(cx, u).int_or(key!("carry"), 0) <= 0 {
                        continue;
                    }
                    u.set(key!("st"), key!("craft"));
                    u.set(key!("tgt"), &tgid);
                    u.set(key!("bq"), &new_list());
                    u.set(key!("path"), &new_list());
                    room -= 1;
                }
                return;
            }
            for u in us.iter_mut() {
                if core::udef(cx, u).flag(key!("can_build")) {
                    u.set(key!("st"), key!("build"));
                    u.set(key!("tgt"), &tgid);
                    u.set(key!("bq"), &new_list()); // (the rest of its wall, if it's part of one: see _next_in_job)
                    u.set(key!("path"), &new_list());
                }
            }
        }
        "build" => {
            let bt = str_or_empty(c, key!("b"));
            let Some(bd) = def_of(cx, key!("buildings"), &bt) else { return };
            if bd.has(key!("ruin")) || bd.flag(key!("hidden")) {
                return; // (ruins and stone houses are never built from scratch)
            }
            let mut builders = builders_of(cx, &us, &bt);
            if builders.is_empty() {
                return;
            }
            let cost = cx.call(sn!("build_cost"), &[slot.to_variant(), bt.clone()]);
            let (Some(x), Some(y)) = (to_int(&c.get(key!("x"))), to_int(&c.get(key!("y")))) else { return };
            if !can_place(cx, slot, &bt, x, y) || !can_afford(cx, slot, &cost) {
                return;
            }
            let r = int_or(c, key!("r"), 0);
            // a gate: two tiles, worked out before anything is pulled down
            let mut gt = VarArray::new();
            if bd.int_or(key!("span"), 1) > 1 {
                let gr = r & 1;
                let args = [slot.to_variant(), bt.clone(), x.to_variant(), y.to_variant()];
                gt = cx.call(sn!("gate_tiles"), &[args[0].clone(), args[1].clone(), args[2].clone(), args[3].clone(), gr.to_variant()]).to::<VarArray>();
                if gt.len() < 2 {
                    gt = cx.call(sn!("gate_tiles"), &[args[0].clone(), args[1].clone(), args[2].clone(), args[3].clone(), (1 - gr).to_variant()]).to::<VarArray>();
                }
            }
            pay(cx, slot, &cost);
            if bd.flag(key!("on_wall")) {
                let old = cx.call(sn!("wall_piece_at"), &[slot.to_variant(), x.to_variant(), y.to_variant()]).to::<VarDictionary>();
                if !old.is_empty() {
                    spawn::kill(cx, &Ent(old));
                }
            }
            let b = if gt.len() == 2 { spawn::spawn_gate(cx, slot, &bt, &gt, false) } else { spawn::spawn_building(cx, slot, &bt, x, y, false) };
            let Some(mut b) = b else {
                // (it could not stand there after all: the GDScript stops with an error at the first builder,
                // one not adding it to a list having been told to build first)
                if !queued_on_site(cx, q, &builders[0]) {
                    builders[0].set(key!("st"), key!("build"));
                }
                return;
            };
            b.set(key!("paid"), &copy_of(&cost)); // (half comes back if it's demolished)
            // which way it faces (0-3, a quarter turn each), chosen with R while placing; only the picture
            if r & 3 != 0 && gt.len() < 2 && !bd.flag(key!("line")) && !bd.has(key!("connect_sprites")) {
                b.set_int(key!("rot"), r & 3);
            }
            let bid = b.get(key!("id"));
            for u in builders.iter_mut() {
                // shift-placed while already building: add it to the list, build it next
                if queued_on_site(cx, q, u) {
                    u.arr(key!("bq")).push(&bid);
                    continue;
                }
                u.set(key!("st"), key!("build"));
                u.set(key!("tgt"), &bid);
                u.set(key!("path"), &new_list());
            }
        }
        "build_many" => {
            // a row of buildings dragged out in one go: each spot placed and paid for if it can be, all one job
            let bt = str_or_empty(c, key!("b"));
            let Some(bd) = def_of(cx, key!("buildings"), &bt) else { return };
            if !bd.flag(key!("drag_row")) {
                return;
            }
            let mut builders = builders_of(cx, &us, &bt);
            let spots = c.arr(key!("spots"));
            if builders.is_empty() || spots.is_empty() || spots.len() > 40 {
                return;
            }
            let r = int_or(c, key!("r"), 0);
            let mut placed: Vec<i64> = Vec::new();
            for spv in spots.iter_shared() {
                if spv.get_type() != VariantType::ARRAY {
                    continue;
                }
                let sp = spv.to::<AnyArray>();
                if sp.len() < 2 {
                    continue;
                }
                let cost = cx.call(sn!("build_cost"), &[slot.to_variant(), bt.clone()]);
                let (Some(x), Some(y)) = (to_int(&sp.at(0)), to_int(&sp.at(1))) else { return };
                if !can_place(cx, slot, &bt, x, y) || !can_afford(cx, slot, &cost) {
                    continue;
                }
                pay(cx, slot, &cost);
                let Some(mut b) = spawn::spawn_building(cx, slot, &bt, x, y, false) else {
                    refund(cx, slot, &cost);
                    continue;
                };
                b.set(key!("paid"), &copy_of(&cost));
                if r & 3 != 0 {
                    b.set_int(key!("rot"), r & 3);
                }
                placed.push(b.id());
            }
            if placed.is_empty() {
                return;
            }
            for id in &placed {
                cx.ent(*id).expect("just placed").set_int(key!("job"), placed[0]);
            }
            share_out(cx, &mut builders, &placed, q);
        }
        "to_arms" | "back_to_work" => {
            let who = if c.flag(key!("all")) { all_units(cx, slot) } else { us };
            if t == "back_to_work" {
                for u in who.iter() {
                    if !u.dict_or_empty(key!("prev")).is_empty() {
                        cx.call(sn!("_back_to_work"), &[u.var()]);
                    }
                }
                return;
            }
            // call to arms: villagers drop what they're doing and fight the nearest enemies, then go back to work
            let mut called = 0;
            for u in who.iter() {
                let mut u = u.clone();
                let ud = core::udef(cx, &u);
                if !ud.arr(key!("tags")).contains(key!("civilian")) || ud.int_or(key!("carry"), 0) <= 0 || u.flag(key!("slave")) {
                    continue;
                }
                let foe = cx.call(sn!("_find_enemy"), &[u.var(), (ARMS_RADIUS * M).to_variant(), true.to_variant()]).to::<VarDictionary>();
                if foe.is_empty() {
                    continue;
                }
                if !u.is(key!("st"), key!("attack")) || u.dict_or_empty(key!("prev")).is_empty() {
                    let mut prev = VarDictionary::new();
                    prev.set(key!("st"), &u.get(key!("st")));
                    prev.set(key!("tgt"), &u.get(key!("tgt")));
                    prev.set(key!("bq"), &u.arr(key!("bq")).duplicate_shallow().to_variant());
                    u.set(key!("prev"), &prev.to_variant());
                }
                u.set(key!("st"), key!("attack"));
                u.set(key!("tgt"), &foe.get_or_nil(key!("id")));
                u.set(key!("path"), &new_list());
                called += 1;
            }
            if called > 0 {
                emit(cx, slot, &format!("To arms! {} villager{} fighting.", called, if called == 1 { "" } else { "s" }));
            } else {
                emit(cx, slot, "No enemies close to your villagers.");
            }
        }
        "garrison" => {
            // archers into a tower: {ids, tgt}
            let tw = ent_or_empty(cx, int_or(c, key!("tgt"), 0));
            if !truthy(cx, sn!("can_garrison"), &[slot.to_variant(), tw.clone()]) {
                return;
            }
            let twid = Ent(tw.to::<VarDictionary>()).get(key!("id"));
            for u in us.iter_mut() {
                if truthy(cx, sn!("unit_fits"), &[tw.clone(), u.var()]) {
                    u.set(key!("st"), key!("garrison"));
                    u.set(key!("tgt"), &twid);
                    u.set(key!("path"), &new_list());
                    u.set(key!("bq"), &new_list());
                }
            }
        }
        "ungarrison" => {
            // let one (u = its id) or everyone (no u) out of a tower
            let Some(tw) = own_building(cx, slot, int_or(c, key!("b"), 0)) else { return };
            cx.call(sn!("eject"), &[tw.var(), int_or(c, key!("u"), 0).to_variant()]);
        }
        "lock" => {
            // close (on = true) or open the gates of a gated bridge or a wall gate: {ids, on}.
            // A whole bridge (and both halves of a gate) open and close together.
            let on = { let v = c.get(key!("on")); if v.is_nil() { true } else { v.booleanize() } };
            let mut todo: Vec<Ent> = Vec::new();
            if ids_v.get_type() == VariantType::ARRAY {
                for bid in ids_v.to::<AnyArray>().iter_shared() {
                    let Some(id) = to_int(&bid) else { return };
                    if let Some(g) = own_building(cx, slot, id) {
                        if core::bdef(cx, &g).flag(key!("gate")) {
                            todo.push(g);
                        }
                    }
                }
            }
            let mut seen: Vec<i64> = Vec::new();
            while let Some(mut g) = todo.pop() {
                let gid = g.id();
                if seen.contains(&gid) {
                    continue;
                }
                seen.push(gid);
                g.set_bool(key!("locked"), on);
                let (gx, gy) = (g.int(key!("tx")), g.int(key!("ty")));
                cx.call(sn!("_occupy"), &[gx.to_variant(), gy.to_variant(), 1i64.to_variant(), gid.to_variant()]);
                if let Some(mate) = cx.ent(g.int_or(key!("pair"), 0)) {
                    todo.push(mate);
                }
                if core::bdef(cx, &g).flag(key!("bridge")) {
                    for o in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                        let (nx, ny) = (gx + o.0, gy + o.1);
                        if core::inb(cx, nx, ny) {
                            let occ = cx.get(sn!("occ")).to::<PackedInt32Array>();
                            let nid = occ.as_slice()[core::idx(cx, nx, ny) as usize] as i64;
                            if let Some(n) = cx.ent(nid) {
                                if n.is_building() && n.get(key!("type")) == g.get(key!("type")) && n.owner() == g.owner() {
                                    todo.push(n);
                                }
                            }
                        }
                    }
                }
            }
            if !seen.is_empty() {
                emit(cx, slot, &format!("Gates {}.", if on { "closed: nobody gets through" } else { "opened" }));
            }
        }
        "wall" => {
            // a whole line of wall pieces from one click to another: {b, pts: [[x, y], ...]}
            let bt = str_or_empty(c, key!("b"));
            let Some(bd) = def_of(cx, key!("buildings"), &bt) else { return };
            if !bd.flag(key!("line")) {
                return;
            }
            let mut builders = builders_of(cx, &us, &bt);
            let pts_v = c.arr(key!("pts"));
            if builders.is_empty() || pts_v.len() > 300 {
                return;
            }
            // (the points that are [x, y] lists; the others are skipped wherever the list is walked)
            let mut pts: Vec<(Variant, Variant)> = Vec::new();
            for pv in pts_v.iter_shared() {
                if pv.get_type() == VariantType::ARRAY {
                    let p = pv.to::<AnyArray>();
                    if p.len() >= 2 {
                        pts.push((p.at(0), p.at(1)));
                    }
                }
            }
            let is_bridge = bd.flag(key!("bridge"));
            let mut brot = 0;
            if is_bridge {
                // a bridge runs straight across, along x or along y, and is built from the builders' bank
                if pts.is_empty() {
                    return;
                }
                let (Some(x0), Some(y0)) = (to_int(&pts[0].0), to_int(&pts[0].1)) else { return };
                let last = &pts[pts.len() - 1];
                let (Some(x1), Some(y1)) = (to_int(&last.0), to_int(&last.1)) else { return };
                brot = if (x1 - x0).abs() >= (y1 - y0).abs() { 0 } else { 1 };
                let mut kept = Vec::new();
                for p in pts.into_iter() {
                    let Some(v) = to_int(if brot == 0 { &p.1 } else { &p.0 }) else { return };
                    if v == if brot == 0 { y0 } else { x0 } {
                        kept.push(p);
                    }
                }
                pts = kept;
                let (bx, by) = (builders[0].x(), builders[0].y());
                let (Some(ax0), Some(ay0)) = (to_int(&pts[0].0), to_int(&pts[0].1)) else { return };
                let l = &pts[pts.len() - 1];
                let (Some(ax1), Some(ay1)) = (to_int(&l.0), to_int(&l.1)) else { return };
                let d0 = (ax0 * M - bx) * (ax0 * M - bx) + (ay0 * M - by) * (ay0 * M - by);
                let d1 = (ax1 * M - bx) * (ax1 * M - bx) + (ay1 * M - by) * (ay1 * M - by);
                if d1 < d0 {
                    pts.reverse();
                }
            }
            let mut placed: Vec<i64> = Vec::new();
            for p in pts.iter() {
                let (Some(x), Some(y)) = (to_int(&p.0), to_int(&p.1)) else { return };
                if !can_place(cx, slot, &bt, x, y) {
                    continue;
                }
                let cost = cx.call(sn!("build_cost"), &[slot.to_variant(), bt.clone()]);
                if !can_afford(cx, slot, &cost) {
                    emit(cx, slot, &format!("Not enough resources for the whole wall: {} pieces placed.", placed.len()));
                    break;
                }
                pay(cx, slot, &cost);
                if let Some(mut b) = spawn::spawn_building(cx, slot, &bt, x, y, false) {
                    b.set(key!("paid"), &copy_of(&cost));
                    if is_bridge {
                        b.set_int(key!("rot"), brot);
                    }
                    placed.push(b.id());
                }
            }
            if placed.is_empty() {
                return;
            }
            // one drag = one job: whoever works on any piece of it carries on to the rest
            for id in &placed {
                cx.ent(*id).expect("just placed").set_int(key!("job"), placed[0]);
            }
            if is_bridge {
                // everyone works on it from the bank outwards, piece by piece
                for u in builders.iter_mut() {
                    if queued_on_site(cx, q, u) {
                        u.arr(key!("bq")).extend_array(&ids_array(&placed));
                        continue;
                    }
                    u.set(key!("st"), key!("build"));
                    u.set_int(key!("tgt"), placed[0]);
                    u.set(key!("bq"), &ids_array(&placed[1..]).to_variant());
                    u.set(key!("path"), &new_list());
                }
                return;
            }
            share_out(cx, &mut builders, &placed, q);
        }
        "upgrade" => {
            // wooden walls, gates and towers -> brick (one or many at once)
            if ids_v.get_type() != VariantType::ARRAY {
                return;
            }
            let ids = ids_v.to::<AnyArray>();
            if ids.len() > 500 {
                return;
            }
            let mut started = 0;
            let mut taken: Vec<i64> = Vec::new();
            for bid in ids.iter_shared() {
                let Some(id) = to_int(&bid) else { return };
                let Some(mut b) = own_building(cx, slot, id) else { continue };
                if !b.flag(key!("done")) || !b.arr(key!("queue")).is_empty() {
                    continue;
                }
                // a gate is upgraded once, both halves together
                let has_pair = b.has(key!("pair"));
                if taken.contains(&b.id()) {
                    continue;
                }
                if has_pair {
                    let pair = b.int_or(key!("pair"), 0);
                    if cx.ent(pair).map(|m| !m.arr(key!("queue")).is_empty()).unwrap_or(false) {
                        continue;
                    }
                    taken.push(pair);
                }
                let up = core::bdef(cx, &b).dict_or_empty(key!("upgrade"));
                let to = str_or_empty(&up, key!("to"));
                if up.is_empty() || !data(cx, key!("buildings")).contains_key(&to) {
                    continue;
                }
                // some upgrades need a research first (Stone Housing), and some go one building at a time
                let req = str_or_empty(&up, key!("requires"));
                if !is_empty_str(&req) && !knows(cx, slot, &req) {
                    continue;
                }
                if up.flag(key!("one_at_a_time")) && started > 0 {
                    break;
                }
                let ucost = cost_of(&up);
                if !can_afford(cx, slot, &ucost) {
                    emit(cx, slot, &format!("Not enough resources to upgrade them all ({started} started)."));
                    break;
                }
                pay(cx, slot, &ucost);
                let mut item = VarDictionary::new();
                item.set(key!("k"), key!("g"));
                item.set(key!("id"), &to);
                item.set(key!("cost"), &ucost);
                b.arr(key!("queue")).push(&item.to_variant());
                b.set_int(key!("qprog"), 0);
                started += 1;
            }
        }
        "trade" => {
            // swap one material for another at a market
            let give = str_or_empty(c, key!("give"));
            let get = str_or_empty(c, key!("get"));
            let n = int_or(c, key!("n"), 0);
            let tradeable = cx.call(sn!("tradeable"), &[]).to::<VarArray>();
            if !tradeable.contains(&give) || !tradeable.contains(&get) || give == get || n <= 0 || n > 10000 {
                return;
            }
            let mut res = cx.player(slot).dict(key!("res")).expect("res");
            if !truthy(cx, sn!("has_market"), &[slot.to_variant()]) || res.int_or(&give, 0) < n {
                return;
            }
            let tr = cx.call(sn!("_trade_run"), &[give.clone(), get.clone(), n.to_variant()]).to::<VarArray>();
            let out = tr.at(0).to::<i64>();
            if out <= 0 {
                return;
            }
            let have = res.int_or(&give, 0);
            res.set_int(&give, have - n);
            let got = res.int_or(&get, 0);
            res.set_int(&get, got + out);
            // the trade moved the prices slice by slice (_trade_run); keep where they ended
            let mut prices = Ent(cx.get_dict(sn!("prices")));
            prices.set_int(&give, to_int(&tr.at(1)).unwrap_or(0));
            prices.set_int(&get, to_int(&tr.at(2)).unwrap_or(0));
        }
        "send" => {
            // give materials to another player (needs a market)
            let to = int_or(c, key!("to"), -1);
            let r = str_or_empty(c, key!("r"));
            let n = int_or(c, key!("n"), 0);
            let np = cx.players().len() as i64;
            if to < 0 || to >= np || to == slot || !cx.player(to).flag(key!("alive")) || !cx.call(sn!("tradeable"), &[]).to::<VarArray>().contains(&r) {
                return;
            }
            if truthy(cx, sn!("is_enemy"), &[slot.to_variant(), to.to_variant()]) {
                // only to teammates (no feeding an enemy, or a friend in a free-for-all)
                emit(cx, slot, "You can only send materials to a teammate.");
                return;
            }
            let mut res = cx.player(slot).dict(key!("res")).expect("res");
            if n <= 0 || n > 10000 || !truthy(cx, sn!("has_market"), &[slot.to_variant()]) || res.int_or(&r, 0) < n {
                return;
            }
            if n < SEND_MIN {
                emit(cx, slot, &format!("Send at least {SEND_MIN} at a time."));
                return;
            }
            // the carriers take a cut: SEND_FEE% of it (rounded up) is lost on the way
            let fee = (n * SEND_FEE + 99) / 100;
            let have = res.int_or(&r, 0);
            res.set_int(&r, have - n);
            let mut tres = cx.player(to).dict(key!("res")).expect("res");
            let theirs = tres.int_or(&r, 0);
            tres.set_int(&r, theirs + n - fee);
            let info = game(cx).dict_or_empty(key!("resource_info")).dict_or_empty(&r).get(key!("name"));
            let rn = text(if info.is_nil() { &r } else { &info }).to_lowercase();
            let from_name = text(&cx.player(slot).get(key!("name")));
            let to_name = text(&cx.player(to).get(key!("name")));
            emit(cx, to, &format!("{} sent you {} {}.", from_name, n - fee, rn));
            emit(cx, slot, &format!("Sent {} {} to {} ({} lost on the way).", n - fee, rn, to_name, fee));
        }
        "produce" => {
            // make goods at a workshop (e.g. bricks at a kiln)
            let Some(b) = own_building(cx, slot, int_or(c, key!("b"), 0)) else { return };
            let mut queue = b.arr(key!("queue"));
            if !b.flag(key!("done")) || queue.len() >= 5 {
                return;
            }
            let what = str_or_empty(c, key!("what"));
            let pd = core::bdef(cx, &b).dict_or_empty(key!("produces")).dict_or_empty(&what);
            if pd.is_empty() || !can_afford(cx, slot, &cost_of(&pd)) {
                return;
            }
            let cost = pd.get(key!("cost"));
            if cost.is_nil() {
                return; // (the GDScript stops with an error: no "cost")
            }
            pay(cx, slot, &cost);
            let mut item = VarDictionary::new();
            item.set(key!("k"), key!("p"));
            item.set(key!("id"), &what);
            item.set(key!("cost"), &cost);
            queue.push(&item.to_variant());
        }
        "train" | "research" => {
            let train = t == "train";
            // upgrades no building researches (the general ones) are bought straight from the Upgrades window
            if !train {
                let tech = str_or_empty(c, key!("tech"));
                if tech_buildings(cx, &tech).is_empty() {
                    research_anywhere(cx, slot, &tech);
                    return;
                }
            }
            let Some(b) = own_building(cx, slot, int_or(c, key!("b"), 0)) else { return };
            let mut queue = b.arr(key!("queue"));
            if !b.flag(key!("done")) || (train && queue.len() >= 5) {
                return;
            }
            let d = core::bdef(cx, &b);
            let mut what = str_or_empty(c, if train { key!("u") } else { key!("tech") });
            if train {
                // asking for a unit or its Elite version both work; you get whichever you've unlocked
                let units = data(cx, key!("units"));
                let base = match Ent::from_variant(&units.get_or_nil(&what)) {
                    Some(ud) => { let v = ud.get(key!("upgraded_from")); if v.is_nil() { what.clone() } else { gs(&text(&v)) } }
                    None => what.clone(),
                };
                if !d.arr(key!("trains")).contains(&base) || !units.contains_key(&base) {
                    return;
                }
                what = cx.call(sn!("unit_for"), &[slot.to_variant(), base]);
                let ud = Ent(units.get_or_nil(&what).to::<VarDictionary>());
                if !has_reqs(cx, slot, &ud) || !rule_allows(cx, &ud) {
                    return;
                }
                if ud.has(key!("max")) && count_units(cx, slot, &what) >= ud.int_or(key!("max"), 0) {
                    return;
                }
                let cost = cx.call(sn!("unit_cost"), &[slot.to_variant(), what.clone()]);
                if !can_afford(cx, slot, &cost) {
                    return;
                }
                pay(cx, slot, &cost);
                let mut item = VarDictionary::new();
                item.set(key!("k"), key!("u"));
                item.set(key!("id"), &what);
                item.set(key!("cost"), &cost);
                queue.push(&item.to_variant());
            } else {
                let Some(td) = def_of(cx, key!("techs"), &what) else { return };
                if !d.arr(key!("researches")).contains(&what) {
                    return;
                }
                if knows(cx, slot, &what) || tech_queued(cx, slot, &what) || !has_reqs(cx, slot, &td) {
                    return;
                }
                if !truthy(cx, sn!("tech_allowed"), &[slot.to_variant(), what.clone()]) {
                    return;
                }
                // upgrades cost research points only and take effect at once
                let cost = cost_of(&td);
                if !can_afford(cx, slot, &cost) {
                    return;
                }
                pay(cx, slot, &cost);
                cx.call(sn!("_learn"), &[slot.to_variant(), what, cost]);
            }
        }
        "auto_train" => {
            // keep training this unit here: {b, u} ("" stops it)
            let Some(mut b) = own_building(cx, slot, int_or(c, key!("b"), 0)) else { return };
            if !b.flag(key!("done")) {
                return;
            }
            let base = str_or_empty(c, key!("u"));
            if !is_empty_str(&base) && !core::bdef(cx, &b).arr(key!("trains")).contains(&base) {
                return;
            }
            b.set(key!("auto"), &base);
            b.set(key!("auto_wait"), key!(""));
        }
        "cancel" => {
            let Some(mut b) = own_building(cx, slot, int_or(c, key!("b"), 0)) else { return };
            let mut queue = b.arr(key!("queue"));
            if queue.is_empty() {
                return;
            }
            let last = queue.len() as i64 - 1;
            let i = core::clampi(int_or(c, key!("i"), last), 0, last);
            // all back if it hasn't started; once under way, only the share of the time still to go
            let back = cx.call(sn!("queue_refund"), &[b.var(), i.to_variant()]);
            refund(cx, slot, &back);
            queue.remove(i as usize);
            if i == 0 {
                b.set_int(key!("qprog"), 0);
            }
        }
        "rally" => {
            if let Some(mut b) = own_building(cx, slot, int_or(c, key!("b"), 0)) {
                let (Some(x), Some(y)) = (to_int(&c.get(key!("x"))), to_int(&c.get(key!("y")))) else { return };
                b.set(key!("rally"), &v2(x, y)); // (-1, -1): no spawn point
                b.set_int(key!("rally_i"), 0);
            }
        }
        "delete" => {
            // units are just gone; a building is demolished: half of what it cost comes back
            let mut back: Vec<(Variant, i64)> = Vec::new();
            let mut names: Vec<String> = Vec::new();
            if ids_v.get_type() == VariantType::ARRAY {
                for idv in ids_v.to::<AnyArray>().iter_shared() {
                    let Some(id) = to_int(&idv) else { break };
                    let Some(e) = cx.ent(id) else { continue };
                    if e.owner() != slot {
                        continue;
                    }
                    if e.is_building() {
                        let nmv = core::bdef(cx, &e).get(key!("name"));
                        let nm = if nmv.is_nil() { text(&e.get(key!("type"))) } else { text(&nmv) };
                        let got = cx.call(sn!("demolish"), &[slot.to_variant(), e.var()]).to::<VarDictionary>();
                        if !got.is_empty() || !cx.ents().contains_key(&e.get(key!("id"))) {
                            names.push(nm);
                        }
                        for (r, v) in got.iter_shared() {
                            let add = to_int(&v).unwrap_or(0);
                            match back.iter_mut().find(|b| b.0 == r) {
                                Some(b) => b.1 += add,
                                None => back.push((r, add)),
                            }
                        }
                    } else {
                        if e.flag(key!("freev")) {
                            // (a free villager thrown away: no more of them)
                            cx.player(slot).set_int(key!("free_n"), FREE_VILLAGER_MAX);
                        }
                        spawn::kill(cx, &e);
                    }
                }
            }
            if !names.is_empty() {
                let parts: Vec<String> = back.iter().map(|(r, v)| format!("{} {}", v, text(r))).collect();
                let what = if names.len() == 1 { names[0].clone() } else { format!("{} buildings", names.len()) };
                let got = if parts.is_empty() { String::new() } else { format!(": got back {}", parts.join(", ")) };
                emit(cx, slot, &format!("{what} demolished{got}."));
            }
        }
        "choose_civ" => {
            let civ = str_or_empty(c, key!("civ"));
            if !truthy(cx, sn!("can_choose_civ"), &[slot.to_variant()]) {
                return;
            }
            let Some(cd) = def_of(cx, key!("civs"), &civ) else { return };
            let sel = cd.get(key!("selectable"));
            if !sel.is_nil() && !sel.booleanize() {
                return;
            }
            let mut p = cx.player(slot).clone();
            p.set(key!("civ"), &civ);
            cx.call(sn!("recompute"), &[slot.to_variant()]);
            let cn = cd.get(key!("name"));
            emit(cx, -1, &format!("{} founded the {}!", text(&p.get(key!("name"))), text(if cn.is_nil() { &civ } else { &cn })));
        }
        "resign" => {
            let mut p = cx.player(slot).clone();
            p.set_bool(key!("alive"), false);
            emit(cx, -1, &format!("{} resigned.", text(&p.get(key!("name")))));
            cx.call(sn!("_go_awol"), &[slot.to_variant()]);
        }
        _ => {}
    }
}

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdCommands {
    base: Base<RefCounted>,
}

#[godot_api]
impl BdCommands {
    #[func]
    fn apply_cmd(&self, sim: Gd<RefCounted>, peer: i64, c: VarDictionary) {
        apply_cmd(&mut Ctx::new(sim), peer, &Ent(c));
    }

    #[func]
    fn rule_allows(&self, sim: Gd<RefCounted>, ud: VarDictionary) -> bool {
        rule_allows(&Ctx::new(sim), &Ent(ud))
    }

    #[func]
    fn own_units(&self, sim: Gd<RefCounted>, slot: i64, ids: Variant) -> VarArray {
        let mut out = VarArray::new();
        for e in own_units(&Ctx::new(sim), slot, &ids) {
            out.push(&e.var());
        }
        out
    }

    #[func]
    fn formation(&self, sim: Gd<RefCounted>, dest: Vector2i, n: i64) -> VarArray {
        let mut out = VarArray::new();
        for t in formation(&mut Ctx::new(sim), (dest.x as i64, dest.y as i64), n.max(0) as usize) {
            out.push(&v2(t.0, t.1));
        }
        out
    }

    #[func]
    fn count_units(&self, sim: Gd<RefCounted>, slot: i64, type_name: Variant) -> i64 {
        count_units(&Ctx::new(sim), slot, &type_name)
    }

    #[func]
    fn tech_buildings(&self, sim: Gd<RefCounted>, tech: Variant) -> VarArray {
        tech_buildings(&Ctx::new(sim), &tech)
    }

    #[func]
    fn research_anywhere(&self, sim: Gd<RefCounted>, slot: i64, tech: Variant) {
        research_anywhere(&mut Ctx::new(sim), slot, &tech);
    }

    #[func]
    fn tech_queued(&self, sim: Gd<RefCounted>, slot: i64, tech: Variant) -> bool {
        tech_queued(&Ctx::new(sim), slot, &tech)
    }

    #[func]
    fn queue_need(&self, sim: Gd<RefCounted>, b: VarDictionary, q: VarDictionary) -> i64 {
        queue_need(&Ctx::new(sim), &Ent(b), &Ent(q))
    }
}
