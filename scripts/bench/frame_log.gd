extends RefCounted
## Where every single frame went, for finding what the slowest ones are made of (the benchmark and
## tests/perf/render_stress). A frame is cut at three of the engine's own signals:
##   game    from process_frame to frame_pre_draw: every _process and every _draw, and the engine's work
##           between them. The game's own timers (game.perf_us) cover part of it; the rest is `unnamed`.
##           (--headless: with the engine's sleep of 1 ms a frame in it.)
##   engine  from frame_pre_draw to frame_post_draw: the drawing orders sent to the graphics card, the
##           buffers handed over, the wait for the screen.
##   between from frame_post_draw to the next process_frame: window messages, input, the frame cap.
## (`unnamed` includes letting go of what the frame's functions held, which no timer inside them sees.)

## The timers that don't sit inside one another: together, the game's named code in a frame.
const TOP := ["process(sim)", "entities", "ground", "tiles", "overlay", "hud", "minimap", "rest", "layers"]
const KEEP := 20000                  # frames kept (a benchmark view has a few thousand)

var g
var rows: Array = []                 # one a frame: [ms whole, ms game, ms engine, ms between, ms named, {part: us}, frame's start (us)]
var _tree: SceneTree
var _t0 := 0                         # process_frame, frame_pre_draw, frame_post_draw of the frame under way
var _t1 := 0
var _t2 := 0
var _before := {}


func start(game) -> void:
	g = game
	rows.clear()
	_t0 = 0
	_tree = g.get_tree()
	if DisplayServer.get_name() == "headless":
		# (with nothing to draw the engine sleeps 6.9 ms a frame: that sleep would sit in every frame's `unnamed`)
		OS.low_processor_usage_mode_sleep_usec = 1000
	_tree.process_frame.connect(_on_frame)
	RenderingServer.frame_pre_draw.connect(_on_pre)
	RenderingServer.frame_post_draw.connect(_on_post)


func stop() -> void:
	if _tree == null:
		return
	_tree.process_frame.disconnect(_on_frame)
	RenderingServer.frame_pre_draw.disconnect(_on_pre)
	RenderingServer.frame_post_draw.disconnect(_on_post)
	_tree = null
	g = null


func _on_pre() -> void:
	_t1 = Time.get_ticks_usec()


func _on_post() -> void:
	_t2 = Time.get_ticks_usec()


func _on_frame() -> void:
	var now := Time.get_ticks_usec()
	if not is_instance_valid(g):
		return
	var us: Dictionary = g.perf_us
	if _t0 > 0 and (_t1 < _t0 or _t2 < _t1):
		_t1 = now             # (nothing is drawn (--headless), so the engine never says so: all of it is the game's part)
		_t2 = now
	if _t0 > 0 and rows.size() < KEEP:
		var parts := {}
		var named := 0
		for k in us:
			var d: int = us[k] - _before.get(k, 0)
			if d > 0:
				parts[k] = d
				if k in TOP:
					named += d
		rows.append([(now - _t0) / 1000.0, (_t1 - _t0) / 1000.0, (_t2 - _t1) / 1000.0, (now - _t2) / 1000.0, named / 1000.0, parts, _t0])
	_before = us.duplicate()
	_t0 = Time.get_ticks_usec()


static func _pct(vals: Array, p: float) -> float:
	return vals[clampi(int(vals.size() * p), 0, vals.size() - 1)]


## The report: for each piece of a frame its average, 99% and worst; then the slowest frames by the
## game's part (what the game itself can do something about), each with its parts over 0.15 ms.
func report(worst := 5) -> Array:
	var out: Array = []
	if rows.is_empty():
		return out
	for c in [[1, "game"], [4, "  named"], [-1, "  unnamed"], [2, "engine"], [3, "between"]]:
		var v: Array = rows.map(func(r): return r[c[0]] if c[0] >= 0 else r[1] - r[4])
		v.sort()
		out.append("%-10s ms: average %.2f, 95%% %.2f, 99%% %.2f, worst %.2f" % [c[1], v.reduce(func(a, b): return a + b, 0.0) / v.size(),
			_pct(v, 0.95), _pct(v, 0.99), v[-1]])
	# the frames a step was taken over in, against the others: the usual (middle) one of each kind says more
	# than the worst, which on a busy computer is any frame something else interrupted
	var landed := rows.filter(func(r): return r[5].has("tick:taking over the step") or r[5].has("tick:finish"))
	var rest := rows.filter(func(r): return not (r[5].has("tick:taking over the step") or r[5].has("tick:finish")))
	for c in [[landed, "frames taking over a step"], [rest, "the other frames"]]:
		if c[0].is_empty():
			continue
		var v: Array = c[0].map(func(r): return r[4])
		v.sort()
		out.append("%s (%d): named ms: middle %.2f, 90%% %.2f, 99%% %.2f" % [c[1], v.size(), _pct(v, 0.5), _pct(v, 0.9), _pct(v, 0.99)])
		var sums := {}
		for r in c[0]:
			for k in r[5]:
				sums[k] = sums.get(k, 0) + r[5][k]
		var ks := sums.keys().filter(func(k): return sums[k] >= 100 * v.size())
		ks.sort_custom(func(a, b): return sums[a] > sums[b])
		out.append("  on average: " + ", ".join(ks.map(func(k): return "%s %.2f" % [k, sums[k] / 1000.0 / v.size()])))
	for by in [[1, "game"], [0, "whole frame"]]:
		var s := rows.duplicate()
		s.sort_custom(func(a, b): return a[by[0]] > b[by[0]])
		out.append("slowest by %s:" % by[1])
		for r in s.slice(0, worst):
			var parts: Dictionary = r[5]
			var keys := parts.keys().filter(func(k): return parts[k] >= 150)
			keys.sort_custom(func(a, b): return parts[a] > parts[b])
			out.append("  %.2f = game %.2f (named %.2f) + engine %.2f + between %.2f | %s" % [r[0], r[1], r[4], r[2], r[3],
				", ".join(keys.map(func(k): return "%s %.2f" % [k, parts[k] / 1000.0]))])
	return out
