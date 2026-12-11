extends Node
## Screenshots of the menus: xvfb-run godot --path . res://tests/shots/shot_menu.tscn

func _snap(name: String) -> void:
	for i in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/" + name + ".png")


func _ready() -> void:
	Settings.player_name = "Matt"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	main.ip_edit.text = ""
	await get_tree().create_timer(4.0).timeout   # let villagers start walking
	await _snap("menu_home")
	main.show_settings(true)
	await _snap("menu_settings")
	main.show_settings(false)
	Net.host("Matt")
	Net.set_civ("hittites")
	Net.add_ai()
	Net.add_ai()
	await get_tree().create_timer(6.0).timeout   # let the router check finish
	await _snap("menu_lobby")
	Net.set_tunnel_address("147.185.221.20:41234")
	await _snap("menu_lobby_tunnel")
	Net.leave()
	get_tree().quit()
