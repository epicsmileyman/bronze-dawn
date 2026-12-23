extends Node
## The descriptions of command buttons and the top bar on a 2560x1440 screen at 200% (xvfb -screen 0 2560x1440x24, godot --resolution 2560x1440). OUT=<folder>.
const Kit = preload("res://tests/kit.gd")


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.set_setting("seed", "7")
	Net.start_game()
	await get_tree().create_timer(2.0).timeout
	var g = main.game
	print("scale ", get_tree().root.content_scale_factor)
	var sc: float = get_tree().root.content_scale_factor
	for type in ["leader", "villager"]:
		g.selected = g.sim.active.filter(func(id): return g.sim.ents[id].get("type", "") == type and g.sim.ents[id].owner == g.my_slot).slice(0, 1)
		await get_tree().create_timer(1.0).timeout
		var btns: Array = g.hud.buttons.get_children().filter(func(c): return c is Button).map(func(c): return c.get_global_rect().get_center())      # (they are made again all the time)
		for i in ([0] if type == "leader" else [2, btns.size() - 1]):
			Input.warp_mouse(btns[i] * sc)
			await get_tree().create_timer(1.0).timeout
			await RenderingServer.frame_post_draw
			Kit.save_shot(get_viewport().get_texture().get_image(), "tip_%s_%d" % [type, i])
	for what in ["portrait", "season"]:
		var c: Control = g.hud.info_portrait if what == "portrait" else g.hud.season_panel
		Input.warp_mouse(c.get_global_rect().get_center() * sc)
		await get_tree().create_timer(3.0).timeout
		await RenderingServer.frame_post_draw
		Kit.save_shot(get_viewport().get_texture().get_image(), "tip_" + what)
	get_tree().quit()
