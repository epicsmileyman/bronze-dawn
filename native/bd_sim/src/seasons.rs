//! scripts/sim/sim_seasons.gd in Rust. Class: BdSeasons (GDScript: `_n_seasons`, null when not loaded or switched off).
//! Spec: native/spec/seasons.md. The whole file is ported: the winter cold, the four disasters, the meal,
//! famine (starving, hunting each other, the feast), firewood and the free villager.
//! Not switched over in the GDScript (one-line getters, quicker left there than a call across; the Rust
//! versions here are for other Rust code): season, season_def, season_left, cold_mul, flooded,
//! is_desperate, _is_villager, disaster_def, force_disaster (tests).
use crate::store::*;
use crate::{core, key, sn};
use godot::prelude::*;

const UPKEEP_SECONDS: f64 = 6.0;
const SLAVE_UPKEEP_MILLI: i64 = 1000; // int(round(SLAVE_UPKEEP * 1000.0)), SLAVE_UPKEEP = 1.0

/// `_update_cold()`: winter: villagers far from a lit home of their own get cold.
pub fn update_cold(cx: &mut Ctx) {
    let winter = season_def(cx).flag(key!("cold"));
    let seasons = core::game(cx).dict_or_empty(key!("seasons"));
    let mut reach = seasons.int_or(key!("warm_radius"), 7);
    let disaster = Ent(cx.get_dict(sn!("disaster")));
    if disaster.flag(key!("active")) && disaster.is(key!("id"), key!("blizzard")) {
        let dd = disaster_def(cx);
        reach = core::round_int(reach as f64 * dd.float_or(key!("warm_radius_mul"), 1.0)).max(1);
    }
    let ents = cx.ents().clone();
    let active = cx.get_arr(sn!("active"));
    if !winter {
        // nobody is cold: only worth saying once (not to every villager every second, all year)
        if cx.get(sn!("_cold_set")).booleanize() {
            cx.set(sn!("_cold_set"), &false.to_variant());
            for idv in active.iter_shared() {
                let mut e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
                if e.is_unit() && e.has(key!("cold")) {
                    e.set_bool(key!("cold"), false);
                }
            }
        }
        return;
    }
    cx.set(sn!("_cold_set"), &true.to_variant());
    // where it's warm, for each player: a bit per player on a map of the land, made again only when a
    // building changes, the reach does, or someone's firewood runs out or comes back
    let n = cx.n();
    let players = cx.players().clone();
    let mut wkey = format!("{}|{}", cx.get_int(sn!("_bver")), reach);
    for pv in players.iter_shared() {
        wkey.push(if Ent(pv.to::<VarDictionary>()).flag(key!("no_firewood")) { '1' } else { '0' });
    }
    let warm: PackedInt32Array;
    if cx.get(sn!("_warm_key")).to::<GString>().to_string() != wkey {
        cx.set(sn!("_warm_key"), &GString::from(&wkey).to_variant());
        let mut w = vec![0i32; (n * n) as usize];
        for pv in players.iter_shared() {
            let p = Ent(pv.to::<VarDictionary>());
            if p.flag(key!("no_firewood")) {
                continue; // no firewood: the homes are cold, nobody gets warm
            }
            let slot = p.int(key!("slot"));
            let bit: i32 = (1i64 << slot) as i32;
            for bid in crate::spawn::buildings_of(cx, slot).iter_shared() {
                let b = Ent(ents.get_or_nil(&bid).to::<VarDictionary>());
                let bd = core::bdef(cx, &b);
                if !b.flag(key!("done")) || !bd.flag(key!("warm")) {
                    continue;
                }
                let sz = bd.int_or(key!("size"), 1);
                let tx = b.int(key!("tx"));
                let ty = b.int(key!("ty"));
                for y in (ty - reach).max(0)..(ty + sz + reach).min(n) {
                    let row = (y * n) as usize;
                    for x in (tx - reach).max(0)..(tx + sz + reach).min(n) {
                        w[row + x as usize] |= bit;
                    }
                }
            }
        }
        warm = PackedInt32Array::from(w);
        cx.set(sn!("_warm"), &warm.to_variant());
    } else {
        warm = cx.get(sn!("_warm")).to::<PackedInt32Array>();
    }
    let w = warm.as_slice();
    let data_units = cx.data().get_or_nil(key!("units")).to::<VarDictionary>();
    for idv in active.iter_shared() {
        let mut e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if !e.is_unit() {
            continue;
        }
        let owner = e.owner();
        if owner < 0 {
            continue;
        }
        let civ_v = e.get(key!("civ"));
        let civ = if civ_v.is_nil() {
            let ud = Ent(data_units.get_or_nil(&e.get(key!("type"))).to::<VarDictionary>());
            let c = ud.arr(key!("tags")).contains(key!("civilian"));
            e.set_bool(key!("civ"), c);
            c
        } else {
            civ_v.booleanize()
        };
        if !civ {
            continue;
        }
        let ty = core::clampi(e.y() / M, 0, n - 1);
        let tx = core::clampi(e.x() / M, 0, n - 1);
        let cold = ((w[(ty * n + tx) as usize] as i64) & (1i64 << owner)) == 0;
        e.set_bool(key!("cold"), cold);
    }
}

fn emit(cx: &mut Ctx, slot: i64, msg: &str) {
    cx.call(sn!("emit_event"), &[slot.to_variant(), GString::from(msg).to_variant()]);
}

/// `_eat()`: everyone eats: each player pays for what their units ate since last time (whole hundredths
/// of food). Can't pay: they starve.
pub fn eat(cx: &mut Ctx) {
    let players = cx.players().clone();
    let np = players.len();
    let mut per_min = vec![0.0f64; np];
    let mut slaves = vec![0i64; np];
    let mut memo: Vec<Vec<(Variant, f64)>> = vec![Vec::new(); np];
    let ents = cx.ents().clone();
    for idv in cx.get_arr(sn!("active")).iter_shared() {
        let e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        let o = e.owner();
        if o < 0 {
            continue;
        }
        let o = o as usize;
        if e.is_unit() {
            if e.has(key!("slave")) {
                slaves[o] += 1; // (slaves are fed scraps)
            } else {
                let ty = e.get(key!("type"));
                let v = match memo[o].iter().find(|m| m.0 == ty) {
                    Some(m) => m.1,
                    None => {
                        let v = core::stat(cx, &e, key!("upkeep"), 0.0);
                        memo[o].push((ty, v));
                        v
                    }
                };
                per_min[o] += v;
            }
        } else if e.is_building() {
            let g = e.get(key!("garrison"));
            if !g.is_nil() {
                for uv in g.to::<VarArray>().iter_shared() {
                    per_min[o] += core::stat(cx, &Ent(uv.to::<VarDictionary>()), key!("upkeep"), 0.0);
                }
            }
        }
    }
    // slaves eat the season's extra like villagers do, worked out in whole thousandths
    let smul = slave_upkeep_milli(cx);
    for o in 0..np {
        if slaves[o] > 0 {
            per_min[o] += (slaves[o] * SLAVE_UPKEEP_MILLI * smul / 1000) as f64 / 1000.0;
        }
    }
    let tick = cx.tick();
    for pv in players.iter_shared() {
        let mut p = Ent(pv.to::<VarDictionary>());
        if !p.flag(key!("alive")) {
            continue;
        }
        let slot = p.int(key!("slot"));
        let rate = per_min[slot as usize];
        p.set(key!("upkeep_rate"), &rate.to_variant());
        let acc = p.int(key!("upkeep_acc")) + core::round_int(rate * 100.0 * UPKEEP_SECONDS / 60.0);
        let due = acc / 100;
        p.set_int(key!("upkeep_acc"), acc - due * 100);
        let mut res = p.dict(key!("res")).expect("player res");
        let have = res.int_or(key!("food"), 0);
        // out of food (even in a cycle where the bill rounds down to nothing) = starving
        let starving = have < due || (have <= 0 && rate > 0.0);
        let eaten = have.min(due);
        res.set_int(key!("food"), have - eaten);
        p.add_int(key!("food_eaten"), eaten);
        if starving != p.flag(key!("starving")) {
            p.set_bool(key!("starving"), starving);
            p.set_int(key!("starve_since"), if starving { tick } else { -1 });
            cx.call(sn!("recompute"), &[slot.to_variant()]);
            if starving {
                emit(cx, slot, "Your people are starving! Gather more food or build farms - or they will die.");
            } else {
                emit(cx, slot, "Your people have food again.");
            }
        }
        if starving {
            // how much of the bill went unpaid decides how many go hungry
            let short = if due <= 0 { 1.0 } else { (due - eaten) as f64 / due as f64 };
            let food0 = res.int_or(key!("food"), 0);
            starve(cx, &mut p, short.clamp(0.1, 1.0));
            // (if the dead were just eaten there's food: no one goes hunting the living this time)
            if res.int_or(key!("food"), 0) <= food0 {
                maybe_hunt(cx, &mut p);
            }
        }
        let du = p.int_or(key!("despair_until"), 0);
        if du > 0 && tick >= du {
            p.set_int(key!("despair_until"), 0);
            cx.call(sn!("recompute"), &[slot.to_variant()]);
        }
        burn_firewood(cx, &mut p);
    }
}

