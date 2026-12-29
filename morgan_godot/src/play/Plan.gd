## What every group is after, the goal of the mission, an errand that opens the way to it (Errands.gd) or the enemies, and
## its way there.
extends RefCounted

const Errands := preload("res://src/play/Errands.gd")
const Groups := preload("res://src/play/Groups.gd")
const Past := preload("res://src/play/Past.gd")
const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")
const Ways := preload("res://src/play/Ways.gd")

## With fewer steps before him than this somebody is at his goal soon: the others stay with him no longer but go there, too.
const NEAR := 12.0
## So many steps before the one who has to get somewhere the others go who stay with him (Temper.together).
const AHEAD := 6
## So near to his way somebody hostile holds a fugitive up, cells.
const HOLD := 4
## So many rounds without a fight end a hunt: the enemies do not come, or they are only in sight from where nobody may stay.
const LONGEST_HUNT := 8
## After so many a leader who cannot get on sends his men ahead, also to where he cannot command them.
const HELD_UP := 3
## After so many rounds of fighting in which no enemy has fallen the groups step back for some: the enemies follow them to
## where more of them can strike.
const STALEMATE := 25
const FEINT := 2

var groups: Groups
var errands: Errands

var _temper: Temper
var _scout: Scout
## What each leader is after, by id, and the ways to it by leader and kind of movement.
var _tasks := {}
var _ways := {}
var _way_of_figure := {}
## The leaders who stay with somebody on his way now, by id.
var _with_runner := {}
## The leader who hunts the enemies while the others wait, {} when nobody does; null until somebody asks.
var _hunter: Variant = null


func _init(temper: Temper, scout: Scout) -> void:
	_temper = temper
	_scout = scout
	groups = Groups.new(temper, scout)
	errands = Errands.new(temper, scout, groups)


## The battle has changed.
func forget() -> void:
	for known: Dictionary in [_tasks, _ways, _way_of_figure, _with_runner]:
		known.clear()
	errands.forget()
	_hunter = null


## The way of a figure to what its group is after. A leader who stays with the others takes one his men can go, too.
func way_of(f: Dictionary) -> PackedInt32Array:
	var id := int(f["id"])
	if not _way_of_figure.has(id):
		var men := _scout.men_of(f) if _temper.together > 0.0 and Scout.is_leader(f) else []
		var way := _way_as(men[0] if not men.is_empty() else f, f)
		_way_of_figure[id] = way if way[Scout.idx_of(f)] < Ways.FAR else _way_as(f, f)
	return _way_of_figure[id]


## The way of a figure if it moved like `walker`.
func _way_as(walker: Dictionary, f: Dictionary) -> PackedInt32Array:
	var rules := _scout.eng.rules
	var lead := _scout.st.get_owner_leader(f)
	var key := Vector3i(int(lead["id"]), rules.get_entity_move_type(walker), rules.get_entity_bw(walker))
	if not _ways.has(key):
		_ways[key] = _find_way(walker, lead, Scout.idx_of(f))
	return _ways[key]


## What the group of a figure is after, as from Goals.now(); {} when it only looks for the enemy.
func task_of(f: Dictionary) -> Dictionary:
	way_of(f)
	return _tasks.get(int(_scout.st.get_owner_leader(f)["id"]), {})


func _find_way(f: Dictionary, lead: Dictionary, here: int) -> PackedInt32Array:
	if _scout.is_waiting():
		return _scout.way_to([groups.middle()], f)
	if _scout.is_precious(lead) and _scout.goal.has("who") and not (_scout.goal["who"] as Array).has(int(lead["id"])):
		var pests := _scout.pests_near(lead)
		if not pests.is_empty():
			return _way_from(pests, f)
	if groups.stays(lead):
		return _scout.way_to([Scout.cell_of(lead)], f)
	if is_feinting() and not _scout.foes_near(lead).is_empty():
		return _way_from(_scout.foes_near(lead), f)
	if _is_cornered(lead):
		return _way_from(_scout.foes_near(lead), f)
	if _is_left_alone(lead):
		return _way_from(_scout.foes_near(lead), f) if not _scout.foes_near(lead).is_empty() else _scout.way_to([Scout.cell_of(lead)], f)
	var hunter := _hunter_now()
	if not hunter.is_empty():
		return _scout.way_to(_scout.cells_at(_prey(), f) if lead == hunter else [Scout.cell_of(lead)], f)
	if is_rescuer(lead):
		var there := _scout.way_to(_scout.cells_at(_scout.hunters(), f), f)
		if there[here] < Ways.FAR:
			return there
	for goal: Dictionary in [_scout.goals.fugitive()] + (errands.all() + [_scout.goal] if errands.is_closed() else [_scout.goal] + errands.all()):
		var cells := _cells_of(goal, f)
		if cells.is_empty():
			continue
		var way := _scout.way_to(cells, f)
		if way[here] >= Ways.FAR:
			continue
		if errands.parts(goal) and errands.runner(goal) != int(lead["id"]):
			var later := errands.way_after(goal, f)
			if later[here] < Ways.FAR:
				way = later
				goal = _scout.goal
		if _temper.flock > 0.0 and (goal.get("who", []) as Array).size() > 1 and (_temper.flock < 2.0 or _scout.is_precious(lead)):
			var first := groups.strongest()
			if int(first["id"]) != int(lead["id"]) and Array(Ways.path(way, here)).any(_scout.is_threatened):
				var to_him := _scout.way_to(_scout.cells_at([first], f), f)
				if to_him[here] < Ways.FAR:
					return to_him
		_tasks[int(lead["id"])] = goal
		return _way_with_runner(goal, f, lead, way) if _temper.together > 0.0 else way
	return _scout.way_to(_scout.cells_at(_scout.foes, f) if not _scout.foes.is_empty() else [Scout.cell_of(lead)], f)


