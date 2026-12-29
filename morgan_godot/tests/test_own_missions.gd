## Own campaigns: a campaign made here is played in the engine and in the game, from its
## file over the choice on the title screen to its ending.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")
const Campaign := preload("res://src/app/Campaign.gd")
const CampaignLibrary := preload("res://src/app/CampaignLibrary.gd")
const CampaignCodec := preload("res://src/app/CampaignCodec.gd")
const SaveGames := preload("res://src/app/SaveGames.gd")
const StoryText := preload("res://src/core/StoryText.gd")
const TEMPLATE := "res://data/templates/original_missions.json"
const SAVE_DIR := "user://test_own_campaigns/"
const W := 24
const H := 20

var passed := 0
var failed := 0
var grass := -1
var lava := -1
var template: Dictionary


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


func _init() -> void:
	template = JSON.parse_string(FileAccess.get_file_as_string(TEMPLATE))
	var eng := DogEngine.new()
	eng.init_data()
	for raw in range(256):
		var cost: int = eng.data.tile_move_cost(1, raw, 0) if raw < eng.data.lfc_tables["1"].size() else -1
		if grass < 0 and cost == 256:
			grass = raw
		if lava < 0 and cost >= 3000:
			lava = raw
	chk(grass >= 0 and lava >= 0, "Tiles to build with: %d and %d" % [grass, lava])

	_test_events(eng)
	_test_people(eng)
	_test_room(eng)
	_test_decision(eng)
	_test_tables(eng)
	_test_rules_of_own_missions(eng)
	_test_second_map(eng)
	_test_file_check()
	_test_campaign_files()
	await _test_view()
	await _test_game()
	print("OWN MISSIONS SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


# ------------------------------------------------------------------ the campaign

func _map(blocked: Array = []) -> String:
	var grid := PackedByteArray()
	grid.resize(64 * 65)
	grid.fill(lava)
	for y in range(H):
		for x in range(W):
			grid[y * 64 + x] = grass
	for c in blocked:
		grid[c[1] * 64 + c[0]] = lava
	return Marshalls.raw_to_base64(grid)


func _enemy(changes: Dictionary = {}) -> Dictionary:
	var rec: Dictionary = template["missions"][0]["army"][0].duplicate(true)
	rec.merge(changes, true)
	return rec


func _mission_of(level: int, changes: Dictionary = {}) -> Dictionary:
	var m := {"level": level, "title": "Karte %d" % level, "title_en": "Map %d" % level, "width": W, "height": H, "map": _map(),
		"tile_set": 1, "own_heroes": [{"hero": "Raven", "x": 3, "y": 3}], "must_survive": ["Raven"]}
	m.merge(changes, true)
	return m


func _campaign(missions: Array, changes: Dictionary = {}) -> Dictionary:
	var doc := {"format": "morgan-campaign", "version": 1, "id": "test", "name": "Die Probe", "name_en": "The Test",
		"starting_gold": 450, "missions": missions}
	doc.merge(changes, true)
	return JSON.parse_string(JSON.stringify(doc))


func _play(eng: DogEngine, doc: Dictionary, level: int = 1) -> void:
	eng.data.use_campaign(doc)
	chk(bool(eng.start_level(level)["ok"]), "Mission %d begins" % level)
	for lead in eng.state.entities.values():
		lead["xp_threshold"] = 999999


func _types(eng: DogEngine) -> Array:
	return eng.state.events.map(func(ev: Dictionary) -> String: return str(ev["type"]))


# -------------------------------------------------------------------- the engine

func _test_events(eng: DogEngine) -> void:
	print("-- events, chests, floods and deadly ground")
	_play(eng, _campaign([_mission_of(1, {
		"army": [_enemy()],
		"start_dialogues": ["hello"],
		"chests": [{"x": 5, "y": 3, "gold": 70, "xp": 4, "item_id": 6, "open_tile": lava, "sound": "page"},
			{"x": 7, "y": 3, "gold": 10, "opens": "hero"}],
		"floods": {"river": {"waves": [[[10, 10, lava]], [[11, 10, lava]], [[12, 10, lava]]], "per_round": 0}},
		"events": [
			{"id": "gate", "at": "move", "if": {"type": "at", "who": ["hero:Raven"], "rect": [6, 5, 8, 6]}, "do": [
				{"type": "tiles", "tiles": [[20, 2, lava], [21, 2, lava]]}, {"type": "sound", "sound": "recruit"},
				{"type": "view", "x": 20, "y": 2}, {"type": "quake", "duration": 0.4}, {"type": "dialogue", "dialogue": "gate"},
				{"type": "music", "player": 5, "computer": 0}, {"type": "flood", "flood": "river", "now": 1, "per_round": 1},
				{"type": "background", "background": 3}]},
			{"id": "gift", "at": "round", "times": 2, "do": [{"type": "treasure", "gold": 5, "xp": 1}]},
			{"id": "late", "at": "computer", "if": {"type": "event", "event": "gate", "rounds": 1}, "do": [
				{"type": "deadly", "tiles": [lava]}, {"type": "tiles", "tiles": [[1, 1, lava]]}]},
		]})]))
	var st := eng.state
	chk(st.stseq_keys() == ["hello"], "The opening dialogue of the mission")
	chk(st.party_bag.is_empty() and st.gold == 300, "An empty bag")
	eng.move_unit(9, 5, 3)
	chk(st.gold == 370 and st.party_bag == [6] and int(st.get_entity(9)["xp"]) >= 4 and st.get_tile(5, 3) == lava and _types(eng).has("chest") \
		and _types(eng).has("sound"), "A chest: gold, item, XP, its open picture and its sound")
	st.place_entity(st.get_entity(9), 6, 3)
	st.place_entity(st.get_entity(9), 5, 3)
	eng.levels.check_on_move_triggers(st.get_entity(9), 5, 3)
	chk(st.gold == 370, "It opens once")
	st.place_entity(st.get_entity(9), 7, 5)
	st.events.clear()
	eng.levels.check_on_move_triggers(st.get_entity(9), 7, 5)
	chk(_types(eng) == ["land", "land", "sound", "view", "quake", "stseq", "music", "land"], "A move starts an event with its actions in their order (%s)" % str(_types(eng)))
	chk(st.get_tile(20, 2) == lava and st.get_tile(10, 10) == lava and st.get_tile(11, 10) == grass and st.music == [5, 0] and st.battle_background == 3,
		"Tiles, the first wave, music and battle picture")
	eng.levels.check_on_move_triggers(st.get_entity(9), 7, 5)
	chk(st.events.size() == 8, "It happens once")
	var taken: Array = st.take_events()
	chk(taken.size() == 7 and taken[0] == {"type": "land", "tiles": [[20, 2, lava, grass], [21, 2, lava, grass]]}, "What changes the land at once is one event (%s)" % str(taken[0]))
	st.place_entity(st.get_entity(9), 1, 1)
	eng.end_turn()
	chk(st.gold == 375 and st.get_tile(11, 10) == lava and st.get_tile(12, 10) == grass and st.deadly_tiles.is_empty(), "The flood rises by one wave a round")
	var saved := eng.save_state()
	var again := _reloaded(eng).save_state()
	var plain := func(v: Variant) -> String: return str(JSON.parse_string(JSON.stringify(v, "", true)))
	var other: Array = saved.keys().filter(func(key: String) -> bool: return plain.call(saved[key]) != plain.call(again.get(key)))
	chk(other.is_empty(), "A saved battle goes on alike (%s)" % str(other))
	eng.end_turn()
	chk(st.gold == 380 and st.deadly_tiles == [lava] and int(st.get_entity(9)["le"]) == 0 and st.game_over, "Deadly ground kills who stands on it")


func _reloaded(eng: DogEngine) -> DogEngine:
	var other := DogEngine.new()
	other.data.use_campaign(eng.data.campaign)
	other.load_state(JSON.parse_string(JSON.stringify(eng.save_state())))
	return other


func _test_people(eng: DogEngine) -> void:
	print("-- leaders who come, change sides and go")
	_play(eng, _campaign([_mission_of(1, {
		"own_heroes": [{"hero": "Raven", "x": 3, "y": 3}, {"hero": "Armitas", "x": 3, "y": 16, "faction": 1, "guest": true, "squad_count": 3,
			"ai_target": "slot:0", "ai_mode": 1}],
		"army": [_enemy({"name": "Erster"}), null, _enemy({"name": "Zweiter", "drop_item": 5})],
		"reserve": {"third": _enemy({"name": "Dritter"})},
		"initial_enemies": [{"slot": 0, "x": 20, "y": 16, "squad_count": 4, "active": false}],
		"events": [
			{"id": "come", "at": "round", "if": {"type": "round", "n": 2}, "do": [
				{"type": "appear", "slot": 2, "cells": [[18, 3], [19, 3], [20, 3]], "squad_count": 2, "blink": true, "ai_mode": 1},
				{"type": "appear", "hero": "Cerano", "x": 10, "y": 10}]},
			{"id": "turn", "at": "round", "if": {"type": "round", "n": 3}, "do": [
				{"type": "side", "who": ["slot:2"], "side": 1}, {"type": "target", "who": ["slot:2"], "target": "slot:0"},
				{"type": "must_survive", "add": ["Cerano"], "remove": ["Raven"]}]},
			{"id": "go", "at": "round", "if": {"type": "round", "n": 4}, "do": [{"type": "leave", "who": ["slot:2"], "blink": true}]},
			{"id": "again", "at": "round", "if": {"type": "round", "n": 5}, "do": [{"type": "appear", "slot": 2, "army": "third", "x": 18, "y": 8, "compact": true}]},
			{"id": "there", "at": "round", "if": {"type": "round", "n": 6}, "do": [{"type": "appear", "slot": 0, "army": "third", "here": true, "active": false}]},
			{"id": "prison", "at": "round", "if": {"type": "round", "n": 7}, "do": [{"type": "map", "map": 2}]},
		]}),
		_mission_of(2, {"second_map_of": 1, "own_heroes": [{"hero": "Raven", "x": 8, "y": 8}], "initial_enemies": [{"slot": 0, "x": 15, "y": 15}]})]))
	var st := eng.state
	var armitas := st.get_entity(int(st.hero_ids_by_name["Armitas"]))
	chk(int(armitas["faction"]) == 1 and armitas["unit_ids"].size() == 3 and st.active_enemy_slots.has(int(armitas["id"])), "An ally whom the computer moves")
	chk(int(eng.armies.slot_lead(0)["x"]) == 20 and not st.active_enemy_slots.has(80), "A leader who stands still")
	chk(eng.armies.slot_lead(1).is_empty(), "An empty slot")
	var from := Vector2i(int(armitas["x"]), int(armitas["y"]))
	eng.end_turn()
	chk(Vector2i(int(armitas["x"]), int(armitas["y"])) != from, "The ally marches")
	st.events.clear()
	eng.end_turn()
	var second := eng.armies.slot_lead(2)
	chk(_types(eng).has("blink") and second["unit_ids"].size() == 2 and int(second["y"]) >= 0, "A leader and two units appear, blinking")
	chk(st.own_list.has(int(st.hero_ids_by_name["Cerano"])) and int(second["drop_item"]) == 5, "A hero joins; what the enemy carries")
	eng.end_turn()
	chk(int(second["faction"]) == 1 and int(st.ai_targets[int(second["id"])]) == 80 and st.must_survive == ["Cerano"], "He changes sides and has a new target")
	st.events.clear()
	eng.end_turn()
	chk(_types(eng).has("leave") and int(second["x"]) < 0 and not st.active_enemy_slots.has(int(second["id"])), "He leaves")
	eng.end_turn()
	second = eng.armies.slot_lead(2)
	chk(str(second["name"]) == "Dritter" and int(second["x"]) >= 0 and st.get_entity(int(second["id"])) == second, "Another leader takes his place")
	eng.armies.slot_lead(0)["unit_ids"].resize(2)
	var stood := Vector2i(int(eng.armies.slot_lead(0)["x"]), int(eng.armies.slot_lead(0)["y"]))
	eng.end_turn()
	var there := eng.armies.slot_lead(0)
	chk(str(there["name"]) == "Dritter" and Vector2i(int(there["x"]), int(there["y"])) == stood and there["unit_ids"].size() == 2, "An army is replaced where it stands")
	eng.end_turn()
	chk(st.level == 2 and st.campaign_level() == 1 and int(st.get_entity(9)["x"]) == 8 and int(eng.armies.slot_lead(0)["y"]) >= 0, "The battle goes on on the second map")


func _test_room(eng: DogEngine) -> void:
	print("-- room for everybody")
	var wall: Array = range(1, H).map(func(y: int) -> Array: return [6, y])
	var full := func(room: bool, cells: Array = [[12, 8], [13, 8]]) -> Array:
		_play(eng, _campaign([_mission_of(1, {"map": _map(wall), "make_room": room,
			"own_heroes": [{"hero": "Raven", "x": 4, "y": 4, "squad_count": 8}, {"hero": "Armitas", "x": 5, "y": 5, "squad_count": 8}],
			"army": [_enemy()], "initial_enemies": [{"slot": 0, "cells": cells, "squad_count": 5}]})]))
		return ["Raven", "Armitas", ""].map(func(who: String) -> Array:
			var lead: Dictionary = eng.armies.slot_lead(0) if who.is_empty() else eng.state.get_entity(int(eng.state.hero_ids_by_name[who]))
			return [Vector2i(int(lead["x"]), int(lead["y"]))] + lead["unit_ids"].map(func(id: int) -> Vector2i:
				return Vector2i(int(eng.state.get_entity(id)["x"]), int(eng.state.get_entity(id)["y"]))))
	var before: Array = full.call(false)
	chk(before[1][0] != Vector2i(5, 5) and (before[0] + before[1]).any(func(c: Vector2i) -> bool: return c.x == 6), "Without it a unit takes the place of a leader, and some stand in the wall")
	chk(before[2].size() == 2, "Who finds no cell in the list is missing")
	var after: Array = full.call(true)
	chk(after.map(func(g: Array) -> int: return g.size()) == [9, 9, 6], "With it everybody is there")
	chk(after[0][0] == Vector2i(4, 4) and after[1][0] == Vector2i(5, 5), "Each leader has his own cell")
	var all: Array = after[0] + after[1]
	chk(all.all(func(c: Vector2i) -> bool: return c.x < 6 and all.count(c) == 1), "Nobody stands in the wall, beyond it or on another")
	var closed: Array = full.call(true, [[6, 8], [12, 8]])[2]
	chk(closed[0] == Vector2i(12, 8) and closed.size() == 6, "A cell in the wall is passed over")
	var taken: Array = full.call(true, [[4, 4], [5, 5]])[2]
	chk(taken.size() == 6 and taken.all(func(c: Vector2i) -> bool: return c.x < 6 and c not in all), "Every cell taken: they come beside them")


func _test_decision(eng: DogEngine) -> void:
	print("-- victory and defeat")
	var mission := {"army": [_enemy()], "initial_enemies": [{"slot": 0, "x": 20, "y": 16, "squad_count": 0}],
		"victory": [{"if": {"type": "enemies_gone"}, "dialogues": ["won"]}, {"if": {"type": "at", "who": ["hero:Raven"], "south_of": 17}, "at": "round"}],
		"defeat": [{"if": {"type": "round", "n": 3, "from": true}, "text": "Zu spät", "text_en": "Too late"}]}
	var doc := _campaign([_mission_of(1, mission)])
	_play(eng, doc)
	eng.end_turn()
	chk(not eng.state.level_won and not eng.state.game_over, "The battle is open")
	eng.state.get_entity(80)["le"] = 0
	eng.rules.handle_death(80)
	eng.end_turn()
	chk(eng.state.level_won and eng.state.stseq_keys().has("won"), "No enemy is left: victory, with its dialogue")
	_play(eng, doc)
	eng.state.place_entity(eng.state.get_entity(9), 4, 18)
	eng.end_turn()
	chk(eng.state.level_won, "Victory at a place")
	_play(eng, doc)
	for _i in 3:
		eng.end_turn()
	chk(eng.state.game_over and eng.state.defeat_text == {"de": "Zu spät", "en": "Too late"}, "Out of time: defeat, with its text")


func _test_tables(eng: DogEngine) -> void:
	print("-- own values")
	var items: Array = eng.data.items.duplicate(true)
	items[1]["name"] = "Probeschwert"
	_play(eng, _campaign([_mission_of(7)], {"tables": {"items": items}}), 7)
	chk(str(eng.data.get_item(1)["name"]) == "Probeschwert" and eng.data.levels_by_id.size() == 1, "The campaign brings its own items")
	eng.set_party({"gold": 999, "heroes": {"Raven": {"class": 2, "xp": 33, "items": [1, 0, 6]}}}, 1)
	eng.prepare_level(7, 1, true)
	var raven := eng.state.get_entity(9)
	chk(eng.state.gold == 999 and int(raven["xp"]) == 33 and raven["equip_slots"].map(func(v: Variant) -> int: return int(v)) == [1, 0, 6] \
		and str(raven["title"]) == str(eng.data.classes[2]["title"]), "A party for a test play (%s)" % raven["title"])
	eng.data.use_campaign({})
	chk(str(eng.data.get_item(1)["name"]) != "Probeschwert" and eng.data.levels_by_id.size() == 17, "The original has its own again")


func _test_rules_of_own_missions(eng: DogEngine) -> void:
	print("-- what own missions rely on")
	var copied := eng.state.copy()
	eng.state.set_tile(1, 1, 77)
	eng.state.set_occ(1, 1, 9)
	eng.state.fog_mask[5] = 1
	chk(copied.get_tile(1, 1) != 77 and copied.get_occ(1, 1) != 9 and copied.fog_mask[5] == 0, "A copied state keeps its map (a turn begins anew after a promotion)")

	var gone := {"army": [_enemy()], "initial_enemies": [{"slot": 0, "x": 20, "y": 16, "active": false}], "victory": [{"if": {"type": "enemies_gone"}}]}
	_play(eng, _campaign([_mission_of(1, gone)]))
	eng.end_turn()
	chk(not eng.state.level_won, "An enemy who stands still is still there")
	_play(eng, _campaign([_mission_of(1, gone)]))
	_kill(eng, 80)
	eng.end_turn()
	chk(eng.state.level_won, "The only enemy falls in round 1: victory")
	eng.levels.lose("late")
	chk(eng.state.level_won and not eng.state.game_over, "A decided battle stays decided")

	var march := {"army": [_enemy({"bb_or_ai": 1, "tactic": 0})], "initial_enemies": [{"slot": 0, "x": 20, "y": 10, "squad_count": 0}], "enemy_targets": ["waypoint"], "waypoint": {"x": 4, "y": 10}}
	_play(eng, _campaign([_mission_of(1, march)]))
	eng.end_turn()
	var first := Vector2i(int(eng.state.get_entity(80)["x"]), int(eng.state.get_entity(80)["y"]))
	for stop in [false, true]:
		_play(eng, _campaign([_mission_of(1, march.merged({"closed_cells": [[first.x, first.y]], "closed_cells_stop": stop}))]))
		eng.end_turn()
		chk((int(eng.state.get_entity(80)["x"]) == 20) == stop, "A closed cell on the way %s" % ("stops him as in the original" if stop else "is passed by"))

	_play(eng, _campaign([_mission_of(1, {"army": [_enemy()], "initial_enemies": [{"slot": 0, "x": 20, "y": 16}]})]))
	for who in ["enemy", "squad:0", "own", "hero"]:
		chk(not eng.events.met({"type": "dead", "who": [who]}), "Alive: %s" % who)
	chk(eng.events.met({"type": "dead", "who": ["ally"]}), "There are no allies")

	_play(eng, _campaign([_mission_of(1, {"own_heroes": [{"hero": "Raven", "x": 3, "y": 3}, {"hero": "Cerano", "x": 3, "y": 12, "faction": 1, "squad_count": 3}]})]))
	var st := eng.state
	var cerano := int(st.hero_ids_by_name["Cerano"])
	eng.events._run({"type": "side", "who": ["hero:Cerano"], "side": 0})
	chk(st.own_list.has(cerano) and not st.active_enemy_slots.has(cerano), "An ally becomes a hero of the player")
	eng.events._run({"type": "side", "who": ["hero:Cerano"], "side": 2})
	chk(not st.own_list.has(cerano) and st.active_enemy_slots.has(cerano), "... and an enemy")
	eng.events._run({"type": "leave", "who": ["hero:Cerano"]})
	eng.events._run({"type": "appear", "hero": "Cerano", "x": 10, "y": 10})
	chk(st.get_entity(cerano)["unit_ids"].size() == 3 and int(st.get_entity(cerano)["faction"]) == 0, "He comes back with as many units as he had")
	eng.events._run({"type": "behaviour", "who": ["hero:Cerano"], "tactic": 2, "ai_mode": 3})
	st.get_entity(cerano).merge({"le": 2, "flags": 5}, true)
	eng.prepare_level(1, 1, true)
	cerano = int(eng.state.hero_ids_by_name["Cerano"])
	chk(int(eng.state.get_entity(cerano)["tactic"]) == 0 and not eng.state.get_entity(cerano).has("ai_mode"), "The next mission knows nothing of his behaviour in this one")

	_play(eng, _campaign([_mission_of(1, {"army": [_enemy()], "initial_enemies": [{"slot": 0, "x": 20, "y": 16, "units": [[19, 16], [18, 16], [17, 16]], "squad_count": 2}]})]))
	chk(eng.armies.slot_lead(0)["unit_ids"].size() == 2, "As many units on given cells as wanted")

	var items: Array = eng.data.items.duplicate(true)
	items[1]["special"] = {"command_radius_bonus": 3}
	items[2]["special"] = {"bb_bonus": 3}
	var radius := {}
	for item in [0, 1, 2]:
		eng.data.use_campaign(_campaign([_mission_of(1, {"own_heroes": [{"hero": "Raven", "x": 3, "y": 3, "recruits": false}]})], {"tables": {"items": items}}))
		eng.set_party({"heroes": {"Raven": {"items": [item, 4, 0]}}}, 1)
		eng.prepare_level(1, 1, true)
		eng.deploy_level(true)
		radius[item] = eng.command_radius(eng.state.get_entity(9))
	chk(radius[1] == radius[0] + 3 and radius[2] == radius[0] + 3, "Both ways of a longer command radius (%s)" % str(radius))
	chk(int(eng.state.get_entity(9)["equip_ap_bonus"]) > 0, "Items work for a hero who does not recruit")


func _kill(eng: DogEngine, id: int) -> void:
	eng.state.get_entity(id)["le"] = 0
	eng.rules.handle_death(id)


func _test_second_map(eng: DogEngine) -> void:
	print("-- the second map")
	_play(eng, _campaign([
		_mission_of(1, {"own_heroes": [{"hero": "Raven", "x": 3, "y": 3}, {"hero": "Cerano", "x": 8, "y": 3}], "army": [_enemy(), _enemy()],
			"initial_enemies": [{"slot": 0, "x": 20, "y": 16}, {"slot": 1, "x": 20, "y": 6}], "victory": [{"if": {"type": "enemies_gone"}}]}),
		_mission_of(2, {"second_map_of": 1, "own_heroes": [{"hero": "Raven", "x": 8, "y": 8, "squad_count": 2}, {"hero": "Cerano", "x": 8, "y": 8, "faction": 1, "ai_mode": 2, "ai_target": "self"}],
			"initial_enemies": [{"slot": 0, "x": 15, "y": 15}], "closed_cells": [[2, 2]], "start_dialogues": ["there"], "victory": [{"if": {"type": "enemies_gone"}}]})]))
	_kill(eng, 80)
	_kill(eng, 90)
	eng.levels.enter_map(2)
	var st := eng.state
	var cerano := st.get_entity(int(st.hero_ids_by_name["Cerano"]))
	chk(int(eng.armies.slot_lead(0)["x"]) < 0, "Who has fallen does not return")
	chk(st.get_entity(9)["unit_ids"].size() == 2 and int(cerano["faction"]) == 1 and int(cerano["ai_mode"]) == 2 and st.active_enemy_slots.has(int(cerano["id"])),
		"The heroes come as their entries say")
	chk(int(cerano["x"]) >= 0 and st.get_occ(int(cerano["x"]), int(cerano["y"])) == int(cerano["id"]) and st.get_occ(8, 8) == 9, "Two on one cell: the second beside it")
	chk(st.get_occ(2, 2) == DogState.MARKER_ID and st.stseq_keys() == ["there"], "Its closed cells and dialogues")
	eng.end_turn()
	chk(not st.level_won, "Without an enemy so far the battle is open")


func _test_file_check() -> void:
	print("-- files")
	chk(CampaignLibrary.check(_campaign([_mission_of(1)])).is_empty(), "A usable campaign")
	for bad in [{"id": "original"}, {"id": "../x"}, {"version": 9}, {"missions": []}, {"name": ""}]:
		chk(not CampaignLibrary.check(_campaign([_mission_of(1)], bad)).is_empty(), "Refused: %s" % str(bad))
	for bad in [{"map": "AAAA"}, {"width": 65}, {"own_heroes": [{"hero": "Niemand", "x": 1, "y": 1}]}, {"second_map_of": 9}]:
		chk(not CampaignLibrary.check(_campaign([_mission_of(1, bad)])).is_empty(), "Refused: a mission with %s" % str(bad))
	for bad in [{"own_heroes": null}, {"width": null}, {"height": []}, {"second_map_of": null}, {"second_map_of": 1}, {"ai_order": 2e9}, {"waypoint": null},
			{"briefing": 3}, {"story": []}, {"must_survive": "Raven"}, {"battle_background": 100}, {"army": [{"rank": 2e9}]}, {"army": range(9).map(func(_i: int) -> Variant: return null)},
			{"own_heroes": [{"hero": "Raven", "x": 3, "y": 3, "squad_count": 2e9}]}, {"events": [{"id": "a", "at": "move"}]}, {"victory": [{}]},
			{"victory": [{"if": {"type": "dead", "who": []}}]}, {"terrain": {"3": 5000}}, {"initial_enemies": [{"slot": 0}]},
			{"events": [{"id": "a", "at": "move", "do": [{"type": "appear", "slot": 1}]}]}, {"events": [{"id": "a", "at": "move", "do": [{"type": "map", "map": 7}]}]},
			{"events": [{"id": "a", "at": "move", "do": []}, {"id": "a", "at": "move", "do": []}]}, {"fog": {"open": [3]}},
			{"light": {"time": "midnight"}}, {"light": {"weather": "rain", "strength": 4}}, {"light": {"haze": 101}}]:
		chk(not CampaignLibrary.check(_campaign([_mission_of(1, bad)])).is_empty(), "Refused: a mission with %s" % str(bad).left(90))
	for bad in [{"format": 3}, {"format": []}, {"version": "1"}, {"id": "Original"}, {"id": "Müller"}, {"id": "a b"}, {"name": "x".repeat(61)}, {"translations": null}, {"tables": {"spells": []}}, {"dialogues": {"a": "b"}}, {"intro": 3}]:
		chk(not CampaignLibrary.check(_campaign([_mission_of(1)], bad)).is_empty(), "Refused: a campaign with %s" % str(bad).left(90))
	var own_tables := {}
	for table in DogData.CAMPAIGN_TABLES:
		own_tables[table] = JSON.parse_string(FileAccess.get_file_as_string("res://data/dog_extracted/%s.json" % table))
	var whole: Dictionary = template.merged({"id": "whole", "tables": own_tables}, true)
	chk(CampaignLibrary.check(whole).is_empty(), "All original missions and tables are usable (%s)" % CampaignLibrary.check(whole))
	chk(CampaignLibrary.parse("[]".to_utf8_buffer()).is_empty() and CampaignLibrary.parse(PackedByteArray([1, 2])).is_empty(), "Other files are no campaigns")


## Compact campaign files (.dogcampaign): the samples in tests/data, made by the game and by Morgan Studio
## (morgan_editor/test), read the same on both sides.
func _test_campaign_files() -> void:
	print("-- compact campaign files")
	for sample in ["campaign_sample", "codec_values"]:
		var json: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/%s.json" % sample))
		var made := FileAccess.get_file_as_bytes("res://tests/data/%s.dogcampaign" % sample)
		chk(_plain(CampaignCodec.decode(made)) == _plain(json), "%s.dogcampaign holds its JSON" % sample)
		chk(_unpacked(CampaignCodec.encode(json)) == _unpacked(made), "... and is written the same today")
		var studio := FileAccess.get_file_as_bytes("res://tests/data/%s_studio.dogcampaign" % sample)
		chk(not studio.is_empty() and _plain(CampaignCodec.decode(studio)) == _plain(json), "The one of Morgan Studio holds the same")
	var sample: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/campaign_sample.json"))
	var bytes := CampaignCodec.encode(sample)
	var text_size := JSON.stringify(sample).to_utf8_buffer().size()
	chk(bytes.size() * 10 < text_size, "The file is small: %d bytes, %d as JSON" % [bytes.size(), text_size])
	chk(_plain(CampaignLibrary.parse(bytes)) == _plain(sample) and CampaignLibrary.parse(JSON.stringify(sample).to_utf8_buffer()) == sample, "A campaign file is read in both forms")
	var save_like := "DOGS".to_ascii_buffer()
	save_like.append_array(bytes.slice(4))
	var other_version := bytes.duplicate()
	other_version[4] = 2
	for bad: PackedByteArray in [bytes.slice(0, bytes.size() / 2), "DOGC".to_ascii_buffer(), save_like, other_version, CampaignCodec.encode({"format": "x"})]:
		chk(CampaignLibrary.parse(bad).is_empty(), "Refused: %d bytes that are no campaign" % bad.size())
	var raw := _unpacked(bytes)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 2
	var read := 0
	for i in range(200):
		var broken := raw.duplicate()
		for j in range(3):
			broken[rnd.randi_range(0, broken.size() - 1)] = rnd.randi_range(0, 255)
		var file := bytes.slice(0, 5)
		file.append_array(broken.compress(FileAccess.COMPRESSION_DEFLATE))
		CampaignLibrary.check(CampaignLibrary.parse(file))
		read += 1
	chk(read == 200, "200 files with wrong bytes are read and checked without an error")

	# The library keeps loaded campaigns in the compact form and lists those of the online editor.
	var lib := CampaignLibrary.new()
	lib.dir = SAVE_DIR.path_join("library")
	_clear_dir(lib.dir)
	DirAccess.make_dir_recursive_absolute(lib.dir)
	var f := FileAccess.open(lib.dir.path_join("sample.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(sample.merged({"name": "Alt"}, true)))
	f.close()
	var given := {}
	lib.studio = func() -> Dictionary: return given
	chk(lib.find("sample") != null and lib.find("sample").name(false) == "Alt", "A loaded JSON file of before is listed")
	chk(lib.install(sample).is_empty() and Array(DirAccess.get_files_at(lib.dir)) == ["sample.dogcampaign"], "Loading keeps it as sample.dogcampaign, in place of the JSON")
	chk(lib.find("sample").name(false) == sample["name"] and lib.list().size() == 2, "It is listed")
	var other: Dictionary = sample.merged({"id": "studio-one", "name": "Aus dem Editor"}, true)
	given.merge({"studio-one": CampaignCodec.encode(other), "sample": CampaignCodec.encode(sample.merged({"name": "Neuer"}, true)),
		"wrong-key": CampaignCodec.encode(other), "junk": PackedByteArray([0, 0, 0]), "empty": PackedByteArray()})
	chk(lib.list().size() == 3 and lib.find("studio-one") != null and lib.find("sample").name(false) == "Neuer", "Campaigns of the online editor are listed and count before loaded files")
	chk(lib.find("wrong-key") == null and lib.find("junk") == null, "... but not under another key, nor damaged ones")
	given.clear()
	chk(lib.list().size() == 2 and lib.find("sample").name(false) == sample["name"], "Closed in the editor, they are gone")
	_clear_dir(lib.dir)


func _unpacked(bytes: PackedByteArray) -> PackedByteArray:
	return bytes.slice(5).decompress_dynamic(CampaignCodec.MAX_SIZE, FileAccess.COMPRESSION_DEFLATE)


## Numbers as JSON has them.
func _plain(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)))


# --------------------------------------------------------------------- the game

func _own_campaign() -> Dictionary:
	return _campaign([
		_mission_of(30, {"briefing": {"portrait": "ghorl", "taunt": "Kommt nur!", "goal": "Siegen", "picture": "isle_map"},
			"music": {"player": 1, "computer": 5, "after": 0}, "army": [_enemy()], "start_dialogues": ["hello", "stseq2"],
			"story": {"pages": ["Eins", "Zwei"], "pages_en": ["One"], "picture": "rab"},
			"own_heroes": [{"hero": "Raven", "x": 3, "y": 3}, {"hero": "Cerano", "x": 8, "y": 3}],
			"speakers": {"60": {"x": 12, "y": 12, "sheet": "el", "row": 51}},
			"events": [{"id": "all", "at": "computer", "do": [
				{"type": "appear", "slot": 0, "x": 15, "y": 15, "squad_count": 2, "blink": true, "active": false},
				{"type": "view", "x": 20, "y": 2}, {"type": "sound", "sound": "page"}, {"type": "music", "player": 4, "computer": 2},
				{"type": "quake", "duration": 0.2}, {"type": "leave", "who": ["slot:0"], "blink": true}]}]}),
		_mission_of(12, {"defeat": [{"if": {"type": "round", "n": 1}, "text": "Verschlafen"}]}),
	], {"opening": [{"speaker": "hero:Cerano", "text": "Los"}, {"speaker": "slot:0", "text": "Halt"}], "intro": {"title": "Aufbruch", "text": "Es war einmal"}, "music": {"title": 5, "ending": 2}, "sounds": {"victory": "recruit"},
		"dialogues": {"hello": {"pages": [{"speaker": "hero:Raven", "name": "Raven", "text": "Hallo", "text_en": "Hello", "portrait": "ghorl"}]}},
		"translations": {"Probeschwert": "Trial Sword"}, "ending": {"pages": [{"portrait": "ghorl", "text": "Ende gut", "text_en": "All is well"}], "sword": false}})


func _advance_to(m: Node, flow: String) -> bool:
	return await Fixture.advance_until(m, func() -> bool: return m.session.flow_state == flow, 60)


## Where the map opens in a mission without Raven.
func _test_view() -> void:
	print("-- the view of a mission without Raven")
	var m: Node = load("res://src/Main.gd").new()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	get_root().add_child(m)
	await process_frame
	m.flow.use_campaign(Campaign.new(_campaign([_mission_of(1, {"must_survive": ["Armitas"],
		"own_heroes": [{"hero": "Armitas", "x": 4, "y": 15}, {"hero": "Nyana", "x": 20, "y": 3}]})])))
	m.flow.start_mission(1)
	m.flow.begin_play()
	await Fixture.advance_until(m, func() -> bool: return m.bridge.waiting_for() == "play")
	var ids: Dictionary = m.dog_engine.state.hero_ids_by_name
	chk(m.session.sel_tile == Vector2i(4, 15) and m.session.dog_selected_eid == int(ids["Armitas"]), "It begins with the first hero (%s)" % str(m.session.sel_tile))
	m.dog_engine.state.remove_entity_from_grid(int(ids["Armitas"]))
	m.replay.show_map()
	chk(m.session.sel_tile == Vector2i(20, 3) and m.session.dog_selected_eid == int(ids["Nyana"]), "When he has left, the map opens on the second (%s)" % str(m.session.sel_tile))
	m.queue_free()
	await process_frame


func _test_game() -> void:
	print("-- the game with an own campaign")
	_clear_dir(SAVE_DIR.path_join("campaigns"))
	_clear_dir(SAVE_DIR)
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	root.add_child(m)
	await process_frame
	m.flow.show_title()
	chk(m.session.campaign.is_original() and not m.title._campaign_choice, "Without own campaigns there is nothing to choose")
	m.saveload.add_campaign(_campaign([_mission_of(1, {"map": ""})]))
	chk(m.session.campaign.is_original() and m.session.campaigns.list().size() == 1, "An unusable campaign is not kept")
	m.saveload.add_campaign(_own_campaign())
	chk(m.session.campaign.id == "test" and m.title._campaign_choice and m.audio._current_track == 5, "The campaign of a file is kept and chosen, with its music")
	m.title.next_campaign_requested.emit()
	chk(m.session.campaign.is_original() and m.dog_engine.data.levels_by_id.size() == 17 and m.audio._current_track == 0, "The button changes to the original")
	m.title.next_campaign_requested.emit()
	var opening: Array = StoryText.opening(false)
	chk(opening[0]["portrait"] == "cer" and not str(opening[1]["portrait"]).is_empty(), "The opening shows its speakers (%s)" % str(opening[0]["portrait"]))
	m.title.begin_new_game()
	m.title._advance_intro()
	m.title._advance_intro()
	chk(m.session.flow_state == "intro" and m.dog_engine.state.level == 30 and m.dog_engine.state.gold == 450, "A new game: its intro (%s)" % m.session.flow_state)
	chk(m.story._header_text == "Aufbruch", "... with its title")
	chk(await _advance_to(m, "recruit"), "Recruiting")
	chk(await _advance_to(m, "chapter") and m.story._header_text.ends_with(" 1"), "The chapter card counts the missions of the campaign")
	chk(await _advance_to(m, "briefing") and m.story._briefing["taunt"] == "Kommt nur!" and m.story._picture == "isle_map", "Its briefing")
	chk(await _advance_to(m, "play") and m.audio._current_track == 1, "The battle has its own music")
	await Fixture.advance_until(m, func() -> bool: return not m.is_input_locked())
	var eng: DogEngine = m.dog_engine
	m.saveload.save_slot(0)
	m.replay.end_turn()
	var seen := {}
	for _i in 4000:
		if not m.is_input_locked():
			break
		if not m.map_view.parting_figures.is_empty():
			seen["leave"] = true
		if not m.map_view.hidden_ids.is_empty():
			seen["blink"] = true
		if m.replay._steps.is_empty():
			m.bridge.advance()
		else:
			m.replay.process(0.05)
	chk(seen.has("leave") and seen.has("blink"), "Figures blink as they come and go (%s)" % str(seen))
	chk(not m.is_input_locked() and m.map_view.hidden_ids.is_empty() and m.map_view.parting_figures.is_empty(), "Then the map is free")
	chk(m.audio._current_track == 4, "The event has changed the music (%d)" % m.audio._current_track)

	m.flow.show_title()
	m.flow.use_campaign(Campaign.new())
	chk(m.saveload.slot_levels()[0] == 1, "The slot shows the place in the campaign")
	chk(bool(m.saveload.load_slot(0)["ok"]) and m.session.campaign.id == "test" and m.dog_engine.state.level == 30, "A saved game brings its campaign back")
	await Fixture.advance_until(m, func() -> bool: return not m.is_input_locked())
	var stranger := SaveGames.build(eng, m.session.campaign, "x")
	stranger["campaign_id"] = "gone"
	chk(not bool(m.saveload.apply(stranger)["ok"]) and m.session.campaign.id == "test", "Without its campaign it is refused")
	stranger["campaign_id"] = "test"
	stranger["state"]["level"] = 99
	chk(not bool(m.saveload.apply(stranger)["ok"]) and eng.state.level == 30, "Without its mission as well")
	m.replay._enqueue([])
	eng.state.turn_start_entities = eng.state.entities.duplicate(true)
	m.map_view.replay_entities = eng.state.entities.duplicate(true)
	m.replay._play_event({"type": "leave", "figures": [eng.state.get_entity(9)], "blink": false})
	chk(not m.replay._is_dead(9), "Who leaves can still speak")
	m.replay._leave_turn_view()
	m.session.shown_level = 1
	m.replay._enqueue([{"type": "leave", "figures": [], "blink": true}, {"type": "view", "x": 1, "y": 1}, {"type": "stseq", "key": "hello"}, {"type": "submap", "level": 30}, {"type": "view", "x": 2, "y": 2}])
	chk(m.replay.queue.map(func(ev: Dictionary) -> String: return str(ev["type"])) == ["stseq", "submap", "view"], "What happened on the old map is not shown on the new one")
	m.replay.queue.clear()
	m.replay._leave_turn_view()

	eng.state.level_won = true
	m.check_end()
	chk(m.session.flow_state == "prologue" and m.audio._current_track == 0 and m.story._picture == "rab", "The story with its picture and music")
	chk(await _advance_to(m, "saved"), "The next mission is prepared")
	chk(eng.state.level == 12 and m.saveload.chapter_rows() == [{"code": "KP02", "label": "OK", "level": 12}], "It is chapter 2")
	chk(await _advance_to(m, "play"), "The second mission")
	await Fixture.advance_until(m, func() -> bool: return not m.is_input_locked())
	m.replay.end_turn()
	await Fixture.advance_until(m, func() -> bool: return m.session.flow_state == "defeat")
	chk(m.session.flow_state == "defeat" and eng.state.defeat_text["de"] == "Verschlafen", "Its defeat")
	chk(await _advance_to(m, "title"), "The title follows")
	m.flow.start_with_party({"level": 12, "gold": 77, "heroes": {"Raven": {"xp": 5}}})
	chk(eng.state.gold == 77 and int(eng.state.get_entity(9)["xp"]) == 5, "A test play starts with its party")
	m.flow.begin_play()
	await Fixture.advance_until(m, func() -> bool: return not m.is_input_locked())
	eng.state.level_won = true
	m.check_end()
	chk(m.session.flow_state == "ending" and m.story.mode == "ending" and m.story._ending_animation_over(), "After the last mission its ending, without the sword")
	chk(m.audio._current_track == 2, "... with its music")
	chk(await _advance_to(m, "title"), "Then the title")
	m.session.campaigns.install(_campaign([_mission_of(30)], {"name": "Neuer"}))
	m.flow.show_title()
	chk(m.session.campaign.name(false) == "Neuer", "The title takes the newer file of the campaign")
	var rows: Array = []
	for i in 8:
		rows.append({"id": i, "name": "Held %d" % i, "sprite": {"sheet": "oa", "row": 0}, "soldiers": 0, "max_soldiers": 8, "type": -1, "options": []})
	m.story.open_recruit(100, rows)
	for i in range(1, 9):
		m.story._recruit_focus = i
		m.story.queue_redraw()
		await process_frame
	chk(m.story._recruit_first == 2, "Eight heroes move through the six boxes (%d)" % m.story._recruit_first)
	m.story.close_now()
	m.flow.use_campaign(Campaign.new())
	chk(StoryText.dialogue("hello", false).is_empty() and Loc.campaign_names.is_empty(), "Nothing of it stays in the original")

	# The title screen follows the online editor while it waits.
	var given := {}
	m.session.campaigns.studio = func() -> Dictionary: return given
	_clear_dir(SAVE_DIR.path_join("campaigns"))
	m.flow.show_title()
	var choice_before: bool = m.title.has_choice()
	var draft := _campaign([_mission_of(1)], {"id": "draft", "name": "Entwurf"})
	given["draft"] = CampaignCodec.encode(draft)
	m.flow.refresh_title_campaigns()
	chk(not choice_before and m.title.has_choice() and m.session.campaigns.find("draft") != null, "A campaign of the online editor appears on the waiting title screen")
	while m.session.campaign.id != "draft":
		m.flow.choose_next_campaign()
	given["draft"] = CampaignCodec.encode(draft.merged({"name": "Entwurf 2"}, true))
	m.flow.refresh_title_campaigns()
	chk(m.session.campaign.name(false) == "Entwurf 2", "A change in the editor reaches the chosen campaign")
	var shown: Campaign = m.session.campaign
	m.flow.refresh_title_campaigns()
	chk(m.session.campaign == shown, "Without a change nothing is chosen anew")
	given.clear()
	m.session.campaigns.studio = func() -> Dictionary: return {}
	m.flow.use_campaign(Campaign.new())

	# A test play from the editor: its two files, its party, and saves of its own.
	_store("play_campaign.json", _campaign([_mission_of(1), _mission_of(2)]))
	_store("play.json", {"campaign": SAVE_DIR.path_join("play_campaign.json"), "level": 2, "gold": 0, "heroes": {"Raven": {"items": [1, 0, 0]}}})
	m._start_test_play(SAVE_DIR.path_join("play.json"))
	chk(eng.state.level == 2 and eng.state.gold == 0 and eng.state.get_entity(9)["equip_slots"] == [1, 0, 0], "A test play from its file")
	m.flow.begin_play()
	await Fixture.advance_until(m, func() -> bool: return not m.is_input_locked())
	m.saveload.save_slot(7)
	chk(FileAccess.file_exists(SAVE_DIR.path_join("test_play/dog_save_8.json")) and not FileAccess.file_exists(SAVE_DIR.path_join("dog_save_8.json")), "It saves apart from the player's games")
	m._start_test_play(SAVE_DIR.path_join("missing.json"))
	chk(m.session.flow_state == "title", "Without a usable file there is the title")
	var handed := CampaignCodec.encode(_campaign([_mission_of(1), _mission_of(2)], {"id": "web"}))
	m._start_web_test_play({"campaign": handed, "level": 2, "gold": 5, "heroes": {"Raven": {"xp": 7}}})
	chk(m.session.campaign.id == "web" and eng.state.level == 2 and eng.state.gold == 5 and int(eng.state.get_entity(9)["xp"]) == 7, "A test play of the online editor")
	m._start_web_test_play({"campaign": PackedByteArray([0, 0, 0]), "level": 2})
	chk(m.session.flow_state == "title", "Without a usable campaign there is the title")
	m.queue_free()
	await process_frame
	for folder in ["campaigns", "test_play", ""]:
		_clear_dir(SAVE_DIR.path_join(folder))


func _store(file: String, content: Dictionary) -> void:
	var f := FileAccess.open(SAVE_DIR.path_join(file), FileAccess.WRITE)
	f.store_string(JSON.stringify(content))


func _clear_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
