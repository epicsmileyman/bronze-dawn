extends Node
## The winter storm with gpu_weather off and on: a screenshot of each and the weather's script ms a frame.

func _measure(g, tag: String) -> void:
	for i in 10:
		await get_tree().process_frame
	var u0: int = g.perf_us.get("weather", 0)
	var f := 120
	for i in f:
		await get_tree().process_frame
	var u1: int = g.perf_us.get("weather", 0)
	print("WEATHER %s: %.4f ms per frame (strength %.2f, season %s, disaster %s)" % [tag, (u1 - u0) / 1000.0 / f,
		g.disaster_strength(), g.sim.season(), str(g.sim.disaster.get("id", "none"))])
	get_viewport().get_texture().get_image().save_png("/tmp/weather_%s.png" % tag)


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	Net.add_ai()
	Net.set_setting("disasters", "on")
	Net.start_game()
	await get_tree().create_timer(1.0).timeout
	var g = main.game
	var s: Sim = g.sim
	for tag in ["snow_off", "snow_on"]:
		Settings.set_v("gpu_weather", tag.ends_with("on"))
		s.season_ticks = s.tick + 50000
		s.season_shift = posmod(s.order_s.find("winter") - (s.tick / s.season_ticks), maxi(1, s.order_s.size()))
		await _measure(g, tag)
	s.force_disaster("winter")
	Engine.time_scale = 8.0
	while g.disaster_strength() < 0.99:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for tag in ["storm_off", "storm_on", "storm_off2"]:
		Settings.set_v("gpu_weather", tag.contains("on"))
		await _measure(g, tag)
	get_tree().quit()
