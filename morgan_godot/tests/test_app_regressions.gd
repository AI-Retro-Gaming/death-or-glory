## Regression tests for the game shell (src/Main.gd + src/app/*): saves,
## campaign flow, defeat, battle screen, agent API checks, rewards and input.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")
const SaveGames := preload("res://src/app/SaveGames.gd")
const SaveCodec := preload("res://src/app/SaveCodec.gd")
const Campaign := preload("res://src/app/Campaign.gd")
const AgentAPI := preload("res://src/app/AgentAPI.gd")
const SAVE_DIR := "user://test_app_saves/"

var passed := 0
var failed := 0
var fin_count := 0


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
	chk(m.dog_api == null, "No API server is opened in tests")
	chk(m.session.flow_state == "title" and m.title._state == "INTRO", "The game starts with the intro")
	m.flow.show_title()
	chk(m.title._state == "MENU", "Coming back to the title shows the menu")

	await _test_save_roundtrip(m)
	await _test_bad_saves(m)
	await _test_v3_save(m)
	await _test_save_files(m)
	await _test_level_start_saves(m)
	await _test_campaign_progression(m)
	await _test_defeat(m)
	await _test_battle_skip(m)
	await _test_api(m)
	await _test_api_agent(m)
	await _test_notices_and_drops(m)
	await _test_input_rules(m)
	await _test_game_menu(m)
	await _test_spell_window(m)
	await _test_walks(m)
	await _test_spell_and_death_pictures(m)
	await _test_command_mark(m)
	await _test_shown_bonus(m)
	await _test_promotion_window(m)
	await _test_late_dialogue(m)
	await _test_fog(m)
	await _test_submap_and_bardolo(m)
	await _test_quake(m)
	await _test_equipment_names(m)
	await _test_equipment_mouse(m)
	_test_rest(m)

	m.queue_free()
	await process_frame
	_clear_dir(SAVE_DIR)
	print("APP REGRESSION SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


## Steps battle screens, dialogues, reward windows and the replay until the map is free.
func _drain(m: Node) -> void:
	await Fixture.advance_until(m, func() -> bool: return not m.is_input_locked())


## Steps the story and equipment windows until the flow state is reached.
func _advance_to(m: Node, flow: String) -> bool:
	return await Fixture.advance_until(m, func() -> bool: return m.session.flow_state == flow, 60)


func _start(m: Node, level: int) -> void:
	Fixture.start_app(m, level)
	await _drain(m)


func _test_save_roundtrip(m: Node) -> void:
	print("-- save round-trip after L7 switches and chest")
	await _start(m, 7)
	var eng: DogEngine = m.dog_engine
	var raven := eng.state.get_entity(9)
	eng.levels.check_on_move_triggers(raven, 34, 38)
	eng.levels.check_on_move_triggers(raven, 23, 26)
	eng.levels.check_on_move_triggers(raven, 11, 19)
	m.after_action()
	await _drain(m)
	var door := eng.state.get_tile(20, 29)
	var exit_t := eng.state.get_tile(18, 3)
	var chest := eng.state.get_tile(11, 19)
	var stage2 := eng.state.stage2
	var gold := eng.state.gold
	var rng_state := eng.state.rng.state
	eng.state.party_bag = [3, 5]
	var sr: Dictionary = m.saveload.save_slot(0)
	chk(bool(sr.get("ok", false)), "save_slot(0) writes during play (%s)" % str(sr.get("error", "")))
	var rf := SaveGames.read_file(m.session.saves.slot_path(0))
	chk(bool(rf.get("ok", false)) and str((rf.get("data", {}) as Dictionary).get("format", "")) == "dog_save_v4", "Slot file is dog_save_v4 JSON")
	chk(not (rf.get("data", {}) as Dictionary).has("party_bag") and str(((rf.get("data", {}) as Dictionary).get("state", {}) as Dictionary).get("party_bag", [])) in ["[3, 5]", "[3.0, 5.0]"], "The party bag is saved inside the state")

	await _start(m, 1)
	m.map_view.dog_input_mode = "SPELL"
	m.session.pending_spell = {"caster_id": 9, "spell_id": 1, "st": 1}
	var lr: Dictionary = m.saveload.load_slot(0)
	await _drain(m)
	eng = m.dog_engine
	chk(bool(lr.get("ok", false)) and eng.state.level == 7 and m.session.flow_state == "play", "load_slot(0) restores level 7 in play (flow=%s)" % m.session.flow_state)
	chk(eng.state.get_tile(20, 29) == door and eng.state.get_tile(18, 3) == exit_t and eng.state.get_tile(11, 19) == chest,
		"Switched door/exit/chest tiles survive the JSON round-trip (door %x exit %d chest %x)" % [eng.state.get_tile(20, 29), eng.state.get_tile(18, 3), eng.state.get_tile(11, 19)])
	chk(eng.state.stage2 == stage2 and eng.state.gold == gold, "stage2 and gold survive (stage2=%d gold=%d)" % [eng.state.stage2, eng.state.gold])
	chk(eng.state.rng.state == rng_state, "RNG state survives the round-trip")
	chk(eng.state.party_bag == [3, 5], "Party bag survives (%s)" % str(eng.state.party_bag))
	chk(m.map_view.dog_input_mode == "IDLE" and m.session.pending_spell.is_empty(), "Load resets the input mode and pending spell")
	var uids: Array = eng.state.get_entity(9).get("unit_ids", [])
	chk(not uids.is_empty() and typeof(uids[0]) == TYPE_INT and eng.state.entities.has(uids[0]), "Loaded unit ids are ints that resolve to entities")
	var g0 := eng.state.gold
	eng.levels.check_on_move_triggers(eng.state.get_entity(9), 11, 19)
	chk(eng.state.gold == g0, "Opened chest cannot be looted again after loading (+%d)" % (eng.state.gold - g0))
	var et: Dictionary = m.replay.end_turn()
	chk(bool(et.get("ok", false)), "end_turn works after loading")
	await _drain(m)


func _test_bad_saves(m: Node) -> void:
	print("-- unknown and corrupt saves")
	var lvl: int = m.dog_engine.state.level
	var cases := {
		"not json at all {": "corrupt",
		"[1, 2, 3]": "corrupt",
		JSON.stringify({"format": "dog_save_v2", "level": 3, "entities": {}}): "unsupported",
		JSON.stringify({"format": "dog_save_v3"}): "no game state",
		JSON.stringify({"format": "dog_save_v4"}): "no game state",
		JSON.stringify({"format": "dog_save_v4", "state": {"level": 2}}): "incomplete",
		JSON.stringify({"format": "dog_save_v3", "state": {"level": 2}}): "incomplete",
	}
	for text in cases:
		var f := FileAccess.open(m.session.saves.slot_path(1), FileAccess.WRITE)
		f.store_string(text)
		f.close()
		var r: Dictionary = m.saveload.load_slot(1)
		chk(not bool(r.get("ok", true)) and str(r.get("error", "")).contains(str(cases[text])),
			"Rejected save (%s): %s" % [cases[text], str(r.get("error", ""))])
	chk(m.dog_engine.state.level == lvl and m.session.flow_state == "play", "Rejected loads leave the running game untouched")
	chk(int(m.saveload.slot_levels()[1]) == 0, "Unusable slot is listed as empty")
	var last := SaveGames.SLOT_COUNT - 1
	chk(last == 19 and bool(m.saveload.save_slot(last).get("ok", false)) and int(m.saveload.slot_levels()[last]) == lvl,
		"Slot 20 takes a save (%s)" % str(m.saveload.slot_levels()))
	m.overlays.open_save_extras(true, false, m.saveload.slot_levels(), m.saveload.chapter_rows(), false, 1, "LOAD")
	for i in range(last):
		m.overlays._move_list_focus(1)
	await process_frame
	var rects: Array = m.overlays._hotspots.filter(func(h: Dictionary) -> bool: return (h["rect"] as Rect2).position.x == 76.0)
	chk(m.overlays._se_sub_focus == last and rects.size() == 6, "The list of slots scrolls to the last one (%d rows shown)" % rects.size())
	m.overlays.hide_now()


## Saves to take away: the binary form, and the row for a file in the lists of the slots.
func _test_save_files(m: Node) -> void:
	print("-- saves as files")
	await _start(m, 4)
	var st := func() -> String: return JSON.stringify(JSON.parse_string(JSON.stringify(m.dog_engine.state.to_dict())))
	var before: String = st.call()
	var save := SaveGames.build(m.dog_engine, Campaign.new(), "FILE")
	var bytes := SaveCodec.encode(save)
	var text_size := JSON.stringify(save, "\t").to_utf8_buffer().size()
	chk(bytes.size() * 25 < text_size, "The file is small: %d bytes, %d as JSON" % [bytes.size(), text_size])
	await _start(m, 1)
	var r: Dictionary = m.saveload.load_bytes(bytes)
	await _drain(m)
	chk(bool(r["ok"]) and st.call() == before, "Loading the file restores the whole state (%s)" % str(r.get("error", "")))
	r = m.saveload.load_bytes(JSON.stringify(save).to_utf8_buffer())
	chk(bool(r["ok"]) and st.call() == before, "A JSON save loads as a file too")

	var eng := DogEngine.new()
	eng.init_data()
	var levels: Array = range(1, 17) + [20]
	var same := levels.filter(func(level: int) -> bool:
		eng.start_level(level)
		var d := SaveGames.build(eng, Campaign.new(), "KP%02d" % level)
		return not eng.state.entities.is_empty() and _plain(SaveCodec.decode(SaveCodec.encode(d))) == _plain(d))
	chk(same == levels, "Saves of all maps survive the binary form (%s)" % str(same))
	var odd := {"a": [1.5, -1, -200, 300, null, true, false, "", "é", {}, []], "007": {"x": {"1": 2}, "y": {"1": 3, "b": []}}, "7": range(40), "-3": 1.0}
	chk(_plain(SaveCodec.decode(SaveCodec.encode(odd))) == _plain(odd), "All kinds of values survive")

	for bad: PackedByteArray in [PackedByteArray(), "DOGS".to_ascii_buffer(), bytes.slice(0, bytes.size() / 2), "DOGSx".to_ascii_buffer()]:
		r = m.saveload.load_bytes(bad)
		chk(not bool(r["ok"]) and st.call() == before, "A damaged file of %d bytes is refused (%s)" % [bad.size(), r["error"]])
	var raw := bytes.slice(5).decompress_dynamic(SaveCodec.MAX_SIZE, FileAccess.COMPRESSION_DEFLATE)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 1
	var read := 0
	for i in range(300):
		var broken := raw.duplicate()
		for j in range(3):
			broken[rnd.randi_range(0, broken.size() - 1)] = rnd.randi_range(0, 255)
		var file := bytes.slice(0, 5)
		file.append_array(broken.compress(FileAccess.COMPRESSION_DEFLATE))
		SaveCodec.decode(file)
		read += 1
	chk(read == 300, "300 files with wrong bytes are read without an error")

	var asked: Array = []
	var ask_save := func() -> void: asked.append("save")
	var ask_load := func() -> void: asked.append("load")
	for pair: Array in [[m.overlays.save_file_requested, ask_save], [m.overlays.load_file_requested, ask_load]]:
		for c: Dictionary in (pair[0] as Signal).get_connections():
			(pair[0] as Signal).disconnect(c["callable"])
		(pair[0] as Signal).connect(pair[1])
	for submode in ["SAVE", "LOAD"]:
		m.overlays.open_save_extras(true, false, m.saveload.slot_levels(), [], true, 1, submode)
		await process_frame
		var rows: Array = m.overlays._hotspots.filter(func(h: Dictionary) -> bool: return (h["rect"] as Rect2).position.x == 76.0)
		chk(rows.size() == 6 and m.overlays._se_sub_focus == 0, "%s: five slots and the row for a file" % submode)
		(rows[5]["cb"] as Callable).call()
	chk(asked == ["save", "load"], "The last row asks for a file (%s)" % str(asked))
	m.overlays.open_save_extras(true, false, m.saveload.slot_levels(), [], true, 1, "LOAD")
	m.overlays._move_list_focus(-1)
	chk(m.overlays._se_sub_focus == SaveGames.SLOT_COUNT, "Up from the first slot leads to the file")
	m.overlays.hide_now()


## The value as JSON writes it, so that 1 and 1.0 are equal; the order of the keys counts.
func _plain(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v, "", false)), "", false)


