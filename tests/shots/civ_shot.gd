extends "res://tests/kit.gd"
## Screenshots of the civilization tree in the Upgrades window, and of hovering over a civilization
## (as a Wanderer with enough civilization points to found one). OUT=<folder>.

func _snap(name: String) -> void:
	for i in 8:
		await get_tree().process_frame
	save_shot(get_viewport().get_texture().get_image(), name)


func _hover(p: Vector2) -> void:
	Input.warp_mouse(p)
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)


func _ready() -> void:
	await start({}, 1)
	var p: Dictionary = s.players[g.my_slot]
	p.techs["bronze_age"] = true
	p.techs["tools"] = true
	p.tech_points = s.civ_points_needed() + 2
	s.recompute(g.my_slot)
	g.paused = true
	var tree = g.hud.tree
	tree.open()
	await get_tree().create_timer(0.5).timeout
	var scroll: ScrollContainer = tree.find_children("*", "ScrollContainer", true, false)[0]
	var node: Button = tree.nodes["civ:romans"].button
	scroll.scroll_vertical = int(tree.nodes["civ:hittites"].pos.y) - 12
	await get_tree().create_timer(0.3).timeout
	_hover(Vector2(20, 700))
	await _snap("civ_tree")
	var r := node.get_global_rect()
	_hover(r.get_center())
	await get_tree().create_timer(2.8).timeout
	await _snap("civ_hover_romans")
	tree._select("civ:romans")
	await get_tree().create_timer(2.8).timeout
	await _snap("civ_hover_romans_selected")
	finish("civ_shot")
