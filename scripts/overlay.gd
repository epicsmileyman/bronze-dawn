extends Node2D
## Screen-space layer between the world and the HUD: crisp progress bars that
## stay the same size whatever the zoom.
var game

func _process(_d: float) -> void:
	queue_redraw()

func _draw() -> void:
	if game and game.sim:
		game.draw_overlay(self)