use crate::spawn;

fn new_list() -> Variant {
    VarArray::new().to_variant()
}

fn text(v: &Variant) -> String {
    v.stringify().to_string()
}

fn hunger(cx: &Ctx) -> Ent {
    core::game(cx).dict_or_empty(key!("hunger"))
}

fn seasons_data(cx: &Ctx) -> Ent {
    core::game(cx).dict(key!("seasons")).expect("game.json seasons")
}

/// `season()`: the season's name, None when seasons are off.
pub fn season(cx: &Ctx) -> Option<Variant> {
    let st = cx.get_int(sn!("season_ticks"));
    if st <= 0 {
        return None;
    }
    let order = seasons_data(cx).arr(key!("order"));
    if order.is_empty() {
        return None;
    }
    let i = (cx.tick() / st + cx.get_int(sn!("season_shift"))) % order.len() as i64;
    Some(GString::from(&text(&order.at(i as usize))).to_variant())
}

/// `season_def()`
pub fn season_def(cx: &Ctx) -> Ent {
    match season(cx) {
        None => Ent(VarDictionary::new()),
        Some(sn) => seasons_data(cx).dict(key!("list")).expect("seasons list").dict_or_empty(&sn),
    }
}

/// `cold_mul(e, what)`: how much a cold villager is slowed at something: 1.0 when warm.
pub fn cold_mul(cx: &Ctx, e: &Ent, what: &Variant) -> f64 {
    if !e.flag(key!("cold")) {
        return 1.0;
    }
    core::game(cx).dict_or_empty(key!("seasons")).dict_or_empty(key!("cold")).float_or(what, 1.0)
}

fn disaster(cx: &Ctx) -> Ent {
    Ent(cx.get_dict(sn!("disaster")))
}

/// `disaster_def()`
pub fn disaster_def(cx: &Ctx) -> Ent {
    let d = disaster(cx);
    if d.is_empty() {
        return Ent(VarDictionary::new());
    }
    let sn = GString::from(&text(&d.get(key!("season")))).to_variant();
    core::game(cx).dict_or_empty(key!("disasters")).dict_or_empty(key!("list")).dict_or_empty(&sn)
}

/// `_roll_disaster()`: at the start of a season: the chance of that season's disaster some time in it.
pub fn roll_disaster(cx: &mut Ctx) {
    if !disaster(cx).is_empty() {
        return;
    }
    let sn = season(cx).unwrap_or_else(|| key!("").clone());
    let dis = core::game(cx).dict(key!("disasters")).expect("game.json disasters");
    let dd = dis.dict_or_empty(key!("list")).dict_or_empty(&sn);
    if dd.is_empty() {
        return;
    }
    if core::rand(cx, 100) >= dis.int_or(key!("chance"), 10) {
        return;
    }
    let tick = cx.tick();
    let st = cx.get_int(sn!("season_ticks"));
    // with short seasons a disaster is cut down to fit inside its season
    let dur = (dd.int_or(key!("duration"), 60) * TPS).min(st * 7 / 10);
    let mut start = tick + st * (15 + core::rand(cx, 40)) / 100;
    start = core::clampi(start, tick + 1, (tick + 1).max(tick + st - dur - TPS));
    let mut d = Ent(VarDictionary::new());
    d.set(key!("id"), &GString::from(&text(&dd.get(key!("id")))).to_variant());
    d.set(key!("season"), &sn);
    d.set_int(key!("start"), start);
    d.set_int(key!("end"), start + dur);
    d.set_bool(key!("active"), false);
    cx.set(sn!("disaster"), &d.var());
}

/// `_update_disaster()`: each step while there is one.
pub fn update_disaster(cx: &mut Ctx) {
    let d = disaster(cx);
    let tick = cx.tick();
    if !d.flag(key!("active")) {
        if tick >= d.int_or(key!("start"), 0) {
            start_disaster(cx);
        }
        return;
    }
    let wildfire = d.is(key!("id"), key!("wildfire"));
    if tick >= d.int_or(key!("end"), 0) || (wildfire && d.dict(key!("burning")).expect("burning").is_empty()) {
        end_disaster(cx);
        return;
    }
    if wildfire {
        if tick % TPS == 0 {
            fire_tick(cx);
        }
    } else if d.is(key!("id"), key!("blizzard")) {
        if tick % TPS == 0 {
            freeze_slaves(cx);
        }
    } else if d.is(key!("id"), key!("locusts")) {
        locust_tick(cx);
    }
}

fn recompute_all(cx: &mut Ctx, msg: &str) {
    let players = cx.players().clone();
    for pv in players.iter_shared() {
        let slot = Ent(pv.to::<VarDictionary>()).int(key!("slot"));
        cx.call(sn!("recompute"), &[slot.to_variant()]);
        emit(cx, slot, msg);
    }
}

/// `_start_disaster()`
pub fn start_disaster(cx: &mut Ctx) {
    let dd = disaster_def(cx);
    let mut d = disaster(cx);
    d.set_bool(key!("active"), true);
    let n = cx.get_int(sn!("disaster_n")) + 1;
    cx.set(sn!("disaster_n"), &n.to_variant());
    d.set_int(key!("n"), n);
    if d.is(key!("id"), key!("flood")) {
        start_flood(cx, &dd);
    } else if d.is(key!("id"), key!("wildfire")) {
        if !start_fire(cx) {
            cx.set(sn!("disaster"), &VarDictionary::new().to_variant()); // no trees left anywhere: nothing burns
            return;
        }
    } else if d.is(key!("id"), key!("locusts")) {
        start_locusts(cx);
    } else if d.is(key!("id"), key!("blizzard")) {
        let mid = cx.n() * M / 2;
        d.set_int(key!("x"), mid);
        d.set_int(key!("y"), mid);
    }
    let name = { let v = dd.get(key!("name")); if v.is_nil() { String::new() } else { text(&v) } };
    let txt = { let v = dd.get(key!("text")); if v.is_nil() { String::new() } else { text(&v) } };
    let first = txt.split('\n').next().unwrap_or("").to_string();
    recompute_all(cx, &format!("{name}! {first}"));
    update_cold(cx);
}

