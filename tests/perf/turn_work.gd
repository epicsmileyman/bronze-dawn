extends "res://tests/kit.gd"
## What a turn of the view costs: a walled town (houses, storehouses, long walls, gates, fields), the game
## standing still, the view turned at the speed of a held Q / E at 60 frames a second and at a quarter of it.
## Prints the work done (buckets of still things filled again, pictures made) and the script time a frame.
##   TURNS=<n> full turns at the first speed (2; a quarter of that at the slow one); SHOT=<file>: instead, a picture of the town at two angles 1.4
##   degrees apart, side by side.
const PARTS := ["gs:check", "gs:build", "gs:commit", "find:prep", "ent:find", "ent:draw", "draw:static"]


func _ready() -> void:
	checks = false
	await start({"seed": 21, "map": "plains"}, 0)
	g.vision.reveal_all = true
	Settings.set_v("view_rotation", 2)
	for k in ["gpu_units", "gpu_statics"]:
		Settings.set_v(k, true)
	s.season_ticks = 0
	var o := start_tile()
	for id in s.order.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty() or e.k == "u" or not e.has("tx") or (e.k == "b" and e.owner == me):
			continue
		if absi(int(e.tx) - o.x) < 17 and absi(int(e.ty) - o.y) < 17:
			s.kill(e)
	var kinds := ["house", "storehouse", "house", "barracks", "farm", "temple", "house", "smithy"]
	var n := 0
	for y in range(-10, 10, 4):
		for x in range(-10, 10, 4):
			var kind: String = kinds[n % kinds.size()]
			if Mods.data.buildings.has(kind) and s.area_free(o.x + x, o.y + y, int(Mods.data.buildings[kind].get("size", 1))):
				s.spawn_building(me, kind, o.x + x, o.y + y, true)["rot"] = n % 4 if kind != "farm" else 0
			n += 1
	var walls := 0
	for ring in [12, 14]:
		for k in range(-ring, ring + 1):
			for t in [Vector2i(k, -ring), Vector2i(k, ring), Vector2i(-ring, k), Vector2i(ring, k)]:
				var w := "palisade" if ring == 14 else "brick_wall"
				if s.area_free(o.x + t.x, o.y + t.y, 1):
					s.spawn_building(me, w, o.x + t.x, o.y + t.y, true)
					walls += 1
	run(5)
	g.paused = true
	var shot := OS.get_environment("SHOT")
	g.zoom_level = 2.0 if shot != "" else 1.0
	g._apply_zoom()
	if shot != "":
		var pair := []
		for k in [20, 21]:
			g.set_view_angle(TAU * k / 256.0)
			g.view_target = g.view_angle
			g.cam.position = g.iso(o.x + 5.0, o.y + 5.0)
			g._turned_ms = -100000
			for i in 40:
				await frame(g)
			var im := get_viewport().get_texture().get_image()
			pair.append(im.get_region(Rect2i(im.get_width() / 2 - 400, im.get_height() / 2 - 330, 800, 660)))
		var both := Image.create(1608, 660, false, pair[0].get_format())
		both.fill(Color.WHITE)
		both.blit_rect(pair[0], Rect2i(0, 0, 800, 660), Vector2i.ZERO)
		both.blit_rect(pair[1], Rect2i(0, 0, 800, 660), Vector2i(808, 0))
		both.save_png(shot)
		finish("turn_work")
		return
	g.cam.position = g.iso(o.x, o.y)
	for i in 60:
		await frame(g)
	print("town: %d buildings, %d of them wall pieces; %d buckets, %d with buildings" % [s.buildings_of(me).size(), walls, g._gs_cell.size(), g._gs_bcells.size()])
	var turns := maxi(1, int(OS.get_environment("TURNS")) if OS.get_environment("TURNS") != "" else 2)
	for deg in [1.65, 0.4125]:
		var frames := int(round(360.0 * turns / 1.65))
		var filled := 0             # (buckets with buildings filled again; the rest is new ground coming into view)
		var at := {}
		for ck in g._gs_bcells:
			at[ck] = g._gs_cell[ck][6]
		var mem0 := OS.get_static_memory_usage()
		var obj0 := int(Performance.get_monitor(Performance.OBJECT_COUNT))
		g._gs_nbuilt = 0
		g._gs_nquick = 0
		var before: Dictionary = g.perf_us.duplicate()
		for i in frames:
			g.set_view_angle(g.view_angle + deg_to_rad(deg))
			g.view_target = g.view_angle
			g.cam.position = g.iso(o.x, o.y)
			await frame(g)
			for ck in g._gs_bcells:
				var a: float = g._gs_cell[ck][6]
				if at.get(ck, INF) != a:
					at[ck] = a
					filled += 1
		var line := ""
		for k in PARTS:
			line += "  %s %.3f" % [k, (int(g.perf_us.get(k, 0)) - int(before.get(k, 0))) / 1000.0 / frames]
		print("TURN %.2f deg a frame, %d frames: buckets filled again %.2f a frame, those with buildings %.2f, turned in place %.2f; new objects %d, memory %+.2f MB; ms a frame:%s" % [
			deg, frames, float(g._gs_nbuilt) / frames, float(filled) / frames, float(g._gs_nquick) / frames,
			int(Performance.get_monitor(Performance.OBJECT_COUNT)) - obj0, (OS.get_static_memory_usage() - mem0) / 1048576.0, line])
	finish("turn_work")
