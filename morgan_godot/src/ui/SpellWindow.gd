## Spell window of a leader (RAB.RLC, MOD 08): the spells the leader knows, the strength (left/right)
## and what it costs. A spell that costs more than the leader's MP cannot be chosen.
class_name SpellWindow
extends Control

signal spell_chosen(caster_id: int, spell_id: int, st: int)
signal cancelled()

const PX := Lettering.PX
## Original pixels.
const LIST := Vector2(150, 30)
const BACK_Y := 160.0
const VALUES := Vector2(40, 130)

var _caster_id := -1
var _portrait := ""
var _mp := 0
var _rows: Array = []   # [{spell_id, name, max_st, mp_cost[3]}]
var _focus := 0         # _rows.size() = back
var _sts: Array = []    # chosen strength per row, at first the highest


func _ready() -> void:
	visible = false
	size = Vector2(960, 720)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func is_open() -> bool:
	return visible


func close() -> void:
	visible = false


## Shown state, for the agent API.
func info() -> Dictionary:
	if not visible:
		return {}
	return {"caster_id": _caster_id, "mp": _mp, "spells": _rows, "focus": _focus, "st": _strength()}


func open_for(caster_id: int, portrait: String, mp: int, rows: Array) -> void:
	_caster_id = caster_id
	_portrait = portrait
	_mp = mp
	_rows = rows
	_sts = rows.map(func(row: Dictionary) -> int: return int(row["max_st"]))
	visible = true
	_set_focus(0)


func _set_focus(idx: int) -> void:
	_focus = posmod(idx, _rows.size() + 1)
	queue_redraw()


func _strength() -> int:
	return int(_sts[_focus]) if _focus < _rows.size() else 0


func _cost() -> int:
	return int(_rows[_focus]["mp_cost"][_strength() - 1])


func _change_strength(step: int) -> void:
	if _focus < _rows.size():
		_sts[_focus] = clampi(_strength() + step, 1, int(_rows[_focus]["max_st"]))
		queue_redraw()


func _choose() -> void:
	if _focus == _rows.size():
		_cancel()
	elif _cost() <= _mp:
		close()
		spell_chosen.emit(_caster_id, int(_rows[_focus]["spell_id"]), _strength())


func _cancel() -> void:
	close()
	cancelled.emit()


func _row_y(idx: int) -> float:
	return LIST.y + 10.0 * idx if idx < _rows.size() else BACK_Y


func _draw() -> void:
	var en := Loc.is_english()
	draw_texture_rect(DosAssets.get_screen("rab"), Rect2(Vector2.ZERO, size), false)
	var port := DosAssets.get_portrait(_portrait)
	if port != null:
		draw_texture_rect(port, Rect2(Vector2(32, 31) * PX, Vector2(64, 63) * PX), false)
	for i in range(_rows.size()):
		Lettering.put(self, Loc.spell(str(_rows[i]["name"])), LIST.x, _row_y(i), Lettering.BLUE)
	Lettering.put(self, "Back" if en else "Zurück", LIST.x, BACK_Y, Lettering.BLUE)
	draw_texture_rect(DosAssets.get_ui("menu_bullet"), Rect2(Vector2(LIST.x - 14, _row_y(_focus)) * PX, Vector2(9, 9) * PX), false)
	Lettering.put(self, "MP   %d" % _mp, VALUES.x, VALUES.y, Lettering.BLUE)
	if _focus < _rows.size():
		Lettering.put(self, "%s   %d" % ["Cost" if en else "VB", _cost()], VALUES.x, VALUES.y + 10, Lettering.BLUE)
		Lettering.put(self, "ST  %s" % "@".repeat(_strength()).lpad(3), VALUES.x, VALUES.y + 20, Lettering.BLUE)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var over := _row_at(event.position)
		if over >= 0 and over != _focus:
			_set_focus(over)
		return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	accept_event()
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if _row_at(mb.position) >= 0:
				_choose()
			elif Rect2((VALUES + Vector2(0, 10)) * PX, Vector2(90, 22) * PX).has_point(mb.position) and _focus < _rows.size():
				# A click on the values steps through the strengths.
				_sts[_focus] = _strength() % int(_rows[_focus]["max_st"]) + 1
				queue_redraw()
		MOUSE_BUTTON_RIGHT:
			_cancel()
		MOUSE_BUTTON_WHEEL_UP:
			_change_strength(1)
		MOUSE_BUTTON_WHEEL_DOWN:
			_change_strength(-1)


func _row_at(pos: Vector2) -> int:
	for i in range(_rows.size() + 1):
		if Rect2(Vector2(LIST.x - 16, _row_y(i)) * PX, Vector2(140, 10) * PX).has_point(pos):
			return i
	return -1


func _unhandled_input(event: InputEvent) -> void:
	var kb := event as InputEventKey
	if not visible or kb == null or not kb.pressed:
		return
	get_viewport().set_input_as_handled()
	if kb.echo:
		return
	match kb.keycode:
		KEY_UP:
			_set_focus(_focus - 1)
		KEY_DOWN:
			_set_focus(_focus + 1)
		KEY_LEFT:
			_change_strength(-1)
		KEY_RIGHT:
			_change_strength(1)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_choose()
		KEY_ESCAPE:
			_cancel()