func _test_v3_save(m: Node) -> void:
	print("-- dog_save_v3 file with the party bag at the top level")
	await _start(m, 3)
	var st3: Dictionary = JSON.parse_string(JSON.stringify(m.dog_engine.save_state()))
	st3.erase("party_bag")
	st3.erase("events")
	st3["pending_stseqs"] = []
	var v3 := {"format": "dog_save_v3", "label": "v3", "time": "", "campaign_id": m.session.campaign.id,
		"state": st3, "party_bag": [4, 6], "mission_start": {"state": st3, "party_bag": [6]}}
	var f := FileAccess.open(m.session.saves.slot_path(1), FileAccess.WRITE)
	f.store_string(JSON.stringify(v3))
	f.close()
	await _start(m, 1)
	var lr: Dictionary = m.saveload.load_slot(1)
	await _drain(m)
	var eng: DogEngine = m.dog_engine
	chk(bool(lr.get("ok", false)) and eng.state.level == 3, "dog_save_v3 slot loads (%s)" % str(lr.get("error", "")))
	chk(eng.state.party_bag == [4, 6] and typeof(eng.state.party_bag[0]) == TYPE_INT, "Top-level v3 party bag moves into the state (%s)" % str(eng.state.party_bag))
	await _drain(m)


func _test_level_start_saves(m: Node) -> void:
	print("-- level-start saves (Kapitel)")
	await _start(m, 5)
	var path: String = m.session.saves.level_path(m.session.campaign.id, 5)
	chk(FileAccess.file_exists(path), "Starting level 5 writes %s" % path)
	var start_gold: int = m.dog_engine.state.gold
	m.dog_engine.state.gold += 777
	await _start(m, 3)
	var rows: Array = m.saveload.chapter_rows()
	var row5: Dictionary = {}
	for r in rows:
		if str(r["code"]) == "KP05":
			row5 = r
	chk(int(row5.get("level", 0)) == 5, "Chapter list offers level 5")
	var lr: Dictionary = m.saveload.load_level_start(5)
	chk(bool(lr.get("ok", false)) and m.session.flow_state == "recruit" and m.dog_engine.state.level == 5,
		"Loading chapter 5 restores level 5 at its recruit window (flow=%s)" % m.session.flow_state)
	chk(m.dog_engine.state.gold == start_gold, "Chapter load restores the level-start gold (%d)" % m.dog_engine.state.gold)
	for flow in ["equip", "chapter", "briefing", "play"]:
		chk(await _advance_to(m, flow), "Level 5 goes on to %s" % flow)
	await _drain(m)
	chk(m.dog_engine.state.level == 5 and m.dog_engine.state.round_num == 1, "Level 5 begins in round 1")


func _test_campaign_progression(m: Node) -> void:
	print("-- campaign order L12 -> L20 -> 13 and the final level")
	var c: RefCounted = m.session.campaign
	chk(c.level_ids == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16], "Default campaign lists levels 1..16")
	chk(c.next_level(12) == 13 and c.next_level(16) == -1 and c.number_of(12) == 12, "next_level follows the list")
	await _start(m, 12)
	var eng: DogEngine = m.dog_engine
	eng.state.place_entity(eng.state.get_entity(9), 11, 2)
	m.replay.end_turn()
	await _drain(m)
	chk(eng.state.level == 20 and eng.state.campaign_level() == 12, "Sub-map 20 counts as campaign level 12")
	eng.state.level_won = true
	m.check_end()
	chk(m.session.flow_state == "prologue", "Winning on L20 opens the story after the victory (flow=%s)" % m.session.flow_state)
	await _advance_to(m, "saved")
	chk(m.story.mode == "saved" and m.story.is_open() and m.dog_engine.state.level == 13 and FileAccess.file_exists(m.session.saves.level_path("original", 13)),
		"The notice after the story tells that chapter 13 is saved")
	await _advance_to(m, "recruit")
	chk(m.dog_engine.state.level == 13 and m.session.flow_state == "recruit",
		"After L20 the campaign continues with level 13 (level=%d flow=%s)" % [m.dog_engine.state.level, m.session.flow_state])

	await _start(m, 16)
	m.dog_engine.state.level_won = true
	m.check_end()
	chk(m.session.flow_state == "ending", "Winning the last listed level opens the ending (flow=%s)" % m.session.flow_state)
	chk(await _advance_to(m, "title"), "The ending leads to the title")


