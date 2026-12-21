extends Node
## Player settings, saved to user://settings.cfg.
## Every option has a default in DEFAULTS; the settings screen and the game read them from here.

signal changed
signal ui_scale_changed

const BASE_HEIGHT := 720.0   # the interface is laid out for a 1280x720 window
const MIN_HEIGHT := 600.0    # never scale so far that the menus stop fitting
const BASE_WIDTH := 1280.0
const MIN_WIDTH := 1066.0

const PATH := "user://settings.cfg"

const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440)]
const FPS_CAPS := [30, 60, 120, 144, 240, 0]   # 0 = unlimited

## Rebindable keys: action -> [label, default key]. The arrow keys always scroll as well.
const KEY_ACTIONS := {
	"cam_up": ["Scroll up", KEY_W],
	"cam_down": ["Scroll down", KEY_S],
	"cam_left": ["Scroll left", KEY_A],
	"cam_right": ["Scroll right", KEY_D],
	"open_upgrades": ["Open upgrades", KEY_T],
	"select_capital": ["Go to Village Center / Leader", KEY_H],
	"idle_villager": ["Next idle villager", KEY_PERIOD],
	"call_to_arms": ["Call villagers to arms", KEY_B],
	"toggle_map": ["Full map", KEY_M],
	"jump_alert": ["Go to last alert", KEY_SPACE],
	"delete_selected": ["Delete selected", KEY_DELETE],
	"toggle_pause": ["Pause (single player)", KEY_P],
	"rotate_building": ["Rotate building (while placing)", KEY_R],
	"view_left": ["Turn the view left", KEY_Q],
	"view_right": ["Turn the view right", KEY_E],
	"bug_note": ["Bug note (picture + what's wrong)", KEY_F1],
	"bug_report": ["Save bug report (replay + screenshot)", KEY_F9],
	"debug_view": ["Debug view (ids and states over units)", KEY_F10],
	"scoreboard": ["Scoreboard", KEY_TAB],
}

const DEFAULTS := {
	# graphics
	"window_mode": 0,          # 0 windowed, 1 fullscreen, 2 borderless fullscreen
	"resolution": 0,           # index into RESOLUTIONS (windowed only)
	"vsync": true,
	"fps_cap": 1,              # index into FPS_CAPS
	"ui_scale": 1.0,
	"ui_auto": true,           # scale the interface with the window size
	"brightness": 1.0,
	"show_fps": false,
	"unit_animations": true,
	"blood": true,             # blood in famines (bodies, bloodied villagers)
	"quality": 1,              # preset: 0 low, 1 medium, 2 high, 3 custom (set when an option below is changed by hand)
	"weather": true,           # falling snow and leaves
	"gpu_weather": false,      # winter snow and blizzard drawn by the graphics card (one mesh moved in a shader)
	"ground_details": true,    # seasonal flowers, leaves, snow drifts and dry grass on the ground
	"chimney_smoke": true,     # smoke from heated homes in winter
	"detail_level": 1,         # small details (carried goods, frost): 0 only close up, 1 normal, 2 at every zoom
	"minimap_rate": 1,         # 0 once a second, 1 three times a second, 2 ten times a second
	"bg_fps": true,            # run at 10 FPS while the game window isn't in front
	"shadow_quality": 2,       # 0 off, 1 people and animals, 2 + buildings and trees, 3 + soft (blurred) shadows
	"post_quality": 1,         # 0 off, 1 colour grading, 2 + glow, 3 + tilt-shift (miniature) blur
	"fx_quality": 2,           # 0 off, 1 low, 2 medium (+ combat sparks), 3 high (+ dust, more particles)
	"pixel_filter": 0,         # 0 sharp pixels, 1 smoothed
	"gpu_units": true,         # plain walking/idle units drawn as depth-banded MultiMeshes (filled once a game step)
	"gpu_statics": true,       # with gpu_units: trees, rocks and bushes (and their shadows) drawn from cached depth-band MultiMeshes
	"gpu_draw_rev": 1,         # (internal) 1: gpu_units/gpu_statics on by default; older settings files get them switched on once
	"gpu_static": false,       # roads, scenery and snow tint drawn once into cached layers (redrawn only when they change)
	"scenery": true,           # rocks, bushes, grass, flowers, reeds; birds, butterflies, fish
	"ground_style": 0,         # 0 natural (blended, drawn by a shader), 1 classic diamond tiles
	"gpu_minimap_fog": false,  # minimap unit dots written into one small texture (one draw) instead of a rect each
	"smooth_fog": true,        # soft edges on the fog of war instead of stepped diamonds
	"season_colors": true,     # tint the world for the season (warm summer, blue winter...)
	"contrast": 1.0,
	"saturation": 1.0,
	"vignette": false,         # darken the screen's corners a little
	# audio
	"vol_master": 0.8,
	"vol_music": 0.45,
	"vol_effects": 0.8,
	"vol_ui": 0.55,
	"mute_unfocused": true,
	"combat_sounds": true,
	"work_sounds": true,
	# controls
	"scroll_speed": 1.0,
	"edge_scroll": true,
	"zoom_speed": 1.0,
	"invert_zoom": false,
	"default_zoom": 2.0,
	"keys": {},                # action -> keycode, only for keys the player changed
	# gameplay
	"always_show_health": false,
	"show_progress_bars": true,
	"show_hints": true,
	"hover_info": true,
	"view_rotation": 1,        # 0 off, 1 quarter turns (Q / E), 2 free (also middle-mouse drag)
	"attack_alerts": true,
	"idle_alerts": false,
	"message_time": 6.0,
	"game_speed": 1.0,         # single player only
	"multi_core": false,       # the game's step on a second processor core (on by default with 6+ processor threads: default_of)
	"fog_spread": false,       # the fog's work spread over several frames (no single frame carries a big lump of it; the fog may trail a frame or two behind) (experimental)
	"view_threads": false,     # with multi_core: drawing-side work done on other cores (the minimap's count of every unit; the gpu_units batches) (experimental)
	"pause_in_menu": true,     # single player only
	"confirm_resign": true,
	"shortage_alerts": true,   # say when the houses are full or something stalls for want of a material
	# updates
	"update_repo": "",         # GitHub owner/name; empty = the one built into the game (project setting)
	"update_check": true,      # look for a new version when the game starts
}