## Whether the groups step back now from a fight that leads to nothing.
func is_feinting() -> bool:
	return _scout.past.calm <= FEINT and _scout.past.standstill >= STALEMATE and _scout.past.standstill % STALEMATE < FEINT


## Whether a leader without men has enemies about him and no way out: neither to the strongest group nor to the goal.
func _is_cornered(lead: Dictionary) -> bool:
	if not _scout.men_of(lead).is_empty() or _scout.foes_near(lead).is_empty():
		return false
	var first := groups.strongest()
	return first != lead and [_scout.cells_at([first], lead), _cells_of(_scout.goal, lead)].all(func(cells: Array) -> bool:
		return cells.is_empty() or _scout.way_to(cells, lead)[Scout.idx_of(lead)] >= Ways.FAR)


## Whether a leader without men whom the goal does not need is far from the vanguard: he waits until it comes by.
func _is_left_alone(lead: Dictionary) -> bool:
	var first := groups.vanguard()
	if first.is_empty() or _scout.is_precious(lead) or not _scout.men_of(lead).is_empty() or (_scout.goal.get("who", []) as Array).has(int(lead["id"])):
		return false
	return _scout.way_to(_scout.cells_at([first], lead), lead)[Scout.idx_of(lead)] > (_temper.vanguard + NEAR) * 256.0


## The leader of the strongest group as long as he can hunt: enemies are in sight, his group is well, and none of the
## leaders whose death is the defeat can be struck where he stands.
func _hunter_now() -> Dictionary:
	if _hunter == null:
		_hunter = {}
		var first := groups.strongest() if _temper.hunt > 0.0 and _scout.past.calm < LONGEST_HUNT and not _prey().is_empty() else {}
		if not first.is_empty() and not _scout.men_of(first).is_empty() and _scout.own().all(func(f: Dictionary) -> bool:
				return f == first or not _scout.is_precious(f) or _scout.is_safe(f, Scout.idx_of(f))) \
				and _scout.way_to(_scout.cells_at(_prey(), first), first)[Scout.idx_of(first)] < Ways.FAR:
			_hunter = first
	return _hunter


## Whether a leader goes ahead of the others, who wait for him: he does not wait for them.
func goes_ahead(lead: Dictionary) -> bool:
	return lead == _hunter_now() or lead == groups.vanguard()


## The enemies worth hunting: leaders with their men, not those who come back.
func _prey() -> Array:
	return _scout.foes.filter(func(foe: Dictionary) -> bool: return int(foe["le"]) > 0 and not _scout.turns_the_dead(foe))


## Whether a leader has to help an ally whose death is the defeat.
func is_rescuer(lead: Dictionary) -> bool:
	return _temper.rescue > 0.0 and _scout.goal.has("who") and not (_scout.goal["who"] as Array).has(int(lead["id"])) and not _scout.hunters().is_empty()


## The way of a figure to where it is farthest from some enemies.
func _way_from(foes: Array, f: Dictionary) -> PackedInt32Array:
	var way := _scout.way_to(_scout.cells_at(foes, f), f).duplicate()
	var near := Array(way).filter(func(far: int) -> bool: return far < Ways.FAR)
	var most: int = near.max() if not near.is_empty() else 0
	for idx in way.size():
		if way[idx] < Ways.FAR:
			way[idx] = most - way[idx]
	return way


## The way of somebody who only goes along: to a place a little ahead of the one who has to get there, or to his pursuers
## when all enemies near him are behind him; a leader whose death is the defeat goes to him. When he is near the goal
## everybody goes there.
func _way_with_runner(goal: Dictionary, f: Dictionary, lead: Dictionary, way: PackedInt32Array) -> PackedInt32Array:
	if not goal.has("who") or (goal["who"] as Array).has(int(lead["id"])):
		return way
	var runner: Dictionary = (goal["who"] as Array).map(_scout.st.get_entity).reduce(func(a: Dictionary, b: Dictionary) -> Dictionary:
		return b if way[Scout.idx_of(b)] < way[Scout.idx_of(a)] else a)
	var his := Ways.path(_scout.way_to(goal["cells"], runner), Scout.idx_of(runner))
	if his.size() <= NEAR:
		return way
	_with_runner[int(lead["id"])] = true
	if lead == groups.vanguard():
		return _scout.way_to([DogState.idx_to_xy(his[mini(his.size(), int(_temper.vanguard) + AHEAD) - 1])], f)
	if _scout.is_precious(lead) or _temper.vanguard > 0.0 and _scout.men_of(lead).is_empty():
		return _scout.way_to([Scout.cell_of(runner)], f)
	var behind := _pursuers(runner, way)
	return _scout.way_to(_scout.cells_at(behind, f) if not behind.is_empty() else [DogState.idx_to_xy(his[AHEAD - 1])], f)


