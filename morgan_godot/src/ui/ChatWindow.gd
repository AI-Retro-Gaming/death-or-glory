## Talking to the language model that plays (Chat.gd), and reading what it has learned (Memory.gd): a panel at the right edge
## that stays open while the battle goes on. Without a model that plays it only shows what is remembered.
class_name ChatWindow
extends PanelContainer

## The person has something to say.
signal said(text: String)
## There is an answer that has not been seen, or it has been seen now.
signal news_changed

const Chat := preload("res://src/model/Chat.gd")
const Memory := preload("res://src/model/Memory.gd")
const PlateTheme := preload("res://src/ui/PlateTheme.gd")
const PLACE := Rect2(556, 44, 392, 570)
const MARGIN := 12.0
const LETTERS := 18
const PERSON_INK := Color("f4d087")

## Whether the model has said something while the panel was closed.
var has_news := false
var _chat: Chat
var _memory: Memory
## Whether there is somebody to talk to, and whether he is thinking.
var _talks := false
var _thinks := false
var _shows_memory := false
var _tabs := {}
var _talk := RichTextLabel.new()
var _lessons := ScrollContainer.new()
var _list := VBoxContainer.new()
var _state := Label.new()
var _line := HBoxContainer.new()
var _entry := LineEdit.new()
var _send := Button.new()
var _forget_all := Button.new()


func _init(chat: Chat, memory: Memory) -> void:
	_chat = chat
	_memory = memory


func _ready() -> void:
	visible = false
	position = PLACE.position
	size = PLACE.size
	theme = PlateTheme.with_letters(LETTERS)
	var back := PlateTheme.plate(Color(PlateTheme.BACK, 0.92), PlateTheme.EDGE)
	back.set_content_margin_all(MARGIN)
	add_theme_stylebox_override("panel", back)
	_fill()
	_chat.changed.connect(_on_talked)
	_memory.changed.connect(_show)


func is_open() -> bool:
	return visible


func open(shows_memory := false) -> void:
	_shows_memory = shows_memory or not _talks
	visible = true
	_set_news(false)
	_show()
	if not _shows_memory:
		_entry.grab_focus.call_deferred()


func close() -> void:
	visible = false


func toggle() -> void:
	if visible:
		close()
	else:
		open()


## `info`: see WatchMode.info(). The talk is over when nobody plays any more who could be talked to.
func show_info(info: Dictionary) -> void:
	if _talks == bool(info["talks"]) and _thinks == bool(info["thinks"]):
		return
	if _talks and not info["talks"]:
		close()
		_set_news(false)
	_talks = info["talks"]
	_thinks = info["thinks"]
	_show()


# ------------------------------------------------------------------ the parts

func _fill() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	var head := HBoxContainer.new()
	for tab: String in ["talk", "memory"]:
		_tabs[tab] = _button(func() -> void: open(tab == "memory"))
		_tabs[tab].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(_tabs[tab])
	var end := _button(close)
	end.text = "×"
	head.add_child(end)
	box.add_child(head)
	_talk.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_talk.scroll_following = true
	_talk.focus_mode = Control.FOCUS_NONE
	box.add_child(_talk)
	_lessons.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lessons.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lessons.add_child(_list)
	box.add_child(_lessons)
	_state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_state.add_theme_color_override("font_color", PlateTheme.SOFT_INK)
	box.add_child(_state)
	_entry.max_length = Chat.LONGEST
	_entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entry.context_menu_enabled = not OS.has_feature("web")
	_entry.keep_editing_on_text_submit = true
	_entry.text_submitted.connect(func(_text: String) -> void: _say())
	_line.add_child(_entry)
	_send.pressed.connect(_say)
	_line.add_child(_send)
	box.add_child(_line)
	_forget_all.pressed.connect(_memory.forget_all)
	box.add_child(_forget_all)


func _button(act: Callable) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(act)
	return button


# --------------------------------------------------------------- what is shown

func _show() -> void:
	if not visible:
		return
	var en := Loc.is_english()
	_tabs["talk"].text = "Talk" if en else "Gespräch"
	_tabs["talk"].disabled = not _talks
	_tabs["memory"].text = "%s (%d)" % ["Memory" if en else "Gedächtnis", _memory.lessons.size()]
	for tab: String in _tabs:
		_tabs[tab].modulate.a = 1.0 if (tab == "memory") == _shows_memory else 0.55
	_talk.visible = not _shows_memory
	_line.visible = not _shows_memory
	_lessons.visible = _shows_memory
	_forget_all.visible = _shows_memory and not _memory.lessons.is_empty()
	_forget_all.text = "Forget everything" if en else "Alles vergessen"
	_send.text = "Send" if en else "Senden"
	_entry.placeholder_text = "What do you want to say?" if en else "Was wollt Ihr sagen?"
	_state.text = _state_text(en)
	_state.visible = not _state.text.is_empty()
	if _shows_memory:
		_show_lessons(en)
	else:
		_show_talk(en)


func _state_text(en: bool) -> String:
	if _shows_memory:
		return "What the language model has learned for later games. × deletes a lesson." if en else "Was das Sprachmodell für spätere Spiele gelernt hat. × löscht eine Lehre."
	if _thinks:
		return "The language model is thinking..." if en else "Das Sprachmodell überlegt..."
	if _chat.has_news():
		return "It will hear that as soon as it is asked again." if en else "Es erfährt das, sobald es wieder gefragt wird."
	return "" if not _chat.lines.is_empty() else "Here you can ask it something or tell it what you want." if en else "Hier könnt Ihr es etwas fragen oder ihm sagen, was Ihr wollt."


func _show_talk(en: bool) -> void:
	_talk.clear()
	for line: Dictionary in _chat.lines:
		match line["kind"]:
			Chat.Kind.PLAN:
				_write("%s: %s" % [line["when"], line["text"]], PlateTheme.SOFT_INK, LETTERS - 3)
			Chat.Kind.REPLY:
				_write(line["text"], PlateTheme.INK, LETTERS)
			_:
				_write("%s: %s" % ["You" if en else "Ihr", line["text"]], PERSON_INK, LETTERS)


func _write(text: String, ink: Color, letters: int) -> void:
	_talk.push_color(ink)
	_talk.push_font_size(letters)
	_talk.add_text(text)
	_talk.pop()
	_talk.pop()
	_talk.newline()


func _show_lessons(en: bool) -> void:
	for row: Node in _list.get_children():
		_list.remove_child(row)
		row.queue_free()
	for lesson: Dictionary in _memory.lessons:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = "%s: %s" % [place_of(lesson, en), lesson["text"]]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var forget := _button(_memory.forget.bind(lesson["number"]))
		forget.text = "×"
		forget.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(forget)
		_list.add_child(row)


## Where a lesson holds.
static func place_of(lesson: Dictionary, en: bool) -> String:
	return "Mission %d" % lesson["mission"] if lesson["mission"] > 0 else "Always" if en else "Immer"


# ---------------------------------------------------------------- what happens

func _say() -> void:
	if not _entry.text.strip_edges().is_empty():
		said.emit(_entry.text)
	_entry.clear()


func _on_talked() -> void:
	if not visible and not _chat.lines.is_empty() and _chat.lines[-1]["kind"] == Chat.Kind.REPLY:
		_set_news(true)
	_show()


func _set_news(on: bool) -> void:
	if on != has_news:
		has_news = on
		news_changed.emit()


## Escape closes the panel before the game takes the key.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if visible and key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()