var values: Dictionary = {}
var player_name := ""
var last_code := ""

# Old code reads these as plain properties; keep them working.
var fullscreen: bool:
	get: return int(get_v("window_mode")) != 0
var ui_scale: float:
	get: return effective_ui_scale()
var _applied_scale := -1.0
var scroll_speed: float:
	get: return float(get_v("scroll_speed"))
	set(v): values["scroll_speed"] = v
var edge_scroll: bool:
	get: return bool(get_v("edge_scroll"))
	set(v): values["edge_scroll"] = v
var default_zoom: float:
	get: return float(get_v("default_zoom"))
	set(v): values["default_zoom"] = v
var always_show_health: bool:
	get: return bool(get_v("always_show_health"))
	set(v): values["always_show_health"] = v


const MC_KEYS := ["multi_core", "view_threads"]
const MC_REV := 4            # which default of theirs a file was saved under (see _load_file)


func _ready() -> void:
	load_settings()
	apply_keys()
	apply()
	get_tree().root.size_changed.connect(apply_ui_scale)


## What each graphics preset sets (Low is for slow PCs and laptops on battery).
const QUALITY_PRESETS := [
	{"unit_animations": false, "weather": false, "ground_details": false, "chimney_smoke": false,
		"detail_level": 0, "minimap_rate": 0, "fps_cap": 0, "bg_fps": true, "shadow_quality": 0, "post_quality": 0, "fx_quality": 1},
	{"unit_animations": true, "weather": true, "ground_details": true, "chimney_smoke": true,
		"detail_level": 1, "minimap_rate": 1, "fps_cap": 1, "bg_fps": true, "shadow_quality": 2, "post_quality": 1, "fx_quality": 2},
	{"unit_animations": true, "weather": true, "ground_details": true, "chimney_smoke": true,
		"detail_level": 2, "minimap_rate": 2, "fps_cap": 1, "bg_fps": false, "shadow_quality": 3, "post_quality": 3, "fx_quality": 3},
]
const QUALITY_KEYS := ["unit_animations", "weather", "ground_details", "chimney_smoke", "detail_level", "minimap_rate", "fps_cap", "bg_fps", "shadow_quality", "post_quality", "fx_quality"]


## Pick a preset: sets all its options at once.
func set_quality(i: int) -> void:
	values["quality"] = i
	if i >= 0 and i < QUALITY_PRESETS.size():
		for k in QUALITY_PRESETS[i]:
			values[k] = QUALITY_PRESETS[i][k]
	apply()
	save_settings()
	changed.emit()


var _focused := true

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
		_apply_fps()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true
		_apply_fps()


var benchmarking := false     # the benchmark runs: no frame cap at all, even with the window in the background

