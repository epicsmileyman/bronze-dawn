extends Node
## Sound effects, ambience and music. Autoloaded as "Sfx". Only for the ear: it never touches the simulation, and
## has random numbers of its own.
## Files live in res://sounds:
##   <name>.wav / .ogg, or <name>_1, <name>_2 ...   a sound and its variants: play("<name>") picks one, never the same twice running
##   music_calm_<n>, music_battle_<n>, music_menu_<n>   music for building, for battles, for the menu (see KINDS for what
##                                                  stands in when there is none of a kind)
##   amb_day, amb_desert, amb_water, amb_winter     nature, under everything (loops)

const BUSES := ["Music", "Effects", "UI", "Ambience"]
## World sounds go to Effects through one of these, by where on the screen they are (far left ... far right).
const PANS := [-0.45, -0.22, 0.0, 0.22, 0.45]
const VOICES := 12               # for everything but world sounds
## A sound can't restart sooner than this (seconds).
const MIN_GAP := {
	"ui_click": 0.05, "ui_select": 0.06, "ui_command": 0.08, "ui_place": 0.08, "ui_error": 0.25,
	"alert": 8.0, "housing": 8.0, "trained": 3.0, "build_done": 1.5, "research_done": 1.0, "destroyed": 0.8,
}
const UI_SOUNDS := ["ui_click", "ui_select", "ui_command", "ui_error", "ui_place"]
## Sounds with a melody: always at their own pitch and level.
const TUNED := ["alert", "housing", "victory", "defeat", "research_done", "build_done", "trained"]
## Sounds that push the music down while they play (dB).
const DUCKS := {"alert": -3.0, "housing": -2.0, "victory": -8.0, "defeat": -8.0}

## Sounds made by things on the map: [least time between two (s), how many at once, level (dB)]. A big village or
## battle is heard as a few of them, never as all.
const WORLD := {
	"chop": [0.26, 3, -4.0], "mine": [0.30, 3, -4.5], "hammer": [0.24, 3, -4.0], "farm": [0.5, 2, -5.0],
	"melee": [0.12, 4, -1.5], "arrow": [0.14, 3, -2.5], "death": [0.45, 2, -2.0], "splash": [0.3, 2, -1.0],
}
const WORLD_VOICES := 10         # world sounds at once, all kinds together
const WORLD_DELAY := 0.09        # each starts up to this much late: the game's steps are 0.1 s apart, and would tick like a clock

# music
const FADE_IN := 2.5
const FADE_OUT := 3.5
const CALM_GAP := [20.0, 60.0]   # quiet between tracks (seconds, at random in this range): music that never stops wears
const BATTLE_GAP := [2.0, 5.0]
const BATTLE_AFTER := 7.0        # a fight has to have lasted this long before the music follows...
const BATTLE_REST := 20.0        # ...and to have been over this long before it calms down
const FIGHTERS_ON := 3           # how many of my things in it make a fight; and, once the music plays, keep it one
const FIGHTERS_STAY := 2
## Which tracks to play for each mood: the first of these there is any of ("old": music_1, music_2 ...).
const KINDS := {
	"menu": ["menu", "calm", "old"],
	"calm": ["calm", "old", "menu"],
	"battle": ["battle", "calm", "old", "menu"],
}
const AMB_FADE := 0.25           # ambience: full to silent in 4 s

var streams: Dictionary = {}     # file name -> stream (music and ambience: once they have been needed)
var variants: Dictionary = {}    # sound -> the file names it picks from
var counts: Dictionary = {}      # how often each sound was played (used by tests)
var tracks: Dictionary = {}      # "calm", "battle", "menu", "old" -> file names
var music: AudioStreamPlayer     # the track of the moment
var world: Node = null           # the match being played (game_input.gd: setup and _exit_tree)
var rng := RandomNumberGenerator.new()
var silent := false              # nothing to play on (headless)

var _files: Dictionary = {}      # music and ambience: file name -> path
var _last: Dictionary = {}       # sound -> when it last played
var _gap: Dictionary = {}        # world sound -> least time until the next
var _said: Dictionary = {}       # sound -> the file it last used
var _pool: Array = []
var _next := 0
var _voices: Array = []          # of Voice
var _last_click_player: AudioStreamPlayer
var _last_click_t := -100.0
var _focused := true

