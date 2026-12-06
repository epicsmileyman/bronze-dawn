extends "res://tests/kit.gd"
## A screenshot of a new map, centred on the middle. ZOOM=<z> (default: zoomed out until the whole
## map fits; 0.6 is the furthest the game itself lets you go). HUD=0 hides the bar and panels.
## MAP=<type> SEED=<n> SIZE=<small|medium|large|huge> OUT=<png>
func _ready() -> void:
	checks = false
	var sd := int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 4242
	var size := OS.get_environment("SIZE") if OS.get_environment("SIZE") != "" else "medium"
	await start({"seed": sd, "map": OS.get_environment("MAP"), "size": size}, 0)
	run(10)
	g.vision.reveal_all = true
	g.selected = []
	for i in 5:
		await get_tree().process_frame
	var span: float = (g.iso(s.N, 0) - g.iso(0, s.N)).x
	var vs: Vector2 = g.get_viewport_rect().size
	g.zoom_level = float(OS.get_environment("ZOOM")) if OS.get_environment("ZOOM") != "" else 0.96 * minf(vs.x / span, 2.0 * vs.y / span)
	print("view %s span %.0f zoom %.3f" % [vs, span, g.zoom_level])
	if OS.get_environment("HUD") == "0":
		g.hud.visible = false
	g._apply_zoom()
	g.cam.position = g.iso(s.N / 2.0, s.N / 2.0)
	for i in 30:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(OS.get_environment("OUT"))
	print("MAP %s seed %d, %dx%d tiles" % [s.map_type, sd, s.N, s.N])
	finish("map_shot")
