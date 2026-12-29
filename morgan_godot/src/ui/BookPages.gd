## Lays a chapter of a book (StoryText.books) out on the pages of BookWindow.gd, in the 320x240 pixels of the original.
## Morgan Studio shows the same pages (lib/models/book_pages.dart); tests/data/book_pages.json holds a sample for both.
extends RefCounted

const LEFT := 34
const TOP := 30
const BOTTOM := 184
const LINE := 10
const WIDTH := 250
## Beside the seal the lines are shorter.
const SEAL := Rect2(254, 162, 48, 76)
const WIDTH_BESIDE_SEAL := 214
## Rows the title of a chapter takes.
const TITLE_ROWS := 2


## The pages of a chapter: {"picture", "caption"}, or {"lines": [[y, text], ...]} with "title" on the first one of its
## text. Texts keep their line breaks; empty lines at the top of a page are left out.
static func of(chapter: Dictionary) -> Array:
	var pages: Array = []
	var page := {}
	for part: Dictionary in chapter["parts"]:
		if part.has("picture"):
			pages.append({"picture": part["picture"], "caption": part["caption"]})
			page = {}
			continue
		# Two texts in a row are two paragraphs.
		if not page.is_empty() and not page["lines"].is_empty():
			page = _next_row(pages, page)
		for paragraph: String in str(part["text"]).strip_edges().split("\n"):
			var line := ""
			for word in paragraph.strip_edges().split(" ", false):
				if page.is_empty():
					page = _new_page(pages, chapter)
				var longer := word if line.is_empty() else line + " " + word
				if Lettering.width(longer) > _width_at(page["y"]) and not line.is_empty():
					page["lines"].append([page["y"], line])
					page = _next_row(pages, page)
					line = word
				else:
					line = longer
			if page.is_empty():
				page = _new_page(pages, chapter)
			if not line.is_empty():
				page["lines"].append([page["y"], line])
			if not line.is_empty() or not page["lines"].is_empty():
				page = _next_row(pages, page)
	pages = pages.filter(func(p: Dictionary) -> bool: return p.has("picture") or not p["lines"].is_empty() or p.has("title"))
	if pages.is_empty():
		_new_page(pages, chapter)
	for p: Dictionary in pages:
		p.erase("y")
	return pages


static func _new_page(pages: Array, chapter: Dictionary = {}) -> Dictionary:
	var page := {"lines": [], "y": TOP}
	if not str(chapter.get("title", "")).is_empty() and not pages.any(func(p: Dictionary) -> bool: return p.has("lines")):
		page["title"] = chapter["title"]
		page["y"] += TITLE_ROWS * LINE
	pages.append(page)
	return page


## The page with the next row free, which can be a new one.
static func _next_row(pages: Array, page: Dictionary) -> Dictionary:
	page["y"] += LINE
	return page if page["y"] + LINE <= BOTTOM else _new_page(pages)


static func _width_at(y: int) -> int:
	return WIDTH_BESIDE_SEAL if y + LINE > SEAL.position.y else WIDTH