var mood := "menu"
var _t := 0.0                    # seconds, by the frames (music, ducking and fights go by this)
var _kind := ""                  # which of `tracks` is being played
var _bags: Dictionary = {}       # kind -> file names still to come before any is repeated
var _last_track: Dictionary = {} # kind -> file name
var _loading := ""               # the track being read from disk
var _gap_left := 0.01
var _players: Array = []         # the two music players, for crossfades
var _amp := [0.0, 0.0]
var _amp_to := [0.0, 0.0]
var _duck := 0.0
var _duck_to := 0.0
var _duck_until := -1.0

var _fight_n := 0
var _fight_at := -100.0
var _fight_heat := 0.0
var _fight_rest := 0.0

var _amb: Dictionary = {}        # amb_* -> {p: player, v: level now, to: level wanted}
var _amb_due := 0.0


## One world sound: it waits for its moment, then plays.
class Voice:
	var p: AudioStreamPlayer
	var kind := ""
	var due := -1.0              # starts then (-1: has started)

	func busy() -> bool:
		return due >= 0.0 or p.playing


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	silent = DisplayServer.get_name() == "headless"
	rng.randomize()
	_make_buses()
	for i in VOICES:
		_pool.append(_player("Effects"))
	for i in WORLD_VOICES:
		var v := Voice.new()
		v.p = _player("Effects")
		_voices.append(v)
	for i in 2:
		var p := _player("Music")
		p.finished.connect(_track_over.bind(p))
		_players.append(p)
	music = _players[0]
	_load_sounds()
	apply_volumes()
	Settings.changed.connect(apply_volumes)
	# every button in the game clicks
	get_tree().node_added.connect(_on_node_added)
	set_process(not silent)


func _player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	add_child(p)
	return p


## The mixer. (A bus's effects come before its volume: they do the same whatever the player's sliders say.)
func _make_buses() -> void:
	for b in BUSES:
		_bus(b, "Master")
	for i in PANS.size():
		if PANS[i] != 0.0 and _bus("Pan%d" % i, "Effects"):
			var pan := AudioEffectPanner.new()
			pan.pan = PANS[i]
			AudioServer.add_bus_effect(AudioServer.get_bus_index("Pan%d" % i), pan)
	for b in ["Effects", "UI"]:
		var i := AudioServer.get_bus_index(b)
		if AudioServer.get_bus_effect_count(i) > 0:
			continue
		# nothing piercing: the very top down by about 6 dB
		var shelf := AudioEffectHighShelfFilter.new()
		shelf.cutoff_hz = 5000.0
		shelf.gain = 0.7          # (3 dB at 5 kHz, twice that well above it)
		AudioServer.add_bus_effect(i, shelf)
		if b == "Effects":
			# many at once press each other down instead of adding up
			var c := AudioEffectCompressor.new()
			c.threshold = -16.0
			c.ratio = 3.0
			c.attack_us = 1000.0
			c.release_ms = 220.0
			AudioServer.add_bus_effect(i, c)
	if AudioServer.get_bus_effect_count(0) == 0:
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -3.0
		lim.release = 0.2
		AudioServer.add_bus_effect(0, lim)


func _bus(bus: String, to: String) -> bool:
	if AudioServer.get_bus_index(bus) != -1:
		return false
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, bus)
	AudioServer.set_bus_send(i, to)
	return true


# ------------------------------------------------------------------ files
func _load_sounds() -> void:
	var dir := DirAccess.open("res://sounds")
	if dir == null:
		return
	for f in dir.get_files():
		var fname := f.trim_suffix(".import").trim_suffix(".remap")
		var base := fname.get_basename()
		if not fname.get_extension() in ["wav", "ogg"] or _files.has(base) or streams.has(base):
			continue
		if base.begins_with("music_") or base.begins_with("amb_"):
			_files[base] = "res://sounds/" + fname       # (long ones: read when they are wanted)
		else:
			var s = load("res://sounds/" + fname)
			if s:
				streams[base] = s
	sort_files()


