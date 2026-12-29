## The campaign being played: the original one ({}), or an own one from its file (data/campaign_schema.json).
## The second map inside a mission (the prison of mission 12) is no mission of the list.
extends RefCounted

const ORIGINAL_ID := "original"
const ORIGINAL_NAMES := ["Das Erbe von Morgan", "The Legacy of Morgan"]
const ORIGINAL_LEVELS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
const ORIGINAL_PRISON := 20
const ORIGINAL_GOLD := 300

## The content of the campaign's file, {} for the original campaign.
var doc: Dictionary = {}
var id := ORIGINAL_ID
var starting_gold := ORIGINAL_GOLD
var level_ids: Array = ORIGINAL_LEVELS.duplicate()


func _init(content: Dictionary = {}) -> void:
	doc = content
	if not doc.is_empty():
		id = str(doc["id"])
		starting_gold = maxi(0, int(doc.get("starting_gold", ORIGINAL_GOLD)))
		level_ids = (doc["missions"] as Array).filter(func(m: Dictionary) -> bool: return not m.has("second_map_of")).map(
			func(m: Dictionary) -> int: return int(m["level"]))


func is_original() -> bool:
	return doc.is_empty()


func name(english: bool) -> String:
	if is_original():
		return ORIGINAL_NAMES[1 if english else 0]
	return str(doc["name_en"]) if english and not str(doc.get("name_en", "")).is_empty() else str(doc["name"])


func has_books() -> bool:
	return not doc.get("books", {}).is_empty()


## A mission or a second map of this campaign.
func has_level(level: int) -> bool:
	if is_original():
		return level in ORIGINAL_LEVELS or level == ORIGINAL_PRISON
	return (doc["missions"] as Array).any(func(m: Dictionary) -> bool: return int(m["level"]) == level)


func first_level() -> int:
	return int(level_ids[0])


## The number the player sees: the place of the mission in the campaign.
func number_of(campaign_level: int) -> int:
	return level_ids.find(campaign_level) + 1


## Mission that follows `campaign_level` (DogState.campaign_level()); -1 after the last one.
func next_level(campaign_level: int) -> int:
	var place := number_of(campaign_level)
	return int(level_ids[place]) if place > 0 and place < level_ids.size() else -1
