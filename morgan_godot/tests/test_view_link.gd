## The link to the 3D view (src/app/ViewLink.gd), with a view that only notes what it is told: what it gets at which
## moment, that the game waits for it, and that everything the player does through it has its effect.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const SAVE_DIR := "user://test_view_saves/"

var passed := 0
var failed := 0


## A view that has shown every event at once, unless it is told to be slow.
class View:
	var link: RefCounted
	var got: Array = []
	var slow := false

	func take(text: String) -> void:
		var message: Dictionary = JSON.parse_string(text)
		got.append(message)
		if message["type"] == "event" and not slow:
			say({"type": "shown", "n": message["n"]})

	func say(message: Dictionary) -> void:
		link.receive(JSON.stringify(message))

	## The messages of a type, all or the last one.
	func all(type: String) -> Array:
		return got.filter(func(m: Dictionary) -> bool: return m["type"] == type)

	func last(type: String) -> Dictionary:
		var found := all(type)
		return {} if found.is_empty() else found[-1]

	func events(type: String = "") -> Array:
		return all("event").map(func(m: Dictionary) -> Dictionary: return m["event"]).filter(
			func(ev: Dictionary) -> bool: return type.is_empty() or ev["type"] == type)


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
	var view := View.new()
	await _test_stage(m, view)
	await _test_orders(m, view)
	await _test_windows(m, view)
	await _test_turn(m, view)
	await _test_spell_choices(m, view)
	await _test_waiting(m, view)
	await _test_talk_before_a_fight(m, view)
	await _test_out_of_the_fog(m, view)
	await _test_flood(m, view)
	await _test_audio(m, view)
	await _test_model(m, view)
	await _test_loss(m, view)
	GraphicsMode.look = GraphicsMode.Look.ORIGINAL
	m.queue_free()
	await process_frame
	_clear_dir(SAVE_DIR)
	print("VIEW LINK SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _frames(n: int = 3) -> void:
	for _i in n:
		await process_frame


## Runs frames until the game waits for the player, and closes the windows on the way as the view would.
func _until_play(m: Node, view: View) -> bool:
	var answered := view.all("window").size()
	for _i in 6000:
		await process_frame
		if m.bridge.waiting_for() == "play" and not m.view.is_showing():
			await _frames()
			return true
		var windows := view.all("window")
		if windows.size() > answered and not windows[-1]["window"].is_empty():
			view.say({"type": "order", "name": "advance"})
		answered = windows.size()
	return false


func _test_stage(m: Node, view: View) -> void:
	print("-- when the view is on stage")
	m.toggle_graphics_mode()
	chk(not m.view.is_available() and not m.title.offers_looks and not GraphicsMode.is_modern(), "Without a view there is only the original look")
	view.link = m.view
	m.view.open(view.take)
	m.toggle_graphics_mode()
	chk(GraphicsMode.is_modern(), "With a view there is a second one")
	m.flow.start_mission(1)
	await _frames()
	chk(view.got.is_empty(), "A view that is not loaded is told nothing")
	view.say({"type": "loaded"})
	await _frames()
	var map := view.last("map")
	var tiles := Marshalls.base64_to_raw(map.get("tiles", ""))
	var st: DogState = m.dog_engine.state
	chk(map.get("level", 0) == 1 and tiles == st.map_grid, "The map comes while the player still recruits")
	chk(map["terrain"][str(st.get_tile(20, 30))]["foot"].size() == 2, "... with the terrain of its tiles")
	chk(map["light"]["time"] == m.dog_engine.data.levels_by_id[1]["light"]["time"], "... and the light over it")
	chk(view.all("stage").is_empty(), "... but the game's own picture stays on screen")
	await Fixture.advance_until(m, func() -> bool: return m.session.flow_state == "play", 60)
	await _frames()
	chk(m.view.is_on_stage() and view.last("stage").get("on") == true, "In the battle the view is on stage")
	chk(not RenderingServer.render_loop_enabled, "... and the game draws nothing")
	m.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	chk(not paused, "The canvas has lost the focus to the view: no pause")
	view.say({"type": "rest", "on": true})
	chk(paused, "The view says when the player has left")
	view.say({"type": "rest", "on": false})
	chk(not paused and not RenderingServer.render_loop_enabled, "... and has come back")
	chk(await _until_play(m, view), "The opening scenes play through the view")
	chk(not view.all("window").filter(func(w: Dictionary) -> bool: return w["window"].get("kind") == "dialogue").is_empty(), "... with their dialogues")
	var state := view.last("state")
	var raven: Dictionary = state["figures"].filter(func(f: Dictionary) -> bool: return f["id"] == 9)[0]
	chk(state["waiting_for"] == "play" and raven["look"] == "ol0" and raven["side"] == "own", "Then it knows the figures and that the player is next")


func _test_orders(m: Node, view: View) -> void:
	print("-- what the player does")
	view.say({"type": "ask", "id": 1, "unit": 9})
	await _frames()
	var choices: Dictionary = view.last("answer")["answer"]
	chk(view.last("answer")["id"] == 1 and choices["reachable_cells"].size() > 5 and choices["command"].size() > 5, "The view asks what a figure can do")
	var to: Array = choices["reachable_cells"][0]
	chk(choices["area"].size() > choices["reachable_cells"].size(), "... with the cells it can only pass")
	view.say({"type": "way", "id": 7, "unit": 9, "x": to[0], "y": to[1]})
	view.say({"type": "way", "id": 8, "unit": 9, "x": 1, "y": 1})
	await _frames()
	var ways: Array = view.all("answer").slice(-2)
	chk(ways[0]["ok"] and ways[0]["answer"]["path"][-1] == [to[0], to[1]] and not ways[1]["ok"], "The way to a cell, none to one out of reach")
	view.got.clear()
	view.say({"type": "act", "id": 2, "action": "move", "unit_id": 9, "x": to[0], "y": to[1]})
	await _until_play(m, view)
	var walk: Dictionary = view.events("move")[0]
	chk(view.last("answer")["ok"] and [int(walk["path"][-1][0]), int(walk["path"][-1][1])] == [int(to[0]), int(to[1])], "A move is answered and its walk shown")
	var raven: Dictionary = view.last("state")["figures"].filter(func(f: Dictionary) -> bool: return f["id"] == 9)[0]
	chk(raven["x"] == to[0] and raven["y"] == to[1] and raven["acted"] == 1, "The state after it has the figure at its new place")
	view.say({"type": "act", "id": 3, "action": "move", "unit_id": 9, "x": to[0], "y": to[1]})
	await _frames()
	chk(not view.last("answer")["ok"] and not str(view.last("answer")["answer"]["error"]).is_empty(), "A second move is refused with the reason")


## A spell with a target, whatever the leader has learned so far.
func _test_spell_choices(m: Node, view: View) -> void:
	print("-- the targets of a spell")
	view.slow = false
	m.flow.start_mission(4)
	await Fixture.advance_until(m, func() -> bool: return m.session.flow_state == "play", 60)
	await _until_play(m, view)
	var eng: DogEngine = m.dog_engine
	var caster: Dictionary = m.player_leaders().map(eng.state.get_entity).filter(func(l: Dictionary) -> bool:
		return range(eng.data.spells.size()).any(func(sid: int) -> bool:
			return eng.leader_spell_max_st(l, sid) > 0 and int(eng.data.get_spell(sid)["target_mode"]) != eng.rules.TARGET_SELF))[0]
	caster["mp"] = 99
	caster["acted"] = 0
	view.say({"type": "ask", "id": 5, "unit": caster["id"]})
	await _frames()
	var spells: Array = view.last("answer")["answer"].get("castable_spells", [])
	chk(spells.any(func(s: Dictionary) -> bool: return s.has("target_cells") and not s["target_cells"].is_empty()), "%s sees where the spells can go" % caster["name"])
	chk(spells.all(func(s: Dictionary) -> bool: return s["strikes"].size() == 3 and s["strikes"][0].any(func(c: Array) -> bool: return c[0] == 0 and c[1] == 0)), "... and what they strike")


func _test_windows(m: Node, view: View) -> void:
	print("-- windows")
	view.say({"type": "order", "name": "menu"})
	await _frames()
	var menu: Dictionary = view.last("window")["window"]
	chk(menu.get("kind") == "choice" and menu["answers"].size() == 8, "The game menu comes as a question (%s)" % str(menu.get("answers")))
	view.say({"type": "order", "name": "choose", "answer": 0})
	await _frames()
	chk(m.overlays.mode == "save_extras" and not m.view.is_on_stage() and RenderingServer.render_loop_enabled, "The list of saves is the game's own window")
	m.overlays.close()
	await _frames()
	chk(m.view.is_on_stage() and not view.all("state").is_empty(), "After it the view is back")
	view.say({"type": "order", "name": "menu"})
	await _frames()
	view.say({"type": "order", "name": "choose", "answer": 2})
	await _frames()
	chk(not GraphicsMode.is_modern() and view.last("stage")["on"] == false, "The game menu changes the look")
	m.toggle_graphics_mode()
	var told := view.all("window").size()
	await _frames()
	chk(view.last("stage")["on"] and view.all("window").size() == told, "Back on stage the view has no window open, unless it is told of one")
	view.say({"type": "order", "name": "menu"})
	await _frames()
	chk(view.last("window")["window"].get("kind") == "choice", "... and the game menu opens again")
	view.say({"type": "order", "name": "choose", "answer": menu["answers"].size() - 1})
	await _frames()
	view.say({"type": "order", "name": "info", "unit": 9})
	await _frames()
	var info: Dictionary = view.last("window")["window"]
	chk(info.get("kind") == "info" and info["values"]["name"] == "Raven" and not info["lines"].is_empty(), "The information on a leader")
	view.say({"type": "order", "name": "advance"})
	await _frames()
	chk(view.last("window")["window"].is_empty(), "A closed window is gone")
	m.dog_engine.state.set_tile(5, 5, 77)
	m.refresh()
	await _frames()
	chk(view.last("tiles")["tiles"] == [[5.0, 5.0, 77.0]], "Only the tiles that change are told")


## Somebody appears, speaks, and the turn goes on without a pause: the view hears that the window has closed before it
## gets the next event.
func _test_talk_before_a_fight(m: Node, view: View) -> void:
	print("-- a dialogue in the middle of a turn")
	view.slow = false
	m.view.reset()
	m.view._map = ""
	m.flow.start_mission(1)
	await Fixture.advance_until(m, func() -> bool: return m.session.flow_state == "play", 60)
	await _frames()
	chk(m.view.is_opening(), "A new battlefield has to be shown first")
	view.say({"type": "arrived"})
	await _until_play(m, view)
	view.say({"type": "opened"})
	chk(not m.view.is_opening(), "... which the view tells")
	view.got.clear()
	view.slow = true
	m.replay._enqueue([{"type": "stseq", "key": "stseq1"}, {"type": "quake", "duration": 0.1}, {"type": "quake", "duration": 0.1}])
	m.replay.step()
	await _frames()
	chk(view.last("window").get("window", {}).get("kind") == "dialogue", "The dialogue is on screen")
	chk(m.view.is_opening(), "... but the view may still have to come to rest")
	view.say({"type": "opened"})
	await _frames()
	chk(not m.view.is_opening(), "... until it says that the window is open")
	while m.overlays.is_open():
		m.bridge.advance()
	var types: Array = view.got.filter(func(g: Dictionary) -> bool: return g["type"] in ["window", "event"]).map(
		func(g: Dictionary) -> String: return "closed" if g["type"] == "window" and g["window"].is_empty() else g["type"])
	chk(types.has("event") and types.find("closed") >= 0 and types.find("closed") < types.find("event"), "The window closes before the next event comes: %s" % str(types))
	view.slow = false
	view.say({"type": "shown", "n": m.view._sent})
	await _frames(20)


## The cave of the skeletons: who comes out of the fog, or strikes from it, comes with the event that shows it.
func _test_out_of_the_fog(m: Node, view: View) -> void:
	print("-- figures the view does not know yet")
	m.view.reset()
	m.view._map = ""
	m.flow.start_mission(7)
	await Fixture.advance_until(m, func() -> bool: return m.session.flow_state == "play", 60)
	view.say({"type": "arrived"})
	await _until_play(m, view)
	var st: DogState = m.dog_engine.state
	var known: Array = view.last("state")["figures"].map(func(f: Dictionary) -> int: return int(f["id"]))
	var hidden: Dictionary = st.entities.values().filter(func(e: Dictionary) -> bool:
		return int(e["le"]) > 0 and int(e["x"]) >= 0 and not known.has(int(e["id"])))[0]
	var raven := st.get_entity(9)
	var here := [int(hidden["x"]), int(hidden["y"])]
	var there := [int(raven["x"]), int(raven["y"])]
	view.got.clear()
	m.view.show_event({"type": "move", "eid": hidden["id"], "path": [here, here], "area": []})
	m.view.show_event({"type": "move", "eid": hidden["id"], "path": [here, there], "area": []})
	m.view.show_event({"type": "attack", "att_id": hidden["id"], "def_id": 9, "x": there[0], "y": there[1], "lit": []})
	var moves := view.events("move")
	chk(not moves[0].has("who"), "Nothing is told of a walk under the fog")
	chk(moves[1]["who"].size() == 1 and int(moves[1]["who"][0]["id"]) == int(hidden["id"]) and moves[1]["who"][0].has("look"), "Who walks into sight comes with the walk")
	chk(view.events("attack")[0]["who"].size() == 2, "... and who strikes from the fog with the attack")
	st.set_tile(18, 3, 6)
	st.enemy_phase = 10
	st.events.clear()
	m.dog_engine.levels.run_level_events_post_ai(7)
	chk(st.events.any(func(ev: Dictionary) -> bool: return ev["type"] == "quake" and float(ev.get("duration", 0.0)) > 0.0), "The earth trembles for a time, not for ever")
	st.events.clear()


## The valley that is flooded a little more each round: the water comes when the enemies have moved, for the view as an
## event, on the map of the original look at the same moment.
func _test_flood(m: Node, view: View) -> void:
	print("-- the land changes")
	m.view.reset()
	view.got.clear()
	m.view._map = ""
	m.flow.start_mission(5)
	await Fixture.advance_until(m, func() -> bool: return m.session.flow_state == "play", 60)
	await _frames()
	var sights: Array = view.last("state")["sights"]
	chk(sights.size() == 3 and sights[0]["name"] == "Felswurm" and sights[2]["is_place"], "What is worth a look comes with the new battlefield (%s)" % str(sights))
	view.say({"type": "arrived"})
	await _until_play(m, view)
	chk(not view.last("state").has("sights"), "... and only then")
	view.got.clear()
	var before: PackedByteArray = m.dog_engine.state.map_grid.duplicate()
	var shown := []
	m.replay.event_played.connect(func(ev: Dictionary) -> void: shown.append([ev["type"], m.map_view.tiles_shown() == before]))
	view.say({"type": "order", "name": "end_turn"})
	await _until_play(m, view)
	var kinds: Array = view.events().map(func(ev: Dictionary) -> String: return ev["type"])
	chk(kinds.count("land") == 1 and kinds.find("land") > kinds.rfind("move"), "The water comes when the enemies have moved (%s)" % str(kinds))
	var flood: Dictionary = view.events("land")[0]
	chk(flood["heard"] == ["flood"] and flood["tiles"].size() > 3 and view.all("tiles").is_empty(), "The view hears of it once, and that it is water (%d tiles)" % flood["tiles"].size())
	chk(shown.all(func(one: Array) -> bool: return one[1] == (one[0] != "land")) or shown[-1][0] != "land", "Until then the map is shown as it was (%s)" % str(shown))


func _test_audio(m: Node, view: View) -> void:
	print("-- music and sound")
	chk(m.audio.sound_enabled and m.audio.music_enabled, "Both are on")
	view.say({"type": "order", "name": "sound"})
	view.say({"type": "order", "name": "music"})
	await _frames()
	chk(not m.audio.sound_enabled and not m.audio.music_enabled and view.last("audio")["sound"] == false, "It turns both off")
	m.audio.play("sword")
	chk(not m.audio._battle_player.playing, "Then no sound is heard")
	var kept := ConfigFile.new()
	kept.load(SAVE_DIR.path_join(AudioFX.SWITCHES))
	chk(kept.get_value("audio", "music") == false and kept.get_value("audio", "sound") == false, "The choice is kept")
	m.audio_buttons.sound_pressed.emit()
	m.audio_buttons.music_pressed.emit()
	await _frames()
	chk(m.audio.sound_enabled and m.audio.music_enabled and view.last("audio")["music"] == true, "The buttons of the original look turn them on again")


func _test_model(m: Node, view: View) -> void:
	print("--- The talk with a language model")
	m.model_chat.reply("Ich gehe nach Norden.")
	m.model_memory.learn("Stay together.", "", 0)
	await _frames()
	var talk := view.last("talk")
	chk(talk["lines"][-1] == {"kind": "reply", "text": "Ich gehe nach Norden.", "when": ""} and talk["lessons"][-1]["text"] == "Stay together.", "the view gets what has been said and learned")
	var told := view.all("talk").size()
	await _frames()
	chk(view.all("talk").size() == told, "once")
	view.say({"type": "order", "name": "forget", "number": talk["lessons"][-1]["number"]})
	await _frames()
	chk(m.model_memory.lessons.is_empty() and view.last("talk")["lessons"].is_empty(), "a lesson is deleted there")
	view.say({"type": "order", "name": "say", "text": "Niemand hört das."})
	await _frames()
	chk(not m.model_chat.has_news(), "without a language model that plays there is nobody to talk to")


func _test_loss(m: Node, view: View) -> void:
	print("-- the graphics card drops the picture")
	m.flow.start_mission(1)
	await Fixture.advance_until(m, func() -> bool: return m.session.flow_state == "play", 60)
	await _until_play(m, view)
	view.slow = true
	view.say({"type": "order", "name": "end_turn"})
	for _i in 600:
		if not m.view.is_showing():
			await process_frame
	view.say({"type": "lost"})
	await _frames()
	chk(not m.view.is_on_stage() and not m.view.is_showing() and RenderingServer.render_loop_enabled, "The game shows the battle itself and does not wait")
	view.slow = false
	view.got.clear()
	view.say({"type": "loaded"})
	var goes_on := await _until_play(m, view)
	var types := view.got.map(func(g: Dictionary) -> String: return str(g["type"]))
	chk(types.slice(0, 2) == ["map", "stage"] and m.view.is_on_stage(), "Another view gets everything anew (%s)" % str(types.slice(0, 6)))
	chk(goes_on and types.has("state"), "... and the battle goes on in it")


func _test_turn(m: Node, view: View) -> void:
	print("-- a round and a fight")
	var st: DogState = m.dog_engine.state
	var raven := st.get_entity(9)
	var at := Vector2i(int(raven["x"]), int(raven["y"]))
	m.dog_engine.armies.activate_enemy_slot(0, at.x, at.y - 6)
	m.refresh()
	await _frames()
	chk(view.last("state")["figures"].any(func(f: Dictionary) -> bool: return f["id"] == 80 and f["side"] == "enemy"), "An enemy appears")
	view.got.clear()
	view.say({"type": "order", "name": "end_turn"})
	await _until_play(m, view)
	chk(st.round_num == 2, "The round ends")
	var types := view.got.map(func(g: Dictionary) -> String: return "turn" if g.get("enemy_turn", false) else str(g["type"]))
	chk(types.has("turn") and types.find("turn") < types.find("event"), "The view knows whose turn it is before it sees the first of it")
	var enemy := st.get_entity(80)
	at = Vector2i(int(raven["x"]), int(raven["y"]))
	for side: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if st.figure_at(at.x + side.x, at.y + side.y) == 0:
			st.remove_entity_from_grid(int(enemy["id"]))
			st.place_entity(enemy, at.x + side.x, at.y + side.y)
			break
	view.got.clear()
	view.say({"type": "act", "id": 4, "action": "attack", "attacker_id": 9, "defender_id": enemy["id"]})
	await _until_play(m, view)
	chk(view.last("answer")["ok"], "Raven attacks (%s)" % str(view.last("answer")["answer"].get("error", "")))
	var report: Dictionary = view.events("battle")[0]["report"]
	chk([int(report["left"]["id"]), int(report["right"]["id"])].has(9) and report["fight"].has("coins"), "The fight comes with both sides and its course")
	chk(not m.battle.visible, "The game's battle screen is over when the view has shown it")
	chk(not view.events("battle")[0].has("course"), "The view shows it on the map")
	await _test_battle_screen(m, view)


func _test_battle_screen(m: Node, view: View) -> void:
	view.say({"type": "order", "name": "menu"})
	await _frames()
	var answers: Array = view.last("window")["window"]["answers"]
	var fights := answers.find("Kämpfe: auf der Karte")
	view.say({"type": "order", "name": "choose", "answer": fights})
	await _frames()
	answers = view.last("window")["window"]["answers"]
	chk(fights >= 0 and answers[fights] == "Kämpfe: Kampfbild", "The game menu offers a battle screen and stays open")
	GraphicsMode.has_battle_screen = false
	GraphicsMode.read(m.save_dir, true)
	chk(GraphicsMode.has_battle_screen, "The choice is kept")
	view.say({"type": "order", "name": "choose", "answer": answers.size() - 1})
	await _frames()
	view.got.clear()
	m.battle.play(Fixture.battle_report())
	await _frames()
	var course: Dictionary = view.events("battle")[0].get("course", {})
	chk(course.get("frames", 0) > 0 and not course["left"].is_empty(), "Then the course of a fight comes with it")
	await _until_play(m, view)
	m.toggle_battle_screen()


func _test_waiting(m: Node, view: View) -> void:
	print("-- the game waits for the view")
	view.slow = true
	view.got.clear()
	view.say({"type": "order", "name": "end_turn"})
	for _i in 600:
		if view.all("event").is_empty():
			await process_frame
	await _frames(40)
	chk(view.all("event").size() == 1 and m.view.is_showing(), "While an event is shown nothing goes on (%d)" % view.all("event").size())
	view.say({"type": "shown", "n": view.last("event")["n"]})
	await _frames()
	chk(view.all("event").size() == 2, "Then the next one comes")
	view.slow = false
	view.say({"type": "shown", "n": view.last("event")["n"]})
	await _until_play(m, view)
	chk(view.events("move").size() > 3, "The computer's turn is shown (%d walks)" % view.events("move").size())
	m.flow.show_title()
	await _frames()
	chk(not m.view.is_on_stage() and not m.view.is_showing(), "On the title screen nothing waits")


func _clear_dir(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(path)
