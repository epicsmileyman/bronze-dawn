extends Control
## Test kit start scene. Started plainly: runs every test in kit_tests.json, several at once, each in a copy
## of this program with a settings folder of its own, and writes results.txt beside the exe.
## With BD_KIT_TEST set (the copies): opens that test's scene.
const LIMIT := 900.0
const QUIET := 30.0        # a test that said SCRIPT ERROR and then nothing for so many seconds has stopped: it can only fail
var dir := OS.get_executable_path().get_base_dir()
var queue: Array = []
var running := {}          # pid -> {name, t0, data, mode}
var lines: PackedStringArray = []
var jobs := 7
var done := 0
var bad := 0
var total := 0
var label := Label.new()
var ended := false


func _ready() -> void:
	var t := OS.get_environment("BD_KIT_TEST")
	# the benchmark, or its second copy: the game itself, not a test
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--bench")):
		get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")
		return
	if t != "":
		get_tree().change_scene_to_file.call_deferred(t)
		return
	add_child(label)
	label.position = Vector2(24, 24)
	label.add_theme_font_size_override("font_size", 22)
	var list: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://testkit/kit_tests.json"))
	jobs = clampi(OS.get_processor_count() / 4, 2, 3)          # (AMD on Windows: a Vulkan game started beside six others may get no window, VkResult -4)
	for mode in ["normal", "mc"]:
		for n in list:
			queue.append({"name": n, "scene": list[n], "mode": mode})
	# run.json beside the exe replaces the list: [{name, scene, mode, env: {}, args: [], jobs: n, limit: s}, ...]
	# (jobs: how many at once from that test on; it starts when no more than that are running. limit: seconds it may
	# take, 900 if not given: tests/suite/soak needs more than its SOAK_MINUTES)
	if FileAccess.file_exists(dir.path_join("run.json")):
		queue = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("run.json")))
	total = queue.size()
	DirAccess.make_dir_recursive_absolute(dir.path_join("logs"))
	OS.set_environment("BD_THIS_PC_ONLY", "1")      # (no port open to the network: no question from Windows Firewall)
	lines.append("Bronze Dawn tests v%s, %s, %d at once, started %s" % [ProjectSettings.get_setting("application/config/version"),
		OS.get_processor_name(), jobs, Time.get_datetime_string_from_system()])
	_save()


func _process(_d: float) -> void:
	if total == 0 or ended:
		return
	for pid in running.keys():
		var r: Dictionary = running[pid]
		_drain(r)
		var sec: float = (Time.get_ticks_msec() - r["t0"]) / 1000.0
		if OS.is_process_running(pid):
			if sec > float(r.get("limit", LIMIT)):
				OS.kill(pid)          # (a copy this program started itself)
				_finish(r, "TIMEOUT", sec)
				running.erase(pid)
			elif r["broke"] and Time.get_ticks_msec() - int(r["said"]) > QUIET * 1000.0:
				OS.kill(pid)          # (a function that breaks off after an await never gets to quit())
				_finish(r, "stopped after a script error", sec)
				running.erase(pid)
			continue
		var rc := OS.get_process_exit_code(pid)
		_finish(r, "" if rc == 0 else "exit %d" % rc, sec)
		running.erase(pid)
	while not queue.is_empty():
		var want := int(queue[0].get("jobs", jobs))
		if want != jobs:
			if not running.is_empty():
				break             # (a new number at once: only when the last lot is done)
			jobs = want
			lines.append("-- %d at once, %s" % [jobs, Time.get_time_string_from_system()])
		if running.size() >= jobs:
			break
		_start(queue.pop_front())
	label.text = "Bronze Dawn test kit\n\n%d of %d done, %d failed\nRunning: %s\n\nSmall game windows opening and closing are the tests. Close this window to stop." % [
		done, total, bad, ", ".join(running.values().map(func(r): return r["name"]))]
	if running.is_empty() and queue.is_empty():
		ended = true
		lines.append("DONE %d of %d passed, %s" % [done - bad, done, Time.get_datetime_string_from_system()])
		_save()
		get_tree().quit()          # (so its files can be replaced)


