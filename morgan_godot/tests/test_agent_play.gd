## An assistant program plays through the agent API: whole rounds in lines of text (POST /api/play), and the built-in player
## as the adviser of a program that gives single orders ({"action": "advise"}).
extends SceneTree

const AgentAPI := preload("res://src/app/AgentAPI.gd")
const AgentPlay := preload("res://src/app/AgentPlay.gd")
const Fixture := preload("res://tests/fixture.gd")
const ModelRules := preload("res://src/model/ModelRules.gd")
const SAVE_DIR := "user://test_agent_play_saves/"
const HASTE := 40.0

var passed := 0
var failed := 0
var api := AgentAPI.new()


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	root.add_child(m)
	await process_frame
	api.app = m.bridge
	Engine.time_scale = HASTE
	_test_tool()
	await _test_refusals()
	await _test_new_game(m)
	await _test_battle(m)
	await _test_person(m)
	await _test_advice(m)
	Engine.time_scale = 1.0
	api.free()
	m.queue_free()
	await process_frame
	Array(DirAccess.get_files_at(SAVE_DIR)).map(func(file: String) -> void: DirAccess.remove_absolute(SAVE_DIR + file))
	print("AGENT PLAY SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _until(so: Callable, seconds: float = 40.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not so.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


## The answer of a request, however long it takes.
func _call(path: String, body: Dictionary) -> Dictionary:
	var answer := [api.handle_local("POST", path, JSON.stringify(body))]
	if answer[0].has("job"):
		var job: Callable = answer[0]["job"]
		await _until(func() -> bool:
			answer[0] = job.call()
			return not answer[0].is_empty())
	return JSON.parse_string((answer[0]["body"] as PackedByteArray).get_string_from_utf8()) if answer[0].has("body") else {}


func _play(answer := {}) -> Dictionary:
	return await _call("/api/play", answer)


## Answers until the battle has begun; the first question in it.
func _play_into_battle() -> Dictionary:
	var got: Dictionary = await _play({"rules": true})
	while got["ok"] and not "MAP (" in got["text"]:
		got = await _play({"orders": []})
	return got


func _test_tool() -> void:
	print("--- The description of the tool")
	var tool: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(AgentPlay.TOOL_FILE))
	var fields: Array = tool["inputSchema"]["properties"].keys()
	var known: Array = (AgentPlay.ANSWER + AgentPlay.WISHES).filter(func(key: String) -> bool: return key != "wait")
	fields.sort()
	known.sort()
	chk(tool["name"] == "play" and fields == known, "it names every parameter a call can have: %s" % ", ".join(fields))
	chk("/api/play" in str(api.get_schema()["endpoints"]) and api.get_schema()["actions"].has("advise"), "the schema of the API tells of both")


func _test_refusals() -> void:
	print("--- What is refused")
	chk(int(api.handle_local("POST", "/api/play", "[1]")["code"]) == 400 and int(api.handle_local("POST", "/api/play", "{bad")["code"]) == 400, "a body that is no object")
	chk(int(api.handle_local("GET", "/api/play", "")["code"]) == 405, "GET")
	chk(int(api.handle_local("POST", "/api/play", "{}", "text/plain")["code"]) == 415, "what a foreign page in a browser could send")
	for wrong: Dictionary in [{"order": []}, {"speed": 3}, {"wait": -1}, {"wait": "long"}, {"rules": 1}]:
		var got: Dictionary = await _play(wrong)
		chk(not got["ok"] and wrong.keys()[0] in got["error"], "%s: %s" % [wrong, got.get("error", "")])


func _test_new_game(m: Node) -> void:
	print("--- From the title screen")
	chk(not m.watch.is_on(), "nobody plays yet")
	var first: Dictionary = await _play()
	chk(first["ok"] and first["kind"] == "question" and m.watch.is_asking(m.agent_play._inbox), "the first call begins a new game and brings the first question")
	chk(first["text"].begins_with(ModelRules.TEXT.left(80)) and "HOW YOU ANSWER HERE" in first["text"] and "HIRE MEN" in first["text"], "with the rules, how to answer, and whom to hire")
	chk((await _play())["text"] == first["text"], "who has not answered is told the same again")
	var second: Dictionary = await _play({"say": "Leute!", "notes": "hired three", "orders": ["hire 9 0 3", "hire 9 0 99"], "end": false, "speed": 4})
	chk(m.dog_engine.state.get_entity(9)["unit_ids"].size() == 3 and m.watch.speed() == 4.0, "the answer is carried out, as fast as it is wished")
	chk(second["kind"] == "question" and "NOT CARRIED OUT\nhire 9 0 99: " in second["text"] and "YOUR NOTES\nhired three" in second["text"], "the next question tells what went wrong")
	chk(not "HOW YOU ANSWER" in second["text"], "without the rules: they have been read")
	chk("HOW YOU ANSWER" in (await _play({"rules": true}))["text"], "unless they are asked for")
	m.watch.stop()
	chk((await _play())["kind"] == "over", "the person takes over: the program is told so")


