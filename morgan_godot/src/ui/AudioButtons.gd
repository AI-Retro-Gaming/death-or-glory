## Two small buttons in the upper right corner of every screen: music and sound on or off.
class_name AudioButtons
extends Control

signal music_pressed
signal sound_pressed

const SIDE := 30.0
const GAP := 6.0
const BACK := Color(0.06, 0.05, 0.04, 0.62)
const EDGE := Color(0.65, 0.56, 0.35, 0.75)
const SIGN := Color(0.93, 0.86, 0.68)
const OFF := Color(0.62, 0.57, 0.47)
const CROSS := Color(0.82, 0.24, 0.16)

## What is seen of the window (ScreenArea.gd): they stand in its corner.
var area := Rect2(0, 0, 960, 720):
	set(value):
		area = value
		_place()

var _music := true
var _sound := true


func _ready() -> void:
	size = Vector2(2 * SIDE + GAP, SIDE)
	_place()
	mouse_default_cursor_shape = CURSOR_POINTING_HAND


func _place() -> void:
	position = Vector2(area.end.x - size.x - GAP, area.position.y + GAP)


func show_state(music: bool, sound: bool) -> void:
	_music = music
	_sound = sound
	queue_redraw()


func _get_tooltip(at: Vector2) -> String:
	if at.x < SIDE + GAP / 2.0:
		return "Music on or off (N)" if Loc.is_english() else "Musik an oder aus (N)"
	return "Sounds on or off (K)" if Loc.is_english() else "Klänge an oder aus (K)"


func _gui_input(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if press == null or not press.pressed or press.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	if press.position.x < SIDE + GAP / 2.0:
		music_pressed.emit()
	else:
		sound_pressed.emit()


## The keys work on every screen, but not while a name is typed.
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key.pressed or key.echo or not key.keycode in [KEY_N, KEY_K]:
		return
	get_viewport().set_input_as_handled()
	if key.keycode == KEY_N:
		music_pressed.emit()
	else:
		sound_pressed.emit()


func _draw() -> void:
	_draw_button(0.0, _music, _draw_note)
	_draw_button(SIDE + GAP, _sound, _draw_horn)


func _draw_button(x: float, is_on: bool, sign: Callable) -> void:
	var place := Rect2(x, 0, SIDE, SIDE)
	draw_rect(place, BACK, true)
	draw_rect(place, EDGE, false, 1.5)
	sign.call(place.position, SIGN if is_on else OFF)
	if not is_on:
		draw_line(place.position + Vector2(6, 24), place.position + Vector2(24, 6), CROSS, 2.5, true)


## Two quavers under one beam.
func _draw_note(at: Vector2, color: Color) -> void:
	draw_circle(at + Vector2(10, 21), 3.0, color)
	draw_circle(at + Vector2(20, 19), 3.0, color)
	draw_line(at + Vector2(12.2, 21), at + Vector2(12.2, 9), color, 1.8, true)
	draw_line(at + Vector2(22.2, 19), at + Vector2(22.2, 7), color, 1.8, true)
	draw_line(at + Vector2(11.5, 9.5), at + Vector2(23, 7.5), color, 3.2, true)


## A loudspeaker with two waves.
func _draw_horn(at: Vector2, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([at + Vector2(6, 12), at + Vector2(10, 12), at + Vector2(15, 7), at + Vector2(15, 23), at + Vector2(10, 18), at + Vector2(6, 18)]), color)
	draw_arc(at + Vector2(15, 15), 5.0, -0.8, 0.8, 8, color, 1.8, true)
	draw_arc(at + Vector2(15, 15), 9.0, -0.8, 0.8, 12, color, 1.8, true)
