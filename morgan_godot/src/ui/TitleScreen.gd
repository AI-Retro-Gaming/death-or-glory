## 1994 DOS intro attract loop + title menu (F1F2.RLC) + INT.DAT dialogue.
## In the order of the original:
##   Intro: TXT1 -> TXT2 -> 3BLITZ -> TXT3 -> 3BLITZ (silhouette flash) -> TXT4 -> TITELBOX -> TXT5 -> F1F2.RLC
##   Idle on F1F2.RLC (~12s): ISLE_MAP -> TITELBOX -> F1F2.RLC
##   [F1] Neues Spiel beginnen -> INT.DAT (24 icy blue-white dialogue beats on RAB.RLC) -> new_requested
##   [F2] Altes Spiel fortsetzen -> open_load_menu_requested (Laden & Speichern overlay)
class_name TitleScreen
extends Control

const StoryText := preload("res://src/core/StoryText.gd")
const Recordings := preload("res://src/core/Recordings.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const OwnPictures := preload("res://src/ui/OwnPictures.gd")
const TitleMenu := preload("res://src/ui/TitleMenu.gd")

signal new_requested()
signal open_load_menu_requested()
## The choice of the campaign, shown only when there are own ones.
signal next_campaign_requested()
signal graphics_toggled()
## The computer shall play.
signal watch_requested()
## A language model of the player shall play.
signal model_requested()
## The books of the campaign, for one that has some.
signal books_requested()
## What this project is and whose work it builds on.
signal about_requested()

const W := 960.0
const H := 720.0
const GOLD := Color(0.95, 0.84, 0.30)

# Exact 1994 DOG.EXE intro sequence steps: [{screen, dur, flash}]
const INTRO_STEPS := [
	{"screen": "txt1", "dur": 3.4, "flash": false},
	{"screen": "txt2", "dur": 3.4, "flash": false},
	{"screen": "3blitz", "dur": 2.2, "flash": true},
	{"screen": "txt3", "dur": 3.4, "flash": false},
	{"screen": "3blitz", "dur": 2.4, "flash": true},
	{"screen": "txt4", "dur": 3.4, "flash": false},
	{"screen": "titelbox", "dur": 3.2, "flash": false},
	{"screen": "txt5", "dur": 3.0, "flash": false},
]

# Hitboxes on f1f2.png (320x240 coords * 3):
const F1_RECT := Rect2(42, 210, 860, 84)
const F2_RECT := Rect2(42, 326, 860, 84)
# The small buttons in rows at the bottom.
const INTRO_BTN_RECT := Rect2(786, 676, 160, 34)
const MODE_TOGGLE_RECT := Rect2(552, 676, 224, 34)
const GRAPHICS_RECT := Rect2(14, 676, 318, 34)
const ABOUT_RECT := Rect2(342, 676, 200, 34)
const CAMPAIGN_RECT := Rect2(14, 636, 528, 34)
const BOOKS_RECT := Rect2(552, 596, 224, 34)
const WATCH_RECT := Rect2(786, 636, 160, 34)
const MODEL_RECT := Rect2(552, 636, 224, 34)
const ERROR_AT := Vector2(40, 562)

## What is seen of the window (ScreenArea.gd).
var area := Rect2(0, 0, W, H):
	set(value):
		area = value
		queue_redraw()

## A window stands before the menu.
var is_covered := false:
	set(value):
		is_covered = value
		queue_redraw()

var _state := "INTRO"  # INTRO | MENU | ATTRACT_MAP | ATTRACT_TITLE | INTRO_DIALOG
var _step_idx := 0
var _dlg_idx := 0
var _timer := 0.0
var _idle_timer := 0.0
var _intro_records: Array = []
var _err_text := ""
var _hover_item := -1
var _campaign: RefCounted = null  # Campaign.gd
var _campaign_choice := false
## Whether there is another look to choose.
var offers_looks := false


func _ready() -> void:
	set_size(Vector2(W, H))
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	replay_intro()


func _process(delta: float) -> void:
	if not visible or is_covered:
		return
	_timer += delta
	if _state == "INTRO":
		var st: Dictionary = INTRO_STEPS[_step_idx]
		queue_redraw()
		if _timer >= float(st["dur"]):
			_advance_intro()
	elif _state == "MENU":
		_idle_timer += delta
		if _idle_timer >= 14.0 and _hover_item == -1:
			_state = "ATTRACT_MAP"
			_timer = 0.0
			queue_redraw()
	elif _state == "ATTRACT_MAP":
		queue_redraw()
		if _timer >= 3.5:
			_state = "ATTRACT_TITLE"
			_timer = 0.0
	elif _state == "ATTRACT_TITLE":
		queue_redraw()
		if _timer >= 3.5:
			_state = "MENU"
			_timer = 0.0
			_idle_timer = 0.0


func _advance_intro() -> void:
	_timer = 0.0
	if _state == "INTRO":
		_step_idx += 1
		if _step_idx >= INTRO_STEPS.size():
			_state = "MENU"
			_idle_timer = 0.0
	elif _state in ["ATTRACT_MAP", "ATTRACT_TITLE"]:
		_state = "MENU"
		_idle_timer = 0.0
	elif _state == "INTRO_DIALOG":
		_dlg_idx += 1
		if _dlg_idx >= _intro_records.size():
			_state = "MENU"
			new_requested.emit()
	queue_redraw()


## The dialogue before a new game, then the game (new_requested).
func begin_new_game() -> void:
	_idle_timer = 0.0
	_intro_records = StoryText.opening(Loc.is_english())
	if _intro_records.is_empty():
		skip_to_menu()
		new_requested.emit()
		return
	_state = "INTRO_DIALOG"
	_dlg_idx = 0
	_timer = 0.0
	queue_redraw()


func skip_to_menu() -> void:
	_state = "MENU"
	_idle_timer = 0.0
	_err_text = ""
	queue_redraw()


func replay_intro() -> void:
	_state = "INTRO"
	_step_idx = 0
	_dlg_idx = 0
	_timer = 0.0
	_idle_timer = 0.0
	queue_redraw()


func set_error(msg: String) -> void:
	_err_text = msg
	queue_redraw()


## The dialogue before a new game goes on.
func in_dialogue() -> bool:
	return _state == "INTRO_DIALOG"


func dialogue_text() -> String:
	return " ".join(_intro_records[_dlg_idx]["lines"])


## The names of the recordings of the line that is shown.
func recordings() -> Array:
	return Recordings.opening(_dlg_idx) if in_dialogue() else []


## The next line of the dialogue, or the next picture of the opening.
func advance() -> void:
	_advance_intro()


## There are other campaigns to choose from.
func has_choice() -> bool:
	return _campaign_choice


## `choice`: there are others to choose from.
func show_campaign(campaign: RefCounted, choice: bool) -> void:
	_campaign = campaign
	_campaign_choice = choice
	queue_redraw()


func _draw() -> void:
	draw_rect(area, Color.BLACK, true)

	if _state == "INTRO":
		var st: Dictionary = INTRO_STEPS[_step_idx]
		var tex := DosAssets.get_screen(String(st["screen"]))
		var dur := float(st["dur"])
		var fade_in := clampf(_timer / 0.45, 0.0, 1.0)
		var fade_out := clampf((dur - _timer) / 0.35, 0.0, 1.0)
		var br := minf(fade_in, fade_out)
		if tex != null:
			draw_texture_rect(tex, Rect2(0, 0, W, H), false, Color(br, br, br, 1.0))
		if bool(st["flash"]):
			var flash := 0.0
			if (_timer > 0.35 and _timer < 0.48) or (_timer > 1.05 and _timer < 1.20) or (_timer > 1.65 and _timer < 1.80):
				flash = 0.42
			if flash > 0.0:
				draw_rect(Rect2(0, 0, W, H), Color(0.85, 0.92, 1.0, flash), true)
		return

	if _state == "ATTRACT_MAP":
		var isle := DosAssets.get_screen("isle_map")
		var br := minf(clampf(_timer / 0.45, 0.0, 1.0), clampf((3.5 - _timer) / 0.40, 0.0, 1.0))
		if isle != null:
			draw_texture_rect(isle, Rect2(0, 0, W, H), false, Color(br, br, br, 1.0))
		return

	if _state == "ATTRACT_TITLE":
		var tb := DosAssets.get_screen("titelbox")
		var br := minf(clampf(_timer / 0.45, 0.0, 1.0), clampf((3.5 - _timer) / 0.40, 0.0, 1.0))
		if tb != null:
			draw_texture_rect(tb, Rect2(0, 0, W, H), false, Color(br, br, br, 1.0))
		return

	if _state == "INTRO_DIALOG":
		# Exact original INT.DAT on RAB.RLC (verified against flow_01.png):
		# 64x63 portrait at (32,31), text from (120,30), both in original pixels
		var bg := DosAssets.get_screen("rab")
		if bg != null:
			draw_texture_rect(bg, Rect2(0, 0, W, H), false)
		if _dlg_idx < _intro_records.size():
			var rec: Dictionary = _intro_records[_dlg_idx]
			var port := DosAssets.get_portrait(String(rec.get("portrait", "rav")))
			if port != null:
				draw_texture_rect(port, Rect2(96, 93, 192, 189), false)
			Lettering.wrapped(self, Lettering.page(rec["lines"]), 120, 30, Lettering.PAGE_W, Lettering.BLUE)
		return

	if _state == "MENU":
		if _is_built() and is_covered:
			TitleMenu.draw_wall(self, area)
			return
		if _is_built():
			TitleMenu.draw(self, area, _hover_item)
		else:
			_draw_menu_picture()

		# Buttons at the bottom: graphics, language and intro; above them the campaign and its books
		if _campaign_choice:
			_draw_button(CAMPAIGN_RECT, "%s: %s" % ["Campaign (C)" if Loc.is_english() else "Kampagne (C)", _campaign.name(Loc.is_english())])
		if _has_books():
			_draw_button(BOOKS_RECT, "Books (B)" if Loc.is_english() else "Bücher (B)")
		_draw_button(WATCH_RECT, "Watch (W)" if Loc.is_english() else "Zusehen (Z)")
		_draw_button(MODEL_RECT, "Your model (L)" if Loc.is_english() else "Sprachmodell (L)")
		if offers_looks:
			_draw_button(GRAPHICS_RECT, GraphicsMode.label(Loc.is_english()) + " (G)")
		_draw_button(ABOUT_RECT, "About (A)" if Loc.is_english() else "Projekt (P)")
		draw_rect(MODE_TOGGLE_RECT, Color(0.06, 0.08, 0.10, 0.72), true)
		draw_rect(MODE_TOGGLE_RECT, Color(0.55, 0.78, 0.95, 0.75) if Loc.is_english() else Color(0.65, 0.56, 0.35, 0.65), false, 1.5)
		var mlbl := "Mode: English" if Loc.is_english() else "Modus: Deutsch"
		Lettering.draw_text(self, mlbl, MODE_TOGGLE_RECT.position + Vector2(12, 9), Lettering.BLUE, 1.65)

		draw_rect(INTRO_BTN_RECT, Color(0.06, 0.05, 0.04, 0.72), true)
		draw_rect(INTRO_BTN_RECT, Color(0.65, 0.56, 0.35, 0.65), false, 1.5)
		Lettering.draw_text(self, Loc.ui("replay_intro"), INTRO_BTN_RECT.position + Vector2(18, 9), Lettering.BLUE, 1.75)

		if not _err_text.is_empty():
			Lettering.draw_text(self, _err_text, ERROR_AT, Lettering.BLUE, 2.0)
		return


## The menu of the original (F1F2.RLC, verified against ng_00_menu.png), or the one of the campaign.
func _draw_menu_picture() -> void:
	draw_texture_rect(DosAssets.get_screen("f1f2"), Rect2(0, 0, W, H), false)
	if _hover_item != -1:
		var line: Rect2 = _lines()[_hover_item]
		draw_rect(line, Color(1.0, 0.85, 0.3, 0.12), true)
		draw_texture_rect(DosAssets.get_ui("menu_cursor"), Rect2(14, line.position.y + 14, 42, 42), false)


## The menu is put together out of single pieces: in the modern look, unless the campaign has a picture of its own.
func _is_built() -> bool:
	return GraphicsMode.is_modern() and not OwnPictures.is_own("screen/f1f2")


## Where the lines for a new and an old game stand.
func _lines() -> Array:
	return [TitleMenu.NEW_GAME, TitleMenu.OLD_GAME] if _is_built() else [F1_RECT, F2_RECT]


func _has_books() -> bool:
	return _campaign != null and _campaign.has_books()


func _draw_button(rect: Rect2, label: String) -> void:
	draw_rect(rect, Color(0.06, 0.05, 0.04, 0.72), true)
	draw_rect(rect, Color(0.65, 0.56, 0.35, 0.65), false, 1.5)
	while Lettering.width(label) * 1.65 > rect.size.x - 24:
		label = label.left(-1)
	Lettering.draw_text(self, label, rect.position + Vector2(12, 9), Lettering.BLUE, 1.65)


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion:
		_idle_timer = 0.0
		var prev := _hover_item
		_hover_item = -1
		if _state == "MENU":
			_hover_item = _lines().find_custom(func(line: Rect2) -> bool: return line.has_point(event.position))
		if prev != _hover_item:
			queue_redraw()
		return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		_idle_timer = 0.0
		if _state in ["INTRO", "ATTRACT_MAP", "ATTRACT_TITLE", "INTRO_DIALOG"]:
			_advance_intro()
			return
		if _state == "MENU":
			var lines := _lines()
			if lines[0].has_point(event.position):
				begin_new_game()
			elif lines[1].has_point(event.position):
				open_load_menu_requested.emit()
			elif MODE_TOGGLE_RECT.has_point(event.position):
				Loc.set_mode(Loc.GERMAN if Loc.is_english() else Loc.ENGLISH)
				queue_redraw()
			elif INTRO_BTN_RECT.has_point(event.position):
				replay_intro()
			elif offers_looks and GRAPHICS_RECT.has_point(event.position):
				graphics_toggled.emit()
			elif ABOUT_RECT.has_point(event.position):
				about_requested.emit()
			elif WATCH_RECT.has_point(event.position):
				watch_requested.emit()
			elif MODEL_RECT.has_point(event.position):
				model_requested.emit()
			elif _campaign_choice and CAMPAIGN_RECT.has_point(event.position):
				next_campaign_requested.emit()
			elif _has_books() and BOOKS_RECT.has_point(event.position):
				books_requested.emit()
			return


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_idle_timer = 0.0
		if _state in ["INTRO", "ATTRACT_MAP", "ATTRACT_TITLE"]:
			if event.keycode == KEY_ESCAPE:
				skip_to_menu()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_F1:
				begin_new_game()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_F2:
				skip_to_menu()
				open_load_menu_requested.emit()
				get_viewport().set_input_as_handled()
			elif event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
				_advance_intro()
				get_viewport().set_input_as_handled()
		elif _state == "INTRO_DIALOG":
			if event.keycode == KEY_ESCAPE:
				_state = "MENU"
				new_requested.emit()
				get_viewport().set_input_as_handled()
			elif event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
				_advance_intro()
				get_viewport().set_input_as_handled()
		elif _state == "MENU":
			if event.keycode == KEY_F1 or event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
				begin_new_game()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_F2:
				skip_to_menu()
				open_load_menu_requested.emit()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_C and _campaign_choice:
				next_campaign_requested.emit()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_G and offers_looks:
				graphics_toggled.emit()
				get_viewport().set_input_as_handled()
			elif event.keycode in [KEY_A, KEY_P]:
				about_requested.emit()
				get_viewport().set_input_as_handled()
			elif event.keycode in [KEY_W, KEY_Z]:
				watch_requested.emit()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_L:
				model_requested.emit()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_B and _has_books():
				books_requested.emit()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_I:
				replay_intro()
				get_viewport().set_input_as_handled()