/// `_end_disaster()`
pub fn end_disaster(cx: &mut Ctx) {
    let dd = disaster_def(cx);
    let d = disaster(cx);
    let name = { let v = dd.get(key!("name")); if v.is_nil() { String::new() } else { text(&v) } };
    let mut msg = format!("The {} is over.", name.to_lowercase());
    if d.is(key!("id"), key!("flood")) {
        let silt = dd.int_or(key!("silt"), 0);
        let ents = cx.ents().clone();
        for fid in d.arr(key!("fields")).iter_shared() {
            if let Some(mut f) = Ent::from_variant(&ents.get_or_nil(&fid)) {
                if f.has(key!("soil")) {
                    let v = (f.int_or(key!("soil"), 0) + silt).min(100);
                    f.set_int(key!("soil"), v);
                }
                f.erase(key!("dz"));
            }
        }
        cx.set(sn!("flood_mask"), &PackedByteArray::new().to_variant());
        msg = "The flood waters drain away, leaving rich silt: the flooded fields' soil is better now.".to_string();
    } else if d.is(key!("id"), key!("wildfire")) {
        msg = "The wildfire has burned itself out.".to_string();
    } else if d.is(key!("id"), key!("locusts")) {
        msg = "The locusts have moved on.".to_string();
    } else if d.is(key!("id"), key!("blizzard")) {
        msg = "The blizzard blows over.".to_string();
    }
    cx.set(sn!("disaster"), &VarDictionary::new().to_variant());
    recompute_all(cx, &msg);
    update_cold(cx);
}

/// `_start_flood(dd)`: land within a few tiles of water goes under; fields there grow nothing.
pub fn start_flood(cx: &mut Ctx, dd: &Ent) {
    let reach = dd.int_or(key!("reach"), 3);
    let n = cx.n() as usize;
    let terrain = cx.get(sn!("terrain")).to::<PackedByteArray>();
    let terrain = terrain.as_slice();
    // distance from water (in steps of one tile, diagonals too), two passes over the map
    let big: i64 = 1 << 20;
    let mut dist: Vec<i64> = (0..n * n).map(|i| if terrain[i] == 3 { 0 } else { big }).collect();
    for y in 0..n {
        for x in 0..n {
            let i = y * n + x;
            let mut d = dist[i];
            if x > 0 { d = d.min(dist[i - 1] + 1); }
            if y > 0 {
                d = d.min(dist[i - n] + 1);
                if x > 0 { d = d.min(dist[i - n - 1] + 1); }
                if x < n - 1 { d = d.min(dist[i - n + 1] + 1); }
            }
            dist[i] = d;
        }
    }
    for y in (0..n).rev() {
        for x in (0..n).rev() {
            let i = y * n + x;
            let mut d = dist[i];
            if x < n - 1 { d = d.min(dist[i + 1] + 1); }
            if y < n - 1 {
                d = d.min(dist[i + n] + 1);
                if x < n - 1 { d = d.min(dist[i + n + 1] + 1); }
                if x > 0 { d = d.min(dist[i + n - 1] + 1); }
            }
            dist[i] = d;
        }
    }
    let mut mask = vec![0u8; n * n];
    let mut any: i64 = -1;
    for i in 0..n * n {
        if dist[i] > 0 && dist[i] <= reach {
            mask[i] = 1;
            if any < 0 || (i as i64 * 7919) % 101 == 0 {
                any = i as i64;
            }
        }
    }
    let mut d = disaster(cx);
    if any >= 0 {
        d.set_int(key!("x"), (any % n as i64) * M + M / 2);
        d.set_int(key!("y"), (any / n as i64) * M + M / 2);
    }
    let mut fields = VarArray::new();
    let pct = dd.int_or(key!("damage_pct"), 0);
    let end = d.int_or(key!("end"), 0);
    let ents = cx.ents().clone();
    let ni = n as i64;
    for idv in cx.get_arr(sn!("active")).iter_shared() {
        let mut b = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if !b.is_building() || b.owner() < 0 {
            continue;
        }
        let bd = core::bdef(cx, &b);
        let sz = bd.int_or(key!("size"), 1);
        let (tx, ty) = (b.int(key!("tx")), b.int(key!("ty")));
        let mut wet = false;
        for yy in ty..ty + sz {
            for xx in tx..tx + sz {
                if xx >= 0 && yy >= 0 && xx < ni && yy < ni && mask[(yy * ni + xx) as usize] != 0 {
                    wet = true;
                }
            }
        }
        if !wet {
            continue;
        }
        if bd.has(key!("resource")) {
            b.set_int(key!("dz"), end);
            fields.push(&idv);
        } else if b.flag(key!("done")) && pct > 0 {
            let hp = (b.int(key!("hp")) - core::max_hp(cx, &b) * pct / 100).max(1);
            b.set_int(key!("hp"), hp);
        }
    }
    cx.set(sn!("flood_mask"), &PackedByteArray::from(mask).to_variant());
    d.set(key!("fields"), &fields.to_variant());
}

/// `_trees_near(tx, ty, r)`: the ids of the trees within r tiles (a square), in the order of the cells' lists.
pub fn trees_near(cx: &Ctx, tx: i64, ty: i64, r: i64) -> Vec<Variant> {
    let mut out = Vec::new();
    let cv = cx.get_dict(sn!("_rgrid")).get_or_nil(key!("wood"));
    if cv.is_nil() {
        return out;
    }
    let cells = cv.to::<VarDictionary>();
    let ents = cx.ents();
    for gy in (ty - r).div_euclid(CELL)..=(ty + r).div_euclid(CELL) {
        for gx in (tx - r).div_euclid(CELL)..=(tx + r).div_euclid(CELL) {
            let lv = cells.get_or_nil(&Vector2i::new(gx as i32, gy as i32).to_variant());
            if lv.is_nil() {
                continue;
            }
            for idv in lv.to::<VarArray>().iter_shared() {
                if let Some(t) = Ent::from_variant(&ents.get_or_nil(&idv)) {
                    if (t.int(key!("tx")) - tx).abs() <= r && (t.int(key!("ty")) - ty).abs() <= r {
                        out.push(idv);
                    }
                }
            }
        }
    }
    out
}

const FIRE_CLEAR: i64 = 8;

