## When the groups let strong enemies come (Scout.is_waiting), the leaders stand close together and the men who hold longest
## close the ring round them (Ring.gd): when they do so, and who goes to his place next. Before a place that brings new
## enemies they do so some steps away from it, and one man alone steps on it (Temper.brace). Or only the weakest leaders go
## where nobody can get at them, and some men close the place (Haven.gd).
extends RefCounted

const Comers := preload("res://src/play/Comers.gd")
const Garrison := preload("res://src/play/Garrison.gd")
const Haven := preload("res://src/play/Haven.gd")
const Ring := preload("res://src/play/Ring.gd")
const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")
const Ways := preload("res://src/play/Ways.gd")
const Worth := preload("res://src/play/Worth.gd")

const NOWHERE := Vector2i(-1, -1)
## Whoever has no place keeps so near to the others.
const COMPANY := 5
## So many rounds they try to get into their places when nobody gets any nearer.
const PATIENCE := 2
## Nobody closes the ring for so few enemies: they are fought like all others.
const FEW := 2
## Whoever hides does not wait any longer than so many rounds for enemies who are near and do not fall.
const SIEGE := 15
## He needs his men round him when an enemy can be there in so many rounds.
const ROUNDS_TO_CLOSE := 2
## Everybody looks after himself when a leader would be as open as that: so much of his life the first blows would take.
const MOST_PERIL := 0.99

var _temper: Temper
var _scout: Scout
var _worth: Worth
## Where everybody stands, by id; and the same the other way round, by cell index.
var _places := {}
var _taken := {}
var _is_known := false
## Where they could stand, while that is being thought about.
var _ring: Ring
var _middle := NOWHERE
## Whether they stand there for enemies who have not come yet, and who calls them: until they come all that and the places
## stay as they are (Past.formation).
var _is_bracing := false
var _caller := {}
## Where the weakest leaders hide, null when they do not: while that is being thought about, and when it is known.
var _haven: Haven
## The cells on the ways of those who are not there yet, by index.
var _lanes := {}


func _init(temper: Temper, scout: Scout, worth: Worth) -> void:
	_temper = temper
	_scout = scout
	_worth = worth


func begin_round() -> void:
	_is_known = false
	_is_bracing = false
	_ring = null
	_haven = null
	_lanes = {}
	_places = {}
	_taken.clear()


## What is left to think about before anybody acts, in pieces.
func survey() -> Array:
	if _is_known:
		return []
	if _temper.haven > 0.0:
		return _look_for_a_haven()
	if _temper.huddle <= 0.0:
		return []
	var out: Array = [_choose]
	for i in ceili(float(Ring.CLOSE_LOOKS) / Ring.LOOKS_AT_ONCE):
		out.append(func() -> void: if _ring != null: _ring.look_closer())
	return out + [_take_the_best]


func is_on() -> bool:
	return not _places.is_empty()


## Whether all have something to do with it, not only those who hide and who close the place.
func is_for_all() -> bool:
	return is_on() and _haven == null



## The cells nobody else may stop on, by index: where somebody hides, where the place is closed, and the ways there.
func reserved() -> Dictionary:
	return _taken.merged(_lanes) if _haven != null else {}


func has_place(f: Dictionary) -> bool:
	return _places.has(int(f["id"]))


func is_in_place(f: Dictionary) -> bool:
	return _places.get(int(f["id"]), NOWHERE) == Scout.cell_of(f)


## Where somebody with a place can fight from: only there.
func cells_for(f: Dictionary) -> Dictionary:
	var idx := _idx(_places[int(f["id"])])
	return {idx: true} if _scout.range_of(f).has(idx) else {}


## Whether somebody has nothing to do but to stay where he is.
func stays(f: Dictionary) -> bool:
	return _is_bracing or is_in_place(f) or _haven != null and has_place(f)


## The next step into the ring: as [figure, cell], [] when everybody is there or cannot get any nearer.
func next(ready: Array) -> Array:
	var outside := ready.filter(func(f: Dictionary) -> bool: return not is_in_place(f) and f != _caller)
	if _haven != null:
		return _step_into_the_haven(outside)
	if not _is_bracing:
		return _step_into_the_ring(outside)
	var leaders := outside.filter(Scout.is_leader)
	var step := _step_into_the_ring(leaders)
	if step.is_empty():
		step = _step_into_the_ring(outside.filter(_is_in_the_way))
	if step.is_empty():
		leaders.any(_change_places)
		step = _step_into_the_ring(outside)
	return step if not step.is_empty() else _step_of_the_rest(outside)


