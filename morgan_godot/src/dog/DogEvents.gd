## Own missions (data/campaign_schema.json): their events, chests, floods, deadly ground, victory and defeat.
## An event has a moment ("at"), a condition ("if"), actions ("do") and may happen once, several times or
## every time ("times"). The original missions have their own program code (DogLevels); the template campaign
## data/templates/original_missions.json holds all of them as events.
## Part of DogEngine: reads and changes eng.state through the engine.
extends RefCounted

## Moments: after a move of the player; at the end of the round before and after the computer; when a leader
## falls in a battle.
const MOVE := "move"
const ROUND := "round"
const COMPUTER := "computer"
const FALL := "fall"

## For the test play of the editor (src/app/EventTrace.gd): an entry of the mission's "events", "victory" or "defeat" was
## looked at, and an action of an event was carried out.
signal looked_at(list: String, index: int, moment: String, is_met: bool)
signal acted(index: int, action: int)

var _eng_ref: WeakRef
var eng: DogEngine:
	get:
		return _eng_ref.get_ref()
var state: DogState:
	get:
		return eng.state
var data: DogData:
	get:
		return eng.data
var mission: Dictionary:
	get:
		return data.levels_by_id.get(state.level, {})
## The moment whose conditions are looked at.
var _moment := MOVE


func _init(engine: DogEngine) -> void:
	_eng_ref = weakref(engine)


# -----------------------------------------------------------------------------
# Course of a round
# -----------------------------------------------------------------------------

## Floods, deadly ground and the waypoint of the map the battle starts on or goes on on.
func setup_map(m: Dictionary) -> void:
	state.deadly_tiles = m.get("deadly_tiles", []).map(func(t: Variant) -> int: return int(t))
	state.flood_cursors = {}
	for id in m.get("floods", {}):
		state.flood_cursors[str(id)] = {"pos": 0, "steps": int(m["floods"][id].get("per_round", 0))}
	if m.has("waypoint"):
		state.waypoint = Vector2i(int(m["waypoint"]["x"]), int(m["waypoint"]["y"]))


## End of the player's round: events, the computer player, floods, deadly ground, events. Victory and defeat
## are looked at before and after the events.
func run_turn() -> void:
	if _decide(ROUND) or _check_and_decide(ROUND):
		return
	await eng.ai.run_enemy_ai()
	if eng.levels.ended():
		return
	for id in state.flood_cursors:
		eng.map_effects.advance_flood(id, int(state.flood_cursors[id]["steps"]))
	if _kill_on_deadly_ground() or _decide(COMPUTER) or _check_and_decide(COMPUTER):
		return
	_kill_on_deadly_ground()


func after_move() -> void:
	_open_chests()
	check(MOVE)


func _check_and_decide(moment: String) -> bool:
	check(moment)
	return eng.levels.ended() or _decide(moment)


func _kill_on_deadly_ground() -> bool:
	for tile in state.deadly_tiles:
		if not eng.levels.ended():
			eng.map_effects.check_lethal_terrain(int(tile))
	return eng.levels.ended()


## Victory, then defeat: any entry of the lists whose condition ("if") is met decides the battle, after its
## "dialogues". An entry is looked at after the computer's round, with "at": "round" before it.
func _decide(moment: String) -> bool:
	_moment = moment
	for list in ["victory", "defeat"]:
		var entries: Array = mission.get(list, [])
		for i in range(entries.size()):
			var entry: Dictionary = entries[i]
			if str(entry.get("at", COMPUTER)) != moment:
				continue
			var is_met: bool = met(entry["if"])
			looked_at.emit(list, i, moment, is_met)
			if is_met:
				for key in entry.get("dialogues", []):
					state.queue_stseq(str(key))
				if list == "defeat":
					_lose(entry)
				else:
					eng.levels.win("Mission accomplished")
				return true
	return false


## The first round whose end alone is a defeat, by the list "defeat" or an event; 0 without one.
func last_round() -> int:
	var conditions: Array = (mission.get("defeat", []) as Array).map(func(entry: Dictionary) -> Dictionary: return entry["if"])
	for ev: Dictionary in mission.get("events", []):
		if (ev["do"] as Array).any(func(a: Dictionary) -> bool: return str(a["type"]) == "lose"):
			conditions.append(ev.get("if", {}))
	var rounds: Array = conditions.map(_round_of).filter(func(n: int) -> bool: return n > 0)
	return 0 if rounds.is_empty() else int(rounds.min())


