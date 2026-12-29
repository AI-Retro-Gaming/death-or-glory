## The groups of the player: how strong each of them is, and which one goes first.
extends RefCounted

const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")

## The strong groups are needed where the way opens: for every man he leads and for every point of attack and defence of the
## best of them somebody counts as so many steps farther away from an errand.
const STEPS_FOR_A_MAN := 8
const STEPS_FOR_A_POINT := 4

var _temper: Temper
var _scout: Scout


func _init(temper: Temper, scout: Scout) -> void:
	_temper = temper
	_scout = scout


## How strong the group of a leader is, in steps: so many it counts as farther away from an errand.
func strength(lead: Dictionary) -> int:
	var group: Array = [lead] + _scout.men_of(lead)
	var powers := group.map(func(f: Dictionary) -> Vector2i: return _scout.power(f, Scout.cell_of(f)))
	return STEPS_FOR_A_MAN * (group.size() - 1) + STEPS_FOR_A_POINT * powers.map(func(p: Vector2i) -> int: return p.x + p.y).max()


## The leader of the strongest group.
func strongest() -> Dictionary:
	return _scout.own().filter(Scout.is_leader).reduce(func(a: Dictionary, b: Dictionary) -> Dictionary:
		return b if strength(b) > strength(a) else a)


## Whether the group of a leader stays where it is (Temper.stay).
func stays(lead: Dictionary) -> bool:
	if _temper.stay <= 0.0 or not _scout.goal.has("who") or _scout.is_wanted_there(lead):
		return false
	return _scout.is_precious(lead) or _temper.stay > 1.0 and int(lead["id"]) != int(_escort()["id"])


## The leader of the best men, however many of them are left, among those the goal does not need.
func _escort() -> Dictionary:
	var others := _scout.own().filter(func(f: Dictionary) -> bool: return Scout.is_leader(f) and not _scout.is_wanted_there(f))
	return others.reduce(func(a: Dictionary, b: Dictionary) -> Dictionary: return b if _class_of(b) > _class_of(a) else a)


func _class_of(lead: Dictionary) -> int:
	return int(lead["squad"]["ap"]) + int(lead["squad"]["vp"]) + int(lead["a_plus"]) + int(lead["v_plus"])


## The strongest group that goes ahead of the leaders whose death is the defeat (Temper.vanguard): its leader, or {}.
func vanguard() -> Dictionary:
	if _temper.vanguard == 0.0:
		return {}
	return _scout.guides().reduce(func(a: Dictionary, b: Dictionary) -> Dictionary:
		return b if a.is_empty() or strength(b) > strength(a) else a, {})


## Whether nobody in a group is badly hurt.
func is_well(lead: Dictionary) -> bool:
	return ([lead] + _scout.men_of(lead)).all(func(f: Dictionary) -> bool: return int(f["le"]) >= 9)


## Where the groups wait for the enemies: where somebody hides (Haven.gd), otherwise at the leader who stands nearest to the
## middle of all.
func middle() -> Vector2i:
	var haven: Array = _scout.past.formation.get("haven", [])
	if not haven.is_empty():
		return haven[0]
	var cells: Array = _scout.own().filter(Scout.is_leader).map(Scout.cell_of)
	var sum: Vector2i = cells.reduce(func(a: Vector2i, b: Vector2i) -> Vector2i: return a + b, Vector2i.ZERO)
	var middle := Vector2(sum) / maxi(1, cells.size())
	var nearest := func(a: Vector2i, b: Vector2i) -> Vector2i:
		return b if middle.distance_squared_to(b) < middle.distance_squared_to(a) else a
	return cells.reduce(nearest)
