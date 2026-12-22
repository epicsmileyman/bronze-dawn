class_name Replay
extends RefCounted
## Records a match so it can be played back exactly (the sim is deterministic: same seed + same
## commands in the same order = same game). Used for bug reports: F9 in a match saves the replay,
## a screenshot and a text summary to a folder (user://bug_reports/...).
##
## File: FileAccess.store_var of a Dictionary, zstd-compressed:
##   v, game_version, mod_hash, seed, settings, players (Net.players), plist, colors, my_peer,
##   cmds {tick: [[peer, cmd], ...]} in the exact order they were applied (players then AIs),
##   sums {tick: checksum} every 50 ticks, end_tick.
## While recording, commands are packed into serialized chunks every 50 ticks (`chunks`) and files are
## written on a worker thread, so saving costs the game almost nothing even in a 2-hour match.
## load_file() merges them back into `cmds`.
## Play one back here with tests/manual/replay.tscn (see HANDOFF.md).

const DIR := "user://replays"
const KEEP := 10        # newest replays kept in user://replays
const FORMAT := 1

var data: Dictionary = {}     # data.cmds holds only the commands since the last save
var chunks: Array = []        # PackedByteArray per earlier save: var_to_bytes({tick: [[peer, cmd]...]})
var path := ""
var _task := -1               # background write in progress (WorkerThreadPool task id)


static func start(seed_value: int, plist: Array, colors: Array, settings: Dictionary, players: Dictionary, my_peer: int) -> Replay:
	var r := Replay.new()
	r.data = {
		"v": FORMAT, "game_version": Net.VERSION, "mod_hash": Mods.content_hash,
		"seed": seed_value, "settings": settings.duplicate(true), "players": players.duplicate(true),
		"plist": plist.duplicate(true), "colors": colors.duplicate(), "my_peer": my_peer,
		"cmds": {}, "sums": {}, "end_tick": 0,
		"started": Time.get_datetime_string_from_system(false, true),
	}
	DirAccess.make_dir_recursive_absolute(DIR)
	r.path = "%s/%s.bdreplay" % [DIR, Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")]
	_prune()
	return r


func add(tick: int, peer: int, cmd: Dictionary) -> void:
	var row: Array = data.cmds.get(tick, [])
	if row.is_empty():
		data.cmds[tick] = row
	row.append([peer, cmd.duplicate(true)])


func sum(tick: int, value: int) -> void:
	data.sums[tick] = value
	data.end_tick = tick
	_pack()     # every 50 ticks: a small piece of work, instead of a big one at each save


## Moves the commands since the last pack into a serialized chunk.
func _pack() -> void:
	if not data.cmds.is_empty():
		chunks.append(var_to_bytes(data.cmds))
		data.cmds = {}


func set_end(tick: int) -> void:
	data.end_tick = tick


## Saves in the background: the game only pays for serializing the commands since the last save;
## compressing and writing the file happen on a worker thread. wait=true blocks until it's on disk.
func save(to: String = "", wait: bool = false) -> void:
	_pack()
	var out := data.duplicate()          # a snapshot the thread owns (sums keeps growing here)
	out.sums = data.sums.duplicate()
	out.chunks = chunks.duplicate()      # PackedByteArrays: copy-on-write, cheap
	flush()                              # one write at a time
	_task = WorkerThreadPool.add_task(_write.bind(to if to != "" else path, out))
	if wait:
		flush()


## Waits for a background save to finish.
func flush() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


static func _write(p: String, out: Dictionary) -> void:
	var f := FileAccess.open_compressed(p, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f:
		f.store_var(out)
		f.close()


## Every command recorded so far, {tick: [[peer, cmd], ...]} (for tests and tools; not cheap).
func all_cmds() -> Dictionary:
	return _merge(chunks, data.cmds)


static func _merge(chs: Array, rest: Dictionary) -> Dictionary:
	var out := {}
	for ch in chs:
		var d = bytes_to_var(ch)
		for t in d:
			out[t] = d[t]
	for t in rest:
		out[t] = rest[t]
	return out


static func load_file(p: String) -> Dictionary:
	var f := FileAccess.open_compressed(p, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var d = f.get_var()
	f.close()
	if typeof(d) != TYPE_DICTIONARY:
		return {}
	d.cmds = _merge(d.get("chunks", []), d.get("cmds", {}))
	d.erase("chunks")
	return d


## Plays a recording forward with just the rules (no graphics): fast. Returns {"sim": Sim,
## "mismatch": first tick whose checksum differs from the recording or -1, "broken": first rule-check
## failures if checks is on}.
static func simulate(rep: Dictionary, to: int, checks := false) -> Dictionary:
	var s := Sim.new(Mods.data, rep.plist, int(rep.seed), rep.settings)
	var mismatch := -1
	var broken := []
	var seen := {}
	to = mini(to, int(rep.end_tick))
	while s.tick < to:
		for pc in rep.cmds.get(s.tick + 1, []):
			s.apply_cmd(int(pc[0]), pc[1])
		s.step()
		if s.tick % 50 == 0 and mismatch < 0 and rep.sums.has(s.tick) and int(rep.sums[s.tick]) != s.checksum():
			mismatch = s.tick
		if checks:
			for v in SimChecks.run(s, s.tick % 50 == 0):
				var kind := RegEx.create_from_string("[0-9]+").sub(str(v).split(":")[0], "#", true)
				if not seen.has(kind):
					seen[kind] = true
					broken.append("tick %d (%d:%02d): %s" % [s.tick, s.tick / 600, (s.tick / 10) % 60, v])
	return {"sim": s, "mismatch": mismatch, "broken": broken}


## Newest replay file, or "" if none.
static func newest() -> String:
	var files := _files()
	return "" if files.is_empty() else DIR + "/" + files[-1]


static func _files() -> Array:
	var out := []
	var d := DirAccess.open(DIR)
	if d == null:
		return out
	for fn in d.get_files():
		if fn.ends_with(".bdreplay"):
			out.append(fn)
	out.sort()
	return out


static func _prune() -> void:
	var files := _files()
	while files.size() >= KEEP:
		DirAccess.remove_absolute(DIR + "/" + files.pop_front())
