class_name Lettering
extends RefCounted

## Writes the texts of the game: in the look "Original" with the pixels of its font (DosFont.gd), in the modern look with
## a font of today in the same spirit (BookFont.gd). put(), centered() and wrapped() take positions in the 320x240 pixels
## of the original, whose text calls use the same ones (MOD 31:0x0BB0); draw_text() takes screen pixels and any size.

const BookFont := preload("res://src/ui/BookFont.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")

## The letters of the text, the small plain capitals of the disk menu and the large capitals of the chapter titles.
enum Face { TEXT, SMALL, LARGE }

## Inks: on parchment, in dialogues and stories, in the ending, and in books.
const RED := "red"
const BLUE := "blue"
const ENDING := "ending"
const INK := "ink"

## Screen pixels per original pixel.
const PX := 3.0
const LINE_H := 10.0
## Width of the text beside the portrait of RAB.RLC, from x 120 on.
const PAGE_W := 190.0


## How near two lines can stand, in original pixels: the letters of the modern look need more room.
static func dense() -> float:
	return LINE_H if GraphicsMode.is_modern() else 8.0


## The ink for red texts of the original that stand on black: hard to read in the letters of the modern look.
static func on_black() -> String:
	return BLUE if GraphicsMode.is_modern() else RED


## Width of a text in original pixels.
static func width(text: String, face := Face.TEXT) -> float:
	return BookFont.width(text, face) if GraphicsMode.is_modern() else DosFont.width(text, face)


static func draw_text(ci: CanvasItem, text: String, pos: Vector2, ink: String, scale: float, face := Face.TEXT) -> void:
	if GraphicsMode.is_modern():
		BookFont.draw_text(ci, text, pos, ink, scale, face)
	else:
		DosFont.draw_text(ci, text, pos, ink, scale, face)


static func put(ci: CanvasItem, text: String, x: float, y: float, ink: String, face := Face.TEXT) -> void:
	draw_text(ci, text, Vector2(x, y) * PX, ink, PX, face)


static func centered(ci: CanvasItem, text: String, x: float, y: float, ink: String, face := Face.TEXT) -> void:
	put(ci, text, floorf(x - width(text, face) / 2.0), y, ink, face)


## Whether the face has every letter of the text: the large capitals of the original know no digits.
static func has_letters(text: String, face: Face) -> bool:
	return GraphicsMode.is_modern() or face != Face.LARGE or DosFont.is_large(text)


## Lines of `text` no wider than max_width (original pixels); line breaks are kept.
static func wrap_text(text: String, max_width: float, face := Face.TEXT) -> Array:
	var out: Array = []
	for para in text.split("\n"):
		var line := ""
		for w in para.split(" "):
			var longer := w if line.is_empty() else line + " " + w
			if width(longer, face) > max_width and not line.is_empty():
				out.append(line)
				line = w
			else:
				line = longer
		out.append(line)
	return out


## The lines of a speech or a story: in the modern look they are joined to paragraphs, for they were made for the wide
## letters of the original. Who speaks, in brackets, keeps a line of his own; a word that was divided becomes whole.
static func page(lines: Array) -> String:
	if not GraphicsMode.is_modern():
		return "\n".join(lines)
	var out: Array = []
	for line: String in lines.map(func(l: String) -> String: return l.strip_edges()):
		var before: String = out[-1] if not out.is_empty() else ""
		if before.is_empty() or before.ends_with(")") or line.is_empty() or line.begins_with("("):
			out.append(line)
		elif before.ends_with("-") and _is_small(before.right(2)[0]) and _is_small(line[0]):
			out[-1] = before.left(-1) + line
		else:
			out[-1] = before + " " + line
	return "\n".join(out)


static func _is_small(letter: String) -> bool:
	return letter != letter.to_upper()


static func wrapped(ci: CanvasItem, text: String, x: float, y: float, max_width: float, ink: String) -> void:
	for line in wrap_text(text, max_width):
		put(ci, line, x, y, ink)
		y += LINE_H
