## DOG.EXE-faithful simulation engine for Death or Glory (MOD 02, 03, 04, 05, 06, 09, 15, 17, 20, 22,
## 23, 24, 25, 26, 28, 29, 30). The game state is `state` (DogState), the static data `data` (DogData).
## This class holds the commands of the app; the modules do the work:
##   rules        DogRules       movement, combat, spells, rest, equipment, recruiting, promotion,
##                               round start
##   ai           DogAI          end-of-turn squad tactics and the computer player
##   levels       DogLevels      the level scripts, checks after a player move
##   battle       DogBattle      losses of a battle (static)
##   armies       DogArmies      placement of leaders and units, enemy slots, computer-player list
##   map_effects  DogMapEffects  floods, lethal terrain, fog of war
##   events       DogEvents      events, chests, victory and defeat of own missions
## Entity records and ids: DogEntities. The modules call each other directly (eng.rules.x(), ...).
class_name DogEngine
extends RefCounted

const DogArmies := preload("res://src/dog/DogArmies.gd")
const DogMapEffects := preload("res://src/dog/DogMapEffects.gd")
const DogEvents := preload("res://src/dog/DogEvents.gd")
const DogEntities := preload("res://src/dog/DogEntities.gd")

## EN0 runs the checks of a player move like the player side (MOD 09:0x0E5A).
const EN0_ID := 80

var data: DogData = DogData.new()
var state: DogState = DogState.new()
## True while end_turn runs: moves, attacks, spells, rests and spawns are recorded into state.events
## for the turn replay.
var recording_replay: bool = false
var rules: DogRules
var ai: DogAI
var levels: DogLevels
var armies: DogArmies
var map_effects: DogMapEffects
var events: DogEvents

## A promotion interrupts a running turn until the player has chosen a class. The turn then runs again
## from its start with the same random numbers and the choices made so far, which gives the same events
## up to the choice and goes on from there.
## The state as the turn began ({} events), or null when no turn waits for a choice.
var _turn_start: DogState = null
## Branches chosen so far, and how many of them this run has used.
var _turn_choices: Array = []
var _choices_used: int = 0
## First event of this run that the player has not seen: those after the last choice are new.
var _first_new_event: int = 0
## The state at a promotion without a choice, or null.
var _waiting: DogState = null

## Whether the computer's turn is played in pieces, for a game that is only thought through: a big battle takes long. Then
## end_turn() and promote_leader() come back after the first piece, one figure of the computer player, and go_on() plays
## the next one as long as is_in_turn().
var plays_in_pieces: bool = false
signal _went_on
var _is_in_turn: bool = false


func _init() -> void:
	rules = DogRules.new(self)
	ai = DogAI.new(self)
	levels = DogLevels.new(self)
	armies = DogArmies.new(self)
	map_effects = DogMapEffects.new(self)
	events = DogEvents.new(self)


func init_data() -> bool:
	return data.load_all()


## The whole game state as a JSON-ready dictionary (DogState.to_dict). While a turn waits for a promotion
## this is the state as the turn began.
func save_state() -> Dictionary:
	return (_turn_start if _turn_start != null else state).to_dict()


## Another engine with a copy of this game: what happens there does not happen here.
func copy() -> DogEngine:
	var c := DogEngine.new()
	c.data = data
	c.state = state.copy()
	return c


## Replaces the game state with a saved one (DogState.to_dict format).
func load_state(d: Dictionary) -> void:
	var st := DogState.new()
	st.from_dict(d)
	st.rebuild_occupancy()
	state = st
	armies.add_portraits()
	armies.complete_old_leaders()
	_turn_start = null
	_waiting = null


# =============================================================================
# Level start (MOD 17): prepare_level -> recruit_units, equip_from_bag -> deploy_level
# =============================================================================

## Starts a level without recruiting (see prepare_level and deploy_level).
func start_level(level_id: int, rng_seed: int = 1337, carry_heroes: bool = false, starting_gold: int = 300) -> Dictionary:
	var r: Dictionary = prepare_level(level_id, rng_seed, carry_heroes, starting_gold)
	return deploy_level(carry_heroes) if bool(r["ok"]) else r


