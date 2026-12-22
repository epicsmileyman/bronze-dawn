extends "res://tests/kit.gd"
## Which way things face at 8 view angles, both sides: animals stand on their own shadow (not a picture's
## width beside it), shooters and workers face their target even after walking away from it, charging
## animals face the way they run, walkers the way they walk. Units are read back from what was drawn: the
## plain path, the gpu_units meshes, and with multi_core (tools/check.sh mc) the view_threads ones.
## OUT=<folder>: pictures too.
const DIRS := [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]
const EDGE := 7.0                 # (px on screen: straighter above or below than this has no side)
var c := Vector2i(-1, -1)         # the middle of an empty stretch
var out := ""


func _side(from: Vector2, to: Vector2) -> float:
	return (g.iso(to.x, to.y) - g.iso(from.x, from.y)).x


func _at(e: Dictionary) -> Vector2:
	return Vector2(e["x"], e["y"]) / float(Sim.M)


## Frames until the last step is what is on screen (the game's clock stopped: with multi_core it would step on).
func _drawn() -> void:
	Engine.time_scale = 0.0
	for i in 60:
		await get_tree().process_frame
		if i >= 2 and (not g._gu_on or g._gu_shown < 0 or g._gu_task < 0):
			break
	Engine.time_scale = 1.0
	s = real(g)


## New animals are among what is drawn a few frames after the step that brought them, not at once: a handful at 500
## frames a second (how soon: still_qa). Until they are, and that picture is there.
func _new_still(list: Array) -> void:
	Engine.time_scale = 0.0
	var until := Time.get_ticks_msec() + 3000
	while not g._gs_cell.is_empty() and list.any(func(b): return not b.id in g._gs_special) and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	check(Time.get_ticks_msec() < until, "new animals are drawn at all")
	Engine.time_scale = 1.0
	await _drawn()


## Every unit drawn last: [its feet, the way it faces].
func _faces() -> Array:
	var r := []
	for i in g._u_pos.size():
		if g._u_pos[i].x != INF:
			r.append([g._u_pos[i], int(g._u_face[i]) - 1])
	if g._gu_on:
		for b in g._gu_bands:
			for mt in b[2]:
				var buf: PackedFloat32Array = mt[0].buffer
				for i in range(0, buf.size(), 16):
					if buf[i + 11] > 0.99:
						r.append([Vector2(buf[i + 3] + buf[i] / 2.0, buf[i + 7] + buf[i + 5] * 0.9), 1 if buf[i + 14] > 0 else -1])
	return r


func _face_at(all: Array, at: Vector2) -> int:
	var best := 0
	var bd := 14.0
	for f in all:
		var d: float = f[0].distance_to(at)
		if d < bd:
			bd = d
			best = f[1]
	return best


func _snap(name: String) -> void:
	if out != "":
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])


func _pin(t: Dictionary) -> void:
	t.x = c.x * Sim.M + Sim.M / 2
	t.y = c.y * Sim.M + Sim.M / 2
	t.path = []
	t.st = "idle"


func _clear(list: Array) -> void:
	s = real(g)
	for e in list:
		if s.ents.has(e.id):
			s.kill(e)
	run(1)


func _ready() -> void:
	checks = false                # (it puts things on the map by hand)
	out = OS.get_environment("OUT")
	await start({"seed": 77, "map": "plains", "size": "small"}, 1)
	g.ais.clear()
	g.vision.reveal_all = true
	for k in ["scenery", "weather", "ground_details", "blood"]:
		Settings.set_v(k, false)
	Settings.set_v("view_rotation", 2)
	g.zoom_level = 1.4
	g._apply_zoom()
	var st := start_tile()
	for h in [7, 6]:
		for y in range(10, s.N - 10):
			for x in range(10, s.N - 10):
				if c.x < 0 and absi(x - st.x) + absi(y - st.y) > 16 and s.area_free(x - h, y - h, h * 2 + 1):
					c = Vector2i(x, y)
	check(c.x > 0, "an empty stretch to test on")
	for deg in [0, 45, 90, 135, 180, 225, 270, 315]:
		g.set_view_angle(deg_to_rad(deg))
		g.view_target = g.view_angle
		g.cam.position = g.iso(c.x + 0.5, c.y + 0.5)
		await _animals(deg)
		await _boars(deg)
		await _tower(deg)
		for gpu in [false, true]:
			Settings.set_v("gpu_units", gpu)
			await _units(deg, "gpu" if gpu else "plain")
	g.set_view_angle(1.0)
	check(g._face({"x": 0, "y": 0, "face": 1}) != 0, "a body (no id) faces some way in a turned view")
	finish("facing_qa")


