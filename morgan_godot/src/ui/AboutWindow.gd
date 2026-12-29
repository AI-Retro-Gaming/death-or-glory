## The window behind "Das Projekt" / "About" on the title screen: one page that is longer than the window (AboutText.gd).
## It is moved with the wheel, the keys, by dragging it or at the bar on its right; its addresses can be opened.
class_name AboutWindow
extends Control

signal closed

const AboutText := preload("res://src/ui/AboutText.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const TitleMenu := preload("res://src/ui/TitleMenu.gd")
const W := 960.0
const H := 720.0
const PAGE := Rect2(80, 34, 800, 616)
## Where its lines are seen.
const VIEW := Rect2(80, 44, 800, 596)
const LEAVE := Rect2(400, 664, 160, 34)
const BACK := Color(0.06, 0.05, 0.04, 0.72)
const EDGE := Color(0.65, 0.56, 0.35, 0.65)
const BAR := Color(0.65, 0.56, 0.35, 0.9)
const MARGIN := Vector2(38, 16)
const BAR_WIDTH := 10.0
## Of each kind of line: size of the letters, ink, space above it.
const LOOKS := {
	AboutText.Kind.TITLE: [3.0, Lettering.BLUE, 0.0],
	AboutText.Kind.HEAD: [2.3, Lettering.ENDING, 26.0],
	AboutText.Kind.TEXT: [1.9, Lettering.BLUE, 10.0],
	AboutText.Kind.ITEM: [1.9, Lettering.BLUE, 5.0],
	AboutText.Kind.LINK: [1.75, Lettering.ENDING, 6.0],
}
const INDENT := 22.0
const LINE_SPACING := 1.18
const WHEEL_STEP := 60.0
## A press that moves the page further than this is no click.
const STILL := 6.0

## What is seen of the window (ScreenArea.gd).
var area := Rect2(0, 0, W, H):
	set(value):
		area = value
		queue_redraw()

var _page := Control.new()
## The written lines: {"text", "at", "scale", "ink", "link"}.
var _rows: Array = []
var _height := 0.0
var _scroll := 0.0
## While the button is held: "" | "page" | "bar", and how far the mouse has gone.
var _held := ""
var _way := 0.0


func _ready() -> void:
	visible = false
	size = Vector2(W, H)
	_page.position = VIEW.position
	_page.size = VIEW.size
	_page.clip_contents = true
	_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.use_parent_material = true
	_page.draw.connect(_draw_page)
	add_child(_page)


func is_open() -> bool:
	return visible


func open() -> void:
	visible = true
	_held = ""
	_lay_out()
	_move_to(0.0)


func hide_now() -> void:
	visible = false


func close() -> void:
	hide_now()
	closed.emit()


## The text that can be seen now.
func shown_text() -> String:
	return "\n".join(_rows.filter(func(row: Dictionary) -> bool: return row["at"].y >= _scroll and row["at"].y < _scroll + VIEW.size.y)
		.map(func(row: Dictionary) -> String: return row["text"]))


func _lay_out() -> void:
	_rows = []
	var y := MARGIN.y
	for line: Array in AboutText.lines(Loc.is_english()):
		var scale: float = LOOKS[line[0]][0]
		var left := MARGIN.x + (INDENT if line[0] == AboutText.Kind.ITEM else 0.0)
		var width := PAGE.size.x - left - MARGIN.x - BAR_WIDTH
		y += LOOKS[line[0]][2]
		if line[0] == AboutText.Kind.ITEM:
			_rows.append({"text": "-", "at": Vector2(MARGIN.x, y), "scale": scale, "ink": Lettering.BLUE, "link": ""})
		for text: String in Lettering.wrap_text(line[1], width / scale):
			_rows.append({"text": text, "at": Vector2(left, y), "scale": scale, "ink": LOOKS[line[0]][1], "link": line[1] if line[0] == AboutText.Kind.LINK else ""})
			y += Lettering.LINE_H * scale * LINE_SPACING
	_height = y + MARGIN.y


# ------------------------------------------------------------------- drawing

func _draw() -> void:
	if GraphicsMode.is_modern():
		TitleMenu.draw_wall(self, area)
	else:
		draw_rect(area, Color.BLACK, true)
		draw_texture_rect(DosAssets.get_screen("f1f2"), Rect2(0, 0, W, H), false, Color(0.22, 0.22, 0.22))
	for box: Rect2 in [PAGE, LEAVE]:
		draw_rect(box, BACK, true)
		draw_rect(box, EDGE, false, 1.5)
	var label := "Back" if Loc.is_english() else "Zurück"
	Lettering.draw_text(self, label, LEAVE.position + Vector2((LEAVE.size.x - Lettering.width(label) * 1.75) / 2.0, 9), Lettering.BLUE, 1.75)
	draw_rect(_bar(), BAR, true)


func _draw_page() -> void:
	for row: Dictionary in _rows:
		var at: Vector2 = row["at"] - Vector2(0, _scroll)
		var line_height: float = Lettering.LINE_H * row["scale"] * LINE_SPACING
		if at.y < -line_height or at.y > VIEW.size.y:
			continue
		Lettering.draw_text(_page, row["text"], at, row["ink"], row["scale"])
		if not row["link"].is_empty():
			var under: float = at.y + Lettering.LINE_H * row["scale"]
			_page.draw_line(Vector2(at.x, under), Vector2(at.x + Lettering.width(row["text"]) * row["scale"], under), EDGE, 1.0)


## The handle of the bar: as high in its track as the window is in the page.
func _bar() -> Rect2:
	var track := PAGE.size.y - 12.0
	var high := track * VIEW.size.y / _height
	return Rect2(PAGE.end.x - BAR_WIDTH - 6.0, PAGE.position.y + 6.0 + (track - high) * _scroll / _last_scroll(), BAR_WIDTH, high)


# --------------------------------------------------------------------- moving

func _last_scroll() -> float:
	return maxf(1.0, _height - VIEW.size.y)


func _move_to(scroll: float) -> void:
	_scroll = clampf(scroll, 0.0, _last_scroll())
	queue_redraw()
	_page.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_drag(motion)
		return
	var button := event as InputEventMouseButton
	if button == null:
		return
	accept_event()
	match button.button_index:
		MOUSE_BUTTON_WHEEL_DOWN when button.pressed:
			_move_to(_scroll + WHEEL_STEP * _factor(button))
		MOUSE_BUTTON_WHEEL_UP when button.pressed:
			_move_to(_scroll - WHEEL_STEP * _factor(button))
		MOUSE_BUTTON_RIGHT when button.pressed:
			close()
		MOUSE_BUTTON_LEFT when button.pressed:
			_way = 0.0
			_held = "bar" if button.position.x > _bar().position.x - 6.0 and PAGE.has_point(button.position) else "page"
		MOUSE_BUTTON_LEFT:
			var is_click := not _held.is_empty() and _way < STILL
			_held = ""
			if is_click:
				_click(button.position)


## Finer steps of a touch pad; a wheel without them gives 0.
static func _factor(button: InputEventMouseButton) -> float:
	return button.factor if button.factor > 0.0 else 1.0


func _drag(motion: InputEventMouseMotion) -> void:
	mouse_default_cursor_shape = CURSOR_ARROW if _link_at(motion.position).is_empty() and not LEAVE.has_point(motion.position) else CURSOR_POINTING_HAND
	if _held.is_empty():
		return
	_way += absf(motion.relative.y)
	if _held == "page":
		_move_to(_scroll - motion.relative.y)
	else:
		_move_to(_scroll + motion.relative.y * _last_scroll() / (PAGE.size.y - 12.0 - _bar().size.y))


func _click(at: Vector2) -> void:
	var link := _link_at(at)
	if LEAVE.has_point(at):
		close()
	elif not link.is_empty():
		OS.shell_open(link)


func _link_at(at: Vector2) -> String:
	if not VIEW.has_point(at):
		return ""
	var inside := at - VIEW.position + Vector2(0, _scroll)
	for row: Dictionary in _rows:
		if not row["link"].is_empty() and Rect2(row["at"], Vector2(Lettering.width(row["text"]), Lettering.LINE_H * LINE_SPACING) * row["scale"]).has_point(inside):
			return row["link"]
	return ""


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not visible or key == null or not key.pressed:
		return
	get_viewport().set_input_as_handled()
	match key.keycode:
		KEY_DOWN:
			_move_to(_scroll + WHEEL_STEP)
		KEY_UP:
			_move_to(_scroll - WHEEL_STEP)
		KEY_PAGEDOWN, KEY_SPACE:
			_move_to(_scroll + VIEW.size.y * 0.85)
		KEY_PAGEUP:
			_move_to(_scroll - VIEW.size.y * 0.85)
		KEY_HOME:
			_move_to(0.0)
		KEY_END:
			_move_to(_last_scroll())
		KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_BACKSPACE:
			if not key.echo:
				close()
