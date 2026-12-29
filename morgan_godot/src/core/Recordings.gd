## The names of the recordings in which the texts of StoryText.gd are read aloud. A window reads several one
## after the other. An own campaign has none, but for the texts it takes from the original.
extends RefCounted

const StoryText := preload("res://src/core/StoryText.gd")


## Pages count from 0.
static func opening(page: int) -> Array:
	return ["intro_%d" % (page + 1)] if _is_original() or StoryText.campaign.get("opening") is String else []


static func dialogue(key: String, page: int) -> Array:
	return [] if StoryText.campaign.get("dialogues", {}).has(key) else ["%s_%d" % [key, page + 1]]


static func chapter_card(level: int) -> Array:
	return ["chapter%d" % level] if _is_original() else []


static func briefing(level: int) -> Array:
	return ["taunt%d" % level, "goal%d" % level, "loss%d" % level] if _is_original() else []


## The story after a victory, all its pages.
static func prologue(level: int) -> Array:
	return ["prolog%d" % level] if _is_original() else []


static func ending(page: int) -> Array:
	return ["ending_%d" % (page + 1)] if _is_original() or StoryText.campaign.get("ending") is String else []


static func info(id: int) -> Array:
	return ["info%d" % id] if _has_no_own(id) else []


static func last_words(id: int) -> Array:
	return ["death%d" % id] if _has_no_own(id) else []


static func _is_original() -> bool:
	return StoryText.campaign.is_empty()


static func _has_no_own(id: int) -> bool:
	return (StoryText.campaign.get("texts", {}).get(str(id), {}) as Dictionary).is_empty()