## Two archers inside a tower, shooting at an enemy on each side of it in turn; then the view turned
## round without another arrow.
func _tower(deg: int) -> void:
	s = real(g)
	var tw := s.spawn_building(me, "wood_tower", c.x, c.y, true)
	var us := [s.spawn_unit(me, "archer", c.x + 1, c.y), s.spawn_unit(me, "slinger", c.x, c.y + 1)]
	s.apply_cmd(Net.my_id(), {"t": "garrison", "ids": us.map(func(u): return u.id), "tgt": tw.id})
	run(20)
	s = real(g)
	check(tw.get("garrison", []).size() == 2, "%d deg: two archers inside the tower" % deg)
	var mid := Vector2(c) + Vector2(0.5, 0.5)
	var looks := 0
	var bad := []
	for i in 8:
		s = real(g)
		var t := s.spawn_unit(1 - me, "villager", c.x + DIRS[i].x * 4, c.y + DIRS[i].y * 4)
		t.hp = 100000
		var from: int = s.tick
		for n in 6:
			run(4)
			await _drawn()
		if deg % 90 == 0 or deg == 45:
			_snap("tower_%03d_%d" % [deg, i])
		var sx := _side(mid, _at(t))
		var turned := []
		for k in 2:
			var u: Dictionary = g.sim.ents[tw.id].garrison[k]
			if absf(sx) > EDGE and int(u.act_tick) > from:
				looks += 1
				if g._tower_face(g.sim.ents[tw.id].garrison, k) != (1 if sx > 0 else -1):
					bad.append([DIRS[i], u.type])
				turned.append(k)
		g.set_view_angle(deg_to_rad(deg + 100))
		sx = _side(mid, _at(t))
		for k in turned:
			if absf(sx) > EDGE and g._tower_face(g.sim.ents[tw.id].garrison, k) != (1 if sx > 0 else -1):
				bad.append([DIRS[i], "after turning"])
		g.set_view_angle(deg_to_rad(deg))
		g.view_target = g.view_angle
		s = real(g)
		s.kill(t)
	check(looks >= 12 and bad.is_empty(), "%d deg: archers in a tower face what they shoot at (%d looks, wrong: %s)" % [deg, looks, bad])
	_clear([tw])
	_clear(us)


## Grazing and dead animals, facing each way: what they add to the picture is round their own tile.
func _animals(deg: int) -> void:
	g.zoom_level = 1.0                # (all twelve in the picture)
	g._apply_zoom()
	g.hud.visible = false
	await _drawn()
	var before: Image = get_viewport().get_texture().get_image()
	var list := []
	var kinds := ["hare", "gazelle", "ostrich", "deer", "boar", "aurochs"]
	s = real(g)
	for i in kinds.size():
		for j in 2:
			var a := Vector2(DIRS[i]) * (3.5 if i % 2 == 0 else 2.6) + Vector2(DIRS[i]) * j * 3.0
			var b := s.spawn_resource(kinds[i], c.x + int(round(a.x)), c.y + int(round(a.y)))
			b.face = 1 if (i + j) % 2 == 0 else -1
			b.alive = j == 0
			list.append(b)
	run(1)
	await _drawn()
	await _new_still(list)
	var img: Image = get_viewport().get_texture().get_image()
	_snap("animals_%03d" % deg)
	var k: float = img.get_width() / get_viewport().get_visible_rect().size.x
	var zoom: float = g.cam.zoom.x * k
	var off := []
	for b in list:
		var rd: Dictionary = Mods.data.resources[b.type]
		var w: float = Mods.tex(rd.sheet).get_width() / float(rd.sheet_frames) * zoom
		var p: Vector2 = get_viewport().get_canvas_transform() * g.iso(b.tx + 0.5, b.ty + 0.5) * k
		# new pixels just above its feet, in its own frame and in the two next to it
		var got := [0, 0, 0]
		for y in range(int(p.y - 12 * zoom), int(p.y + 4 * zoom)):
			for x in range(int(p.x - w * 1.5), int(p.x + w * 1.5)):
				if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
					continue
				var q := img.get_pixel(x, y)
				var o := before.get_pixel(x, y)
				# (the same ground, only darker: its shadow, which falls beside it)
				var f := q.get_luminance() / maxf(0.01, o.get_luminance())
				if f < 1.0 and absf(q.r - o.r * f) + absf(q.g - o.g * f) + absf(q.b - o.b * f) < 0.12:
					continue
				if absf(q.r - o.r) + absf(q.g - o.g) + absf(q.b - o.b) > 0.6:
					got[clampi(int((x - p.x + w * 1.5) / w), 0, 2)] += 1
		if got[1] < 8 or got[0] + got[2] > got[1]:
			off.append("%s face %d %s" % [b.type, b.face, got])
	check(off.is_empty(), "%d deg: animals stand on their shadow, not beside it: %s" % [deg, off])
	g.zoom_level = 1.4
	g._apply_zoom()
	g.hud.visible = true
	_clear(list)


