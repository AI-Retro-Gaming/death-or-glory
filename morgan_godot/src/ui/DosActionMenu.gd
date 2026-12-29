## The small parchment windows over the map (RALI.DAT -> menu_scroll.png, 210x97) in the positions of
## MOD 06: the order menu of a leader with its second page and the tactics, the order menu of a unit,
## questions with a few answers, and the round banners.
class_name DosActionMenu
extends Control

signal action_chosen(action: String, payload: Dictionary)
signal cancelled()
signal banner_dismissed()

const PX := Lettering.PX
## Original pixels: the scroll, its title and the first line of text below.
const SCROLL := Rect2(55, 40, 210, 97)
const ROW_H := 10.0
## Every page opens a bit further right and down than the one before.
const CASCADE := 15.0
## So many answers fit below the original first line of a question; more of them start higher up.
const CHOICE_ROWS := 5
## The highest first line, below the title, and so many lines fit from there; for more the scroll gets longer at the seam.
const TOP := 20.0
const MOST_ROWS := 7
const SEAM := 60.0
const MARGIN := 3.0

var _entity_id := -1
var _is_leader := false
var _can_move := false
var _can_attack := false
var _can_spell := false
var _can_rest := false
var _tactic := 0
var _page := ""          # MAIN | MORE | TACTIC | CHOICE | BANNER
var _title := ""         # of a CHOICE
var _banner_text := ""
var _items: Array = []   # [{label, action, enabled[, payload, icon]}]
var _hover := 0


func _ready() -> void:
	visible = false
	size = Vector2(960, 576)  # the map viewport
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func is_open() -> bool:
	return visible


func is_banner() -> bool:
	return visible and _page == "BANNER"


## What is open, for the 3D view: a banner, or a question whose answers choose() takes; {} for the order menus.
func info() -> Dictionary:
	match _page if visible else "":
		"BANNER":
			return {"kind": "banner", "text": _banner_text}
		"CHOICE":
			return {"kind": "choice", "title": _title, "answers": _items.map(func(it: Dictionary) -> String: return it["label"])}
	return {}


## Gives an answer of the question.
func choose(idx: int) -> void:
	if visible and _page == "CHOICE" and idx >= 0 and idx < _items.size():
		_activate(idx)


func close() -> void:
	visible = false
	_items.clear()


func open_banner(text: String) -> void:
	_banner_text = text
	_open_page("BANNER", [])


## A question: `actions` holds the action of each label, "" for an answer that only closes the window.
## ESC gives the last answer.
func open_choice(title: String, labels: Array, actions: Array) -> void:
	_title = title
	var items: Array = []
	for i in range(labels.size()):
		items.append(_item(str(labels[i]), str(actions[i])))
	_open_page("CHOICE", items)


func open_for_entity(eid: int, is_leader: bool, can_move: bool, can_attack: bool, can_spell: bool, can_rest: bool, tactic: int) -> void:
	_entity_id = eid
	_is_leader = is_leader
	_can_move = can_move
	_can_attack = can_attack
	_can_spell = can_spell
	_can_rest = can_rest
	_tactic = clampi(tactic, 0, 2)
	_open_main()


func _item(label: String, action: String, enabled: bool = true) -> Dictionary:
	return {"label": label, "action": action, "enabled": enabled}


func _open_page(page: String, items: Array, hover: int = 0) -> void:
	_page = page
	_items = items
	_hover = hover
	visible = true
	queue_redraw()


func _open_main() -> void:
	var en := Loc.is_english()
	if _is_leader:
		_open_page("MAIN", [
			_item("Move" if en else "Bewegen", "move", _can_move),
			_item("Fight" if en else "Kämpfen", "attack", _can_attack),
			_item("Cast Spell" if en else "Zaubern", "spells", _can_spell),
			_item("Rest" if en else "Ausruhen", "rest", _can_rest),
			_item("More Functions" if en else "Weitere Funktionen", "open_more"),
			_item("End Turn" if en else "Runde beenden", "end_turn"),
			_item("Back" if en else "Zurück", ""),
		])
	else:
		_open_page("MAIN", [
			_item("Move Unit" if en else "Einheit bewegen", "move", _can_move),
			_item("Fight" if en else "Kämpfen", "attack", _can_attack),
			_item("Suspend" if en else "Aussetzen", "suspend", _can_move),
			_item("Back" if en else "Zurück", ""),
		])


func _open_more() -> void:
	var en := Loc.is_english()
	_open_page("MORE", [
		_item("Level Map" if en else "Levelkarte", "lmap"),
		_item("Load / Save" if en else "Laden/Speichern", "save_extras"),
		_item("Rest All Units" if en else "Einheiten ausruhen", "rest_all", _can_rest),
		_item("Tactic" if en else "Taktik", "open_tactic"),
		_item("Information", "info"),
		_item("Command Radius" if en else "Befehlsbereich", "cmd_radius"),
		_item("Back" if en else "Zurück", "open_main"),
	])


func _open_tactics() -> void:
	var items: Array = []
	for t in range(3):
		var it := _item(Loc.tactic_name(t), "set_tactic")
		it["payload"] = {"tactic": t}
		it["icon"] = 11 + t
		items.append(it)
	_open_page("TACTIC", items, _tactic)


