extends Node
## Wanderers -> choose a civilization -> civ-only upgrades.
func _ready() -> void:
	var s := Sim.new(Mods.data, [{"peer": 1, "name": "Matt", "civ": "hittites"}, {"peer": -1, "name": "AI", "civ": ""}], 99)
	var p: Dictionary = s.players[0]
	print("start civ: ", p.civ, "  can choose: ", s.can_choose_civ(0))
	p.res = {"food": 5000, "wood": 5000, "clay": 5000, "metal": 5000}
	var st: Vector2i = s.start_tiles[0]
	var tc := {}
	for r in range(0, 8):
		if tc.is_empty() and s.area_free(st.x - 1 + r, st.y - 1, 3):
			tc = s.spawn_building(0, "town_center", st.x - 1 + r, st.y - 1, true)
	s.apply_cmd(1, {"t": "choose_civ", "civ": "egyptians"})
	print("choose too early -> civ: ", p.civ)
	s.apply_cmd(1, {"t": "research", "b": tc.id, "tech": "nile_granaries"})
	print("civ tech before founding queued: ", tc.queue.size())
	s.apply_cmd(1, {"t": "research", "b": tc.id, "tech": "bronze_age"})
	s.apply_cmd(1, {"t": "research", "b": tc.id, "tech": "tools"})
	for i in 700: s.step()
	print("points: ", p.tech_points, " / ", s.civ_points_needed(), "  can choose: ", s.can_choose_civ(0))
	var farm_before := s.pstat(0, "building:farm", "resource_amount")
	s.apply_cmd(1, {"t": "choose_civ", "civ": "egyptians"})
	print("civ now: ", p.civ, "  farm food ", farm_before, " -> ", s.pstat(0, "building:farm", "resource_amount"))
	s.apply_cmd(1, {"t": "choose_civ", "civ": "hittites"})
	print("second choice ignored -> civ: ", p.civ)
	s.apply_cmd(1, {"t": "research", "b": tc.id, "tech": "hattusa_walls"})
	print("other civ's tech queued: ", tc.queue.size())
	s.apply_cmd(1, {"t": "research", "b": tc.id, "tech": "nile_granaries"})
	print("own civ tech queued: ", tc.queue.size())
	for i in 320: s.step()
	print("researched: ", p.techs.keys(), "  farm food now ", s.pstat(0, "building:farm", "resource_amount"))
	for e in s.events: print("  event: ", e.msg)
	get_tree().quit()
