## The order of march: who goes first, how much room the others keep behind him, and which cells they leave to him.
extends RefCounted

const Plan := preload("res://src/play/Plan.gd")
const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")
const Ways := preload("res://src/play/Ways.gd")

## Round a place only some can use the others keep so many steps free, and they stay behind those it is meant for once one
## of them is NEAR and nobody can strike him any more. With every round without a fight near is a step further away: in a
## narrow passage full of men nobody else gets through.
const ROOM := 2.0
const NEAR := 12.0
## Who can be at his goal in so many rounds has the way there to himself, also where enemies can strike.
const SPRINT := 2
## After so many rounds without a fight somebody stands in the way of somebody: only the foremost goes on, the others step
## back, a step more every round, so many at the most.
const JAM := 10
const MOST_JAM := 15.0
## A group marches as long as no enemy is so near to its leader, in cells.
const CONTACT := 14
## A leader so many points of attack and defence above all enemies in sight who are led, and with so many LE, may go before
## his men.
const LEAD := 4
const FIT := 7

var _temper: Temper
var _scout: Scout
var _plan: Plan
## How many steps from its goal a figure keeps, by id.
var _rooms := {}
## Whether no enemy can strike on the rest of the way, by id.
var _free := {}
## Whether the group of a leader marches, by his id.
var _marching := {}
## The way of somebody who is nearly at his goal: cell index -> true; null until somebody asks.
var _lane: Variant = null


func _init(temper: Temper, scout: Scout, plan: Plan) -> void:
	_temper = temper
	_scout = scout
	_plan = plan


## The battle has changed.
func forget() -> void:
	_rooms.clear()
	_free.clear()
	_marching.clear()
	_lane = null


## Whether a leader goes to a place that is meant for him, near enough for the others to let him pass.
func goes_first(f: Dictionary, far: float) -> bool:
	return far < _near() and _plan.is_runner(f) and _is_free(f)


## Whether a figure's group marches (Temper.column): no enemy is near, and none can strike where somebody of it can go now.
## On the march whoever is foremost goes first, a leader like his men, so that those behind find room.
func is_marching(f: Dictionary) -> bool:
	var lead := _scout.st.get_owner_leader(f)
	var id := int(lead["id"])
	if not _marching.has(id):
		_marching[id] = _temper.column > 0.0 and not _is_in_contact(lead) and ([lead] + _scout.men_of(lead)).all(func(one: Dictionary) -> bool:
			return not _scout.range_of(one).keys().any(_scout.is_threatened))
	return _marching[id]


func _is_in_contact(lead: Dictionary) -> bool:
	var here := Scout.cell_of(lead)
	return _scout.foes.any(func(foe: Dictionary) -> bool:
		var there := Scout.cell_of(foe)
		return int(foe["le"]) > 0 and absi(there.x - here.x) + absi(there.y - here.y) <= CONTACT)


## Whether a leader is so much stronger than the enemies in sight that he had better be the first to reach their leaders.
func is_champion(lead: Dictionary) -> bool:
	if _temper.column <= 0.0 or int(lead["le"]) < FIT or _scout.foes.is_empty():
		return false
	var mine := _scout.power(lead, Scout.cell_of(lead))
	return _scout.foes.filter(_scout.is_led).all(func(foe: Dictionary) -> bool:
		var its := _scout.power_of_foe(foe)
		return mine.x + mine.y >= its.x + its.y + LEAD)


## Whether a leader commands a cell, or will when he follows his men on the march in the same round.
func is_in_command(lead: Dictionary, at: Vector2i) -> bool:
	var rules := _scout.eng.rules
	return rules.in_command_radius(lead, at.x, at.y) or _scout.is_ready(lead) and is_marching(lead) \
		and _scout.st.is_in_range(int(lead["x"]), int(lead["y"]), rules.command_radius(lead) + rules.get_entity_bw(lead), at.x, at.y)


## How far from a goal a figure can be at the end of the round (Ways.field): the others count on it.
func far_after(f: Dictionary, way: PackedInt32Array) -> int:
	var far := way[Scout.idx_of(f)]
	if _temper.column <= 0.0 or far >= Ways.FAR or not _scout.is_ready(f):
		return far
	return maxi(0, far - 256 * _scout.eng.rules.get_entity_bw(f))


## How many steps from its goal a figure has to keep: a place only some can use is kept free, and the way to it.
func room_before(f: Dictionary) -> float:
	var id := int(f["id"])
	if not _rooms.has(id):
		_rooms[id] = _find_room(f)
	return _rooms[id]


## Whether a figure is as far from its goal as it wants to be.
func is_in_place(f: Dictionary) -> bool:
	return absf(_plan.way_of(f)[Scout.idx_of(f)] / 256.0 - room_before(f)) < 1.0


func _find_room(f: Dictionary) -> float:
	var way := _plan.way_of(f)
	var lead := int(_scout.st.get_owner_leader(f)["id"])
	var task: Dictionary = _plan.task_of(f)
	if _plan.is_with_runner(lead):
		return 0.0
	if not task.has("who"):
		return _room_behind_the_strongest(f, way)
	var vanguard := _plan.groups.vanguard()
	if _follows_vanguard(vanguard, task, way):
		return _room_with_vanguard(f, vanguard, task, way)
	var jam := clampf(_scout.past.calm - JAM, 0.0, MOST_JAM)
	if (task["who"] as Array).has(int(f["id"])) and (jam == 0.0 or _is_foremost(f, task["who"])):
		return _room_at(task, way)
	var first := INF
	for id: int in task["who"]:
		var other := _scout.st.get_entity(id)
		if way[Scout.idx_of(other)] / 256.0 < minf(first, _near()) and _is_free(other):
			first = way[Scout.idx_of(other)] / 256.0
	return maxf(ROOM, first + 1.0 + jam) if first < _near() else ROOM


