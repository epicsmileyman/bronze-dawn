extends "res://tests/kit.gd"
## Beaten Paths in a real game: a computer player with the upgrade plays on its own, and its villagers
## wear roads between the town and the woods, fields and rocks they work. Pictures of its town after
## a few minutes (trodden ground showing) and later (roads), close and wide.
## SEASONS=1: after the last picture, one more of the town in each season. PAVE=<minute>: Paved Roads from that game minute on. OUT=<dir> MINS=<game minutes for the last picture, default 20> ANGLE=<view turn, radians>
func _ready() -> void:
	checks = false
	await start({"seed": 77, "map": "plains", "size": "medium", "seasons": "off"}, 1)
	var ai := 1 if me == 0 else 0
	var p: Dictionary = s.players[ai]
	for r in p.res:
		p.res[r] = 1500
	s._learn(ai, "beaten_paths", {})
	g.vision.reveal_all = true
	if OS.get_environment("ANGLE") != "":
		g.set_view_angle(float(OS.get_environment("ANGLE")))
		g.view_target = g.view_angle
	var out := OS.get_environment("OUT")
	var mins := int(OS.get_environment("MINS")) if OS.get_environment("MINS") != "" else 20
	var done := 0
	var pave := int(OS.get_environment("PAVE")) if OS.get_environment("PAVE") != "" else -1
	for at in [4, 10, mins]:
		if pave >= 0 and pave <= at and not s.players[ai].techs.has("paved_roads"):
			run((pave - done) * 60 * Sim.TPS)
			done = pave
			s = real(g)
			s._learn(ai, "paved_roads", {})
		run((at - done) * 60 * Sim.TPS)
		done = at
		s = real(g)
		var c := _town(ai)
		print("PATHS at %d min: %d worn tiles, %d road tiles, %d paved" % [at, s.wear.size(), s.roads.size(), s.paved.size()])
		g.selected = []
		for z in [[1.4, "close"], [0.75, "wide"]]:
			g.cam.position = g.iso(c.x + 0.5, c.y + 0.5)
			g.zoom_level = z[0]
			g._apply_zoom()
			for i in 12:
				await frame(g)
			if out != "":
				get_viewport().get_texture().get_image().save_png("%s/paths_%02dmin_%s.png" % [out, at, z[1]])
	if OS.get_environment("SEASONS") == "1" and out != "":
		s = real(g)
		var order_s: Array = s.D["game"]["seasons"].get("order", [])
		var c := _town(ai)
		for k in order_s.size():
			s.season_ticks = s.tick + 50000       # (pictures only: well into the season, snow fully down)
			s.season_shift = k
			g.cam.position = g.iso(c.x + 0.5, c.y + 0.5)
			g.zoom_level = 1.4
			g._apply_zoom()
			for i in 20:
				await frame(g)
			get_viewport().get_texture().get_image().save_png("%s/season_%d_%s.png" % [out, k + 1, s.season()])
	finish("paths_shot")


## The middle of the roads (or of its town, if there are none yet).
func _town(ai: int) -> Vector2i:
	if s.roads.size() > 0:
		var sx := 0
		var sy := 0
		for i in s.roads:
			sx += i % s.N
			sy += i / s.N
		return Vector2i(sx / s.roads.size(), sy / s.roads.size())
	return s.start_tiles[ai]
