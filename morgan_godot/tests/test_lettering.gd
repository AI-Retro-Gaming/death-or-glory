## The two fonts of the game (src/ui/Lettering.gd): the pixels of the original and the font of the modern look, which has
## to do with the room the original's letters had.
extends SceneTree

const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const SECTIONS := ["intro", "stseqs", "infos", "deaths"]

var passed := 0
var failed := 0


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


func _init() -> void:
	var before := GraphicsMode.look
	_test_paragraphs()
	_test_room()
	GraphicsMode.look = before
	print("LETTERING SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_paragraphs() -> void:
	var lines := ["(Werthas)", "\"Unser Name muß unter-", "gehen - oder ", "Nord-", "Süd.", "", "Ende", "(Weiter)"]
	GraphicsMode.look = GraphicsMode.Look.ORIGINAL
	chk(Lettering.page(lines) == "\n".join(lines), "The original keeps the lines of a page")
	GraphicsMode.look = GraphicsMode.Look.MODERN
	chk(Lettering.page(lines) == "(Werthas)\n\"Unser Name muß untergehen - oder Nord- Süd.\n\nEnde\n(Weiter)", "The modern look joins them, and words that were divided")


## No text needs more lines than in the original, and no line is wider than the room for it.
func _test_room() -> void:
	var texts: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/dog_extracted/dos_texts.json"))
	for section: String in SECTIONS:
		var too_long: Array = []
		var pages: Array = []
		_collect(texts[section], pages)
		for lines: Array in pages:
			GraphicsMode.look = GraphicsMode.Look.ORIGINAL
			var room := Lettering.wrap_text(Lettering.page(lines), Lettering.PAGE_W).size()
			GraphicsMode.look = GraphicsMode.Look.MODERN
			var written := Lettering.wrap_text(Lettering.page(lines), Lettering.PAGE_W)
			if written.size() > room or written.any(func(line: String) -> bool: return Lettering.width(line) > Lettering.PAGE_W):
				too_long.append(lines[0])
		chk(not pages.is_empty() and too_long.is_empty(), "%s: %d pages fit beside the portrait %s" % [section, pages.size(), too_long])


## The pages of a section: arrays of lines, wherever they are.
func _collect(node: Variant, pages: Array) -> void:
	if node is Array and not node.is_empty() and node[0] is String:
		pages.append(node)
	elif node is Array or node is Dictionary:
		for part: Variant in (node.values() if node is Dictionary else node):
			_collect(part, pages)
