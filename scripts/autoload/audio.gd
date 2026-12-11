extends Node
## Sound effects and music. Autoloaded as "Sfx".
## Sounds live in res://sounds/<name>.wav and are made by tools/art/gen_audio.py.

const BUSES := ["Music", "Effects", "UI"]
const VOICES := 16
## A sound can't restart sooner than this (seconds), so a big fight doesn't become noise.
const MIN_GAP := {
	"melee": 0.07, "melee2": 0.07, "arrow": 0.06, "chop": 0.12, "mine": 0.12, "hammer": 0.1,
	"farm": 0.25, "death": 0.08, "ui_click": 0.05, "alert": 8.0,
	"ui_select": 0.06, "ui_command": 0.08, "ui_place": 0.08, "ui_error": 0.25,
}
## Quiet between music tracks (seconds, picked at random in this range): music that never stops wears.
const MUSIC_GAP := [20.0, 45.0]
const UI_SOUNDS := ["ui_click", "ui_select", "ui_command", "ui_error", "ui_place"]

var streams: Dictionary = {}
var _last: Dictionary = {}
var _pool: Array = []
var _next := 0
var music: AudioStreamPlayer
var tracks: Array = []          # music_1, music_2... played in turn
var _track := -1
var _gap_left := 0.0
var _last_click_player: AudioStreamPlayer
var _last_click_t := -100.0
var _focused := true
var counts: Dictionary = {}     # how often each sound was asked for (used by tests)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for b in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	music = AudioStreamPlayer.new()
	music.bus = "Music"
	add_child(music)
	music.finished.connect(func(): _gap_left = randf_range(MUSIC_GAP[0], MUSIC_GAP[1]))
	_load_sounds()
	apply_volumes()
	Settings.changed.connect(apply_volumes)
	# every button in the game clicks
	get_tree().node_added.connect(_on_node_added)
	play_music.call_deferred()


func _load_sounds() -> void:
	var dir := DirAccess.open("res://sounds")
	if dir == null:
		return
	for f in dir.get_files():
		var fname := f.trim_suffix(".import")
		if (fname.ends_with(".wav") or fname.ends_with(".ogg")) and not streams.has(fname.get_basename()):
			var s = load("res://sounds/" + fname)
			if s:
				streams[fname.get_basename()] = s
	var names: Array = streams.keys().filter(func(k): return str(k).begins_with("music_"))
	names.sort()
	for k in names:
		var m = streams[k]
		if m is AudioStreamOggVorbis:
			m.loop = false
		tracks.append(m)


func _on_node_added(n: Node) -> void:
	if n is BaseButton and not n.has_meta("silent"):
		(n as BaseButton).pressed.connect(func(): play("ui_click"))


func play(sound: String, volume_db := 0.0, pitch_jitter := 0.0) -> void:
	if not streams.has(sound) or DisplayServer.get_name() == "headless":
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(sound, -100.0)) < float(MIN_GAP.get(sound, 0.0)):
		return
	_last[sound] = now
	counts[sound] = int(counts.get(sound, 0)) + 1
	# a button that already makes its own sound: no click on top of it
	if sound in UI_SOUNDS and sound != "ui_click" and now - _last_click_t < 0.05 and _last_click_player:
		_last_click_player.stop()
	if sound == "ui_click" and now - float(_last.get("_ui_other", -100.0)) < 0.05:
		return
	if sound in UI_SOUNDS and sound != "ui_click":
		_last["_ui_other"] = now
	var p: AudioStreamPlayer = _pool[_next]
	_next = (_next + 1) % VOICES
	p.stream = streams[sound]
	p.bus = "UI" if sound in UI_SOUNDS else "Effects"
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	p.play()
	if sound == "ui_click":
		_last_click_player = p
		_last_click_t = now


## The next track (they take turns), unless one is playing.
func play_music() -> void:
	if tracks.is_empty() or music.playing or DisplayServer.get_name() == "headless":
		return
	_track = (_track + 1) % tracks.size() if _track >= 0 else randi() % tracks.size()
	music.stream = tracks[_track]
	music.play()


func _process(delta: float) -> void:
	if _gap_left > 0.0:
		_gap_left -= delta
		if _gap_left <= 0.0:
			play_music()


func _lin(v: float) -> float:
	return linear_to_db(maxf(v, 0.0001))


func apply_volumes() -> void:
	var master := float(Settings.get_v("vol_master"))
	if not _focused and Settings.get_v("mute_unfocused"):
		master = 0.0
	AudioServer.set_bus_volume_db(0, _lin(master))
	AudioServer.set_bus_mute(0, master <= 0.001)
	for pair in [["Music", "vol_music"], ["Effects", "vol_effects"], ["UI", "vol_ui"]]:
		var i := AudioServer.get_bus_index(pair[0])
		var v := float(Settings.get_v(pair[1]))
		AudioServer.set_bus_volume_db(i, _lin(v))
		AudioServer.set_bus_mute(i, v <= 0.001)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
		apply_volumes()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true
		apply_volumes()
