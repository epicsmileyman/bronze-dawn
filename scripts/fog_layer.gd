extends Node2D
## Draws the fog of war over the world (a child of the game, so it goes on top of the units).
## Its own node so the fog can be smoothed ("Smooth fog edges") without smoothing the pixel art.

var game


func _process(_delta: float) -> void:
	var smooth: bool = Settings.get_v("smooth_fog")
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if smooth else CanvasItem.TEXTURE_FILTER_NEAREST
	queue_redraw()


func _draw() -> void:
	if game == null or game.sim == null or game.vision == null or game.vision.reveal_all:
		return
	var n: int = game.sim.N
	draw_set_transform_matrix(game.tile_xform())
	draw_texture_rect(game.vision.fog_main_tex, Rect2(0, 0, n, n), false)
