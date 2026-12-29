## The bar at the lower edge while somebody else plays (WatchMode.gd): what they are doing and what they are after, and
## pause, speed and an end to it.
class_name WatchBar
extends Control

signal pause_pressed
signal speed_pressed
signal stop_pressed
signal talk_pressed

const BOTTOM := 720.0
const HEIGHT := 32.0
## So much higher it is with every line above the buttons.
const LINE := 22.0
## A reason why the game stands still may take so many of them.
const MOST_LINES := 5
const MARGIN := 12.0
const BACK := Color(0.06, 0.05, 0.04, 0.82)
const EDGE := Color(0.65, 0.56, 0.35, 0.75)
const TEXT_SCALE := 1.75
const NOTE_SCALE := 1.5
## The buttons from the right: width and signal.
const WIDTHS := {"stop": 190.0, "speed": 62.0, "pause": 118.0, "talk": 128.0}
const LIT := Color(0.65, 0.56, 0.35, 0.45)

var _info := {}


func _ready() -> void:
	_grow(HEIGHT)
	visible = false


## `info`: see WatchMode.info(); `is_shown`: whether there is a game to watch; `has_news`: whether the one who plays has said
## something that has not been read.
func show_info(info: Dictionary, is_shown: bool, has_news := false) -> void:
	_info = info.merged({"news": has_news})
	visible = is_shown
	_grow(HEIGHT + LINE * _upper_lines().size())
	queue_redraw()


func _grow(height: float) -> void:
	position = Vector2(0, BOTTOM - height)
	size = Vector2(960, height)


## Whether nothing goes on before the person who watches says so; the text is the reason and is shown as a whole.
func _is_stuck() -> bool:
	return bool(_info.get("stuck", false))


## What stands above the row with the buttons.
func _upper_lines() -> Array:
	if _is_stuck():
		return Lettering.wrap_text(_plain(str(_info["text"])), (size.x - MARGIN * 2) / TEXT_SCALE).slice(0, MOST_LINES)
	if _goal().is_empty() and _note().is_empty():
		return []
	return [_cut(_goal(), size.x - MARGIN * 3 - _note_width())]


func _note_width() -> float:
	return Lettering.width(_note()) * NOTE_SCALE


## What the one who plays is after, "" when that is not known.
func _goal() -> String:
	var goal := str(_info.get("goal", ""))
	return "" if goal.is_empty() else "%s: %s" % ["Plan" if Loc.is_english() else "Vorhaben", goal]


## What else there is to know about whoever plays.
func _note() -> String:
	return str(_info.get("note", ""))


func _labels() -> Dictionary:
	var en := Loc.is_english()
	var pause: Array = [["Pause", "Go on"], ["Pause", "Weiter"]][0 if en else 1]
	return {"talk": "Talk (T)" if en else "Reden (T)", "stop": "Play yourself" if en else "Selbst spielen", "speed": "x%s" % str(_info["speed"]).trim_suffix(".0"),
		"pause": pause[1 if _info["paused"] else 0]}


func _rects() -> Dictionary:
	var out := {}
	var right := size.x - 6.0
	for button: String in WIDTHS:
		if button == "talk" and not _info.get("talks", false):
			continue
		out[button] = Rect2(right - WIDTHS[button], size.y - HEIGHT + 4, WIDTHS[button], HEIGHT - 8)
		right -= WIDTHS[button] + 6.0
	return out


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACK, true)
	draw_line(Vector2.ZERO, Vector2(size.x, 0), EDGE, 1.5)
	var lines := _upper_lines()
	for i in lines.size():
		Lettering.draw_text(self, lines[i], Vector2(MARGIN, 6 + LINE * i), Lettering.BLUE, TEXT_SCALE)
	var rects := _rects()
	var row := size.y - HEIGHT + 8
	if _is_stuck():
		Lettering.draw_text(self, _note(), Vector2(MARGIN, row), Lettering.ENDING, NOTE_SCALE)
	else:
		Lettering.draw_text(self, _note(), Vector2(size.x - MARGIN - _note_width(), 7), Lettering.ENDING, NOTE_SCALE)
		Lettering.draw_text(self, _cut(str(_info.get("text", "")), rects.values()[-1].position.x - 20), Vector2(MARGIN, row), Lettering.BLUE, TEXT_SCALE)
	var labels := _labels()
	if rects.has("talk") and _info["news"]:
		draw_rect(rects["talk"], LIT, true)
	for button: String in rects:
		draw_rect(rects[button], EDGE, false, 1.5)
		Lettering.draw_text(self, labels[button], rects[button].position + Vector2(10, 6), Lettering.BLUE, 1.65)


## The original's font has no sign for three dots.
static func _plain(text: String) -> String:
	return text.replace("…", "...")


## As much of a text as there is room for.
static func _cut(whole: String, room: float) -> String:
	var text := _plain(whole)
	if Lettering.width(text) * TEXT_SCALE <= room:
		return text
	while not text.is_empty() and Lettering.width(text + "...") * TEXT_SCALE > room:
		text = text.left(-1)
	return text + "..."


func _gui_input(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if press == null or not press.pressed:
		return
	accept_event()
	var rects := _rects()
	for button: String in rects:
		if (rects[button] as Rect2).has_point(press.position):
			_press(button)
			return


func _press(button: String) -> void:
	match button:
		"stop":
			stop_pressed.emit()
		"speed":
			speed_pressed.emit()
		"pause":
			pause_pressed.emit()
		"talk":
			talk_pressed.emit()


## The space bar stops and goes on, and T opens the talk, before a window can take them.
func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not visible or key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_SPACE:
		get_viewport().set_input_as_handled()
		pause_pressed.emit()
	elif key.keycode == KEY_T and _info.get("talks", false):
		get_viewport().set_input_as_handled()
		talk_pressed.emit()
