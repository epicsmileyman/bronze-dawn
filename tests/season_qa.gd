extends Node
## Seasons: the cycle, their effects on farms / food / eating, cold villagers in winter.

var fails := 0
var passes := 0


func ok(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func run(s: Sim, n: int) -> void:
	for i in n:
		s.step()


func _ready() -> void:
	var plist := [{"peer": -1, "name": "a", "civ": ""}, {"peer": -2, "name": "b", "civ": ""}]
	var s := Sim.new(Mods.data, plist, 5, {"map": "plains", "size": "large"})
	ok(s.season_ticks == 10 * 60 * Sim.TPS, "seasons change every 10 minutes by default")
	ok(s.season() == "spring", "the game starts in spring")
	var off := Sim.new(Mods.data, plist, 5, {"map": "plains", "size": "large", "seasons": "off"})
	ok(off.season() == "" and off.season_ticks == 0, "seasons can be turned off")
	var ten := Sim.new(Mods.data, plist, 5, {"map": "plains", "size": "large", "seasons": "20"})
	ok(ten.season_ticks == 20 * 60 * Sim.TPS, "or every 20 minutes")
	for m in [1, 5]:
		var sh := Sim.new(Mods.data, plist, 5, {"map": "plains", "size": "large", "seasons": str(m), "disasters": "on"})
		ok(sh.season_ticks == m * 60 * Sim.TPS, "or every %d minute(s)" % m)
		# a full year: the seasons go round, and any disaster stays inside its own season
		var seen := {}
		var spill := false
		for i in 4 * m * 60 * Sim.TPS + 5:
			sh.step()
			seen[sh.season()] = true
			if not sh.disaster.is_empty() and sh.disaster.get("active", false) and sh.disaster.season != sh.season():
				spill = true
		ok(seen.size() == 4, "%d-minute seasons: all four come round in %d minutes" % [m, 4 * m])
		ok(not spill, "%d-minute seasons: disasters never run into the next season" % m)
		for k in 4:
			sh.disaster = {}
			sh.season_ticks = m * 60 * Sim.TPS
			var keep: int = sh.D.game.disasters.chance
			sh.D.game.disasters.chance = 100
			sh._roll_disaster()
			sh.D.game.disasters.chance = keep
			ok(int(sh.disaster.end) - int(sh.disaster.start) <= sh.season_ticks * 7 / 10, "%d-minute seasons: a disaster fits in its season" % m)
	# speed the clock up for the test: a season every 60 s
	s.season_ticks = 600
	var base_farm := s.pstat(0, "building:farm", "farm_rate", 1.0) / 1.1   # spring is +10%
	var base_eat := s.pstat(0, "unit:villager", "upkeep", 0.0)
	var seen := []
	for k in 4:
		run(s, 600)
		seen.append(s.season())
	ok(seen == ["summer", "autumn", "winter", "spring"], "spring, summer, autumn, winter, round again (%s)" % [seen])
	# to winter
	run(s, 600 * 3)
	ok(s.season() == "winter", "winter")
	ok(absf(s.pstat(0, "building:farm", "farm_rate", 1.0) - base_farm * 0.5) < 0.001, "winter: farms grow at half speed")
	ok(absf(s.pstat(0, "unit:villager", "upkeep", 0.0) - base_eat * 1.5) < 0.001, "winter: villagers eat 50% more to keep warm")
	ok(s.pstat(0, "unit:villager", "gather_food", 1.0) < 1.0, "winter: foraging is slower")
	# cold villagers: one by home, one far out
	var st: Vector2i = s.start_tiles[0]
	var tc := {}
	for r in range(3, 20):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				if tc.is_empty() and s.area_free(st.x + dx, st.y + dy, 3):
					tc = s.spawn_building(0, "town_center", st.x + dx, st.y + dy, true)
	var warm_v := s.spawn_unit(0, "villager", tc.tx + 4, tc.ty + 1)
	var far := s.nearest_free(Vector2i(tc.tx + 25 if tc.tx < s.N / 2 else tc.tx - 25, tc.ty), 6)
	var cold_v := s.spawn_unit(0, "villager", far.x, far.y)
	var soldier := s.spawn_unit(0, "spearman", far.x, far.y + 1)
	run(s, 10)
	ok(not warm_v.get("cold", false), "a villager near the Village Center stays warm")
	ok(cold_v.get("cold", false), "a villager far from home gets cold")
	ok(not soldier.get("cold", false), "soldiers don't get cold")
	ok(s._gather_ticks(cold_v, "wood") > s._gather_ticks(warm_v, "wood"), "cold villagers gather slower (%d vs %d ticks)" % [s._gather_ticks(cold_v, "wood"), s._gather_ticks(warm_v, "wood")])
	# a house out there warms them up
	var hs := s.spawn_building(0, "house", far.x + 2, far.y - 1, true)
	if hs.is_empty():
		var h2 := s.nearest_free(far + Vector2i(3, 0), 5)
		hs = s.spawn_building(0, "house", h2.x, h2.y, true)
	run(s, 10)
	ok(not cold_v.get("cold", false), "a house nearby warms them up")
	# spring: nobody is cold, farms back up
	s.kill(hs)
	run(s, s.season_left())
	ok(s.season() == "spring", "spring again")
	run(s, 10)
	ok(not cold_v.get("cold", false), "no one is cold in spring")
	ok(absf(s.pstat(0, "building:farm", "farm_rate", 1.0) - base_farm * 1.1) < 0.001, "spring: farms +10%")
	# summer and autumn
	run(s, s.season_left())
	ok(absf(s.pstat(0, "building:farm", "farm_rate", 1.0) - base_farm * 1.25) < 0.001, "summer: farms +25%")
	run(s, s.season_left())
	ok(absf(s.pstat(0, "unit:villager", "gather_food", 1.0) - 1.2) < 0.001, "autumn: harvest, food gathering +20%")
	print("season_qa: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails else 0)