func _boars(deg: int) -> void:
	var list := []
	var all := []
	s = real(g)
	for i in 8:
		var b := s.spawn_resource("boar", c.x + DIRS[i].x * 2, c.y + DIRS[i].y * 2)
		var v := s.spawn_unit(me, "villager", c.x + DIRS[i].x * 6, c.y + DIRS[i].y * 6)
		v.hp = 100000
		b.angry = v.id
		b.ax = b.tx * Sim.M + Sim.M / 2
		b.ay = b.ty * Sim.M + Sim.M / 2
		b.calm_at = s.tick + 1000
		s._beasts.append(b.id)
		list.append(b)
		all.append_array([b, v])
	var looks := 0
	var bad := []
	for n in 8:
		var was := list.map(func(b): return Vector2(b.ax, b.ay) / float(Sim.M))
		run(1)
		await _drawn()
		if n == 0:
			await _new_still(list)       # (one not drawn yet has not been seen to run anywhere)
		for i in 8:
			var b: Dictionary = list[i]
			var sx := _side(was[i], Vector2(b.ax, b.ay) / float(Sim.M)) if b.has("ax") else 0.0
			if n > 0 and absf(sx) > 1.0:
				looks += 1
				if g._beast_face(g.sim.ents[b.id], Vector2.ZERO) != (1 if sx > 0 else -1):
					bad.append(DIRS[i])
	_snap("boars_%03d" % deg)
	check(looks >= 20 and bad.is_empty(), "%d deg: charging boars face the way they run (%d looks, wrong: %s)" % [deg, looks, bad])
	_clear(all)


func _units(deg: int, how: String) -> void:
	# walking away from the enemy in the middle...
	s = real(g)
	var t := s.spawn_unit(1 - me, "villager", c.x, c.y)
	t.hp = 100000
	var us := []
	for d in DIRS:
		var u := s.spawn_unit(me, "archer", c.x + d.x * 2, c.y + d.y * 2)
		us.append(u)
		s.apply_cmd(Net.my_id(), {"t": "move", "ids": [u.id], "x": c.x + d.x * 3, "y": c.y + d.y * 3})
	run(3)
	await _drawn()
	var bad := []
	var all := _faces()
	for i in 8:
		var sx := _side(Vector2(c), Vector2(c + DIRS[i]))
		var v: Dictionary = g.sim.ents[us[i].id]
		if absf(sx) > EDGE and _face_at(all, g.iso(v.x / 1000.0, v.y / 1000.0)) != (1 if sx > 0 else -1):
			bad.append(DIRS[i])
	check(bad.is_empty(), "%d deg, %s: walkers face the way they walk (wrong: %s)" % [deg, how, bad])
	for n in 14:
		run(1)
		_pin(t)
	# ...then shooting at it
	s.apply_cmd(Net.my_id(), {"t": "attack", "ids": us.map(func(u): return u.id), "tgt": t.id})
	var up := {}                      # the ones straight above or below it: the facings seen
	bad = []
	var looks := 0
	for n in 12:
		run(1)
		_pin(t)
		await _drawn()
		if n < 2:
			continue
		all = _faces()
		for i in 8:
			var u: Dictionary = us[i]
			if u.st != "attack" or not u.path.is_empty():
				continue
			var sx := _side(_at(u), _at(t))
			var f := _face_at(all, g.iso(u.x / 1000.0, u.y / 1000.0))
			if absf(sx) > EDGE:
				looks += 1
				if f != (1 if sx > 0 else -1):
					bad.append(DIRS[i])
			else:
				if not up.has(i):
					up[i] = {}
				up[i][f] = true
	_snap("shooters_%03d_%s" % [deg, how])
	check(looks >= 40 and bad.is_empty(), "%d deg, %s: shooters face their target (%d looks, wrong: %s)" % [deg, how, looks, bad])
	check(up.values().all(func(d): return d.size() == 1), "%d deg, %s: one straight above or below its target doesn't flicker (%s)" % [deg, how, up])
	_clear(us + [t])
	# villagers round a tree
	var tr := s.spawn_resource("cedar", c.x, c.y)
	us = []
	for d in DIRS:
		us.append(s.spawn_unit(me, "villager", c.x + d.x, c.y + d.y))
	s.apply_cmd(Net.my_id(), {"t": "gather", "ids": us.map(func(u): return u.id), "tgt": tr.id})
	run(12)
	await _drawn()
	all = _faces()
	bad = []
	looks = 0
	for u in us:
		var sx := _side(_at(u), Vector2(c) + Vector2(0.5, 0.5))
		if u.st == "gather" and u.path.is_empty() and absf(sx) > EDGE:
			looks += 1
			if _face_at(all, g.iso(u.x / 1000.0, u.y / 1000.0)) != (1 if sx > 0 else -1):
				bad.append(_at(u) - Vector2(c))
	check(looks >= 4 and bad.is_empty(), "%d deg, %s: woodcutters face their tree (%d looks, wrong: %s)" % [deg, how, looks, bad])
	_clear(us + [tr])
