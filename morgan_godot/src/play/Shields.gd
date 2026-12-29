## How the men protect their leaders: whom somebody shields, on which cells, and what that is worth. A leader needs it who
## cannot go anywhere where he is safe, and one whose way leads past enemies: then the men go ahead and stand round the cell
## he is going to stop on. Every side of him counts that no enemy can strike him from.
extends RefCounted

const Plan := preload("res://src/play/Plan.gd")
const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")
const Worth := preload("res://src/play/Worth.gd")

## So much surer somebody has to hold his place for another one to leave it to him.
const MUCH_SURER := 0.4

var _temper: Temper
var _scout: Scout
var _worth: Worth
var _plan: Plan
## What a closed side is worth to the leaders, by id, and the cells they are going to stand on.
var _covers := {}
var _stands := {}


func _init(temper: Temper, scout: Scout, worth: Worth, plan: Plan) -> void:
	_temper = temper
	_scout = scout
	_worth = worth
	_plan = plan


## The battle has changed.
func forget() -> void:
	_covers.clear()
	_stands.clear()


## The leaders a man protects: his own and those whose death is the defeat, as long as they need it.
func wards_of(man: Dictionary) -> Array:
	if _temper.cover == 0.0:
		return []
	return _scout.own().filter(func(lead: Dictionary) -> bool:
		return Scout.is_leader(lead) and (int(lead["id"]) == int(man["owner_id"]) or _scout.is_precious(lead)) and side_of(lead) > 0.0)


## What it is worth to a leader when somebody closes one of the sides of his cell: all of them together are worth what would
## threaten him there without his men.
func side_of(lead: Dictionary) -> float:
	var id := int(lead["id"])
	if not _covers.has(id):
		var at := stand_of(lead)
		_covers[id] = 0.0 if at == Scout.cell_of(lead) and _can_escape(lead) else _temper.cover * _worth.threat(lead, at, {}) / maxi(1, _scout.sides(at).size())
	return _covers[id]


## The cell a leader is going to stand on at the end of the round: the one nearer to his goal, or his own, that is worth
## most when his men stand round it.
func stand_of(lead: Dictionary) -> Vector2i:
	var id := int(lead["id"])
	if not _stands.has(id):
		_stands[id] = _find_stand(lead) if _scout.is_ready(lead) else Scout.cell_of(lead)
	return _stands[id]


func _find_stand(lead: Dictionary) -> Vector2i:
	var here := Scout.cell_of(lead)
	var way := _plan.way_of(lead)
	var from := Scout.idx_of(lead)
	var best := here
	var most := 0.0 if _can_escape(lead) else -_worth.threat(lead, here, _ring(lead, here))
	var nearer := _scout.range_of(lead).keys().filter(func(idx: int) -> bool: return way[idx] < way[from] and _can_be_free(lead, idx))
	nearer.sort_custom(func(a: int, b: int) -> bool: return way[a] < way[b])
	for idx: int in nearer:
		var at := DogState.idx_to_xy(idx)
		var score := _temper.step_leader * (way[from] - way[idx]) / 256.0
		if score <= most:
			break
		score -= _worth.doom(lead, idx) + _worth.threat(lead, at, _ring(lead, at))
		if score > most:
			most = score
			best = at
	return best


## Whether nobody stands on a cell, or one of a leader's men who still can step aside.
func _can_be_free(lead: Dictionary, idx: int) -> bool:
	var there := _scout.st.get_entity(int(_scout.st.occ_grid[idx]))
	return there.is_empty() or _scout.men_of(lead).has(there) and _scout.is_ready(there)


## Who can stand round a leader on a cell: friends who stand there, and those of his men who can get there, on every side the
## one who holds longest.
func _ring(lead: Dictionary, at: Vector2i) -> Dictionary:
	var out := _scout.friends_beside(lead, at)
	var men := _scout.men_of(lead).filter(func(man: Dictionary) -> bool: return _scout.is_ready(man) and not out.values().has(man))
	for cell: Vector2i in _scout.sides(at):
		var idx := DogState.cell_idx(cell.x, cell.y)
		if int(_scout.st.occ_grid[idx]) != 0:
			continue
		var near := men.filter(func(man: Dictionary) -> bool: return _scout.range_of(man).has(idx))
		if not near.is_empty():
			out[cell] = near.reduce(func(a: Dictionary, b: Dictionary) -> Dictionary: return b if _worth.dangers.hold(b, cell) > _worth.dangers.hold(a, cell) else a)
			men.erase(out[cell])
	return out


## Whether a leader can still go to a cell where nobody can do anything to him.
func _can_escape(lead: Dictionary) -> bool:
	return _scout.is_ready(lead) and _scout.range_of(lead).keys().any(func(idx: int) -> bool:
		return int(_scout.st.occ_grid[idx]) == 0 and _scout.is_safe(lead, idx))


## What it is worth to so many leaders that a man stands on a cell; none of them wants him on his own.
func guard(man: Dictionary, at: Vector2i, wards: Array) -> float:
	var sum := 0.0
	for lead: Dictionary in wards:
		var stand := stand_of(lead)
		if at == stand:
			sum -= 4.0 * side_of(lead)
		elif absi(at.x - stand.x) + absi(at.y - stand.y) == 1:
			sum += side_of(lead) * _worth.dangers.hold(man, at)
	return sum


## What those a man protects lose when he strikes from a cell: nothing as long as enough of his comrades can take his place.
func gap(man: Dictionary, from: Vector2i) -> float:
	var worst := 0.0
	for lead: Dictionary in wards_of(man):
		var beside := _scout.sides(stand_of(lead))
		var others := _scout.men_of(_scout.st.get_owner_leader(man)).filter(func(other: Dictionary) -> bool:
			return other != man and (_scout.is_ready(other) or beside.has(Scout.cell_of(other))))
		if others.size() < beside.size():
			worst = maxf(worst, guard(man, Scout.cell_of(man), [lead]) - guard(man, from, [lead]))
	return worst


## How surely a man would hold the best place he can take beside somebody he protects, 0 when there is none.
func use_of(man: Dictionary) -> float:
	var best := 0.0
	for lead: Dictionary in wards_of(man):
		for cell: Vector2i in _scout.sides(stand_of(lead)):
			var idx := DogState.cell_idx(cell.x, cell.y)
			if int(_scout.st.occ_grid[idx]) in [0, int(man["id"])] and _scout.range_of(man).has(idx):
				best = maxf(best, _worth.dangers.hold(man, cell))
	return best


## Whether a man stands beside somebody he protects where another one, who protects nobody yet, would hold much surer.
func is_relief_near(man: Dictionary) -> bool:
	var at := Scout.cell_of(man)
	if guard(man, at, wards_of(man)) == 0.0:
		return false
	var least := _worth.dangers.hold(man, at) + MUCH_SURER
	return least <= 1.0 and _scout.own().any(func(other: Dictionary) -> bool:
		return not Scout.is_leader(other) and _scout.is_ready(other) and _worth.dangers.hold(other, at) >= least \
			and _scout.range_of(other).has(Scout.idx_of(man)) and guard(other, Scout.cell_of(other), wards_of(other)) == 0.0)
