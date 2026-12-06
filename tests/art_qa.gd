extends Node
## Building art: every building picture (base and each civilization, every construction stage) has its
## other 127 angles (<name>_a1 .. _a127.png, a 128th of a turn apart, used as the view or the building
## turns) of exactly the same size, and the game finds them.
var passes := 0
var fails := 0


func check(c: bool, what: String) -> void:
	if c:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)


func _ready() -> void:
	var dirs := ["res://mods/core/sprites/buildings"]
	for c in DirAccess.get_directories_at("res://mods/core/sprites/civs"):
		dirs.append("res://mods/core/sprites/civs/%s/buildings" % c)
	var n := 0
	for d in dirs:
		for f in DirAccess.get_files_at(d):
			if not f.ends_with(".png") or f.begins_with("farm") or _is_angle(f.get_basename()):
				continue
			var base: String = d.path_join(f)
			var a: Texture2D = load(base)
			for v in range(1, 128):
				var side: String = base.get_basename() + "_a%d.png" % v
				check(ResourceLoader.exists(side), "%s has angle %d" % [base, v])
				if ResourceLoader.exists(side):
					var b: Texture2D = load(side)
					check(a.get_size() == b.get_size(), "%s: angle %d is the same size" % [base, v])
			for v in [1, 2, 3]:
				check(not ResourceLoader.exists(base.get_basename() + "_v%d.png" % v), "%s: no leftover quarter-turn picture %d" % [base, v])
			check(not ResourceLoader.exists(base.get_basename() + "_turned.png"), "%s: no leftover turned picture" % base)
			n += 1
	check(n >= 150, "checked %d building pictures" % n)
	var g = preload("res://scripts/game.gd").new()
	check(g.view_art("res://mods/core/sprites/buildings/tc_2.png", 3) == ["res://mods/core/sprites/buildings/tc_2_a3.png", false], "the game finds a building's other angles")
	check(g.view_art("res://mods/core/sprites/buildings/tc_2.png", 133) == ["res://mods/core/sprites/buildings/tc_2_a5.png", false], "...counting round past a full turn")
	check(g.view_art("res://mods/core/sprites/buildings/farm_2.png", 32) == ["res://mods/core/sprites/buildings/farm_2.png", true], "...and mirrors art that has no other sides on odd quarter turns")
	check(g.view_art("res://mods/core/sprites/buildings/farm_2.png", 9) == ["res://mods/core/sprites/buildings/farm_2.png", false], "...and not near angle 0")
	g.free()
	print("===== ART QA: %d passed, %d failed =====" % [passes, fails])
	get_tree().quit(1 if fails else 0)


func _is_angle(b: String) -> bool:
	var i := b.rfind("_a")
	return i > 0 and b.substr(i + 2).is_valid_int()
