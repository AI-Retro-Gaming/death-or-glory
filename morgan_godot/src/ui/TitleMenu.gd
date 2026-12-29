## The menu of the title screen in the modern look, put together out of single pieces: a stone wall that is wider than
## any usual window, a sword whose blade goes on to the left edge, the title, and the lines in the language of the game.
extends RefCounted

const PIECES := "res://assets/modern/title/%s.webp"
## Points of a piece for one of the screen.
const FINE := 2.0

const NEW_GAME := Rect2(48, 230, 640, 84)
const OLD_GAME := Rect2(48, 314, 640, 84)
## The left upper corners of the pieces, in the coordinates of the screen; of the sword its right edge.
const NAME_AT := Vector2(22, 0)
const LEGACY_MIDDLE := Vector2(490, 176)
const KEY_AT := Vector2(0, 6)
const LINE_AT := Vector2(117, -6)
const SWORD_RIGHT := Vector2(980, 386)
const LIT := Color(1.28, 1.22, 1.08)
const EDGE_SHADE := 0.62

static var _pieces := {}
static var _shade: GradientTexture2D = null


## `pointed`: the line under the mouse, 0 or 1, else -1.
static func draw(ci: CanvasItem, area: Rect2, pointed: int) -> void:
	draw_wall(ci, area)
	var sword := _piece("sword")
	ci.draw_texture(sword, SWORD_RIGHT - Vector2(sword.get_width(), 0))
	ci.draw_texture(_piece("name"), NAME_AT)
	var tongue := "en" if Loc.is_english() else "de"
	var legacy := _piece("legacy_" + tongue)
	ci.draw_texture(legacy, LEGACY_MIDDLE - Vector2(legacy.get_width() / 2.0, 0))
	_draw_line(ci, NEW_GAME, "key1", "new_" + tongue, pointed == 0)
	_draw_line(ci, OLD_GAME, "key2", "old_" + tongue, pointed == 1)


## The wall, darker towards the edges of the area; one that is wider or higher than the wall enlarges it.
static func draw_wall(ci: CanvasItem, area: Rect2) -> void:
	var wall := _piece("wall")
	var size := wall.get_size() * maxf(1.0, maxf(area.size.x / wall.get_width(), area.size.y / wall.get_height()))
	ci.draw_texture_rect_region(wall, area, Rect2((size - area.size) / 2.0 * (wall.get_size() / size), area.size * (wall.get_size() / size)))
	ci.draw_texture_rect(_edge_shade(), area, false)


static func _draw_line(ci: CanvasItem, place: Rect2, key: String, text: String, is_pointed: bool) -> void:
	var light := LIT if is_pointed else Color.WHITE
	ci.draw_texture(_piece(key), place.position + KEY_AT, light)
	ci.draw_texture(_piece(text), place.position + LINE_AT, light)


## A piece at the size it has on the screen.
static func _piece(name: String) -> Texture2D:
	if not _pieces.has(name):
		var image := (load(PIECES % name) as Texture2D).get_image()
		image.generate_mipmaps()
		var piece := ImageTexture.create_from_image(image)
		piece.set_size_override(Vector2i(image.get_size() / FINE))
		_pieces[name] = piece
	return _pieces[name]


static func _edge_shade() -> Texture2D:
	if _shade == null:
		var gradient := Gradient.new()
		gradient.offsets = [0.0, 0.55, 1.0]
		gradient.colors = [Color(0, 0, 0, 0), Color(0, 0, 0, 0.06), Color(0, 0, 0, EDGE_SHADE)]
		_shade = GradientTexture2D.new()
		_shade.gradient = gradient
		_shade.fill = GradientTexture2D.FILL_RADIAL
		_shade.fill_from = Vector2(0.5, 0.5)
		_shade.fill_to = Vector2(1.0, 1.0)
	return _shade