## The round a condition waits for if it needs nothing else, or nothing any more: so many rounds after an event that has
## happened. 0 for other conditions.
func _round_of(c: Dictionary) -> int:
	if c.has("all"):
		return _round_of(c["all"][0]) if (c["all"] as Array).size() == 1 else 0
	if c.has("any"):
		var rounds: Array = (c["any"] as Array).map(_round_of).filter(func(n: int) -> bool: return n > 0)
		return 0 if rounds.is_empty() else int(rounds.min())
	match str(c.get("type", "")):
		"round":
			return int(c["n"])
		"event":
			var rounds := int(c.get("rounds", 0))
			return int(state.happened[str(c["event"])]["round"]) + rounds if rounds > 0 and state.happened.has(str(c["event"])) else 0
	return 0


func _lose(texts: Dictionary) -> void:
	state.defeat_text = {"de": str(texts.get("text", "")), "en": str(texts.get("text_en", ""))}
	eng.levels.lose("Mission failed")


## Runs the events of a moment in their order. After a change of the map the rest belongs to the old one.
func check(moment: String) -> void:
	var map: int = state.level
	var events: Array = mission.get("events", [])
	for i in range(events.size()):
		var ev: Dictionary = events[i]
		_moment = moment
		if str(ev["at"]) != moment:
			continue
		var id: String = str(ev["id"])
		var count: int = int(state.happened.get(id, {}).get("count", 0))
		var times: int = int(ev.get("times", 1))
		if times > 0 and count >= times:
			continue
		var is_met: bool = met(ev.get("if", {}))
		looked_at.emit("events", i, moment, is_met)
		if not is_met:
			continue
		state.happened[id] = {"round": state.round_num, "count": count + 1}
		for k in range(ev["do"].size()):
			_run(ev["do"][k])
			acted.emit(i, k)
			if eng.levels.ended() or state.level != map:
				return


# -----------------------------------------------------------------------------
# Conditions
# -----------------------------------------------------------------------------

## {"all"/"any": [conditions]}, {"not": condition} or {"type": ...}; an empty condition is always met.
func met(c: Dictionary) -> bool:
	if c.has("all"):
		return (c["all"] as Array).all(met)
	if c.has("any"):
		return (c["any"] as Array).any(met)
	if c.has("not"):
		return not met(c["not"])
	match str(c.get("type", "")):
		"round":
			return state.round_num >= int(c["n"]) if bool(c.get("from", false)) else state.round_num == int(c["n"])
		"at":
			var on_place := func(who: Variant) -> bool:
				return figures(str(who)).any(func(f: Dictionary) -> bool: return is_inside(c, int(f["x"]), int(f["y"])))
			return (c["who"] as Array).all(on_place) if bool(c.get("every", false)) else (c["who"] as Array).any(on_place)
		"dead":
			var dead := func(who: Variant) -> bool:
				if _is_group(str(who)):
					return figures(str(who)).is_empty()
				var l: Dictionary = leader(str(who))
				return l.is_empty() or int(l["le"]) <= 0
			return (c["who"] as Array).any(dead) if bool(c.get("one", false)) else (c["who"] as Array).all(dead)
		"le":
			return int(leader(str(c["who"])).get("le", 9)) < int(c["below"])
		"enemies_gone":
			return _enemies_gone()
		"event":
			var h: Dictionary = state.happened.get(str(c["event"]), {})
			return not h.is_empty() and state.round_num >= int(h["round"]) + int(c.get("rounds", 0))
		"":
			return true
	push_error("DogEvents: unknown condition " + str(c))
	return false


## No enemy leader stands on the map, once there was one. After the computer's round it must also have had none
## to move: one who fell in it is gone a round later, as in the original.
func _enemies_gone() -> bool:
	if not state.enemies_seen or (_moment == COMPUTER and state.ai_hostile_seen):
		return false
	return not state.entities.values().any(func(e: Dictionary) -> bool:
		return str(e["kind"]) == "lead" and int(e["faction"]) >= 2 and int(e["le"]) > 0 and int(e["x"]) >= 0)