func _apply_fps() -> void:
	if benchmarking:
		Engine.max_fps = 0
		return
	var cap: int = FPS_CAPS[clampi(int(get_v("fps_cap")), 0, FPS_CAPS.size() - 1)]
	if not _focused and get_v("bg_fps"):
		cap = 10          # in the background: barely draw (the game itself keeps running at full speed)
	Engine.max_fps = cap


func get_v(key: String):
	return values.get(key, default_of(key))


## An option's default on THIS computer. The same as DEFAULTS but for multi_core and view_threads: on
## with 6 or more processor threads (whatever the make of processor), off below that, where the game's
## own thread would only take time from the drawing. (BD_CORES=<n>: tests pretend to have n threads.)
## (The native sim makes no difference: v1.38 on the player's 16-thread PC at the population cap has
## 470/397/338 frames a second with it on, the slowest 1% at 127-148.)
func default_of(key: String):
	if key == "view_threads":
		return false       # (v1.39 on the player's PC: every stutter of the multi-core runs came from it, see below)
	if key == "multi_core":
		var n := OS.get_processor_count()
		if OS.get_environment("BD_CORES") != "":
			n = int(OS.get_environment("BD_CORES"))
		return n >= 6
	return DEFAULTS[key]


## Change one option, apply it right away and save.
func set_v(key: String, v) -> void:
	values[key] = v
	if key in QUALITY_KEYS:
		# changed by hand: no longer exactly a preset (unless it happens to match one again)
		values["quality"] = 3
		for i in QUALITY_PRESETS.size():
			var same := true
			for k in QUALITY_PRESETS[i]:
				if get_v(k) != QUALITY_PRESETS[i][k]:
					same = false
			if same:
				values["quality"] = i
	if key in ["window_mode", "resolution", "vsync", "fps_cap", "ui_scale", "ui_auto", "bg_fps"]:
		apply()
	save_settings()
	changed.emit()


# ------------------------------------------------------------------ changes waiting for Apply
# The settings window doesn't change anything straight away: what's picked there waits here until
# Apply (apply_pending) or is thrown away (discard_pending). The game keeps reading get_v (what's in
# effect); the window shows peek (what will be, once applied).
signal pending_changed
var pending: Dictionary = {}
var pending_name = null          # a new player name, or null


func peek(key: String):
	return pending[key] if pending.has(key) else get_v(key)


func has_pending() -> bool:
	return pending_count() > 0


## How many options would change on Apply (picking something and picking it back counts as none).
func pending_count() -> int:
	var n := 0
	for k in pending:
		if k != "quality" and str(pending[k]) != str(get_v(k)):
			n += 1
	if pending_name != null and str(pending_name) != player_name:
		n += 1
	return n


func stage(key: String, v) -> void:
	pending[key] = v
	if key in QUALITY_KEYS:
		pending["quality"] = _quality_of(func(k): return peek(k))
	pending_changed.emit()


func stage_name(n: String) -> void:
	pending_name = n
	pending_changed.emit()


## A graphics preset: all its options at once.
func stage_quality(i: int) -> void:
	pending["quality"] = i
	if i >= 0 and i < QUALITY_PRESETS.size():
		for k in QUALITY_PRESETS[i]:
			pending[k] = QUALITY_PRESETS[i][k]
	pending_changed.emit()


## A new key for an action; whoever had that key before gets the action's old key.
func stage_key(action: String, keycode: int) -> void:
	var k: Dictionary = (peek("keys") as Dictionary).duplicate()
	for other in KEY_ACTIONS:
		if other != action and staged_key_for(other) == keycode:
			k[other] = staged_key_for(action)
	k[action] = keycode
	pending["keys"] = k
	pending_changed.emit()


func staged_key_for(action: String) -> int:
	return int((peek("keys") as Dictionary).get(action, KEY_ACTIONS[action][1]))


func staged_key_name(action: String) -> String:
	return OS.get_keycode_string(staged_key_for(action))


## "Reset this tab": the defaults, waiting for Apply like any other change.
func stage_reset(keys: Array) -> void:
	for k in keys:
		pending[k] = default_of(k) if typeof(DEFAULTS[k]) != TYPE_DICTIONARY else {}
	if "quality" in keys:
		pending["quality"] = _quality_of(func(k): return peek(k))
	pending_changed.emit()


func apply_pending() -> void:
	if pending.is_empty() and pending_name == null:
		return
	for k in pending:
		values[k] = pending[k]
	values["quality"] = _quality_of(func(k): return get_v(k))
	if pending_name != null:
		player_name = str(pending_name)
	pending.clear()
	pending_name = null
	apply_keys()
	apply()
	save_settings()
	changed.emit()
	pending_changed.emit()


