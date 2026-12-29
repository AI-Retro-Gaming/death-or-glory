## What a language model has answered (ModelRules.gd): one JSON object, whatever stands round it.
extends RefCounted

const LONGEST_SAYING := 200
const LONGEST_NOTES := 3000
const LONGEST_REPLY := 1500
const MOST_ORDERS := 80
const MOST_ASKED := 12
const MOST_LESSONS := 8
const MOST_REPEATS := 5


## {"say", "reply", "notes", "orders": [String], "ask": [String], "end", "repeat", "remember": [{"text", "mission"}], "forget": [int]}
## with everything that is missing filled in, or {"error"}. Mission 0: for every mission.
static func read(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(_object_in(text)) != OK or not json.data is Dictionary:
		return {"error": "your answer was not one JSON object"}
	var said: Dictionary = json.data
	for key: String in ["orders", "ask", "remember", "forget"]:
		if said.get(key) == null:
			said[key] = []
		elif not said[key] is Array:
			return {"error": "\"%s\" must be a list" % key}
	return {
		"say": " ".join(_text(said, "say").split("\n", false)).left(LONGEST_SAYING),
		"reply": _text(said, "reply").strip_edges().left(LONGEST_REPLY),
		"notes": _text(said, "notes").left(LONGEST_NOTES),
		"orders": _lines(said["orders"], MOST_ORDERS),
		"ask": _lines(said["ask"], MOST_ASKED),
		"end": bool(said["end"]) if said.get("end") is bool else true,
		"repeat": clampi(int(said["repeat"]), 0, MOST_REPEATS) if said.get("repeat") is float else 0,
		"remember": (said["remember"] as Array).slice(0, MOST_LESSONS).map(_lesson),
		"forget": (said["forget"] as Array).filter(func(number: Variant) -> bool: return number is float).map(func(number: float) -> int: return int(number)),
	}


static func _lines(list: Array, most: int) -> Array:
	return list.slice(0, most).map(func(line: Variant) -> String: return str(line))


## A text, or {"text", "mission"} for something that holds in one mission only.
static func _lesson(said: Variant) -> Dictionary:
	if not said is Dictionary:
		return {"text": str(said), "mission": 0}
	return {"text": _text(said, "text"), "mission": maxi(0, int(said["mission"])) if said.get("mission") is float else 0}


## From the first brace to the last: some put thoughts or a frame round it.
static func _object_in(text: String) -> String:
	var begin := text.find("{")
	return text.substr(begin, text.rfind("}") - begin + 1) if begin >= 0 else ""


static func _text(said: Dictionary, key: String) -> String:
	var value: Variant = said.get(key, "")
	return "" if value == null else str(value)