## The leader named "slot:N" (enemy slot) or "hero:KEY"; {} if he does not take part.
func leader(who: String) -> Dictionary:
	if who.begins_with("slot:"):
		return eng.armies.slot_lead(who.substr(5).to_int())
	return state.get_entity(int(state.hero_ids_by_name.get(who.trim_prefix("hero:"), -1)))


static func _is_group(who: String) -> bool:
	return who in ["own", "ally", "enemy", "hero"] or who.begins_with("squad:")


## Living figures on the map: "own", "ally" or "enemy" figures (leaders and units), any "hero" of the
## player, "squad:N" (the leader in enemy slot N and his units), or one leader.
func figures(who: String) -> Array:
	var found: Array
	match who:
		"own", "ally", "enemy":
			found = state.entities.values().filter(func(e: Dictionary) -> bool:
				var side: int = int(state.get_owner_leader(e).get("faction", 2))
				return side == 0 if who == "own" else (side == 1 if who == "ally" else side >= 2))
		"hero":
			found = state.own_list.map(state.get_entity).filter(func(e: Dictionary) -> bool: return int(e.get("faction", 2)) == 0)
		_:
			found = [leader(who.replace("squad:", "slot:"))]
			if who.begins_with("squad:"):
				found += found[0].get("unit_ids", []).map(state.get_entity)
	return found.filter(func(e: Dictionary) -> bool: return not e.is_empty() and int(e["le"]) > 0 and int(e["x"]) >= 0)


## The place of a condition: "cells", "rect" [x0, y0, x1, y1], "north_of" and "south_of" a row; several are
## joined by "or".
static func is_inside(c: Dictionary, x: int, y: int) -> bool:
	if c.has("north_of") and y < int(c["north_of"]):
		return true
	if c.has("south_of") and y > int(c["south_of"]):
		return true
	if c.has("rect") and x >= int(c["rect"][0]) and y >= int(c["rect"][1]) and x <= int(c["rect"][2]) and y <= int(c["rect"][3]):
		return true
	return c.get("cells", []).any(func(cell: Array) -> bool: return int(cell[0]) == x and int(cell[1]) == y)


# -----------------------------------------------------------------------------
# Actions
# -----------------------------------------------------------------------------

func _run(a: Dictionary) -> void:
	match str(a["type"]):
		"appear":
			_appear(a)
		"leave":
			for lead in _leaders(a):
				_leave(lead, bool(a.get("blink", false)))
		"side":
			for lead in _leaders(a):
				_set_side(lead, int(a["side"]))
		"target":
			for lead in _leaders(a):
				state.ai_targets[int(lead["id"])] = eng.armies.resolve_target(str(a["target"]), int(lead["id"]))
		"behaviour":
			for lead in _leaders(a):
				eng.armies.set_behaviour(lead, a)
				if a.has("active"):
					_set_active(lead, bool(a["active"]))
		"tiles":
			for t in a["tiles"]:
				state.set_tile(int(t[0]), int(t[1]), int(t[2]))
		"waypoint":
			state.waypoint = Vector2i(int(a["x"]), int(a["y"]))
		"flood":
			var cur: Dictionary = state.flood_cursors.get(str(a["flood"]), {})
			if not cur.is_empty():
				cur["steps"] = int(a.get("per_round", cur["steps"]))
				eng.map_effects.advance_flood(str(a["flood"]), int(a.get("now", 0)))
		"deadly":
			state.deadly_tiles = a["tiles"].map(func(t: Variant) -> int: return int(t))
		"spell":
			eng.rules.cast(-1, int(a["spell"]), int(a["st"]), int(a["x"]), int(a["y"]))
		"cast":
			for lead in _leaders(a):
				var spell: Vector2i = eng.ai.first_spell(lead)
				if spell.x >= 0 and int(lead["le"]) > 0 and int(lead["x"]) >= 0 and int(lead["mp"]) > 0:
					eng.rules.cast(int(lead["id"]), spell.x, spell.y, int(lead["x"]), int(lead["y"]))
		"dialogue":
			state.queue_stseq(str(a["dialogue"]))
		"book":
			state.add_event({"type": "book", "book": str(a["book"]), "chapter": int(a.get("chapter", 1))})
		"treasure":
			_treasure(a)
		"must_survive":
			for key in a.get("remove", []):
				state.must_survive.erase(str(key))
			for key in a.get("add", []):
				if not state.must_survive.has(str(key)):
					state.must_survive.append(str(key))
		"quake":
			state.add_event({"type": "quake", "duration": float(a.get("duration", DogLevels.QUAKE_DUR))})
		"background":
			state.battle_background = int(a["background"])
		"music":
			state.music = [int(a["player"]), int(a["computer"])]
			state.add_event({"type": "music"})
		"sound":
			state.add_event({"type": "sound", "name": str(a["sound"])})
		"view":
			state.add_event({"type": "view", "x": int(a["x"]), "y": int(a["y"])})
		"map":
			eng.levels.enter_map(int(a["map"]))
		"win":
			eng.levels.win("Mission accomplished")
		"lose":
			_lose(a)
		_:
			push_error("DogEvents: unknown action " + str(a))


