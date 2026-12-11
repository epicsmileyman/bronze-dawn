extends Node
func _ready():
	if not Mods.data.units.has("chariot_archer"):
		print("mods: ", Mods.loaded_mods.map(func(m): return m.id), " hash ", Mods.content_hash)
		get_tree().quit()
		return
	print("mods: ", Mods.loaded_mods.map(func(m): return m.id), " hash ", Mods.content_hash, " errors ", Mods.errors)
	print("spearman hp ", Mods.data.units.spearman.hp, " bonus ", Mods.data.units.spearman.get("bonus"))
	print("chariot tex ", Mods.tex(Mods.data.units.chariot_archer.sprite), " stable trains ", Mods.data.buildings.stable.trains)
	var s := Sim.new(Mods.data, [{"peer":1,"name":"a","civ":"hittites"},{"peer":-1,"name":"b","civ":"assyrians"}], 5)
	s.players[0].res = {"food":5000,"wood":5000,"clay":5000,"metal":5000}
	s.players[0].techs["bronze_age"] = true
	s.players[0].techs["the_wheel_of_war"] = true
	s.recompute(0)
	var st: Vector2i = s.start_tiles[0]
	var b := {}
	for r in range(3, 12):
		for dx in range(-r, r + 1):
			if b.is_empty() and s.area_free(st.x + dx - 1, st.y + r - 1, 5):
				b = s.spawn_building(0, "stable", st.x + dx, st.y + r, true)
	for k in 2:
		for y in range(2, 60):
			if s.area_free(k * 3 + 2, y, 2):
				s.spawn_building(0, "house", k * 3 + 2, y, true)
				break
	s.apply_cmd(1, {"t":"train","b":b.id,"u":"chariot_archer"})
	for i in 200: s.step()
	var n := 0
	for id in s.order:
		if s.ents[id].get("type") == "chariot_archer": n += 1
	print("chariots trained: ", n)
	get_tree().quit()
