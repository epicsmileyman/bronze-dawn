extends "res://tests/kit.gd"
## Building art: every building picture (base and each civilization, every construction stage) has its
## other angles (in <name>_turn.png, a sheet of half-size pictures, VIEW_ANGLES a turn, used as the view or the building
## turns) of exactly the same size, and the game finds them. And every upgrade and civilization has its two picture
## cards for the Upgrades window: painted, and in bare clay.
func _ready() -> void:
	var dirs := ["res://mods/core/sprites/buildings"]
	for c in DirAccess.get_directories_at("res://mods/core/sprites/civs"):
		dirs.append("res://mods/core/sprites/civs/%s/buildings" % c)
	var n := 0
	for d in dirs:
		for f in _pictures(d):
			if not f.ends_with(".png") or f.begins_with("farm") or _is_angle(f.get_basename()) or f.ends_with("_turn.png"):
				continue
			var base: String = d.path_join(f)
			var a: Texture2D = load(base)
			# its other angles: one sheet, SHEET_COLS across and SHEET_ROWS down, each picture half size (drawn 2x)
			var sp: String = base.get_basename() + "_turn.png"
			check(ResourceLoader.exists(sp), "%s has its sheet of angles" % base)
			if ResourceLoader.exists(sp):
				var sh: Texture2D = load(sp)
				check(sh.get_width() == ((a.get_width() + 1) / 2) * Mods.SHEET_COLS and sh.get_height() == ((a.get_height() + 1) / 2) * Mods.SHEET_ROWS,
					"%s: sheet is %d x %d half-size pictures (%dx%d)" % [base, Mods.SHEET_COLS, Mods.SHEET_ROWS, sh.get_width(), sh.get_height()])
				var fr := Mods.tex(sp + "#37")
				check(fr is ScaledFrame and fr.get_width() == ((a.get_width() + 1) / 2) * 2, "%s: a frame draws at full size" % base)
			for v in [1, 64, 127, 255]:
				check(not ResourceLoader.exists(base.get_basename() + "_a%d.png" % v), "%s: no leftover loose angle %d" % [base, v])
			for v in [1, 2, 3]:
				check(not ResourceLoader.exists(base.get_basename() + "_v%d.png" % v), "%s: no leftover quarter-turn picture %d" % [base, v])
			check(not ResourceLoader.exists(base.get_basename() + "_turned.png"), "%s: no leftover turned picture" % base)
			n += 1
	check(n >= 150, "checked %d building pictures" % n)
	g = preload("res://scripts/game/game.gd").new()
	check(g.view_art("res://mods/core/sprites/buildings/tc_2.png", 3) == ["res://mods/core/sprites/buildings/tc_2_turn.png#3", false], "the game finds a building's other angles")
	check(g.view_art("res://mods/core/sprites/buildings/tc_2.png", g.VIEW_ANGLES + 5) == ["res://mods/core/sprites/buildings/tc_2_turn.png#5", false], "...counting round past a full turn")
	check(g.view_art("res://mods/core/sprites/buildings/farm_2.png", g.VIEW_ANGLES / 4) == ["res://mods/core/sprites/buildings/farm_2.png", true], "...and mirrors art that has no other sides on odd quarter turns")
	check(g.view_art("res://mods/core/sprites/buildings/farm_2.png", 9) == ["res://mods/core/sprites/buildings/farm_2.png", false], "...and not near angle 0")
	g.free()
	_check_cards()
	finish("art_qa")


## tools/art/gen_cards.py draws them: upgrades 56x48 art pixels, civilizations 96x48, two screen pixels each.
func _check_cards() -> void:
	var want := {}
	for t in Mods.data["techs"]:
		want[t] = Vector2i(112, 96)
	for c in Mods.data["civs"]:
		want["civ_" + str(c)] = Vector2i(192, 96)
	for id in want:
		for kind in ["", "_relief"]:
			var p := "res://mods/core/sprites/cards/%s%s.png" % [id, kind]
			check(ResourceLoader.exists(p), "%s has its card %s" % [id, p.get_file()])
			if ResourceLoader.exists(p):
				var t: Texture2D = load(p)
				check(Vector2i(t.get_width(), t.get_height()) == want[id], "%s is %s (%dx%d)" % [p.get_file(), want[id], t.get_width(), t.get_height()])
	check(want.size() >= 51, "checked the cards of %d upgrades and civilizations" % want.size())


## The pictures in a folder. (An exported game holds no .png, only what it was imported to: there the folder
## lists its <name>.png.import alone.)
func _pictures(dir: String) -> Array:
	var names := {}
	for f in DirAccess.get_files_at(dir):
		names[f.trim_suffix(".import").trim_suffix(".remap")] = true
	return names.keys()


func _is_angle(b: String) -> bool:
	var i := b.rfind("_a")
	return i > 0 and b.substr(i + 2).is_valid_int()
