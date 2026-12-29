## The window behind "Sprachmodell" / "Your model" on the title screen: which service plays, with whose key
## and which model, and how often it may ask for advice (ModelSettings.gd). It is made of common input fields, so that
## copying, pasting and keyboards on the screen work as everywhere.
class_name ModelWindow
extends Control

signal closed
## Everything is there: the model shall play.
signal play_requested
## What the model has learned is to be shown (ChatWindow.gd).
signal memory_requested

const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const ModelService := preload("res://src/model/ModelService.gd")
const ModelSettings := preload("res://src/model/ModelSettings.gd")
const PlanAccount := preload("res://src/model/PlanAccount.gd")
const PlateTheme := preload("res://src/ui/PlateTheme.gd")
const TitleMenu := preload("res://src/ui/TitleMenu.gd")
const WebPaste := preload("res://src/ui/WebPaste.gd")
const W := 960.0
const H := 720.0
const PAGE := Rect2(110, 14, 740, 692)
const MARGIN := 34
const LETTERS := 21
const LABEL_WIDTH := 190
const LACKS := {
	"address": ["Die Adresse muss mit https:// beginnen.", "The address has to begin with https://."],
	"unsafe": ["Ohne https:// geht das nur auf diesem Rechner oder im eigenen Netz.", "Without https:// that only works on this computer or in your own network."],
	"key": ["Der Schlüssel (API key) des Dienstes fehlt.", "The key of the service (API key) is missing."],
	"model": ["Der Name des Modells fehlt.", "The name of the model is missing."],
	"page": ["Eine Webseite darf den Tarif nicht nutzen, nur ein Spiel, das auf dem eigenen Rechner läuft.", "A web page may not use the plan, only a game that runs on your own computer."],
	"server": ["Dafür muss das Hilfsprogramm des Spiels laufen: python tools/play_server.py", "For this the game's helper has to be running: python tools/play_server.py"],
	"account": ["Bitte zuerst mit ChatGPT anmelden.", "Please sign in with ChatGPT first."],
}

## The services whose names are words.
const UNNAMED := {
	ModelSettings.PLAN: ["ChatGPT-Tarif (Plus, Pro)", "ChatGPT plan (Plus, Pro)"],
	ModelSettings.OWN: ["Ein anderer (Adresse)", "Another one (address)"],
}

## What is seen of the window (ScreenArea.gd).
var area := Rect2(0, 0, W, H):
	set(value):
		area = value
		queue_redraw()

var settings: ModelSettings
## Asks which models there are; the game itself asks with one of its own.
var _service: ModelService
var _plan := PlanAccount.new()
var _box: VBoxContainer
## The rows for a service with a key, and those for the ChatGPT plan.
var _key_rows: Array = []
var _plan_rows: Array = []
var _account := Label.new()
var _sign_in: Button
var _other_account: Button
var _sign_out: Button
var _manage: Button
var _guide: Button
## What the window is for; it makes room for the names of the models.
var _purpose: Label
var _service_choice := OptionButton.new()
var _address := LineEdit.new()
var _key := LineEdit.new()
var _keeps_key := CheckBox.new()
var _model := LineEdit.new()
var _names := ItemList.new()
var _all_names: Array = []
var _advice := SpinBox.new()
var _message := Label.new()
## The texts that change with the language: [control, German, English].
var _texts: Array = []


func _init(p_settings: ModelSettings) -> void:
	settings = p_settings
	_service = ModelService.new(settings)


func _ready() -> void:
	visible = false
	size = Vector2(W, H)
	theme = PlateTheme.with_letters(LETTERS)
	add_child(_service)
	add_child(_plan)
	_plan.changed.connect(_show_account)
	if OS.has_feature("web"):
		add_child(WebPaste.new())
		for field: LineEdit in [_address, _key, _model]:
			field.context_menu_enabled = false
	_box = VBoxContainer.new()
	_box.position = PAGE.position + Vector2(MARGIN, 24)
	_box.size = PAGE.size - Vector2(MARGIN * 2, 44)
	_box.add_theme_constant_override("separation", 7)
	add_child(_box)
	_fill()


func is_open() -> bool:
	return visible


func open() -> void:
	visible = true
	for text: Array in _texts:
		text[0].text = text[2 if Loc.is_english() else 1]
	_show_settings()
	_say("")
	_key.grab_focus.call_deferred()


func hide_now() -> void:
	visible = false
	_service.cancel()
	_plan.is_watched = false


