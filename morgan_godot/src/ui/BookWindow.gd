## The books of an own campaign (StoryText.books) on the parchment of the intro: the shelf when there are several, the
## cover, the chapters of a book, and its pages (BookPages.gd). Chapters of missions the player has not reached yet
## stay closed. An event of a mission can open a chapter directly.
class_name BookWindow
extends Control

signal closed
signal page_turned

const BookPages := preload("res://src/ui/BookPages.gd")
const W := 960.0
const H := 720.0
const PX := Lettering.PX
const LIST_TOP := 74.0
const LIST_ROWS := 10
const LIST_WIDTH := 226.0
const ROW := 11.0

## "" | "shelf" | "cover" | "chapters" | "page"
var view := ""
var _books: Array = []
## The missions reached so far.
var _reached: Array = []
var _book := 0
var _chapter := 0
var _pages: Array = []
var _page := 0
var _focus := 0
## Only this chapter is shown: its end closes the window.
var _single := false


func _ready() -> void:
	visible = false
	size = Vector2(W, H)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func is_open() -> bool:
	return visible


## Opens the shelf, or the only book. `reached`: the missions whose chapters can be read.
func open(books: Array, reached: Array) -> void:
	_books = books
	_reached = reached
	_single = false
	_book = 0
	visible = true
	if books.size() > 1:
		_go("shelf")
	else:
		_open_book(0)


## Opens one chapter, 0 being the first.
func open_chapter(books: Array, book: int, chapter: int) -> void:
	_books = books
	_book = book
	_single = true
	visible = true
	_read(chapter)


func close() -> void:
	hide_now()
	closed.emit()


func hide_now() -> void:
	visible = false
	view = ""


## What is shown, as text.
func info() -> Dictionary:
	if not visible:
		return {}
	var book: Dictionary = _books[_book]
	match view:
		"shelf":
			return {"view": view, "books": _books.map(func(b: Dictionary) -> String: return b["title"])}
		"page":
			var out := {"view": view, "book": book["title"], "chapter": _chapter + 1, "title": book["chapters"][_chapter]["title"], "page": _page + 1, "pages": _pages.size()}
			var page: Dictionary = _pages[_page]
			if page.has("picture"):
				return out.merged({"picture": page["picture"], "text": page["caption"]})
			return out.merged({"text": "\n".join(page["lines"].map(func(l: Array) -> String: return l[1]))})
	return {"view": view, "book": book["title"], "chapters": range(book["chapters"].size()).map(func(i: int) -> String: return _chapter_label(i))}


func _go(to: String) -> void:
	view = to
	_focus = _book if to == "shelf" else _chapter
	page_turned.emit()
	queue_redraw()


func _open_book(book: int) -> void:
	_book = book
	_chapter = 0
	_go("cover" if DosAssets.get_screen(_books[book]["cover"]) != null and not _books[book]["cover"].is_empty() else "chapters")


func _read(chapter: int, last_page: bool = false) -> void:
	_chapter = chapter
	_pages = BookPages.of(_books[_book]["chapters"][chapter])
	_page = _pages.size() - 1 if last_page else 0
	_go("page")


func _is_open_for_reading(chapter: int) -> bool:
	var from: int = _books[_book]["chapters"][chapter]["from"]
	return from == 0 or from in _reached


func _chapter_label(chapter: int) -> String:
	if not _is_open_for_reading(chapter):
		return "%d.  ..." % (chapter + 1)
	var title: String = _books[_book]["chapters"][chapter]["title"]
	return "%d.  %s" % [chapter + 1, title if not title.is_empty() else ("Chapter" if Loc.is_english() else "Kapitel")]


# -------------------------------------------------------------------- moving

## The next page, or into what the cursor is on.
func forward() -> void:
	match view:
		"shelf":
			_open_book(_focus)
		"cover":
			_go("chapters")
		"chapters":
			if _is_open_for_reading(_focus):
				_read(_focus)
		"page":
			if _page < _pages.size() - 1:
				_turn(1)
			elif _single:
				close()
			elif _chapter + 1 < _books[_book]["chapters"].size() and _is_open_for_reading(_chapter + 1):
				_read(_chapter + 1)
			else:
				_go("chapters")


func backward() -> void:
	if view != "page":
		return
	if _page > 0:
		_turn(-1)
	elif not _single and _chapter > 0 and _is_open_for_reading(_chapter - 1):
		_read(_chapter - 1, true)


func _turn(step: int) -> void:
	_page += step
	page_turned.emit()
	queue_redraw()


## Out of a page to the chapters, from there to the shelf, and out of the window.
func leave() -> void:
	if view == "page" and not _single:
		_go("chapters")
	elif view in ["chapters", "cover"] and _books.size() > 1:
		_go("shelf")
	else:
		close()


func _move_focus(step: int) -> void:
	if view in ["shelf", "chapters"]:
		_focus = posmod(_focus + step, _rows().size())
		queue_redraw()


# ------------------------------------------------------------------- drawing

func _rows() -> Array:
	if view == "shelf":
		return _books.map(func(b: Dictionary) -> String: return b["title"])
	return range(_books[_book]["chapters"].size()).map(func(i: int) -> String: return _chapter_label(i))


