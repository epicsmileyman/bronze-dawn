extends Node
## The route finder in Rust (native/bd_sim/src/routes.rs) must find exactly the route Godot's AStarGrid2D
## finds, tile for tile: random grids (open, scattered trees, mazes of walls with a few gaps, walled-in
## places), changed a few tiles at a time as a game does, thousands of searches on each, those for places
## that can't be reached included (they end early in Rust: that is where a difference could creep in).
##   godot --headless --path . res://tests/suite/routes_qa.tscn      SEED=n for other grids

const N := 96
var rng := RandomNumberGenerator.new()


func _grid() -> AStarGrid2D:
	var g := AStarGrid2D.new()          # (as sim_map.gd makes the game's)
	g.region = Rect2i(0, 0, N, N)
	g.cell_size = Vector2(1, 1)
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.update()
	return g


func _tile() -> Vector2i:
	return Vector2i(rng.randi_range(0, N - 1), rng.randi_range(0, N - 1))


func _ready() -> void:
	if not ClassDB.class_exists("BdMove"):
		print("routes_qa: all passed (no native library: nothing to compare)")
		get_tree().quit()
		return
	rng.seed = int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 20261221
	var nat = ClassDB.instantiate("BdMove")
	var n := 0
	var short := 0
	var bad := 0
	var us := [0, 0]
	for kind in 12:
		var g := _grid()
		# scattered trees: from none to nearly half of all tiles
		for i in N * N * [0, 5, 15, 30, 38, 45][kind % 6] / 100:
			g.set_point_solid(_tile(), true)
		# walls right across, some with a gap, and closed rings
		if kind >= 6:
			for k in 6:
				var at := rng.randi_range(5, N - 6)
				var gap := rng.randi_range(-30, N - 1)
				for i in N:
					if i != gap:
						g.set_point_solid(Vector2i(i, at) if k % 2 == 0 else Vector2i(at, i), true)
			for k in 6:
				var c := _tile()
				var r := rng.randi_range(1, 9)
				for y in range(-r, r + 1):
					for x in range(-r, r + 1):
						var t := c + Vector2i(x, y)
						if maxi(absi(x), absi(y)) == r and g.is_in_boundsv(t):
							g.set_point_solid(t, true)
		var goal := _tile()
		for q in 1500:
			for i in rng.randi_range(0, 3):
				var t := _tile()
				var solid := rng.randf() < 0.5
				nat.solid_set(g, t, solid)
				g.set_point_solid(t, solid)
			if q % 5 == 0:
				goal = _tile()          # (several units ask for the same place)
			var from := _tile()
			var partial := q % 4 != 0
			var t0 := Time.get_ticks_usec()
			var want := g.get_id_path(from, goal, partial)
			var t1 := Time.get_ticks_usec()
			var got = nat.find(g, from, goal, partial)
			us[0] += t1 - t0
			us[1] += Time.get_ticks_usec() - t1
			n += 1
			if want.is_empty() or want[-1] != goal:
				short += 1
			if got != want or not got.is_same_typed(want):
				bad += 1
				if bad <= 5:
					print("FAIL: grid %d, search %d, %s -> %s (partial %s): %s, Godot %s" % [kind, q, from, goal, partial, got, want])
	print("  %d searches, %d of them out of reach; Godot %d ms, Rust %d ms" % [n, short, us[0] / 1000, us[1] / 1000])
	if bad > 0 or short < 500 or n - short < 500:
		print("FAIL: %d routes differ (or too few of either kind were tried)" % bad)
		get_tree().quit(1)
		return
	print("routes_qa: all passed (every route the same as Godot's)")
	get_tree().quit()
