## The errands (a lever, a gate) that open the way to the goal of the mission: whether one is needed, who runs it, who has
## to be there before it is done, and whether the goal can be reached at all.
extends RefCounted

const Groups := preload("res://src/play/Groups.gd")
const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")
const Ways := preload("res://src/play/Ways.gd")

## So near a place that brings new enemies all have to be before somebody steps on it.
const MUSTER := 18.0
## Rounds without a fight after which nobody waits for the others any more: before a closed gate, and before a place that
## brings new enemies.
const AT_THE_GATE := 10
const PATIENCE := 30

var _temper: Temper
var _scout: Scout
var _groups: Groups
## What opens ways (Goals.detours); null until somebody asks.
var _known: Variant = null
## Cells of errands nobody may do yet: cell index -> true; null until somebody asks.
var _barred: Variant = null


func _init(temper: Temper, scout: Scout, groups: Groups) -> void:
	_temper = temper
	_scout = scout
	_groups = groups


## The battle has changed.
func forget() -> void:
	_known = null
	_barred = null


## All of them, as from Goals.detours().
func all() -> Array:
	if _known == null:
		_known = _scout.goals.detours()
	return _known


## Whether somebody who has to reach a place finds no way to it.
func is_closed() -> bool:
	return _scout.goal.has("who") and (_scout.goal["who"] as Array).any(func(id: int) -> bool:
		return not _finds_way(_scout.goal["cells"], id))


## Whether nobody finds a way to any of the enemies who have to fall, even with some closed cells opened.
func _is_cut_off(opened := {}) -> bool:
	var there: Array = _scout.goal.get("foes", []).map(_scout.st.get_entity).filter(Scout.is_there).map(Scout.cell_of)
	return not there.is_empty() and not _scout.own().any(func(f: Dictionary) -> bool:
		return _scout.way_to(there, f, opened)[Scout.idx_of(f)] < Ways.FAR)


## Whether those who have to reach a place, or an enemy, find no way to it, and nothing they could do opens one.
func is_trapped() -> bool:
	return (is_closed() or _is_cut_off()) and not all().any(func(errand: Dictionary) -> bool:
		return not (errand["opens"] as Dictionary).is_empty() and (errand["who"] as Array).any(func(id: int) -> bool:
			return _finds_way(errand["cells"], id)) and not _is_cut_off(errand["opens"]))


## Whether one of those who have to reach a place can be there in so many rounds, if nobody stops him.
func is_close(rounds: int) -> bool:
	return (_scout.goal.get("who", []) as Array).any(func(id: int) -> bool:
		var f := _scout.st.get_entity(id)
		return _scout.way_to(_scout.goal["cells"], f)[Scout.idx_of(f)] <= rounds * 256 * _scout.eng.rules.get_entity_bw(f))


## Whether nobody can reach the place in the rounds that are left.
func is_too_late() -> bool:
	if not _scout.goal.has("who"):
		return false
	var last := _scout.eng.levels.last_round()
	return last > 0 and not is_close(last + 1 - _scout.st.round_num) \
		or not (_scout.goal["who"] as Array).any(func(id: int) -> bool: return _scout.is_in_time(_scout.st.get_entity(id), _scout.goal["cells"]))


func _finds_way(cells: Array, id: int) -> bool:
	var f := _scout.st.get_entity(id)
	return _scout.way_to(cells, f)[Scout.idx_of(f)] < Ways.FAR


## Whether nothing but an errand is left between those who have a goal and the goal.
func opens_the_way(errand: Dictionary) -> bool:
	return not (errand.get("opens", {}) as Dictionary).is_empty() and is_closed() \
		and (_scout.goal["who"] as Array).all(func(id: int) -> bool:
			var f := _scout.st.get_entity(id)
			return way_after(errand, f)[Scout.idx_of(f)] < Ways.FAR)


## The way of a figure to the goal as it will be when an errand is done.
func way_after(errand: Dictionary, f: Dictionary) -> PackedInt32Array:
	return _scout.way_to(_scout.goal["cells"], f, errand["opens"])


## Whether the leaders go separate ways: one runs an errand, the others go to where it opens the way to the goal.
func parts(errand: Dictionary) -> bool:
	return _scout.past.calm >= _temper.part and opens_the_way(errand)


## Who runs an errand: the nearest who is not needed at the goal itself, better somebody with a weak group.
func runner(errand: Dictionary) -> int:
	var best := -1
	var least := INF
	for id: int in errand["who"]:
		var f := _scout.st.get_entity(id)
		var far := float(_scout.way_to(errand["cells"], f)[Scout.idx_of(f)]) + 256 * _groups.strength(f)
		if (_scout.goal["who"] as Array).has(id):
			far += Ways.FAR
		if far < least:
			least = far
			best = id
	return best


## Whether a cell belongs to an errand that has to wait until everybody stands where it opens the way.
func is_barred(idx: int) -> bool:
	if _barred == null:
		_barred = {}
		for errand: Dictionary in all() if _scout.goal.has("who") else []:
			if opens_the_way(errand) and not is_everybody_at_the_gate(errand):
				for cell: Vector2i in errand["cells"]:
					_barred[DogState.cell_idx(cell.x, cell.y)] = true
	return _barred.has(idx)


## Whether all who go on once a way is open stand before it and are well: who knows what comes then. In the long run
## nobody waits for them.
func is_everybody_at_the_gate(errand: Dictionary) -> bool:
	var who := runner(errand)
	return _scout.past.calm > AT_THE_GATE or _scout.own().filter(Scout.is_leader).all(func(f: Dictionary) -> bool:
		var ahead := Ways.path(way_after(errand, f), Scout.idx_of(f)).slice(0, 8)
		return int(f["id"]) == who or _groups.stays(f) or _groups.is_well(f) and Array(ahead).any(func(idx: int) -> bool: return errand["opens"].has(idx)))


## Whether new enemies come at a place and not everybody is near it and well. In the long run nobody waits for that.
func is_too_early(task: Dictionary, way: PackedInt32Array) -> bool:
	return _temper.together > 0.0 and _scout.past.calm <= PATIENCE and _scout.goals.brings_armies(task["cells"]) \
		and _scout.own().any(func(f: Dictionary) -> bool: return not _groups.stays(_scout.st.get_owner_leader(f)) \
			and (int(f["le"]) < 9 or way[Scout.idx_of(f)] >= MUSTER * 256.0))
