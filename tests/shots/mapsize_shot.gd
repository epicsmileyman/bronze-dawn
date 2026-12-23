extends "res://tests/kit.gd"
## The small map at several sizes (Settings > Graphics > Minimap size) at Matt's own settings. OUT=<folder>
## (xvfb -screen 0 2560x1440x24, godot --resolution 2560x1440).


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	await start({}, 1)
	get_window().position = Vector2i.ZERO
	get_window().size = DisplayServer.screen_get_size()
	Settings.values["ui_auto"] = false
	Settings.values["ui_scale"] = 1.05
	Settings.apply_ui_scale()
	g.vision.reveal_all = true
	g.selected = [s.active.filter(func(id): return s.ents[id].get("type", "") == "leader" and s.ents[id].owner == me)[0]]
	for size in [0.6, 1.0, 2.0]:
		Settings.set_v("minimap_scale", size)
		await pause(g, 1.0)
		await picture("mapsize_%d" % int(size * 100))
	finish("mapsize_shot")