## Loads a level up to its recruiting and equipment screens. With carry_heroes the heroes, the gold, the
## item in the hand, the computer phase, the memory of the last battle and the random numbers go on from the current state.
## Every hero of the level list (own_heroes) with LE > 0 gets LE 9, acted 0, flags 0 and full MP
## (MOD 15:0x0000); guests (own_heroes "guest") keep their values. Dead heroes never come back.
## All squads are empty (MOD 15:0x01E6); only a level made in the editor can give free units (squad_count).
func prepare_level(level_id: int, rng_seed: int = 1337, carry_heroes: bool = false, starting_gold: int = 300) -> Dictionary:
	if not data.loaded:
		data.load_all()
	if not data.levels_by_id.has(level_id):
		return {"ok": false, "error": "Unknown level %d" % level_id}

	var old: DogState = state
	var saved_heroes: Dictionary = {}
	state = DogState.new()
	_turn_start = null
	_waiting = null
	state.rng.seed = rng_seed
	state.gold = starting_gold
	if carry_heroes:
		state.rng.state = old.rng.state
		state.gold = old.gold
		state.style = old.style
		state.party_bag = old.party_bag.duplicate()
		for key in ["enemy_phase", "last_attacker", "last_defender"]:
			state.set(key, old.get(key))
		state.mv_raised = old.mv_raised.duplicate()
		state.radius_raised = old.radius_raised.duplicate()
		state.bb_raised = old.bb_raised.duplicate()
		state.equip_list = old.equip_list.duplicate()
		saved_heroes = old.benched_heroes.duplicate(true)
		for hname in old.hero_ids_by_name:
			saved_heroes[hname] = old.get_entity(int(old.hero_ids_by_name[hname])).duplicate(true)

	var lv: Dictionary = data.levels_by_id[level_id]
	state.level = level_id
	state.main_level = int(lv.get("second_map_of", level_id))
	state.round_num = 0 if carry_heroes else 1
	state.mustering = true
	state.level_script = str(lv.get("script", "")) if data.campaign.is_empty() else ""
	state.battle_background = int(lv.get("battle_background", 0))
	state.map_w = int(lv["width"])
	state.map_h = int(lv["height"])
	state.map_grid = data.load_level_map_grid(level_id)
	state.fog_enabled = lv.has("fog")
	var wp: Dictionary = lv.get("waypoint", {"x": 0, "y": 0})
	state.waypoint = Vector2i(int(wp.get("x", 0)), int(wp.get("y", 0)))
	state.must_survive = lv.get("must_survive", []).duplicate()

	for spec in lv.get("own_heroes", []):
		_prepare_hero(spec, saved_heroes, bool(spec.get("guest", false)))
	for hname in saved_heroes:
		_bench_hero(str(hname), saved_heroes[hname])
	return {"ok": true, "level": level_id, "width": state.map_w, "height": state.map_h}


## The party a mission is to go on with, as if it came from an earlier one: "gold" and for the "heroes" (by key) a
## "class" (its id), "xp", "items" in the slots, or "dead"; "bag" holds items nobody wears. prepare_level with
## carry_heroes follows.
func set_party(party: Dictionary, rng_seed: int) -> void:
	data.load_all()
	state = DogState.new()
	state.rng.seed = rng_seed
	state.gold = int(party.get("gold", 300))
	state.party_bag = party.get("bag", []).map(func(item: Variant) -> int: return int(item))
	var there: Array = data.hero_keys()
	for hname in there:
		var lead: Dictionary = armies.new_hero(hname)
		var spec: Dictionary = party.get("heroes", {}).get(hname, {})
		if spec.has("class"):
			rules.take_class(lead, data.get_promo_class(int(spec["class"])))
		lead["xp"] = int(spec.get("xp", lead["xp"]))
		for slot in range(mini(3, spec.get("items", []).size())):
			lead["equip_slots"][slot] = int(spec["items"][slot])
		if bool(spec.get("dead", false)):
			lead["le"] = 0
		state.benched_heroes[hname] = lead
	rules.equipment_pass(there.map(func(key: String) -> int: return DogEntities.HERO_IDS[key]))
	state.equip_list = []