func _start(r: Dictionary) -> void:
	r["data"] = dir.path_join("logs/%s/%s" % [r["mode"], r["name"]])
	DirAccess.make_dir_recursive_absolute(r["data"])
	OS.set_environment("BD_KIT_TEST", r["scene"])
	var old := OS.get_environment("APPDATA")
	OS.set_environment("APPDATA", r["data"].replace("/", "\\") if OS.get_name() == "Windows" else r["data"])
	OS.set_environment("XDG_DATA_HOME", r["data"])
	if r["mode"] == "mc":
		OS.set_environment("BD_SET", "multi_core=true,view_threads=true")
		OS.set_environment("MC", "1")
		OS.unset_environment("BD_CORES")
	else:
		OS.unset_environment("BD_SET")
		OS.unset_environment("MC")
		OS.set_environment("BD_CORES", "2")
	for k in r.get("env", {}):
		OS.set_environment(k, str(r["env"][k]))
	var args: PackedStringArray = ["--audio-driver", "Dummy", "--resolution", "1600x900", "--log-file", r["data"].path_join("log.txt")]
	args.append_array(PackedStringArray(r.get("args", [])))
	var pipe := OS.execute_with_pipe(OS.get_executable_path(), args, false)
	var pid: int = pipe.get("pid", -1)
	r["pipe"] = pipe
	r["err"] = ""
	r["broke"] = false
	r["said"] = Time.get_ticks_msec()
	for k in r.get("env", {}):
		OS.unset_environment(k)
	OS.set_environment("APPDATA", old)
	r["t0"] = Time.get_ticks_msec()
	if pid <= 0:
		_finish(r, "did not start", 0)
	else:
		running[pid] = r


## What the test wrote to its error output (a crash in the native library says why there only).
func _drain(r: Dictionary) -> void:
	for k in ["stderr", "stdio"]:
		var p: FileAccess = r["pipe"].get(k)
		for _i in 50:
			var b := p.get_buffer(4096) if p != null else PackedByteArray()
			if b.is_empty():
				break
			r["said"] = Time.get_ticks_msec()
			if k == "stderr":
				r["err"] += b.get_string_from_utf8()
				if not r["broke"] and ("SCRIPT ERROR" in r["err"] or "Parse Error" in r["err"]):
					r["broke"] = true


func _finish(r: Dictionary, why: String, sec: float) -> void:
	_drain(r)
	if r.get("err", "") != "":
		var ef := FileAccess.open(r["data"].path_join("stderr.txt"), FileAccess.WRITE)
		ef.store_string(r["err"])
		ef.close()
	var log := FileAccess.get_file_as_string(r["data"].path_join("log.txt"))
	var re := RegEx.create_from_string("FAIL|SCRIPT ERROR|Parse Error|DESYNC|[1-9][0-9]* failed")
	if why == "" and log == "":
		why = "no log"
	if why == "" and re.search(log):
		why = "failed"
	if why == "" and r["name"] == "test" and not "DETERMINISM OK" in log:
		why = "no DETERMINISM OK"
	done += 1
	lines.append("%s  %s  %-9s %-18s %4ds  %s" % ["PASS" if why == "" else "FAIL", Time.get_time_string_from_system(), r["mode"], r["name"], int(sec), why])
	if why != "":
		bad += 1
		var n := 0
		for l in log.split("\n"):
			if re.search(l) or "ERROR" in l:
				lines.append("        " + l.strip_edges().left(180))
				n += 1
				if n >= 8:
					break
	_save()


func _save() -> void:
	var f := FileAccess.open(dir.path_join("results.txt"), FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()


func _exit_tree() -> void:
	for pid in running:
		OS.kill(pid)          # (only the copies started above)