/// `_start_fire()`: in the largest clump of trees with a tree far enough from every Village Center, at
/// that clump's densest such tree. False: no such wood.
pub fn start_fire(cx: &mut Ctx) -> bool {
    use std::collections::HashMap;
    let cv = cx.get_dict(sn!("_rgrid")).get_or_nil(key!("wood"));
    let ents = cx.ents().clone();
    let mut ids: Vec<i64> = Vec::new();
    if !cv.is_nil() {
        for (_k, lv) in cv.to::<VarDictionary>().iter_shared() {
            for idv in lv.to::<VarArray>().iter_shared() {
                ids.push(idv.to::<i64>());
            }
        }
    }
    if ids.is_empty() {
        return false;
    }
    let mut caps: Vec<(i64, i64)> = Vec::new();
    for idv in cx.get_arr(sn!("active")).iter_shared() {
        let b = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if b.is_building() && core::bdef(cx, &b).flag(key!("is_capital")) {
            caps.push(core::center_milli(cx, &b));
        }
    }
    ids.sort();
    let pos: Vec<(i64, i64)> = ids
        .iter()
        .map(|id| {
            let t = Ent(ents.get_or_nil(&id.to_variant()).to::<VarDictionary>());
            (t.int(key!("tx")), t.int(key!("ty")))
        })
        .collect();
    let mut at: HashMap<(i64, i64), usize> = HashMap::new(); // tile -> tree (its place in ids); a later one replaces
    for (i, p) in pos.iter().enumerate() {
        at.insert(*p, i);
    }
    let sr = disaster_def(cx).int_or(key!("spread_range"), 2);
    let mut comp: Vec<usize> = vec![usize::MAX; ids.len()];
    let mut comp_n: Vec<i64> = Vec::new();
    for i in 0..ids.len() {
        if comp[i] != usize::MAX {
            continue;
        }
        let cn = comp_n.len();
        comp[i] = cn;
        let mut todo = vec![i];
        let mut n = 0i64;
        while let Some(j) = todo.pop() {
            n += 1;
            let (jx, jy) = pos[j];
            for dy in -sr..=sr {
                for dx in -sr..=sr {
                    if let Some(&o) = at.get(&(jx + dx, jy + dy)) {
                        if comp[o] == usize::MAX {
                            comp[o] = cn;
                            todo.push(o);
                        }
                    }
                }
            }
        }
        comp_n.push(n);
    }
    let mut best = 0usize;
    let mut best_n: i64 = -1;
    let mut best_c: i64 = -1;
    for i in 0..ids.len() {
        let tc = (pos[i].0 * M + M / 2, pos[i].1 * M + M / 2);
        if caps.iter().any(|c| (c.0 - tc.0) * (c.0 - tc.0) + (c.1 - tc.1) * (c.1 - tc.1) < FIRE_CLEAR * FIRE_CLEAR * M * M) {
            continue;
        }
        let cs = comp_n[comp[i]];
        if cs < best_c {
            continue;
        }
        let n = trees_near(cx, pos[i].0, pos[i].1, 2).len() as i64;
        if cs > best_c || n > best_n {
            best_c = cs;
            best_n = n;
            best = i;
        }
    }
    if best_n < 0 {
        return false; // (no wood far enough from every town this time: no fire)
    }
    let mut d = disaster(cx);
    let mut burning = VarDictionary::new();
    burning.set(&ids[best].to_variant(), &cx.tick().to_variant());
    d.set(key!("burning"), &burning.to_variant());
    d.set_int(key!("lit"), 1);
    d.set_int(key!("x"), pos[best].0 * M + M / 2);
    d.set_int(key!("y"), pos[best].1 * M + M / 2);
    true
}

/// `_fire_tick()`: once a second: trees burn down, scorch what is beside them, and the fire spreads.
pub fn fire_tick(cx: &mut Ctx) {
    let dd = disaster_def(cx);
    let mut d = disaster(cx);
    let tick = cx.tick();
    let burn = dd.int_or(key!("burn_seconds"), 14) * TPS;
    let mut burning = d.dict(key!("burning")).expect("burning").0;
    let bdps = dd.int_or(key!("building_dps"), 5);
    let udps = dd.int_or(key!("unit_dps"), 3);
    let spread = tick % (2 * TPS) == 0;
    let max_trees = dd.int_or(key!("max_trees"), 70);
    let spread_chance = dd.int_or(key!("spread_chance"), 30);
    let spread_range = dd.int_or(key!("spread_range"), 2);
    let mut new_fire: Vec<Variant> = Vec::new();
    let ents = cx.ents().clone();
    let bgrid = cx.get_dict(sn!("_bgrid"));
    let grid = cx.get_dict(sn!("_grid"));
    let mut dying = cx.get_dict(sn!("dying"));
    let mut scorch = cx.get_arr(sn!("scorch"));
    let yes = true.to_variant();
    for idv in burning.keys_array().iter_shared() {
        let Some(t) = Ent::from_variant(&ents.get_or_nil(&idv)) else {
            burning.remove(&idv); // chopped down meanwhile
            continue;
        };
        let (ttx, tty) = (t.int(key!("tx")), t.int(key!("ty")));
        if tick - Ent(burning.clone()).int_or(&idv, 0) >= burn {
            burning.remove(&idv);
            let mut sc = VarDictionary::new();
            sc.set(key!("x"), &t.get(key!("tx")));
            sc.set(key!("y"), &t.get(key!("ty")));
            sc.set(key!("tick"), &tick.to_variant());
            scorch.push(&sc.to_variant());
            spawn::kill(cx, &t);
            continue;
        }
        // heat: buildings right next to it, anyone standing in it
        let (kx, ky) = (ttx / CELL, tty / CELL);
        for gy in ky - 1..ky + 2 {
            for gx in kx - 1..kx + 2 {
                let cell = Vector2i::new(gx as i32, gy as i32).to_variant();
                let lv = bgrid.get_or_nil(&cell);
                if !lv.is_nil() {
                    for bid in lv.to::<VarArray>().iter_shared() {
                        let Some(mut b) = Ent::from_variant(&ents.get_or_nil(&bid)) else { continue };
                        if b.owner() < 0 || dying.contains_key(&bid) {
                            continue;
                        }
                        let n = core::size_of(cx, &b);
                        let (bx, by) = (b.int(key!("tx")), b.int(key!("ty")));
                        if ttx >= bx - 1 && ttx <= bx + n && tty >= by - 1 && tty <= by + n {
                            if b.add_int(key!("hp"), -bdps) <= 0 {
                                dying.set(&bid, &yes);
                            }
                        }
                    }
                }
                let lv = grid.get_or_nil(&cell);
                if !lv.is_nil() {
                    for uid in lv.to::<VarArray>().iter_shared() {
                        let Some(mut u) = Ent::from_variant(&ents.get_or_nil(&uid)) else { continue };
                        if dying.contains_key(&uid) {
                            continue;
                        }
                        if (u.x() - (ttx * M + M / 2)).abs() <= M && (u.y() - (tty * M + M / 2)).abs() <= M {
                            if u.add_int(key!("hp"), -udps) <= 0 {
                                dying.set(&uid, &yes);
                            }
                        }
                    }
                }
            }
        }
        if spread && d.int_or(key!("lit"), 0) < max_trees && core::rand(cx, 100) < spread_chance {
            let near: Vec<Variant> = trees_near(cx, ttx, tty, spread_range)
                .into_iter()
                .filter(|n| !burning.contains_key(n) && !new_fire.contains(n))
                .collect();
            if !near.is_empty() {
                let pick = core::rand(cx, near.len() as i64) as usize;
                new_fire.push(near[pick].clone());
            }
        }
    }
    for idv in new_fire {
        burning.set(&idv, &tick.to_variant());
        let lit = d.int_or(key!("lit"), 0) + 1;
        d.set_int(key!("lit"), lit);
    }
}

