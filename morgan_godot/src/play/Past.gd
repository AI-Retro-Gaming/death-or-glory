## What the player remembers of a battle: how long there has been no fight, how long no enemy has fallen, how long nobody has
## got on, and who was seen where.
extends RefCounted

## More rounds than anybody waits.
const LONG_AGO := 99
## After so many rounds without a fallen enemy waiting for them brings nothing any more, and blows and spells that lead to
## nothing do not count as a fight.
const IN_VAIN := 30
## Whoever gets to another square of so many cells has got on.
const SQUARE := 4
## What somebody remembers who has seen nothing yet: everything memory() gives back.
const FRESH := {"lull": LONG_AGO, "seen": {}, "calm": 0, "has_fought": false, "is_fighting": false, "idle": 0, "places": {},
	"standstill": 0, "fallen_foes": 0, "in_vain": 0, "sightings": {}, "lives": {}, "formation": {},
	"wounded": {}}

## Rounds since the last fight or since somebody new has come into sight, and where the enemy leaders stood when they were
## seen for the first time: [id, name] -> cell. The id alone does not tell: a new army takes over that of a fallen one.
var lull := LONG_AGO
var seen := {}
## Rounds without a fight except for those in which the groups wait, and whether there has been a fight in this round.
var calm := 0
var has_fought := false
## The same for a round that is taken over from somebody else when it begins here.
var is_fighting := false
## The calm rounds in which no group has got to a square that is new to it, and where they have been since the last enemy
## fell: (id of the leader, column, row).
var idle := 0
var places := {}
## Rounds in which no enemy has fallen, and how many had fallen before them; events count like them.
var standstill := 0
var fallen_foes := 0
## Those of them in which enemies were near: on a march none can fall.
var in_vain := 0
## The enemies seen so far: id -> [round, cell, name].
var sightings := {}
## The LE of the own leaders when the player looked last, by id.
var lives := {}
## How many rounds in a row have begun with an enemy leader wounded and in sight, by his id.
var wounded := {}
## How they form up for enemies who have not come yet (Huddle.gd).
var formation := {}


## What is remembered after a round; recall() gives it back to another one.
func memory() -> Dictionary:
	var out := {}
	for name: String in FRESH:
		out[name] = _copy(get(name))
	return out


## Takes over what somebody else remembers; what he does not mention is as it is at the beginning.
func recall(memory_of_another: Dictionary) -> void:
	for name: String in FRESH:
		set(name, _copy(memory_of_another.get(name, FRESH[name])))


static func _copy(value: Variant) -> Variant:
	return (value as Dictionary).duplicate() if value is Dictionary else value


## A round begins: how long the groups wait for the enemies (Temper.wait), how many enemies have fallen so far, the leaders
## who go somewhere, and whether enemies are near one of the own leaders.
func begin_round(number: int, wait: float, fallen: int, leaders: Array, are_foes_near: bool) -> void:
	var is_calm := not has_fought or standstill >= IN_VAIN
	lull = lull + 1 if is_calm else 0
	calm = calm + int(lull >= wait) if is_calm and number > 1 else 0
	has_fought = is_fighting
	is_fighting = false
	standstill = 0 if fallen > fallen_foes or number <= 1 else standstill + 1
	fallen_foes = fallen
	_look_for_progress(leaders)
	in_vain = 0 if standstill == 0 else in_vain + int(are_foes_near or idle > 0)


## The enemy leaders who are wounded and in sight when a round begins.
func note_the_wounded(ids: Array) -> void:
	var before := wounded
	wounded = {}
	for id: int in ids:
		wounded[id] = int(before.get(id, 0)) + 1


## Whether a group has got on since the last round: going back and forth is none.
func _look_for_progress(leaders: Array) -> void:
	if standstill == 0:
		places.clear()
	var known := places.size()
	for lead: Dictionary in leaders:
		places[Vector3i(int(lead["id"]), int(lead["x"]) / SQUARE, int(lead["y"]) / SQUARE)] = true
	idle = 0 if places.size() > known or calm == 0 else idle + 1
