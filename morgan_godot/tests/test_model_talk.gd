## What a language model has beside the battle (src/model/): it asks what would happen, has sums worked out, keeps what it
## has learned, and talks with the person who watches, through the panel of the game (ChatWindow.gd).
extends SceneTree

const Chat := preload("res://src/model/Chat.gd")
const Fixture := preload("res://tests/fixture.gd")
const Forecast := preload("res://src/model/Forecast.gd")
const Memory := preload("res://src/model/Memory.gd")
const Report := preload("res://src/model/Report.gd")
const Scout := preload("res://src/play/Scout.gd")
const SAVE_DIR := "user://test_model_talk/"
const HASTE := 40.0
const FIGHTS := 300

var passed := 0
var failed := 0


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


## Answers as it has been told, but only when `is_awake`; when nothing is left the round is over.
class MadeUpModel extends RefCounted:
	var replies: Array = []
	var asked: Array = []
	var is_awake := true
	var _is_asked := false

	func ask(_rules: String, texts: Array) -> void:
		asked.append("\n".join(texts))
		_is_asked = true

	func is_busy() -> bool:
		return _is_asked and not is_awake

	func take() -> Dictionary:
		if not _is_asked or not is_awake:
			return {}
		_is_asked = false
		return {"text": replies.pop_front() if not replies.is_empty() else '{"orders": [], "end": true}'}

	func cancel() -> void:
		_is_asked = false


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	_clean()
	_test_sums()
	_test_forecast()
	_test_odds()
	_test_memory()
	_test_chat()
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	root.add_child(m)
	await process_frame
	m.title.skip_to_menu()
	Engine.time_scale = HASTE
	await _test_asking(m)
	await _test_remembering(m)
	await _test_talking(m)
	await _test_talking_while_paused(m)
	await _test_panel(m)
	Engine.time_scale = 1.0
	m.queue_free()
	await process_frame
	_clean()
	print("MODEL TALK SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _clean() -> void:
	Array(DirAccess.get_files_at(SAVE_DIR)).map(func(file: String) -> void: DirAccess.remove_absolute(SAVE_DIR + file))


func _until(so: Callable, seconds: float = 40.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not so.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


# ------------------------------------------------------------------ the odds

func _test_sums() -> void:
	print("--- Sums")
	for of: Array in [["300 / 25 - 4", "8"], ["7/2", "3.5"], ["(9 - 4) * 8 / 3", "13.333"], ["MIN(3, 5) + max(1.5,2)", "5"], ["2 > 1", "true"], ["ceil(28/10)", "3"]]:
		chk(Forecast.sum(of[0]).trim_suffix(".0") == of[1], "%s = %s" % [of[0], Forecast.sum(of[0])])
	for wrong: String in ["", "load(1)", "OS.get_name()", "self", "str(1)", "[1]*9", "\"a\"", "x = 3", "1 +", "(".repeat(300), "1; 2", "instance_from_id(1)"]:
		chk(Forecast.sum(wrong).begins_with("only numbers") or Forecast.sum(wrong) in ["this is no sum", "this cannot be worked out"], "no sum: \"%s\"" % wrong.left(24))


## A battle of the first mission with an enemy four cells before Raven.
func _battle() -> DogEngine:
	var eng := DogEngine.new()
	eng.init_data()
	Fixture.start(eng, 1)
	var raven := eng.state.get_entity(9)
	eng.armies.activate_enemy_slot(0, int(raven["x"]), int(raven["y"]) - 4)
	return eng


func _test_forecast() -> void:
	print("--- What would happen")
	Loc.set_mode(Loc.ENGLISH)
	var eng := _battle()
	var report := Report.new(eng)
	var position := report.position()
	var row := RegEx.create_from_string("(?m)^9 Raven.*can strike 80 -[\\d.]+/-[\\d.]+").search(position)
	chk(row != null, "the position tells it for every fight: " + ("none" if row == null else row.get_string().right(24)))
	chk(RegEx.create_from_string("in reach of \\d+ enemies: likely -[\\d.]+").search(position) != null, "... and what the enemies are likely to take")
	var raven := eng.state.get_entity(9)
	var fight := report.forecast.answer("fight 9 80")
	chk("9 of 9 LE loses" in fight and "80 of" in fight, fight)
	var foe := eng.state.get_entity(80)
	chk("no cell beside 80" in report.forecast.answer("fight 9 80 %d %d" % [foe["x"], int(foe["y"]) + 2]), "nobody strikes from two cells away")
	chk("loses" in report.forecast.answer("fight 80 9"), "the enemy strikes: " + report.forecast.answer("fight 80 9"))
	chk("needs one of your" in report.forecast.answer("fight 80 81") and "needs one of your" in report.forecast.answer("fight 9 9"), "a fight has two sides")
	var danger := report.forecast.answer("danger 9 %d %d" % [foe["x"], int(foe["y"]) + 1])
	chk(": 80, 81" in danger and "no enemy in sight" in report.forecast.answer("danger 9 %d %d" % [raven["x"], raven["y"]]), danger)
	chk("rounds with" in report.forecast.answer("way 9 21 6"), report.forecast.answer("way 9 21 6"))
	chk("must be" in report.forecast.answer("way 9") and "you can ask" in report.forecast.answer("dance 9") and "cell of the map" in report.forecast.answer("way 9 99 99"), "wrong questions are explained")
	chk(report.forecast.answer("calc 2*3").begins_with("calc 2*3: 6"), "a sum")
	var empty := DogEngine.new()
	empty.init_data()
	chk("only in a battle" in Report.new(empty).forecast.answer("fight 9 80"), "before the battle there is nobody to fight")


## What is told of a fight is what comes of many of them.
func _test_odds() -> void:
	print("--- The odds are true")
	var eng := _battle()
	var raven := eng.state.get_entity(9)
	var foe := eng.state.get_entity(80)
	raven["x"] = foe["x"]
	raven["y"] = int(foe["y"]) + 1
	eng.state.set_occ(int(raven["x"]), int(raven["y"]), 9)
	# A fight that can go either way.
	raven["le"] = 4
	raven["ap"] = 1
	foe["le"] = 5
	var report := Report.new(eng)
	report.position()
	var told := RegEx.create_from_string("loses ([\\d.]+)").search_all(report.forecast.answer("fight 9 80")).map(func(found: RegExMatch) -> float: return found.get_string(1).to_float())
	var lost := Vector2.ZERO
	for i in FIGHTS:
		var copy := eng.copy()
		for _n in i:
			copy.state.rand_int(100)
		copy.attack(9, 80)
		lost += Vector2(int(raven["le"]) - int(copy.state.get_entity(9)["le"]), int(foe["le"]) - int(copy.state.get_entity(80)["le"]))
	lost /= FIGHTS
	chk(told.size() == 2 and absf(told[0] - lost.x) < 0.3 and absf(told[1] - lost.y) < 0.3, "told %s, on average of %d fights %.1f and %.1f" % [told, FIGHTS, lost.x, lost.y])


# ------------------------------------------------------------ memory and talk

func _test_memory() -> void:
	print("--- Memory")
	var memory := Memory.new()
	memory.read(SAVE_DIR)
	chk(memory.lessons.is_empty() and memory.learn("Keep the leaders\nback", "original", 0).is_empty() and memory.learn("Ghouls come from the west", "original", 2).is_empty(), "two lessons")
	memory.learn("Keep the leaders back", "original", 0)
	chk(memory.lessons.size() == 2 and memory.learn("  ", "original", 0) != "", "none twice, none empty")
	memory.keep_notes("hold the bridge", "original", 2, 7)
	var again := Memory.new()
	again.read(SAVE_DIR)
	chk(again.lessons == memory.lessons and again.lessons[0]["text"] == "Keep the leaders back", "both are there in the next game")
	chk(again.lessons_for("original", 2).size() == 1 and again.lessons_for("other", 2).is_empty() and again.lessons_for("other", 0).size() == 1, "each where it holds")
	chk(again.notes_for("original", 2, 8) == "hold the bridge" and again.notes_for("original", 2, 3).is_empty() and again.notes_for("original", 3, 8).is_empty(), "the notes only in the battle that goes on")
	for i in Memory.MOST_HERE:
		again.learn("lesson %d" % i, "original", 2)
	chk(again.lessons_for("original", 2).size() == Memory.MOST_HERE and "forget one" in again.learn("one more", "original", 2), "there is room for so many")
	chk(again.forget(1) and not again.forget(1) and again.learn("new", "original", 0).is_empty() and again.lessons[-1]["number"] > 2, "a forgotten one is gone, and its number is not used again")
	again.forget_all()
	var file := FileAccess.open(SAVE_DIR + Memory.FILE, FileAccess.WRITE)
	file.store_string('{"lessons": [5, {"number": 1}], "notes": "x"}')
	file.close()
	var broken := Memory.new()
	broken.read(SAVE_DIR)
	chk(broken.lessons.is_empty() and broken.notes_for("original", 2, 8).is_empty(), "a file that somebody has spoilt")
	broken.forget_all()


func _test_chat() -> void:
	print("--- The talk")
	var chat := Chat.new()
	chat.say("  ")
	chk(not chat.has_news() and chat.tell().is_empty(), "nothing has been said")
	chat.say("Go north")
	chk(chat.has_news() and chat.tell() == "THE PERSON WHO WATCHES SAYS TO YOU\nGo north" and not chat.has_news(), "told once")
	chat.plan("North!", "Round 2")
	chat.plan("North!", "Round 2")
	chat.reply("As you wish")
	chat.say("Why so slow?")
	chk(chat.lines.size() == 4, "a plan stands there once")
	chk(chat.tell() == "YOUR TALK WITH THE PERSON SO FAR\nPerson: Go north\nYou: As you wish\n\nTHE PERSON WHO WATCHES SAYS TO YOU\nWhy so slow?", "with what has been said before")
	for i in Chat.MOST + 5:
		chat.reply(str(i))
	chk(chat.lines.size() == Chat.MOST, "it does not grow for ever")


# ------------------------------------------------------------------ in the game

func _play(m: Node, replies: Array) -> MadeUpModel:
	Fixture.start_app(m, 1)
	var model := MadeUpModel.new()
	model.replies = replies
	m.watch.start_model(model, 3)
	await _until(func() -> bool: return not model.asked.is_empty())
	return model


func _asked(model: MadeUpModel, times: int) -> bool:
	return await _until(func() -> bool: return model.asked.size() >= times)


func _test_asking(m: Node) -> void:
	print("--- It asks before it gives orders")
	var model: MadeUpModel = await _play(m, range(5).map(func(_i: int) -> String: return '{"ask": ["calc 6*7", "way 9 21 6"], "end": true}'))
	chk(await _asked(model, 2) and "WHAT YOU HAVE ASKED\ncalc 6*7: 42" in model.asked[1] and "way 9 21 6: about" in model.asked[1], "the answers come in the same round")
	chk(await _asked(model, 4) and [0, 1, 3].all(func(i: int) -> bool: return "at most 4 times more" in model.asked[i]) and m.dog_engine.state.round_num == 1, "asking costs no turn")
	chk(await _asked(model, 5) and "at most 3 times more" in model.asked[4], "but only so often")
	m.watch.stop()


func _test_remembering(m: Node) -> void:
	print("--- It remembers")
	var model: MadeUpModel = await _play(m, ['{"notes": "hold", "remember": ["Rest early", {"mission": 1, "text": "Robbers come from the north"}], "end": false}', '{"forget": [99], "end": false}'])
	chk("WHAT YOU REMEMBER FOR EVERY MISSION\nnothing yet" in model.asked[0], "nothing at first")
	chk(await _asked(model, 2) and "] Rest early\nWHAT YOU REMEMBER FOR MISSION 1\n[" in model.asked[1], "it is told what it has learned")
	chk(await _asked(model, 3) and "forget 99: there is no such number" in model.asked[2], "it cannot forget what it has not learned")
	m.watch.stop()
	model = await _play(m, [])
	chk("Rest early" in model.asked[0] and "Robbers come from the north" in model.asked[0], "in the next game it still knows")
	model.replies = ['{"orders": ["restart"], "end": true}']
	m.dog_engine.state.get_entity(m.dog_engine.state.recruiters.filter(func(id: int) -> bool: return id != 9)[0])["le"] = 0
	await _until(func() -> bool: return m.watch._tries == 1)
	var asked := model.asked.size()
	chk(await _asked(model, asked + 1) and "last attempt at this mission has failed" in model.asked[asked] and '"mission": 1 if' in model.asked[asked], "after a defeat it is asked what it has learned about this mission")
	chk(await _asked(model, asked + 2) and not "last attempt at this mission has failed" in model.asked[asked + 1], "... once")
	m.watch.stop()
	m.model_memory.forget_all()


func _test_talking(m: Node) -> void:
	print("--- The person talks to it")
	var model: MadeUpModel = await _play(m, ['{"say": "North", "orders": ["squad 9 21 6"], "end": true}'])
	await _until(func() -> bool: return m.dog_engine.state.get_entity(9)["unit_ids"].any(func(id: int) -> bool: return int(m.dog_engine.state.get_entity(id)["acted"]) != 0))
	model.replies = ['{"reply": "I stop here.", "orders": [], "end": true}']
	m.say_to_model("Stop!")
	chk(await _asked(model, 2) and "SAYS TO YOU\nStop!" in model.asked[1] and m.dog_engine.state.round_num == 1, "it hears that in the same round")
	chk("PUT ASIDE BECAUSE OF THAT, give these orders again if they still hold:\nsquad 9 21 6" in model.asked[1], "and which orders were left")
	chk(await _until(func() -> bool: return m.dog_engine.state.round_num == 2), "then it goes on")
	chk(m.model_chat.lines.map(func(line: Dictionary) -> int: return line["kind"]) == [Chat.Kind.PLAN, Chat.Kind.HEARD, Chat.Kind.REPLY], "all of that stands in the talk")
	m.watch.stop()
	m.say_to_model("Hello?")
	chk(not m.model_chat.has_news(), "when nobody plays there is nobody to talk to")


func _test_talking_while_paused(m: Node) -> void:
	print("--- ... also while the game is paused")
	var model: MadeUpModel = await _play(m, ['{"orders": [], "end": true}'])
	await _until(func() -> bool: return m.dog_engine.state.round_num == 2 and m.bridge.waiting_for() == "play")
	m.watch.pause(true)
	await _until(func() -> bool: return not model._is_asked, 5.0)
	var asked := model.asked.size()
	model.replies = ['{"reply": "Because of the river.", "orders": ["squad 9 21 6"], "end": true}']
	var before := int(m.dog_engine.state.get_entity(9)["y"])
	m.say_to_model("Why?")
	chk(await _until(func() -> bool: return m.model_chat.lines[-1]["text"] == "Because of the river."), "it answers")
	chk(model.asked.size() == asked + 1, "after one question")
	await create_timer(3.0).timeout
	chk(m.watch.info()["paused"] and int(m.dog_engine.state.get_entity(9)["y"]) == before, "nobody moves")
	m.watch.pause(false)
	chk(await _until(func() -> bool: return int(m.dog_engine.state.get_entity(9)["y"]) < before), "its orders are carried out when the game goes on")
	m.watch.stop()


func _key(key: Key, letter := "") -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.unicode = letter.unicode_at(0) if not letter.is_empty() else 0
	event.pressed = true
	root.push_input(event)


func _test_panel(m: Node) -> void:
	print("--- The panel")
	var panel: ChatWindow = m.chat_window
	var model: MadeUpModel = await _play(m, [])
	model.is_awake = false
	m.model_chat.lines = []
	await _until(func() -> bool: return m.watch.info()["thinks"] and not m.is_input_locked(), 20.0)
	_key(KEY_T)
	await process_frame
	await process_frame
	chk(panel.is_open() and panel._entry.has_focus() and m.watch.info()["talks"], "T opens it")
	chk(panel._state.text == "The language model is thinking..." and panel.get_combined_minimum_size().x <= ChatWindow.PLACE.size.x, "it says what the model does, and has room: %s" % panel.size)
	var is_paused: bool = m.watch.info()["paused"]
	_key(KEY_SPACE, " ")
	chk(m.watch.info()["paused"] == is_paused, "a blank in what is written does not pause the game")
	panel._entry.text = "Hello"
	panel._entry.text_submitted.emit("Hello")
	chk(m.model_chat.has_news() and panel._entry.text.is_empty() and "You: Hello" in panel._talk.get_parsed_text(), "what is written is said")
	_key(KEY_ESCAPE)
	await process_frame
	chk(not panel.is_open() and not m.action_menu.is_open(), "Escape closes it and nothing else")
	m.model_chat.reply("Greetings [b]you[/b]")
	chk(panel.has_news and m.watch_bar._info["news"] and m.watch_bar._rects().has("talk"), "the bar shows that there is an answer")
	m.watch_bar.talk_pressed.emit()
	chk(panel.is_open() and not panel.has_news and "Greetings [b]you[/b]" in panel._talk.get_parsed_text(), "it is read, as it was written")
	m.model_memory.learn("Rest early", "original", 0)
	m.model_memory.learn("Robbers", "original", 1)
	panel.open(true)
	chk(panel._list.get_child_count() == 2 and panel._tabs["memory"].text == "Memory (2)" and not panel._line.visible, "what it has learned")
	(panel._list.get_child(0).get_child(1) as Button).pressed.emit()
	chk(m.model_memory.lessons.map(func(one: Dictionary) -> String: return one["text"]) == ["Robbers"] and panel._list.get_child_count() == 1, "the player can delete it")
	m.watch.stop()
	chk(not panel.is_open() and not m.watch_bar._rects().has("talk"), "without a model there is no talk")
	m.model_window.open()
	m.model_window.memory_requested.emit()
	chk(panel.is_open() and panel._lessons.visible and panel._tabs["talk"].disabled, "the window of the model shows what it has learned")
	panel._forget_all.pressed.emit()
	chk(m.model_memory.lessons.is_empty(), "everything can be forgotten")
	panel.close()
	m.model_window.close()
