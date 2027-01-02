## The watch mode (src/app/WatchMode.gd): somebody else plays, at a pace a person can follow. Here the time runs faster.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")
const AgentAPI := preload("res://src/app/AgentAPI.gd")
const Purpose := preload("res://src/play/Purpose.gd")
const RetryWords := preload("res://src/app/RetryWords.gd")
const Session := preload("res://src/app/Session.gd")
const Ways := preload("res://src/play/Ways.gd")
const SAVE_DIR := "user://test_watch_saves/"
const HASTE := 40.0
const JSON_HEADERS := {"host": "127.0.0.1:7778", "content-type": "application/json"}

var passed := 0
var failed := 0


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


func _init() -> void:
	_clear_dir(SAVE_DIR)
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	root.add_child(m)
	await process_frame
	m.title.skip_to_menu()
	Engine.time_scale = HASTE
	_test_ways_in_the_dark()
	_test_purposes()
	_test_words(m)
	await _test_new_game(m)
	await _test_orders(m)
	await _test_switches(m)
	await _test_defeat(m)
	await _test_fallen_hero(m)
	await _test_game_from_a_file(m)
	await _test_thinking(m)
	await _test_given_up(m)
	await _test_back_to_title(m)
	await _test_program(m)
	Engine.time_scale = 1.0
	m.queue_free()
	await process_frame
	_clear_dir(SAVE_DIR)
	print("WATCH MODE SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _clear_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file in dir.get_files():
		dir.remove(file)
	for sub in dir.get_directories():
		_clear_dir(path.path_join(sub))
		dir.remove(sub)


## Runs frames until it is so; false after `seconds` of real time.
func _until(so: Callable, seconds: float = 40.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not so.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


# -------------------------------------------------------------------- a game

## The skeleton cave is dark: the way to the first lever has to be found all the same.
func _test_ways_in_the_dark() -> void:
	var eng := DogEngine.new()
	eng.init_data()
	eng.prepare_level(7, 1, false, 300)
	eng.deploy_level(false)
	var way := Ways.field(eng, [Vector2i(34, 38)], 0, 6)
	var heroes: Array = eng.state.entities.values().filter(
		func(f: Dictionary) -> bool: return str(f["kind"]) == "lead" and int(f["faction"]) == 0 and int(f["x"]) > 0)
	chk(eng.state.is_fogged(34, 38) and heroes.size() == 5, "cave: the lever lies in the dark, five heroes stand in it")
	chk(heroes.all(func(f: Dictionary) -> bool: return way[DogState.cell_idx(int(f["x"]), int(f["y"]))] < Ways.FAR), "cave: every hero finds a way to the lever")


## Why an order is given, on the first battlefield: Raven stands at 21/36, the place to go to is in the north.
func _test_purposes() -> void:
	print("--- What an order is for")
	var eng := DogEngine.new()
	Fixture.start(eng, 1)
	var purpose := Purpose.new(eng)
	var north := purpose.of({"action": "move", "unit_id": 9, "x": 21, "y": 33}, 9, {})
	chk(north["step"] == "march" and (north["goal"]["who"] as Array).has(9) and not north["goal"]["cells"].is_empty(), "to the north he advances to the place of the mission")
	chk(purpose.of({"action": "move", "unit_id": 9, "x": 21, "y": 33}, 9, {}, true)["step"] == "wait", "as long as the enemies are to come he only takes his place")
	var foe := int(eng.state.enemy_ids_by_slot[0])
	var strike := purpose.of({"action": "move", "unit_id": 9, "x": 21, "y": 33}, 9, {"action": "attack", "attacker_id": 9, "defender_id": foe})
	chk(strike["step"] == "strike" and strike["foe"] == foe, "a walk before an attack is made for it")
	eng.state.get_entity(foe)["le"] = 2
	chk(purpose.of({"action": "attack", "attacker_id": 9, "defender_id": foe}, 9, {})["step"] == "finish", "who is weak is finished off")


func _test_words(m: Node) -> void:
	var words: RefCounted = m.watch._words
	Fixture.start(m.dog_engine, 1)
	var why := {"goal": {"who": [9], "cells": [Vector2i(21, 6)], "opens": {}}, "step": "march", "foe": -1}
	var walk := {"action": "move", "unit_id": 9, "x": 21, "y": 33}
	chk(words.order(walk, 9, why) == "Raven rückt vor" and words.goal(9, why) == "den Ort im Norden erreichen", "the order and the plan in words: %s; %s" % [words.order(walk, 9, why), words.goal(9, why)])
	var man: int = m.dog_engine.state.get_entity(9)["unit_ids"][0] if not m.dog_engine.state.get_entity(9)["unit_ids"].is_empty() else 9
	chk(man == 9 or " rücken vor" in words.order(walk, man, why), "a squad is many")
	chk(words.order({"action": "advance"}, -1, {}).is_empty(), "to turn a page of the story is no order to anybody")
	Loc.set_mode(Loc.ENGLISH)
	chk(words.order(walk, 9, why) == "Raven advances" and words.goal(9, why) == "reach the place in the north", "in English, too")
	Loc.set_mode(Loc.GERMAN)


func _test_new_game(m: Node) -> void:
	print("--- From the title screen to the first battle")
	var eng: DogEngine = m.dog_engine
	m.title.watch_requested.emit()
	chk(m.watch.is_on() and m.title.in_dialogue(), "the title screen's button begins a new game with its dialogue")
	chk(m.watch_bar.visible, "the bar is shown")
	await _test_voice(m)
	chk(await _until(func() -> bool: return m.session.flow_state == Session.FLOW_RECRUIT), "the dialogue and the story go on by themselves")
	var gold := eng.state.gold
	Engine.time_scale = 4.0
	var shown := {}
	chk(await _until(func() -> bool:
		if m.story.mode == "recruit" and m.story.is_open():
			shown[m.story.recruiter()] = true
		return m.session.flow_state == Session.FLOW_EQUIP), "the recruit window is left")
	Engine.time_scale = HASTE
	var hirers: Array = eng.state.recruiters.filter(func(id: int) -> bool: return not eng.state.get_entity(id)["unit_ids"].is_empty())
	chk(hirers.size() > 1 and hirers.all(func(id: int) -> bool: return shown.has(id)), "the window turned to each of the %d leaders who hired somebody" % hirers.size())
	var men: int = eng.state.recruiters.map(func(id: int) -> int: return eng.state.get_entity(id)["unit_ids"].size()).reduce(func(a: int, b: int) -> int: return a + b)
	chk(men >= 5 and eng.state.gold < gold, "men have been hired: %d for %d gold" % [men, gold - eng.state.gold])
	chk(await _until(func() -> bool: return m.bridge.waiting_for() == "play"), "equipment, chapter and briefing pass, the battle begins")


## A page that is read aloud is turned a moment after the voice has ended, also when everything else goes fast.
func _test_voice(m: Node) -> void:
	await process_frame
	var text: String = m.title.dialogue_text()
	m.watch.set_speed(4.0)
	m.audio._speech._is_speaking = true
	await create_timer(40.0).timeout
	chk(m.title.dialogue_text() == text, "a page stays as long as a voice reads it")
	Engine.time_scale = 1.0
	m.audio._speech._is_speaking = false
	await create_timer(0.4).timeout
	chk(m.title.dialogue_text() == text, "... and a breath longer")
	chk(await _until(func() -> bool: return m.title.dialogue_text() != text, 2.0), "... then the next one comes")
	m.watch.set_speed(1.0)
	Engine.time_scale = HASTE


func _test_orders(m: Node) -> void:
	print("--- An order is shown, then carried out")
	var eng: DogEngine = m.dog_engine
	Engine.time_scale = 2.0
	chk(await _until(func() -> bool: return m.map_view.dog_input_mode == "MOVE"), "a figure that walks is chosen first, with the cells it can reach")
	var id: int = m.session.dog_selected_eid
	var from := Vector2i(int(eng.state.get_entity(id)["x"]), int(eng.state.get_entity(id)["y"]))
	chk(m.map_view.has_range(), "its range is lit")
	chk(await _until(func() -> bool: return m.session.sel_tile != from), "then the cursor goes to the target")
	var to: Vector2i = m.session.sel_tile
	chk(eng.state.get_entity(id)["x"] == from.x and eng.state.get_entity(id)["y"] == from.y, "the figure has not walked yet")
	chk(await _until(func() -> bool: return int(eng.state.get_entity(id)["acted"]) == 1), "then it walks")
	chk(Vector2i(int(eng.state.get_entity(id)["x"]), int(eng.state.get_entity(id)["y"])) == to, "to the cell that was shown")
	chk(not str(m.watch.info()["text"]).is_empty(), "the bar says what happens: %s" % m.watch.info()["text"])
	Engine.time_scale = HASTE
	chk(await _until(func() -> bool: return eng.state.round_num >= 3, 60.0), "round after round is played")


func _test_switches(m: Node) -> void:
	print("--- Pause, speed, taking over")
	var eng: DogEngine = m.dog_engine
	m.watch.pause(true)
	chk(await _until(func() -> bool: return not m.replay.is_busy()), "what moves comes to an end")
	var before := var_to_str(eng.state.entities).hash()
	await _frames(200)
	chk(var_to_str(eng.state.entities).hash() == before, "nothing happens during a pause")
	m.watch.pause(false)
	m.watch.set_speed(4.0)
	chk(m.watch.speed() == 4.0 and m.battle.speed == 4.0, "four times as fast, fights too")
	chk(await _until(func() -> bool: return var_to_str(eng.state.entities).hash() != before), "it goes on after the pause")
	chk(await _until(func() -> bool: return m.bridge.waiting_for() == "play"), "the player's round")
	m.watch.pause(true)
	var own: Dictionary = eng.state.get_entity(eng.state.recruiters[0])
	m.play_input.tile_left(int(own["x"]), int(own["y"]))
	chk(not m.action_menu.is_open(), "the watcher gives no orders")
	m.play_input.open_game_menu()
	chk(m.action_menu.is_open() and m.action_menu.info()["answers"].has("Selbst spielen"), "but opens the menu and can take over there")
	m.watch.pause(false)
	await _frames(200)
	chk(m.action_menu.is_open(), "a menu the watcher has opened stays open")
	m.action_menu.choose(m.action_menu.info()["answers"].find("Selbst spielen"))
	await _frames(2)
	chk(not m.watch.is_on() and not m.watch_bar.visible and m.watch.speed() == 1.0, "the player has taken over")
	m.play_input.tile_left(int(own["x"]), int(own["y"]))
	chk(m.action_menu.is_open(), "and gives orders again")
	m.action_menu.close()


func _test_defeat(m: Node) -> void:
	print("--- A lost mission")
	var eng: DogEngine = m.dog_engine
	m.watch.start()
	var style: int = eng.state.style
	chk(style != 0 and not m.watch.info()["note"].is_empty(), "the player has his own way in this campaign, and the bar names it: %s" % m.watch.info()["note"])
	eng.levels.lose("test")
	m.check_end()
	chk(m.session.flow_state == Session.FLOW_DEFEAT, "the defeat is shown")
	chk(await _until(func() -> bool: return m.session.flow_state == Session.FLOW_RECRUIT), "the mission begins again")
	chk(eng.state.level == 1 and eng.state.mustering, "as it was before it")
	chk(eng.state.style == style, "and he goes on in the same way")
	var first := eng.state.rng.state
	m.saveload.load_level_start(1)
	chk(eng.state.rng.state != first, "with other dice")
	m.watch.stop()


## A hero of the story is missed in all missions to come: the mission is tried again, but not for ever.
func _test_fallen_hero(m: Node) -> void:
	print("--- A fallen hero")
	var eng: DogEngine = m.dog_engine
	await _watch_first_battle(m)
	var dice := eng.state.rng.state
	eng.state.get_entity(9)["le"] = 0
	chk(await _until(func() -> bool: return m.session.flow_state == Session.FLOW_RECRUIT), "a hero has fallen in the battle: the mission begins again")
	chk("ist in Runde 1 gefallen" in m.watch.info()["text"] and m.watch._tries == 1, "the bar says why: %s" % m.watch.info()["text"])
	chk(await _until(func() -> bool: return m.bridge.waiting_for() == "play"), "the second try")
	chk(int(eng.state.get_entity(9)["le"]) > 0 and eng.state.rng.state != dice, "he lives, and the dice are others")
	await _frames(5)
	m.watch.forget()
	eng.state.get_entity(9)["le"] = 0
	eng.state.level_won = true
	m.check_end()
	chk(await _until(func() -> bool: return m.watch._tries == 2), "a victory without him is none")
	chk(await _until(func() -> bool: return m.bridge.waiting_for() == "play"), "the third try")
	await _frames(5)
	m.watch._tries = m.watch.TRIES_FOR_A_HERO
	eng.state.get_entity(9)["le"] = 0
	var round_num := eng.state.round_num
	chk(await _until(func() -> bool: return eng.state.round_num > round_num), "after %d tries it goes on without him" % m.watch.TRIES_FOR_A_HERO)
	m.watch.stop()


## A game from a file has no saved start of its mission: it begins again where the watching began.
func _test_game_from_a_file(m: Node) -> void:
	print("--- A fallen hero in a game from a file")
	var eng: DogEngine = m.dog_engine
	Fixture.start_app(m, 1)
	m.flow.begin_play()
	await Fixture.advance_until(m, func() -> bool: return m.bridge.waiting_for() == "play")
	eng.state.gold = 4321
	eng.state.round_num = 3
	DirAccess.remove_absolute(m.session.saves.level_path(m.session.campaign.id, 1))
	m.watch.start()
	await _frames(5)
	eng.state.get_entity(9)["le"] = 0
	eng.state.gold = 0
	chk(await _until(func() -> bool: return m.session.flow_state == Session.FLOW_NOTICE), "a page says why")
	chk(await _until(func() -> bool: return m.bridge.waiting_for() == "play"), "the battle goes on")
	chk(m.watch.is_on() and m.watch._tries == 1 and eng.state.gold == 4321 and eng.state.round_num == 3 and int(eng.state.get_entity(9)["le"]) > 0, "from where it was watched first")
	m.watch.stop()


## The first mission, up to the player's first order.
func _watch_first_battle(m: Node) -> void:
	Fixture.start_app(m, 1)
	m.watch.start()
	await _until(func() -> bool: return m.bridge.waiting_for() == "play")
	await _frames(5)


## Who plays may take his time; the watcher is told.
func _test_thinking(m: Node) -> void:
	await _watch_first_battle(m)
	var player: RefCounted = m.watch._player
	m.watch.forget()
	m.watch._player = SlowPlayer.new()
	await _until(func() -> bool: return m.watch.info()["text"] == "Überlegt…", 5.0)
	chk(m.watch.info()["text"] == "Überlegt…", "when the next order takes long the bar says so")
	m.watch._player = player
	chk(await _until(func() -> bool: return m.watch.info()["text"] != "Überlegt…"), "... until there is one")
	m.watch.stop()


## Nobody watches a battle that leads nowhere: when the player gives up the mission begins again.
func _test_given_up(m: Node) -> void:
	await _watch_first_battle(m)
	m.watch.forget()
	var player := SlowPlayer.new()
	player.gives_up = "no_way"
	m.watch._player = player
	chk(await _until(func() -> bool: return m.watch._tries == 1), "the player has given up: the mission begins again")
	chk(m.story.is_open() and m.story.mode == "notice" and "kein Weg mehr zum Ziel" in m.story.info()["text"] and "2. Versuch" in m.story.info()["text"],
		"... a page says why: %s" % m.story.info().get("text", ""))
	_test_reasons(m.dog_engine.state)
	m.watch.stop()


## What the page says about the other reasons.
func _test_reasons(st: DogState) -> void:
	var before := [st.game_over, st.lose_reason, st.round_num]
	st.round_num = 15
	chk(RetryWords.reason(st, ["Berettar"], "") == "Berettar ist in Runde 15 gefallen.", "a fallen hero is named")
	chk(RetryWords.reason(st, ["Cerano", "Armitas", "Berettar"], "") == "Cerano, Armitas und Berettar sind in Runde 15 gefallen.", "... and so are several")
	for reason: String in RetryWords.GIVEN_UP:
		chk(RetryWords.reason(st, [], reason).ends_with("."), "%s: %s" % [reason, RetryWords.reason(st, [], reason)])
	st.game_over = true
	for reason: String in ["Skarla died", "Cave collapsed", "Round limit (60) reached", "Mission failed"]:
		st.lose_reason = reason
		chk(RetryWords.reason(st, [], "") != "" and not reason in RetryWords.reason(st, [], ""), "%s: %s" % [reason, RetryWords.reason(st, [], "")])
	st.game_over = before[0]
	st.lose_reason = before[1]
	st.round_num = before[2]


## A player who never knows what to do.
class SlowPlayer extends "res://src/play/WatchedPlayer.gd":
	var gives_up := ""

	func begin_mission(_tries: int) -> void:
		gives_up = ""

	func given_up() -> String:
		return gives_up


## Whatever the player who plays is doing at that moment: on the title screen there is nothing left to watch.
func _test_back_to_title(m: Node) -> void:
	print("--- Back to the title screen")
	for is_paused: bool in [false, true]:
		Fixture.start_app(m, 1)
		m.watch.start()
		await _until(func() -> bool: return m.map_view.dog_input_mode == "MOVE")
		chk(m.watch_bar.visible, "the computer plays")
		m.watch.pause(is_paused)
		m.play_input.leave_to_title()
		m.action_menu.choose(m.action_menu.info()["answers"].find("Ohne Speichern"))
		chk(m.title.visible and not m.watch.is_on() and not m.watch_bar.visible, "the title screen without the bar%s" % (", from a pause" if is_paused else ""))
		await _frames(50)
		chk(m.title.visible and not m.title.in_dialogue() and not m.watch_bar.visible, "and it stays so")


# ----------------------------------------------------------------- a program

func _test_program(m: Node) -> void:
	print("--- A program plays, a person watches")
	var api := AgentAPI.new()
	api.app = m.bridge
	var eng: DogEngine = m.dog_engine
	Fixture.start_app(m, 1)
	await _until(func() -> bool:
		if m.bridge.waiting_for() != "play":
			m.bridge.advance()
		return m.bridge.waiting_for() == "play")
	var on := _post(api, {"action": "watch", "speed": 2})
	chk(on["ok"] and m.watch.program() != null and m.watch.speed() == 2.0, "the program switches it on")
	chk(not _post(api, {"action": "watch", "speed": 3})["ok"], "only the known speeds")
	var refused: Dictionary = await _show(api, {"action": "move", "unit_id": 80, "x": 1, "y": 1})
	chk(not refused["ok"] and "not the player's" in refused["error"] or "no figure" in refused["error"], "a wrong order is refused at once")
	var hero := eng.state.get_entity(9)
	var to: Vector2i = eng.reachable_cells(9)[0]
	var from := Vector2i(int(hero["x"]), int(hero["y"]))
	Engine.time_scale = 4.0
	var request := api.handle_request("POST", "/api/act", JSON_HEADERS, JSON.stringify({"action": "move", "unit_id": 9, "x": to.x, "y": to.y, "say": "Raven geht voran"}))
	chk(request.has("job") and Vector2i(int(hero["x"]), int(hero["y"])) == from, "an order is not carried out at once")
	await _until(func() -> bool: return m.map_view.dog_input_mode == "MOVE")
	chk(m.session.dog_selected_eid == 9 and m.watch.info()["text"] == "Raven geht voran", "it is shown, with what the program says to it")
	var answer: Dictionary = await _finish(request)
	hero = eng.state.get_entity(9)
	chk(answer["ok"] and answer["waiting_for"] == "play" and Vector2i(int(hero["x"]), int(hero["y"])) == to, "the answer comes when it has been seen")
	chk(answer.has("path") and answer.has("events"), "with the order's own answer and the events")
	Engine.time_scale = HASTE
	answer = await _show(api, {"action": "end_turn", "state": true})
	chk(answer["ok"] and answer["waiting_for"] == "play" and answer["state"]["round"] == 2, "the end of the turn is answered at the next round, with the state")
	await _show(api, {"action": "title"})
	chk(m.watch.program() != null and not m.watch_bar.visible, "on the title screen the program has no bar")
	await _show(api, {"action": "start_level", "level": 1})
	chk(m.watch_bar.visible, "in the next game it has")
	_post(api, {"action": "watch", "on": false})
	chk(not m.watch.is_on() and not api.handle_request("POST", "/api/act", JSON_HEADERS, JSON.stringify({"action": "suspend", "unit_id": 9})).has("job"), "switched off, answers come at once again")
	api.free()


func _post(api: Node, cmd: Dictionary) -> Dictionary:
	return JSON.parse_string((api.handle_request("POST", "/api/act", JSON_HEADERS, JSON.stringify(cmd))["body"] as PackedByteArray).get_string_from_utf8())


func _show(api: Node, cmd: Dictionary) -> Dictionary:
	return await _finish(api.handle_request("POST", "/api/act", JSON_HEADERS, JSON.stringify(cmd)))


func _finish(request: Dictionary) -> Dictionary:
	var out: Array = [{}]
	await _until(func() -> bool:
		out[0] = request["job"].call()
		return not out[0].is_empty())
	return {} if out[0].is_empty() else JSON.parse_string((out[0]["body"] as PackedByteArray).get_string_from_utf8())