func _test_defeat(m: Node) -> void:
	print("-- defeat")
	await _start(m, 13)
	m.dog_engine.state.game_over = true
	m.check_end()
	chk(m.session.flow_state == "defeat" and m.story.is_open(), "Defeat opens its window (flow=%s)" % m.session.flow_state)
	m.flow.advance_story()
	chk(m.session.flow_state == "title" and m.title.visible and not m.story.is_open() and not m.hud.visible,
		"After a defeat the game is back on the title screen (flow=%s)" % m.session.flow_state)
	var r: Dictionary = m.saveload.load_level_start(13)
	chk(bool(r.get("ok", false)) and m.session.flow_state == "recruit" and not m.dog_engine.state.game_over, "The chapter can be loaded from there (%s)" % str(r))


func _test_battle_skip(m: Node) -> void:
	print("-- battle screen: replay of the fight, finished once")
	await _start(m, 1)
	var b: BattleScene = m.battle
	var cb := func() -> void: fin_count += 1
	b.finished.connect(cb)
	var report: Dictionary = Fixture.battle_report()
	fin_count = 0
	b.play(report)
	await process_frame
	chk(b.visible and fin_count == 0, "The battle screen plays")
	b.skip()
	b.skip()
	chk(fin_count == 1 and not b.visible, "Skipping a battle emits finished exactly once (%d)" % fin_count)
	b.play(report)
	b.play(report)
	for _i in 600:
		if not b.visible:
			break
		b._process(0.25)
	chk(fin_count == 2, "A restarted battle plays to one finished signal (%d)" % (fin_count - 1))
	chk(b._fight.left_le == int(report["fight"]["left_le"]) and b._fight.right_le == int(report["fight"]["right_le"]),
		"The screen ends with the LE the engine counted (%d : %d)" % [b._fight.left_le, b._fight.right_le])
	b.finished.disconnect(cb)
	await _drain(m)


func _test_api(m: Node) -> void:
	print("-- agent API request checks")
	var api := AgentAPI.new()
	api.port = 7778
	api.app = m.bridge
	var ok_host := {"host": "127.0.0.1:7778"}
	var r := api.handle_request("GET", "/api/state", ok_host, "")
	chk(int(r["code"]) == 200, "GET /api/state with Host 127.0.0.1:7778 -> 200")
	var wire := AgentAPI.serialize_response(r).get_string_from_utf8()
	chk(not wire.to_lower().contains("access-control"), "Responses carry no CORS headers")
	chk(int(api.handle_request("GET", "/api/state", {"host": "localhost:7778"}, "")["code"]) == 200, "Host localhost:7778 is accepted")
	for h in [{}, {"host": "evil.example"}, {"host": "127.0.0.1:9999"}, {"host": "evil.example:7778"}]:
		chk(int(api.handle_request("GET", "/api/state", h, "")["code"]) == 403, "Host %s is rejected" % str(h))
	chk(int(api.handle_request("OPTIONS", "/api/act", ok_host, "")["code"]) == 405, "OPTIONS -> 405")
	var body := JSON.stringify({"action": "observe"})
	chk(int(api.handle_request("POST", "/api/act", ok_host, body)["code"]) == 415, "POST without Content-Type -> 415")
	chk(int(api.handle_request("POST", "/api/act", {"host": "127.0.0.1:7778", "content-type": "text/plain"}, body)["code"]) == 415, "POST text/plain -> 415")
	var jh := {"host": "127.0.0.1:7778", "content-type": "application/json; charset=utf-8"}
	chk(int(api.handle_request("POST", "/api/act", jh, body)["code"]) == 200, "POST application/json -> 200")
	chk(int(api.handle_request("POST", "/api/act", jh, "{bad")["code"]) == 400, "Malformed JSON body -> 400")
	chk(int(api.handle_request("GET", "/api/act", ok_host, "")["code"]) == 405, "GET /api/act -> 405")

	var big := ("POST /api/act HTTP/1.1\r\nHost: 127.0.0.1:7778\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n" % (AgentAPI.MAX_BODY_BYTES + 1)).to_utf8_buffer()
	chk(int(AgentAPI.parse_request(big).get("error_code", 0)) == 413, "Oversized Content-Length -> 413")
	var long_hdr := PackedByteArray()
	long_hdr.resize(AgentAPI.MAX_HEADER_BYTES + 10)
	long_hdr.fill(65)
	chk(int(AgentAPI.parse_request(long_hdr).get("error_code", 0)) == 431, "Header without end past the limit -> 431")
	var partial := "POST /api/act HTTP/1.1\r\nHost: 127.0.0.1:7778\r\nContent-Length: 10\r\n\r\n{\"a\"".to_utf8_buffer()
	chk(bool(AgentAPI.parse_request(partial).get("incomplete", false)), "Partial body waits for more data")
	var full := "POST /api/act HTTP/1.1\r\nHost: 127.0.0.1:7778\r\nContent-Type: application/json\r\nContent-Length: 2\r\n\r\n{}".to_utf8_buffer()
	var pr := AgentAPI.parse_request(full)
	chk(str(pr.get("method", "")) == "POST" and str((pr.get("headers", {}) as Dictionary).get("host", "")) == "127.0.0.1:7778" and str(pr.get("body", "")) == "{}", "Complete request is parsed")

	# Actions go through the game's own path
	await _start(m, 1)
	m.battle.play(Fixture.battle_report())
	var locked := api.dispatch_action({"action": "end_turn"})
	chk(not bool(locked.get("ok", true)) and str(locked.get("error", "")).contains("locked"), "API end_turn is refused while the battle screen is open")
	var adv := api.dispatch_action({"action": "advance"})
	chk(str(adv.get("did", "")) == "battle" and not m.battle.visible, "API advance skips the battle screen")
	await _drain(m)
	var round0: int = m.dog_engine.state.round_num
	var et := api.dispatch_action({"action": "end_turn"})
	chk(bool(et.get("ok", false)) and m.dog_engine.state.round_num == round0 + 1, "API end_turn runs the turn")
	for _i in 400:
		var a := api.dispatch_action({"action": "advance"})
		if bool(a.get("idle", false)):
			break
		await process_frame
	chk(not m.is_input_locked(), "API advance plays the turn replay to the end")
	var sv := api.dispatch_action({"action": "save"})
	chk(str((sv.get("save", {}) as Dictionary).get("format", "")) == "dog_save_v4", "API save returns a dog_save_v4 save")
	var bad := api.dispatch_action({"action": "load", "save": {"format": "dog_save_v2", "state": {}}})
	chk(not bool(bad.get("ok", true)), "API load rejects other save formats")
	await _start(m, 2)
	var good := api.dispatch_action(JSON.parse_string(JSON.stringify({"action": "load", "save": sv["save"]})))
	chk(bool(good.get("ok", false)) and m.dog_engine.state.level == 1 and m.session.flow_state == "play", "API load restores the saved level through the game")

	# Schema, state with the ASCII map, and the bare-state save/load round trip
	var sch := api.get_schema()
	chk(sch.has("endpoints") and sch.has("actions"), "API schema complete")
	var obs := api.observe(true)
	chk(bool(obs.get("ok", false)) and obs.has("ascii_map") and obs.has("player_units"), "API observe(ascii=true) ok")
	await _start(m, 5)
	var sv5 := api.dispatch_action({"action": "save"})
	var st5: Dictionary = (sv5.get("save", {}) as Dictionary).get("state", {})
	chk(bool(sv5.get("ok", false)) and not st5.is_empty(), "API save returns the engine state")
	await _start(m, 2)
	var ld5 := api.dispatch_action({"action": "load", "state": st5})
	chk(bool(ld5.get("ok", false)) and int(ld5.get("level", 0)) == 5 and m.dog_engine.state.level == 5, "API load of a bare state round-trips (level 5)")
	api.free()
	await _drain(m)

	var bare := AgentAPI.new()
	chk(not bool(bare.dispatch_action({"action": "end_turn"}).get("ok", true)), "API without a game refuses actions")
	bare.free()


## Answer of a run, as the server sends it after the frames it took.
func _run(api: Node, body: String = "{\"action\": \"run\"}") -> Dictionary:
	var r: Dictionary = api.handle_request("POST", "/api/act", {"host": "127.0.0.1:7778", "content-type": "application/json"}, body)
	if not r.has("job"):
		return JSON.parse_string((r["body"] as PackedByteArray).get_string_from_utf8())
	for _i in 4000:
		var done: Dictionary = (r["job"] as Callable).call()
		if not done.is_empty():
			return JSON.parse_string((done["body"] as PackedByteArray).get_string_from_utf8())
		await process_frame
	return {}