## The enemies who can be at somebody on his way in some rounds; none when one of them is ahead of him.
func _pursuers(runner: Dictionary, way: PackedInt32Array) -> Array:
	var near := _scout.foes.filter(func(foe: Dictionary) -> bool: return _scout.comes_near(foe, Scout.cell_of(runner)))
	return near if near.all(func(foe: Dictionary) -> bool: return way[Scout.idx_of(foe)] > way[Scout.idx_of(runner)]) else []


func _cells_of(goal: Dictionary, f: Dictionary) -> Array:
	if goal.has("foe"):
		return [_crossing(_scout.st.get_entity(goal["foe"]), goal["cells"], f)]
	if goal.has("foes"):
		return _scout.cells_at((goal["foes"] as Array).map(_scout.st.get_entity), f)
	return goal.get("cells", [])


## Where a figure can stop a fugitive. While others hold him up: where he is. Otherwise the first cell on his way where
## the figure can be as soon as he; when he is ahead everywhere the nearest one: whoever is on his heels has him as soon as
## something holds him up, and does not run through the whole country.
func _crossing(foe: Dictionary, refuge: Array, f: Dictionary) -> Vector2i:
	if _is_held_up(foe, refuge):
		return Scout.cell_of(foe)
	var bw := float(_scout.eng.rules.get_entity_bw(f))
	var his_bw := float(_scout.eng.rules.get_entity_bw(foe))
	var his := _scout.way_to(refuge, foe)
	var mine := _scout.way_to([Scout.cell_of(f)], f)
	var nearest := Scout.idx_of(foe)
	for idx in Ways.path(his, nearest):
		if mine[idx] / bw <= (his[Scout.idx_of(foe)] - his[idx]) / his_bw:
			return DogState.idx_to_xy(idx)
		if mine[idx] < mine[nearest]:
			nearest = idx
	return DogState.idx_to_xy(nearest)


## Whether somebody who is hostile to him, too, stands near the way a fugitive has before him in the next two rounds.
func _is_held_up(foe: Dictionary, refuge: Array) -> bool:
	var ahead: Array = Array(Ways.path(_scout.way_to(refuge, foe), Scout.idx_of(foe)).slice(0, 2 * _scout.eng.rules.get_entity_bw(foe))).map(DogState.idx_to_xy)
	return _scout.foes.any(func(other: Dictionary) -> bool:
		return _scout.st.is_hostile(other, foe) and ahead.any(func(at: Vector2i) -> bool: return at.distance_squared_to(Scout.cell_of(other)) <= HOLD * HOLD))


## The enemy without a leader who stands in a figure's way for good, {} when it can get nearer to its goal without a fight.
func obstacle(f: Dictionary) -> Dictionary:
	var way := way_of(f)
	var here := Scout.idx_of(f)
	if _scout.range_of(f).keys().any(func(idx: int) -> bool: return way[idx] < way[here] and int(_scout.st.occ_grid[idx]) == 0):
		return {}
	for idx: int in Ways.path(way, here):
		var other := _scout.st.get_entity(int(_scout.st.occ_grid[idx]))
		if not other.is_empty() and not _scout.st.is_allied_to_player(other):
			return {} if _scout.is_led(other) else other
	return {}


## Whether a figure only goes along: somebody else has to do what its group is after.
func is_escort(f: Dictionary) -> bool:
	var lead := int(_scout.st.get_owner_leader(f)["id"])
	var aim: Dictionary = _tasks.get(lead, _scout.goal)
	return aim.has("who") and not (aim["who"] as Array).has(lead)


func is_runner(f: Dictionary) -> bool:
	return (_tasks.get(int(f["id"]), {}) as Dictionary).get("who", []).has(int(f["id"]))


## Whether a leader stays with somebody on his way (Temper.together), by his id.
func is_with_runner(lead: int) -> bool:
	return _with_runner.has(lead)


## Whether a leader has stood still for some rounds because friends hold every cell in his reach that is nearer to his goal.
func is_held_up(lead: Dictionary) -> bool:
	if _scout.past.calm <= HELD_UP or not _scout.is_there(lead):
		return false
	var way := way_of(lead)
	var here := way[Scout.idx_of(lead)]
	return here >= 256 and not _scout.range_of(lead).keys().any(func(idx: int) -> bool: return way[idx] < here and int(_scout.st.occ_grid[idx]) == 0)
