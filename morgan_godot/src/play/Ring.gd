## Where the leaders stand close together, with the men who hold longest in a ring round them: finds the place, and who
## stands where.
extends RefCounted

const Scout := preload("res://src/play/Scout.gd")
const Worth := preload("res://src/play/Worth.gd")

const NOWHERE := Vector2i(-1, -1)
## So many cells from the middle the place may be, and so many of the places are looked at closely.
const NEAR := 8
const CLOSE_LOOKS := 12
const LOOKS_AT_ONCE := 3
## Enemies count who can be there in so many rounds.
const ROUNDS_AWAY := 3
## What a cell of the way costs, what a man is worth on the ring for each part of a blow he holds, and what it costs when
## somebody does not get there in this round: a leader so much of what his death counts.
const STEP := 0.3
const HOLD := 10.0
const LATE := 3.0
const LATE_LEADER := 0.15
## So often a man of the ring falls and leaves a leader open.
const LEAK := 0.05
## What a side of the place that has to be closed costs at first glance.
const SIDE := 2.0
## Whoever falls at the first blow still takes it for a leader.
const WEAK_HOLD := 0.25

var _scout: Scout
var _worth: Worth
var _leaders: Array = []
var _men: Array = []
## The places that have not been looked at closely yet, and the best one so far: what it costs, "places": id -> cell, and
## "peril": how much of the life of a leader the first blows would take.
var _waiting: Array = []
var best := {"cost": INF, "places": {}, "peril": 0.0}
## The attack of the strongest enemy who comes, how many come, and how they move.
var _attack := 0
var _count := 0
var _types := {}
## Whether a leader can stand on a cell and whether an enemy can, by index.
var _good := {}
var _open := {}


func _init(scout: Scout, worth: Worth, leaders: Array) -> void:
	_scout = scout
	_worth = worth
	_leaders = leaders
	_look_at_foes()


## How many enemies come.
func count() -> int:
	return _count


## Whether one of the leaders would not outlive two of the hardest blows.
func is_needed() -> bool:
	return _leaders.any(func(lead: Dictionary) -> bool: return 2.0 * _loss(lead, Scout.cell_of(lead)) >= int(lead["le"]))


## How much a man can be relied on where he stands.
func hold_of(man: Dictionary) -> float:
	return HOLD * _hold(man, Scout.cell_of(man))


## Before anybody has come: they may be as strong as the best of the men can bear, strong enough to kill any leader with two
## blows, many, and able to go wherever a man can.
func expect_the_worst(men: Array) -> void:
	for man: Dictionary in men:
		_attack = maxi(_attack, _scout.power(man, Scout.cell_of(man)).y)
	for lead: Dictionary in _leaders:
		_attack = maxi(_attack, _scout.power(lead, Scout.cell_of(lead)).y + ceili(int(lead["le"]) / 2.0))
	_count = maxi(_count, DogData.CARDINAL_DIRS.size())
	_types[0] = true


## Looks round for places near a cell for the leaders and these men, as near to it as can be when `is_there` is set.
func look_round(middle: Vector2i, is_there: bool, men: Array) -> void:
	_leaders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _danger(a, Scout.cell_of(a)) > _danger(b, Scout.cell_of(b)))
	_men = men
	_waiting = _best_at_first_glance(middle, is_there)


## Looks at some of these places closely.
func look_closer() -> void:
	for i in mini(LOOKS_AT_ONCE, _waiting.size()):
		var found := _look_at(_waiting.pop_front())
		if found["cost"] < best["cost"]:
			best = found


func _look_at_foes() -> void:
	for foe: Dictionary in _scout.foes + _lately_seen():
		var last: Array = _scout.past.sightings[int(foe["id"])]
		var steps := (ROUNDS_AWAY + _scout.st.round_num - int(last[0])) * _scout.eng.rules.get_entity_bw(foe)
		if not _scout.is_led(foe) or not _leaders.any(func(lead: Dictionary) -> bool: return _far(last[1], Scout.cell_of(lead)) <= steps):
			continue
		_attack = maxi(_attack, _scout.power_of_foe(foe).x + 1)
		_count += 1
		_types[_scout.eng.rules.get_entity_move_type(foe)] = true