func close() -> void:
	hide_now()
	closed.emit()


# ------------------------------------------------------------------ the parts

func _fill() -> void:
	var title := _text("Ein eigenes Sprachmodell spielt", "Your own language model plays")
	title.add_theme_font_size_override("font_size", 34)
	_purpose = _text("Das Spiel fragt ein Modell über den ChatGPT-Tarif, einen Dienst mit Schlüssel oder ein Programm auf dem eigenen Rechner. Es bekommt in jeder Runde die Lage als Text und gibt die Befehle; man sieht zu. Dienste mit Schlüssel berechnen ihre Antworten.",
		"The game asks a model through your ChatGPT plan, a service with a key, or a program on your own computer. In each round it gets the situation as text and gives the orders; you watch. Services with a key charge for their answers.")
	for service: String in ModelSettings.SERVICES:
		_service_choice.add_item(ModelSettings.SERVICES[service]["name"])
	_service_choice.item_selected.connect(_on_service_chosen)
	_row("Dienst", "Service", _service_choice)
	_fill_plan()
	_key_rows.append(_row("Adresse", "Address", _address))
	_address.text_changed.connect(func(text: String) -> void: settings.address = text.strip_edges())
	_key.secret = true
	_key.text_changed.connect(func(text: String) -> void: settings.key = text.strip_edges())
	_key_rows.append(_row("Schlüssel", "Key", _key))
	_keeps_key.toggled.connect(func(on: bool) -> void: settings.keeps_key = on)
	_texts.append([_keeps_key, "Schlüssel auf diesem Gerät merken", "Remember the key on this device"])
	_key_rows.append(_row("", "", _keeps_key))
	var models := HBoxContainer.new()
	_model.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_model.text_changed.connect(_on_model_written)
	models.add_child(_model)
	models.add_child(_button("Auflisten", "List", _ask_for_models))
	_row("Modell", "Model", models)
	_names.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_names.item_selected.connect(func(index: int) -> void: _choose_model(_names.get_item_text(index)))
	_box.add_child(_names)
	_advice.max_value = ModelSettings.MOST_ADVICE
	_advice.value_changed.connect(func(value: float) -> void: settings.advice = int(value))
	_row("Ratschläge", "Advice", _advice)
	_text("So oft darf es in einer Mission den Computerspieler fragen, was er tun würde.", "So often in a mission it may ask the computer player what that would do.")
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_child(_message)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	buttons.add_child(_button("Spielen lassen", "Let it play", _play))
	buttons.add_child(_button("Gedächtnis", "Memory", memory_requested.emit))
	buttons.add_child(_button("Zurück", "Back", close))
	_box.add_child(buttons)


## Signing in and out with ChatGPT, and the way to the player's limits there.
func _fill_plan() -> void:
	_plan_rows.append(_text("Das Modell antwortet mit der Nutzung, die im ChatGPT-Tarif (Plus oder Pro) enthalten ist, ohne Schlüssel. Angemeldet wird auf der Seite von OpenAI.",
		"The model answers with the usage included in your ChatGPT plan (Plus or Pro), without a key. You sign in on OpenAI's page."))
	_account.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_plan_rows.append(_row("Konto", "Account", _account))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	_sign_in = _button("Weiter mit ChatGPT", "Continue with ChatGPT", _plan.sign_in.bind(false))
	for state: String in ["normal", "hover", "pressed"]:
		_sign_in.add_theme_stylebox_override(state, PlateTheme.dark_button(state == "hover"))
	_other_account = _button("Anderes Konto", "Another account", _plan.sign_in.bind(true))
	_sign_out = _button("Abmelden", "Sign out", _plan.sign_out)
	_manage = _button("Nutzung verwalten", "Manage usage", OS.shell_open.bind(PlanAccount.USAGE))
	_guide = _button("So geht es", "How to do that", OS.shell_open.bind(PlanAccount.GUIDE))
	for button: Button in [_sign_in, _other_account, _sign_out, _manage, _guide]:
		buttons.add_child(button)
	_plan_rows.append(buttons)
	_box.add_child(buttons)


func _text(german: String, english: String) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_texts.append([label, german, english])
	_box.add_child(label)
	return label


func _row(german: String, english: String, field: Control) -> Control:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.custom_minimum_size.x = LABEL_WIDTH
	_texts.append([label, german, english])
	row.add_child(label)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(field)
	_box.add_child(row)
	return row


func _button(german: String, english: String, act: Callable) -> Button:
	var button := Button.new()
	_texts.append([button, german, english])
	button.pressed.connect(act)
	return button