func _leaders(a: Dictionary) -> Array:
	return (a["who"] as Array).map(func(who: Variant) -> Dictionary: return leader(str(who))).filter(
		func(l: Dictionary) -> bool: return not l.is_empty())


## A leader appears ("slot" or "hero", placed as DogArmies.place says), still with "active": false. "army"
## names a record of the mission's reserve that takes the slot over: what is left of the old leader
## disappears. A fallen enemy leader comes back as he was at the start; a fallen hero does not. A hero who took
## part before brings as many units as he had.
func _appear(a: Dictionary) -> void:
	var lead: Dictionary
	if a.has("hero"):
		var was_here: bool = state.hero_ids_by_name.has(str(a["hero"]))
		lead = eng.armies.hero_in_state(str(a["hero"]), bool(a.get("guest", false)))
		if int(lead["le"]) <= 0:
			return
		if was_here and not a.has("squad_count"):
			a = a.merged({"squad_count": (lead["unit_ids"] as Array).size()})
		eng.armies.set_hero_side(lead, int(a.get("side", 0)), bool(a.get("guest", false)))
	else:
		var slot: int = int(a["slot"])
		lead = eng.armies.slot_lead(slot)
		if bool(a.get("here", false)):
			# In place of the army on the map, where it stands and with as many units as it still has.
			if lead.is_empty() or int(lead["le"]) <= 0 or int(lead["x"]) < 0:
				return
			a = {"squad_count": _squad(lead).size() - 1}.merged(a).merged({"x": lead["x"], "y": lead["y"]}, true)
		var record: Dictionary = {}
		if a.has("army"):
			record = mission_of_army().get("reserve", {}).get(str(a["army"]), {})
		elif lead.is_empty() or int(lead["le"]) <= 0:
			var army: Array = mission_of_army().get("army", [])
			record = army[slot] if slot < army.size() and army[slot] != null else {}
		if not record.is_empty():
			if not lead.is_empty():
				_replace(lead)
			lead = eng.armies.set_enemy_leader(slot, record)
		if lead.is_empty() or int(lead["le"]) <= 0:
			return
		if a.has("side"):
			lead["faction"] = int(a["side"])
	if a.has("unit_type"):
		eng.rules.set_squad_type(lead, int(a["unit_type"]))
	if a.has("combat_archetype"):
		lead["combat_archetype"] = int(a["combat_archetype"])
	eng.armies.set_behaviour(lead, a)
	eng.armies.place(lead, a)
	if int(lead["x"]) < 0:
		return
	eng.armies.record_spawn_army(lead)
	if bool(a.get("blink", false)):
		state.add_event({"type": "blink", "ids": _squad(lead).map(func(f: Dictionary) -> int: return int(f["id"]))})
	if a.has("target") or not state.ai_targets.has(int(lead["id"])):
		state.ai_targets[int(lead["id"])] = eng.armies.resolve_target(str(a.get("target", "raven")), int(lead["id"]))
	_set_active(lead, bool(a.get("active", true)) and int(lead["faction"]) != 0)


