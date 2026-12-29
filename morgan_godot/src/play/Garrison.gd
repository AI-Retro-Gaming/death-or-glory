## Who stands where in a place where weak leaders hide (Haven.gd): the leaders inside, where they are as long as nobody has to
## pass them, and on the cells round it whoever holds longest.
extends RefCounted

const Haven := preload("res://src/play/Haven.gd")
const Scout := preload("res://src/play/Scout.gd")
const Ways := preload("res://src/play/Ways.gd")

## So many gaps are closed one after the other; a place with more is none.
const MOST_GAPS := 12
## How many blows a man stands count, up to so many and to the number of enemies; what it costs when he strikes hard himself:
## he is missed elsewhere; what a step of his way costs, and to come too late for this round: then
## somebody weaker closes the gap until he is there.
const MOST_BLOWS := 10.0
const STRENGTH := 0.4
const STEP := 0.3
const LATE := 20.0
## So much better somebody has to be to take the place of one who stands there.
const RELIEF := 3.0

var _scout: Scout
var _haven: Haven
## Who stands where: id -> cell; and the cells on the ways of those who are not there yet, by index.
var places := {}
var lanes := {}
## The leaders without a cell, and the cells inside nobody has been given yet.
var _late: Array = []
var _free: Array = []
## The same for the men and the cells round the place, and how hard and how often they are struck there.
var _men: Array = []
var _gaps: Array = []
var _attack := 0
var _blows := 0.0


func _init(scout: Scout, haven: Haven) -> void:
	_scout = scout
	_haven = haven


## What has to be thought about to find that out, in pieces, when the place is known; `who_closes_it` gives the men.
func settle(who_closes_it: Callable) -> Array:
	var out: Array = [_begin.bind(who_closes_it)]
	for i in _haven.hidden.size():
		out.append(_let_one_in)
	for i in MOST_GAPS:
		out.append(_close_a_gap)
	return out


func _begin(who_closes_it: Callable) -> void:
	if _haven.hidden.is_empty():
		return
	_late = _haven.hidden.duplicate()
	_free = _haven.cells.slice(0, _late.size())
	_men = who_closes_it.call()
	_gaps = _haven.sides_of(_haven.cells)
	var foes := _scout.foes.filter(_scout.is_led)
	_attack = _scout.most_attack(foes)
	_blows = clampf(foes.size(), 1.0, MOST_BLOWS)


func _let_one_in() -> void:
	if _free.is_empty():
		return
	var cell: Vector2i = _free.pop_front()
	var way := _way_to(cell, _held(_haven.cells))
	var first: Dictionary = _late.reduce(func(a: Dictionary, b: Dictionary) -> Dictionary: return b if way[Scout.idx_of(b)] < way[Scout.idx_of(a)] else a)
	_late.erase(first)
	_send(first, cell, way)


func _close_a_gap() -> void:
	if _gaps.is_empty() or _men.is_empty():
		return
	var cell: Vector2i = _gaps.pop_front()
	var way := _way_to(cell, _haven.cells + _held(_haven.sides_of(_haven.cells)))
	var man := _best_man(cell, way)
	_men.erase(man)
	_send(man, cell, way)


func _best_man(cell: Vector2i, way: PackedInt32Array) -> Dictionary:
	var best := {}
	var most := -INF
	for man: Dictionary in _men:
		var power := _scout.power(man, cell)
		var loss := maxf(0.5, _attack - power.y - _scout.eng.terrain_mod(man, cell.x, cell.y))
		var worth := minf(_blows, int(man["le"]) / loss) - STRENGTH * power.x
		if Scout.cell_of(man) == cell:
			worth += RELIEF
		else:
			worth -= STEP * way[Scout.idx_of(man)] / 256.0 + (0.0 if _can_take(cell, man) else LATE)
		if worth > most:
			most = worth
			best = man
	return best


## Whether somebody can close a gap in this round; where a friend stands only his neighbour can take over at once.
func _can_take(cell: Vector2i, man: Dictionary) -> bool:
	var step := (Scout.cell_of(man) - cell).abs()
	return step.x + step.y <= (1 if _is_held(cell) else _scout.eng.rules.get_entity_bw(man)) and _scout.range_of(man).has(DogState.cell_idx(cell.x, cell.y))


func _send(f: Dictionary, cell: Vector2i, way: PackedInt32Array) -> void:
	places[int(f["id"])] = cell
	for idx in Ways.path(way, Scout.idx_of(f)):
		lanes[idx] = true


func _way_to(cell: Vector2i, walls: Array) -> PackedInt32Array:
	return _haven.field(cell, _haven.hidden[0], walls.filter(func(other: Vector2i) -> bool: return other != cell))


func _held(among: Array) -> Array:
	return among.filter(_is_held)


func _is_held(cell: Vector2i) -> bool:
	var holder := _scout.st.get_entity(_scout.st.get_occ(cell.x, cell.y))
	return not holder.is_empty() and _scout.st.is_allied_to_player(holder)
