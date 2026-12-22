extends Node
## Updates the game from GitHub (autoload "Updater").
##
## check()    asks GitHub for the repository's latest release: its tag is the version (v1.1 or 1.1)
##            and it must carry the Windows zip (any .zip asset with "windows" in its name).
## download() fetches that zip into user://update/, with progress (dl_frac).
## install()  unpacks it next to the game (inst_frac), swaps the new files in, and restarts.
##
## Swapping in: a running .exe can't be overwritten on Windows, but it can be renamed. So every file
## that's replaced is first renamed to <name>.old, then the new one moved into its place; the .old
## files are deleted the next time the game starts. If anything fails half way, the .old files are
## put back. Only files that are in the zip are touched (settings, saves and other mods stay).
##
## The repository is the "update_repo" setting (owner/name); left empty, the project setting
## application/config/update_repo. For tests: BD_UPDATE_API (instead of https://api.github.com),
## BD_UPDATE_DIR (install folder instead of the exe's), BD_UPDATE_NO_RESTART=1.

signal changed

enum { IDLE, CHECKING, UP_TO_DATE, AVAILABLE, DOWNLOADING, DOWNLOADED, INSTALLING, RESTARTING, FAILED }

const STAGE := ".update_new"         # unpacked here (inside the install folder) before swapping in
const ZIP := "user://update/download.zip"
## What the release zip holds (tools/build_release.sh): only these can have left an .old behind.
const OWN_FILES := ["BronzeDawn.exe", "README.md", "bd_sim.dll"]
const OWN_FOLDER := "mods/core"

var state := IDLE
var message := ""
var latest := ""                     # version of the newest release, e.g. "1.1"
var notes := ""                      # the release's description
var asset_url := ""
var asset_name := ""
var asset_size := 0
var dl_frac := 0.0
var dl_bytes := 0
var inst_frac := 0.0
var checked_once := false

var _http: HTTPRequest


func _ready() -> void:
	# leftovers from the last update (the old exe is free now)
	if can_install():
		get_tree().create_timer(3.0).timeout.connect(cleanup)


static func current() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0"))


func repo() -> String:
	var r := str(Settings.peek("update_repo")).strip_edges()     # (as typed in Settings, even before Apply)
	if r == "":
		r = str(ProjectSettings.get_setting("application/config/update_repo", ""))
	r = r.trim_prefix("https://").trim_prefix("http://").trim_prefix("github.com/").trim_suffix("/").trim_suffix(".git")
	return r


## Only the downloaded game can update itself (running from the Godot editor, there's nothing to swap).
func can_install() -> bool:
	return OS.get_environment("BD_UPDATE_DIR") != "" or OS.has_feature("template")


func install_dir() -> String:
	var d := OS.get_environment("BD_UPDATE_DIR")
	return d if d != "" else OS.get_executable_path().get_base_dir()


## 1.10 is newer than 1.9: compare the numbers one by one.
static func newer(a: String, b: String) -> bool:
	var pa := a.trim_prefix("v").trim_prefix("V").split(".")
	var pb := b.trim_prefix("v").trim_prefix("V").split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return x > y
	return false


func busy() -> bool:
	return state in [CHECKING, DOWNLOADING, INSTALLING, RESTARTING]


func _set_state(st: int, msg: String) -> void:
	state = st
	message = msg
	changed.emit()


func _new_http() -> HTTPRequest:
	if _http != null:
		_http.cancel_request()
		_http.queue_free()
	_http = HTTPRequest.new()
	_http.timeout = 30.0
	_http.max_redirects = 10
	add_child(_http)
	return _http


# ------------------------------------------------------------------ check
func check() -> void:
	if busy():
		return
	if repo().count("/") != 1:
		_set_state(FAILED, "Set the GitHub repository first (owner/name).")
		return
	_set_state(CHECKING, "Checking for updates...")
	var api := OS.get_environment("BD_UPDATE_API")
	if api == "":
		api = "https://api.github.com"
	var h := _new_http()
	h.request_completed.connect(_on_checked, CONNECT_ONE_SHOT)
	var err := h.request("%s/repos/%s/releases/latest" % [api, repo()],
		["User-Agent: BronzeDawn-Updater", "Accept: application/vnd.github+json"])
	if err != OK:
		_set_state(FAILED, "Couldn't reach GitHub (error %d)." % err)


