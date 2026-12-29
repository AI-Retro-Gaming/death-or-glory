## The window in which the player sets up a language model (ModelWindow.gd), from the title screen to its first question.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")
const ModelPlayer := preload("res://src/model/ModelPlayer.gd")
const ModelProtocol := preload("res://src/model/ModelProtocol.gd")
const ModelService := preload("res://src/model/ModelService.gd")
const ModelSettings := preload("res://src/model/ModelSettings.gd")
const Session := preload("res://src/app/Session.gd")
const WebPaste := preload("res://src/ui/WebPaste.gd")
const SAVE_DIR := "user://test_model_window/"
const KEY := "a-key"
const NAMES := ["big-one", "small-one", "small-two"]

var passed := 0
var failed := 0


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


## Knows some models without asking anybody, and is never done with a question about the battle.
class MadeUpService extends ModelService:
	var asked := 0

	func ask_models() -> void:
		_answer = {"models": NAMES}

	func ask(_rules: String, _texts: Array) -> void:
		asked += 1
		_question = {"url": ""}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	root.add_child(m)
	await process_frame
	m.title.skip_to_menu()
	await _test_opening(m)
	_test_lacks(m)
	await _test_names(m)
	_test_key_file(m)
	await _test_plan(m)
	await _test_playing(m)
	m.queue_free()
	await process_frame
	Array(DirAccess.get_files_at(SAVE_DIR)).map(func(file: String) -> void: DirAccess.remove_absolute(SAVE_DIR + file))
	print("MODEL WINDOW SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	root.push_input(event)


## Writes into a field as the keyboard does.
func _write(field: LineEdit, text: String) -> void:
	field.text = text
	field.text_changed.emit(text)


func _test_opening(m: Node) -> void:
	print("--- From the title screen")
	var window: ModelWindow = m.model_window
	_press(KEY_L)
	await process_frame
	chk(window.is_open() and m.title.is_covered and m.is_window_open(), "L opens it over the title")
	chk(window._key.has_focus(), "the key is what is to be written first")
	chk("OpenAI" == window._service_choice.get_item_text(window._service_choice.selected) and window._address.text == ModelSettings.SERVICES["openai"]["address"], "a service with its address")
	_press(KEY_ESCAPE)
	await process_frame
	chk(not window.is_open() and not m.title.is_covered, "Escape leads back")
	m.title.model_requested.emit()
	Loc.set_mode(Loc.ENGLISH)
	window.open()
	chk(window._purpose.text.begins_with("The game asks"), "in English too")
	Loc.set_mode(Loc.GERMAN)
	window.open()
	chk(window._purpose.text.begins_with("Das Spiel fragt"), "and in German")
	window._say("Wort ".repeat(ModelProtocol.LONGEST_ERROR / 5))
	await process_frame
	await process_frame
	chk(window._message.get_line_count() > 1 and window._box.get_combined_minimum_size().y <= window.PAGE.size.y - 44, "everything has room, a long reason too: %d lines, %d of %d" % [window._message.get_line_count(), window._box.get_combined_minimum_size().y, window.PAGE.size.y - 44])


func _test_lacks(m: Node) -> void:
	print("--- What is missing is said")
	var window: ModelWindow = m.model_window
	window._play()
	chk(window.is_open() and window._message.text == ModelWindow.LACKS["key"][0], "no key")
	_write(window._key, " %s " % KEY)
	chk(window.settings.key == KEY, "the key without blanks")
	window._play()
	chk(window._message.text == ModelWindow.LACKS["model"][0], "no model")
	_write(window._address, "http://a.example/v1")
	window._ask_for_models()
	chk(window._message.text == ModelWindow.LACKS["unsafe"][0], "no key over an open line")
	window._address.select(7, 16)
	WebPaste.insert(window._address, "b.example\n")
	chk(window._address.text == "http://b.example/v1" and window.settings.address == window._address.text, "a pasted text takes the place of what is selected")
	WebPaste.insert(null, "nowhere")
	window._on_service_chosen(ModelSettings.SERVICES.keys().find("mistral"))
	chk(window._key.text.is_empty() and window.settings.key.is_empty() and window._address.text == ModelSettings.SERVICES["mistral"]["address"], "another service gets another key")


func _test_names(m: Node) -> void:
	print("--- The models of the service")
	var window: ModelWindow = m.model_window
	var service := MadeUpService.new(window.settings)
	window._service.queue_free()
	window._service = service
	window.add_child(service)
	_write(window._key, KEY)
	chk(not window._names.visible and window._purpose.visible, "no list before it has been asked for")
	window._ask_for_models()
	await process_frame
	await process_frame
	chk(window._names.item_count == NAMES.size() and window._names.visible and window._message.text == "3 Modelle", "they are listed")
	chk(window._names.size.y > 90 and window._box.get_combined_minimum_size().y <= window._box.size.y, "and have room: %d" % window._names.size.y)
	_write(window._model, "small")
	chk(window._names.item_count == 2, "only those with the letters written so far")
	window._names.item_selected.emit(1)
	chk(window.settings.model == "small-two" and window._model.text == "small-two" and not window._names.visible, "one is chosen")


func _test_key_file(m: Node) -> void:
	print("--- What is kept")
	var window: ModelWindow = m.model_window
	window._advice.value = 5
	window.close()
	var file := FileAccess.get_file_as_string(SAVE_DIR + ModelSettings.FILE)
	chk("small-two" in file and not KEY in file, "the settings without the key")
	window.open()
	window._keeps_key.button_pressed = true
	window.close()
	var again := ModelSettings.new()
	again.read(SAVE_DIR)
	chk(again.key == KEY and again.keeps_key and again.advice == 5 and again.service == "mistral", "with it when the player wants that")
	window.open()
	window._keeps_key.button_pressed = false
	window.close()
	chk(not KEY in FileAccess.get_file_as_string(SAVE_DIR + ModelSettings.FILE), "and not any more")


func _test_plan(m: Node) -> void:
	print("--- The ChatGPT plan")
	var window: ModelWindow = m.model_window
	window.open()
	window._on_service_chosen(ModelSettings.SERVICES.keys().find(ModelSettings.PLAN))
	chk(not window._address.is_visible_in_tree() and not window._key.is_visible_in_tree() and window._account.is_visible_in_tree(), "neither an address nor a key is asked for")
	# The answers of the local server come from here.
	window._plan.set_process(false)
	window._play()
	chk(window._message.text == ModelWindow.LACKS["server"][0] and not window._sign_in.visible and window._guide.visible, "without the local server it is said how to start it")
	_tell_plan(window, {"signed_in": false, "known": false, "account": ""})
	window._play()
	chk(window._message.text == ModelWindow.LACKS["account"][0] and window._sign_in.visible and not window._other_account.visible and not window._sign_out.visible and not window._guide.visible, "nobody is signed in")
	_tell_plan(window, {"signed_in": false, "known": true, "account": "a@example.com"})
	chk(window._sign_in.visible and window._other_account.visible, "who has been here before can take another account")
	chk(window._box.get_combined_minimum_size().x <= window.PAGE.size.x - 2 * window.MARGIN, "the buttons have room")
	_tell_plan(window, {"signed_in": true, "known": true, "account": "a@example.com"})
	chk(window._sign_out.visible and not window._sign_in.visible and "a@example.com" in window._account.text, "whose plan is used")
	await process_frame
	await process_frame
	chk(window._names.item_count == NAMES.size() and window._box.get_combined_minimum_size().y <= window._box.size.y, "its models are listed at once, with room for everything")
	window._play()
	chk(window._message.text == ModelWindow.LACKS["model"][0], "one of them has to be chosen")
	window.close()
	var again := ModelSettings.new()
	again.read(SAVE_DIR)
	chk(again.service == ModelSettings.PLAN and again.lack() == "model", "the choice is kept, and a key is not missing")
	window.open()
	window._on_service_chosen(ModelSettings.SERVICES.keys().find("mistral"))
	chk(window._key.is_visible_in_tree() and not window._account.is_visible_in_tree() and not window._plan.is_watched, "another service has its key again")
	_write(window._key, KEY)
	window._advice.value = 5
	_write(window._model, "small-two")


func _tell_plan(window: ModelWindow, state: Dictionary) -> void:
	window._plan.is_there = true
	window._plan.state = state
	window._plan.changed.emit()


func _test_playing(m: Node) -> void:
	print("--- It plays")
	var window: ModelWindow = m.model_window
	var service := MadeUpService.new(window.settings)
	m.model_service.queue_free()
	m.model_service = service
	m.add_child(service)
	window.open()
	window._play()
	chk(not window.is_open() and m.watch.is_on() and m.watch._player is ModelPlayer, "a new game begins and the model plays it")
	chk(m.watch._player._most_advice == 5, "with so much advice")
	m.watch.set_speed(4.0)
	Engine.time_scale = 40.0
	var end := Time.get_ticks_msec() + 40000
	while service.asked == 0 and Time.get_ticks_msec() < end:
		await process_frame
	Engine.time_scale = 1.0
	chk(service.asked == 1 and m.session.flow_state != Session.FLOW_TITLE, "it is asked")
	m.watch.stop()
	Fixture.start_app(m, 1)
	await Fixture.advance_until(m, func() -> bool: return not m.is_input_locked())
	m.play_input.open_game_menu()
	chk("Sprachmodell spielt" in m.action_menu.info()["answers"], "in the game's menu it can be let go on")
	m.play_input.action_chosen("model", {})
	chk(m.watch._player is ModelPlayer, "and goes on")
	m.watch.stop()
