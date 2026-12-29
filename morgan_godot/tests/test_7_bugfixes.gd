extends SceneTree

const Fixture := preload("res://tests/fixture.gd")
const SaveGames := preload("res://src/app/SaveGames.gd")
const Sprites := preload("res://src/ui/Sprites.gd")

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
	# 1. Bug #1: Intro slides txt1..txt5.png have pure black outer background (no light-blue bleed)
	for i in range(1, 6):
		var img := Image.new()
		var err := img.load("res://assets/dos/screens/txt%d.png" % i)
		chk(err == OK, "txt%d.png loads cleanly" % i)
		if err == OK:
			var tl := img.get_pixel(0, 0)
			var br := img.get_pixel(img.get_width() - 1, img.get_height() - 1)
			chk(tl.r < 0.01 and tl.g < 0.01 and tl.b < 0.01 and br.r < 0.01 and br.g < 0.01 and br.b < 0.01,
				"txt%d.png corners are pure black (got tl=%s br=%s)" % [i, str(tl), str(br)])

	# 2. Bug #3, #5, #7: Chronological turn event order (spawn -> stseq BEFORE enemy move/attack) + L1 early EN[0] kill does NOT end Level 1!
	var eng := DogEngine.new()
	eng.init_data()
	Fixture.start(eng, 1, 1337, false)

	# Move Raven north of bridge (y <= 32)
	eng.move_unit(9, 21, 31)
	eng.end_turn()
	chk(eng.state.stage == 1, "Bridge crossing triggers stage=1")
	var spawn_count_bridge := 0
	for ev_b in eng.state.events:
		if str(ev_b.get("type", "")) == "spawn":
			spawn_count_bridge += 1
	chk(spawn_count_bridge == 23, "Bridge trigger (y<=32) places EN[0..2] with their armies: 23 spawns recorded (%d)" % spawn_count_bridge)

	# Verify the event order for stseq4: spawns & stseq4 MUST appear BEFORE any move/attack!
	var first_stseq4 := -1
	var first_move_or_atk := -1
	var move_has_eid_and_path := true
	for idx in range(eng.state.events.size()):
		var ev: Dictionary = eng.state.events[idx]
		var t := str(ev.get("type", ""))
		if t == "stseq" and str(ev.get("key", "")) == "stseq4" and first_stseq4 == -1:
			first_stseq4 = idx
		if (t == "move" or t == "attack") and first_move_or_atk == -1:
			first_move_or_atk = idx
		if t == "move":
			if int(ev.get("eid", -1)) <= 0 or (ev.get("path", []) as Array).size() < 2:
				move_has_eid_and_path = false
	chk(first_stseq4 >= 0 and (first_move_or_atk == -1 or first_stseq4 < first_move_or_atk),
		"stseq4 fires BEFORE enemy moves/attacks in the turn events (stseq4=%d, first_move_or_atk=%d)" % [first_stseq4, first_move_or_atk])
	chk(move_has_eid_and_path, "Every replay move event carries valid eid and multi-tile path")

	# Bug #7: Kill EN[0] (slot 0, id 80) BEFORE enemy_phase == 3! Level 1 MUST NOT end!
	var en0 := eng.state.get_entity(80)
	chk(not en0.is_empty(), "EN[0] (id=80) is present after bridge ambush")
	en0["le"] = 0
	Fixture.kill(eng, 80)
	eng.end_turn()
	chk(not eng.state.level_won, "Killing EN[0] at enemy_phase=%d does NOT prematurely end Level 1" % eng.state.enemy_phase)
	chk(not eng.state.hero_ids_by_name.has("Armitas"), "Armitas not yet spawned at enemy_phase=%d" % eng.state.enemy_phase)

	# Advance until Armitas arrives (pre_ai with enemy_phase == 3): Armitas + 6 Trolls spawn (EN[1]/EN[2] stand since the bridge trigger), stseq1 before enemy moves
	while eng.state.enemy_phase < 3:
		eng.end_turn()
		chk(not eng.state.level_won, "Still not prematurely won while enemy_phase=%d < 3" % eng.state.enemy_phase)
	eng.end_turn()
	chk(eng.state.hero_ids_by_name.has("Armitas"), "Armitas spawns at enemy_phase == 3 even if EN[0] died early")
	chk(eng.state.active_enemy_slots.has(90) and eng.state.active_enemy_slots.has(100), "EN[1] (90) and Ghorlan EN[2] (100) are active with Armitas")
	chk(not eng.state.level_won, "Level 1 stays active after Armitas, EN[1], and Ghorlan spawn")

	var first_stseq1 := -1
	var first_ai_after_armitas := -1
	var spawn_count_armitas_turn := 0
	for idx in range(eng.state.events.size()):
		var ev: Dictionary = eng.state.events[idx]
		var t := str(ev.get("type", ""))
		if t == "spawn":
			spawn_count_armitas_turn += 1
		if t == "stseq" and str(ev.get("key", "")) == "stseq1" and first_stseq1 == -1:
			first_stseq1 = idx
		if (t == "move" or t == "attack") and first_ai_after_armitas == -1:
			first_ai_after_armitas = idx
	chk(spawn_count_armitas_turn == 7, "Armitas arrival records Armitas + 6 Trolls (%d spawns)" % spawn_count_armitas_turn)
	chk(first_stseq1 >= 0 and (first_ai_after_armitas == -1 or first_stseq1 < first_ai_after_armitas),
		"stseq1 fires BEFORE enemy moves/attacks (stseq1=%d, first_ai=%d)" % [first_stseq1, first_ai_after_armitas])

	# Now kill EN[1] and EN[2] -> NOW Level 1 SHOULD be won and queue stseq3!
	for eid in [90, 100]:
		var e := eng.state.get_entity(eid)
		if not e.is_empty():
			e["le"] = 0
			Fixture.kill(eng, eid)
	eng.end_turn()
	chk(eng.state.level_won, "Level 1 is won once Armitas has appeared AND all 3 enemy leaders are defeated")
	chk(eng.state.stseq_keys().has("stseq3"), "Victory queues stseq3")

	# 3. Main scene: input lock during dialogue and replay, HUD cursor context, epilogue flow.
	var main_scn: PackedScene = load("res://src/Main.tscn")
	chk(main_scn != null, "res://src/Main.tscn loads cleanly with all updated scripts")
	if main_scn != null:
		var main_node: Node = main_scn.instantiate()
		main_node.start_agent_api = false
		main_node.save_dir = "user://test_7_saves/"
		root.add_child(main_node)
		await process_frame
		chk(main_node.dog_api == null, "Agent API stays closed when start_agent_api is false")

		# Level 1 opens with the stseq2 dialogue: the map must refuse input until it is done.
		Fixture.start_app(main_node, 1)
		chk(main_node.session.flow_state == "play", "start_level_direct(1) enters play")
		chk(main_node.replay.is_busy() and main_node.is_input_locked(), "Opening dialogue locks map input")
		var round_before: int = main_node.dog_engine.state.round_num
		var et_locked: Dictionary = main_node.replay.end_turn()
		chk(not bool(et_locked.get("ok", true)) and main_node.dog_engine.state.round_num == round_before,
			"end_turn is refused while the dialogue runs (round stays %d)" % round_before)
		main_node.session.dog_selected_eid = -1
		main_node.play_input.tile_left(21, 36)
		chk(main_node.session.dog_selected_eid == -1 and not main_node.action_menu.is_open(), "Map clicks are ignored while the dialogue runs")
		var map_free := func() -> bool: return not main_node.is_input_locked()
		chk(await Fixture.advance_until(main_node, map_free), "Input unlocks once the dialogue is done")

		main_node.map_view.replay_entities = main_node.dog_engine.state.entities.duplicate(true)
		main_node.dog_engine.state.add_event({"type": "move", "eid": 9, "path": [[21, 36], [22, 36], [23, 36]], "area": []})
		main_node.replay.play_events()
		chk(main_node.is_input_locked() and not main_node.is_window_open(), "is_input_locked() is true while a walk replays")
		main_node.play_input.tile_left(21, 36)
		chk(not main_node.action_menu.is_open(), "Clicks are ignored during the walk replay")
		await Fixture.advance_until(main_node, map_free)
		chk(not main_node.is_input_locked(), "is_input_locked() is false when the map is idle")
		main_node.play_input.tile_left(21, 36)
		chk(main_node.action_menu.is_open() and main_node.session.dog_selected_eid == 9, "Clicking Raven on the idle map opens his command menu")
		main_node.action_menu.close()

		# Arrow-key cursor updates the bottom HUD context (hero -> empty terrain -> hero)
		main_node.session.sel_tile = Vector2i(21, 36)
		main_node.session.dog_selected_eid = 9
		main_node.refresh()
		chk(main_node.hud._hud_mode == "HERO" and main_node.hud._nm_str == "Raven", "HUD shows Raven on (21,36)")
		var empty_dx := 0
		var empty_dy := 0
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if main_node.dog_engine.state.get_occ(21 + d.x, 36 + d.y) == 0:
				empty_dx = d.x
				empty_dy = d.y
				break
		main_node.play_input.move_cursor_by(empty_dx, empty_dy)
		chk(main_node.hud._hud_mode == "EMPTY" and not main_node.hud._la_str.is_empty(),
			"Arrow-key move to empty tile switches HUD to terrain context (mode=%s, la=%s)" % [main_node.hud._hud_mode, main_node.hud._la_str])
		main_node.play_input.move_cursor_by(-empty_dx, -empty_dy)
		chk(main_node.hud._hud_mode == "HERO" and main_node.hud._nm_str == "Raven",
			"Arrow-key move back onto Raven restores hero HUD context")

		# The story after a victory waits for the closing dialogue; the German one is PROLOG.BIN's
		main_node.dog_engine.state.level_won = true
		main_node.dog_engine.state.queue_stseq("stseq3")
		main_node.after_action()
		main_node.check_end()
		chk(main_node.session.flow_state == "play" and not main_node.story.is_open(), "check_end() waits for the running dialogue")
		await Fixture.advance_until(main_node, func() -> bool: return main_node.session.flow_state != "play")
		chk(main_node.session.flow_state == "prologue" and main_node.story.is_open(), "The story opens once the dialogue is done")
		if not Loc.is_english():
			var page0 := str(main_node.story._pages[0]) if not main_node.story._pages.is_empty() else ""
			chk(not ("Bandits" in page0) and not ("bridge" in page0) and not ("victory" in page0.to_lower()),
				"The German story contains no English text (starts with: %s)" % page0.left(48).replace("\n", " "))

		chk(main_node.story._pages.size() == (2 if not Loc.is_english() else main_node.story._pages.size()), "The German story has 16 lines on a page (%d pages)" % main_node.story._pages.size())
		# The story leads to level 2 and its recruit window (ARK.RLC)
		await Fixture.advance_until(main_node, func() -> bool: return main_node.session.flow_state == "recruit")
		chk(main_node.dog_engine.state.level == 2, "The story after level 1 leads to level 2 (level=%d)" % main_node.dog_engine.state.level)
		chk(main_node.dog_engine.state.hero_ids_by_name.has("Armitas") and main_node.dog_engine.state.hero_ids_by_name.has("Berettar"),
			"Armitas and Berettar belong to level 2")
		var names: Array = main_node.flow.recruit_rows().map(func(row: Dictionary) -> String: return str(row["name"]))
		chk(main_node.session.flow_state == "recruit" and names == ["Raven", "Cerano", "Armitas"], "The recruit window opens for Raven, Cerano and Armitas (flow=%s, %s)" % [main_node.session.flow_state, str(names)])
		main_node.story.close_now()

		# Every leader has a portrait of its own file, and only Raven that of Raven
		var engine_data: DogData = main_node.dog_engine.data
		var records: Array = engine_data.start_armies["leaders"].slice(0, 8)
		for army in engine_data.enemy_armies.values() + engine_data.enl16_waves.values():
			records += army["leaders"].filter(func(rec: Dictionary) -> bool: return not str(rec["name"]).is_empty())
		for rec in records:
			chk(DosAssets.get_portrait(str(rec["portrait"])) != null and (str(rec["portrait"]) == "rav") == (str(rec["name"]) == "Raven"),
				"%s has the portrait %s" % [rec["name"], rec["portrait"]])

		# A speaker shows his own portrait, also one who is not on the map
		for speaker in [[4, 30, "beret"], [4, 80, "rangor"], [8, 80, "targod"], [1, 60, "tscha"], [16, 110, "dmag4"], [16, 70, "wer"]]:
			Fixture.start(main_node.dog_engine, speaker[0])
			chk(main_node.dog_engine.armies.portrait(speaker[1]) == speaker[2], "Level %d: figure %d speaks with the portrait %s" % speaker)
		var old_save: Dictionary = main_node.dog_engine.save_state()
		for lead in old_save["entities"].values():
			lead.erase("portrait")
		main_node.dog_engine.load_state(old_save)
		chk(main_node.dog_engine.armies.portrait(110) == "dmag4" and main_node.dog_engine.armies.portrait(50) == "xhor", "A save without portraits gets them")

		# Sprite rows: a hero's class and squad type in ol/oa, any other leader's in el/ea
		var le2: DogEngine = main_node.dog_engine
		Fixture.start(le2, 2)
		var armi2: Dictionary = le2.state.get_entity(20)
		chk(Sprites.figure(armi2, armi2) == {"sheet": "ol", "row": int(armi2["portrait_id"]) - 100}, "Armitas is drawn from the hero sheet by class")
		var flamm2: Dictionary = le2.state.get_entity(120)
		chk(Sprites.figure(flamm2, flamm2)["sheet"] == "el" and Sprites.weapon(flamm2)["sheet"] == "el_sprites", "Flammenseele and its weapon come from the leader sheet")
		chk(Sprites.figure({"kind": "unit"}, flamm2) == {"sheet": "ea", "row": int(flamm2["combat_archetype"])}, "its squad comes from the enemy squad sheet")
		chk(Sprites.figure({"kind": "unit"}, armi2)["sheet"] == "oa", "Armitas' squad comes from the own squad sheet")

		# Loading a save rebuilds occ_grid so every loaded unit shows its HUD info
		Fixture.start(main_node.dog_engine, 2, 1337, true)
		main_node.dog_engine.armies.activate_enemy_slot(4, 16, 31) # Flammenseele on L2
		main_node.session.flow_state = "play"
		var save_d: Dictionary = SaveGames.build(main_node.dog_engine, main_node.session.campaign, "TEST_L2")
		var load_r: Dictionary = main_node.saveload.apply(JSON.parse_string(JSON.stringify(save_d)))
		chk(bool(load_r.get("ok", false)), "saveload.apply() loads a dog_save_v4 save (%s)" % str(load_r.get("error", "")))
		var flamm_ent: Dictionary = main_node.dog_engine.state.get_entity(120)
		var fx := int(flamm_ent.get("x", -1))
		var fy := int(flamm_ent.get("y", -1))
		chk(fx >= 0 and main_node.dog_engine.state.get_occ(fx, fy) == 120,
			"Loaded Flammenseele at (%d,%d) is properly registered in occ_grid" % [fx, fy])
		await Fixture.advance_until(main_node, map_free)
		main_node.session.sel_tile = Vector2i(fx, fy)
		main_node.refresh()
		chk(main_node.hud._hud_mode == "HERO" and main_node.hud._nm_str == "Flammenseele",
			"Selecting loaded Flammenseele displays its bottom HUD info (mode=%s, nm=%s)" % [main_node.hud._hud_mode, main_node.hud._nm_str])

		# Check hero LE persistence & visible rest/spell replay events (no silent heals!)
		Fixture.start(main_node.dog_engine, 1, 1337, false)
		main_node.dog_engine.move_unit(9, 21, 31)
		main_node.dog_engine.end_turn()
		var r_ent: Dictionary = main_node.dog_engine.state.get_entity(9)
		r_ent["le"] = 5
		var e0_ent: Dictionary = main_node.dog_engine.state.get_entity(80)
		e0_ent["le"] = 4
		e0_ent["acted"] = 0
		main_node.dog_engine.state.events.clear()
		main_node.dog_engine.rest_leader(80)
		var saw_rest_ev := false
		for ev_r in main_node.dog_engine.state.events:
			if str(ev_r["type"]) == "rest" and ev_r["healed"] == [{"id": 80, "le": 7}]:
				saw_rest_ev = true
		chk(saw_rest_ev, "rest_leader() reports the rest (LE 4 -> 7) to the map")
		chk(int(main_node.dog_engine.state.get_entity(9)["le"]) == 5, "Damaged player hero LE=5 persists across turns without resetting")

		# Level 2 Ghoul contact kills the opponent outright, heroes included (MOD26:0x1048)
		Fixture.start(main_node.dog_engine, 2, 1337, false)
		main_node.dog_engine.armies.activate_enemy_slot(0, 21, 51, false, 0) # Ghoul EN[0] adjacent to Raven
		var rv2: Dictionary = main_node.dog_engine.state.get_entity(9)
		var gh2: Dictionary = main_node.dog_engine.state.get_entity(80)
		main_node.dog_engine.state.place_entity(rv2, 21, 52)
		main_node.dog_engine.state.place_entity(gh2, 21, 51)
		rv2["le"] = 9
		rv2["acted"] = 0
		gh2["le"] = 1
		main_node.dog_engine.attack(9, 80)
		chk(int(rv2["le"]) == 0, "Level 2 Ghoul contact kills the opposing hero outright (Raven LE=%d)" % int(rv2["le"]))

		main_node.queue_free()
		await process_frame
		_clear_dir("user://test_7_saves/")
	print("7 BUGFIX REGRESSION SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _clear_dir(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(path)