func _api_get(api: Node, path: String) -> Dictionary:
	var r: Dictionary = api.handle_request("GET", path, {"host": "127.0.0.1:7778"}, "")
	var out: Variant = JSON.parse_string((r["body"] as PackedByteArray).get_string_from_utf8())
	return {"code": int(r["code"]), "body": out if out is Dictionary else {}}


func _test_api_agent(m: Node) -> void:
	print("-- agent API: the player's limits, parameters, waiting states, run, journal, fog, map")
	var api := AgentAPI.new()
	api.port = 7778
	api.app = m.bridge
	root.add_child(api)
	await _start(m, 3)
	var st: DogState = m.dog_engine.state
	var foe_lead := 40
	var foe_unit := 91
	var foe := st.get_entity(foe_unit)
	var foe_at := Vector2i(int(foe["x"]), int(foe["y"]))
	var mv := api.dispatch_action({"action": "move", "unit_id": foe_unit, "x": foe_at.x, "y": foe_at.y + 1})
	chk(not bool(mv["ok"]) and str(mv["error"]).contains("not the player's") and Vector2i(int(foe["x"]), int(foe["y"])) == foe_at,
		"An enemy unit cannot be moved (%s)" % str(mv.get("error", "")))
	var tac := api.dispatch_action({"action": "set_tactic", "leader_id": foe_lead, "tactic": 0})
	chk(not bool(tac["ok"]), "An enemy leader's tactic cannot be set")
	var rest := api.dispatch_action({"action": "rest", "unit_id": foe_lead})
	chk(not bool(rest["ok"]) and int(st.get_entity(foe_lead)["acted"]) == 0, "An enemy leader cannot be rested")
	var atk := api.dispatch_action({"action": "attack", "attacker_id": foe_unit, "defender_id": 9})
	chk(not bool(atk["ok"]), "An enemy figure cannot attack on the player's command")
	chk(not bool(api.legal_actions(foe_unit)["ok"]), "legal_actions answers only for the player's figures")
	var raven := st.get_entity(9)
	var far := api.dispatch_action({"action": "attack", "attacker_id": 9, "defender_id": foe_lead})
	chk(not bool(far["ok"]) and str(far["error"]).contains("four cells"), "A target out of reach is named as such (%s)" % str(far.get("error", "")))
	var own := api.dispatch_action({"action": "attack", "attacker_id": 9, "defender_id": 10})
	chk(not bool(own["ok"]) and str(own["error"]).contains("not an enemy"), "An own figure is no target (%s)" % str(own.get("error", "")))

	var missing := api.dispatch_action({"action": "move", "unit_id": 9, "y": 3})
	chk(not bool(missing["ok"]) and str(missing["error"]).contains("\"x\""), "A missing parameter is named (%s)" % str(missing.get("error", "")))
	var text := api.dispatch_action({"action": "move", "unit_id": 9, "x": "abc", "y": 3})
	chk(not bool(text["ok"]) and str(text["error"]).contains("whole number"), "A parameter of the wrong type is refused")
	var tac7 := api.dispatch_action({"action": "set_tactic", "leader_id": 9, "tactic": 7})
	chk(not bool(tac7["ok"]) and int(raven.get("tactic", 0)) != 7, "Tactic 7 is refused, not clamped")
	chk(int(_api_get(api, "/api/legal_actions")["code"]) == 400, "legal_actions without unit_id -> 400")
	chk(int(_api_get(api, "/api/legal_actions?unit_id=abc")["code"]) == 400, "legal_actions with a text id -> 400")
	var la: Dictionary = api.legal_actions(9)
	chk(bool(la["ok"]) and la.has("attack_pending"), "legal_actions for Raven")

	var obs: Dictionary = api.observe(true)
	var sides := {}
	for f in obs["player_units"] + obs["enemy_units"]:
		sides[f["side"]] = true
	chk(sides.has("own") and sides.has("enemy") and str(obs["status"]) == "playing", "Figures carry their side")
	var r9: Dictionary = (obs["player_units"] as Array).filter(func(f: Dictionary) -> bool: return int(f["id"]) == 9)[0]
	chk(r9.has("max_le") and r9.has("command_radius") and (r9["squad"] as Dictionary).has("ap") and (r9["equipment"] as Array).size() == 3,
		"A leader shows max LE, command radius, squad values and equipment names")
	var mp: Dictionary = _api_get(api, "/api/map")["body"]
	chk(int(mp["height"]) == (mp["tiles"] as Array).size() and (mp["terrain"] as Dictionary).size() > 1, "GET /api/map gives tiles and their terrain")

	# The journal takes what the replay shows; a run plays the computer's turn and stops at the player's next round
	var seq0: int = m.bridge.last_seq
	chk(bool(api.dispatch_action({"action": "end_turn"})["ok"]), "end_turn")
	var ran := await _run(api)
	chk(bool(ran.get("ok", false)) and str(ran.get("waiting_for", "")) == "play" and ran.has("state"),
		"run stops when the player's round begins (%s)" % str(ran.get("waiting_for", ran.get("error", ""))))
	var types := (ran.get("events", []) as Array).map(func(e: Dictionary) -> String: return str(e["type"]))
	chk(types.has("computer_turn") and int(ran["events"][0]["seq"]) == seq0 + 1, "The run lists the events of the turn from its start (%s)" % str(types.slice(0, 3)))
	var ev: Dictionary = _api_get(api, "/api/events?since=%d" % seq0)["body"]
	chk((ev["events"] as Array).size() == (ran["events"] as Array).size() and int(ev["last_seq"]) == m.bridge.last_seq, "GET /api/events?since gives the same events")

	# Recruit and equipment windows wait for the player; recruiting offers only the leader's own types
	var sl := api.dispatch_action({"action": "start_level", "level": 2})
	chk(bool(sl["ok"]), "start_level 2")
	var at_recruit := await _run(api)
	chk(str(at_recruit.get("waiting_for", "")) == "recruit" and str(at_recruit["state"]["status"]) == "between_missions",
		"run stops at the recruit window (%s)" % str(at_recruit.get("waiting_for", "")))
	var story: Dictionary = m.bridge.status()["story"]
	var leaders: Array = story.get("leaders", [])
	chk(not leaders.is_empty() and not (leaders[0]["options"] as Array).is_empty() and (leaders[0]["options"][0] as Dictionary).has("cost"),
		"The recruit window lists leaders and their unit types with prices")
	var allowed: Array = (leaders[0]["options"] as Array).map(func(o: Dictionary) -> int: return int(o["type"]))
	var other := 0
	while allowed.has(other):
		other += 1
	var wrong := api.dispatch_action({"action": "recruit", "leader_id": int(leaders[0]["id"]), "unit_type_id": other, "count": 1})
	chk(not bool(wrong["ok"]) and str(wrong["error"]).contains("cannot recruit"), "A unit type the leader does not offer is refused (%s)" % str(wrong.get("error", "")))
	var nobody := api.dispatch_action({"action": "recruit", "leader_id": 0, "unit_type_id": allowed[0], "count": 1})
	chk(not bool(nobody["ok"]) and str(nobody["error"]).contains("does not recruit"), "A leader who does not recruit is named (%s)" % str(nobody.get("error", "")))
	chk(bool(api.dispatch_action({"action": "recruit", "leader_id": int(leaders[0]["id"]), "unit_type_id": allowed[0], "count": 1})["ok"]),
		"An offered unit type is bought")
	chk(str(api.dispatch_action({"action": "advance"})["did"]).begins_with("story"), "advance leaves the recruit window")
	var at_equip := await _run(api)
	chk(str(at_equip.get("waiting_for", "")) == "equip" and (m.bridge.status()["window"] as Dictionary).has("hand"),
		"run stops at the equipment window (%s)" % str(at_equip.get("waiting_for", "")))
	chk(str(api.dispatch_action({"action": "advance"})["did"]) == "overlay:equip", "advance leaves the equipment window")
	var to_play := await _run(api)
	chk(str(to_play.get("waiting_for", "")) == "play", "run then goes on to the mission (%s)" % str(to_play.get("waiting_for", "")))

	# Fog: figures under it are not shown (mission 7)
	await _start(m, 7)
	st = m.dog_engine.state
	var hidden := 0
	for k in st.entities:
		var e: Dictionary = st.entities[k]
		if int(e.get("le", 0)) > 0 and int(e.get("x", -1)) >= 0 and st.is_fogged(int(e["x"]), int(e["y"])):
			hidden = int(e["id"])
	var o7: Dictionary = api.observe(true)
	var ids: Array = (o7["player_units"] + o7["enemy_units"]).map(func(f: Dictionary) -> int: return int(f["id"]))
	chk(hidden > 0 and not ids.has(hidden) and "".join(o7["ascii_map"]).contains("~"), "A figure under the fog is not in the state (%d)" % hidden)
	chk((_api_get(api, "/api/map")["body"] as Dictionary).has("fogged"), "GET /api/map marks the fog")

	# The end of a mission is in the journal with its reason
	await _start(m, 1)
	var seq1: int = m.bridge.last_seq
	m.dog_engine.state.game_over = true
	m.dog_engine.state.lose_reason = "probe"
	m.bridge.act({"action": "advance"})
	var ends: Array = m.bridge.events_since(seq1).filter(func(e: Dictionary) -> bool: return str(e["type"]) == "mission_lost")
	chk(ends.size() == 1 and str(ends[0]["reason"]) == "probe", "A lost mission is in the journal with its reason")
	m.bridge.act({"action": "advance"})
	chk(m.bridge.events_since(seq1).size() == 1, "and only once")
	m.dog_engine.state.game_over = false

	m.flow.show_title()
	chk(str(api.observe()["status"]) == "title" and str(m.bridge.status()["waiting_for"]) == "title", "The title screen is no game in play")
	chk(int(api.handle_request("GET", "/api/screenshot.png", {"host": "127.0.0.1:7778"}, "")["code"]) == 503, "No picture without a window")
	api.queue_free()
	await _drain(m)