func _first_row() -> int:
	return clampi(_focus - LIST_ROWS / 2, 0, maxi(0, _rows().size() - LIST_ROWS))


func _draw() -> void:
	if not visible:
		return
	draw_rect(Rect2(0, 0, W, H), Color.BLACK, true)
	match view:
		"shelf":
			_draw_list("Books" if Loc.is_english() else "Bücher", "")
		"cover":
			_draw_picture(_books[_book]["cover"], "")
		"chapters":
			var author: String = _books[_book]["author"]
			_draw_list(_books[_book]["title"], ("by %s" if Loc.is_english() else "von %s") % author if not author.is_empty() else "")
		"page":
			_draw_page()


func _draw_screen(screen: String) -> void:
	var tex := DosAssets.get_screen(screen)
	if tex != null:
		draw_texture_rect(tex, Rect2(0, 0, W, H), false)


func _draw_picture(picture: String, caption: String) -> void:
	_draw_screen(picture)
	if caption.is_empty():
		return
	var lines := Lettering.wrap_text(caption, 290)
	var top := 234 - Lettering.LINE_H * lines.size()
	draw_rect(Rect2(0, (top - 4) * PX, W, H), Color(0, 0, 0, 0.72), true)
	for i in lines.size():
		Lettering.centered(self, lines[i], 160, top + Lettering.LINE_H * i, Lettering.BLUE)


func _draw_page() -> void:
	var page: Dictionary = _pages[_page]
	if page.has("picture"):
		_draw_picture(page["picture"], page["caption"])
		return
	_draw_screen("parchment")
	if page.has("title"):
		Lettering.centered(self, page["title"], 160, BookPages.TOP - 2, Lettering.RED)
	for line: Array in page["lines"]:
		Lettering.put(self, line[1], BookPages.LEFT, line[0], Lettering.INK)
	Lettering.centered(self, "%d / %d" % [_page + 1, _pages.size()], 160, BookPages.BOTTOM + 2, Lettering.INK)


func _draw_list(title: String, below: String) -> void:
	_draw_screen("parchment")
	var is_large := Lettering.has_letters(title, Lettering.Face.LARGE) and Lettering.width(title, Lettering.Face.LARGE) <= BookPages.WIDTH
	Lettering.centered(self, title, 160, 34, Lettering.RED, Lettering.Face.LARGE if is_large else Lettering.Face.TEXT)
	Lettering.centered(self, below, 160, 54, Lettering.INK)
	var rows := _rows()
	var first := _first_row()
	for i in range(first, mini(rows.size(), first + LIST_ROWS)):
		var y := LIST_TOP + ROW * (i - first)
		if i == _focus:
			draw_texture_rect(DosAssets.get_ui("menu_bullet"), Rect2(Vector2(34, y) * PX, Vector2(9, 9) * PX), false)
		# a long title is written smaller, down to three quarters
		var label: String = rows[i]
		var size := clampf(LIST_WIDTH / maxf(Lettering.width(label), 1.0), 0.75, 1.0)
		while Lettering.width(label) * size > LIST_WIDTH:
			label = label.left(-1)
		Lettering.draw_text(self, label, Vector2(46, y + 5.0 * (1.0 - size)) * PX, Lettering.INK, PX * size)


# --------------------------------------------------------------------- input

func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	accept_event()
	var row := _first_row() + int(floorf((mb.position.y / PX - LIST_TOP + 1) / ROW)) if view in ["shelf", "chapters"] else -1
	match mb.button_index:
		MOUSE_BUTTON_RIGHT:
			leave()
		MOUSE_BUTTON_WHEEL_DOWN:
			_step(1)
		MOUSE_BUTTON_WHEEL_UP:
			_step(-1)
		MOUSE_BUTTON_LEFT:
			if view != "cover" and not _pages_picture() and BookPages.SEAL.has_point(mb.position / PX):
				leave()
			elif view == "page" and mb.position.x < W * 0.3:
				backward()
			elif view in ["page", "cover"]:
				forward()
			elif row >= _first_row() and row < mini(_rows().size(), _first_row() + LIST_ROWS):
				_focus = row
				forward()


## The wheel turns the pages, or moves the cursor in a list.
func _step(step: int) -> void:
	if view != "page":
		_move_focus(step)
	elif step > 0:
		forward()
	else:
		backward()


## The page shown is a picture, which has no seal.
func _pages_picture() -> bool:
	return view == "page" and _pages[_page].has("picture")


func _unhandled_input(event: InputEvent) -> void:
	var kb := event as InputEventKey
	if not visible or kb == null or not kb.pressed:
		return
	get_viewport().set_input_as_handled()
	match kb.keycode:
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if not kb.echo:
				forward()
		KEY_RIGHT, KEY_PAGEDOWN:
			if view in ["page", "cover"]:
				forward()
		KEY_LEFT, KEY_PAGEUP, KEY_BACKSPACE:
			backward()
		KEY_DOWN:
			_move_focus(1)
		KEY_UP:
			_move_focus(-1)
		KEY_ESCAPE:
			if not kb.echo:
				leave()
