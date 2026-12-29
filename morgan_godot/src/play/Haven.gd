## A place where weak leaders are out of reach (Temper.haven): the cells for them that the fewest men can close against
## everybody, whatever way he moves. The enemies have to find it: whoever gets stuck on his way there never comes, and nobody
## can beat him (Comers.gd). Who stands where in it: Garrison.gd.
extends RefCounted

const Comers := preload("res://src/play/Comers.gd")
const Scout := preload("res://src/play/Scout.gd")
const Ways := preload("res://src/play/Ways.gd")

## So many steps away the place may be at most; so many cells of the map are looked at in one piece of thought, and so many of
## the places closely.
const FAR := 40.0
const AT_ONCE := 128
const CLOSE_LOOKS := 8
## What it costs to go through the place: nobody does it who can go round it.
const THROUGH := 1 << 20
## What a side costs from which the men round the place can be struck, and a step of the way there.
const SIDE := 2.0
const STEP := 0.25
## What a side costs that nobody can close, because only flyers can get there.
const HOLE := 50.0
## What an enemy leader costs who does not get there. Whoever comes after him from where he is may be slower or faster: what it
## costs when such a one does not.
const STUCK := 100.0
const STUCK_LATER := 3.0
const SPEEDS: Array[int] = [3, 4, 5, 6, 7, 8]
## The kinds of movement of those who can close the place, and of all.
const ON_FOOT := 4
const ALL_KINDS := 10

var _scout: Scout
## The leaders who hide, the cells for them, the ones deep inside first, and what those cost.
var hidden: Array = []
var cells: Array = []
var _least := INF
var _comers: Comers
## The places that have not been looked at closely yet: [cost, cells].
var _found: Array = []
## How far the farthest of them has to go to a cell, by index.
var _way := PackedInt32Array()
## The cells some of the own men can stand on, and those of all others that flyers can.
var _open := {}
var _above := {}
## The place that is looked at closely, and what it costs so far.
var _place: Array = []
var _cost_so_far := 0.0
## The ways past those who have taken their places: [cell, kind of movement, its points, how many] -> how far it is from
## everywhere.
var _ways := {}


func _init(scout: Scout, leaders: Array, comers: Comers) -> void:
	_scout = scout
	_comers = comers
	hidden = leaders


## The leaders who can bear the least; of two alike the one whose death is the defeat.
static func weakest(scout: Scout, count: int) -> Array:
	var all := scout.own().filter(Scout.is_leader)
	var rank := func(f: Dictionary) -> int: return 2 * scout.power(f, Scout.cell_of(f)).y - int(scout.is_precious(f))
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return rank.call(a) < rank.call(b))
	return all.slice(0, count)


## Whoever cannot be killed by one blow of the enemies known goes on with the others; when `all_go` everybody does whose death
## is not the defeat.
func let_the_strong_go(all_go: bool) -> void:
	var attack := _scout.most_attack(_scout.foes)
	hidden = hidden.filter(func(f: Dictionary) -> bool:
		return attack - _scout.power(f, Scout.cell_of(f)).y >= int(f["le"]) and (not all_go or _scout.is_precious(f)))


## Whether they can stay in a place they have chosen before: it is large enough, no enemy stands in it, nor beside it while
## most of them are not there yet.
func keeps(place: Array) -> bool:
	var inside := hidden.filter(func(f: Dictionary) -> bool: return place.has(Scout.cell_of(f))).size()
	if place.size() < hidden.size():
		return false
	var lost := place if inside * 2 >= hidden.size() else place + sides_of(place)
	return inside == hidden.size() or not _scout.foes.any(func(foe: Dictionary) -> bool: return lost.has(Scout.cell_of(foe)))


## What has to be thought about to find a place, in pieces; `known` is the one they have.
func search(known: Array) -> Array:
	_way.resize(DogState.GRID_SIZE)
	if not known.is_empty():
		_found.append([-INF, known])
	var out := hidden.map(func(f: Dictionary) -> Callable: return _measure.bind(f))
	for first in range(0, DogState.GRID_SIZE, AT_ONCE):
		out.append(_look_at.bind(first))
	for i in CLOSE_LOOKS:
		out.append(_look_closer)
		out.append_array(SPEEDS.map(func(bw: int) -> Callable: return _expect_others.bind(bw)))
		out.append(_compare)
	return out


func _measure(f: Dictionary) -> void:
	var way := _scout.way_to([Scout.cell_of(f)], f)
	for idx in way.size():
		_way[idx] = maxi(_way[idx], way[idx])


func _look_at(first: int) -> void:
	for idx in range(first, mini(first + AT_ONCE, DogState.GRID_SIZE)):
		if _way[idx] >= FAR * 256.0 or not is_good(DogState.idx_to_xy(idx)):
			continue
		var place := _grow(DogState.idx_to_xy(idx))
		if place.size() == hidden.size():
			_found.append([_rough_cost(place), place])


