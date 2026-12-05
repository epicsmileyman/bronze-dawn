class_name Replay
extends RefCounted
## Records a match so it can be played back exactly (the sim is deterministic: same seed + same
## commands in the same order = same game). Used for bug reports: F9 in a match saves the replay,
## a screenshot and a text summary to a folder (user://bug_reports/...).
##
## File: FileAccess.store_var of a Dictionary, zstd-compressed:
##   v, game_version, mod_hash, seed, settings, players (Net.players), plist, colors, my_peer,
##   cmds {tick: [[peer, cmd], ...]} in the exact order they were applied (players then AIs),
##   sums {tick: checksum} every 50 ticks, end_tick
## Play one back here with tests/replay.tscn (see HANDOFF.md).

const DIR := "user://replays"
const KEEP := 10        # newest replays kept in user://replays
const FORMAT := 1

var data: Dictionary = {}
var path := ""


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


func set_end(tick: int) -> void:
	data.end_tick = tick


func save(to: String = "") -> bool:
	var p := to if to != "" else path
	var f := FileAccess.open_compressed(p, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var(data)
	f.close()
	return true


static func load_file(p: String) -> Dictionary:
	var f := FileAccess.open_compressed(p, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var d = f.get_var()
	f.close()
	return d if typeof(d) == TYPE_DICTIONARY else {}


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
