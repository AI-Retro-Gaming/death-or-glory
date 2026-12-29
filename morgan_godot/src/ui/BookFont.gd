## The font of the modern look: Almendra, a book hand with the broken strokes of the original's letters, drawn at the
## resolution of the window. Its capitals are as high as those of DosFont.gd and stand on the same line.
extends RefCounted

const FONT := preload("res://assets/fonts/Almendra-Bold.ttf")

## Per face (Lettering.Face): size of the letters and height of the base line under the top of the cell, in pixels of
## the original.
const SIZES := [10.4, 8.6, 17.5]
const BASE_LINES := [8.0, 8.0, 14.0]
## Widths are measured at this many screen pixels per pixel of the original.
const MEASURE := 8.0
## The colour of each ink, and that of the shadow which lifts it from a dark ground.
const INKS := {
	"red": [Color("8e1509"), Color(0, 0, 0, 0)],
	"blue": [Color("efe8d8"), Color(0, 0, 0, 0.85)],
	"ending": [Color("b9d0d8"), Color(0, 0, 0, 0.85)],
	"ink": [Color("35241a"), Color(0, 0, 0, 0)],
}
## The sign for a strength in the original's font, which has no letter in this one.
const STRENGTH := "@"


static func width(text: String, face: int) -> float:
	return FONT.get_string_size(_written(text, face), HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(SIZES[face] * MEASURE)).x / MEASURE


static func draw_text(ci: CanvasItem, text: String, pos: Vector2, ink: String, scale: float, face: int) -> void:
	var size := roundi(SIZES[face] * scale)
	var at := pos + Vector2(0, BASE_LINES[face] * scale)
	var written := _written(text, face)
	var shadow: Color = INKS[ink][1]
	if shadow.a > 0.0:
		ci.draw_string_outline(FONT, at + Vector2(0, scale * 0.4), written, HORIZONTAL_ALIGNMENT_LEFT, -1, size, roundi(scale * 1.6), Color(shadow, shadow.a * 0.5))
		ci.draw_string(FONT, at + Vector2(0, scale * 0.5), written, HORIZONTAL_ALIGNMENT_LEFT, -1, size, shadow)
	ci.draw_string(FONT, at, written, HORIZONTAL_ALIGNMENT_LEFT, -1, size, INKS[ink][0])


static func _written(text: String, face: int) -> String:
	return (text if face == 0 else text.to_upper()).replace(STRENGTH, "•")
