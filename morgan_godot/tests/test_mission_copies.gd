## The template missions (data/templates/original_missions.json, events) played side by side with the original
## ones (program code): the same random numbers and the same commands must give the same battle, turn by turn.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")
const TEMPLATE := "res://data/templates/original_missions.json"

## What happens besides the moves of the player: round -> [[who, x, y]] puts a leader there as if he had moved,
## ["kill", id] lets a figure fall in battle, ["hurt", id, le] wounds one.
const SCRIPTS := {
	1: [{2: [["hero:Raven", 20, 30]], 7: [["hurt", 20, 4]], 8: [["kill", 80]], 9: [["hurt", 20, 5], ["kill", 90]], 10: [["kill", 100]]}],
	2: [{2: [["hero:Raven", 21, 30]], 6: [["hero:Cerano", 24, 18]], 12: [["hero:Raven", 33, 2]]},
		{3: [["hero:Cerano", 24, 44]], 5: [["hero:Cerano", 24, 38]], 9: [["hero:Cerano", 24, 33]]}],
	3: [{6: [["kill", 90]], 7: [["kill", 100]], 8: [["kill", 110], ["kill", 120], ["kill", 130]], 9: [["kill", 140], ["kill", 40]]},
		{1: [["hero:Nyana", 2, 4]]}],
	4: [{3: [["hurt", 80, 5]], 6: [["kill", 80]], 8: [["kill", 120], ["kill", 130]], 10: [["kill", 140], ["kill", 150]]},
		{4: [["slot:0", 57, 7]]}],
	5: [{4: [["hero:Cerano", 16, 21]], 14: [["kill", 80]]}],
	6: [{2: [["hero:Cerano", 18, 9]], 3: [["slot:7", 40, 11]], 5: [["hero:Nyana", 22, 8]], 6: [["hero:Nyana", 12, 29]], 12: [["kill", 80]]},
		{1: [["hero:Nyana", 23, 6]]}],
	7: [{1: [["hero:Cerano", 23, 26]], 2: [["hero:Armitas", 34, 38]], 3: [["hero:Nyana", 11, 19]]},
		{2: [["hero:Armitas", 34, 38], ["hero:Nyana", 23, 26]], 6: [["hero:Raven", 36, 20]]}],
	8: [{3: [["hero:Cerano", 11, 24]], 16: [["hero:Raven", 25, 19]]}],
	9: [{3: [["slot:6", 26, 24]], 9: [["hero:Raven", 18, 47]]}, {4: [["slot:5", 35, 2]]},
		{2: [["kill", 80], ["kill", 90]], 3: [["kill", 100], ["kill", 110], ["kill", 120]], 4: [["kill", 130], ["kill", 140]]}],
	10: [{3: [["hero:Raven", 2, 40]], 7: [["hero:Raven", 48, 4]], 12: [["hero:Raven", 2, 41]]}],
	11: [{1: [["hero:Cerano", 8, 4], ["hero:Nyana", 6, 10]], 2: [["hero:Cerano", 25, 31]], 3: [["hero:Cerano", 31, 23]],
		4: [["hero:Cerano", 25, 31]], 5: [["hero:Armitas", 41, 58], ["hero:Berettar", 38, 47]], 8: [["hero:Raven", 34, 59]]}],
	12: [{1: [["slot:0", 7, 23]], 2: [["slot:0", 5, 18]], 4: [["hero:Raven", 11, 2]], 6: [["slot:0", 27, 20]],
		9: [["hero:Raven", 36, 32], ["hero:Xhor", 37, 32]]}],
	13: [{2: [["hero:Cerano", 13, 29]], 5: [["kill", 90]]}, {1: [["kill", 90]], 4: [["hero:Cerano", 13, 21]], 6: [["hero:Cerano", 13, 30]]}],
	14: [{2: [["hero:Cerano", 40, 13]], 6: [["hero:Raven", 2, 21]]}, {}],
	15: [{2: [["hero:Raven", 30, 30]], 4: [["kill", 90]], 5: [["kill", 100], ["kill", 110]], 6: [["kill", 90]], 8: [["kill", 90], ["kill", 100]],
		11: [["hero:Raven", 2, 52]]}, {60: [["hero:Raven", 2, 52]]}],
	16: [{2: [["waves"]], 3: [["waves"]], 4: [["kill", 130], ["kill", 140]], 5: [["waves"]], 6: [["waves"]], 7: [["waves"]], 8: [["waves"]],
		9: [["waves"]], 10: [["waves"]], 11: [["kill", 80], ["kill", 90]], 12: [["kill", 100], ["kill", 110]], 14: [["kill", 120]]}],
}
const LAST_ROUND := {7: 22, 14: 47, 15: 62}