## So many cells together as there are leaders, each next one where it opens the fewest new sides.
func _grow(from: Vector2i) -> Array:
	var place := [from]
	while place.size() < hidden.size():
		var best := from
		var least := INF
		for cell: Vector2i in sides_of(place):
			var more := sides_of(place + [cell]).size()
			if more < least and is_good(cell):
				least = more
				best = cell
		if best == from:
			break
		place.append(best)
	return place


## Begins with the best place that is left: the way of the men round it, and who of the enemies finds it.
func _look_closer() -> void:
	if _found.is_empty():
		_place = []
		return
	_place = _found.reduce(func(a: Array, b: Array) -> Array: return b if b[0] < a[0] else a)[1]
	_found = _found.filter(func(other: Array) -> bool: return not other[1].any(_place.has))
	var way := field(Scout.cell_of(hidden[0]), hidden[0], _place)
	var far: int = sides_of(_place).reduce(func(most: int, cell: Vector2i) -> int: return maxi(most, way[_idx(cell)]), 0)
	_cost_so_far = _rough_cost(_place) + STEP * far / 256.0 + STUCK * _comers.stuck_before(_place[0])


func _expect_others(bw: int) -> void:
	if not _place.is_empty():
		_cost_so_far += STUCK_LATER * _comers.stuck_before(_place[0], bw)


## Takes the place when it is better than the one before.
func _compare() -> void:
	if not _place.is_empty() and _cost_so_far < _least:
		_least = _cost_so_far
		cells = _place
		cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _way[_idx(a)] > _way[_idx(b)])


## What it takes to close a place and to get there.
func _rough_cost(place: Array) -> float:
	var ring := sides_of(place)
	var cost: float = STEP * place.reduce(func(most: int, cell: Vector2i) -> int: return maxi(most, _way[_idx(cell)]), 0) / 256.0
	for cell: Vector2i in ring:
		cost += SIDE * maxi(1, sides_of([cell]).filter(func(side: Vector2i) -> bool: return not ring.has(side) and not place.has(side)).size())
	for cell: Vector2i in place:
		cost += HOLE * DogData.CARDINAL_DIRS.filter(func(step: Vector2i) -> bool: return _is_hole(cell + step)).size()
	return cost


## The cells beside a place from which somebody could strike.
func sides_of(place: Array) -> Array:
	var out := {}
	for cell: Vector2i in place:
		for step: Vector2i in DogData.CARDINAL_DIRS:
			if not place.has(cell + step) and _is_open(cell + step):
				out[cell + step] = true
	return out.keys()


func _is_open(cell: Vector2i) -> bool:
	if not _open.has(cell):
		_open[cell] = _can_be_entered(cell, range(ON_FOOT))
	return _open[cell]


## Whether only flyers can get to a cell: nobody can close that side.
func _is_hole(cell: Vector2i) -> bool:
	if not _above.has(cell):
		_above[cell] = not _is_open(cell) and _can_be_entered(cell, range(ON_FOOT, ALL_KINDS))
	return _above[cell]


func _can_be_entered(cell: Vector2i, types: Array) -> bool:
	return _scout.st.in_bounds(cell.x, cell.y) and types.any(func(type: int) -> bool: return _is_ground(cell, type))


func is_good(cell: Vector2i) -> bool:
	return _scout.st.in_bounds(cell.x, cell.y) and _is_ground(cell, 0) and not _scout.closing().has(_idx(cell))


func _is_ground(cell: Vector2i, type: int) -> bool:
	return _scout.eng.data.tile_move_cost(_scout.st.level, _scout.st.view_tile(cell.x, cell.y), type) < 3000


## How far it is from everywhere to a cell for a figure that has to go round those who stand on some cells for good; only the
## leaders go through the place.
func way_round(cell: Vector2i, f: Dictionary, taken: Array) -> PackedInt32Array:
	var walls := taken if hidden.has(f) else taken + cells
	var key := [cell, _scout.eng.rules.get_entity_move_type(f), _scout.eng.rules.get_entity_bw(f), walls.size()]
	if not _ways.has(key):
		_ways[key] = field(cell, f, walls)
	return _ways[key]


## The same with some cells nobody goes through who can go round them.
func field(to: Vector2i, f: Dictionary, walls: Array) -> PackedInt32Array:
	var tolls := {}
	for cell: Vector2i in walls:
		tolls[_idx(cell)] = THROUGH
	return Ways.field(_scout.eng, [to], _scout.eng.rules.get_entity_move_type(f), _scout.eng.rules.get_entity_bw(f), {}, tolls)


static func _idx(cell: Vector2i) -> int:
	return DogState.cell_idx(cell.x, cell.y)