func _test_notices_and_drops(m: Node) -> void:
	print("-- chest notices and boss drops")
	await _start(m, 7)
	var eng: DogEngine = m.dog_engine
	eng.state.party_bag = []
	var raven_name := str(eng.state.get_entity(9).get("name", ""))
	_check_no_notice_events(eng)
	var raven_home := Vector2i(int(eng.state.get_entity(9)["x"]), int(eng.state.get_entity(9)["y"]))
	eng.state.place_entity(eng.state.get_entity(9), 11, 19)
	eng.levels.check_on_move_triggers(eng.state.get_entity(9), 11, 19)
	eng.state.place_entity(eng.state.get_entity(9), raven_home.x, raven_home.y)
	var chest_ev: Array = eng.state.events.filter(func(ev: Dictionary) -> bool: return str(ev["type"]) == "chest")
	chk(chest_ev.size() == 1 and int(chest_ev[0]["by"]) == 9, "Opening the L7 chest queues one chest event (%s)" % str(chest_ev))
	var chest_item: int = int(chest_ev[0]["item_id"]) if chest_ev.size() == 1 else -1
	var chest_gold: int = int(chest_ev[0]["gold"]) if chest_ev.size() == 1 else -1
	var chest_xp: int = int(chest_ev[0]["xp"]) if chest_ev.size() == 1 else -1
	chk(chest_item <= 0 or eng.state.party_bag == [chest_item], "The engine puts the chest item into the party bag (%s)" % str(eng.state.party_bag))
	m.after_action()
	_check_no_notice_events(eng)
	chk(m.overlays.is_open() and m.overlays.mode == "reward", "The chest opens the reward window")
	chk(m.overlays._reward == {"finder": raven_name, "gold": chest_gold, "xp": chest_xp, "item_id": chest_item},
		"The window shows finder, gold, XP and item from the event (%s)" % str(m.overlays._reward))
	m.overlays.close()
	chk(not m.is_input_locked(), "Closing it frees the map")

	# The player's victory over a boss: battle screen, last words, then the reward
	var boss: Dictionary = eng.state.get_entity(80)
	eng.state.place_entity(boss, raven_home.x + 1, raven_home.y)
	boss["le"] = 1
	boss["vp"] = 0
	eng.state.get_entity(9)["ap"] = 60
	eng.state.get_entity(9)["acted"] = 0
	var gold0: int = eng.state.gold
	m.play_input.attack(9, 80)
	chk(m.battle.visible and not m.overlays.is_open() and int(boss["le"]) == 0, "The battle screen comes first")
	await _advance_to_reward(m)
	chk(m.overlays._reward.get("finder", "") == raven_name and int(m.overlays._reward.get("gold", 0)) == eng.state.gold - gold0,
		"Then the reward window names the victor (%s)" % str(m.overlays._reward))
	m.overlays.close()
	await _drain(m)

	eng.state.party_bag.append(7)
	eng.state.add_event({"type": "reward", "name": raven_name, "gold": 10, "xp": 1, "item_id": 7})
	var et: Dictionary = m.replay.end_turn()
	await _advance_to_reward(m)
	chk(bool(et.get("ok", false)) and int(m.overlays._reward.get("item_id", 0)) == 7, "A reward of the computer's phase is shown in its replay")
	_check_no_notice_events(eng)
	m.overlays.close()
	await _drain(m)

	eng.state.party_bag.append(8)
	eng.state.add_event({"type": "reward", "name": raven_name, "gold": 10, "xp": 1, "item_id": 8})
	var raven := eng.state.get_entity(9)
	raven["acted"] = 0
	var cells := eng.reachable_cells(9)
	if not cells.is_empty():
		var c: Vector2i = cells[0]
		m.play_input.move(9, c.x, c.y)
		await _advance_to_reward(m)
		chk(m.overlays.is_open() and int(m.overlays._reward.get("item_id", 0)) == 8, "A reward window opens after a move")
		_check_no_notice_events(eng)
		chk(eng.state.party_bag.has(7) and eng.state.party_bag.has(8), "Both drops stay in the party bag (%s)" % str(eng.state.party_bag))
		m.overlays.close()
	else:
		chk(false, "Raven has a reachable cell on L7")
	await _drain(m)


## Steps the battle screen, the turn replay and dialogues until a reward window is open.
func _advance_to_reward(m: Node) -> void:
	await Fixture.advance_until(m, func() -> bool: return m.overlays.is_open() and m.overlays.mode == "reward")


func _check_no_notice_events(eng: DogEngine) -> void:
	var left: Array = eng.state.events.filter(func(ev: Dictionary) -> bool: return ["reward", "chest", "quake", "submap"].has(str(ev["type"])))
	chk(left.is_empty(), "No reward, chest, quake or submap events left over (%s)" % str(left))


func _test_input_rules(m: Node) -> void:
	print("-- input modes, F9, music toggle, title and new game")
	await _start(m, 1)
	var f9 := InputEventKey.new()
	f9.keycode = KEY_F9
	f9.pressed = true
	m.map_view.dog_input_mode = "MOVE"
	m.play_input.handle_key(f9)
	chk(not m.overlays.is_open(), "F9 does nothing while a move target is pending")
	m.map_view.dog_input_mode = "SPELL"
	m.session.pending_spell = {"caster_id": 9, "spell_id": 1, "st": 1}
	m.play_input.handle_key(f9)
	chk(not m.overlays.is_open(), "F9 does nothing while a spell target is pending")
	m.map_view.reset_input_mode()
	m.session.pending_spell.clear()
	m.play_input.tile_left(7, 14)
	chk(m.dog_engine.state.get_occ(7, 14) == DogState.MARKER_ID and m.hud._hud_mode == "EMPTY" and not m.hud._la_str.is_empty(), "The waypoint marker's cell shows its terrain (%s)" % m.hud._la_str)
	m.play_input.handle_key(f9)
	chk(m.overlays.is_open() and m.overlays.mode == "save_extras", "F9 opens the save menu on the idle map")
	m.overlays.close()

	m.overlays.music_toggled.emit(false)
	chk(not AudioServer.is_bus_mute(0) and not m.audio.music_enabled, "Music off keeps sound effects (master bus not muted)")
	m.overlays.music_toggled.emit(true)
	chk(m.audio.music_enabled, "Music can be switched back on")

	m.map_view.dog_input_mode = "SPELL"
	m.session.pending_spell = {"caster_id": 9, "spell_id": 1, "st": 1}
	m.flow.show_title()
	chk(m.session.flow_state == "title" and m.map_view.dog_input_mode == "IDLE" and m.session.pending_spell.is_empty(), "Return to title resets the input mode")
	m.map_view.dog_input_mode = "MOVE"
	m.session.pending_spell = {"caster_id": 9, "spell_id": 1, "st": 1}
	var nc: Dictionary = m.flow.new_campaign()
	chk(bool(nc.get("ok", false)) and m.session.flow_state == "recruit" and m.map_view.dog_input_mode == "IDLE" and m.session.pending_spell.is_empty(),
		"New campaign opens the recruit window with a clean input mode (flow=%s)" % m.session.flow_state)
	chk(m.dog_engine.state.gold == m.session.campaign.starting_gold and m.dog_engine.state.party_bag.is_empty(), "New campaign starts with the campaign gold and an empty bag")
	var armies := 0
	for hn in m.dog_engine.state.hero_ids_by_name:
		armies += (m.dog_engine.state.get_entity(int(m.dog_engine.state.hero_ids_by_name[hn])).get("unit_ids", []) as Array).size()
	chk(armies == 0, "New campaign starts with empty armies (%d units)" % armies)
	m.flow.advance_story()
	chk(m.session.flow_state == "equip" and m.overlays.mode == "equip", "Leaving the recruit window opens the equipment screen")
	m.overlays.close()
	chk(m.session.flow_state == "chapter" and m.story.is_open(), "Closing the equipment screen opens the chapter card")
	m.flow.advance_story()
	chk(m.session.flow_state == "briefing" and m.story.is_open(), "The chapter card leads to the briefing")
	m.flow.advance_story()
	chk(m.session.flow_state == "play" and m.dog_engine.state.level == 1, "Briefing starts level 1")
	await _drain(m)

	m.flow.show_title()
	m.title.open_load_menu_requested.emit()
	chk(m.overlays.is_open() and m.overlays.mode == "save_extras" and m.overlays._se_submode == "LOAD", "Title LOAD opens the load menu")
	m.overlays.load_slot_requested.emit(0)
	await _drain(m)
	chk(m.session.flow_state == "play" and m.dog_engine.state.level == 7, "Loading from the title screen continues the saved game (level %d)" % m.dog_engine.state.level)