func _prepare_hero(spec: Dictionary, saved_heroes: Dictionary, is_guest: bool) -> void:
	var hname: String = str(spec["hero"])
	var lead: Dictionary = saved_heroes.get(hname, {})
	saved_heroes.erase(hname)
	if lead.is_empty():
		lead = armies.new_hero(hname)
	elif int(lead["le"]) <= 0:
		_bench_hero(hname, lead)
		return
	else:
		armies.refresh_hero(lead, is_guest)
	lead["faction"] = int(spec.get("faction", 0))
	if spec.has("combat_archetype"):
		lead["combat_archetype"] = int(spec["combat_archetype"])
	lead["unit_ids"] = []
	lead["x"] = -1
	lead["y"] = -1
	var hid: int = int(lead["id"])
	state.entities[hid] = lead
	state.hero_ids_by_name[hname] = hid
	if not is_guest:
		state.own_list.append(hid)
		if bool(spec.get("recruits", true)):
			state.recruiters.append(hid)
	armies.add_units(lead, int(spec.get("squad_count", 0)))


## Keeps a hero who is dead or not on this level's map for the next level.
func _bench_hero(hname: String, lead: Dictionary) -> void:
	lead["unit_ids"] = []
	lead["x"] = -1
	lead["y"] = -1
	state.benched_heroes[hname] = lead


## Begins the mission after the recruiting and equipment screens: equipment pass, heroes and enemies on
## the map, first dialogues. won_before: the level follows on a won one; the end of that turn goes on on
## the new map, so round 1 begins with the round-start effects and the promotion check (main image, file
## 0x3E8A). Without them the first mission starts at round 1 (file 0x4705) and a loaded chapter at round 0. In
## own missions a loaded chapter begins like the mission it was saved for, so the events of a round keep it.
func deploy_level(won_before: bool) -> Dictionary:
	if not state.mustering:
		return {"ok": false, "error": "No level prepared"}
	state.mustering = false
	var lv: Dictionary = data.levels_by_id[state.level]
	if not state.recruiters.is_empty():
		rules.equipment_pass(state.recruiters if state.level_script == "original" else state.own_list)
	# The equipment screen closes with the item still in the hand: it is lost (MOD 03:0x1359).
	if state.level_script == "original":
		state.party_bag.clear()

	var compact: bool = bool(lv.get("compact_heroes", false))
	for spec in lv.get("own_heroes", []) + lv.get("initial_enemies", []):
		if spec.has("x"):
			armies.kept_cells[Vector2i(int(spec["x"]), int(spec["y"]))] = true
	for spec in lv.get("own_heroes", []):
		var hname: String = str(spec["hero"])
		if state.hero_ids_by_name.has(hname):
			var lead: Dictionary = state.get_entity(int(state.hero_ids_by_name[hname]))
			armies.place_squad(lead, int(spec["x"]), int(spec["y"]), lead["unit_ids"].size(), compact)

	# Enemy armies (EN_L<lvl>.DAT; the L20 prison is part of level 12)
	var en_leads: Array = data.enemy_armies.get(str(state.campaign_level()), {}).get("leaders", [])
	for slot in range(mini(en_leads.size(), DogEntities.ENEMY_SLOT_IDS.size())):
		if en_leads[slot] != null:
			armies.set_enemy_leader(slot, en_leads[slot])
	levels.setup_level(lv)
	armies.set_ai_list(lv)
	armies.place_initial_enemies(lv)
	armies.kept_cells.clear()
	for spec in lv.get("own_heroes", []):
		armies.hand_to_computer(spec)
	map_effects.close_cells(lv)
	if state.fog_enabled:
		map_effects.init_fog()
	for key in lv.get("start_dialogues", []):
		state.queue_stseq(str(key))
	state.log_event("Started Level %d (%dx%d)" % [state.level, state.map_w, state.map_h])
	if won_before or (state.round_num == 0 and state.level_script != "original"):
		_next_round()
	return {"ok": true, "level": state.level, "width": state.map_w, "height": state.map_h}


## Round + 1, the round-start effects and the promotion check (main image, file 0x3E8A-0x415E).
func _next_round() -> void:
	state.round_num += 1
	if not levels.ended():
		rules.round_start_effects()
	if not levels.ended():
		check_promotions()


## Records a figure that appears during end_turn for the turn replay.
func record_spawn(ent: Dictionary) -> void:
	if recording_replay and not ent.is_empty():
		state.add_event({
			"type": "spawn",
			"eid": int(ent.get("id", -1)),
			"entity": ent.duplicate(true),
		})


# =============================================================================
# End turn: player auto-tactics (MOD 23) -> fog (MOD 20) -> level script (MOD 29) with the computer
# player (MOD 30)
# =============================================================================