# -------------------------------------------------------------------- drawing

func _depth() -> int:
	return {"MORE": 1, "TACTIC": 2}.get(_page, 0)


func _origin(depth: int) -> Vector2:
	return SCROLL.position + Vector2(CASCADE, CASCADE) * depth


## Top left of a line of the open page, in original pixels.
func _row_pos(idx: int) -> Vector2:
	var first := TOP
	if _page in ["TACTIC", "CHOICE"]:
		first = maxf(TOP, 40.0 - (ROW_H + 4.0) * maxi(0, _items.size() - CHOICE_ROWS))
	elif not _is_leader:
		first = 35.0
	return _origin(_depth()) + Vector2(30.0, first + ROW_H * idx)


func _item_rect(idx: int) -> Rect2:
	return Rect2((_row_pos(idx) - Vector2(16, 0)) * PX, Vector2(170, ROW_H) * PX)


func _draw_scroll(depth: int, title: String) -> void:
	var o := _origin(depth)
	if _page == "CHOICE" and _items.size() > MOST_ROWS:
		var more := ROW_H * (_items.size() - MOST_ROWS) + MARGIN
		_draw_strip(o, 0.0, SEAM, 0.0)
		_draw_strip(o, SEAM - more, more, SEAM)
		_draw_strip(o, SEAM, SCROLL.size.y - SEAM, SEAM + more)
	else:
		draw_texture_rect(DosAssets.get_ui("menu_scroll"), Rect2(o * PX, SCROLL.size * PX), false)
	Lettering.put(self, title, o.x + 48, o.y + 4, Lettering.RED)


## The lines `from` and `height` more of the scroll, drawn `at` so many below its top.
func _draw_strip(origin: Vector2, from: float, height: float, at: float) -> void:
	var scroll: Texture2D = DosAssets.get_ui("menu_scroll")
	var fine := scroll.get_height() / SCROLL.size.y
	draw_texture_rect_region(scroll, Rect2((origin + Vector2(0, at)) * PX, Vector2(SCROLL.size.x, height) * PX),
		Rect2(0, from * fine, scroll.get_width(), height * fine))


func _draw() -> void:
	var en := Loc.is_english()
	match _page:
		"BANNER":
			_draw_scroll(0, "Death or Glory")
			Lettering.put(self, _banner_text, 85, 90, Lettering.RED)
			return
		"CHOICE":
			_draw_scroll(0, _title)
		_:
			_draw_scroll(0, "DEATH or GLORY" if _is_leader else ("COMMANDS" if en else "BEFEHLE"))
			if _depth() >= 1:
				_draw_scroll(1, "DEATH or GLORY")
			if _depth() == 2:
				_draw_scroll(2, "TACTICS" if en else "TAKTIKEN")
	for i in range(_items.size()):
		var p := _row_pos(i)
		if i == _hover:
			draw_texture_rect(DosAssets.get_ui("menu_bullet"), Rect2((p - Vector2(14, 0)) * PX, Vector2(9, 9) * PX), false)
		if _items[i].has("icon"):
			draw_texture_rect_region(DosAssets.get_ui("lisymb"), Rect2((p + Vector2(0, 1)) * PX, Vector2(6, 6) * PX), Rect2(int(_items[i]["icon"]) * 6, 12, 6, 6))
			p.x += 10
		Lettering.put(self, str(_items[i]["label"]), p.x, p.y, Lettering.RED)


# ---------------------------------------------------------------------- input

func _activate(idx: int) -> void:
	var it: Dictionary = _items[idx]
	if not bool(it["enabled"]):
		return
	match str(it["action"]):
		"open_main":
			_open_main()
		"open_more":
			_open_more()
		"open_tactic":
			_open_tactics()
		"":
			close()
			cancelled.emit()
		var act:
			var payload: Dictionary = (it.get("payload", {}) as Dictionary).duplicate()
			payload["entity_id"] = _entity_id
			close()
			action_chosen.emit(act, payload)


## ESC or the right mouse button.
func _back() -> void:
	match _page:
		"BANNER":
			_dismiss_banner()
		"MORE":
			_open_main()
		"TACTIC":
			_open_more()
		_:
			_activate(_items.size() - 1)


func _dismiss_banner() -> void:
	close()
	banner_dismissed.emit()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		for i in range(_items.size()):
			if i != _hover and _item_rect(i).has_point(event.position):
				_hover = i
				queue_redraw()
		return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	accept_event()
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		_back()
	elif mb.button_index == MOUSE_BUTTON_LEFT:
		if _page == "BANNER":
			_dismiss_banner()
			return
		for i in range(_items.size()):
			if _item_rect(i).has_point(mb.position):
				_activate(i)
				return


func _unhandled_input(event: InputEvent) -> void:
	var kb := event as InputEventKey
	if not visible or kb == null or not kb.pressed:
		return
	get_viewport().set_input_as_handled()
	if kb.echo:
		return
	match kb.keycode:
		KEY_ESCAPE:
			_back()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if _page == "BANNER":
				_dismiss_banner()
			else:
				_activate(_hover)
		KEY_UP, KEY_DOWN:
			if not _items.is_empty():
				_hover = posmod(_hover + (1 if kb.keycode == KEY_DOWN else -1), _items.size())
				queue_redraw()