func _test_game_menu(m: Node) -> void:
	print("-- game menu: save, load, main menu")
	await _start(m, 1)
	var actions := func() -> Array: return m.action_menu._items.map(func(it: Dictionary) -> String: return it["action"])
	m.hud.seal_pressed.emit()
	chk(m.action_menu.is_open() and actions.call() == ["save_game", "load_game", "volume", "watch", "leave", ""], "The seal opens the game menu (%s)" % str(actions.call()))
	m.action_menu._activate(0)
	chk(m.overlays.is_open() and m.overlays._se_submode == "SAVE", "Save game opens the list of the slots")
	m.overlays._activate_save_extras_sub(17)
	chk(m.session.flow_state == "play" and m.saveload.slot_levels()[17] == 1, "The battle is saved and goes on")
	m.overlays.close()
	m.play_input.tile_right(0, 0)
	chk(m.action_menu.is_open() and actions.call().has("leave"), "The right button on the plain map opens the game menu")
	m.action_menu._activate(actions.call().find("leave"))
	chk(m.action_menu.is_open() and actions.call() == ["save_and_leave", "leave_now", ""] and m.session.flow_state == "play", "Main menu asks first (%s)" % str(actions.call()))
	m.action_menu._back()
	chk(not m.is_input_locked() and m.session.flow_state == "play", "Back returns to the battle")
	m.play_input.leave_to_title()
	m.action_menu._activate(0)
	m.overlays._activate_save_extras_sub(18)
	chk(m.session.flow_state == "title" and not m.overlays.is_open() and m.saveload.slot_levels()[18] == 1, "Save and leave saves and shows the title")
	m.saveload.load_slot(18)
	await _drain(m)
	chk(m.session.flow_state == "play" and m.dog_engine.state.level == 1, "The saved battle goes on after loading")
	m.saveload.open_save_extras()
	m.overlays._activate_save_extras_main(6)
	chk(m.action_menu.is_open() and m.session.flow_state == "play", "The last line of the save screen asks too")
	m.action_menu._activate(1)
	chk(m.session.flow_state == "title", "Leaving without saving shows the title")
	m.title.open_load_menu_requested.emit()
	m.overlays._activate_save_extras_main(6)
	chk(m.session.flow_state == "title" and not m.is_window_open(), "From the title it only closes")


func _test_spell_window(m: Node) -> void:
	print("-- spell window, aiming, the last question")
	await _start(m, 1)
	var cerano: Dictionary = m.dog_engine.state.get_entity(10)
	cerano["spell_mask"] = 3
	cerano["mp"] = 20
	m.play_input.open_spells(10)
	chk(m.spell_window.is_open() and m.is_input_locked() and m.spell_window.info()["st"] == 3, "The window offers the highest strength first")
	m.spell_window._change_strength(-2)
	m.spell_window._choose()
	chk(m.map_view.dog_input_mode == "SPELL" and m.session.pending_spell["st"] == 1 and not m.is_input_locked(), "Choosing leads to the aiming mode")
	m.play_input.tile_left(1, 1)
	chk(not m.action_menu.is_open(), "A cell outside the command radius does nothing")
	var radius: int = m.map_view.range_tiles.size()
	m.play_input.tile_left(int(cerano["x"]), int(cerano["y"]))
	chk(not m.action_menu.is_open() and m.map_view.range_tiles.size() == 13 and radius != 13 and m.hud._status_str == "Wirkungsbereich",
		"The chosen centre lights the 13 cells the spell strikes instead of the command radius")
	m.play_input.tile_left(1, 1)
	chk(m.action_menu.is_open() and int(cerano["acted"]) == 0, "The next click, anywhere, opens the window that asks before the spell is cast")
	m.action_menu.close()
	m.play_input.action_chosen("other_centre", {})
	chk(m.map_view.range_tiles.size() == radius and m.map_view.dog_input_mode == "SPELL", "\"Anderes Zentrum\" goes back to the command radius")
	m.play_input.tile_left(int(cerano["x"]), int(cerano["y"]))
	m.play_input.tile_left(int(cerano["x"]), int(cerano["y"]))
	m.play_input.action_chosen("cast_spell", {})
	m.action_menu.close()
	chk(int(cerano["acted"]) == 1 and int(cerano["mp"]) < 20 and m.map_view.dog_input_mode == "IDLE", "The spell is cast")
	await _drain(m)


func _test_walks(m: Node) -> void:
	print("-- walks")
	await _start(m, 1)
	var st: DogState = m.dog_engine.state
	var view: MapView = m.map_view
	m.play_input.action_chosen("move", {"entity_id": 9})
	chk(view.dog_input_mode == "MOVE" and view.range_tiles.has(Vector2i(22, 35)) and st.get_occ(22, 35) != 0,
		"The move area also lights the cells of friends the figure can pass")
	chk(view.range_tiles.has(Vector2i(21, 36)), "... and the figure's own cell")
	var cam: Vector2 = view.cam
	m.play_input.tile_left(23, 33)
	var raven: Dictionary = st.get_entity(9)
	chk(Vector2i(int(raven["x"]), int(raven["y"])) == Vector2i(23, 33) and m.is_input_locked(), "The move is made, the map waits for the walk")
	var seen: Array = _walk_cells(m, 9, 3.0 / 70.0)
	chk(seen == [Vector2i(22, 36), Vector2i(23, 36), Vector2i(23, 35), Vector2i(23, 34), Vector2i(23, 33)],
		"The figure goes cell by cell, one in three screen pictures (%s)" % str(seen))
	chk(not m.is_input_locked() and view.replay_entities.is_empty() and not view.has_range() and view.dog_input_mode == "IDLE" and view.cam == cam,
		"Then the map is free again and the view has not moved")

	raven["tactic"] = 1
	m.replay.end_turn()
	var lit := false
	var arrows := false
	var first: int = int((raven["unit_ids"] as Array)[0])
	for _i in 200:
		if not view.replay_entities.has(first) or int(view.replay_entities[first]["acted"]) != 0:
			break
		lit = lit or (view.walking_eid == first and view.has_range())
		arrows = arrows or (view.walking_eid == first and view.dog_input_mode == "MOVE" and view.sel_tile == Vector2i(int(st.get_entity(first)["x"]), int(st.get_entity(first)["y"])))
		m.replay.process(0.05)
	chk(lit and arrows, "A squad that follows shows its move area and its target first")
	await _drain(m)


## The cells a walking figure is shown on when the walk runs in steps of `dt`.
func _walk_cells(m: Node, eid: int, dt: float) -> Array:
	var out: Array = []
	for i in 100:
		m.replay.process(dt if i > 0 else 0.0)
		if m.map_view.walking_eid != eid:
			break
		var e: Dictionary = m.map_view.replay_entities[eid]
		out.append(Vector2i(int(e["x"]), int(e["y"])))
	return out


