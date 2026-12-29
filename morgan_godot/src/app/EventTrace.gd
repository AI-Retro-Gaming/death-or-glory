## Tells Morgan Studio what the events of a mission do while the user test plays it: a line of JSON for each
##   {"rule": "events"/"victory"/"defeat", "index", "id", "level", "round", "moment", "count", "met", "parts"}
##       an entry was looked at; "parts" says of its condition and of each one in it whether it is met, by the path the
##       editor uses ("if", "if/all/0", "if/all/1/not"). One that is still not met is told again when a part has changed.
##   {"again": the same list, "index", "level", "round"}
##       in this round, too, it was looked at and nothing had changed
##   {"acted": index of the event, "action", "level", "round"}
##   {"won": level, "next": level, "party"}
##       the heroes as they go on to the next mission, in the form DogEngine.set_party takes.
## With a "run" in the test play every line has it: the editor knows by it which game speaks.
extends RefCounted

var _eng: DogEngine
var _tell: Callable
var _run := ""
## What was told last of each entry that was not met: its parts, and the round.
var _told: Dictionary = {}
## The map of the event whose actions are carried out: one of them may lead to another map.
var _level := 0


func _init(engine: DogEngine, tell: Callable, run := "") -> void:
	_eng = engine
	_tell = tell
	_run = run
	engine.events.looked_at.connect(_looked_at)
	engine.events.acted.connect(_acted)


## Lines go to the end of a file the editor reads while the game runs.
static func to_file(path: String) -> Callable:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return Callable()
	return func(line: String) -> void:
		file.store_line(line)
		file.flush()


func _say(what: Dictionary) -> void:
	if not _run.is_empty():
		what["run"] = _run
	_tell.call(JSON.stringify(what))


func _looked_at(list: String, index: int, moment: String, is_met: bool) -> void:
	var entry: Dictionary = _eng.events.mission[list][index]
	_level = _eng.state.level
	var parts := {}
	_look(entry.get("if", {}), "if", parts)
	var key := "%d/%s/%d" % [_level, list, index]
	var told: Dictionary = _told.get(key, {})
	if not is_met and told.get("parts") == parts:
		if int(told["round"]) != _eng.state.round_num:
			told["round"] = _eng.state.round_num
			_say({"again": list, "index": index, "level": _level, "round": _eng.state.round_num})
		return
	_told[key] = {"parts": parts, "round": _eng.state.round_num} if not is_met else {}
	var id := str(entry.get("id", ""))
	_say({"rule": list, "index": index, "id": id, "level": _level, "round": _eng.state.round_num, "moment": moment,
		"count": int(_eng.state.happened.get(id, {}).get("count", 0)), "met": is_met, "parts": parts})


func _look(c: Dictionary, path: String, parts: Dictionary) -> void:
	parts[path] = _eng.events.met(c)
	for group in ["all", "any"]:
		var members: Array = c.get(group, [])
		for i in range(members.size()):
			_look(members[i], "%s/%s/%d" % [path, group, i], parts)
	if c.has("not"):
		_look(c["not"], path + "/not", parts)


func _acted(index: int, action: int) -> void:
	_say({"acted": index, "action": action, "level": _level, "round": _eng.state.round_num})


func won(next: int) -> void:
	_say({"won": _eng.state.campaign_level(), "next": next, "party": _party()})


func _party() -> Dictionary:
	var heroes := {}
	var state := _eng.state
	for key: String in _eng.data.hero_keys():
		var lead: Dictionary = state.get_entity(int(state.hero_ids_by_name[key])) if state.hero_ids_by_name.has(key) else state.benched_heroes.get(key, {})
		if lead.is_empty():
			continue
		var hero := {"xp": int(lead["xp"]), "items": (lead["equip_slots"] as Array).map(func(item: Variant) -> int: return int(item))}
		var title := str(lead["title"])
		if title != str(_eng.armies.new_hero(key)["title"]):
			for i in range(_eng.data.classes.size()):
				if str(_eng.data.classes[i]["title"]) == title:
					hero["class"] = i
					break
		if int(lead["le"]) <= 0:
			hero["dead"] = true
		heroes[key] = hero
	return {"gold": state.gold, "bag": state.party_bag.duplicate(), "heroes": heroes}
