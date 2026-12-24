extends "res://tests/kit.gd"
## The "Out of housing" notice, and a farm refused beside an animal. OUT=<folder>


func _ready() -> void:
	checks = false
	await start({"seed": 386329604, "map": "plains", "size": "medium"})
	var me: int = g.my_slot
	give({"wood": 500, "food": 500})
	building("town_center", true)
	s._update_pop()
	while s.players[me].pop < s.players[me].pop_cap:
		unit("villager", 1, 1)
		s._update_pop()
	g.zoom_level = 2.0
	g._apply_zoom()
	g.tell_housing(Time.get_ticks_msec())
	await _snap("housing")
	var a := {}
	for id in s.ents:
		var e: Dictionary = s.ents[id]
		if e.k == "r" and e.get("alive", false) and s.area_free(e.tx + 1, e.ty, 2):
			a = e
			break
	g.vision = null
	g.cam.position = g.iso(a.tx + 1, a.ty + 1)
	g.cam.force_update_scroll()
	g.housing_note = -100000
	g.start_placing("farm")
	Input.warp_mouse(get_viewport().get_visible_rect().size / 2.0 * get_tree().root.content_scale_factor)
	await get_tree().create_timer(0.3).timeout
	g._refuse(g._why_not_there(Vector2i(a.tx + 1, a.ty)))
	await _snap("animal")
	finish("room_shot")


func _snap(name: String) -> void:
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	save_shot(get_viewport().get_texture().get_image(), name)
