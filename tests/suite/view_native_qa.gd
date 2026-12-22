extends "res://tests/kit.gd"
## The view's now-and-then jobs in Rust (native/bd_sim/src/view.rs) must give exactly what the GDScript gives: the
## fog's look round and what is in sight on screen (scripts/game/vision.gd), the small map's buildings and dots
## (minimap.gd), the top bar's counting (hud_top.gd) and the lists of buildings with a bar (game_overlay.gd):
## over a few minutes of a four-player game with fighting, as each player, with a blizzard, on several views.

var checked := 0


func _vision(slot: int, native: bool) -> Vision:
	var was: String = Sim.nat_want
	Sim.nat_want = "" if native else "off"
	var v := Vision.new(s, slot, func(_x): return Color.WHITE)
	Sim.nat_want = was
	check((v._nv != null) == native, "the right one looks round (native %s)" % native)
	return v


func _same_vision(a: Vision, b: Vision, tag: String) -> void:
	for f in ["explored", "seen", "cell_left", "vis", "vis_rect", "fog_bytes", "_vis_list"]:
		checked += 1
		check(var_to_bytes(a.get(f)) == var_to_bytes(b.get(f)), "%s: %s differs" % [tag, f])
	check(a.fog_img.get_data() == b.fog_img.get_data(), tag + ": the map's fog differs")
	check(a.fog_main_img.get_data() == b.fog_main_img.get_data(), tag + ": the world's fog differs")


## The rectangles minimap.gd draws one by one, as the library's triangles would have them.
func _shapes_of(mm) -> Array:
	var dots := {}
	var blds: Array = []
	mm._gpu = false
	mm._gather(0, s.active.size(), dots, blds)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var add := func(r: Rect2, c: Color):
		pts.append_array(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]))
		cols.append_array(PackedColorArray([c, c, c, c]))
	for b in blds:
		add.call(Rect2(b[0] - b[2] - 1, b[1] - b[2] / 2.0 - 1, b[2] * 2 + 2, b[2] + 2), Color8(30, 20, 14))
	for b in blds:
		add.call(Rect2(b[0] - b[2], b[1] - b[2] / 2.0, b[2] * 2, b[2]), Mods.team_color(b[3]))
	var px: float = 3.0 if not mm.big else maxf(3.0, mm._frame().size.x / s.N * 0.9)
	for key in dots:
		add.call(Rect2(Vector2((key / 8192) * px, (key % 8192) * px), Vector2(px, px)), Mods.team_color(dots[key]).lightened(0.2))
	return [pts, cols, blds.size(), dots.size()]


