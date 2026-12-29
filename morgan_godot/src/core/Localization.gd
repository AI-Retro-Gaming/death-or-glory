class_name Loc
extends RefCounted

## The language of the game, chosen on the title screen (not stored): the German original or English.
## The data files hold the German names of the original, which also serve as keys; the functions below
## give the name to show. The longer texts are in StoryText.gd, the English pictures in assets/en.

const GERMAN := "de"
const ENGLISH := "en"
const NAMES_PATH := "res://data/dog_extracted/translations_en.json"
const CORRECTED_PATH := "res://data/dog_extracted/german_corrected.json"

static var mode := GERMAN
static var _names: Dictionary = {}
## The English names of the campaign being played, by the German ones; they go before those of the game.
static var campaign_names: Dictionary = {}

## Whether the German of the original is shown without its mistakes in spelling and grammar, as in the modern look, which
## reads it aloud. The old spelling of 1994 stays.
static var is_corrected := false
## {"names": {section: {name: corrected}}, "texts": {name of the recording: corrected text}}, only what differs.
static var _corrected: Dictionary = {}

const DE_UI := {
	"replay_intro": "Intro (I)",
	"objective": "AUFGABE:",
	"defeat": "VERLOREN:",
	"tactic": "Taktik",
	"tactics": ["Warten", "Folgen", "Folgen + Angriff"],
}


static func set_mode(new_mode: String) -> void:
	mode = ENGLISH if new_mode == ENGLISH else GERMAN


static func is_english() -> bool:
	return mode == ENGLISH


## A section of the English names: "ui", "stats", "terrain", "items", "spells", "units", "leaders", "titles".
static func _section(section: String) -> Dictionary:
	if _names.is_empty():
		_names = JSON.parse_string(FileAccess.get_file_as_string(NAMES_PATH))
	return _names[section]


static func _shown(section: String, name: String) -> String:
	if is_english():
		return str(campaign_names.get(name, _section(section).get(name, name)))
	return _correction("names").get(section, {}).get(name, name)


static func _correction(kind: String) -> Dictionary:
	if not is_corrected:
		return {}
	if _corrected.is_empty():
		_corrected = JSON.parse_string(FileAccess.get_file_as_string(CORRECTED_PATH))
	return _corrected[kind]


## A German text of the original (its lines, or a string) as it is shown; `id`: the name of its recording (Recordings.gd).
static func german(id: String, text: Variant) -> Variant:
	return _correction("texts").get(id, text)


static func ui(key: String) -> String:
	return str(_section("ui")[key] if is_english() else DE_UI[key])


static func tactic_name(idx: int) -> String:
	var names: Array = _section("ui")["tactics"] if is_english() else DE_UI["tactics"]
	return str(names[clampi(idx, 0, names.size() - 1)])


## "Runde 3", or "Runde 3 / 45" in a mission that is lost after round 45 (`last`; 0 without a limit).
static func round_of(number: int, last: int) -> String:
	return "%s %d%s" % ["Round" if is_english() else "Runde", number, " / %d" % last if last > 0 else ""]


## Abbreviation of a value: AP, VP, LE, MP, MV, BW, EP, RA, A+, V+, NM, LA, AN.
static func stat(name: String) -> String:
	return _shown("stats", name)


static func terrain(name: String) -> String:
	return _shown("terrain", name)


static func item(name: String) -> String:
	return _shown("items", name)


static func spell(name: String) -> String:
	return _shown("spells", name)


static func unit(name: String) -> String:
	return _shown("units", name)


static func leader(name: String) -> String:
	return _shown("leaders", name)


static func title(name: String) -> String:
	return _shown("titles", name)
