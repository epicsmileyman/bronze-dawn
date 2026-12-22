extends "res://tests/kit.gd"
## The in-game updater, end to end against a stand-in for GitHub (tests/fake_releases.gd):
## check -> download (with progress) -> unpack and swap the files in -> clean up the .old files.
## Works on a pretend game folder, not the real one. OUT=<prefix> also saves screenshots of the
## Settings > Updates tab along the way (<prefix>_0_menu.png ... _4_done.png).

const TIME_LIMIT := 240.0     # seconds for the whole test (it takes about 10; a minute on a busy machine)
const FakeReleases := preload("res://tests/fake_releases.gd")
var shots := ""


func _ready() -> void:
	shots = OS.get_environment("OUT")
	var base := ProjectSettings.globalize_path("user://updater_qa")
	_rm(base)
	var inst := base.path_join("game")
	var rel := base.path_join("release")
	DirAccess.make_dir_recursive_absolute(inst.path_join("mods/core"))
	DirAccess.make_dir_recursive_absolute(rel)
	# the installed (old) game
	_write(inst.path_join("BronzeDawn.exe"), "old exe".to_utf8_buffer())
	_write(inst.path_join("README.md"), "old readme".to_utf8_buffer())
	_write(inst.path_join("mods/core/units.json"), "old units".to_utf8_buffer())
	_write(inst.path_join("keep.txt"), "mine".to_utf8_buffer())
	# the new release: everything inside one BronzeDawn/ folder, like the real zip; a big exe so the
	# download takes a few seconds at the test speed
	var big := Crypto.new().generate_random_bytes(6 * 1024 * 1024)     # (random: doesn't shrink in the zip)
	var zp := ZIPPacker.new()
	zp.open(rel.path_join("BronzeDawn-Windows-v9.9.zip"))
	for f in [["BronzeDawn/BronzeDawn.exe", big], ["BronzeDawn/README.md", "new readme".to_utf8_buffer()],
			["BronzeDawn/mods/core/units.json", "new units".to_utf8_buffer()],
			["BronzeDawn/mods/core/extra.json", "brand new".to_utf8_buffer()]] \
			+ range(60).map(func(i): return ["BronzeDawn/mods/core/sounds/s%02d.ogg" % i, ("sound %d" % i).to_utf8_buffer()]):
		zp.start_file(f[0])
		zp.write_file(f[1])
		zp.close_file()
	zp.close()
	_write(rel.path_join("notes.txt"), "not a zip".to_utf8_buffer())
	get_tree().create_timer(TIME_LIMIT).timeout.connect(_too_long)
	var server := FakeReleases.new()
	server.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(server)
	if not server.start(rel, "v9.9", 3000):
		check(false, "the stand-in for GitHub found a free port")
		server.stop()
		await get_tree().create_timer(0.5).timeout      # (the engine has started up fully before it is told to stop)
		finish("updater_qa")
		return
	OS.set_environment("BD_UPDATE_API", "http://127.0.0.1:%d" % server.port)
	OS.set_environment("BD_UPDATE_DIR", inst)
	OS.set_environment("BD_UPDATE_NO_RESTART", "1")
	OS.set_environment("BD_TEST", "1")
	var old_repo = Settings.get_v("update_repo")

	# version numbers
	check(Updater.newer("1.10", "1.9"), "1.10 is newer than 1.9")
	check(Updater.newer("v1.1", "1.0"), "v1.1 is newer than 1.0")
	check(not Updater.newer("1.0", "1.0"), "1.0 isn't newer than itself")
	check(not Updater.newer("1.0", "1.0.1"), "1.0 isn't newer than 1.0.1")
	check(Updater.newer("2", "1.9.9"), "2 is newer than 1.9.9")

	# the menu, with Settings > Updates open
	var m = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	add_child(m)
	await get_tree().create_timer(0.5).timeout

	# no repository / unknown repository (the built-in one set aside for this)
	var built_in = ProjectSettings.get_setting("application/config/update_repo", "")
	ProjectSettings.set_setting("application/config/update_repo", "")
	Settings.set_v("update_repo", "")
	Updater.check()
	check(Updater.state == Updater.FAILED and "repository" in Updater.message, "asks for a repository first")
	Settings.set_v("update_repo", "nobody/nothing")
	Updater.check()
	await _wait(func(): return not Updater.busy(), 10.0)
	check(Updater.state == Updater.FAILED and "No releases" in Updater.message, "an unknown repository says so (%s)" % Updater.message)

	ProjectSettings.set_setting("application/config/update_repo", built_in)
	Settings.set_v("update_repo", "")
	check(Updater.repo() == "epicsmileyman/bronze-dawn", "with nothing typed in, the game's own repository is used (%s)" % Updater.repo())
	# check
	Settings.set_v("update_repo", "https://github.com/matt/bronze-dawn")
	check(Updater.repo() == "matt/bronze-dawn", "a pasted GitHub link works as the repository")
	Updater.check()
	await _wait(func(): return not Updater.busy(), 10.0)
	check(Updater.state == Updater.AVAILABLE, "finds the new version (%s)" % Updater.message)
	check(Updater.latest == "9.9", "latest is 9.9 (%s)" % Updater.latest)
	check(Updater.asset_name == "BronzeDawn-Windows-v9.9.zip", "picks the game zip")
	check(m.update_btn.visible and "9.9" in m.update_btn.text, "the main menu shows an update is available")
	await _shot("0_menu")
	m.update_btn.pressed.emit()          # (opens Settings on the Updates tab)
	check(m.settings_panel.visible and m.settings_panel.current == "Updates", "the menu's update button opens Settings > Updates")
	await _shot("1_available")

	# download, watching the bar move
	Updater.download()
	var seen := []
	var took_mid := false
	var t0 := Time.get_ticks_msec()
	while Updater.state == Updater.DOWNLOADING and Time.get_ticks_msec() - t0 < 30000:
		await get_tree().process_frame
		if seen.is_empty() or Updater.dl_frac != seen[-1]:
			seen.append(Updater.dl_frac)
		if not took_mid and Updater.dl_frac > 0.45:
			took_mid = true
			await _shot("2_downloading")
	check(Updater.state == Updater.DOWNLOADED, "download finished (%s)" % Updater.message)
	check(seen.size() >= 4 and seen.filter(func(f): return f > 0.1 and f < 0.9).size() >= 2,
		"the download bar moves along the way (%d steps)" % seen.size())
	check(is_equal_approx(Updater.dl_frac, 1.0), "download bar full at the end")
	var bar: ProgressBar = m.settings_panel._up.dl
	check(is_equal_approx(bar.value, 100.0), "the Settings download bar shows 100%")
	check(m.settings_panel._up.act.text == "Install and restart", "the button offers to install")

	# install
	var fr := []
	var took_inst := false
	Updater.install()
	t0 = Time.get_ticks_msec()
	while Updater.state == Updater.INSTALLING and Time.get_ticks_msec() - t0 < 60000:
		await get_tree().process_frame
		fr.append(Updater.inst_frac)
		if not took_inst and Updater.inst_frac > 0.3:
			took_inst = true
			await _shot("3_installing")
	check(Updater.state == Updater.RESTARTING, "installed (%s)" % Updater.message)
	check(fr.size() >= 2, "the install bar moves along the way (%d steps)" % fr.size())
	check(is_equal_approx(Updater.inst_frac, 1.0), "install bar full at the end")
	await _shot("4_done")
	check(_read(inst.path_join("BronzeDawn.exe")).size() == big.size(), "the exe was replaced")
	check(_read(inst.path_join("README.md")).get_string_from_utf8() == "new readme", "README replaced")
	check(_read(inst.path_join("mods/core/units.json")).get_string_from_utf8() == "new units", "mod data replaced")
	check(_read(inst.path_join("mods/core/extra.json")).get_string_from_utf8() == "brand new", "new files added")
	check(_read(inst.path_join("keep.txt")).get_string_from_utf8() == "mine", "files not in the update are left alone")
	check(FileAccess.file_exists(inst.path_join("BronzeDawn.exe.old")), "the old exe is kept as .old until the restart")
	check(not DirAccess.dir_exists_absolute(inst.path_join(Updater.STAGE)), "the unpacking folder is gone")
	check(not FileAccess.file_exists(ProjectSettings.globalize_path(Updater.ZIP)), "the downloaded zip is deleted")
	# what the next start does: the .exe may lie in someone's Downloads folder, their .old files are not the game's
	for f in ["letter.old", "BronzeDawn-notes/plan.txt.old", "mods/mine/units.json.old"]:
		DirAccess.make_dir_recursive_absolute(inst.path_join(f).get_base_dir())
		_write(inst.path_join(f), "mine".to_utf8_buffer())
	Updater.cleanup()
	for f in ["letter.old", "BronzeDawn-notes/plan.txt.old", "mods/mine/units.json.old"]:
		check(_read(inst.path_join(f)).get_string_from_utf8() == "mine", "someone else's %s is left alone" % f)
	check(not FileAccess.file_exists(inst.path_join("BronzeDawn.exe.old")), "the next start deletes the .old exe")
	check(not FileAccess.file_exists(inst.path_join("mods/core/units.json.old")), "... and the other .old files")

	# a failed swap puts everything back: a folder where a file should go can't be replaced
	Updater.state = Updater.DOWNLOADED
	var zp2 := ZIPPacker.new()
	zp2.open(ProjectSettings.globalize_path(Updater.ZIP))
	for f in [["BronzeDawn/README.md", "newer readme"], ["BronzeDawn/mods", "a file named like a folder"]]:
		zp2.start_file(f[0])
		zp2.write_file(f[1].to_utf8_buffer())
		zp2.close_file()
	zp2.close()
	await Updater.install()
	check(Updater.state == Updater.FAILED, "a swap that can't finish fails (%s)" % Updater.message)
	check(_read(inst.path_join("README.md")).get_string_from_utf8() == "new readme", "... and puts the old files back")
	check(not FileAccess.file_exists(inst.path_join("README.md.old")), "... with no .old left over")

	Settings.set_v("update_repo", old_repo)
	server.stop()
	_rm(base)
	finish("updater_qa")


## Whatever stands still: the test ends and says so.
func _too_long() -> void:
	check(false, "the test was not done after %d seconds (updater state %d: %s)" % [int(TIME_LIMIT), Updater.state, Updater.message])
	finish("updater_qa")


func _wait(cond: Callable, secs: float) -> void:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < secs * 1000:
		await get_tree().process_frame


func _shot(name: String) -> void:
	if shots == "":
		return
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [shots, name])


func _write(path: String, data: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()


func _read(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)


func _rm(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm(path.path_join(sub))
	DirAccess.remove_absolute(path)