## Those who hide go first; the men come near and close the place when all are inside.
func _step_into_the_haven(outside: Array) -> Array:
	var step := _step_into_the_ring(outside.filter(func(f: Dictionary) -> bool: return _haven.hidden.has(f)))
	if not step.is_empty():
		return step
	if _haven.hidden.all(is_in_place):
		return _step_into_the_ring(outside)
	for f: Dictionary in outside:
		if has_place(f) and not _haven.hidden.has(f) or _is_in_the_way(f):
			var to := _nearest_cell(f, _places.get(int(f["id"]), Scout.cell_of(f)), _is_in_the_way(f))
			if to != Scout.cell_of(f):
				return [f, to]
	return []


## Whether somebody stands on a place that is meant for another one, or on the way there without having a place himself.
func _is_in_the_way(f: Dictionary) -> bool:
	return not Scout.is_leader(f) and (_taken.has(Scout.idx_of(f)) and not is_in_place(f) or _lanes.has(Scout.idx_of(f)) and not has_place(f))


func _step_into_the_ring(outside: Array) -> Array:
	for f: Dictionary in outside:
		if has_place(f) and _is_free(_places[int(f["id"])]) and _is_in_range(f, _places[int(f["id"])]):
			return [f, _places[int(f["id"])]]
	for f: Dictionary in outside:
		if not _is_in_the_way(f) and not has_place(f):
			continue
		var to := _nearest_cell(f, _places.get(int(f["id"]), Scout.cell_of(f)), _is_in_the_way(f))
		if to != Scout.cell_of(f):
			return [f, to]
	return []


## When the others shut a leader out of the ring, one of them moves on to the place meant for him and leaves him his own, if
## the leader stands next to it.
func _change_places(lead: Dictionary) -> bool:
	var id := int(lead["id"])
	for other: Dictionary in _scout.own():
		if not Scout.is_leader(other) or not is_in_place(other) or _far(_places[id], Scout.cell_of(other)) > 1 or _far(Scout.cell_of(lead), Scout.cell_of(other)) > 2:
			continue
		_places[int(other["id"])] = _places[id]
		_places[id] = Scout.cell_of(other)
		return true
	return false


## Those without a place come near, and when all have got as far as they can and are well one goes and calls the enemies.
func _step_of_the_rest(outside: Array) -> Array:
	for f: Dictionary in outside:
		if _far(Scout.cell_of(f), _middle) > COMPANY:
			var to := _nearest_cell(f, _middle, false)
			if to != Scout.cell_of(f):
				return [f, to]
	var formation := _scout.past.formation
	if not formation.get("is_called", true):
		formation["is_called"] = (_left() == 0 or _scout.st.round_num - formation["since"] >= PATIENCE) \
			and _scout.own().all(func(f: Dictionary) -> bool: return int(f["le"]) >= 9)
	if not formation.get("is_called", false) or not _scout.is_ready(_caller):
		return []
	var way := _scout.way_to(_scout.goal["cells"], _caller)
	var best := Scout.idx_of(_caller)
	for idx: int in _scout.range_of(_caller):
		if way[idx] < way[best] and _is_free(DogState.idx_to_xy(idx)):
			best = idx
	if best == Scout.idx_of(_caller):
		_scout.past.formation = {}
		return []
	return [_caller, DogState.idx_to_xy(best)]


## How many steps all together are still away from their places.
func _left() -> int:
	return _places.keys().reduce(func(sum: int, id: int) -> int: return sum + _far(Scout.cell_of(_scout.st.get_entity(id)), _places[id]), 0)


## The free cell nearest to a place; only leaders stop on one that is meant for somebody else. His own when none is nearer and
## he stands in nobody's way.
func _nearest_cell(f: Dictionary, place: Vector2i, has_to_go: bool) -> Vector2i:
	var best := Scout.cell_of(f)
	var way := _scout.way_to([place], f) if _haven == null else _haven.way_round(place, f, _taken_for_good())
	var least := INF if has_to_go else float(way[Scout.idx_of(f)])
	for idx: int in _scout.range_of(f):
		var cell := DogState.idx_to_xy(idx)
		if (Scout.is_leader(f) or not _taken.has(idx) and (has_place(f) or not _lanes.has(idx))) and _is_free(cell) and way[idx] < least:
			least = way[idx]
			best = cell
	return best


