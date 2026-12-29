## What a language model keeps for good: what it has learned about the game, for every mission or for a single one, and its
## notes of the battle it was in. In a file beside the saved games; the player can read and delete it (ChatWindow.gd).
extends RefCounted

signal changed

const FILE := "model_memory.json"
const LONGEST := 300
## So many lessons for every mission, and so many for each single one: they are told with every question.
const MOST_ALWAYS := 30
const MOST_HERE := 12

## {"number", "text", "campaign", "mission"}, the oldest first; mission 0: for every mission, whatever the campaign.
var lessons: Array = []
## The last notes, and when they were written: {"text", "campaign", "mission", "round"}.
var _notes := {}
var _dir := ""


# ----------------------------------------------------------------- lessons

func lessons_for(campaign: String, mission: int) -> Array:
	return lessons.filter(func(one: Dictionary) -> bool: return one["mission"] == mission and (mission == 0 or one["campaign"] == campaign))


## Keeps a lesson. Why it cannot, "" when it is kept.
func learn(text: String, campaign: String, mission: int) -> String:
	text = " ".join(text.split("\n", false)).strip_edges().left(LONGEST)
	if text.is_empty():
		return "nothing to remember"
	var others := lessons_for(campaign, mission)
	if others.any(func(one: Dictionary) -> bool: return one["text"] == text):
		return ""
	var most := MOST_HERE if mission > 0 else MOST_ALWAYS
	if others.size() >= most:
		return "you remember %d things %s, that is all there is room for: forget one of them first" % [most, "for mission %d" % mission if mission > 0 else "for every mission"]
	var number: int = lessons.reduce(func(highest: int, one: Dictionary) -> int: return maxi(highest, one["number"]), 0) + 1
	lessons.append({"number": number, "text": text, "campaign": campaign if mission > 0 else "", "mission": mission})
	_write()
	return ""


func forget(number: int) -> bool:
	var left := lessons.filter(func(one: Dictionary) -> bool: return one["number"] != number)
	if left.size() == lessons.size():
		return false
	lessons = left
	_write()
	return true


func forget_all() -> void:
	lessons = []
	_notes = {}
	_write()


# ------------------------------------------------------------------- notes

func keep_notes(text: String, campaign: String, mission: int, round_num: int) -> void:
	_notes = {"text": text, "campaign": campaign, "mission": mission, "round": round_num}
	_write()


## The notes of a battle that goes on; "" when they belong to another one, or to one that has gone farther.
func notes_for(campaign: String, mission: int, round_num: int) -> String:
	var is_same: bool = not _notes.is_empty() and _notes["campaign"] == campaign and _notes["mission"] == mission and _notes["round"] <= round_num
	return _notes["text"] if is_same else ""


# ---------------------------------------------------------------- the file

func read(dir: String) -> void:
	_dir = dir
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(FILE))) if FileAccess.file_exists(dir.path_join(FILE)) else null
	if not doc is Dictionary:
		return
	lessons = _list(doc.get("lessons")).filter(func(one: Variant) -> bool: return one is Dictionary and one.has_all(["number", "text", "campaign", "mission"])) \
		.map(func(one: Dictionary) -> Dictionary: return {"number": int(one["number"]), "text": str(one["text"]).left(LONGEST), "campaign": str(one["campaign"]), "mission": int(one["mission"])})
	var notes: Variant = doc.get("notes")
	if notes is Dictionary and notes.has_all(["text", "campaign", "mission", "round"]):
		_notes = {"text": str(notes["text"]), "campaign": str(notes["campaign"]), "mission": int(notes["mission"]), "round": int(notes["round"])}


static func _list(value: Variant) -> Array:
	return value if value is Array else []


func _write() -> void:
	if not _dir.is_empty():
		var file := FileAccess.open(_dir.path_join(FILE), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({"lessons": lessons, "notes": _notes}, "\t"))
	changed.emit()