func discard_pending() -> void:
	pending.clear()
	pending_name = null
	pending_changed.emit()


## Which preset these options match (3 = Custom).
func _quality_of(read: Callable) -> int:
	for i in QUALITY_PRESETS.size():
		var same := true
		for k in QUALITY_PRESETS[i]:
			if read.call(k) != QUALITY_PRESETS[i][k]:
				same = false
		if same:
			return i
	return 3


func load_settings() -> void:
	_load_file()
	_apply_env_overrides()     # (BD_SET: after the file, before anything reads the values)


func _load_file() -> void:
	values = DEFAULTS.duplicate(true)
	for k in MC_KEYS:
		values[k] = default_of(k)
	var c := ConfigFile.new()
	if c.load(PATH) != OK:
		return
	player_name = c.get_value("player", "name", player_name)
	last_code = c.get_value("player", "last_code", last_code)
	for k in DEFAULTS:
		var v = c.get_value("options", k, default_of(k))
		if typeof(v) == typeof(DEFAULTS[k]) or (typeof(DEFAULTS[k]) == TYPE_FLOAT and typeof(v) == TYPE_INT):
			values[k] = v
	# Multi-core's default changed over the versions, and a file holds every option's value whether or not
	# the player ever chose it. "mc_default" in the file (MC_REV when it is saved) says which default the
	# values were saved under, so which of them can only be a choice:
	#   none (before 1.36)  default off: an "off" may be nobody's choice -> this computer's default; "on" was chosen
	#   1    (1.36, 1.37)   default on with 6+ threads: "on" is the default or a choice, "off" was chosen -> both kept
	#   2    (1.38)         default off with the native sim, and 1.38 turned an "on" from 1.36/1.37 off by
	#                       itself: an "off" may be nobody's choice -> this computer's default; "on" is kept
	#   3    (since)        default on with 6+ threads again: whatever the file says is kept
	# (An "off" chosen by hand in a file of the first or third kind can't be told from the default's and
	# is switched on this once; turned off again after that, it stays off: the file is then saved with 3.)
	var mc_rev := int(c.get_value("player", "mc_default", 0))
	if mc_rev == 0 or mc_rev == 2:
		for k in MC_KEYS:
			if values[k] == false:
				values[k] = default_of(k)
	#   4    (since 1.40)   view_threads off by default everywhere. Measured on the player's 16-thread PC at the
	#                       population cap (v1.39): multi_core on + view_threads off = 456/317 frames a second and
	#                       no frame over 25 ms up close and at normal zoom; with view_threads on (multi_core on
	#                       or off) 20-80 frames of 65-85 ms in 8 s. It was never a choice in a file saved before
	#                       this (on by default since 1.36), so such files have it switched off once.
	if mc_rev < 4:
		values.view_threads = false
	# files from before gpu_units/gpu_statics were on by default (saved with them off): switched on once
	# (the picture is the same, gpu_switches_qa; at the population cap the entities pass costs 3 ms a frame instead of 16)
	if int(c.get_value("options", "gpu_draw_rev", 0)) < 1:
		values.gpu_units = DEFAULTS.gpu_units
		values.gpu_statics = DEFAULTS.gpu_statics
		values.gpu_draw_rev = DEFAULTS.gpu_draw_rev
	# settings files from before the tabs existed
	if c.has_section_key("video", "fullscreen") and not c.has_section_key("options", "window_mode"):
		values.window_mode = 1 if c.get_value("video", "fullscreen") else 0
		values.ui_scale = float(c.get_value("video", "ui_scale", 1.0))
		values.scroll_speed = float(c.get_value("controls", "scroll_speed", 1.0))
		values.edge_scroll = bool(c.get_value("controls", "edge_scroll", true))
		values.default_zoom = float(c.get_value("controls", "default_zoom", 2.0))
		values.always_show_health = bool(c.get_value("game", "always_show_health", false))


func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("player", "name", player_name)
	c.set_value("player", "last_code", last_code)
	c.set_value("player", "mc_default", MC_REV)
	for k in values:
		var v = values[k]
		# (an option forced by BD_SET is saved as it was before the forcing, unless changed since)
		if _forced.has(k) and typeof(v) == typeof(_forced[k][0]) and v == _forced[k][0]:
			v = _forced[k][1]
		c.set_value("options", k, v)
	c.save(PATH)


