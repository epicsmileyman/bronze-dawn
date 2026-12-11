extends Node
## Every upgrade is reachable, researchable and actually changes the stats it claims.
func _ready() -> void:
	var D: Dictionary = Mods.data
	print("upgrades: ", D.techs.size())
	var orphan := []
	for t in D.techs:
		var where := false
		for b in D.buildings:
			if t in D.buildings[b].get("researches", []):
				where = true
		if not where:
			orphan.append(t)
	print("upgrades with no building to research them: ", orphan)
	# research every tech available to each civ and check costs/stats
	for civ in ["hittites", "egyptians", "assyrians", "babylonians", "romans"]:
		var s := Sim.new(D, [{"peer": 1, "name": "T", "civ": ""}, {"peer": -1, "name": "AI", "civ": ""}], 5)
		var p: Dictionary = s.players[0]
		p.res = {"food": 99999, "wood": 99999, "clay": 99999, "metal": 99999}
		var st: Vector2i = s.start_tiles[0]
		var blds := {}
		var x := 2
		for b in ["town_center", "storehouse", "barracks", "archery_range", "smithy", "temple"]:
			var placed := {}
			for yy in range(2, s.N - 6):
				for xx in range(2, s.N - 6):
					if placed.is_empty() and s.area_free(xx - 1, yy - 1, 5):
						placed = s.spawn_building(0, b, xx, yy, true)
			blds[b] = placed
		var before_unit: Dictionary = s.unit_cost(0, "spearman")
		var before_bld: Dictionary = s.build_cost(0, "barracks")
		var before_atk := s.pstat(0, "unit:spearman", "attack")
		var queued := 0
		var rounds := 0
		while rounds < 12:
			rounds += 1
			for b in blds:
				var be: Dictionary = blds[b]
				if be.is_empty():
					continue
				for t in s.bdef(be).get("researches", []):
					if not p.techs.has(t):
						s.apply_cmd(1, {"t": "research", "b": be.id, "tech": t})
						if p.techs.has(t):
							queued += 1
			# the general upgrades no building researches: bought from the Upgrades window
			for t in D.techs:
				if not p.techs.has(t) and s.tech_buildings(t).is_empty():
					s.apply_cmd(1, {"t": "research", "b": 0, "tech": t})
					if p.techs.has(t):
						queued += 1
			for i in 800:
				s.step()
			if s.can_choose_civ(0) and s.is_wanderer(0):
				s.apply_cmd(1, {"t": "choose_civ", "civ": civ})
		var mine := 0
		for t in D.techs:
			if not D.techs[t].has("civ") or D.techs[t].civ == civ:
				mine += 1
		print("%-11s researched %d of %d possible | spearman cost %s -> %s | barracks cost %s -> %s | spearman attack %d -> %d" % [
			civ, p.techs.size(), mine, before_unit, s.unit_cost(0, "spearman"), before_bld, s.build_cost(0, "barracks"),
			int(before_atk), int(s.pstat(0, "unit:spearman", "attack"))])
	get_tree().quit()
