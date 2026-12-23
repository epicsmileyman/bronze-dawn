extends Node
## The small map in its stone corner, the full map, market, scoreboard, both ends of a match and the bug note.
## OUT=<folder>, AIS=<computer players, 3>. One size a run: xvfb -screen 0 <w>x<h>x24, godot --resolution <w>x<h> (1280x720, 1920x1080, 2560x1440).
const Kit = preload("res://tests/kit.gd")

var g


func _snap(what: String) -> void:
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	Kit.save_shot(img, "%s_%d" % [what, img.get_height()])


func _ready() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	Settings.load_settings()
	Settings.set_v("multi_core", false)
	Settings.set_v("resolution", maxi(0, Settings.RESOLUTIONS.find(DisplayServer.screen_get_size())))
	OS.set_environment("BD_NOTES_DIR", "user://windows_shot")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().create_timer(1.0).timeout
	Net.single_player("Matt")
	for i in (int(OS.get_environment("AIS")) if OS.has_environment("AIS") else 3):
		Net.add_ai()
	Net.set_setting("seed", "7")
	Net.start_game()
	await get_tree().create_timer(2.0).timeout
	g = main.game
	# (a few minutes played by the computer, so that there is something on the map)
	g.ais.append(SimpleAI.new(g.my_slot, Net.my_id(), "hard"))
	g.slice_steps = false
	Kit.step(g, 4000)
	g.ais.pop_back()
	g.hud.command_panel.modulate.a = 0.0
	await get_tree().create_timer(0.5).timeout
	print("window ", DisplayServer.window_get_size())
	print("scale ", get_tree().root.content_scale_factor, " size ", g.hud.map_corner.get_global_rect())
	var sim: Sim = g.sim
	# a match under way: numbers of every length
	for p in sim.players:
		var k: int = [7, 41, 3, 18][p.slot % 4] + p.slot / 4
		for r in sim.resources():
			p.res[r] = 60 * k
		p.food_eaten = 911 * k
		for r in ["food", "wood", "clay", "metal"]:
			p.stats.gathered[r] = 1903 * k + r.length()
		p.stats.made["bricks"] = 77 * k
		for key in ["research", "villagers_trained", "troops_trained", "villagers_killed", "troops_killed", "buildings_built", "buildings_destroyed", "units_lost"]:
			p.stats[key] = 3 * k + key.length()
	sim.players[1].stats["plundered"] = {"food": 120, "wood": 40}
	sim.players[2].stats["starved"] = 4
	g.selected = []
	await _snap("map_corner")
	g.hud.open_big_map()
	await _snap("full_map")
	g.hud.close_big_map()
	g.hud.market.open()
	await _snap("market")
	g.hud.market.visible = false
	g.hud.show_scoreboard()
	await _snap("scoreboard")
	g.hud.score_panel.visible = false
	g.open_bug_note()
	g.hud.note.strokes.append(PackedVector2Array([Vector2(0.4, 0.4), Vector2(0.5, 0.35), Vector2(0.6, 0.45), Vector2(0.5, 0.55), Vector2(0.4, 0.4)]))
	await _snap("bug_note")
	g.hud.note.close()
	g.set_process(false)
	for won in [true, false]:
		sim.winner = g.my_slot if won else 1
		sim.winners = [sim.winner]
		for p in sim.players:
			p.alive = p.slot == sim.winner
		g.hud.show_scoreboard()
		await _snap("victory" if won else "defeat")
	get_tree().quit()
