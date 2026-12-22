extends Node
## Each map type, six seeds (as if pressing "New Map" six times): pictures of the terrain (OUT=<folder>), and a check
## that every layout differs but keeps its type's character, everyone can reach everyone, and
## the start areas are dry.   godot --headless --path . res://tests/manual/map_variety.tscn
const Kit = preload("res://tests/kit.gd")

var fails := 0


func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	var cols := [Color8(110, 150, 70), Color8(222, 192, 134), Color8(150, 120, 86), Color8(56, 130, 170)]
	var seeds := [11, 222, 3333, 44444, 555555, 6666666]
	for mp in ["river", "desert", "plains", "lakes", "mountains"]:
		var sheet := Image.create(6 * 150 + 50, 150, false, Image.FORMAT_RGBA8)
		sheet.fill(Color8(30, 22, 16))
		var sigs := {}
		for i in seeds.size():
			var plist := [{"peer": 1, "name": "a", "civ": "wanderers"}, {"peer": -1, "name": "b", "civ": "wanderers"},
				{"peer": -2, "name": "c", "civ": "wanderers"}, {"peer": -3, "name": "d", "civ": "wanderers"}]
			var s := Sim.new(Mods.data, plist, seeds[i], {"map": mp, "size": "medium"})
			var n := s.N
			var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
			var water := 0
			var peaks := 0
			for y in n:
				for x in n:
					var t: int = s.terrain[s.idx(x, y)]
					img.set_pixel(x, y, cols[t])
					var o: int = s.occ[s.idx(x, y)]
					if o != 0 and s.ents.has(o) and str(s.ents[o].type).begins_with("mountain"):
						img.set_pixel(x, y, Color8(70, 54, 42))
						peaks += 1
					if t == 3:
						water += 1
			for st in s.start_tiles:
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						img.set_pixel(clampi(st.x + dx, 0, n - 1), clampi(st.y + dy, 0, n - 1), Color(1, 0.1, 0.1))
				ok(s.terrain[s.idx(st.x, st.y)] != 3, "%s seed %d: start on dry land" % [mp, seeds[i]])
			for k in range(1, s.start_tiles.size()):
				ok(not s.astar.get_id_path(s.start_tiles[0], s.start_tiles[k]).is_empty(), "%s seed %d: players can reach each other" % [mp, seeds[i]])
			var pct := 100.0 * water / (n * n)
			if mp == "mountains":
				print("          mountain tiles %4.1f%%" % (100.0 * peaks / (n * n)))
				ok(peaks > n * n / 40, "mountains seed %d: plenty of mountains" % seeds[i])
				for st in s.start_tiles:
					for dy in range(-7, 8):
						for dx in range(-7, 8):
							var o2: int = s.occ[s.idx(clampi(st.x + dx, 0, n - 1), clampi(st.y + dy, 0, n - 1))]
							if o2 != 0 and s.ents.has(o2) and str(s.ents[o2].type).begins_with("mountain"):
								ok(false, "mountains seed %d: a mountain right by a start" % seeds[i])
			else:
				ok(peaks == 0, "%s: no mountains" % mp)
			print("%-7s seed %-8d water %4.1f%%" % [mp, seeds[i], pct])
			ok(pct > 0.5 and pct < 25.0, "%s seed %d: sensible amount of water (%.1f%%)" % [mp, seeds[i], pct])
			sigs[str(s.terrain).hash()] = true
			img.resize(140, 140, Image.INTERPOLATE_NEAREST)
			sheet.blit_rect(img, Rect2i(0, 0, 140, 140), Vector2i(5 + i * 150, 5))
		ok(sigs.size() == seeds.size(), "%s: every seed gives a different map" % mp)
		Kit.save_shot(sheet, "variety_%s" % mp)
	print("map_variety: %d failures" % fails)
	get_tree().quit(1 if fails > 0 else 0)