/// `_start_locusts()`: a swarm comes in from a random edge of the map.
pub fn start_locusts(cx: &mut Ctx) {
    let n = cx.n();
    let side = core::rand(cx, 4);
    let along = core::rand(cx, n) * M;
    let edge = [(along, 0), (n * M - 1, along), (along, n * M - 1), (0, along)][side as usize];
    let mut d = disaster(cx);
    d.set_int(key!("x"), edge.0);
    d.set_int(key!("y"), edge.1);
    d.set_int(key!("hover"), 0);
    d.set(key!("visited"), &new_list());
    locust_target(cx);
}

/// `_locust_target()`: where the swarm goes next.
pub fn locust_target(cx: &mut Ctx) {
    let mut d = disaster(cx);
    let ents = cx.ents().clone();
    let mut visited = d.arr(key!("visited"));
    let mut fields: Vec<(i64, i64)> = Vec::new(); // (id, owner)
    let players = cx.players().clone();
    for pv in players.iter_shared() {
        let p = Ent(pv.to::<VarDictionary>());
        if !p.flag(key!("alive")) {
            continue;
        }
        for idv in spawn::buildings_of(cx, p.int(key!("slot"))).iter_shared() {
            let b = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
            if b.flag(key!("done")) && core::bdef(cx, &b).has(key!("resource")) && !visited.contains(&idv) {
                fields.push((idv.to::<i64>(), b.int_or(key!("owner"), 0)));
            }
        }
    }
    let n = cx.n();
    if fields.is_empty() {
        let tx = core::rand(cx, n) * M;
        d.set_int(key!("tx"), tx);
        let ty = core::rand(cx, n) * M;
        d.set_int(key!("ty"), ty);
        return;
    }
    // spread over the players: on to the fields of the player it has visited least (not the one it just
    // left, while anyone else has fields), the nearest such
    let mut per = d.dict_or_empty(key!("per"));
    let last = d.int_or(key!("last"), -1);
    let mut owners: Vec<i64> = Vec::new();
    for f in &fields {
        if !owners.contains(&f.1) {
            owners.push(f.1);
        }
    }
    let mut least: i64 = 1 << 30;
    for o in &owners {
        if *o != last || owners.len() == 1 {
            least = least.min(per.int_or(&o.to_variant(), 0));
        }
    }
    let (hx, hy) = (d.int_or(key!("x"), 0), d.int_or(key!("y"), 0));
    let center = |cx: &Ctx, id: i64| core::center_milli(cx, &Ent(ents.get_or_nil(&id.to_variant()).to::<VarDictionary>()));
    let mut go: i64 = -1;
    let mut gd: i64 = 1 << 62;
    let mut gid: i64 = 0;
    for (id, o) in &fields {
        if (*o == last && owners.len() > 1) || per.int_or(&o.to_variant(), 0) != least {
            continue;
        }
        let c = center(cx, *id);
        let dist = (c.0 - hx) / 100 * ((c.0 - hx) / 100) + (c.1 - hy) / 100 * ((c.1 - hy) / 100);
        if dist < gd || (dist == gd && *id < gid) {
            gd = dist;
            gid = *id;
            go = *o;
        }
    }
    // the closest few of that player's fields, one of them at random
    let mut mine: Vec<(i64, i64)> = fields
        .iter()
        .filter(|f| f.1 == go)
        .map(|f| {
            let c = center(cx, f.0);
            ((c.0 - hx) * (c.0 - hx) / M + (c.1 - hy) * (c.1 - hy) / M, f.0)
        })
        .collect();
    let gov = go.to_variant();
    let times = per.int_or(&gov, 0) + 1;
    per.set_int(&gov, times);
    d.set(key!("per"), &per.var());
    d.set_int(key!("last"), go);
    mine.sort();
    let pick = mine[core::rand(cx, (mine.len() as i64).min(3)) as usize].1;
    visited.push(&pick.to_variant());
    let c = center(cx, pick);
    d.set_int(key!("tx"), c.0);
    d.set_int(key!("ty"), c.1);
}

/// `_locust_tick()`: the swarm flies on, hovers over a field, and eats what is under it.
pub fn locust_tick(cx: &mut Ctx) {
    let dd = disaster_def(cx);
    let mut d = disaster(cx);
    let tick = cx.tick();
    let (x, y) = (d.int_or(key!("x"), 0), d.int_or(key!("y"), 0));
    let (tx, ty) = (d.int_or(key!("tx"), 0), d.int_or(key!("ty"), 0));
    let dx = tx - x;
    let dy = ty - y;
    let dist = core::isqrt(dx * dx + dy * dy);
    let mut spd = (dd.float_or(key!("speed"), 2.0) * M as f64 / TPS as f64) as i64;
    let r = dd.int_or(key!("radius"), 7);
    if dist > r * M {
        spd *= 2; // (flying over open country to the next fields, twice as fast)
    }
    if dist > spd {
        d.set_int(key!("x"), x + dx * spd / dist);
        d.set_int(key!("y"), y + dy * spd / dist);
    } else {
        d.set_int(key!("x"), tx);
        d.set_int(key!("y"), ty);
        let hover = d.int_or(key!("hover"), 0) + 1;
        d.set_int(key!("hover"), hover);
        if hover >= dd.int_or(key!("hover_seconds"), 12) * TPS {
            d.set_int(key!("hover"), 0);
            locust_target(cx);
        }
    }
    if tick % TPS != 0 {
        return;
    }
    // eating: fields under the swarm grow nothing, bushes get stripped
    let cx0 = d.int_or(key!("x"), 0) / M;
    let cy0 = d.int_or(key!("y"), 0) / M;
    let ents = cx.ents().clone();
    let bgrid = cx.get_dict(sn!("_bgrid"));
    let food_cells = cx.get_dict(sn!("_rgrid")).get_or_nil(key!("food"));
    let bush_eat = dd.int_or(key!("bush_eat"), 2);
    for gy in (cy0 - r).div_euclid(CELL)..=(cy0 + r).div_euclid(CELL) {
        for gx in (cx0 - r).div_euclid(CELL)..=(cx0 + r).div_euclid(CELL) {
            let cell = Vector2i::new(gx as i32, gy as i32).to_variant();
            let lv = bgrid.get_or_nil(&cell);
            if !lv.is_nil() {
                for bid in lv.to::<VarArray>().iter_shared() {
                    if let Some(mut b) = Ent::from_variant(&ents.get_or_nil(&bid)) {
                        if core::bdef(cx, &b).has(key!("resource")) && (b.int(key!("tx")) - cx0).abs() <= r && (b.int(key!("ty")) - cy0).abs() <= r {
                            b.set_int(key!("dz"), tick + 2 * TPS);
                        }
                    }
                }
            }
            if food_cells.is_nil() {
                continue;
            }
            let lv = food_cells.to::<VarDictionary>().get_or_nil(&cell);
            if lv.is_nil() {
                continue;
            }
            for rid in lv.to::<VarArray>().duplicate_shallow().iter_shared() {
                let Some(mut f) = Ent::from_variant(&ents.get_or_nil(&rid)) else { continue };
                let rd = core::rdef(cx, &f);
                if rd.flag(key!("huntable")) || rd.flag(key!("water")) || (f.int(key!("tx")) - cx0).abs() > r || (f.int(key!("ty")) - cy0).abs() > r {
                    continue;
                }
                if f.add_int(key!("amount"), -bush_eat) <= 0 {
                    spawn::kill(cx, &f);
                }
            }
        }
    }
}