func _on_checked(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	checked_once = true
	if result != HTTPRequest.RESULT_SUCCESS:
		_set_state(FAILED, "Couldn't reach GitHub. Check your internet connection.")
		return
	if code == 404:
		_set_state(FAILED, "No releases found for %s yet." % repo())
		return
	if code != 200:
		_set_state(FAILED, "GitHub answered %d. Try again later." % code)
		return
	var j = JSON.parse_string(body.get_string_from_utf8())
	if typeof(j) != TYPE_DICTIONARY:
		_set_state(FAILED, "GitHub sent something unexpected.")
		return
	latest = str(j.get("tag_name", "")).trim_prefix("v").trim_prefix("V")
	notes = str(j.get("body", "")) if j.get("body") != null else ""
	asset_url = ""
	asset_name = ""
	asset_size = 0
	var want := "windows" if OS.get_name() == "Windows" else OS.get_name().to_lower()
	var fallback := {}
	for a in j.get("assets", []):
		var n := str(a.get("name", "")).to_lower()
		if not n.ends_with(".zip"):
			continue
		if want in n:
			fallback = a
			break
		if fallback.is_empty():
			fallback = a
	if not fallback.is_empty():
		asset_url = str(fallback.get("browser_download_url", ""))
		asset_name = str(fallback.get("name", ""))
		asset_size = int(fallback.get("size", 0))
	if not newer(latest, current()):
		_set_state(UP_TO_DATE, "You have the latest version (v%s)." % current())
	elif asset_url == "":
		_set_state(FAILED, "v%s is out, but its release has no game zip attached." % latest)
	else:
		_set_state(AVAILABLE, "Version %s is available (%s)." % [latest, _mb(asset_size)])


# ------------------------------------------------------------------ download
func download() -> void:
	if busy() or asset_url == "":
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://update"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ZIP))
	dl_frac = 0.0
	dl_bytes = 0
	inst_frac = 0.0
	_set_state(DOWNLOADING, "Downloading v%s..." % latest)
	var h := _new_http()
	h.timeout = 0.0            # (a big file on a slow line takes as long as it takes)
	h.download_file = ZIP
	h.download_chunk_size = 256 * 1024
	h.request_completed.connect(_on_downloaded, CONNECT_ONE_SHOT)
	var err := h.request(asset_url, ["User-Agent: BronzeDawn-Updater", "Accept: application/octet-stream"])
	if err != OK:
		_set_state(FAILED, "Couldn't start the download (error %d)." % err)


func _process(_d: float) -> void:
	if state == DOWNLOADING and _http != null:
		dl_bytes = _http.get_downloaded_bytes()
		var total := _http.get_body_size()
		if total <= 0:
			total = asset_size
		dl_frac = clampf(float(dl_bytes) / float(total), 0.0, 1.0) if total > 0 else 0.0
		message = "Downloading v%s...  %s of %s" % [latest, _mb(dl_bytes), _mb(total)]
		changed.emit()


func _on_downloaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_set_state(FAILED, "The download failed (%s). Try again." % (("HTTP %d" % code) if result == HTTPRequest.RESULT_SUCCESS else "connection lost"))
		return
	var zr := ZIPReader.new()
	if zr.open(ZIP) != OK:
		_set_state(FAILED, "The download is damaged. Try again.")
		return
	zr.close()
	dl_frac = 1.0
	_set_state(DOWNLOADED, "Downloaded v%s." % latest)


# ------------------------------------------------------------------ install
## Unpacks the zip, swaps the files in and restarts. Returns "" when done, else what went wrong.
func install() -> String:
	if busy() or state != DOWNLOADED:
		return "not ready"
	if not can_install():
		_set_state(FAILED, "Updates install only in the downloaded game, not from the editor.")
		return message
	inst_frac = 0.0
	_set_state(INSTALLING, "Unpacking...")
	var dir := install_dir()
	var stage := dir.path_join(STAGE)
	_remove_tree(stage)
	var zr := ZIPReader.new()
	if zr.open(ZIP) != OK:
		_set_state(FAILED, "The download is damaged. Try again.")
		return message
	var files := Array(zr.get_files()).filter(func(f): return not str(f).ends_with("/"))
	# the zip has everything inside one folder (BronzeDawn/...): drop that folder from the paths
	var prefix := _common_folder(files)
	# unpack: the first 70% of the bar
	var rels := []
	for i in files.size():
		var f: String = files[i]
		var rel := f.substr(prefix.length())
		if rel == "" or rel.begins_with("/") or ".." in rel.split("/"):
			continue
		var data := zr.read_file(f)
		var out := stage.path_join(rel)
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var fa := FileAccess.open(out, FileAccess.WRITE)
		if fa == null:
			zr.close()
			_set_state(FAILED, "Couldn't write %s (is the game folder read-only?)." % rel)
			return message
		fa.store_buffer(data)
		fa.close()
		rels.append(rel)
		inst_frac = 0.7 * float(i + 1) / files.size()
		message = "Unpacking...  %d of %d files" % [i + 1, files.size()]
		changed.emit()
		if i % 4 == 0:
			await get_tree().process_frame
	zr.close()
	if rels.is_empty():
		_set_state(FAILED, "The update zip is empty.")
		return message
	# swap in: the last 30%
	var moved := []          # [target, had_old] so it can be undone
	for i in rels.size():
		var rel: String = rels[i]
		var target := dir.path_join(rel)
		var had_old := FileAccess.file_exists(target)
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		var err := OK
		if had_old:
			DirAccess.remove_absolute(target + ".old")
			err = DirAccess.rename_absolute(target, target + ".old")
		if err == OK:
			err = DirAccess.rename_absolute(stage.path_join(rel), target)
		if err != OK:
			_undo(moved)
			if had_old and not FileAccess.file_exists(target):
				DirAccess.rename_absolute(target + ".old", target)
			_remove_tree(stage)
			_set_state(FAILED, "Couldn't replace %s (error %d). Nothing was changed." % [rel, err])
			return message
		moved.append([target, had_old])
		inst_frac = 0.7 + 0.3 * float(i + 1) / rels.size()
		message = "Installing...  %d of %d files" % [i + 1, rels.size()]
		changed.emit()
		if i % 8 == 0:
			await get_tree().process_frame
	_remove_tree(stage)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ZIP))
	inst_frac = 1.0
	_set_state(RESTARTING, "Updated to v%s. Restarting..." % latest)
	if OS.get_environment("BD_UPDATE_NO_RESTART") != "1":
		await get_tree().create_timer(0.8).timeout
		OS.set_restart_on_exit(true, OS.get_cmdline_args())
		get_tree().quit()
	return ""