## The events of this turn start at the returned "first_event" index of state.events; replay events of an
## earlier turn that nobody took are dropped first. When a leader rises during the turn the result carries
## "promotion" (see pending_promotion) and the turn goes on with promote_leader.
func end_turn() -> Dictionary:
	var err: String = _command_error()
	if not err.is_empty():
		return {"ok": false, "error": err}
	state.post_move_attack_eid = -1
	state.take_events(DogState.REPLAY_EVENTS)
	var unseen: Array = state.events
	state.events = []
	_turn_start = state.copy()
	_turn_choices = []
	return _run_turn(unseen)


func is_in_turn() -> bool:
	return _is_in_turn


func go_on() -> void:
	_went_on.emit()


## Nobody wants to know any more how a turn in pieces ends. One that is left as it is would never be freed.
func give_up_turn() -> void:
	state.game_over = true
	plays_in_pieces = false
	_went_on.emit()


## The end of a piece.
func pause() -> void:
	if plays_in_pieces:
		await _went_on


## unseen: the events from before this run that the UI has not taken yet. The result of a turn in pieces is not complete
## before its end.
func _run_turn(unseen: Array) -> Dictionary:
	var result := {}
	@warning_ignore("missing_await")
	_play_turn(unseen, result)
	return result


func _play_turn(unseen: Array, result: Dictionary) -> void:
	_is_in_turn = true
	state.turn_start_entities = state.entities.duplicate(true)
	_choices_used = 0
	_first_new_event = 0
	_waiting = null
	recording_replay = true
	# 1. Player end-of-turn auto-tactics (MOD 23:0x006C)
	await ai.run_player_tactics()
	state.add_event({"type": "player_done"})
	# 2. Fog of war (MOD 20:0x0ED8)
	map_effects.update_fog()
	# 3. Level script; it runs the computer player at the level's point (MOD 29 -> MOD 30)
	if not levels.ended():
		await levels.run_turn()
	recording_replay = false
	# 4. Next round. After a victory it begins on the next level's map (deploy_level).
	if _waiting == null and not state.level_won:
		_next_round()

	_is_in_turn = false
	result.merge({"ok": true, "first_event": unseen.size()})
	if _waiting != null:
		state.assign(_waiting)
		result["promotion"] = pending_promotion()
	else:
		_turn_start = null
	state.events = unseen + state.events.slice(_first_new_event)
	result.merge({
		"round": state.round_num,
		"enemy_phase": state.enemy_phase,
		"level_won": state.level_won,
		"game_over": state.game_over,
		"win_reason": state.win_reason,
		"lose_reason": state.lose_reason,
	})


# =============================================================================
# Promotion (MOD 05)
# =============================================================================

## The check at every round start and after every battle. Outside a turn the leaders wait in
## state.promotion_queue and block the player's commands. Inside a turn the choice is made at once, as in
## the original: from the choices given so far, or the turn stops here.
func check_promotions() -> void:
	for lid in rules.promotable_leaders():
		if not recording_replay:
			if not state.promotion_queue.has(lid):
				state.promotion_queue.append(lid)
				state.add_event({"type": "promotion", "leader_id": lid})
		elif _choices_used < _turn_choices.size():
			rules.promote_leader(lid, int(_turn_choices[_choices_used]))
			_choices_used += 1
			if _choices_used == _turn_choices.size():
				_first_new_event = state.events.size()
				state.turn_start_entities = state.entities.duplicate(true)
		elif _waiting == null:
			state.promotion_queue = [lid]
			state.add_event({"type": "promotion", "leader_id": lid})
			_waiting = state.copy()
			# The rest of this run is thrown away; a lost battle ends it quickly.
			state.game_over = true


## The promotion the player has to decide: {"leader_id", "name", "classes": [class ids]}, or {}.
func pending_promotion() -> Dictionary:
	if state.promotion_queue.is_empty():
		return {}
	var l: Dictionary = state.get_entity(int(state.promotion_queue[0]))
	return {"leader_id": int(l["id"]), "name": str(l["name"]), "classes": rules.promotion_classes(l)}


