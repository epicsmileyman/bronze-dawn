extends Node
## r7_rules7_fire: wildfire and locust check on real start maps (computer-player-free, headless).
## For SEEDS seeds (default 3) of MAP (default plains), PLAYERS (default 4): a forced wildfire - trees lit,
## start distance from the nearest Village Center; a forced locust swarm with 3 fields per player - which
## players' fields it ate.

func _ready() -> void:
	var seeds := int(OS.get_environment("SEEDS")) if OS.get_environment("SEEDS") != "" else 3
	var mp := OS.get_environment("MAP") if OS.get_environment("MAP") != "" else "plains"
	var np := int(OS.get_environment("PLAYERS")) if OS.get_environment("PLAYERS") != "" else 4
	for sd in seeds:
		var plist := []
		for k in np:
			plist.append({"peer": -1 - k, "name": "p%d" % k, "civ": "", "team": k + 1})
		var s := Sim.new(Mods.data, plist, 100 + sd, {"map": mp, "size": "medium"})
		# a Village Center and 3 fields per player, where the game would put them
		for k in np:
			var st: Vector2i = s.start_tiles[k]
			var p := _spot(s, k, "town_center", st)
			s.spawn_building(k, "town_center", p.x, p.y, true)
		for i in 3:
			s.step()
		var caps := []
		for id in s.active:
			if s.ents[id].k == "b" and s.ents[id].type == "town_center":
				caps.append(s.center_milli(s.ents[id]))
		s.force_disaster("summer")
		var most := 0
		var dist := -1
		for k in 120 * Sim.TPS:
			s.step()
			if s.disaster.is_empty():
				break
			if dist < 0 and s.disaster.has("x"):
				dist = 1 << 30
				for c in caps:
					dist = mini(dist, int(Vector2(c).distance_to(Vector2(int(s.disaster.x), int(s.disaster.y))) / Sim.M))
			most = maxi(most, int(s.disaster.get("lit", 0)))
		print("seed %d %s: wildfire lit %d trees, started %d tiles from the nearest Village Center" % [sd, mp, most, dist])
		var farms := []
		for k in np:
			for j in 3:
				var at := _spot(s, k, "farm", s.start_tiles[k] + Vector2i(-6, 4 * j - 4))
				farms.append(s.spawn_building(k, "farm", at.x, at.y, true))
		s.force_disaster("autumn")
		var eaten := {}
		for k in 100 * Sim.TPS:
			s.step()
			if s.disaster.is_empty():
				break
			if k % Sim.TPS == 0:
				for f in farms:
					if int(f.get("dz", 0)) > s.tick:
						eaten[int(f.owner)] = int(eaten.get(int(f.owner), 0)) + 1
		print("seed %d %s: locusts ate fields of players (slot: field-seconds) %s" % [sd, mp, eaten])
	get_tree().quit()


func _spot(s: Sim, slot: int, type: String, near: Vector2i) -> Vector2i:
	var n := int(s.D.buildings[type].get("size", 1))
	for r in range(3, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.can_place(slot, type, near.x + dx, near.y + dy) \
						and s.area_free(near.x + dx - 1, near.y + dy - 1, n + 2):
					return near + Vector2i(dx, dy)
	return Vector2i(-1, -1)
