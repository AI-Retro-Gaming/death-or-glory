## What a happening on the battlefield sounds like: the weapon of who strikes and the armour of who is struck, the voice
## of who falls, the steps of who marches. data/sounds.json says of each look what it carries, wears and is.
extends RefCounted

const FILE := "res://data/sounds.json"
## Places in the entry of a look.
enum Part { WEAPON, ARMOUR, VOICE, STEP }
## How much quieter than the weapon the others are, in dB.
const ARMOUR_DB := -3.0
const SWING_DB := -5.0
const RATTLE_DB := -8.0
const ACCENT_DB := -6.0
## How often a weapon is heard in the air, armour on the march, and a horse when its rider falls.
const SWINGS := 0.35
const RATTLES := 0.3
const HORSES := 0.35
## Who walks is heard only from so near; hooves and wings are heard from everywhere.
const FOOT := 0.32

static var _table: Dictionary = {}


static func table() -> Dictionary:
	if _table.is_empty():
		_table = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	return _table


## A part of a look; one that is not in the table is a soldier with a sword.
static func part(look: String, which: Part) -> String:
	return str(table()["looks"].get(look, table()["looks"][""])).get_slice(" ", which)


## The sounds of a cue (AudioFX.hear), each as [name, dB]. `luck`: numbers from 0 to 1.
static func layers(cue: Dictionary, luck: Callable) -> Array:
	var by := str(cue.get("by", ""))
	match str(cue["what"]):
		"clash":
			var out := [[part(by, Part.WEAPON), 0.0], [part(str(cue.get("of", "")), Part.ARMOUR), ARMOUR_DB]]
			return out + ([["swing", SWING_DB]] if luck.call() < SWINGS else [])
		"shot":
			return [[part(by, Part.WEAPON), 0.0]]
		"cry":
			var rides := part(by, Part.STEP) == "hooves"
			return [[part(by, Part.VOICE), 0.0]] + ([["horse", ACCENT_DB]] if rides and luck.call() < HORSES else [])
		"fallen":
			return [["wax_crack", 0.0]]
		"step":
			return _steps(by, bool(cue.get("hard", false)), float(cue.get("loud", 1.0)), luck)
		"spell":
			return [[str(table()["spells"].get(str(int(cue["spell"])), "fire_spell")), 0.0]]
	return [[str(cue["what"]), 0.0]]


static func _steps(look: String, is_hard: bool, loud: float, luck: Callable) -> Array:
	var step := part(look, Part.STEP)
	if step in ["hooves", "wings"]:
		return [[step, 0.0]]
	if step == "none" or loud < FOOT:
		return []
	if step != "march":
		return [[step, 0.0]]
	var rattles: bool = part(look, Part.ARMOUR) in ["mail", "plate"] and luck.call() < RATTLES
	return [["march_hard" if is_hard else "march_soft", 0.0]] + ([["armour", RATTLE_DB]] if rattles else [])
