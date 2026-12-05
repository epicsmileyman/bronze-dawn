extends Node
## Screenshot of the lobby with the Natural disasters option turned on.

func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("disasters", "on")
	await get_tree().create_timer(1.0).timeout
	var ob: OptionButton = main.setting_pickers["disasters"]
	print("lobby disasters: ", ob.get_item_text(ob.selected))
	get_viewport().get_texture().get_image().save_png("/home/claude/art/lobby_disasters.png")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	get_tree().quit()