## Which file belongs to what, from the names in `streams` and `_files`.
func sort_files() -> void:
	variants.clear()
	tracks = {"menu": [], "calm": [], "battle": [], "old": []}
	_bags.clear()
	var names: Array = streams.keys()
	for k in _files:
		if not streams.has(k):
			names.append(k)
	names.sort()
	var single := {}             # sounds that have a file without a number
	for n: String in names:
		var cut := n.rfind("_")
		var numbered := cut > 0 and n.substr(cut + 1).is_valid_int()
		var base := n.substr(0, cut) if numbered else n
		if n.begins_with("music"):
			var kind := base.trim_prefix("music").trim_prefix("_")
			tracks[kind if tracks.has(kind) else "old"].append(n)
		elif n.begins_with("amb_"):
			pass
		elif numbered:
			variants.get_or_add(base, []).append(n)
		else:
			single[n] = true
	# (the plain file only where there are no numbered ones)
	for n in single:
		if not variants.has(n):
			variants[n] = [n]
	# (an older pair of names for the same thing)
	if variants.has("melee2"):
		if not (single.has("melee2") and variants.get("melee", []).size() > 1):       # (an old plain one left beside new ones: not that)
			variants["melee"] = variants.get("melee", []) + variants["melee2"]
		variants.erase("melee2")


## Is there a file for this sound?
func has(sound: String) -> bool:
	return variants.has(sound)


## Music and ambience: the stream, or null while it is still being read (ask again next frame).
func _long(file: String) -> AudioStream:
	if streams.has(file):
		return streams[file]
	var path: String = _files[file]
	match ResourceLoader.load_threaded_get_status(path):
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return null
		ResourceLoader.THREAD_LOAD_LOADED:
			var s: AudioStream = ResourceLoader.load_threaded_get(path)
			var loops := file.begins_with("amb_")
			if s is AudioStreamOggVorbis:
				s.loop = loops
			elif s is AudioStreamWAV:
				s.loop_mode = AudioStreamWAV.LOOP_FORWARD if loops else AudioStreamWAV.LOOP_DISABLED
				if loops and s.loop_end <= 0:
					s.loop_end = int(s.get_length() * s.mix_rate)
			streams[file] = s
			return s
		ResourceLoader.THREAD_LOAD_FAILED:
			_files.erase(file)       # (not that one, then)
			sort_files()
			return null
	if ResourceLoader.load_threaded_request(path) != OK:
		_files.erase(file)
		sort_files()
	return null


# ------------------------------------------------------------------ sounds
func _on_node_added(n: Node) -> void:
	if n is BaseButton and not n.has_meta("silent"):
		(n as BaseButton).pressed.connect(func(): play("ui_click"))


## One of the sound's files, not the one it used last.
func _pick(sound: String) -> String:
	var all: Array = variants[sound]
	var i := rng.randi_range(0, all.size() - 1)
	if all.size() > 1 and all[i] == _said.get(sound, ""):
		i = (i + rng.randi_range(1, all.size() - 1)) % all.size()
	_said[sound] = all[i]
	return all[i]


func _dress(p: AudioStreamPlayer, sound: String, db: float, pitch_jitter: float) -> void:
	p.stream = streams[_pick(sound)]
	var jitter := maxf(pitch_jitter, 0.0 if sound in TUNED else 0.04)
	p.pitch_scale = 1.0 + rng.randf_range(-jitter, jitter)
	p.volume_db = db + (0.0 if sound in TUNED else rng.randf_range(-1.5, 1.5))


func play(sound: String, volume_db := 0.0, pitch_jitter := 0.0) -> void:
	if WORLD.has(sound) or sound == "melee2":
		play_at("melee" if sound == "melee2" else sound, Vector2.ZERO, 2.0, volume_db)
		return
	if silent or not variants.has(sound):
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
	p.bus = "UI" if sound in UI_SOUNDS else "Effects"
	_dress(p, sound, volume_db, pitch_jitter)
	p.play()
	if DUCKS.has(sound):
		_duck_to = minf(DUCKS[sound], _duck_to if _t < _duck_until else 0.0)
		_duck_until = maxf(_duck_until, _t + p.stream.get_length())
	if sound == "ui_click":
		_last_click_player = p
		_last_click_t = now


## Could this world sound play now (long enough since the last one, and not too many at once)?
## Cheap: asked before looking for someone on screen who would make it.
func ready_for(sound: String) -> bool:
	if silent or not variants.has(sound):
		return false
	if Time.get_ticks_msec() / 1000.0 - float(_last.get(sound, -100.0)) < float(_gap.get(sound, 0.0)):
		return false
	return playing_now(sound) < int(WORLD[sound][1]) and playing_now() < WORLD_VOICES


## How many world sounds are playing (or about to): of one kind, or all.
func playing_now(sound := "") -> int:
	var n := 0
	for v: Voice in _voices:
		if (sound == "" or v.kind == sound) and v.busy():
			n += 1
	return n


