extends Node
## Two players' desync reports side by side (when the automatic fingerprint swap didn't happen):
##   A=<folder> B=<folder> godot --path . res://tests/manual/desync_compare.tscn
## Tells: same game setup? first tick their commands differ? first checksum that differs? which units
## differ (from each folder's hashes.var)? and which machine played the rules wrong (each recording is
## replayed here: the one that doesn't match its own recorded checksums ran differently).
func _ready() -> void:
	var dirs := [OS.get_environment("A"), OS.get_environment("B")]
	var reps := []
	var hs := []
	for d in dirs:
		var r := Replay.load_file(d.path_join("replay.bdreplay"))
		if r.is_empty():
			print("COMPARE: can't load ", d)
			get_tree().quit(1)
			return
		reps.append(r)
		var h = {}
		if FileAccess.file_exists(d.path_join("hashes.var")):
			var f := FileAccess.open(d.path_join("hashes.var"), FileAccess.READ)
			h = f.get_var()
		hs.append(h)
	var a: Dictionary = reps[0]
	var b: Dictionary = reps[1]
	for k in ["seed", "game_version", "mod_hash", "plist", "settings"]:
		if str(a.get(k)) != str(b.get(k)):
			print("COMPARE: different %s:\n  A %s\n  B %s" % [k, a.get(k), b.get(k)])
	var end := mini(int(a.end_tick), int(b.end_tick))
	var cmd_diff := -1
	for t in range(1, end + 1):
		if str(a.cmds.get(t, [])) != str(b.cmds.get(t, [])):
			cmd_diff = t
			print("COMPARE: commands differ first at tick %d:\n  A %s\n  B %s" % [t, a.cmds.get(t, []), b.cmds.get(t, [])])
			break
	if cmd_diff < 0:
		print("COMPARE: both received exactly the same commands up to tick %d" % end)
	var sum_diff := -1
	var ticks: Array = a.sums.keys()
	ticks.sort()
	for t in ticks:
		if b.sums.has(t) and int(a.sums[t]) != int(b.sums[t]):
			sum_diff = int(t)
			break
	print("COMPARE: first checksum that differs: tick %d" % sum_diff)
	if sum_diff < 0:
		get_tree().quit()
		return
	# which units: the fingerprints both machines kept
	var ha: Dictionary = hs[0].get("hashes", {}) if hs[0] is Dictionary else {}
	var hb: Dictionary = hs[1].get("hashes", {}) if hs[1] is Dictionary else {}
	var common := []
	for t in ha:
		if hb.has(t):
			common.append(t)
	common.sort()
	var local := Replay.simulate(a, sum_diff)
	for t in common:
		var lines: Array = preload("res://scripts/game/game.gd").diff_hashes(ha[t], hb[t], local.sim)
		if not str(lines[0]).begins_with("0 "):
			print("COMPARE: fingerprints at tick %d (A = mine, B = theirs; 'now here' = A replayed to tick %d):" % [t, sum_diff])
			for l in lines.slice(0, 15):
				print("  ", l)
			break
	# who ran the rules wrong
	for i in 2:
		var r := Replay.simulate(reps[i], sum_diff + 50)
		print("COMPARE: %s replayed here: %s" % ["AB"[i], "matches its own recording" if r.mismatch < 0 else "DIFFERS from its own recording from tick %d (that machine computed something differently)" % r.mismatch])
	get_tree().quit()