## Test runs: the environment variable BD_SET="key=value,key=value" forces options for this run of
## the game (values as GDScript literals: true, 2, 1.5). Read right after the settings file is (each time it is);
## never written back to it. Empty or unset: nothing happens.
var _forced: Dictionary = {}     # key -> [forced value, the value it replaced]

func _apply_env_overrides() -> void:
	_forced.clear()
	var spec := OS.get_environment("BD_SET").strip_edges()
	if spec == "":
		return
	for part in spec.split(",", false):
		var kv := part.split("=", true, 1)
		var k := kv[0].strip_edges()
		if kv.size() < 2 or not DEFAULTS.has(k):
			push_warning("BD_SET: unknown setting '%s' ignored" % part)
			continue
		var v = str_to_var(kv[1].strip_edges())
		if typeof(DEFAULTS[k]) == TYPE_FLOAT and typeof(v) == TYPE_INT:
			v = float(v)
		if typeof(v) != typeof(DEFAULTS[k]):
			push_warning("BD_SET: '%s' is not a value for %s, ignored" % [kv[1], k])
			continue
		_forced[k] = [v, values[k]]
		values[k] = v
	if not _forced.is_empty():
		print("BD_SET: forced ", ", ".join(_forced.keys().map(func(k): return "%s=%s" % [k, _forced[k][0]])))


func reset_section(keys: Array) -> void:
	for k in keys:
		values[k] = default_of(k) if typeof(DEFAULTS[k]) != TYPE_DICTIONARY else {}
	apply_keys()
	apply()
	save_settings()
	changed.emit()


## How big the menus and HUD are drawn. Auto: 100% at 720p, 150% at 1080p, 200% at 1440p.
func effective_ui_scale() -> float:
	var h := BASE_HEIGHT
	if DisplayServer.get_name() != "headless":
		h = float(DisplayServer.window_get_size().y)
	var w := BASE_HEIGHT * 16.0 / 9.0
	if DisplayServer.get_name() != "headless":
		w = float(DisplayServer.window_get_size().x)
	# auto: as big as fits both ways (a 16:10 or 4:3 screen is narrower than the 1280x720 layout)
	var s: float = minf(h / BASE_HEIGHT, w / BASE_WIDTH) if get_v("ui_auto") else float(get_v("ui_scale"))
	s = minf(s, minf(h / MIN_HEIGHT, w / MIN_WIDTH))
	return maxf(0.5, floorf(s * 20.0 + 0.001) / 20.0)   # (rounded down: rounding up could stop it fitting)


func apply_ui_scale() -> void:
	var s := effective_ui_scale()
	if absf(s - _applied_scale) < 0.001:
		return
	_applied_scale = s
	get_tree().root.content_scale_factor = s
	ui_scale_changed.emit()


func apply() -> void:
	apply_ui_scale.call_deferred()
	_apply_fps()
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if get_v("vsync") else DisplayServer.VSYNC_DISABLED)
	match int(get_v("window_mode")):
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		2:
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			var res: Vector2i = RESOLUTIONS[clampi(int(get_v("resolution")), 0, RESOLUTIONS.size() - 1)]
			var screen := DisplayServer.screen_get_usable_rect()
			res = Vector2i(mini(res.x, screen.size.x), mini(res.y, screen.size.y))
			if DisplayServer.window_get_size() != res:
				DisplayServer.window_set_size(res)
				DisplayServer.window_set_position(screen.position + (screen.size - res) / 2)


# ------------------------------------------------------------------ key bindings
func key_for(action: String) -> int:
	var k: Dictionary = get_v("keys")
	return int(k.get(action, KEY_ACTIONS[action][1]))


func bind_key(action: String, keycode: int) -> void:
	var k: Dictionary = (get_v("keys") as Dictionary).duplicate()
	# a key can only do one thing: whoever had it before gets its old key back
	for other in KEY_ACTIONS:
		if other != action and key_for(other) == keycode:
			k[other] = key_for(action)
	k[action] = keycode
	values["keys"] = k
	apply_keys()
	save_settings()
	changed.emit()


func apply_keys() -> void:
	for a in KEY_ACTIONS:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		InputMap.action_erase_events(a)
		var ev := InputEventKey.new()
		ev.keycode = key_for(a)
		InputMap.action_add_event(a, ev)
	var arrows := {"cam_up": KEY_UP, "cam_down": KEY_DOWN, "cam_left": KEY_LEFT, "cam_right": KEY_RIGHT}
	for a in arrows:
		var ev := InputEventKey.new()
		ev.keycode = arrows[a]
		InputMap.action_add_event(a, ev)


func key_name(action: String) -> String:
	return OS.get_keycode_string(key_for(action))