## The enemies who are out of sight now: they may have come nearer since, so they count from where they could be by now.
func _lately_seen() -> Array:
	return _scout.past.sightings.keys().map(_scout.st.get_entity).filter(func(foe: Dictionary) -> bool:
		return not foe.is_empty() and Scout.is_there(foe) and not _scout.foes.has(foe) and foe["name"] == _scout.past.sightings[int(foe["id"])][2])


## What one of the hardest blows takes from somebody on a cell, 0 when nobody comes.
func _loss(f: Dictionary, at: Vector2i) -> float:
	return 0.0 if _count == 0 else maxf(0.5, _attack - _scout.power(f, at).y - _scout.eng.terrain_mod(f, at.x, at.y))


## The places for the leaders with the shortest ways and the fewest sides to close.
func _best_at_first_glance(middle: Vector2i, is_there: bool) -> Array:
	var ways := {}
	var all := []
	for shape: Array in _shapes(_leaders.size()):
		for x in range(middle.x - NEAR, middle.x + NEAR):
			for y in range(middle.y - NEAR, middle.y + NEAR):
				var inner: Array = shape.map(func(cell: Vector2i) -> Vector2i: return cell + Vector2i(x, y))
				if not inner.all(_is_good):
					continue
				var cost := SIDE * _ring(inner).size() + (STEP * inner.size() * _far(inner[0], middle) if is_there else 0.0)
				for cell: Vector2i in inner:
					if not ways.has(cell):
						ways[cell] = _leaders.reduce(func(far: float, lead: Dictionary) -> float: return far + _steps(lead, cell), 0.0) / _leaders.size()
					cost += STEP * ways[cell]
				all.append([cost, inner])
	all.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return all.slice(0, CLOSE_LOOKS).map(func(entry: Array) -> Array: return entry[1])


## The compact blocks of so many cells: two rows as long as they need to be, lying and standing, without a corner when the
## number is odd.
static func _shapes(count: int) -> Array:
	var out := []
	var long := ceili(count / 2.0)
	for gap in [0, 1, 2 * long - 2, 2 * long - 1] if count % 2 == 1 else [-1]:
		var lying := []
		for i in 2 * long:
			if i != gap:
				lying.append(Vector2i(i / 2, i % 2))
		out.append(lying)
		out.append(lying.map(func(cell: Vector2i) -> Vector2i: return Vector2i(cell.y, cell.x)))
	return out


## Who would stand where, and what that costs: the ways, and what is left of the danger to the leaders.
func _look_at(inner: Array) -> Dictionary:
	var places := {}
	var cost := 0.0
	var cells := inner.duplicate()
	for lead: Dictionary in _leaders:
		var at := NOWHERE
		var least := INF
		for cell: Vector2i in cells:
			var price := _price_of_place(lead, cell, inner)
			if price < least:
				least = price
				at = cell
		places[int(lead["id"])] = at
		cells.erase(at)
		cost += _price_of_way(lead, at)
	var holds := _man_the_ring(_ring(inner), _men.duplicate(), places)
	var most := 0.0
	for lead: Dictionary in _leaders:
		var at: Vector2i = places[int(lead["id"])]
		var open: float = _sides(at, inner).reduce(func(sum: float, cell: Vector2i) -> float: return sum + 1.0 - holds.get(cell, 0.0), 0.0)
		var peril := clampf(minf(open, _count) * _loss(lead, at) / int(lead["le"]), 0.0, 1.0)
		most = maxf(most, peril)
		cost += _worth.of(lead) * peril
	return {"cost": cost, "places": places, "peril": most}


## What it costs a leader to stand on a cell inside: the way, and the sides from which he can be struck once the ring breaks.
func _price_of_place(lead: Dictionary, at: Vector2i, inner: Array) -> float:
	return _price_of_way(lead, at) + LEAK * _sides(at, inner).size() * _danger(lead, at)


func _price_of_way(lead: Dictionary, at: Vector2i) -> float:
	return STEP * _steps(lead, at) + (0.0 if _is_in_range(lead, at) else LATE_LEADER * _worth.of(lead))