/// `_slave_upkeep_milli()`: the season's upkeep multiplier for a slave, in thousandths.
pub fn slave_upkeep_milli(cx: &Ctx) -> i64 {
    let mut m: i64 = 1000;
    for efv in season_def(cx).arr(key!("effects")).iter_shared() {
        let ef = Ent(efv.to::<VarDictionary>());
        let target = ef.get(key!("target"));
        if ef.is(key!("stat"), key!("upkeep")) && (target == *key!("unit:*") || target == *key!("tag:villager")) && ef.has(key!("mul")) {
            m = m * core::round_int(ef.float_or(key!("mul"), 0.0) * 1000.0) / 1000;
        }
    }
    m
}

/// `_is_villager(e)`
pub fn is_villager(cx: &Ctx, e: &Ent) -> bool {
    if !e.is_unit() {
        return false;
    }
    let ud = core::udef(cx, e);
    ud.arr(key!("tags")).contains(key!("civilian")) && ud.int_or(key!("carry"), 0) > 0
}

/// `is_desperate(slot)`: deep in a famine.
pub fn is_desperate(cx: &Ctx, slot: i64) -> bool {
    let p = cx.player(slot);
    let tick = cx.tick();
    p.flag(key!("starving")) && tick - p.int_or(key!("starve_since"), tick) >= hunger(cx).int_or(key!("desperate_after"), 90) * TPS
}

fn mad(e: &Ent) -> bool {
    e.is(key!("st"), key!("cannibal")) || e.is(key!("st"), key!("feast"))
}

fn despair(cx: &mut Ctx, p: &mut Ent, hg: &Ent) {
    let tick = cx.tick();
    let was = p.int_or(key!("despair_until"), 0) > tick;
    p.set_int(key!("despair_until"), tick + hg.int_or(key!("despair_seconds"), 180) * TPS);
    if !was {
        cx.call(sn!("recompute"), &[p.get(key!("slot"))]);
    }
}

/// `_starve(p, short)`: no food: the hunger falls on soldiers first, then the weakest villagers.
pub fn starve(cx: &mut Ctx, p: &mut Ent, short: f64) {
    let hg = hunger(cx);
    let dmg = hg.int_or(key!("damage"), 2);
    let slot = p.int(key!("slot"));
    let mut ents = cx.ents().clone();
    let mut mine: Vec<Ent> = Vec::new();
    for idv in cx.get_arr(sn!("active")).iter_shared() {
        let Some(e) = Ent::from_variant(&ents.get_or_nil(&idv)) else { continue };
        if e.is_empty() {
            continue;
        }
        // (one driven to hunt the others, or eating its kill, is getting its food another way)
        if e.is_unit() && e.owner() == slot && !mad(&e) {
            mine.push(e);
        } else if e.is_building() && e.owner() == slot {
            // (those inside a tower or palace go hungry too)
            for uv in e.arr(key!("garrison")).iter_shared() {
                mine.push(Ent(uv.to::<VarDictionary>()));
            }
        }
    }
    if mine.is_empty() {
        return;
    }
    // who goes hungry first: soldiers (they grow nothing), then the weakest; ties by id
    let mut keyed: Vec<((i64, i64, i64), Ent)> = mine
        .into_iter()
        .map(|e| ((core::udef(cx, &e).flag(key!("can_build")) as i64, e.int_or(key!("hp"), 0), e.int_or(key!("id"), 0)), e))
        .collect();
    keyed.sort_by(|a, b| a.0.cmp(&b.0));
    let mut budget = dmg.max((keyed.len() as f64 * short).ceil() as i64 * dmg);
    let mut dead: i64 = 0;
    for (_, e) in keyed.iter_mut() {
        if budget <= 0 {
            break;
        }
        let hit = budget.min(e.int_or(key!("hp"), 0)).min(dmg * 3); // (no one wastes away in a single meal-time)
        budget -= hit;
        if e.add_int(key!("hp"), -hit) <= 0 {
            cx.call(sn!("stat_add"), &[slot.to_variant(), key!("units_lost").clone()]);
            cx.call(sn!("stat_add"), &[slot.to_variant(), key!("starved").clone()]);
            if ents.contains_key(&e.get(key!("id"))) {
                spawn::kill(cx, e);
            } else {
                cx.call(sn!("_die_inside"), &[e.var()]);
            }
            dead += 1;
        }
    }
    let _ = &mut ents;
    if dead == 0 {
        return;
    }
    spawn::update_pop(cx);
    if dead > 1 {
        emit(cx, slot, &format!("{dead} of your people starved to death."));
    } else {
        emit(cx, slot, "One of your people starved to death.");
    }
    let tick = cx.tick();
    if tick - p.int_or(key!("starve_since"), tick) >= hg.int_or(key!("desperate_after"), 90) * TPS {
        let food = dead * hg.int_or(key!("flesh_food"), 20);
        let mut res = p.dict(key!("res")).expect("res");
        let have = res.int_or(key!("food"), 0);
        res.set_int(key!("food"), have + food);
        despair(cx, p, &hg);
        emit(cx, slot, &format!("Starving for so long, your people ate the dead to survive (+{food} food). They are shaken: working 15% slower for a while."));
    }
}

fn pstat(cx: &Ctx, slot: i64, k: &Variant, s: &Variant, dflt: f64) -> f64 {
    cx.player(slot).dict_or_empty(key!("cache")).dict_or_empty(k).float_or(s, dflt)
}

const FREE_VILLAGER_SECONDS: i64 = 60;
const FREE_VILLAGER_MAX: i64 = 3;

/// `_free_villager(p)`: a founded player with no villagers and no way to make one gets a free one every
/// so often. False when the player is finished.
pub fn free_villager(cx: &mut Ctx, p: &mut Ent) -> bool {
    let slot = p.int(key!("slot"));
    let ents = cx.ents().clone();
    let tick = cx.tick();
    // out of food: villagers sheltering inside are let out (to find food) rather than starve in there
    if p.dict(key!("res")).expect("res").int_or(key!("food"), 0) <= 0 {
        for idv in spawn::buildings_of(cx, slot).iter_shared() {
            let gb = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
            let g = gb.get(key!("garrison"));
            if g.is_nil() {
                continue;
            }
            for uv in g.to::<VarArray>().duplicate_shallow().iter_shared() {
                let u = Ent(uv.to::<VarDictionary>());
                if is_villager(cx, &u) {
                    cx.call(sn!("eject"), &[gb.var(), u.get(key!("id"))]);
                }
            }
        }
    }
    if cx.call(sn!("_has_or_can_make_villager"), &[p.var()]).booleanize() {
        p.set_int(key!("free_vil"), 0);
        return true;
    }
    if p.int_or(key!("free_n"), 0) >= FREE_VILLAGER_MAX {
        for idv in cx.get_arr(sn!("active")).iter_shared() {
            let e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
            if e.owner() == slot && e.is_unit() && !e.flag(key!("slave")) {
                return true; // (soldiers, a Leader, a scout: still in the game)
            }
        }
        return false;
    }
    let due = p.int_or(key!("free_vil"), 0);
    if due <= 0 {
        p.set_int(key!("free_vil"), tick + FREE_VILLAGER_SECONDS * TPS);
        return true;
    }
    if tick < due {
        return true;
    }
    let vt = cx.call(sn!("_villager_types"), &[]).to::<VarArray>();
    for idv in spawn::buildings_of(cx, slot).iter_shared() {
        let b = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        let bd = core::bdef(cx, &b);
        if !b.flag(key!("done")) || !bd.flag(key!("is_capital")) {
            continue;
        }
        let mut what = key!("villager").clone();
        for t in bd.arr(key!("trains")).iter_shared() {
            if vt.contains(&t) {
                what = t;
                break;
            }
        }
        let spot = cx.call(sn!("_spawn_spot"), &[b.var()]).to::<Vector2i>();
        let mut nu = spawn::spawn_unit(cx, slot, &what, spot.x as i64, spot.y as i64);
        nu.set_bool(key!("freev"), true);
        let ukey = GString::from(&format!("unit:{}", text(&what))).to_variant();
        let add = pstat(cx, slot, &ukey, key!("pop"), 1.0) as i64;
        cx.player(slot).add_int(key!("pop"), add);
        p.set_int(key!("free_vil"), tick + FREE_VILLAGER_SECONDS * TPS);
        let n = p.int_or(key!("free_n"), 0) + 1;
        p.set_int(key!("free_n"), n);
        emit(cx, slot, &format!("With no villagers left, your Village Center has called in a new one ({n} of {FREE_VILLAGER_MAX})."));
        return true;
    }
    true
}