## What the map shows step by step in the pace of the original's 70 Hz screen: each new value of `what`
## with the number of screen pictures it stays, until the replay waits for something else.
func _record(m: Node, what: Callable) -> Array:
	var out: Array = []
	for i in 2000:
		m.replay.process(0.0 if i == 0 else 1.0 / 70.0 + 0.00001)
		if not m.replay.is_busy() or m.is_window_open():
			break
		var now: Variant = what.call()
		if out.is_empty() or out[-1][0] != now:
			out.append([now, 0])
		out[-1][1] += 1
	return out


func _test_spell_and_death_pictures(m: Node) -> void:
	print("-- spells, rests and deaths on the map")
	await _start(m, 1)
	var st: DogState = m.dog_engine.state
	var view: MapView = m.map_view
	var raven: Dictionary = st.get_entity(9)
	var unit: Dictionary = st.get_entity(int((raven["unit_ids"] as Array)[0]))
	raven.merge({"spell_mask": 3 << 2 | 3, "mp": 50, "max_mp": 50, "le": 2, "mv": 0, "bb_or_ai": 5}, true)
	unit["le"] = 3
	st.place_entity(unit, int(raven["x"]) + 1, int(raven["y"]))
	var at := Vector2i(int(raven["x"]), int(raven["y"]))
	m.session.sel_tile = at
	m.play_input.cast(9, 1, 1, at.x, at.y)
	chk(m.is_input_locked() and int(view.replay_entities[9]["le"]) == 2 and int(raven["le"]) == 5, "Heilen has worked, the map still shows the old LE")
	var frames := _record(m, func() -> int: return -1 if view._picture_cells.is_empty() else int(view._picture_region.position.x / 15.0))
	chk(frames.map(func(f: Array) -> int: return f[0]) == [0, 1, 2, 3, 2, 3, 2, 3, 2, 1, 0, -1] and frames.slice(0, 11).all(func(f: Array) -> bool: return f[1] == 8),
		"Its pictures follow each other as in the original, 8 screen pictures each (%s)" % str(frames))
	chk(view._picture_region.position.y == 12 * 16 and view.replay_entities.is_empty() and view.cursor_shown, "... from the set of Heilen; then the map is free")

	raven["acted"] = 0
	raven["le"] = 4
	m.play_input.rest_leader(9)
	frames = _record(m, func() -> int: return -1 if view._picture_cells.is_empty() else int(view._picture_region.position.x / 10.0))
	chk(frames.map(func(f: Array) -> int: return f[0]) == [0, 1, 2, 3, 4, 3, 2, 1, 0, -1] and frames[0][1] == 6, "A rest has its nine pictures (%s)" % str(frames))

	# Eisregen kills an enemy unit: after the pictures it blinks five times
	m.dog_engine.armies.activate_enemy_slot(0, at.x, at.y - 4)
	var victim: Dictionary = st.get_entity(int((st.get_entity(80)["unit_ids"] as Array)[0]))
	victim["le"] = 1
	st.place_entity(victim, at.x, at.y - 3)
	raven["acted"] = 0
	var target := Vector2i(int(victim["x"]), int(victim["y"]))
	chk(bool(m.play_input.cast(9, 0, 1, target.x, target.y)["ok"]) and int(victim["le"]) == 0, "Eisregen kills a unit")
	var blinks := _record(m, func() -> bool: return view.parting_figures.any(func(f: Dictionary) -> bool: return int(f["id"]) == int(victim["id"]))).slice(1, 11)
	chk(blinks.size() == 10 or blinks.size() == 9, "The dead unit blinks five times (%s)" % str(blinks))
	chk(blinks.slice(0, 9).all(func(f: Array) -> bool: return f[1] == 10), "... 10 screen pictures shown, 10 hidden")
	await _drain(m)
	chk(not m.is_input_locked() and view.parting_figures.is_empty() and view.replay_entities.is_empty(), "Then the map is free")


func _test_command_mark(m: Node) -> void:
	print("-- command radius of the leader under the cursor")
	await _start(m, 1)
	var st: DogState = m.dog_engine.state
	var view: MapView = m.map_view
	var raven: Dictionary = st.get_entity(9)
	var at := Vector2i(int(raven["x"]), int(raven["y"]))
	m.session.sel_tile = at
	m.refresh()
	chk(view.command_tiles.size() == m.dog_engine.command_cells(raven).size() and view.command_tiles.has(at + Vector2i(1, 0)) and not view.has_range(),
		"The cursor on a leader marks the cells he commands (%d) without dimming the map" % view.command_tiles.size())
	var unit: Dictionary = st.get_entity(int((raven["unit_ids"] as Array)[0]))
	m.session.sel_tile = Vector2i(int(unit["x"]), int(unit["y"]))
	m.refresh()
	chk(view.command_tiles.is_empty(), "Any other cell marks nothing")


func _test_shown_bonus(m: Node) -> void:
	print("-- status bar: the leader's bonus only where it counts")
	await _start(m, 1)
	var st: DogState = m.dog_engine.state
	var raven: Dictionary = st.get_entity(9)
	var unit: Dictionary = st.get_entity(int((raven["unit_ids"] as Array)[0]))
	var with := "%+d %+d" % [int(raven["a_plus"]), int(raven["v_plus"])]
	var shown := func(figures: Dictionary = {}) -> String:
		m.hud.set_dog_entity(m.dog_engine, unit, figures)
		return "%s %s" % [str(m.hud._ap_str).right(2), str(m.hud._vp_str).right(2)]
	chk(with != "+0 +0" and shown.call() == with, "In the command radius: %s" % shown.call())
	var before: Dictionary = st.entities.duplicate(true)
	var x := int(raven["x"])
	raven["x"] = x + 30 if x < 32 else x - 30
	chk(shown.call() == "+0 +0", "Out of it: %s" % shown.call())
	chk(shown.call(before) == with, "A replay counts the leader where it shows him")
	raven["x"] = x
	var le := int(raven["le"])
	raven["le"] = 0
	chk(shown.call() == "+0 +0", "Leader dead: %s" % shown.call())
	raven["le"] = le


func _test_promotion_window(m: Node) -> void:
	print("-- promotion in the turn")
	await _start(m, 1)
	var raven: Dictionary = m.dog_engine.state.get_entity(9)
	raven["xp"] = int(raven["xp_threshold"])
	m.replay.end_turn()
	chk(await Fixture.advance_until(m, func() -> bool: return m.overlays.mode == "promotion"), "The replay stops at the promotion window")
	chk(bool(m.bridge.advance().get("waiting_for", "") == "promote"), "It waits for the choice")
	m.overlays.promote_requested.emit(9, 0)
	await _drain(m)
	chk(int(m.dog_engine.state.get_entity(9)["rank"]) == 2 and m.dog_engine.state.round_num == 2 and m.session.flow_state == "play", "After the choice the turn goes on")


func _test_late_dialogue(m: Node) -> void:
	print("-- a queued dialogue plays")
	await _start(m, 12)
	m.dog_engine.state.queue_stseq("stseq2")
	m.replay.play_events()
	chk(m.replay.is_busy() and m.dog_engine.state.stseq_keys().is_empty(), "The dialogue starts right away")
	await _drain(m)
	chk(not m.is_input_locked(), "Dialogue finishes")


func _test_fog(m: Node) -> void:
	print("-- fog of war (L7)")
	await _start(m, 7)
	var st: DogState = m.dog_engine.state
	var fogged := Vector2i(-1, -1)
	for _r in 3:
		for y in range(1, st.map_h + 1):
			for x in range(1, st.map_w + 1):
				if fogged.x < 0 and st.is_fogged(x, y) and st.get_occ(x, y) == 0:
					fogged = Vector2i(x, y)
		if fogged.x >= 0:
			break
		m.replay.end_turn()
		await _drain(m)
	chk(st.fog_enabled and fogged.x >= 0, "L7 has fogged cells (%s)" % str(fogged))
	if fogged.x < 0:
		return
	var en := st.get_entity(int(st.active_enemy_slots[0])) if not st.active_enemy_slots.is_empty() else {}
	chk(not en.is_empty(), "L7 has an active enemy leader")
	if en.is_empty():
		return
	st.place_entity(en, fogged.x, fogged.y)
	chk(m.visible_occ(fogged.x, fogged.y) == 0 and st.get_occ(fogged.x, fogged.y) == int(en["id"]), "A figure on a fogged cell is hidden from the player")
	m.session.sel_tile = fogged
	m.session.dog_selected_eid = -1
	m.refresh()
	var fog_name := Loc.terrain(str(m.dog_engine.data.tile_entry(st.level, st.fog_tile).get("name", "")))
	chk(m.hud._hud_mode == "EMPTY" and m.hud._la_str == fog_name, "HUD shows the fog terrain on a fogged cell (%s / %s)" % [m.hud._la_str, fog_name])
	m.play_input.tile_left(fogged.x, fogged.y)
	chk(not m.overlays.is_open() and not m.action_menu.is_open(), "Clicking a fogged cell does not reveal the figure")
	chk(st.view_tile(fogged.x, fogged.y) == st.fog_tile, "Displayed tile of a fogged cell is the fog tile")
	chk(not m.map_view.has_method("_is_visible_in_fog"), "Map view uses the engine fog, not a radius of its own")