## When nothing goes on, leaders without men let the strongest group pass: they would only stand in its way in a narrow
## place.
func _room_behind_the_strongest(f: Dictionary, way: PackedInt32Array) -> float:
	if _scout.past.calm <= JAM or not Scout.is_leader(f) or not _scout.men_of(f).is_empty():
		return 0.0
	var first := _plan.groups.strongest()
	var far := way[Scout.idx_of(first)]
	return 0.0 if _scout.men_of(first).is_empty() or far >= Ways.FAR else far / 256.0 + ROOM


## Whether the others follow the vanguard now: not when one of those who have to get to the goal has a clear way there, and
## not when nothing has moved for some rounds.
func _follows_vanguard(first: Dictionary, task: Dictionary, way: PackedInt32Array) -> bool:
	return not first.is_empty() and way[Scout.idx_of(first)] < Ways.FAR and _scout.past.idle <= JAM \
		and not (task == _scout.goal and (task["who"] as Array).any(func(id: int) -> bool:
			var runner := _scout.st.get_entity(id)
			return _is_clear(_plan.way_of(runner), Scout.idx_of(runner))))


## The order of march behind a vanguard: how many steps from its goal a figure keeps. The leader of the vanguard goes on
## with his men, who only keep the place itself free for him; the leaders whose death is the defeat stay so many steps
## behind it with their men, the others right behind it.
func _room_with_vanguard(f: Dictionary, first: Dictionary, task: Dictionary, way: PackedInt32Array) -> float:
	var lead := _scout.st.get_owner_leader(f)
	if lead == first:
		return _room_at(task, way) if f == first and (task["who"] as Array).has(int(f["id"])) else ROOM
	return way[Scout.idx_of(first)] / 256.0 + (_temper.vanguard if _scout.is_precious(lead) else ROOM)


## How many steps from a place somebody stays who has to go there: a little, as long as it is too early for it.
func _room_at(task: Dictionary, way: PackedInt32Array) -> float:
	return ROOM if _plan.errands.opens_the_way(task) and not _plan.errands.is_everybody_at_the_gate(task) or _plan.errands.is_too_early(task, way) else 0.0


## Whether somebody is the one who goes on when only one can: the leader of the vanguard, or whoever of those who can do the
## same is the nearest to it. Those who are there already do not count.
func _is_foremost(f: Dictionary, who: Array) -> bool:
	var way := _plan.way_of(f)
	var far := way[Scout.idx_of(f)]
	var others := who.map(_scout.st.get_entity).filter(func(other: Dictionary) -> bool: return other != f and way[Scout.idx_of(other)] > 0)
	var first := _plan.groups.vanguard()
	if others.has(first):
		return false
	return f == first or not others.any(func(other: Dictionary) -> bool:
		var its := way[Scout.idx_of(other)]
		return its < far or its == far and int(other["id"]) < int(f["id"]))


## Whether somebody can see the whole way before him, and no enemy can strike there.
func _is_clear(way: PackedInt32Array, here: int) -> bool:
	return not Array(Ways.path(way, here)).any(func(idx: int) -> bool:
		var at := DogState.idx_to_xy(idx)
		return _scout.is_threatened(idx) or _scout.st.is_fogged(at.x, at.y))


## Whether no enemy can strike on the rest of a figure's way.
func _is_free(f: Dictionary) -> bool:
	var id := int(f["id"])
	if not _free.has(id):
		_free[id] = not Array(Ways.path(_plan.way_of(f), Scout.idx_of(f))).any(_scout.is_threatened)
	return _free[id]


func _near() -> float:
	return NEAR + _scout.past.calm


## Whether a figure on a cell would stand where somebody else has to pass who is nearly at his goal. Where enemies can
## strike the others go before him all the same.
func is_in_the_way(f: Dictionary, idx: int) -> bool:
	return lane_before(f).has(idx)


## The cells a figure has to leave to somebody who is nearly at his goal: cell index -> true.
func lane_before(f: Dictionary) -> Dictionary:
	if (_scout.goal.get("who", []) as Array).has(int(f["id"])):
		return {}
	if _lane == null:
		_lane = _find_lane()
	return _lane


func _find_lane() -> Dictionary:
	var lane := {}
	for id: int in _scout.goal.get("who", []):
		var first := _scout.st.get_entity(id)
		var way := _scout.way_to(_scout.goal["cells"], first)
		if way[Scout.idx_of(first)] >= _near() * 256.0 and not _is_late(first, way):
			continue
		var cells: Array = Array(Ways.path(way, Scout.idx_of(first)))
		cells.append_array((_scout.goal["cells"] as Array).map(func(cell: Vector2i) -> int: return DogState.cell_idx(cell.x, cell.y)))
		var is_sprint := way[Scout.idx_of(first)] <= SPRINT * 256 * _scout.eng.rules.get_entity_bw(first)
		if not cells.any(_scout.is_threatened) or is_sprint and not cells.any(_is_held):
			for cell: int in cells:
				lane[cell] = true
	return lane


## Whether somebody has to go on now to be at his goal in the last round, reckoned as if the way took twice as long.
func _is_late(f: Dictionary, way: PackedInt32Array) -> bool:
	var last := _scout.eng.levels.last_round()
	return last > 0 and 2 * way[Scout.idx_of(f)] >= (last + 1 - _scout.st.round_num) * 256 * _scout.eng.rules.get_entity_bw(f)


## Whether an enemy stands on a cell.
func _is_held(idx: int) -> bool:
	return _scout.foes.any(func(foe: Dictionary) -> bool: return Scout.idx_of(foe) == idx)