func _undo(moved: Array) -> void:
	for m in moved:
		DirAccess.remove_absolute(m[0])
		if m[1]:
			DirAccess.rename_absolute(m[0] + ".old", m[0])


## Deletes the .old files the last update left behind (and a half-unpacked update). Only those of the game's own
## files: the .exe may lie straight in someone's Downloads folder, and everything else there is none of its
## business. (Until v1.44 this went through every folder below the .exe, 6 deep, 3 s after the start: with many
## folders there the game stood still for up to half a minute, and it deleted anybody's *.old files.)
func cleanup() -> void:
	var dir := install_dir()
	_remove_tree(dir.path_join(STAGE))
	for f in OWN_FILES + [OS.get_executable_path().get_file()]:
		if FileAccess.file_exists(dir.path_join(f + ".old")):
			DirAccess.remove_absolute(dir.path_join(f + ".old"))
	_remove_old(dir.path_join(OWN_FOLDER))


func _remove_old(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".old"):
			d.remove(f)
	for sub in d.get_directories():
		_remove_old(path.path_join(sub))


func _remove_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_remove_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)


static func _common_folder(files: Array) -> String:
	if files.is_empty():
		return ""
	var first: String = files[0]
	var slash := first.find("/")
	if slash < 0:
		return ""
	var top := first.substr(0, slash + 1)
	for f in files:
		if not str(f).begins_with(top):
			return ""
	return top


static func _mb(n: int) -> String:
	return "%.1f MB" % (n / 1048576.0)