## The cells of those who are in their places.
func _taken_for_good() -> Array:
	return _places.keys().map(_scout.st.get_entity).filter(is_in_place).map(Scout.cell_of)


## Whoever hides stays in the place he has chosen once, unless enemies are there before him or do not find the way to it.
## When there is time to go out only those stay there who bear nothing at all; if no enemy falls then either, all but those
## whose death is the defeat go.
func _look_for_a_haven() -> Array:
	_is_known = true
	var leaders := Haven.weakest(_scout, int(_temper.haven))
	if leaders.is_empty():
		_scout.past.formation = {}
		return []
	var comers := Comers.new(_scout, leaders[0])
	var haven := Haven.new(_scout, leaders, comers)
	var known: Array = _scout.past.formation.get("haven", [])
	if not haven.keeps(known):
		known = []
	if comers.are_none() or not known.is_empty() and (comers.beset(known[0]) or comers.stuck_before(known[0]) == 0):
		haven.cells = known
		return _hide(haven, comers)
	return haven.search(known) + _hide(haven, comers)


## When nobody comes any more, or only a few are left, or enemies are near for so long and none falls, the others go to them;
## until new ones come.
func _is_time_to_go_out(comers: Comers, haven: Array) -> bool:
	return comers.count() <= FEW or _scout.past.in_vain >= SIEGE \
		or not comers.have_approached(haven[0]) and (_scout.past.formation.get("is_out", false) or not _scout.is_anybody_coming())


## What has to be thought about when the place is known, in pieces.
func _hide(haven: Haven, comers: Comers) -> Array:
	var garrison := Garrison.new(_scout, haven)
	return [_begin_to_hide.bind(haven, comers)] + garrison.settle(_who_closes_it.bind(haven, comers)) + [_take_the_haven.bind(haven, garrison)]


func _begin_to_hide(haven: Haven, comers: Comers) -> void:
	if haven.cells.is_empty():
		haven.hidden = []
		return
	var is_out := _is_time_to_go_out(comers, haven.cells)
	_scout.past.formation = {"haven": haven.cells, "is_out": is_out}
	if is_out:
		haven.let_the_strong_go(_scout.past.standstill >= Scout.Past.IN_VAIN)


## Whoever may close the place: when the strong go out only the men of those who stay, and nobody when no enemy is near.
func _who_closes_it(haven: Haven, comers: Comers) -> Array:
	var is_out: bool = _scout.past.formation.get("is_out", false)
	if is_out and not comers.can_reach(haven.cells[0], ROUNDS_TO_CLOSE):
		return []
	return _scout.own().filter(func(f: Dictionary) -> bool:
		return _scout.is_ready(f) and (not Scout.is_leader(f) or not haven.hidden.has(f) and not _scout.is_precious(f)) \
			and (not is_out or haven.hidden.has(_scout.st.get_owner_leader(f))))


func _take_the_haven(haven: Haven, garrison: Garrison) -> void:
	if haven.hidden.is_empty():
		return
	_haven = haven
	_places = garrison.places
	_middle = haven.cells[0]
	_lanes = garrison.lanes
	_take_places()


func _choose() -> void:
	_is_known = true
	_is_bracing = not _scout.is_waiting() and _is_before_the_storm()
	if not _is_bracing:
		_scout.past.formation = {}
	elif _stands_as_before():
		return
	if _is_bracing or _scout.is_waiting():
		_look_for_a_place()


func _look_for_a_place() -> void:
	var leaders := _scout.own().filter(func(f: Dictionary) -> bool: return Scout.is_leader(f) and _scout.is_ready(f))
	var men := _scout.own().filter(func(f: Dictionary) -> bool: return not Scout.is_leader(f))
	if leaders.size() < 2:
		return
	var ring := Ring.new(_scout, _worth, leaders)
	if _is_bracing:
		ring.expect_the_worst(men)
	men = men.filter(_scout.is_ready)
	_caller = _best_caller(ring, men) if _is_bracing else {}
	if ring.count() <= FEW or not ring.is_needed() or _is_bracing and _caller.is_empty():
		return
	_middle = _middle_of(leaders)
	ring.look_round(_middle, _is_bracing, men.filter(func(f: Dictionary) -> bool: return f != _caller))
	_ring = ring