## How much quieter a sound is there on the screen: `at` from the middle (0, 0) to the edges (1, 1), at this zoom.
static func place_db(at: Vector2, zoom: float) -> float:
	return -8.0 * minf(at.length(), 1.5) - clampf(5.0 * log(2.0 / maxf(zoom, 0.1)) / log(2.0), 0.0, 10.0)


static func pan_bus(x: float) -> String:
	var i := clampi(roundi(x * 2.0) + 2, 0, PANS.size() - 1)
	return "Effects" if PANS[i] == 0.0 else "Pan%d" % i


## A sound of something on the map (see WORLD). Returns whether it plays: often it doesn't.
func play_at(sound: String, at: Vector2, zoom := 2.0, volume_db := 0.0) -> bool:
	if not ready_for(sound):
		return false
	var others := 0
	var v: Voice = null
	for o: Voice in _voices:
		if o.busy():
			others += 1
		elif v == null:
			v = o
	var now := Time.get_ticks_msec() / 1000.0
	_last[sound] = now
	_gap[sound] = float(WORLD[sound][0]) * rng.randf_range(0.8, 1.6)
	counts[sound] = int(counts.get(sound, 0)) + 1
	v.kind = sound
	v.p.bus = pan_bus(at.x)
	_dress(v.p, sound, volume_db + float(WORLD[sound][2]) + place_db(at, zoom) - 0.8 * others, 0.0)
	v.due = now + rng.randf_range(0.0, WORLD_DELAY)
	return true


# ------------------------------------------------------------------ every frame
func _process(delta: float) -> void:
	_t += delta
	var now := Time.get_ticks_msec() / 1000.0
	for v: Voice in _voices:
		if v.due >= 0.0 and now >= v.due:
			v.due = -1.0
			v.p.play()
	if world != null and not is_instance_valid(world):
		world = null
	_follow_fight(delta)
	mood = "menu" if world == null else ("battle" if mood == "battle" else "calm")
	_run_music(delta)
	_run_ambience(delta)


# ------------------------------------------------------------------ music
## About once a second from the match: how many of my units and buildings are in a fight (game_input.gd).
func fighting(n: int) -> void:
	_fight_n = n
	_fight_at = _t


## Battle music once a real fight has gone on for a while; back to calm when it has been over for a while.
func _follow_fight(delta: float) -> void:
	var on := world != null and _t - _fight_at < 3.0 and _fight_n >= (FIGHTERS_STAY if mood == "battle" else FIGHTERS_ON)
	if world == null:
		_fight_heat = 0.0
	elif on:
		_fight_heat += delta
		_fight_rest = 0.0
	else:
		_fight_heat = maxf(0.0, _fight_heat - delta * 0.5)
		_fight_rest += delta
	if mood == "calm" and _fight_heat >= BATTLE_AFTER:
		mood = "battle"
	elif mood == "battle" and _fight_rest >= BATTLE_REST:
		mood = "calm"
		_fight_heat = 0.0


## The kind of track for the mood, from those there are.
func _kind_now() -> String:
	for k in KINDS[mood]:
		if not tracks.get(k, []).is_empty():
			return k
	return ""


func _run_music(delta: float) -> void:
	var kind := _kind_now()
	if kind != _kind:
		_amp_to[_players.find(music)] = 0.0       # (what plays now fades away...)
		_loading = ""
		# ...and the next comes in: at once over it for a battle, else after a breath
		_gap_left = 0.01 if _kind == "" or kind == "battle" else (FADE_OUT if _kind == "battle" else 2.0)
		_kind = kind
	if _loading != "":
		if not _loading in tracks.get(_kind, []):
			_loading = ""                 # (could not be read: another one)
			_gap_left = 0.01
		else:
			var s := _long(_loading)
			if s != null:
				_start_track(s)
	elif _gap_left > 0.0:
		_gap_left -= delta
		if _gap_left <= 0.0:
			play_music()
	# ducking: quickly down, slowly back
	var duck := _duck_to if _t < _duck_until else 0.0
	_duck = move_toward(_duck, duck, delta * (15.0 if duck < _duck else 3.0))
	for i in 2:
		var p: AudioStreamPlayer = _players[i]
		if not p.playing:
			continue
		_amp[i] = move_toward(_amp[i], _amp_to[i], delta / (FADE_IN if _amp_to[i] > 0.0 else FADE_OUT))
		if _amp[i] <= 0.0 and _amp_to[i] <= 0.0:
			p.stop()
		else:
			p.volume_db = _lin(sin(_amp[i] * PI / 2.0)) + _duck