func _ready() -> void:
	await start({"seed": 11, "size": "medium"}, 3)
	if not ClassDB.class_exists("BdView"):
		check(g.vision._nv == null, "without the library the GDScript does it")
		finish("view_native_qa")
		return
	if g.back != null:
		g._set_multi_core(false)      # (the steps are made here: with multi-core on, the map and the bars read lists nobody would refresh)
	s = g.sim
	g.set_process(false)
	var mid := Vector2i(s.N / 2, s.N / 2)
	for p in s.players:
		for r in s.resources():
			p.res[r] = 50000
		var c: Vector2i = s.start_tiles[p.slot]
		for bt in ["house", "barracks", "storehouse", "house", "farm", "town_center"]:
			for q in 200:
				var at := c + Vector2i(q * 7 % 25 - 12, q * 11 % 25 - 12)
				if s.area_free(at.x - 1, at.y - 1, int(Mods.data.buildings[bt].get("size", 1)) + 2):
					s.spawn_building(p.slot, bt, at.x, at.y, bt != "house" or q % 2 == 0)
					break
		var ids := []
		for u in Mods.data.units:
			for q in 3:
				var t := s.nearest_free(c, 30)
				ids.append(s.spawn_unit(p.slot, u, t.x, t.y).id)
		for q in 24:
			var t := s.nearest_free(c + Vector2i(q % 5, q / 5), 30)
			var v := s.spawn_unit(p.slot, "villager", t.x, t.y)
			var res := s.nearest_resource(Vector2i(v.x, v.y), ["wood", "food", "clay", "metal"][q % 4], 60)
			if q % 6 != 5 and not res.is_empty():
				s.apply_cmd(p.peer, {"t": "gather", "ids": [v.id], "tgt": res.id})
		s.apply_cmd(p.peer, {"t": "move", "ids": ids, "x": mid.x, "y": mid.y})
	s._update_pop()
	var pairs := []
	for slot in s.players.size():
		pairs.append([_vision(slot, false), _vision(slot, true)])
	var nat = g.vision._nv
	var sizes := [0, 0, 0, 0, 0]
	for moment in 14:
		for i in 40:
			s.step()
		if moment == 9:
			s.disaster = {"active": true, "id": "blizzard", "season": "winter", "start": s.tick, "end": s.tick + 100000}
		# (a few hurt, so that there are bars)
		for slot in s.players.size():
			for id in s.buildings_of(slot).slice(0, moment % 4):
				s.ents[id]["hp"] = maxi(1, int(s.ents[id]["hp"]) - 5)
		var act: Dictionary = s.disaster.duplicate()
		for slot in s.players.size():
			var tag := "moment %d, player %d" % [moment, slot]
			var a: Vision = pairs[slot][0]
			var b: Vision = pairs[slot][1]
			# (with the lists by owner of a multi-core game, every other time)
			b.owned = null
			if moment % 2 == 1:
				b.owned = {}
				for id in s.active:
					b.owned.get_or_add(s.ents[id]["owner"], []).append(id)
			for v in [a, b]:
				v.keep_units = moment % 3 != 0
				v._base_t = 0.0
				v.update(0.3)
				var at: Vector2i = mid if moment % 2 == 0 else s.start_tiles[slot]
				v.update_view(at.x - 20, at.y - 15, at.x + 22, at.y + 18)
				if moment % 4 == 0:
					v.update_view(at.x - 20, at.y - 15, at.x + 22, at.y + 18)      # (nothing changed)
			_same_vision(a, b, tag)
			sizes[0] += b._vis_list.size()
			g.my_slot = slot
			g.vision = b
			var mm = g.hud.minimap
			var want := _shapes_of(mm)
			mm._shapes = []
			check(mm._nat_shapes(), tag + ": the map's shapes")
			check(var_to_bytes(mm._shapes[0]) == var_to_bytes(want[0]), "%s: the map's %d buildings and %d dots stand elsewhere" % [tag, want[2], want[3]])
			check(mm._shapes[1] == want[1], tag + ": the map's colours differ")
			check(mm._shapes[2].size() == want[0].size() / 4 * 6, tag + ": the map's corners")
			sizes[1] += want[2]
			sizes[2] += want[3]
			var cs := []
			var bars := []
			for native in [false, true]:
				b._nv = nat if native else null
				g._mine_at = -1
				g.hud._cs = {}
				g.hud._census(s)
				cs.append(var_to_str(g.hud._cs))
				g._ov_key = []
				g._overlay_lists()
				bars.append([g._ov_bars, g._ov_hurt])
			check(cs[0] == cs[1], "%s: counting people: %s / %s" % [tag, cs[0].left(300), cs[1].left(300)])
			check(bars[0] == bars[1], "%s: buildings with bars: %s / %s" % [tag, bars[0], bars[1]])
			sizes[3] += g.hud._cs.idle.size()
			sizes[4] += bars[0][0].size() + bars[0][1].size()
		s.disaster = act
	g.my_slot = me
	print("compared: %d tables; %d tiles in sight, %d buildings and %d dots on the map, %d idle, %d with bars" % ([checked] + sizes))
	for n in sizes:
		check(n > 50, "enough to compare: %s" % str(sizes))
	finish("view_native_qa")
