extends Node
## Big-window check: xvfb 2560x1440, window size 2560x1440, auto UI scale. OUT=<folder>.
const Kit = preload("res://tests/kit.gd")

func _snap(name: String) -> void:
	for i in 10:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	print(name, " image ", img.get_size(), " scale ", get_tree().root.content_scale_factor)
	Kit.save_shot(img, name)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.player_name = "Matt"
	Settings.set_v("resolution", 3)
	await get_tree().create_timer(1.0).timeout
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)
	await get_tree().create_timer(1.0).timeout
	main.show_settings(true)
	await _snap("uiscale_settings_1440")
	main.show_settings(false)
	Net.single_player("Matt")
	Net.start_game()
	await get_tree().create_timer(1.5).timeout
	var g = main.game
	print("auto: world px per texel ", g.cam.zoom.x * get_tree().root.content_scale_factor)
	await _snap("uiscale_game_auto")
	Settings.set_v("ui_auto", false)
	Settings.set_v("ui_scale", 1.25)
	await get_tree().create_timer(0.5).timeout
	print("manual: world px per texel ", g.cam.zoom.x * get_tree().root.content_scale_factor)
	await _snap("uiscale_game_125")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