## Chooses the class of the leader in pending_promotion. "turn" of the result holds the rest of the
## interrupted turn, in the form of end_turn.
func promote_leader(leader_id: int, branch_idx: int) -> Dictionary:
	if state.promotion_queue.is_empty() or int(state.promotion_queue[0]) != leader_id:
		return {"ok": false, "error": "No promotion pending for leader %d" % leader_id}
	var result: Dictionary = rules.promote_leader(leader_id, branch_idx)
	if not bool(result["ok"]):
		return result
	state.promotion_queue.pop_front()
	state.events = state.events.filter(func(ev: Dictionary) -> bool:
		return str(ev["type"]) != "promotion" or int(ev["leader_id"]) != leader_id)
	if _turn_start != null:
		var unseen: Array = state.events
		_turn_choices.append(branch_idx)
		state.assign(_turn_start)
		result["turn"] = _run_turn(unseen)
	return result


## Why the player may give no command now, or "".
func _command_error() -> String:
	if state.mustering:
		return "The mission has not begun"
	if levels.ended():
		return "Battle already ended"
	if not state.promotion_queue.is_empty():
		return "A promotion has to be decided first"
	return ""


# =============================================================================
# Player commands
# =============================================================================

## Runs a player command unless the game waits for something else.
func _command(call: Callable) -> Dictionary:
	var err: String = _command_error()
	return call.call() if err.is_empty() else {"ok": false, "error": err}


## Player move command: the move (DogRules.move_unit), then, for a figure of the player side or EN0,
## the level's checks of the player's move handler (MOD 09:0x0E5A).
func move_unit(eid: int, tx: int, ty: int, allow_acted: bool = false) -> Dictionary:
	return _command(_move_unit.bind(eid, tx, ty, allow_acted))


func _move_unit(eid: int, tx: int, ty: int, allow_acted: bool) -> Dictionary:
	var ent: Dictionary = state.get_entity(eid)
	var result: Dictionary = rules.move_unit(eid, tx, ty, allow_acted)
	if bool(result.get("ok", false)) and (state.is_allied_to_player(ent) or eid == EN0_ID):
		levels.check_on_move_triggers(ent, tx, ty)
	return result


func move_area(eid: int) -> Array:
	return rules.move_area(eid)


func reachable_cells(eid: int) -> Array:
	return rules.reachable_cells(eid)


func attackable_targets(eid: int) -> Array:
	return rules.attackable_targets(eid)


func attack(att_id: int, def_id: int, allow_acted: bool = false) -> Dictionary:
	return _command(rules.attack.bind(att_id, def_id, allow_acted))


func cast_spell(caster_id: int, spell_id: int, st: int, tx: int, ty: int) -> Dictionary:
	return _command(rules.cast_spell.bind(caster_id, spell_id, st, tx, ty))


func leader_spell_max_st(lead: Dictionary, spell_id: int) -> int:
	return rules.leader_spell_max_st(lead, spell_id)


func rest_leader(leader_id: int) -> Dictionary:
	return _command(rules.rest_leader.bind(leader_id))


## "Einheiten ausruhen" needs a leader who has not acted (MOD 09:0x1EA7); the computer player does not.
func rest_all_units(leader_id: int) -> Dictionary:
	if int(state.get_entity(leader_id).get("acted", 1)) != 0:
		return {"ok": false, "error": "Leader already acted"}
	return _command(rules.rest_all_units.bind(leader_id))


func suspend_unit(eid: int) -> Dictionary:
	return _command(rules.suspend_unit.bind(eid))


func set_tactic(leader_id: int, tactic: int) -> Dictionary:
	return rules.set_tactic(leader_id, tactic)


## Swaps the item in the hand with a leader's equipment slot (DogRules.equip_from_bag).
func equip_from_bag(leader_id: int, slot: int, bag_index: int) -> Dictionary:
	return rules.equip_from_bag(leader_id, slot, bag_index)


func recruit_units(leader_id: int, unit_type_id: int, count: int) -> Dictionary:
	return rules.recruit_units(leader_id, unit_type_id, count)


func terrain_mod(ent: Dictionary, x: int, y: int) -> int:
	return rules.terrain_mod(ent, x, y)


func in_command_radius(lead: Dictionary, x: int, y: int) -> bool:
	return rules.in_command_radius(lead, x, y)


## The cells a spell aimed at (x, y) strikes, as grid indices.
func spell_area(spell_id: int, st: int, x: int, y: int) -> Array:
	return rules.spell_area(data.get_spell(spell_id)["levels"][st - 1], DogState.cell_idx(x, y)).keys()


## The cells a leader commands, as grid indices.
func command_cells(lead: Dictionary) -> Array:
	return rules.command_cells(lead)


func command_radius(lead: Dictionary) -> int:
	return rules.command_radius(lead)
