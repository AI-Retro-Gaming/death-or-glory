## Books of a campaign file: their pages, reading them, what an event opens, and
## the look the game remembers.
extends SceneTree

const Campaign := preload("res://src/app/Campaign.gd")
const CampaignLibrary := preload("res://src/app/CampaignLibrary.gd")
const CampaignCodec := preload("res://src/app/CampaignCodec.gd")
const BookPages := preload("res://src/ui/BookPages.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const StoryText := preload("res://src/core/StoryText.gd")
const Fixture := preload("res://tests/fixture.gd")
const SAVE_DIR := "user://test_books/"
const SAMPLE := "res://tests/data/book_pages.json"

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
	_test_format()
	_test_pages()
	await _test_game()
	print("BOOKS SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


static func _campaign(changes: Dictionary = {}, mission: Dictionary = {}) -> Dictionary:
	var map := PackedByteArray()
	map.resize(64 * 65)
	var m := {"level": 1, "title": "Karte", "width": 24, "height": 20, "map": Marshalls.raw_to_base64(map), "tile_set": 5,
		"own_heroes": [{"hero": "Raven", "x": 3, "y": 3}], "must_survive": ["Raven"]}
	var doc := {"format": "morgan-campaign", "version": 1, "id": "books", "name": "Lesestoff", "missions": [m.merged(mission, true), m.merged({"level": 2}, true)], "books": {
		"chronik": {"title": "Chronik", "title_en": "Chronicle", "author": "Bruder Anselm", "cover": "isle_map", "chapters": [
			{"title": "Der Anfang", "title_en": "The beginning", "parts": [{"picture": "titelbox", "caption": "Raven", "caption_en": "Raven himself"},
				{"text": "Es war einmal.\n\nUnd dann?", "text_en": "Once upon a time."}]},
			{"title": "Später", "from": 2, "parts": [{"text": "Ein Wort. ".repeat(300)}]},
			{"title": "Zuletzt", "from": "end", "parts": [{"text": "Ende"}]}]},
		"lieder": {"title": "Lieder", "chapters": [{"parts": [{"text": "La la"}]}]}}}
	doc.merge(changes, true)
	return JSON.parse_string(JSON.stringify(doc))


func _test_format() -> void:
	print("-- the format")
	var doc := _campaign()
	chk(CampaignLibrary.check(doc).is_empty(), "A campaign with books (%s)" % CampaignLibrary.check(doc))
	chk(JSON.parse_string(JSON.stringify(CampaignCodec.decode(CampaignCodec.encode(doc))["books"])) == doc["books"], "The compact form keeps them")
	for bad in [[{"books": []}, "books"], [{"books": {"a": {"title": "", "chapters": []}}}, "title"], [{"books": {"a": {"title": "A"}}}, "chapters"],
			[{"books": {"a": {"title": "A", "chapters": [{"parts": [{"text": 3}]}]}}}, "text"], [{"books": {"a": {"title": "A", "chapters": [{"from": 9, "parts": []}]}}}, "from"],
			[{"books": {"a": {"title": "A", "chapters": [{"from": "later", "parts": []}]}}}, "from"]]:
		var err := CampaignLibrary.check(_campaign(bad[0]))
		chk(err.begins_with("Fehler in books") and err.contains(bad[1]), "Refused: %s" % err)
	for action in [{"type": "book", "book": "keins"}, {"type": "book", "book": "chronik", "chapter": 4}, {"type": "book"}]:
		var err := CampaignLibrary.check(_campaign({}, {"events": [{"id": "read", "at": "round", "do": [action]}]}))
		chk(err.contains("book"), "Refused: %s (%s)" % [str(action), err])
	StoryText.campaign = doc
	var books := StoryText.books(true)
	chk(books[0]["title"] == "Chronicle" and books[0]["chapters"][0]["parts"] == [{"picture": "titelbox", "caption": "Raven himself"}, {"text": "Once upon a time."}] \
		and books[0]["chapters"][1]["title"] == "Später" and books[1]["title"] == "Lieder", "English where there is an English text")
	StoryText.campaign = {}
	chk(StoryText.books(false).is_empty(), "The original has none")


func _test_pages() -> void:
	print("-- the pages")
	var sample: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAMPLE))
	for one in sample["chapters"]:
		var pages := BookPages.of(one["chapter"])
		var plain: Variant = JSON.parse_string(JSON.stringify(pages))
		chk(plain == one["pages"], "%s: %d pages" % [one["what"], pages.size()])
		if plain != one["pages"]:
			print(JSON.stringify(plain))
		var fits := pages.all(func(p: Dictionary) -> bool: return p.has("picture") or p["lines"].all(func(l: Array) -> bool:
			return l[0] >= BookPages.TOP and l[0] + BookPages.LINE <= BookPages.BOTTOM and (Lettering.width(l[1]) <= BookPages.WIDTH or not " " in l[1])))
		chk(fits, "... and every line is on the paper")


