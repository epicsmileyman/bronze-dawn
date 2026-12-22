extends "res://tests/kit.gd"
## Tier 2 troops: the metal upgrades at the Barracks / Archery Range turn every Spearman, Axeman,
## Archer and Slinger into its Elite version (existing ones too), and the building trains Elites after.
func _ready() -> void:
	await start({"seed": 77}, 1)
	g.ais.clear()
	Mods.data.game.regen.percent_per_minute = 0    # healing would blur the "stays just as hurt" checks
	var D: Dictionary = Mods.data
	for u in ["spearman", "axeman", "archer", "slinger"]:
		var e: String = "elite_" + u
		check(D.units.has(e), "%s exists" % e)
		var a: Dictionary = D.units[u]
		var b: Dictionary = D.units[e]
		check(b.hp > a.hp and b.attack > a.attack and b.armor > a.armor, "%s is stronger than %s" % [e, u])
		check(int(b.cost.get("metal", 0)) > int(a.cost.get("metal", 0)), "%s costs more metal" % e)
		check(b.get("upgraded_from") == u and "elite" in b.tags, "%s knows it's the Elite %s" % [e, u])
		check(Mods.tex(b.sprite) != null and Mods.tex(b.icon) != null, "%s has art" % e)
	for i in 3:
		building("house")                # room for more people
	var bar := building("barracks")
	var rng := building("archery_range")
	for t in ["elite_spearmen", "elite_axemen"]:
		check(t in s.bdef(bar).researches, "Barracks offers " + t)
	for t in ["elite_archers", "elite_slingers"]:
		check(t in s.bdef(rng).researches, "Archery Range offers " + t)
	check(int(D.techs.elite_spearmen.cost.get("metal", 0)) > 0, "the upgrade costs metal")

	# before: training gives the base unit
	s._update_pop()
	check(s.unit_for(me, "spearman") == "spearman", "no upgrade yet: Spearman is a Spearman")
	give({"food": 5000, "wood": 5000, "metal": 5000, "leather": 500, "research": 50})
	var sp1 := unit("spearman", 4, 4)
	var sp2 := unit("spearman", 5, 4)
	var ax := unit("axeman", 6, 4)
	var home: Vector2i = s.start_tiles[1 - me]
	var foe := s.spawn_unit(1 - me, "spearman", home.x + 2, home.y + 2)      # (far from mine: nobody fights)
	sp2.hp = 30                          # half health
	var sp_max: int = s.max_hp(sp1)
	var base_atk := s.stat(sp1, "attack")
	cmd({"t": "train", "b": bar.id, "u": "spearman"})   # queued before the upgrade
	run(5)
	check(bar.queue.size() == 1 and bar.queue[0].id == "spearman", "a Spearman is in training")

	# not enough metal: the upgrade can't start
	var metal: int = s.players[me].res.metal
	s.players[me].res.metal = 10
	cmd({"t": "research", "b": rng.id, "tech": "elite_archers"})
	run(3)
	check(rng.queue.is_empty(), "no upgrade without the metal")
	s.players[me].res.metal = metal
	# Elite troops need the Bronze Age
	cmd({"t": "research", "b": bar.id, "tech": "elite_spearmen"})
	run(3)
	check(not s.players[me].techs.has("elite_spearmen"), "no Elite Spearmen before the Bronze Age")
	s.players[me].techs["bronze_age"] = true
	s.recompute(me)

	cmd({"t": "research", "b": bar.id, "tech": "elite_spearmen"})
	run(3)
	check(s.players[me].res.metal == metal - int(D.techs.elite_spearmen.cost.metal), "the upgrade took its metal")
	run(700)                             # the Spearman in training, then the 30 s upgrade
	check(s.players[me].techs.has("elite_spearmen"), "Elite Spearmen researched")
	check(sp1.type == "elite_spearman" and sp2.type == "elite_spearman", "existing Spearmen became Elite Spearmen")
	check(sp1.hp == s.max_hp(sp1) and s.max_hp(sp1) > sp_max, "a healthy one is at full (higher) health: %d/%d" % [sp1.hp, s.max_hp(sp1)])
	check(sp2.hp == 30 * s.max_hp(sp2) / sp_max, "a hurt one stays just as hurt: %d/%d" % [sp2.hp, s.max_hp(sp2)])
	check(s.stat(sp1, "attack") > base_atk, "Elite attack is higher (%d > %d)" % [s.stat(sp1, "attack"), base_atk])
	check(ax.type == "axeman", "Axemen are a separate upgrade")
	check(foe.type == "spearman", "the other player's Spearmen didn't change")
	var trained := []
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == me and e.id > ax.id and e.id != foe.id:
			trained.append(e.type)
	check(trained.size() >= 1 and trained.all(func(t): return t == "elite_spearman"), "the queued one came out Elite too: %s" % [trained])

	# after: the Barracks trains Elites, at the Elite price
	check(s.unit_for(me, "spearman") == "elite_spearman", "Spearman now means Elite Spearman")
	check(s.unit_cost(me, "spearman").get("metal", 0) == D.units.elite_spearman.cost.metal, "it costs the Elite price")
	var n_before := s.active.size()
	cmd({"t": "train", "b": bar.id, "u": "spearman"})
	run(200)
	var newest: Dictionary = s.ents[s.active.back()]
	check(s.active.size() > n_before and newest.type == "elite_spearman", "the Barracks now trains Elite Spearmen")
	cmd({"t": "train", "b": bar.id, "u": "elite_axeman"})   # can't skip the upgrade by asking for it
	run(3)
	check(bar.queue.is_empty() or bar.queue[0].id == "axeman", "an Elite Axeman can't be trained before its upgrade")
	if not bar.queue.is_empty():
		cmd({"t": "cancel", "b": bar.id})
		run(2)
	check(not "elite_spearmen" in _buttons_research(bar), "the upgrade isn't offered twice")

	# upgrades for a unit carry over to its Elite version (Medjay-style "unit:slinger" effects)
	check(s._matches("unit:slinger", "unit:elite_slinger"), "a Slinger bonus also applies to Elite Slingers")
	check(not s._matches("unit:slinger", "unit:elite_archer"), "...and not to other units")

	# garrisoned archers get upgraded inside towers too
	var tw := building("wood_tower")
	var at := s.nearest_free(start_tile() + Vector2i(3, 6))     # (on open ground, not inside a building)
	var ar := s.spawn_unit(me, "archer", at.x, at.y)
	cmd({"t": "garrison", "ids": [ar.id], "tgt": tw.id})
	run(150)
	var inside: bool = tw.get("garrison", []).any(func(g): return g.id == ar.id)
	cmd({"t": "research", "b": rng.id, "tech": "elite_archers"})
	run(320)
	check(s.players[me].techs.has("elite_archers"), "Elite Archers researched")
	check(inside, "the archer went into the tower")
	check(tw.get("garrison", []).any(func(g): return g.id == ar.id and g.type == "elite_archer"), "an archer inside a tower became Elite")
	finish("elite_qa")


func _buttons_research(b: Dictionary) -> Array:
	var out := []
	for t in s.bdef(b).researches:
		if not s.players[me].techs.has(t) and not s._tech_queued(me, t):
			out.append(t)
	return out
