//! scripts/sim/sim_seasons.gd in Rust. Class: BdSeasons (GDScript: `_n_seasons`, null when not loaded or switched off).
//! Spec: native/spec/seasons.md. Ported so far: the two that walk everyone on the map: the winter cold
//! (_update_cold, once a second) and the meal (_eat, every 6 seconds). The disasters and the famine's own
//! steps (_starve, _maybe_hunt...) are rare and stay GDScript for now: reached through the Sim.
use crate::store::*;
use crate::{core, key, sn};
use godot::prelude::*;

const UPKEEP_SECONDS: f64 = 6.0;
const SLAVE_UPKEEP_MILLI: i64 = 1000; // int(round(SLAVE_UPKEEP * 1000.0)), SLAVE_UPKEEP = 1.0

/// `_update_cold()`: winter: villagers far from a lit home of their own get cold.
pub fn update_cold(cx: &mut Ctx) {
    let season_def = Ent(cx.call(sn!("season_def"), &[]).to::<VarDictionary>());
    let winter = season_def.flag(key!("cold"));
    let seasons = core::game(cx).dict_or_empty(key!("seasons"));
    let mut reach = seasons.int_or(key!("warm_radius"), 7);
    let disaster = Ent(cx.get_dict(sn!("disaster")));
    if disaster.flag(key!("active")) && disaster.is(key!("id"), key!("blizzard")) {
        let dd = Ent(cx.call(sn!("disaster_def"), &[]).to::<VarDictionary>());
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
    let smul = cx.call(sn!("_slave_upkeep_milli"), &[]).to::<i64>();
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
            cx.call(sn!("_starve"), &[p.var(), short.clamp(0.1, 1.0).to_variant()]);
            // (if the dead were just eaten there's food: no one goes hunting the living this time)
            if res.int_or(key!("food"), 0) <= food0 {
                cx.call(sn!("_maybe_hunt"), &[p.var()]);
            }
        }
        let du = p.int_or(key!("despair_until"), 0);
        if du > 0 && tick >= du {
            p.set_int(key!("despair_until"), 0);
            cx.call(sn!("recompute"), &[slot.to_variant()]);
        }
        cx.call(sn!("_burn_firewood"), &[p.var()]);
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
}
