extends Node
## The main menu as the player first sees it (checks the version shows): OUT=<file.png>
func _ready() -> void:
	var m = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	add_child(m)
	for i in 30:
		await get_tree().process_frame
	var out := OS.get_environment("OUT")
	if out != "":
		get_viewport().get_texture().get_image().save_png(out)
	print("MENU title=", get_window().title)
	get_tree().quit()