func _take_the_best() -> void:
	if _ring == null or _ring.best["peril"] >= MOST_PERIL and not _is_bracing:
		return
	_places = _ring.best["places"]
	if _is_bracing and is_on():
		_scout.past.formation = {"line": _scout.goal["cells"], "places": _places, "middle": _middle, "caller": int(_caller["id"]), "is_called": false, "left": _left(), "since": _scout.st.round_num}
	_take_places()


## Whether they go on where they have begun to form up for the same enemies.
func _stands_as_before() -> bool:
	var formation := _scout.past.formation
	if formation.get("line", []) != _scout.goal["cells"] \
			or not (formation["places"].keys() + [formation["caller"]]).all(_is_there):
		return false
	_places = formation["places"]
	_middle = formation["middle"]
	_caller = _scout.st.get_entity(formation["caller"])
	_change_men()
	if _left() < formation["left"]:
		formation.merge({"left": _left(), "since": _scout.st.round_num}, true)
	_take_places()
	return true


## The men who are still on their way share out the cells that are still empty anew: whoever is nearest takes one.
func _change_men() -> void:
	var late := _places.keys().filter(func(id: int) -> bool:
		var f := _scout.st.get_entity(id)
		return not Scout.is_leader(f) and not is_in_place(f))
	var cells := late.map(func(id: int) -> Vector2i: return _places[id])
	for id: int in late:
		_places.erase(id)
	var men := _scout.own().filter(func(f: Dictionary) -> bool:
		return not Scout.is_leader(f) and _scout.is_ready(f) and f != _caller and not has_place(f))
	for cell: Vector2i in cells:
		if men.is_empty():
			return
		var man: Dictionary = men.reduce(func(a: Dictionary, b: Dictionary) -> Dictionary:
			return b if _far(Scout.cell_of(b), cell) < _far(Scout.cell_of(a), cell) else a)
		men.erase(man)
		_places[int(man["id"])] = cell


func _is_there(id: int) -> bool:
	return _scout.st.entities.has(id) and Scout.is_there(_scout.st.get_entity(id))


func _take_places() -> void:
	for id: int in _places:
		_taken[_idx(_places[id])] = true


## Whether the next place to go to brings new enemies, and nobody has waited there for too long.
func _is_before_the_storm() -> bool:
	return _temper.brace > 0.0 and _scout.past.standstill < Scout.Past.IN_VAIN and _scout.goal.has("who") \
		and _scout.goals.brings_armies(_scout.goal["cells"])


## Between the leaders; before the storm so many steps before the place that brings it, if they are not nearer.
func _middle_of(leaders: Array) -> Vector2i:
	var sum := Vector2i.ZERO
	for lead: Dictionary in leaders:
		sum += Scout.cell_of(lead)
	var middle := sum / leaders.size()
	if not _is_bracing:
		return middle
	var first: Dictionary = leaders.reduce(func(a: Dictionary, b: Dictionary) -> Dictionary:
		return b if _far(Scout.cell_of(b), middle) < _far(Scout.cell_of(a), middle) else a)
	var way := _scout.way_to(_scout.goal["cells"], first)
	var path := Ways.path(way, Scout.idx_of(first))
	for idx: int in path:
		if way[idx] <= _temper.brace * 256.0:
			return DogState.idx_to_xy(idx)
	return middle


## The man who holds longest, and of those the one who has the shortest way.
func _best_caller(ring: Ring, men: Array) -> Dictionary:
	var best := {}
	var most := -INF
	for man: Dictionary in men:
		var worth := ring.hold_of(man) - Ring.STEP * _scout.way_to(_scout.goal["cells"], man)[Scout.idx_of(man)] / 256.0
		if worth > most:
			most = worth
			best = man
	return best


func _is_free(cell: Vector2i) -> bool:
	return _scout.st.get_occ(cell.x, cell.y) == 0


func _is_in_range(f: Dictionary, cell: Vector2i) -> bool:
	return _scout.range_of(f).has(_idx(cell))


static func _far(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


static func _idx(cell: Vector2i) -> int:
	return DogState.cell_idx(cell.x, cell.y)
