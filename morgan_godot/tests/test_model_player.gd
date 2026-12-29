## A language model plays (src/model/): what is sent to the services and read from them, the orders it writes, what it is
## told, the adviser, and a battle played by a model that is made up here.
extends SceneTree

const Adviser := preload("res://src/model/Adviser.gd")
const Answer := preload("res://src/model/Answer.gd")
const Fixture := preload("res://tests/fixture.gd")
const ModelPlayer := preload("res://src/model/ModelPlayer.gd")
const ModelProtocol := preload("res://src/model/ModelProtocol.gd")
const ModelRules := preload("res://src/model/ModelRules.gd")
const ModelService := preload("res://src/model/ModelService.gd")
const ModelSettings := preload("res://src/model/ModelSettings.gd")
const OrderLines := preload("res://src/model/OrderLines.gd")
const Report := preload("res://src/model/Report.gd")
const Session := preload("res://src/app/Session.gd")
const SAVE_DIR := "user://test_model_saves/"
const HASTE := 40.0
const PORT := 17893
const KEY := "a-key"

var passed := 0
var failed := 0


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


## Answers as it has been told; when nothing is left the round is over.
class MadeUpModel extends RefCounted:
	const NOTHING := '{"orders": [], "end": true}'
	var replies: Array = []
	var asked: Array = []
	var _answer := {}

	func ask(rules: String, texts: Array) -> void:
		asked.append("\n".join([rules] + texts))
		var reply: Variant = replies.pop_front() if not replies.is_empty() else NOTHING
		_answer = reply if reply is Dictionary else {"text": reply, "read": 900, "written": 100}

	func is_busy() -> bool:
		return false

	func take() -> Dictionary:
		var out := _answer
		_answer = {}
		return out

	func cancel() -> void:
		_answer = {}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	_test_questions()
	_test_answers()
	_test_settings()
	_test_reading()
	_test_orders()
	_test_report()
	_test_adviser()
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	root.add_child(m)
	await process_frame
	await _test_service()
	m.title.skip_to_menu()
	Engine.time_scale = HASTE
	await _test_preparations(m)
	await _test_rounds(m)
	await _test_advice(m)
	await _test_trouble(m)
	await _test_restart(m)
	Engine.time_scale = 1.0
	m.queue_free()
	await process_frame
	Array(DirAccess.get_files_at(SAVE_DIR)).map(func(file: String) -> void: DirAccess.remove_absolute(SAVE_DIR + file))
	print("MODEL PLAYER SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _until(so: Callable, seconds: float = 40.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not so.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _battle(level: int) -> DogEngine:
	var eng := DogEngine.new()
	eng.init_data()
	Fixture.start(eng, level)
	return eng


# ------------------------------------------------------------- the services

func _test_questions() -> void:
	print("--- What is sent")
	var chat := ModelProtocol.question(ModelProtocol.CHAT, "https://a.example/v1/", KEY, "m", "rules", ["map", "now"])
	var body: Dictionary = JSON.parse_string(chat["body"])
	chk(chat["url"] == "https://a.example/v1/chat/completions" and chat["headers"].has("Authorization: Bearer " + KEY), "the common form: address and key")
	chk(body["model"] == "m" and body["messages"][0] == {"role": "system", "content": "rules"} and body["messages"][1]["content"] == "map\n\nnow", "... the rules, then the state")
	chk(not KEY in chat["body"] and not KEY in chat["url"], "the key stands in its header only")
	var own := ModelProtocol.question(ModelProtocol.MESSAGES, "https://b.example/v1", KEY, "m", "rules", ["map", "now"])
	body = JSON.parse_string(own["body"])
	chk(own["url"] == "https://b.example/v1/messages" and own["headers"].has("x-api-key: " + KEY), "the other form: address and key")
	chk(body["system"][0]["text"] == "rules" and body["messages"][0]["content"].map(func(part: Dictionary) -> bool: return part.has("cache_control")) == [true, false], "... what lasts is to be kept, the rest is not")
	chk(int(body["max_tokens"]) > 0 and not body.has("temperature"), "... with a limit")
	chk(not Array(ModelProtocol.models(ModelProtocol.CHAT, "http://localhost:1/v1", "")["headers"]).any(func(line: String) -> bool: return "Authorization" in line), "without a key none is sent")


func _test_answers() -> void:
	print("--- What comes back")
	var chat := ModelProtocol.answer(ModelProtocol.CHAT, 200, '{"choices":[{"message":{"content":"hello"},"finish_reason":"stop"}],"usage":{"prompt_tokens":7,"completion_tokens":2}}')
	chk(chat == {"text": "hello", "read": 7, "written": 2}, "the common form")
	var own := ModelProtocol.answer(ModelProtocol.MESSAGES, 200, '{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"hel"},{"type":"text","text":"lo"}],"stop_reason":"end_turn","usage":{"input_tokens":1,"cache_read_input_tokens":6,"cache_creation_input_tokens":null,"output_tokens":2}}')
	chk(own == {"text": "hello", "read": 7, "written": 2}, "the other form, thoughts left out, what was kept counted")
	var none := ModelProtocol.answer(ModelProtocol.MESSAGES, 200, '{"content":[],"stop_reason":"refusal"}')
	chk("refusal" in none["error"], "an empty answer says why")
	chk(ModelProtocol.answer(ModelProtocol.CHAT, 200, '{"choices":[{"message":{"content":null},"finish_reason":"length"}],"usage":null}').has("error"), "... and one without a text is none")
	var wrong := ModelProtocol.answer(ModelProtocol.CHAT, 401, '{"error":{"message":"wrong\\nkey"}}')
	chk(wrong["error"] == "401 wrong key" and not wrong["is_passing"], "a wrong key is no use to try again")
	chk(ModelProtocol.answer(ModelProtocol.CHAT, 400, '[{"error":{"message":"bad"}}]')["error"] == "400 bad", "an error in a list")
	chk(ModelProtocol.answer(ModelProtocol.CHAT, 502, "<html>")["is_passing"], "a page instead of an answer passes")
	chk(ModelProtocol.model_names(200, '{"data":[{"id":"models/b"},{"id":"a"}]}') == {"models": ["a", "b"]}, "the names of the models")


func _test_settings() -> void:
	print("--- The settings")
	var settings := ModelSettings.new()
	chk(settings.lack() == "key", "at first the key is missing")
	settings.key = KEY
	chk(settings.lack() == "model" and settings.reach_lack().is_empty(), "then the model")
	settings.choose("ollama")
	chk(settings.key.is_empty() and settings.reach_lack().is_empty(), "another service does not get the key; a program at home needs none")
	settings.choose(ModelSettings.OWN)
	for near: String in ["http://localhost:1/v1", "http://127.0.0.1/v1", "http://192.168.1.5:80/v1", "http://10.0.0.1", "http://172.20.0.1", "http://[::1]:5/v1", "http://box.local/v1"]:
		settings.address = near
		chk(settings.reach_lack().is_empty(), "at home: " + near)
	for far: String in ["http://example.com/v1", "http://localhost.example.com", "http://172.40.0.1", "http://192.168.1.5@example.com/", "http://10.0.0.1.example.com"]:
		settings.address = far
		chk(settings.reach_lack() == "unsafe", "a key does not go there without encryption: " + far)
	settings.address = "ftp://x"
	chk(settings.reach_lack() == "address", "no address")
	settings.choose("anthropic")
	settings.key = KEY
	settings.model = "m"
	settings.advice = 5
	settings.write(SAVE_DIR)
	chk(not KEY in FileAccess.get_file_as_string(SAVE_DIR + ModelSettings.FILE), "the key is not written")
	var again := ModelSettings.new()
	again.read(SAVE_DIR)
	chk([again.service, again.model, again.advice, again.key, again.form()] == ["anthropic", "m", 5, "", ModelProtocol.MESSAGES], "everything else is")
	settings.keeps_key = true
	settings.write(SAVE_DIR)
	again.read(SAVE_DIR)
	chk(again.key == KEY and again.keeps_key, "... and the key when the player wants it")


## A small server in this process: the first question is too much for it, the second it answers.
func _test_service() -> void:
	print("--- Over the net")
	var server := TCPServer.new()
	if server.listen(PORT, "127.0.0.1") != OK:
		chk(false, "the test's own server listens")
		return
	var settings := ModelSettings.new()
	settings.choose(ModelSettings.OWN)
	settings.address = "http://127.0.0.1:%d/v1" % PORT
	settings.key = KEY
	settings.model = "m"
	var service := ModelService.new(settings)
	root.add_child(service)
	Engine.time_scale = HASTE
	service.ask("rules", ["map", "now"])
	chk(service.is_busy() and service.take().is_empty(), "the question is on its way")
	var first: String = await _serve(server, "429 Too Many Requests", '{"error":{"message":"busy"}}')
	var second: String = await _serve(server, "200 OK", '{"choices":[{"message":{"content":"hello"}}]}')
	chk(first.begins_with("POST /v1/chat/completions") and second == first, "a busy service is asked once more")
	await _until(func() -> bool: return not service.is_busy(), 5.0)
	chk(service.take().get("text", "") == "hello" and service.take().is_empty(), "the answer is there, once")
	service.ask_models()
	await _serve(server, "302 Found\r\nLocation: http://127.0.0.1:%d/elsewhere" % PORT, "")
	await _until(func() -> bool: return not service.is_busy(), 5.0)
	chk(service.take().has("error") and not server.is_connection_available(), "the key is not carried on to another address")
	server.stop()
	service.queue_free()


func _serve(server: TCPServer, status: String, body: String) -> String:
	if not await _until(server.is_connection_available, 5.0):
		return ""
	var peer := server.take_connection()
	var got := PackedByteArray()
	await _until(func() -> bool:
		peer.poll()
		if peer.get_available_bytes() > 0:
			got.append_array(peer.get_data(peer.get_available_bytes())[1])
		return "\r\n\r\n" in got.get_string_from_utf8() and ("GET " in got.get_string_from_utf8() or got.get_string_from_utf8().ends_with("}")), 5.0)
	peer.put_data(("HTTP/1.1 %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [status, body.length(), body]).to_utf8_buffer())
	await process_frame
	peer.disconnect_from_host()
	return got.get_string_from_utf8()


# -------------------------------------------------------------- the language

func _test_reading() -> void:
	print("--- The answer")
	var said := Answer.read('Well:\n```json\n{"say": "On\\nwe go", "orders": ["move 9 1 2"], "end": false, "repeat": 9}\n```')
	chk([said["say"], said["orders"], said["end"], said["repeat"]] == ["On we go", ["move 9 1 2"], false, 5], "read out of its frame")
	chk(Answer.read('{"ask": null}') == {"say": "", "reply": "", "notes": "", "orders": [], "ask": [], "end": true, "repeat": 0, "remember": [], "forget": []}, "what is missing is filled in")
	said = Answer.read('{"remember": ["always", {"mission": 4, "text": "here"}], "forget": [3, "x"], "ask": ["calc 1+1"]}')
	chk(said["remember"] == [{"text": "always", "mission": 0}, {"text": "here", "mission": 4}] and said["forget"] == [3] and said["ask"] == ["calc 1+1"], "lessons and questions")
	chk(Answer.read("I would attack").has("error") and Answer.read('{"orders": "x"}').has("error") and Answer.read('{"remember": "x"}').has("error") and Answer.read("").has("error"), "no answer")
	for line: String in ["attack 21 105", "attack [21] -> 105", "ATTACK 21,105"]:
		chk(OrderLines.parts_of(line) == ["attack", [21, 105]], "an order: " + line)
	chk(OrderLines.parts_of("move 9 21/33") == ["move", [9, 21, 33]] and OrderLines.parts_of("hire 9 2 -3") == ["hire", [9, 2, -3]], "cells and numbers below 0")


func _test_orders() -> void:
	print("--- The orders")
	var eng := _battle(1)
	var orders := OrderLines.new(eng)
	var raven := eng.state.get_entity(9)
	var from := Vector2i(int(raven["x"]), int(raven["y"]))
	var far := _step(orders, "move 9 21 6")
	chk(far["action"] == "move" and int(far["y"]) < from.y and eng.reachable_cells(9).has(Vector2i(far["x"], far["y"])), "a far cell: as near as he can get, %d/%d" % [far["x"], far["y"]])
	chk("cannot get" in _step(orders, "move 9 %d %d" % [from.x, from.y])["error"], "he stands there already")
	chk("no figure of yours" in _step(orders, "move 80 5 5")["error"] and orders.steps_of("dance 9").has("error") and "move ID X Y" in orders.steps_of("move 9")["error"], "wrong orders are explained")
	var foe := eng.state.get_entity(80)
	chk("no enemy" in _step(orders, "attack 9 80")["error"], "an enemy who has not come")
	eng.armies.activate_enemy_slot(0, from.x, from.y - 4)
	foe = eng.state.get_entity(80)
	var steps: Array = orders.steps_of("attack 9 80")["steps"]
	var walk: Dictionary = steps[0].call()
	chk(walk["action"] == "move" and absi(int(walk["x"]) - int(foe["x"])) + absi(int(walk["y"]) - int(foe["y"])) == 1, "to strike he walks beside the enemy")
	chk(eng.move_unit(9, walk["x"], walk["y"])["ok"] and steps[0].call().is_empty(), "there he need not walk any more")
	chk(steps[1].call() == {"action": "attack", "attacker_id": 9, "defender_id": 80}, "... and strikes")
	chk(_step(orders, "cast 9 2 1") == {"action": "cast", "caster_id": 9, "spell_id": 2, "st": 1}, "a spell without a target")
	_test_squad()


func _step(orders: OrderLines, line: String) -> Dictionary:
	var found := orders.steps_of(line)
	return found if found.has("error") else found["steps"][0].call()


func _test_squad() -> void:
	var eng := _battle(1)
	var orders := OrderLines.new(eng)
	var ids: Array = eng.state.get_entity(9)["unit_ids"]
	var before := _middle(eng, ids)
	var walked := {}
	for step: Callable in orders.steps_of("squad 9 21 6")["steps"]:
		var order: Dictionary = step.call()
		if not order.is_empty():
			chk(not order.has("error") and eng.move_unit(order["unit_id"], order["x"], order["y"])["ok"], "%d goes to %d/%d" % [order["unit_id"], order["x"], order["y"]])
			walked[order["unit_id"]] = true
	chk(walked.size() >= 6 and walked.has(9), "the squad walks with its leader: %d figures" % walked.size())
	chk(_middle(eng, ids).y < before.y - 1.5, "towards the cell")
	var foremost: int = ids.map(func(id: int) -> int: return int(eng.state.get_entity(id)["y"])).min()
	chk(int(eng.state.get_entity(9)["y"]) >= foremost, "the leader is not in front")
	chk(orders.steps_of("squad 9 21 6").has("error"), "all have walked")


func _middle(eng: DogEngine, ids: Array) -> Vector2:
	return ids.reduce(func(sum: Vector2, id: int) -> Vector2: return sum + Vector2(int(eng.state.get_entity(id)["x"]), int(eng.state.get_entity(id)["y"])), Vector2.ZERO) / ids.size()


func _test_report() -> void:
	print("--- What it is told")
	Loc.set_mode(Loc.ENGLISH)
	for level in [1, 2, 7, 13, 16]:
		var eng := _battle(level)
		var report := Report.new(eng)
		var mission := report.mission()
		var position := report.position()
		var rows := Array(mission.split("\n")).filter(func(row: String) -> bool: return RegEx.create_from_string("^Y\\d+ ").search(row) != null)
		chk(rows.size() == eng.state.map_h and rows.all(func(row: String) -> bool: return row.get_slice(" ", 1).length() == eng.state.map_w), "mission %d: the whole map" % level)
		var hidden := eng.state.entities.values().filter(func(f: Dictionary) -> bool: return int(f["x"]) > 0 and eng.state.is_fogged(int(f["x"]), int(f["y"])))
		var told := RegEx.create_from_string("(?m)^ *(\\d+)\\b.*?\\bat \\d+/\\d+ LE").search_all(position).map(func(found: RegExMatch) -> int: return found.get_string(1).to_int())
		var seen := eng.state.entities.values().filter(func(f: Dictionary) -> bool: return int(f["x"]) > 0 and int(f["le"]) > 0 and not hidden.has(f)).map(func(f: Dictionary) -> int: return int(f["id"]))
		told.sort()
		seen.sort()
		chk(told == seen, "... every figure in sight once, %d, none of the %d in the dark" % [told.size(), hidden.size()])
		chk("Goal: " in mission and "Must survive: " in position and "Now: " in position, "... and what to do")
		print("      %d + %d letters" % [mission.length(), position.length()])
	var eng := _battle(1)
	eng.armies.activate_enemy_slot(0, int(eng.state.get_entity(9)["x"]), int(eng.state.get_entity(9)["y"]) - 4)
	chk("can strike 80" in Report.new(eng).position(), "whom somebody can strike")
	var journal := [{"type": "attack", "attacker_id": 80, "attacker": "Räuber", "defender_id": 9, "defender": "Raven", "attacker_le": [9, 7], "defender_le": [9, 5]}, {"type": "computer_turn"}]
	chk("Robbers (80) struck Raven (9): LE 9 to 7, LE 9 to 5" in Report.new(eng).events(journal) and Report.new(eng).events([]).is_empty(), "what has happened")
	chk("LOST in round 14: Armitas died" in Report.new(eng).events([{"type": "mission_lost", "round": 14, "reason": "Armitas died"}]), "... and why a mission was lost")
	eng.prepare_level(1, 1, false, 300)
	chk("type " in Report.new(eng).market() and "gold each" in Report.new(eng).market() and "slot 1" in Report.new(eng).equipment(), "whom to hire, who carries what")
	eng.state.promotion_queue = [9]
	chk("class 1: " in Report.new(eng).promotion(), "the choice of a promotion: " + Report.new(eng).promotion().get_slice("\n", 2))
	Loc.set_mode(Loc.GERMAN)
	chk("in German" in ModelRules.text(), "it speaks the language of the game")


func _test_adviser() -> void:
	print("--- The adviser")
	var eng := _battle(4)
	var adviser := Adviser.new(eng)
	var before := var_to_str(eng.state.to_dict()).hash()
	adviser.begin_mission(0)
	adviser.look_on()
	chk(not adviser.is_busy(), "it says nothing without being asked")
	adviser.ask()
	var begin := Time.get_ticks_msec()
	while adviser.is_busy() and Time.get_ticks_msec() - begin < 60000:
		adviser.think(20.0)
	var advice := adviser.take()
	chk(not advice.is_empty() and advice["steps"].size() > 3 and adviser.take().is_empty(), "a plan for the round, once, after %d ms" % (Time.get_ticks_msec() - begin))
	chk(var_to_str(eng.state.to_dict()).hash() == before, "the battle and its dice are as they were")
	var text := Report.new(eng).advice(advice)
	var orders := OrderLines.new(eng)
	var lines := Array(text.split("\n")).filter(func(line: String) -> bool: return line.begins_with("- "))
	chk(lines.size() == advice["steps"].size() and lines.all(func(line: String) -> bool: return orders.steps_of(line.get_slice(" (", 0)).has("steps")), "written as orders that can be given")


# ------------------------------------------------------------------ in the game

func _watch(m: Node, replies: Array, most_advice: int = 3) -> MadeUpModel:
	var model := MadeUpModel.new()
	model.replies = replies
	m.watch.start_model(model, most_advice)
	return model


func _in_battle(m: Node, replies: Array, most_advice: int = 3) -> MadeUpModel:
	Fixture.start_app(m, 1)
	var model := _watch(m, replies, most_advice)
	await _until(func() -> bool: return not model.asked.is_empty())
	return model


func _test_preparations(m: Node) -> void:
	print("--- Before the battle")
	var eng: DogEngine = m.dog_engine
	var model := _watch(m, ['{"say": "Leute!", "orders": ["hire 9 0 3", "hire 9 0 99"], "end": true}', '{"orders": [], "end": true}'])
	chk(await _until(func() -> bool: return model.asked.size() == 2), "the title screen leads to a new game and the first question")
	chk("HIRE MEN" in model.asked[0] and "MAP (" not in model.asked[0], "it is asked whom to hire")
	chk(eng.state.get_entity(9)["unit_ids"].size() == 3, "it hires three men")
	chk("NOT CARRIED OUT\nhire 9 0 99: " in model.asked[1], "what cannot be done comes back: " + model.asked[1].get_slice("NOT CARRIED OUT\n", 1).get_slice("\n", 0))
	chk(await _until(func() -> bool: return model.asked.size() >= 3), "it goes on to the battle")
	chk("MAP (" in model.asked[2] and "ROUND 1" in model.asked[2] and eng.state.round_num == 1, "where it is told the map and the position")
	m.watch.stop()
	m.flow.show_title()


func _test_rounds(m: Node) -> void:
	print("--- Round after round")
	var eng: DogEngine = m.dog_engine
	var model: MadeUpModel = await _in_battle(m, ['{"say": "Nach Norden!", "notes": "go north", "orders": ["squad 9 21 6"], "end": false}',
		'{"orders": ["move 77 1 1"], "end": true}', '{"orders": [], "end": true}', '{"orders": ["squad 9 21 6"], "end": true, "repeat": 2}'])
	var from := int(eng.state.get_entity(9)["y"])
	chk(await _until(func() -> bool: return model.asked.size() == 2), "it wants to be asked again in the same round")
	chk(eng.state.round_num == 1 and int(eng.state.get_entity(9)["y"]) < from, "after its orders have been carried out")
	chk(m.watch.info()["goal"] == "Nach Norden!" and "Rat 0 von 3" in m.watch.info()["note"] and "Tokens" in m.watch.info()["note"], "the bar says what it is up to: %s" % m.watch.info())
	chk("YOUR NOTES\ngo north" in model.asked[1], "it reads its notes again")
	chk(await _until(func() -> bool: return model.asked.size() == 3) and "NOT CARRIED OUT\nmove 77 1 1: " in model.asked[2], "a wrong order comes back in the same round")
	chk(await _until(func() -> bool: return model.asked.size() == 4) and eng.state.round_num == 2, "the next round, the next question")
	chk(await _until(func() -> bool: return model.asked.size() == 5), "marching on")
	chk(eng.state.round_num > 2, "without a question in the round between: round %d" % eng.state.round_num)
	model.replies = range(9).map(func(_i: int) -> String: return '{"orders": [], "end": false}')
	var round_num := eng.state.round_num
	var asked := model.asked.size()
	chk(await _until(func() -> bool: return eng.state.round_num == round_num + 1) and model.asked.size() - asked <= 5, "who never comes to an end is not asked for ever: %d more" % (model.asked.size() - asked))
	m.watch.stop()


func _test_advice(m: Node) -> void:
	print("--- Advice")
	var eng: DogEngine = m.dog_engine
	var model: MadeUpModel = await _in_battle(m, ['{"orders": ["follow"], "end": false}', '{"orders": ["advice", "move 9 1 1"], "end": true}', '{"orders": ["follow"], "end": true}', '{"orders": ["advice"], "end": true}'], 1)
	chk(await _until(func() -> bool: return model.asked.size() == 2) and "follow: only in a round" in model.asked[1], "without advice there is nothing to follow")
	chk(await _until(func() -> bool: return m.watch.info()["text"] == "Der Berater überlegt…" or model.asked.size() > 2), "the adviser thinks")
	chk(await _until(func() -> bool: return model.asked.size() == 3), "then the model is asked again")
	chk("THE ADVISER would play" in model.asked[2] and "Advice left: 0" in model.asked[2] and eng.state.round_num == 1, "with the plan before it")
	chk("Rat 1 von 1" in m.watch.info()["note"], "the bar counts it")
	chk(await _until(func() -> bool: return model.asked.size() == 4) and eng.state.round_num == 2, "the adviser plays the round")
	chk(await _until(func() -> bool: return model.asked.size() == 5) and "no advice left" in model.asked[4], "there is no more")
	m.watch.stop()


func _test_trouble(m: Node) -> void:
	print("--- A service that does not answer")
	var model: MadeUpModel = await _in_battle(m, [{"error": "401 wrong key", "is_passing": false}])
	chk(await _until(func() -> bool: return m.watch.info()["paused"]), "the game stands still")
	chk(m.watch.info()["stuck"] and m.watch.info()["text"] == "401 wrong key", "and says why")
	var bar: WatchBar = m.watch_bar
	var height := bar.size.y
	bar.show_info(m.watch.info().merged({"text": "wort ".repeat(ModelProtocol.LONGEST_ERROR / 5) + "Ende"}, true), true)
	chk(bar.size.y > height and bar.position.y + bar.size.y == WatchBar.BOTTOM and "Ende" in " ".join(bar._upper_lines()), "a long reason is shown as a whole")
	m.watch.pause(false)
	chk(await _until(func() -> bool: return model.asked.size() == 2) and model.asked[1] == model.asked[0], "then the same question is asked again")
	chk(await _until(func() -> bool: return m.dog_engine.state.round_num == 2), "... and the game goes on")
	m.watch.stop()


func _test_restart(m: Node) -> void:
	print("--- Again")
	var eng: DogEngine = m.dog_engine
	var model: MadeUpModel = await _in_battle(m, ['{"orders": ["restart"], "end": true}', '{"orders": [], "end": true}'])
	chk(await _until(func() -> bool: return model.asked.size() == 2) and "restart: only when" in model.asked[1], "nobody has fallen: no new beginning")
	var other: int = eng.state.recruiters.filter(func(id: int) -> bool: return id != 9)[0]
	model.replies = ['{"orders": ["restart"], "end": true}']
	eng.state.get_entity(other)["le"] = 0
	chk(await _until(func() -> bool: return m.session.flow_state == Session.FLOW_NOTICE or m.watch._tries == 1), "a hero has fallen: it may begin again")
	chk("Ein Held ist gefallen" in m.watch.info()["text"], "the reason is told: " + m.watch.info()["text"])
	m.watch.stop()
	m.flow.show_title()
