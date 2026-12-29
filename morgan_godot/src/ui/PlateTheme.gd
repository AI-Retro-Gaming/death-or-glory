## How the windows look that are made of common input fields (ModelWindow.gd, ChatWindow.gd): dark plates with an edge of
## brass and the letters of the books.
extends RefCounted

const BookFont := preload("res://src/ui/BookFont.gd")
const BACK := Color(0.06, 0.05, 0.04, 0.82)
const EDGE := Color(0.65, 0.56, 0.35, 0.65)
const INK := Color("efe8d8")
const SOFT_INK := Color("b9d0d8")
const ALARM := Color("f0a58a")
const FIELD := Color(0, 0, 0, 0.45)
const LIT := Color(0.65, 0.56, 0.35, 0.35)
const NOTHING := Color(0, 0, 0, 0)
const TICK_BOX := 20


static func with_letters(size: int) -> Theme:
	var out := Theme.new()
	out.default_font = BookFont.FONT
	out.default_font_size = size
	for kind: String in ["Label", "Button", "OptionButton", "CheckBox", "LineEdit", "ItemList", "PopupMenu"]:
		for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_selected_color", "font_hovered_color"]:
			out.set_color(state, kind, INK)
	for kind: String in ["Button", "OptionButton", "LineEdit"]:
		for state: String in ["normal", "read_only", "disabled"]:
			out.set_stylebox(state, kind, plate(FIELD, EDGE))
		for state: String in ["hover", "pressed", "focus"]:
			out.set_stylebox(state, kind, plate(LIT if kind != "LineEdit" else NOTHING, SOFT_INK))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		out.set_stylebox(state, "CheckBox", plate(NOTHING, SOFT_INK if state == "focus" else NOTHING))
	out.set_icon("unchecked", "CheckBox", _tick_box(false))
	out.set_icon("checked", "CheckBox", _tick_box(true))
	out.set_stylebox("panel", "ItemList", plate(FIELD, EDGE))
	out.set_stylebox("focus", "ItemList", plate(NOTHING, EDGE))
	out.set_stylebox("panel", "PopupMenu", plate(Color(0.09, 0.075, 0.06, 0.98), EDGE))
	out.set_stylebox("hover", "PopupMenu", plate(LIT, EDGE))
	return out


static func plate(ground: Color, edge: Color) -> StyleBoxFlat:
	var out := StyleBoxFlat.new()
	out.bg_color = ground
	out.border_color = edge
	out.set_border_width_all(1)
	out.content_margin_left = 10
	out.content_margin_right = 10
	out.content_margin_top = 4
	out.content_margin_bottom = 4
	return out


## The black button of ChatGPT, as OpenAI wants it.
static func dark_button(is_lit: bool) -> StyleBoxFlat:
	var out := plate(Color(0.2, 0.2, 0.2) if is_lit else Color.BLACK, Color(1, 1, 1, 0.3))
	out.set_corner_radius_all(14)
	out.content_margin_left = 18
	out.content_margin_right = 18
	return out


## A box to tick, empty or filled.
static func _tick_box(is_ticked: bool) -> ImageTexture:
	var image := Image.create_empty(TICK_BOX, TICK_BOX, false, Image.FORMAT_RGBA8)
	var whole := Rect2i(0, 0, TICK_BOX, TICK_BOX)
	image.fill_rect(whole, INK)
	image.fill_rect(whole.grow(-2), Color(FIELD, 1.0))
	if is_ticked:
		image.fill_rect(whole.grow(-5), INK)
	return ImageTexture.create_from_image(image)
