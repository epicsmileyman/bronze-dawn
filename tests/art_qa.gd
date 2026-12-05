extends Node
## Building art: every building picture (base and each civilization, every construction stage) has its
## other three sides (<name>_v1/_v2/_v3.png, used when the view or the building is turned) of exactly
## the same size, and the game finds them.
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
			if not f.ends_with(".png") or f.get_basename().right(3) in ["_v1", "_v2", "_v3"] or f.begins_with("farm"):
				continue
			var base: String = d.path_join(f)
			var a: Texture2D = load(base)
			for v in [1, 2, 3]:
				var side: String = base.get_basename() + "_v%d.png" % v
				check(ResourceLoader.exists(side), "%s has side %d" % [base, v])
				if ResourceLoader.exists(side):
					var b: Texture2D = load(side)
					check(a.get_size() == b.get_size(), "%s: side %d is the same size" % [base, v])
			check(not ResourceLoader.exists(base.get_basename() + "_turned.png"), "%s: no leftover turned picture" % base)
			n += 1
	check(n >= 150, "checked %d building pictures" % n)
	var g = preload("res://scripts/game.gd").new()
	check(g.view_art("res://mods/core/sprites/buildings/tc_2.png", 1) == ["res://mods/core/sprites/buildings/tc_2_v1.png", false], "the game finds a building's other sides")
	check(g.view_art("res://mods/core/sprites/buildings/tc_2.png", 6) == ["res://mods/core/sprites/buildings/tc_2_v2.png", false], "...counting turns round past four")
	check(g.view_art("res://mods/core/sprites/buildings/farm_2.png", 1) == ["res://mods/core/sprites/buildings/farm_2.png", true], "...and mirrors art that has no other sides")
	g.free()
	print("===== ART QA: %d passed, %d failed =====" % [passes, fails])
	get_tree().quit(1 if fails else 0)