/// `_maybe_hunt(p)`: deep in a famine, every so often the weakest villager turns on the nearest other one.
pub fn maybe_hunt(cx: &mut Ctx, p: &mut Ent) {
    let slot = p.int(key!("slot"));
    let tick = cx.tick();
    if !is_desperate(cx, slot) || tick < p.int_or(key!("next_hunt"), 0) {
        return;
    }
    let hg = hunger(cx);
    let ents = cx.ents().clone();
    let active = cx.get_arr(sn!("active"));
    // the hunter: the hungriest (weakest) villager not already hunting or feasting
    let mut hunter: Option<Ent> = None;
    let mut hunter_hp = 0i64;
    for idv in active.iter_shared() {
        let e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if e.owner() != slot || !is_villager(cx, &e) || mad(&e) || e.flag(key!("slave")) {
            continue;
        }
        let hp = e.int(key!("hp"));
        if hunter.is_none() || hp < hunter_hp {
            hunter_hp = hp;
            hunter = Some(e);
        }
    }
    let Some(mut hunter) = hunter else { return };
    // the prey: the nearest other villager
    let hid = hunter.id();
    let mut prey: Option<Ent> = None;
    let mut bd: i64 = 1 << 60;
    for idv in active.iter_shared() {
        let e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if e.owner() != slot || e.id() == hid || !is_villager(cx, &e) || mad(&e) {
            continue;
        }
        let d = core::dist_to(cx, &hunter, &e);
        if d < bd {
            bd = d;
            prey = Some(e);
        }
    }
    let Some(prey) = prey else { return };
    hunter.set(key!("st"), key!("cannibal"));
    hunter.set(key!("tgt"), &prey.get(key!("id")));
    hunter.set(key!("path"), &new_list());
    hunter.set(key!("prev"), &VarDictionary::new().to_variant());
    hunter.set(key!("bq"), &new_list());
    p.set_int(key!("next_hunt"), tick + hg.int_or(key!("hunt_every"), 25) * TPS);
    emit(cx, slot, "Mad with hunger, one of your villagers has turned on another!");
}

fn face_to(e: &mut Ent, dx: i64, dy: i64) {
    if dx - dy != 0 {
        e.set_int(key!("face"), if dx - dy > 0 { 1 } else { -1 });
    }
}

/// `_do_cannibal(e)`: a villager mad with hunger chases another down.
pub fn do_cannibal(cx: &mut Ctx, e: &mut Ent) {
    let tick = cx.tick();
    let t = cx.ent_v(&e.get(key!("tgt")));
    // fed again, or the prey is gone: they come to their senses
    let t = match t {
        Some(t) if cx.player(e.owner()).flag(key!("starving")) && t.is_unit() => t,
        _ => {
            e.set(key!("st"), key!("idle"));
            e.set(key!("path"), &new_list());
            return;
        }
    };
    let mut t = t;
    if core::dist_to(cx, e, &t) > REACH {
        let path = e.get(key!("path")).to::<AnyArray>(); // (a typed list once a route is set)
        if path.is_empty() || e.int(key!("pi")) >= path.len() as i64 || (tick + e.id()) % 8 == 0 {
            let tt = core::tile_of(&t);
            cx.call(sn!("set_path"), &[e.var(), Vector2i::new(tt.0 as i32, tt.1 as i32).to_variant()]);
        }
        cx.call(sn!("step_move"), &[e.var()]);
        return;
    }
    e.set(key!("path"), &new_list());
    let tc = core::center_milli(cx, &t);
    face_to(e, tc.0 - e.x(), tc.1 - e.y());
    if e.int(key!("cd")) > 0 {
        return;
    }
    let cd = core::round_int(core::stat(cx, e, key!("attack_cooldown"), 1.5) * TPS as f64).max(1);
    e.set_int(key!("cd"), cd);
    e.set_int(key!("act_tick"), tick);
    let hg = hunger(cx);
    let hp = t.add_int(key!("hp"), -hg.int_or(key!("hunt_damage"), 4));
    t.set_int(key!("hurt"), tick);
    if hp <= 0 {
        // where the body lies (drawn under the feast), then crouch right over it to eat
        let mut body = VarDictionary::new();
        body.set(key!("x"), &t.get(key!("x")));
        body.set(key!("y"), &t.get(key!("y")));
        body.set(key!("type"), &t.get(key!("type")));
        let f = t.get(key!("face"));
        body.set(key!("face"), &(if f.is_nil() { 1i64.to_variant() } else { f }));
        e.set(key!("body"), &body.to_variant());
        let (tx, ty) = (t.x(), t.y());
        let dx = e.x() - tx;
        let dy = e.y() - ty;
        let ln = core::isqrt(dx * dx + dy * dy).max(1);
        e.set_int(key!("x"), tx + dx * (M * 50 / 100) / ln);
        e.set_int(key!("y"), ty + dy * (M * 50 / 100) / ln);
        face_to(e, tx - e.x(), ty - e.y());
        let to = t.owner();
        cx.call(sn!("stat_add"), &[to.to_variant(), key!("units_lost").clone()]);
        cx.call(sn!("stat_add"), &[to.to_variant(), key!("eaten").clone()]);
        spawn::kill(cx, &t);
        spawn::update_pop(cx);
        e.set(key!("st"), key!("feast"));
        e.set_int(key!("tgt"), 0);
        e.set_int(key!("feast_from"), tick);
        let until = tick + hg.int_or(key!("feast_seconds"), 8) * TPS;
        e.set_int(key!("feast_until"), until);
        e.set_int(key!("bloody_until"), until + hg.int_or(key!("bloody_seconds"), 120) * TPS);
    }
}

