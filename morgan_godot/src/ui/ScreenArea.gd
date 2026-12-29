## The part of the window the game draws on. The screens are laid out for 960 x 720 and stand in the middle; a wide one
## (use()) goes on beyond them up to the edges of the window, all others have black bars there.
extends Node

signal changed(area: Rect2)

const SCREEN := Vector2(960, 720)

var _is_wide := false


func _ready() -> void:
	get_window().size_changed.connect(_fit)


func use(is_wide: bool) -> void:
	_is_wide = is_wide
	_fit()


## What is seen, in the coordinates of the screens.
func area() -> Rect2:
	var window := get_window()
	return Rect2(-window.canvas_transform.origin, window.get_visible_rect().size)


func _fit() -> void:
	var window := get_window()
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND if _is_wide else Window.CONTENT_SCALE_ASPECT_KEEP
	window.canvas_transform.origin = ((window.get_visible_rect().size - SCREEN) / 2.0).floor()
	changed.emit(area())