## The army belongs to the mission, also on its second map.
func mission_of_army() -> Dictionary:
	return data.levels_by_id[state.main_level]


## Only leaders of the computer are on its list.
func _set_active(lead: Dictionary, on: bool) -> void:
	if on and int(lead["le"]) > 0 and int(lead["x"]) >= 0 and int(lead["faction"]) != 0:
		eng.armies.activate(int(lead["id"]))
	else:
		eng.armies.deactivate(int(lead["id"]))


## Who leaves the player's side is moved by the computer from now on; a leader who stands still stays so.
func _set_side(lead: Dictionary, side: int) -> void:
	var moves: bool = int(lead["faction"]) == 0 or state.active_enemy_slots.has(int(lead["id"]))
	if lead.has("hero_key"):
		eng.armies.set_hero_side(lead, side)
	else:
		lead["faction"] = side
	eng.armies.note_enemy(lead)
	_set_active(lead, moves)


## What is left of an army another one takes the place of disappears.
func _replace(lead: Dictionary) -> void:
	var squad: Array = _squad(lead)
	if not squad.is_empty():
		state.add_event({"type": "leave", "figures": squad.duplicate(true), "blink": false})
	eng.armies.clear_figures(lead)


func _leave(lead: Dictionary, blink: bool) -> void:
	var squad: Array = _squad(lead)
	if squad.is_empty():
		return
	state.add_event({"type": "leave", "figures": squad.duplicate(true), "blink": blink})
	for figure in squad:
		state.remove_entity_from_grid(int(figure["id"]))
	eng.armies.deactivate(int(lead["id"]))


## The leader and his units, as far as they are on the map.
func _squad(lead: Dictionary) -> Array:
	return ([lead] + lead["unit_ids"].map(state.get_entity)).filter(
		func(f: Dictionary) -> bool: return not f.is_empty() and int(f["x"]) >= 0)


# -----------------------------------------------------------------------------
# Finds
# -----------------------------------------------------------------------------

## A chest opens when a figure of the player stands on it; "opens": "hero" leaves it to the leaders of the
## mission's list. "open_tile" is its picture afterwards, "sound" is heard.
func _open_chests() -> void:
	var chests: Array = mission.get("chests", [])
	for i in range(chests.size()):
		var c: Dictionary = chests[i]
		var id: String = "%d:%d" % [state.level, i]
		var who: String = "hero" if str(c.get("opens", "")) == "hero" else "own"
		if state.opened_chests.has(id) or not figures(who).any(func(f: Dictionary) -> bool:
				return int(f["x"]) == int(c["x"]) and int(f["y"]) == int(c["y"])):
			continue
		state.opened_chests.append(id)
		if c.has("open_tile"):
			state.set_tile(int(c["x"]), int(c["y"]), int(c["open_tile"]))
		if c.has("sound"):
			state.add_event({"type": "sound", "name": str(c["sound"])})
		var finder: Dictionary = state.get_owner_leader(state.get_entity(state.get_occ(int(c["x"]), int(c["y"]))))
		finder["xp"] = int(finder["xp"]) + int(c.get("xp", 0))
		eng.levels.open_chest(int(c["x"]), int(c["y"]), int(c.get("gold", 0)), int(c.get("item_id", 0)), int(c.get("xp", 0)))


## Gold, an item and XP for the party; every hero on the map gets the XP. With "window" they are shown like
## the content of a chest, found by the first hero.
func _treasure(a: Dictionary) -> void:
	var xp: int = int(a.get("xp", 0))
	var heroes: Array = figures("hero")
	for hero in heroes:
		hero["xp"] = int(hero["xp"]) + xp
	if bool(a.get("window", false)) and not heroes.is_empty():
		eng.levels.open_chest(int(heroes[0]["x"]), int(heroes[0]["y"]), int(a.get("gold", 0)), int(a.get("item_id", 0)), xp)
		return
	state.gold = maxi(0, state.gold + int(a.get("gold", 0)))
	if int(a.get("item_id", 0)) > 0:
		state.party_bag.append(int(a["item_id"]))