var passed := 0
var failed := 0
var bot := RandomNumberGenerator.new()


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] ", msg)
	else:
		failed += 1
		print("  [FAIL] ", msg)


func _init() -> void:
	var original := DogEngine.new()
	original.init_data()
	var copy := DogEngine.new()
	copy.data.use_campaign(JSON.parse_string(FileAccess.get_file_as_string(TEMPLATE)))
	chk(copy.data.levels_by_id.size() == 17 and original.data.levels_by_id.size() == 17, "The template holds the 17 missions")
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return a.is_valid_int())
	for level in SCRIPTS:
		if not only.is_empty() and not only.has(str(level)):
			continue
		for i in range(SCRIPTS[level].size()):
			_play(original, copy, level, SCRIPTS[level][i], i)
	print("MISSION COPIES SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _play(original: DogEngine, copy: DogEngine, level: int, script: Dictionary, number: int) -> void:
	var engines := [original, copy]
	bot.seed = level * 10 + number
	for eng: DogEngine in engines:
		Fixture.start(eng, level, 4711 + number)
		# The heroes survive, so that the whole mission is played.
		for lead in eng.state.entities.values():
			if str(lead["kind"]) == "lead" and int(lead["faction"]) == 0:
				lead.merge({"ap": 60, "vp": 90, "xp_threshold": 999999}, true)
	chk(original.levels.last_round() == copy.levels.last_round(), "Mission %d: the same last round (%d)" % [level, original.levels.last_round()])
	var diff := _difference(original, copy)
	var last: int = LAST_ROUND.get(level, 18)
	var rounds := 0
	while diff.is_empty() and not original.levels.ended() and original.state.round_num <= last:
		rounds = original.state.round_num
		for eng: DogEngine in engines:
			for lead in eng.state.entities.values():
				if str(lead["kind"]) == "lead" and int(lead["faction"]) == 0 and int(lead["le"]) > 0:
					lead["le"] = 9
		for step in script.get(rounds, []):
			for eng: DogEngine in engines:
				_do(eng, step)
		_move_party(engines)
		for eng: DogEngine in engines:
			while eng.state.promotion_queue.size() > 0:
				eng.state.promotion_queue.clear()
			eng.end_turn()
		diff = _difference(original, copy)
	var st := original.state
	chk(diff.is_empty(), "Mission %d, course %d: %d rounds alike, %s%s" % [level, number + 1, rounds,
		"won" if st.level_won else ("lost, " + st.lose_reason if st.game_over else "open"), "" if diff.is_empty() else " - round %d: %s" % [rounds, diff]])


func _leader_id(eng: DogEngine, who: String) -> int:
	if who.begins_with("slot:"):
		return eng.armies.slot_eid(who.substr(5).to_int())
	return int(eng.state.hero_ids_by_name.get(who.substr(5), -1))


func _do(eng: DogEngine, step: Array) -> void:
	match str(step[0]):
		"kill":
			_kill(eng, int(step[1]))
		"waves":
			for eid in [130, 140, 150]:
				_kill(eng, eid)
		"hurt":
			var e := eng.state.get_entity(int(step[1]))
			if not e.is_empty() and int(e["le"]) > 0:
				e["le"] = int(step[2])
		_:
			var lead := eng.state.get_entity(_leader_id(eng, str(step[0])))
			if lead.is_empty() or int(lead["le"]) <= 0:
				return
			var occ := eng.state.get_occ(int(step[1]), int(step[2]))
			if occ > 0 and occ != int(lead["id"]):
				eng.state.remove_entity_from_grid(occ)
			eng.state.place_entity(lead, int(step[1]), int(step[2]))
			eng.levels.check_on_move_triggers(lead, int(step[1]), int(step[2]))


func _kill(eng: DogEngine, eid: int) -> void:
	var lead := eng.state.get_entity(eid)
	if lead.is_empty() or int(lead["x"]) < 0:
		return
	for uid in lead["unit_ids"].duplicate():
		Fixture.kill(eng, uid)
	Fixture.kill(eng, eid)
	eng.levels.on_battle_death(eid)


## Every figure of the player steps to some cell it can reach and strikes what stands beside it.
func _move_party(engines: Array) -> void:
	var first: DogEngine = engines[0]
	var ids: Array = first.state.entities.keys()
	ids.sort()
	for eid in ids:
		var e := first.state.get_entity(eid)
		if e.is_empty() or int(e["le"]) <= 0 or int(e["x"]) < 0 or int(first.state.get_owner_leader(e).get("faction", 2)) != 0 or bot.randf() < 0.5:
			continue
		var cells := first.reachable_cells(eid)
		if not cells.is_empty():
			var c: Vector2i = cells[bot.randi() % cells.size()]
			for eng: DogEngine in engines:
				eng.move_unit(eid, c.x, c.y)
		var targets := first.attackable_targets(eid)
		if not targets.is_empty():
			for eng: DogEngine in engines:
				eng.attack(eid, int(targets[0]), true)


## The first difference of the two battles, "" without one. Once a battle is decided only its outcome counts.
func _difference(a: DogEngine, b: DogEngine) -> String:
	for key in ["level", "round_num", "gold", "level_won", "game_over"]:
		if a.state.get(key) != b.state.get(key):
			return key + _cells(a, b, key)
	if a.levels.ended():
		return ""
	for key in ["battle_background", "map_w", "map_h", "occ_grid", "map_grid", "fog_mask", "own_list", "waypoint"]:
		if a.state.get(key) != b.state.get(key):
			return key + _cells(a, b, key)
	for eid in a.state.entities:
		var ea: Dictionary = a.state.entities[eid]
		var eb: Dictionary = b.state.get_entity(eid)
		if int(ea["x"]) < 0 and (eb.is_empty() or str(ea["name"]).is_empty() or int(ea["le"]) <= 0):
			continue
		for key in ea:
			if key in ["bb_or_ai", "enemy_slot"] or (key == "le" and int(ea["x"]) < 0 and eb.is_empty()):
				continue
			if eb.get(key) != ea[key]:
				return "%s of %s %d: %s / %s" % [key, ea["name"], eid, ea[key], eb.get(key)]
	var aims: Array = a.state.active_enemy_slots
	for eid in aims:
		if a.state.ai_targets.get(eid) != b.state.ai_targets.get(eid) or not b.state.active_enemy_slots.has(eid):
			return "target of %d: %s / %s" % [eid, a.state.ai_targets.get(eid), b.state.ai_targets.get(eid)]
	if aims.size() != b.state.active_enemy_slots.size():
		return "active: %s / %s" % [aims, b.state.active_enemy_slots]
	if a.state.rng.state != b.state.rng.state:
		return "random numbers"
	var said := [a, b].map(func(eng: DogEngine) -> Array:
		var keys := eng.state.stseq_keys()
		keys.sort()
		eng.state.events.clear()
		return keys)
	return "" if said[0] == said[1] else "dialogues %s / %s" % said


func _cells(a: DogEngine, b: DogEngine, key: String) -> String:
	if not key in ["occ_grid", "map_grid", "fog_mask"]:
		return ": %s / %s" % [a.state.get(key), b.state.get(key)]
	var out: Array = []
	for i in range(DogState.GRID_SIZE):
		if a.state.get(key)[i] != b.state.get(key)[i]:
			out.append("%s %s/%s" % [DogState.idx_to_xy(i), a.state.get(key)[i], b.state.get(key)[i]])
	return ": " + ", ".join(out.slice(0, 6))