## The next track of the kind being played, unless one is playing: each once, in a shuffled order, before any comes again.
func play_music() -> void:
	if silent or _loading != "" or _kind == "" or (music.playing and _amp_to[_players.find(music)] > 0.0):
		return
	var bag: Array = _bags.get_or_add(_kind, [])
	if bag.is_empty():
		bag.append_array(tracks[_kind])
		for i in range(bag.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var b = bag[i]
			bag[i] = bag[j]
			bag[j] = b
		if bag.size() > 1 and bag[-1] == _last_track.get(_kind, ""):
			bag.push_front(bag.pop_back())
	_loading = bag.pop_back()
	_last_track[_kind] = _loading
	var s := _long(_loading)
	if s != null:
		_start_track(s)


func _start_track(s: AudioStream) -> void:
	_loading = ""
	if music.playing:
		music = _players[1 - _players.find(music)]     # (the other one, over the one fading away)
	var i := _players.find(music)
	music.stream = s
	_amp[i] = 0.0
	_amp_to[i] = 1.0
	music.volume_db = _lin(0.0)
	music.play()


func _track_over(p: AudioStreamPlayer) -> void:
	if p == music:
		var gap: Array = BATTLE_GAP if _kind == "battle" else CALM_GAP
		_gap_left = rng.randf_range(gap[0], gap[1])


# ------------------------------------------------------------------ nature
## What the land around the view sounds like: file -> level 0..1. `scene`: {winter, desert, water (share of the view), zoom}.
func amb_levels(scene: Dictionary) -> Dictionary:
	if scene.is_empty():
		return {}
	var out := {}
	var near := clampf(0.55 + 0.25 * float(scene.zoom), 0.6, 1.0)      # (from high up, fainter)
	var land := "amb_desert" if scene.desert and _is_file("amb_desert") else "amb_day"
	var cold: bool = scene.winter and _is_file("amb_winter")
	if cold:
		out["amb_winter"] = near
	out[land] = near * (0.15 if cold else 1.0)
	out["amb_water"] = near * clampf(float(scene.water) * 2.5, 0.0, 1.0) * (0.5 if cold else 1.0)
	return out


func _is_file(n: String) -> bool:
	return _files.has(n) or streams.has(n)


func _run_ambience(delta: float) -> void:
	_amb_due -= delta
	if _amb_due <= 0.0:
		_amb_due = 0.7
		var want := {}
		if world != null and not AudioServer.is_bus_mute(AudioServer.get_bus_index("Ambience")):
			want = amb_levels(world.sound_scene())
		for a in _amb:
			_amb[a].to = 0.0
		for a in want:
			if float(want[a]) > 0.0 and _is_file(a):
				if not _amb.has(a):
					_amb[a] = {"p": _player("Ambience"), "v": 0.0, "to": 0.0}
				_amb[a].to = want[a]
	for a in _amb:
		var r: Dictionary = _amb[a]
		if r.v == r.to and (r.p.playing or r.to == 0.0):
			continue
		if not r.p.playing:
			var s := _long(a) if _is_file(a) else null
			if s == null:
				continue
			r.p.stream = s
			r.p.volume_db = _lin(0.0)
			r.p.play(rng.randf_range(0.0, s.get_length() * 0.9))      # (not from the same bird every time)
		r.v = move_toward(r.v, r.to, delta * AMB_FADE)
		r.p.volume_db = _lin(r.v)
		if r.v <= 0.0 and r.to <= 0.0:
			r.p.stop()


# ------------------------------------------------------------------ volumes
func _lin(v: float) -> float:
	return linear_to_db(maxf(v, 0.0001))


func apply_volumes() -> void:
	var master := float(Settings.get_v("vol_master"))
	if not _focused and Settings.get_v("mute_unfocused"):
		master = 0.0
	AudioServer.set_bus_volume_db(0, _lin(master))
	AudioServer.set_bus_mute(0, master <= 0.001)
	var effects := float(Settings.get_v("vol_effects"))
	for pair in [["Music", float(Settings.get_v("vol_music"))], ["Effects", effects], ["UI", float(Settings.get_v("vol_ui"))],
			["Ambience", effects * float(Settings.get_v("vol_ambience"))]]:       # (nature: a part of the effects)
		var i := AudioServer.get_bus_index(pair[0])
		AudioServer.set_bus_volume_db(i, _lin(pair[1]))
		AudioServer.set_bus_mute(i, pair[1] <= 0.001)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
		apply_volumes()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true
		apply_volumes()