# ---------------------------------------------------------------- what happens

func _show_settings() -> void:
	var services := ModelSettings.SERVICES.keys()
	for service: String in UNNAMED:
		_service_choice.set_item_text(services.find(service), UNNAMED[service][1 if Loc.is_english() else 0])
	_service_choice.select(services.find(settings.service))
	_address.text = settings.address
	_key.text = settings.key
	_keeps_key.button_pressed = settings.keeps_key
	_model.text = settings.model
	_advice.value = settings.advice
	var is_plan := settings.service == ModelSettings.PLAN
	for row: Control in _key_rows:
		row.visible = not is_plan
	for row: Control in _plan_rows:
		row.visible = is_plan
	_plan.is_watched = is_plan
	_show_account()
	_show_names([])


func _show_account() -> void:
	var name := str(_plan.state.get("account", ""))
	var is_in := _plan.is_signed_in()
	if not _plan.is_there:
		_account.text = LACKS[_missing()][1 if Loc.is_english() else 0]
	elif is_in:
		_account.text = ("Using ChatGPT plan · %s" if Loc.is_english() else "Nutzt den ChatGPT-Tarif · %s") % name
	else:
		_account.text = "not signed in" if Loc.is_english() else "nicht angemeldet"
	_sign_in.visible = _plan.is_there and not is_in
	_other_account.visible = _sign_in.visible and _plan.state.get("known", false)
	_sign_out.visible = is_in
	_manage.visible = _plan.is_there
	_guide.visible = not _plan.is_there
	if is_in and visible and _all_names.is_empty() and settings.service == ModelSettings.PLAN and not _service.is_busy():
		_ask_for_models()


## What is missing for a service, or for the plan.
func _lack(of_settings: String) -> String:
	if settings.service != ModelSettings.PLAN or _plan.is_signed_in():
		return of_settings
	return "account" if _plan.is_there else _missing()


## Why there is nobody to sign in with: a page on the internet cannot do that, one on this computer lacks its server.
func _missing() -> String:
	return "page" if PlanAccount.home().is_empty() else "server"


func _on_service_chosen(index: int) -> void:
	settings.choose(ModelSettings.SERVICES.keys()[index])
	_service.cancel()
	_show_settings()
	_say("")


func _ask_for_models() -> void:
	var lack := _lack(settings.reach_lack())
	if not lack.is_empty():
		_complain(lack)
		return
	_say("Frage nach den Modellen…", "Asking for the models…")
	_service.ask_models()


func _process(_delta: float) -> void:
	var answer := _service.take()
	if answer.has("models"):
		_show_names(answer["models"])
		_say("%d Modelle" % _all_names.size(), "%d models" % _all_names.size())
	elif answer.has("error"):
		_say(answer["error"], answer["error"], true)


func _show_names(names: Array) -> void:
	_all_names = names
	_filter_names("")


func _on_model_written(text: String) -> void:
	settings.model = text.strip_edges()
	_filter_names(settings.model)


## Lists the names with `part` in them; without any the list is gone.
func _filter_names(part: String) -> void:
	_names.clear()
	for name: String in _all_names:
		if part.is_empty() or part.to_lower() in name.to_lower():
			_names.add_item(name)
	_names.visible = _names.item_count > 0
	_purpose.visible = not _names.visible and settings.service != ModelSettings.PLAN


func _choose_model(name: String) -> void:
	settings.model = name
	_model.text = name
	_show_names([])


func _play() -> void:
	var lack := _lack(settings.lack())
	if not lack.is_empty():
		_complain(lack)
		return
	hide_now()
	play_requested.emit()


func _complain(lack: String) -> void:
	_say(LACKS[lack][0], LACKS[lack][1], true)


func _say(german: String, english := "", is_alarm := false) -> void:
	_message.text = english if Loc.is_english() else german
	_message.add_theme_color_override("font_color", PlateTheme.ALARM if is_alarm else PlateTheme.SOFT_INK)


func _draw() -> void:
	if GraphicsMode.is_modern():
		TitleMenu.draw_wall(self, area)
	else:
		draw_rect(area, Color.BLACK, true)
	draw_rect(PAGE, PlateTheme.BACK, true)
	draw_rect(PAGE, PlateTheme.EDGE, false, 1.5)


## Escape leads back at once, also while something is being written.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if visible and key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()


## No other key gets through to the title screen.
func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey:
		get_viewport().set_input_as_handled()