func _key(m: Node, code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	m.book._unhandled_input(ev)


func _click(m: Node, x: float, y: float, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.position = Vector2(x, y) * Lettering.PX
	m.book._gui_input(ev)


func _write_look(look: String) -> void:
	var file := ConfigFile.new()
	file.set_value("display", "look", look)
	file.save(SAVE_DIR.path_join(GraphicsMode.FILE))


func _clear() -> void:
	for file in DirAccess.get_files_at(SAVE_DIR):
		DirAccess.remove_absolute(SAVE_DIR.path_join(file))


func _test_game() -> void:
	print("-- the game")
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	_clear()
	var m: Node = load("res://src/Main.gd").new()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	get_root().add_child(m)
	await process_frame
	chk(not m.title._has_books() and not GraphicsMode.is_modern(), "The title screen of the original has no books, and the original look")
	m.flow.use_campaign(Campaign.new(_campaign()))
	m.flow.show_title()
	chk(m.title._has_books(), "That of the campaign has")
	m.title.books_requested.emit()
	await process_frame
	chk(m.is_window_open() and m.book.info() == {"view": "shelf", "books": ["Chronik", "Lieder"]}, "Several books stand on a shelf (%s)" % str(m.book.info()))
	_key(m, KEY_DOWN)
	_key(m, KEY_ENTER)
	chk(m.book.view == "chapters" and m.book.info()["book"] == "Lieder", "Without a cover a book opens at its chapters")
	_key(m, KEY_ESCAPE)
	_key(m, KEY_UP)
	_key(m, KEY_ENTER)
	await process_frame
	chk(m.book.view == "cover", "The cover")
	_key(m, KEY_ENTER)
	await process_frame
	chk(m.book.info()["chapters"] == ["1.  Der Anfang", "2.  ...", "3.  ..."], "A chapter of a mission still to come is closed (%s)" % str(m.book.info()))
	_key(m, KEY_DOWN)
	_key(m, KEY_ENTER)
	chk(m.book.view == "chapters", "It does not open")
	_click(m, 60, BookWindow.LIST_TOP + 3)
	await process_frame
	chk(m.book.info()["picture"] == "titelbox" and m.book.info()["pages"] == 2 and m.book.info()["text"] == "Raven", "A click opens the first: a picture with its line")
	_click(m, 200, 100)
	await process_frame
	chk(m.book.info()["text"] == "Es war einmal.\nUnd dann?", "... then the text (%s)" % str(m.book.info()))
	_key(m, KEY_LEFT)
	chk(m.book.info()["page"] == 1, "Back a page")
	_click(m, 200, 100)
	_click(m, 200, 100)
	chk(m.book.view == "chapters", "After the last page that can be read come the chapters")
	_click(m, 270, 180)
	_click(m, 270, 180, MOUSE_BUTTON_RIGHT)
	chk(not m.book.is_open() and m.title._state == "MENU", "The seal and the right button lead out")

	# In a battle: the menu, chapters of missions reached, and a chapter an event opens.
	var doc := _campaign({}, {"events": [{"id": "read", "at": "round", "do": [{"type": "book", "book": "chronik", "chapter": 2}]}]})
	m.flow.use_campaign(Campaign.new(doc))
	m.flow.start_mission(2)
	m.flow.start_mission(1)
	m.flow.begin_play()
	await Fixture.advance_until(m, func() -> bool: return not m.is_input_locked())
	m.play_input.open_game_menu()
	var actions: Array = m.action_menu._items.map(func(i: Dictionary) -> String: return i["action"])
	chk(actions == ["save_game", "load_game", "volume", "books", "watch", "leave", ""], "The game menu has them (%s)" % str(actions))
	m.action_menu.close()
	m.play_input.action_chosen("books", {})
	await process_frame
	_key(m, KEY_ENTER)
	_key(m, KEY_ENTER)
	chk(m.book.info()["chapters"][1] == "2.  Später", "A mission reached opens its chapter (%s)" % str(m.book.info()))
	m.book.close()
	m.replay.end_turn()
	await Fixture.advance_until(m, func() -> bool: return m.book.is_open())
	chk(m.book.view == "page" and m.book.info()["chapter"] == 2 and m.bridge.status()["book"]["chapter"] == 2, "An event opens a chapter")
	var pages: int = m.book.info()["pages"]
	for i in pages - 1:
		_key(m, KEY_SPACE)
	chk(m.book.info()["page"] == pages and pages > 2, "Its %d pages" % pages)
	m.bridge.advance()
	chk(not m.book.is_open(), "Its end closes it")
	await Fixture.advance_until(m, func() -> bool: return m.bridge.waiting_for() == "play")
	chk(m.dog_engine.state.round_num == 2, "The round goes on")

	# The look is kept.
	chk(Loc.leader("2. Wachoffizie") == "2. Wachoffizie", "The original look keeps its names")
	m.toggle_graphics_mode()
	chk(not GraphicsMode.is_modern(), "Without a 3D view there is no other one")
	m.view.open(func(_text: String) -> void: pass)
	m.toggle_graphics_mode()
	chk(GraphicsMode.is_modern() and m.map_view.material != null and m.get_window().content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS, "The modern look")
	chk(Loc.leader("2. Wachoffizie") == "2. Wachoffizier", "... shows a name in full the original cuts off")
	GraphicsMode.look = GraphicsMode.Look.ORIGINAL
	GraphicsMode.read(SAVE_DIR, true)
	chk(GraphicsMode.is_modern(), "It is kept between games")
	GraphicsMode.read(SAVE_DIR, false)
	chk(not GraphicsMode.is_modern(), "... but needs the view")
	_write_look("Modern (2D)")
	GraphicsMode.read(SAVE_DIR, true)
	chk(GraphicsMode.is_modern(), "The modern look of earlier versions is the one there is now")
	m.toggle_graphics_mode()
	chk(not GraphicsMode.is_modern() and m.map_view.material == null and m.get_window().content_scale_mode == Window.CONTENT_SCALE_MODE_VIEWPORT, "The original look again")

	# The last chapter opens once the campaign has been won.
	m.flow.open_ending()
	m.flow.show_title()
	m.title.books_requested.emit()
	await process_frame
	_key(m, KEY_ENTER)
	_key(m, KEY_ENTER)
	chk(m.book.info()["chapters"][2] == "3.  Zuletzt", "A campaign won opens its last chapter (%s)" % str(m.book.info()))
	m.queue_free()
	await process_frame
	_clear()
