## What a mission wants from the player, as places to go to and opponents to defeat: read from its conditions of victory
## (data/campaign_schema.json). The missions of the original are program code; their template says the same as data.
extends RefCounted

const TEMPLATE := "res://data/templates/original_missions.json"
## What somebody remembers who has seen nothing of a battle yet: what memory() gives back.
const FRESH := {"level": -1, "happened": {}}

static var _template := {}
## The cells of places, by condition: they do not change.
static var _cells := {}

var _eng: DogEngine
## The round an event of the map has happened in, by id: the original's missions keep no record of theirs.
var _happened := {}
var _level := -1


func _init(engine: DogEngine) -> void:
	_eng = engine


## What to do now: {"foes": [ids]}, {"who": [ids], "cells": [Vector2i]}, or {} when nothing is known.
func now() -> Dictionary:
	_watch_events()
	for wish in _wishes() + _openings():
		var goal := _goal_of(wish)
		if not goal.is_empty():
			return goal
	return {}


## All that opens the way when the goal of now() cannot be reached: levers, gates, places where something happens. Goals
## as from now(), with the cells it changes: "opens", cell index -> tile.
func detours() -> Array:
	var out: Array = []
	for ev: Dictionary in _mission().get("events", []):
		for place in _places_of(ev):
			var goal := _goal_of(place)
			if not goal.is_empty():
				goal["opens"] = _tiles_of(ev)
				out.append(goal)
	return out


## Somebody whose arrival at a place is the defeat: {"foe": id, "cells": [Vector2i]}, {} when there is nobody.
func fugitive() -> Dictionary:
	for entry: Dictionary in _mission().get("defeat", []):
		var c: Dictionary = entry["if"]
		if str(c.get("type", "")) == "at" and str(c["who"][0]).begins_with("slot:"):
			var foe: Dictionary = _eng.events.leader(str(c["who"][0]))
			if _is_seen(foe):
				return {"foe": int(foe["id"]), "cells": _cells_in(c)}
	return {}


func _mission() -> Dictionary:
	if _eng.state.level_script != "original":
		return _eng.data.levels_by_id.get(_eng.state.level, {})
	if _template.is_empty():
		for mission: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(TEMPLATE))["missions"]:
			_template[int(mission["level"])] = mission
	return _template.get(_eng.state.level, {})


func _watch_events() -> void:
	if _level != _eng.state.level or _eng.state.round_num <= 1:
		_level = _eng.state.level
		_happened.clear()
	for ev: Dictionary in _mission().get("events", []):
		if not _happened.has(str(ev["id"])) and (_is_met(ev.get("if", {})) or _has_come(ev)):
			_happened[str(ev["id"])] = _eng.state.round_num


## The armies that still take the place of fallen ones: their records in the mission's reserve.
func armies_to_come() -> Array:
	var out: Array = []
	for ev: Dictionary in _mission().get("events", []):
		if not _has_happened(str(ev["id"])):
			out.append_array(_armies_of(ev).values())
	return out


## Whether an enemy leader comes back with a new army as soon as he alone falls.
func rises_again(foe: Dictionary) -> bool:
	return (_mission().get("events", []) as Array).any(func(ev: Dictionary) -> bool:
		if _has_happened(str(ev["id"])):
			return false
		return _armies_of(ev).keys().any(func(slot: int) -> bool:
			return _eng.armies.slot_lead(slot).get("id", -1) == foe["id"] and _parts_of(ev.get("if", {})).all(func(c: Dictionary) -> bool:
				return c.get("who", []) == ["slot:%d" % slot] if str(c.get("type", "")) == "dead" else _is_met(c))))


## The armies an event puts in the place of others: enemy slot -> record.
func _armies_of(ev: Dictionary) -> Dictionary:
	var out := {}
	for action: Dictionary in ev["do"]:
		if str(action["type"]) == "appear" and action.has("army"):
			out[int(action["slot"])] = _mission()["reserve"][str(action["army"])]
	return out


## Whether an army an event brings is there. Events of the computer's round are only seen by what they leave behind.
func _has_come(ev: Dictionary) -> bool:
	var armies := _armies_of(ev)
	return armies.keys().any(func(slot: int) -> bool:
		var lead: Dictionary = _eng.armies.slot_lead(slot)
		return _is_there(lead) and lead["name"] == armies[slot]["name"])


## Whether new armies come when somebody gets to one of these cells.
func brings_armies(cells: Array) -> bool:
	return (_mission().get("events", []) as Array).any(func(ev: Dictionary) -> bool:
		return (ev["do"] as Array).any(func(action: Dictionary) -> bool: return str(action["type"]) == "appear") \
			and _places_of(ev).any(func(place: Dictionary) -> bool: return _cells_in(place) == cells))


func count_of_events() -> int:
	return _happened.size()


## What has to be known of the rounds before; recall() gives it back.
func memory() -> Dictionary:
	return {"level": _level, "happened": _happened.duplicate()}


func recall(memory_of_another: Dictionary) -> void:
	_level = int(memory_of_another["level"])
	_happened = (memory_of_another["happened"] as Dictionary).duplicate()


func _has_happened(id: String) -> bool:
	return _round_of(id) >= 0


## The round an event has happened in, -1 before.
func _round_of(id: String) -> int:
	return int(_eng.state.happened[id]["round"]) if _eng.state.happened.has(id) else int(_happened.get(id, -1))