func _test_battle(m: Node) -> void:
	print("--- In a battle")
	var eng: DogEngine = m.dog_engine
	Fixture.start_app(m, 1)
	var first: Dictionary = await _play_into_battle()
	chk("ROUND 1" in first["text"] and "HOW YOU ANSWER" in first["text"], "a game that is running goes on")
	var from := int(eng.state.get_entity(9)["y"])
	var busy: Dictionary = await _play({"say": "Nach Norden!", "orders": ["squad 9 21 6"], "end": true, "wait": 0})
	chk(busy["ok"] and busy["kind"] == "busy", "a call that does not wait: the game is still showing it")
	chk(await _until(func() -> bool: return m.watch.info()["goal"] == "Nach Norden!"), "the person reads what for")
	var early: Dictionary = await _play({"orders": ["squad 9 1 1"], "wait": 0})
	chk(early["kind"] == "busy" and early["text"].begins_with(AgentPlay.NOT_ASKED), "an answer to no question is not used, and the program is told")
	var next: Dictionary = await _play()
	chk(next["kind"] == "question" and "ROUND 2" in next["text"] and int(eng.state.get_entity(9)["y"]) < from, "the question of the next round")
	chk(not "HOW YOU ANSWER" in next["text"] and next["text"].length() < first["text"].length() / 2, "is short: %d letters instead of %d" % [next["text"].length(), first["text"].length()])
	var asked: Dictionary = await _play({"ask": ["calc 7 * 6"], "remember": ["Stay together.", {"mission": 1, "text": "Go north."}]})
	chk("calc 7 * 6: 42" in asked["text"] and "ROUND 2" in asked["text"], "it can ask something before it decides")
	chk("Stay together." in asked["text"] and "Go north." in asked["text"], "what it has learned it is told once")
	m.say_to_model("Bitte langsam.")
	var spoken: Dictionary = await _play({"orders": [], "end": false})
	chk(spoken["text"].ends_with("Bitte langsam.") or "SAYS TO YOU\nBitte langsam." in spoken["text"], "what the person says in the game reaches the program")
	chk(not "Stay together." in spoken["text"], "without the lessons: they have been read")
	var heard: Dictionary = await _play({"reply": "Gern.", "forget": [1], "end": false})
	chk(m.model_chat.lines[-1]["text"] == "Gern." and m.model_memory.lessons.size() == 1, "its answer is seen in the game, and a lesson is forgotten")
	chk("Go north." in heard["text"] and not "Stay together." in heard["text"], "lessons that have changed are told again")
	var advised: Dictionary = await _play({"orders": ["advice"]})
	chk("THE ADVISER would play" in advised["text"] and "Advice left: 2" in advised["text"], "it can have the built-in player's advice")


func _test_person(m: Node) -> void:
	print("--- The person in front of it")
	m.watch.pause(true)
	await _play({"orders": [], "wait": 0})
	var paused: Dictionary = await _play({"wait": 0})
	chk(paused["kind"] == "busy" and paused["text"] == AgentPlay.PAUSED, "a pause")
	m.watch.pause(false)
	chk((await _play())["kind"] == "question", "is over")
	m.watch._player._trouble = "Weiter?"
	await _play({"orders": [], "wait": 0})
	await _until(func() -> bool: return m.watch.info()["stuck"])
	var stuck: Dictionary = await _play()
	chk(stuck["kind"] == "stuck" and "Weiter?" in stuck["text"] and m.watch.info()["stuck"], "a question to the person reaches the program: %s" % stuck["text"].left(60))
	chk((await _play())["kind"] == "question" and not m.watch.info()["stuck"], "the call after that goes on")
	m.watch.stop()
	chk((await _play({"orders": ["squad 9 21 6"]}))["kind"] == "over" and not m.watch.is_on(), "the person takes over: nothing is played any more")
	chk((await _play())["kind"] == "question" and m.watch.is_on(), "the call after that plays on")
	m.watch.start()
	chk((await _play())["kind"] == "over" and m.watch.is_on(), "the built-in player has taken over")
	m.watch.stop()


func _test_advice(m: Node) -> void:
	print("--- Advice for single orders")
	var eng: DogEngine = m.dog_engine
	m.flow.show_title()
	chk("round" in (await _call("/api/act", {"action": "advise"}))["error"], "not on the title screen")
	Fixture.start_app(m, 1)
	await _until(func() -> bool:
		if m.bridge.waiting_for() != "play":
			m.bridge.advance()
		return m.bridge.waiting_for() == "play")
	var before := [m.bridge.last_seq, eng.state.round_num, eng.state.rng.state]
	var got: Dictionary = await _call("/api/act", {"action": "advise"})
	chk(got["ok"] and not got["orders"].is_empty() and int(got["advice_left"]) == 2, "a plan for the round: %d orders" % got.get("orders", []).size())
	chk([m.bridge.last_seq, eng.state.round_num, eng.state.rng.state] == before, "and nothing has happened, to the dice neither")
	chk(got["orders"].all(func(order: Dictionary) -> bool: return order.has("action") and order.has("why")), "every order has its reason: %s" % got["orders"][0])
	chk(got["leaders_le"].has("9") and got["lost"] is Array and got["won"] is Array, "with what came of it when it was tried out")
	var done: Dictionary = await _call("/api/act", got["orders"][0])
	chk(done["ok"], "its first order can be given as it is")
	await _call("/api/act", {"action": "run"})
	var request := api.handle_local("POST", "/api/act", '{"action": "advise"}')
	chk(not (await _call("/api/act", {"action": "advise"}))["ok"], "not twice at the same time")
	await _call("/api/act", {"action": "end_turn"})
	await _call("/api/act", {"action": "run"})
	var late: Dictionary = JSON.parse_string((request["job"].call()["body"] as PackedByteArray).get_string_from_utf8())
	chk(not late["ok"] and "gone on" in late["error"], "advice for a round that is over is not given")
	chk(int((await _call("/api/act", {"action": "advise"}))["advice_left"]) == 0, "the third")
	chk("No advice left" in (await _call("/api/act", {"action": "advise"}))["error"], "is the last in this mission")
	Fixture.start_app(m, 1)
	await _call("/api/act", {"action": "run"})
	chk((await _call("/api/act", {"action": "advise"}))["ok"], "in a new beginning there is some again")
