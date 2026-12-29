## The title screen at every shape of the window, its menu in the modern look (TitleMenu.gd) and the window "About".
extends SceneTree

const AboutText := preload("res://src/ui/AboutText.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const OwnPictures := preload("res://src/ui/OwnPictures.gd")
const TitleMenu := preload("res://src/ui/TitleMenu.gd")
const Session := preload("res://src/app/Session.gd")
const SAVE_DIR := "user://test_title_saves/"
const WIDE := Vector2i(1600, 900)
const OLD_SHAPE := Rect2(0, 0, 960, 720)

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
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var before := GraphicsMode.look
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	root.add_child(m)
	await process_frame
	m.title.skip_to_menu()
	await _test_shapes(m)
	await _test_menu(m)
	await _test_own_menu(m)
	await _test_about(m)
	_test_about_text()
	m.queue_free()
	await process_frame
	GraphicsMode.look = before
	print("TITLE SCREEN SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _look(m: Node, look: GraphicsMode.Look, shape: Vector2i) -> void:
	root.size = shape
	GraphicsMode.look = look
	m.show_graphics_mode()
	await process_frame


## A click where the player sees this place of the screen.
func _click(m: Node, at: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = root.get_final_transform() * (at - m.screen_area.area().position)
		event.global_position = event.position
		root.push_input(event)
		await process_frame


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)
	await process_frame


# -------------------------------------------------------------------- shapes

func _test_shapes(m: Node) -> void:
	print("--- The shape of the window")
	await _look(m, GraphicsMode.Look.ORIGINAL, WIDE)
	chk(m.title.area == OLD_SHAPE, "the original keeps its shape")
	await _look(m, GraphicsMode.Look.MODERN, WIDE)
	chk(m.title.area == Rect2(-160, 0, 1280, 720), "a wide window shows more on both sides: %s" % m.title.area)
	chk(m.audio_buttons.get_rect().end.x > 1100, "the sound buttons stand in its corner")
	await _look(m, GraphicsMode.Look.MODERN, Vector2i(960, 1200))
	chk(m.title.area == Rect2(0, -240, 960, 1200), "a high one above and below: %s" % m.title.area)
	await _look(m, GraphicsMode.Look.MODERN, WIDE)
	m.flow.start_mission(1)
	chk(m.screen_area.area() == OLD_SHAPE, "the windows of the game keep the shape of the original")
	m.flow.show_title()
	chk(m.title.area.size.x == 1280, "back on the title screen it is wide again")


# ---------------------------------------------------------------------- menu

func _test_menu(m: Node) -> void:
	print("--- The menu")
	for english: bool in [false, true]:
		Loc.set_mode(Loc.ENGLISH if english else Loc.GERMAN)
		for piece: String in ["legacy", "new", "old"]:
			chk(ResourceLoader.exists(TitleMenu.PIECES % ("%s_%s" % [piece, "en" if english else "de"])), "%s is there in %s" % [piece, "English" if english else "German"])
	Loc.set_mode(Loc.GERMAN)
	await _click(m, TitleMenu.OLD_GAME.get_center())
	chk(m.overlays.is_open() and m.title.is_covered, "a click on the second line opens the saved games")
	m.overlays.close()
	chk(not m.title.is_covered, "closed, the menu is free again")
	await _click(m, TitleMenu.NEW_GAME.get_center())
	chk(m.title.in_dialogue(), "a click on the first line begins a new game")
	m.title.skip_to_menu()
	await _look(m, GraphicsMode.Look.ORIGINAL, WIDE)
	await _click(m, m.title.F2_RECT.get_center())
	chk(m.overlays.is_open(), "the lines of the original are where its picture has them")
	m.overlays.close()


## A campaign with a title menu of its own: its picture is shown, with the lines where the original has them.
func _test_own_menu(m: Node) -> void:
	await _look(m, GraphicsMode.Look.MODERN, WIDE)
	OwnPictures._pictures = {"screen/f1f2_en": {}}
	chk(not m.title._is_built() and m.title._lines()[1] == m.title.F2_RECT, "the picture of a campaign takes the place of the menu")
	OwnPictures._pictures = {}
	chk(m.title._is_built(), "without one the menu is put together")


# --------------------------------------------------------------------- about

func _test_about(m: Node) -> void:
	print("--- About")
	await _click(m, m.title.ABOUT_RECT.get_center())
	chk(m.about.is_open() and m.title.is_covered, "the button opens the window")
	chk("Über dieses Projekt" in m.about.shown_text() and not "VocalSet" in m.about.shown_text(), "it begins with the project")
	await _key(KEY_END)
	chk("VocalSet" in m.about.shown_text() and "Almendra" in m.about.shown_text(), "at its end stands whose work it builds on")
	await _key(KEY_HOME)
	chk("Über dieses Projekt" in m.about.shown_text(), "and back to its beginning")
	await _key(KEY_ESCAPE)
	chk(not m.about.is_open() and m.title.visible and m.session.flow_state == Session.FLOW_TITLE, "Esc leads back to the menu")
	await _key(KEY_P)
	chk(m.about.is_open(), "the key opens it, too")
	await _click(m, m.about.LEAVE.get_center())
	chk(not m.about.is_open(), "the button closes it")


func _test_about_text() -> void:
	var german := AboutText.lines(false)
	var english := AboutText.lines(true)
	chk(german.size() == english.size() and german.size() > 20, "both languages have the same %d lines" % german.size())
	var unknown := {}
	for line: Array in german + english:
		for letter: String in line[1]:
			if letter.unicode_at(0) > 126 and not DosFont.UNICODE_TO_CP850.has(letter.unicode_at(0)):
				unknown[letter] = true
	chk(unknown.is_empty(), "the original's font has all letters %s" % [unknown.keys()])
	var links: Array = german.filter(func(line: Array) -> bool: return line[0] == AboutText.Kind.LINK)
	chk(links.size() > 5 and links.all(func(line: Array) -> bool: return line[1].begins_with("https://")), "its %d addresses are whole" % links.size())
	var after_head: Array = range(1, german.size()).filter(func(i: int) -> bool: return german[i - 1][0] == AboutText.Kind.HEAD and german[i][0] == AboutText.Kind.HEAD)
	chk(after_head.is_empty() and german[-1][0] != AboutText.Kind.HEAD, "no heading stands without a text")
