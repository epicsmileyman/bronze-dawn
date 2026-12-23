extends Control
## Decorative backdrop for the menus: a little mud-brick town by a river,
## with villagers that path-find around the buildings like in the game.

const LO := -24     # tile range drawn
const HI := 50
const SPEED := 1.1  # tiles per second

var calm := false   # a window stands over the whole screen: the town is darker behind it
var _t := 0.0
var _astar := AStarGrid2D.new()
var _river := {}
var _things := []   # [kind, type, x, y, size]
var _walkers := []  # {pos: Vector2, path: Array, wait: float, face: int, unit: String}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 11
	for y in range(LO, HI):
		_river[y] = 17 + int(sin(y * 0.5) * 1.5)
	_things = [
		["b", "town_center", 9, 11], ["b", "house", 6, 9], ["b", "house", 13, 9], ["b", "house", 6, 15],
		["b", "barracks", 13, 14], ["b", "farm", 2, 12], ["b", "farm", 2, 15], ["b", "temple", 9, 4],
		["r", "palm", 15, 7], ["r", "palm", 16, 11], ["r", "palm", 17, 13], ["r", "palm", 19, 9], ["r", "palm", 20, 12],
		["r", "cedar", 3, 6], ["r", "cedar", 4, 5], ["r", "bush", 7, 6], ["r", "clay", 15, 18], ["r", "metal", 1, 9],
	]
	_astar.region = Rect2i(LO, LO, HI - LO, HI - LO)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()
	for y in range(LO, HI):
		for x in [_river[y], _river[y] + 1]:
			_astar.set_point_solid(Vector2i(x, y), true)
	for t in _things:
		var n := 1
		if t[0] == "b":
			n = int(Mods.data.buildings.get(t[1], {}).get("size", 1))
		t.append(n)
		for yy in range(t[3], t[3] + n):
			for xx in range(t[2], t[2] + n):
				_astar.set_point_solid(Vector2i(xx, yy), true)
	for i in 7:
		var p := _random_spot()
		_walkers.append({"pos": Vector2(p) + Vector2(0.5, 0.5), "path": [], "wait": _rng.randf() * 2.0, "face": 1,
			"unit": "spearman" if i >= 5 else "villager"})


func _random_spot() -> Vector2i:
	for k in 50:
		var p := Vector2i(_rng.randi_range(2, 16), _rng.randi_range(3, 19))
		if not _astar.is_point_solid(p):
			return p
	return Vector2i(8, 16)


func _process(delta: float) -> void:
	_t += delta
	for w in _walkers:
		if w.wait > 0:
			w.wait -= delta
			continue
		if w.path.is_empty():
			var from := Vector2i(floori(w.pos.x), floori(w.pos.y))
			var p := _astar.get_id_path(from, _random_spot())
			if p.size() > 1:
				p.remove_at(0)
				w.path = Array(p)
			else:
				w.wait = 1.0
			continue
		var target: Vector2 = Vector2(w.path[0]) + Vector2(0.5, 0.5)
		var d: Vector2 = target - w.pos
		var step := SPEED * delta
		if (d.x - d.y) != 0:
			w.face = 1 if d.x - d.y > 0 else -1
		if d.length() <= step:
			w.pos = target
			w.path.pop_front()
			if w.path.is_empty():
				w.wait = 0.8 + _rng.randf() * 2.5
		else:
			w.pos += d.normalized() * step
	queue_redraw()


const MENU_CIV := "romans"     # whose buildings and people the menu background shows
const SHORE := "res://mods/core/sprites/tiles/shore/shore_%d_%d.png"


func _is_water(x: int, y: int) -> bool:
	y = clampi(y, LO, HI - 1)
	return x == _river[y] or x == _river[y] + 1


func _iso(x: float, y: float) -> Vector2:
	return Vector2((x - y) * 32.0, (x + y) * 16.0)