/// `_do_feast(e)`
pub fn do_feast(cx: &mut Ctx, e: &mut Ent) {
    let tick = cx.tick();
    e.set_int(key!("act_tick"), tick);
    if tick < e.int_or(key!("feast_until"), 0) {
        return;
    }
    let hg = hunger(cx);
    let owner = e.owner();
    let mut p = cx.player(owner);
    let food = hg.int_or(key!("feast_food"), 25);
    let mut res = p.dict(key!("res")).expect("res");
    let have = res.int_or(key!("food"), 0);
    res.set_int(key!("food"), have + food);
    let hp = core::max_hp(cx, e).min(e.int(key!("hp")) + 10);
    e.set_int(key!("hp"), hp);
    let bd = e.dict_or_empty(key!("body"));
    if !bd.is_empty() {
        let mut st = VarDictionary::new();
        st.set(key!("x"), &bd.int_or(key!("x"), 0).to_variant());
        st.set(key!("y"), &bd.int_or(key!("y"), 0).to_variant());
        st.set(key!("tick"), &tick.to_variant());
        st.set(key!("seed"), &e.get(key!("id")));
        cx.get_arr(sn!("stains")).push(&st.to_variant());
    }
    e.set(key!("body"), &VarDictionary::new().to_variant());
    e.set_int(key!("bloody_until"), tick + hg.int_or(key!("bloody_seconds"), 120) * TPS);
    e.set(key!("st"), key!("idle"));
    despair(cx, &mut p, &hg);
    emit(cx, owner, &format!("A villager ate one of their own (+{food} food). Your people are shaken."));
}

/// `firewood_per_min(slot)`: wood a minute this player's homes burn in winter.
pub fn firewood_per_min(cx: &Ctx, slot: i64) -> f64 {
    let ents = cx.ents();
    let mut t = 0.0f64;
    for idv in spawn::buildings_of(cx, slot).iter_shared() {
        let b = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if b.flag(key!("done")) {
            t += core::bdef(cx, &b).float_or(key!("firewood_per_min"), 0.0);
        }
    }
    t
}

/// `_burn_firewood(p)`: winter: homes burn firewood; when it runs out, the homes go cold.
pub fn burn_firewood(cx: &mut Ctx, p: &mut Ent) {
    if !season_def(cx).flag(key!("cold")) {
        if p.flag(key!("no_firewood")) {
            p.set_bool(key!("no_firewood"), false);
        }
        return;
    }
    let slot = p.int(key!("slot"));
    let rate = firewood_per_min(cx, slot);
    let acc = p.int_or(key!("fire_acc"), 0) + core::round_int(rate * 100.0 * UPKEEP_SECONDS / 60.0);
    let due = acc / 100;
    p.set_int(key!("fire_acc"), acc - due * 100);
    let mut res = p.dict(key!("res")).expect("res");
    let have = res.int_or(key!("wood"), 0);
    let out = rate > 0.0 && (have < due || have <= 0);
    res.set_int(key!("wood"), have - have.min(due));
    if out != p.flag(key!("no_firewood")) {
        p.set_bool(key!("no_firewood"), out);
        emit(cx, slot, if out { "Out of firewood! Your homes are cold - gather wood." } else { "The fires are lit again: your homes are warm." });
    }
}

const SLAVE_BLIZZARD_SECONDS: f64 = 20.0;

/// `_freeze_slaves()`: each second of a blizzard: slaves, with no home to shelter in, freeze.
pub fn freeze_slaves(cx: &mut Ctx) {
    let ents = cx.ents().clone();
    let mut dying = cx.get_dict(sn!("dying"));
    for idv in cx.get_arr(sn!("active")).iter_shared() {
        let mut e = Ent(ents.get_or_nil(&idv).to::<VarDictionary>());
        if !e.is_unit() || !e.flag(key!("slave")) || dying.contains_key(&idv) {
            continue;
        }
        let hit = ((core::max_hp(cx, &e) as f64 / SLAVE_BLIZZARD_SECONDS).ceil() as i64).max(1);
        let hp = e.add_int(key!("hp"), -hit);
        e.set_bool(key!("cold"), true);
        cx.set(sn!("_cold_set"), &true.to_variant());
        if hp <= 0 {
            dying.set(&idv, &true.to_variant());
        }
    }
}

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct BdSeasons {
    base: Base<RefCounted>,
}

#[godot_api]
impl BdSeasons {
    #[func]
    fn update_cold(&self, sim: Gd<RefCounted>) {
        update_cold(&mut Ctx::new(sim));
    }

    #[func]
    fn eat(&self, sim: Gd<RefCounted>) {
        eat(&mut Ctx::new(sim));
    }
    #[func]
    fn roll_disaster(&self, sim: Gd<RefCounted>) {
        roll_disaster(&mut Ctx::new(sim));
    }

    #[func]
    fn update_disaster(&self, sim: Gd<RefCounted>) {
        update_disaster(&mut Ctx::new(sim));
    }

    #[func]
    fn start_disaster(&self, sim: Gd<RefCounted>) {
        start_disaster(&mut Ctx::new(sim));
    }

    #[func]
    fn end_disaster(&self, sim: Gd<RefCounted>) {
        end_disaster(&mut Ctx::new(sim));
    }

    #[func]
    fn start_flood(&self, sim: Gd<RefCounted>, dd: VarDictionary) {
        start_flood(&mut Ctx::new(sim), &Ent(dd));
    }

    #[func]
    fn trees_near(&self, sim: Gd<RefCounted>, tx: i64, ty: i64, r: i64) -> VarArray {
        let mut out = VarArray::new();
        for v in trees_near(&Ctx::new(sim), tx, ty, r) {
            out.push(&v);
        }
        out
    }

    #[func]
    fn start_fire(&self, sim: Gd<RefCounted>) -> bool {
        start_fire(&mut Ctx::new(sim))
    }

    #[func]
    fn fire_tick(&self, sim: Gd<RefCounted>) {
        fire_tick(&mut Ctx::new(sim));
    }

    #[func]
    fn start_locusts(&self, sim: Gd<RefCounted>) {
        start_locusts(&mut Ctx::new(sim));
    }

    #[func]
    fn locust_target(&self, sim: Gd<RefCounted>) {
        locust_target(&mut Ctx::new(sim));
    }

    #[func]
    fn locust_tick(&self, sim: Gd<RefCounted>) {
        locust_tick(&mut Ctx::new(sim));
    }

    #[func]
    fn slave_upkeep_milli(&self, sim: Gd<RefCounted>) -> i64 {
        slave_upkeep_milli(&Ctx::new(sim))
    }

    #[func]
    fn starve(&self, sim: Gd<RefCounted>, p: VarDictionary, short: f64) {
        starve(&mut Ctx::new(sim), &mut Ent(p), short);
    }

    #[func]
    fn free_villager(&self, sim: Gd<RefCounted>, p: VarDictionary) -> bool {
        free_villager(&mut Ctx::new(sim), &mut Ent(p))
    }

    #[func]
    fn maybe_hunt(&self, sim: Gd<RefCounted>, p: VarDictionary) {
        maybe_hunt(&mut Ctx::new(sim), &mut Ent(p));
    }

    #[func]
    fn do_cannibal(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        do_cannibal(&mut Ctx::new(sim), &mut Ent(e));
    }

    #[func]
    fn do_feast(&self, sim: Gd<RefCounted>, e: VarDictionary) {
        do_feast(&mut Ctx::new(sim), &mut Ent(e));
    }

    #[func]
    fn burn_firewood(&self, sim: Gd<RefCounted>, p: VarDictionary) {
        burn_firewood(&mut Ctx::new(sim), &mut Ent(p));
    }

    #[func]
    fn firewood_per_min(&self, sim: Gd<RefCounted>, slot: i64) -> f64 {
        firewood_per_min(&Ctx::new(sim), slot)
    }

    #[func]
    fn freeze_slaves(&self, sim: Gd<RefCounted>) {
        freeze_slaves(&mut Ctx::new(sim));
    }
}