## How far it is for a leader to a cell, as the ground is.
func _steps(lead: Dictionary, at: Vector2i) -> float:
	return _scout.way_to([Scout.cell_of(lead)], lead)[_idx(at)] / 256.0


## What one of the hardest blows costs a leader on a cell.
func _danger(lead: Dictionary, at: Vector2i) -> float:
	return _worth.of(lead) * minf(1.0, _loss(lead, at) / int(lead["le"]))


## The cells beside a cell inside from which an enemy could strike if nobody stood there.
func _sides(at: Vector2i, inner: Array) -> Array:
	return DogData.CARDINAL_DIRS.map(func(step: Vector2i) -> Vector2i: return at + step).filter(func(cell: Vector2i) -> bool:
		return _is_open(cell) and not inner.has(cell))


## Puts a man on every cell of the ring, the one who holds longest and has the shortest way, and those who are left on the
## cells outside of it; how much of a blow each man of the ring holds, by cell.
func _man_the_ring(ring: Array, men: Array, places: Dictionary) -> Dictionary:
	var holds := {}
	for cell: Vector2i in ring:
		var man := _send_somebody(cell, men, places)
		if not man.is_empty() and _is_in_range(man, cell):
			holds[cell] = _hold(man, cell)
	if not men.is_empty():
		var inside := ring + places.values()
		for cell: Vector2i in _ring(ring).filter(func(cell: Vector2i) -> bool: return not inside.has(cell)):
			_send_somebody(cell, men, places)
	return holds


func _send_somebody(cell: Vector2i, men: Array, places: Dictionary) -> Dictionary:
	var best := {}
	var most := -INF
	for man: Dictionary in men:
		var worth := HOLD * _hold(man, cell) - STEP * _far(Scout.cell_of(man), cell) - (0.0 if _is_in_range(man, cell) else LATE)
		if worth > most:
			most = worth
			best = man
	if not best.is_empty():
		men.erase(best)
		places[int(best["id"])] = cell
	return best


func _hold(man: Dictionary, at: Vector2i) -> float:
	return clampf(1.25 - _loss(man, at) / int(man["le"]), WEAK_HOLD, 1.0)


## The cells round a place an enemy can come to.
func _ring(inner: Array) -> Array:
	var out := {}
	for cell: Vector2i in inner:
		for step: Vector2i in DogData.CARDINAL_DIRS:
			if not inner.has(cell + step) and _is_open(cell + step):
				out[cell + step] = true
	return out.keys()


func _is_open(cell: Vector2i) -> bool:
	var idx := _idx(cell)
	if not _open.has(idx):
		var st := _scout.st
		_open[idx] = st.in_bounds(cell.x, cell.y) and _types.keys().any(func(type: int) -> bool:
			return _scout.eng.data.tile_move_cost(st.level, st.view_tile(cell.x, cell.y), type) < 3000)
	return _open[idx]


func _is_good(cell: Vector2i) -> bool:
	var idx := _idx(cell)
	if not _good.has(idx):
		var st := _scout.st
		_good[idx] = st.in_bounds(cell.x, cell.y) and _scout.eng.data.tile_move_cost(st.level, st.view_tile(cell.x, cell.y), 0) < 3000 \
			and not _scout.closing().has(idx) and _is_ours_or_free(cell)
	return _good[idx]


func _is_ours_or_free(cell: Vector2i) -> bool:
	var there := _scout.st.get_entity(_scout.st.get_occ(cell.x, cell.y))
	return _is_free(cell) or not there.is_empty() and _scout.is_ready(there) and int(_scout.st.get_owner_leader(there).get("faction", 2)) == 0


func _is_free(cell: Vector2i) -> bool:
	return _scout.st.get_occ(cell.x, cell.y) == 0


func _is_in_range(f: Dictionary, cell: Vector2i) -> bool:
	return _scout.range_of(f).has(_idx(cell))


static func _far(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


static func _idx(cell: Vector2i) -> int:
	return DogState.cell_idx(cell.x, cell.y)
