extends "res://tests/kit.gd"
## Screenshots: base soldiers next to their Elite versions, and the Barracks offering the upgrade.
## Saves /home/claude/art/elite_units.png and elite_barracks.png
func _ready() -> void:
	checks = false
	await start({"seed": 5}, 0)
	g.vision.reveal_all = true
	for i in 3:
		building("house")
	give({"food": 5000, "wood": 5000, "metal": 5000, "leather": 500, "research": 50})
	var bar := building("barracks")
	var st := start_tile()
	var x0 := st.x + 8
	var y0 := st.y - 4
	var types := ["spearman", "axeman", "archer", "slinger"]
	for i in types.size():
		for j in 2:
			s.spawn_unit(me, types[i], x0 + i * 2, y0 + j)
			s.spawn_unit(me, "elite_" + types[i], x0 + i * 2 + 1, y0 + j)
	run(2)
	g.zoom_level = 3.0
	g._apply_zoom() if g.has_method("_apply_zoom") else null
	g.cam.position = g.iso(x0 + 4, y0 + 1)
	for i in 20:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/elite_units.png")
	g.selected = [bar.id]
	g.hud.refresh() if g.hud.has_method("refresh") else null
	g.cam.position = g.iso(bar.tx + 1, bar.ty + 1)
	for i in 20:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/home/claude/art/elite_barracks.png")
	finish("elite_shot")
