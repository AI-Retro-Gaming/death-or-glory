## What sets one campaign of the built-in player apart from the next, for whoever watches: whom he raises first, what army
## he hires, how bold he is and which way the promotions go. All of it follows from one number that is drawn when he begins
## and kept with the game (DogState.style); with 0 he plays as he wins most often.
extends RefCounted

const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")

## {"armies": [{"words": [German, English], "times": {trait of Temper.gd: factor}}, …], "spirits": the same}
const STYLES := "res://data/styles.json"
## After so many failed tries in a mission he plays it as he wins most often.
const TRIES := 2

static var _styles := {}

var _number: int
var _army := {}
var _spirit := {}


static func draw() -> int:
	return randi_range(1, 0x7fffffff)


func _init(number: int) -> void:
	_number = number
	if _styles.is_empty():
		_styles = JSON.parse_string(FileAccess.get_file_as_string(STYLES))
	_army = _one_of("armies")
	_spirit = _one_of("spirits")


func _one_of(kind: String) -> Dictionary:
	return _styles[kind][_lot(kind, _styles[kind].size())]


## One of so many, always the same for the same question.
func _lot(question: String, many: int) -> int:
	var dice := RandomNumberGenerator.new()
	dice.seed = hash("%d %s" % [_number, question])
	return dice.randi_range(0, many - 1)


## The numbers of a character who plays this mission in this style.
func applied_to(character: Dictionary, st: DogState, tries: int) -> Dictionary:
	if _number == 0 or tries >= TRIES:
		return character
	var out := Temper.changed(Temper.changed(character, _army["times"]), _spirit["times"])
	var temper := Temper.new(out)
	var first := favourite(st, int(temper.modest))
	# Where no last blow is kept for anybody it takes everybody's blows to win.
	return out if first.is_empty() or out.has("pupil") or temper.last_blow <= 0.0 else out.merged({"pupil": int(first["id"])})


## Whom he raises now: of the heroes who can still be promoted the first in the order of this campaign; {} when there is
## none. Not the one who must not be promoted yet. In some campaigns everybody gets his first promotion before anybody gets
## the second one.
func favourite(st: DogState, modest := -1) -> Dictionary:
	var best := {}
	for f: Dictionary in st.entities.values() if _number != 0 else []:
		if Scout.is_hero(st, f) and int(f["le"]) > 0 and int(f["xp_threshold"]) > 0 and int(f["id"]) != modest:
			if best.is_empty() or _turn(f) < _turn(best):
				best = f
	return best


func _turn(hero: Dictionary) -> int:
	return _lot("turn of %d" % int(hero["id"]), 1 << 30) + (int(hero["rank"]) << 30 if _is_by_turns() else 0)


func _is_by_turns() -> bool:
	return _lot("by turns", 2) == 1


## Which of some ways a leader goes with his next promotion; -1: the best one.
func way(lead: Dictionary, ways: Array) -> int:
	return ways[_lot("way of %d from %d" % [int(lead["id"]), int(lead["rank"])], ways.size())] if _number != 0 else -1


## What there is to know about it, in the language of the game.
func words(st: DogState, modest := -1) -> String:
	if _number == 0:
		return ""
	var i := 1 if Loc.is_english() else 0
	var first := favourite(st, modest)
	var parts := [_army["words"][i], _spirit["words"][i]]
	if not first.is_empty():
		parts.push_front(("%s first" if i == 1 else "%s zuerst") % Loc.leader(str(first["name"])))
	return ", ".join(parts.filter(func(part: String) -> bool: return not part.is_empty()))