func _test_submap_and_bardolo(m: Node) -> void:
	print("-- L12 -> L20 sub-map during end_turn, player-controlled Bardolo")
	await _start(m, 12)
	var eng: DogEngine = m.dog_engine
	var st: DogState = eng.state
	var raven := st.get_entity(9)
	st.place_entity(raven, 11, 2)
	var et: Dictionary = m.replay.end_turn()
	chk(st.level == 20 and eng.state == st, "Raven at (11,2) switches level 12 to sub-map 20 during end_turn (level=%d)" % eng.state.level)
	chk(m.session.shown_level == 20 and m.map_view.replay_entities.is_empty(), "Map view follows the switch; the L12 replay is not drawn on the new map")
	chk(st.events.filter(func(ev: Dictionary) -> bool: return str(ev["type"]) == "submap").is_empty(), "The submap event is taken")
	var sheet: Texture2D = DosAssets.get_tiles(eng.data.tile_set(st.level))
	chk(sheet != null and sheet.resource_path == "res://assets/tiles/mappic20.png", "Tile sheet of map 20 is used")
	var max_cam: float = float(st.map_w + 1) * MapView.TILE * m.map_view.zoom
	chk(m.map_view.cam.x <= max_cam and m.map_view.cam.y <= float(st.map_h + 1) * MapView.TILE * m.map_view.zoom, "Camera is inside the 20 map (%s)" % str(m.map_view.cam))
	await _drain(m)
	chk(m.session.flow_state == "play" and st.campaign_level() == 12, "Play continues; campaign level stays 12")
	var leaders: Array = m.player_leaders()
	var extra := -1
	for lid in leaders:
		var key_found := false
		for hn in st.hero_ids_by_name:
			if int(st.hero_ids_by_name[hn]) == int(lid):
				key_found = true
		if not key_found:
			extra = int(lid)
	chk(extra > 0, "A faction-0 leader outside the hero list (Bardolo) is player-controlled (%s)" % str(leaders))
	chk(leaders.has(int(st.hero_ids_by_name.get("Xhor", -1))), "Xhor is player-controlled on L20")
	if extra > 0:
		m.play_input.jump_to_leader("Xhor")
		chk(m.session.dog_selected_eid == int(st.hero_ids_by_name["Xhor"]), "F6 puts the cursor on Xhor")
		var be := st.get_entity(extra)
		be["acted"] = 0
		m.play_input.tile_left(int(be["x"]), int(be["y"]))
		chk(m.action_menu.is_open(), "Clicking Bardolo opens his command menu")
		m.action_menu.close()
		chk(m.play_input.active_leader_id() == extra, "Bardolo is the active leader once selected")
	for hn in st.benched_heroes:
		chk(not leaders.has(int(st.hero_ids_by_name.get(hn, -1))) or st.entities.has(int(st.hero_ids_by_name.get(hn, -1))), "Benched hero %s is not offered" % hn)


func _test_quake(m: Node) -> void:
	print("-- quake notice")
	await _start(m, 7)
	m.dog_engine.state.add_event({"type": "quake", "duration": DogLevels.QUAKE_DUR})
	m.after_action()
	chk(m.map_view.is_shaking() and m.dog_engine.state.events.is_empty(), "Quake event shakes the map")
	await create_timer(1.2).timeout
	chk(not m.map_view.is_shaking(), "Shake ends")


## The information screen names A1/A2 from the item table for faction 0 and from the display
## names of DS:0x862A for every other faction (MOD 16:0x9A77E).
func _test_equipment_mouse(m: Node) -> void:
	print("-- mouse on the equipment screen")
	m.flow.new_campaign()
	m.flow.advance_story()
	var heroes: Array = m.dog_engine.state.recruiters
	chk(m.session.flow_state == "equip" and heroes.size() == 2 and m.overlays._leader_id == int(heroes[0]), "The equipment screen opens with the first hero")
	var row_y := 604.0
	var slots: Array = heroes.map(func(h: Variant) -> Array: return (m.dog_engine.state.get_entity(int(h))["equip_slots"] as Array).duplicate())
	await _click_overlay(m, Vector2(480, row_y))
	chk(m.overlays._leader_id == int(heroes[1]), "A click on the second figure shows the second hero")
	await _click_overlay(m, Vector2(408, row_y))
	chk(m.overlays._leader_id == int(heroes[0]), "A click on the first figure goes back to the first hero")
	await _click_overlay(m, Vector2(20, 20), MOUSE_BUTTON_WHEEL_DOWN)
	chk(m.overlays._leader_id == int(heroes[1]), "The wheel goes to the next hero")
	await _click_overlay(m, Vector2(20, 20), MOUSE_BUTTON_WHEEL_UP)
	chk(m.overlays._leader_id == int(heroes[0]), "The wheel goes back")
	chk(heroes.map(func(h: Variant) -> Array: return m.dog_engine.state.get_entity(int(h))["equip_slots"]) == slots, "Changing the hero leaves the equipment as it is")
	var raven: Dictionary = m.dog_engine.state.get_entity(int(heroes[0]))
	await _click_overlay(m, Vector2(218, 300))
	chk(m.overlays._equip_focus == 1 and _plain(raven["equip_slots"]) == _plain(slots[0]), "The first click on a slot only marks it")
	await _click_overlay(m, Vector2(218, 222))
	await _click_overlay(m, Vector2(218, 222))
	chk(int(raven["equip_slots"][0]) == 0 and _plain(m.dog_engine.state.party_bag) == _plain([slots[0][0]]), "A click on the marked slot takes the item")
	await _click_overlay(m, Vector2(218, 222))
	chk(_plain(raven["equip_slots"]) == _plain(slots[0]) and m.dog_engine.state.party_bag.is_empty(), "The next one puts it back")
	await _click_overlay(m, Vector2(552, row_y))
	chk(m.session.flow_state == "chapter", "A click on the door goes on to the chapter card")


func _click_overlay(m: Node, at: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	await process_frame
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.position = at
	m.overlays._gui_input(ev)
	await process_frame


func _test_equipment_names(m: Node) -> void:
	print("-- equipment names on the information screen")
	await _start(m, 7)
	var st: DogState = m.dog_engine.state
	var boss: Dictionary = st.get_entity(int(st.enemy_ids_by_slot[0]))
	var bd: Dictionary = m.play_input.leader_dict(boss)
	chk(bd["equip_names"] == ["Skelettstab", "Skelettschild"], "L7 enemy leader shows its display names (15, 16)")
	var raven: Dictionary = st.get_entity(9)
	raven["equip_slots"] = [2, 0, 0]
	var rd: Dictionary = m.play_input.leader_dict(raven)
	chk(rd["equip_names"][0] == str(m.dog_engine.data.get_item(2)["name"]) and rd["equip_names"][1] == "Nichts", "Player leader shows item-table names")
	chk(m.overlays.item_info(2)["name"] == m.dog_engine.data.get_item(2)["name"], "Overlay item names come from the game data")
	var forged := raven.duplicate(true)
	forged["le"] = "7<img src=x>"
	chk(m.play_input.leader_dict(forged)["le"] is int, "What a saved game holds in the place of a number is shown as a number")


func _test_rest(m: Node) -> void:
	print("-- the game stands still while another window has the focus")
	m.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	chk(paused and m.pause_sign.visible, "Without the focus the game pauses and says so")
	RenderingServer.frame_post_draw.emit() # without a window none is drawn
	chk(not RenderingServer.render_loop_enabled, "After that picture it draws nothing")
	m.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	chk(not paused and RenderingServer.render_loop_enabled, "With the focus it goes on")
	var api := AgentAPI.new()
	m.dog_api = api
	m.rest(true)
	chk(paused, "An API server nobody has called does not keep the game awake")
	m.rest(false)
	api.in_use = true
	m.rest(true)
	chk(not paused and RenderingServer.render_loop_enabled, "A program that plays through the API needs no focus")
	m.dog_api = null
	api.free()


func _clear_dir(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(path)
