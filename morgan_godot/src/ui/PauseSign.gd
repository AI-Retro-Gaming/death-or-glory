## Over everything while the game stands still because another window is in front.
class_name PauseSign
extends Control

const VEIL := Color(0.03, 0.025, 0.02, 0.72)
const TITLE_SCALE := 4.0
const LINE_SCALE := 2.0


func _ready() -> void:
	size = Vector2(960, 720)
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), VEIL, true)
	_line("Paused" if Loc.is_english() else "Pause", 300.0, TITLE_SCALE)
	_line("Click here to go on" if Loc.is_english() else "Ein Klick, und es geht weiter", 372.0, LINE_SCALE)


func _line(text: String, y: float, letters: float) -> void:
	Lettering.draw_text(self, text, Vector2((size.x - Lettering.width(text) * letters) / 2.0, y), Lettering.BLUE, letters)