func _is_met(c: Dictionary) -> bool:
	if c.has("all"):
		return (c["all"] as Array).all(_is_met)
	if c.has("any"):
		return (c["any"] as Array).any(_is_met)
	if c.has("not"):
		return not _is_met(c["not"])
	if str(c.get("type", "")) != "event":
		return _eng.events.met(c)
	var since := _round_of(str(c["event"]))
	return since >= 0 and _eng.state.round_num >= since + int(c.get("rounds", 0))


## The conditions that are still open on the way to the first victory, the next one first.
func _wishes() -> Array:
	var out: Array = []
	for entry: Dictionary in _mission().get("victory", []):
		out.append_array(_open_parts(entry["if"]))
	for ev: Dictionary in _mission().get("events", []):
		if (ev["do"] as Array).any(func(a: Dictionary) -> bool: return str(a["type"]) in ["win", "map"]):
			out.append_array(_open_parts(ev.get("if", {})))
	return out


## Events that have not happened and wait for the player at a place.
func _openings() -> Array:
	var out: Array = []
	for ev: Dictionary in _mission().get("events", []):
		out.append_array(_places_of(ev))
	return out


## Where an event waits for the player; nowhere while it waits for another event.
func _places_of(ev: Dictionary) -> Array:
	var parts := _parts_of(ev.get("if", {}))
	if _has_happened(str(ev["id"])) or parts.any(func(c: Dictionary) -> bool: return str(c.get("type", "")) == "event" and not _is_met(c)):
		return []
	return parts.filter(func(c: Dictionary) -> bool: return str(c.get("type", "")) == "at" and not _is_met(c))


## The cells an event changes: cell index -> tile.
static func _tiles_of(ev: Dictionary) -> Dictionary:
	var out := {}
	for action: Dictionary in ev["do"]:
		for tile: Array in action["tiles"] if str(action["type"]) == "tiles" else []:
			out[DogState.cell_idx(int(tile[0]), int(tile[1]))] = int(tile[2])
	return out


## The single conditions a condition is made of.
static func _parts_of(c: Dictionary) -> Array:
	if not c.has("all") and not c.has("any"):
		return [c]
	var out: Array = []
	for part: Dictionary in c.get("all", c.get("any", [])):
		out.append_array(_parts_of(part))
	return out


## What is still to be done for a condition, also for the events it waits for and for those that bring somebody who has to
## fall. `looked_at` keeps the ids of events that have been followed: one can wait for what it brings itself.
func _open_parts(c: Dictionary, looked_at := {}) -> Array:
	var out: Array = []
	for part: Dictionary in _parts_of(c):
		if str(part.get("type", "")) in ["at", "dead", "enemies_gone"] and not _is_met(part):
			out.append(part)
		for ev: Dictionary in _events_before(part):
			if not looked_at.has(str(ev["id"])):
				looked_at[str(ev["id"])] = true
				out.append_array(_open_parts(ev.get("if", {}), looked_at))
	return out


## The events that have to happen before a condition can be met.
func _events_before(c: Dictionary) -> Array:
	var absent: Array = (c["who"] as Array).filter(_is_absent) if str(c.get("type", "")) == "dead" else []
	return (_mission().get("events", []) as Array).filter(func(ev: Dictionary) -> bool:
		if _has_happened(str(ev["id"])):
			return false
		return str(ev["id"]) == str(c.get("event", "")) or (ev["do"] as Array).any(func(a: Dictionary) -> bool:
			return str(a["type"]) == "appear" and absent.has("slot:%d" % int(a.get("slot", -1)))))


## Whether a leader is still to come.
func _is_absent(who: String) -> bool:
	var lead: Dictionary = _eng.events.leader(who)
	return not lead.is_empty() and int(lead["le"]) > 0 and not _is_there(lead)


func _goal_of(c: Dictionary) -> Dictionary:
	match str(c["type"]):
		"at":
			var who: Array = []
			for key in c["who"]:
				who.append_array(_eng.events.figures(str(key)).filter(_is_own).map(func(f: Dictionary) -> int: return int(f["id"])))
			var cells := _cells_in(c)
			return {} if who.is_empty() or cells.is_empty() else {"who": who, "cells": cells}
		"dead":
			var foes: Array = (c["who"] as Array).map(func(key: Variant) -> Dictionary: return _eng.events.leader(str(key))).filter(_is_seen)
			return {} if foes.is_empty() else {"foes": foes.map(func(f: Dictionary) -> int: return int(f["id"]))}
	var leaders: Array = _eng.state.entities.values().filter(func(f: Dictionary) -> bool: return str(f["kind"]) == "lead" and _is_seen(f))
	return {} if leaders.is_empty() else {"foes": leaders.map(func(f: Dictionary) -> int: return int(f["id"]))}


func _cells_in(c: Dictionary) -> Array:
	var key := [c, _eng.state.map_w, _eng.state.map_h]
	if not _cells.has(key):
		var cells: Array = []
		for y in range(1, _eng.state.map_h + 1):
			for x in range(1, _eng.state.map_w + 1):
				if _eng.events.is_inside(c, x, y):
					cells.append(Vector2i(x, y))
		cells.make_read_only()
		_cells[key] = cells
	return _cells[key]


func _is_own(f: Dictionary) -> bool:
	return int(_eng.state.get_owner_leader(f).get("faction", 2)) == 0


static func _is_there(f: Dictionary) -> bool:
	return not f.is_empty() and int(f["le"]) > 0 and int(f["x"]) > 0


func _is_seen(f: Dictionary) -> bool:
	return _is_there(f) and not _eng.state.is_allied_to_player(f) \
		and not _eng.state.is_fogged(int(f["x"]), int(f["y"]))
