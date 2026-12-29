## The enemy leaders who can get to the player's groups, and how they come: each round to the cell in reach that is nearest to
## their goal as the crow flies. So some get stuck behind rocks or water.
extends RefCounted

const Scout := preload("res://src/play/Scout.gd")
const Ways := preload("res://src/play/Ways.gd")

## So near somebody is there; after so many rounds he is stuck.
const THERE := 3
const ROUNDS := 50
## By so many cells somebody comes nearer who does not only move about where he is.
const NEARER := 4.0
## Whoever is so near leaves no time to go anywhere else.
const BESET := 10.0

var _scout: Scout
var _leaders: Array = []


func _init(scout: Scout, to: Dictionary) -> void:
	_scout = scout
	var way := scout.way_to([Scout.cell_of(to)], to)
	_leaders = scout.foes.filter(func(foe: Dictionary) -> bool: return Scout.is_leader(foe) and way[Scout.idx_of(foe)] < Ways.FAR)


func are_none() -> bool:
	return _leaders.is_empty()


## How many figures they still lead, they themselves included.
func count() -> int:
	return _scout.foes.filter(func(foe: Dictionary) -> bool: return _leaders.has(_scout.st.get_owner_leader(foe)) and _scout.is_led(foe)).size()


## How many of them do not find the way to a cell; if all of them went `bw` steps in a round, when that is given.
func stuck_before(cell: Vector2i, bw := 0) -> int:
	return _leaders.filter(func(foe: Dictionary) -> bool:
		return not _gets_there(foe, bw if bw > 0 else int(_scout.eng.rules.get_entity_bw(foe)), cell)).size()


func _gets_there(foe: Dictionary, bw: int, to: Vector2i) -> bool:
	var type: int = _scout.eng.rules.get_entity_move_type(foe)
	var at := Scout.cell_of(foe)
	for i in ROUNDS:
		var next := at
		for idx: int in Ways.reach(_scout.eng, DogState.cell_idx(at.x, at.y), type, bw):
			var cell := DogState.idx_to_xy(idx)
			if (cell - to).length_squared() < (next - to).length_squared():
				next = cell
		if (next - to).length_squared() <= THERE * THERE:
			return true
		if next == at:
			return false
		at = next
	return false


## Whether one of them has got clearly nearer to a cell than he was when he was seen first.
func have_approached(cell: Vector2i) -> bool:
	return _leaders.any(func(foe: Dictionary) -> bool:
		var first: Vector2i = _scout.past.seen.get([int(foe["id"]), foe["name"]], Scout.cell_of(foe))
		return (Scout.cell_of(foe) - cell).length() <= (first - cell).length() - NEARER)


## Whether an enemy who has a leader can be at a cell after so many rounds.
func can_reach(cell: Vector2i, rounds: int) -> bool:
	return _scout.foes.filter(_scout.is_led).any(func(foe: Dictionary) -> bool:
		var step := (Scout.cell_of(foe) - cell).abs()
		return step.x + step.y <= rounds * int(_scout.eng.rules.get_entity_bw(foe)) + 1)


## Whether an enemy is so near to a cell that nobody there can go anywhere else.
func beset(cell: Vector2i) -> bool:
	return _scout.foes.any(func(foe: Dictionary) -> bool: return (Scout.cell_of(foe) - cell).length() < BESET)