func _draw() -> void:
	var sz := size
	draw_rect(Rect2(Vector2.ZERO, sz), Color(0.17, 0.13, 0.10))
	var tiles: Dictionary = Mods.data.game.get("tiles", {})
	if tiles.is_empty():
		return
	var pan := Vector2(sin(_t * 0.05) * 30.0, 0)
	draw_set_transform(Vector2(sz.x * 0.74, sz.y * 0.42) + pan - _iso(10, 11), 0, Vector2.ONE)
	var has_shore := ResourceLoader.exists(SHORE % [15, 0])
	for y in range(LO, HI):
		for x in range(LO, HI):
			var kind := "grass"
			if _is_water(x, y):
				kind = "sand" if has_shore else "water"
			elif posmod(x * 7 + y * 13, 11) < 4 or (x > 5 and x < 13 and y > 8 and y < 16):
				kind = "sand"
			var arr: Array = tiles.get(kind, [])
			if arr.is_empty():
				continue
			var tex := Mods.tex(arr[posmod(x * 3 + y * 5, arr.size())])
			if tex:
				draw_texture(tex, _iso(x, y) - Vector2(32, 0))

	# the river, with rounded banks (same tiles as in a match)
	if has_shore:
		for j in range(LO, HI + 1):
			for i in range(LO, HI + 1):
				var mask := (1 if _is_water(i - 1, j - 1) else 0) | (2 if _is_water(i, j - 1) else 0) \
					| (4 if _is_water(i, j) else 0) | (8 if _is_water(i - 1, j) else 0)
				if mask == 0:
					continue
				var v := 0 if mask != 15 else posmod(i * 7 + j * 13, 4)
				var st := Mods.tex(SHORE % [mask, v])
				if st:
					draw_texture(st, _iso(i, j) - Vector2(32, 16))

	# buildings, resources and walkers sorted back-to-front
	var col := Mods.team_color(1)
	var list := []
	for t in _things:
		list.append([t[2] + t[3] + t[4], 0, t])
	for i in _walkers.size():
		var w: Dictionary = _walkers[i]
		list.append([w.pos.x + w.pos.y, 1, w])
	list.sort_custom(func(a, b): return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	var vi := 0
	for item in list:
		if item[1] == 0:
			var t: Array = item[2]
			var tex: Texture2D
			if t[0] == "b":
				var d: Dictionary = Mods.data.buildings.get(t[1], {})
				if d.is_empty():
					continue
				tex = Mods.team_tex(Mods.civ_sprite(d.sprites[-1], MENU_CIV), col)     # a Roman town
			else:
				var d: Dictionary = Mods.data.resources.get(t[1], {})
				if d.is_empty():
					continue
				tex = Mods.tex(d.sprites[vi % d.sprites.size()])
				vi += 1
			if tex:
				draw_texture(tex, _iso(t[2], t[3]) - Vector2(t[4] * 32, tex.get_height() - t[4] * 32))
		else:
			var w: Dictionary = item[2]
			var d: Dictionary = Mods.data.units.get(w.unit, {})
			var tex := Mods.team_tex(Mods.civ_sprite(d.get("sprite", ""), MENU_CIV), col)
			if tex == null:
				continue
			var fw := tex.get_width() / 5
			var fh := tex.get_height() / maxi(1, int(d.get("rows", 1)))
			var walking: bool = not w.path.is_empty() and w.wait <= 0
			var f := (1 + int(_t * 5) % 2) if walking else 0
			var sp := _iso(w.pos.x, w.pos.y)
			var region := Rect2(f * fw, 0, fw, fh)
			var r := Rect2(sp.x - fw / 2.0, sp.y - fh + fh / 10.0, fw, fh)
			if w.face < 0:
				r.size.x = -fw          # (mirrored where it is: a negative width doesn't move the left edge)
			draw_texture_rect_region(tex, r, region)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if calm:
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.08, 0.05, 0.03, 0.62))
		return
	# morning light from the upper right, and shade on the left where the title and the buttons stand
	var glow := Color(1.0, 0.72, 0.36, 0.26)
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(sz.x, 0), sz, Vector2(0, sz.y)]),
		PackedColorArray([Color(0.3, 0.12, 0.16, 0.2), glow, Color(0.5, 0.2, 0.14, 0.12), Color(0.1, 0.05, 0.1, 0.35)]))
	var dark := Color(0.08, 0.05, 0.03, 0.86)
	var none := Color(0.08, 0.05, 0.03, 0.0)
	var solid := 300.0
	var end := maxf(700.0, sz.x * 0.55)
	draw_rect(Rect2(0, 0, solid, sz.y), dark)
	draw_polygon(PackedVector2Array([Vector2(solid, 0), Vector2(end, 0), Vector2(end, sz.y), Vector2(solid, sz.y)]),
		PackedColorArray([dark, none, none, dark]))
