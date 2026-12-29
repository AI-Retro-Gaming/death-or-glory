## Moves the figures that have nothing to strike: who goes next, to which cell, and who stays and rests.
extends RefCounted

const Column := preload("res://src/play/Column.gd")
const Huddle := preload("res://src/play/Huddle.gd")
const Plan := preload("res://src/play/Plan.gd")
const Scout := preload("res://src/play/Scout.gd")
const Shields := preload("res://src/play/Shields.gd")
const Strikes := preload("res://src/play/Strikes.gd")
const Temper := preload("res://src/play/Temper.gd")
const Ways := preload("res://src/play/Ways.gd")
const Worth := preload("res://src/play/Worth.gd")

## Who stands where somebody stronger should stand goes back so many steps for him: past all who crowd behind them.
const STEPS_BACK := 12.0
## What it costs to stand where somebody has to pass who is nearly at his goal: more than some steps are worth, less than
## a life.
const LANE := 40.0
## So many steps of the way before him a leader wants to see where he stops: enemies come from no farther in a round. What
## every step costs that lies in the dark.
const VIEW := 8
const DARK := 1.5
## What it costs to do what has to wait: more than anything is worth.
const TABOO := 10000.0
## A cell has to be so much better than the one a figure stands on.
const GAIN := 0.3
## How much less of a hurry somebody is in who has hardly any LE left.
const LIMP := 0.75
## How much more a step is worth to somebody who has to be at a place when there is no time left.
const URGENCY := 3.0
## A leader who loses this share of his LE on average where he stands has to flee.
const LIKELY := 0.9


## What the cells for a figure are judged by, as long as nobody else moves.
class Walker:
	var figure: Dictionary
	var is_leader := false
	## How far it is to the goal from everywhere, how far from it he has to stay, and what a step towards it is worth.
	var way: PackedInt32Array
	var room := 0.0
	var step := 0.0
	## A leader's men, and how far the other leaders are from his goal.
	var men: Array = []
	var middle := 0.0
	## The leaders a man protects.
	var wards: Array = []
	## What a cell can be worth at most, except for the way and the ground.
	var most := 0.0


var _temper: Temper
var _scout: Scout
var _worth: Worth
var _shields: Shields
var _strikes: Strikes
var _plan: Plan
var _column: Column
var _huddle: Huddle
## Who waits for the others to move, by id: how many had walked in this round when it began to wait.
var _waiting := {}
var _walks := 0
## Who stays where he is until his group rests at the end of the round, by id.
var _resting := {}
## Whether the last one who has walked has left his place to somebody who is stronger there.
var has_made_room := false


func _init(temper: Temper, scout: Scout, worth: Worth, shields: Shields, strikes: Strikes, plan: Plan, column: Column, huddle: Huddle) -> void:
	_temper = temper
	_scout = scout
	_worth = worth
	_shields = shields
	_strikes = strikes
	_plan = plan
	_column = column
	_huddle = huddle


func begin_round() -> void:
	_waiting.clear()
	_resting.clear()
	_walks = 0


func is_resting(f: Dictionary) -> bool:
	return _resting.has(int(f["id"]))


## A tired group nobody can strike stays where it is.
func let_rest(ready: Array) -> void:
	if _huddle.is_for_all():
		return
	for lead: Dictionary in ready.filter(func(f: Dictionary) -> bool: return Scout.is_leader(f) and not _huddle.has_place(f)):
		var group: Array = [lead] + _scout.men_of(lead).filter(func(f: Dictionary) -> bool: return not _huddle.has_place(f))
		var lost := 0
		for f: Dictionary in group:
			lost += 9 - int(f["le"])
		if not _worth.is_dashing(lead) and not _plan.is_rescuer(lead) and lost >= _temper.tired * group.size() and group.all(func(f: Dictionary) -> bool: return _scout.is_safe(f, Scout.idx_of(f))):
			for f: Dictionary in group:
				_resting[int(f["id"])] = true


## The next order for one of the figures, or {} when the one whose turn it is waits or stays: then it is another one's
## turn. When all have their orders, the resting ones get their LE back and the round ends.
func next(ready: Array) -> Dictionary:
	var awake := ready.filter(func(f: Dictionary) -> bool: return not is_resting(f))
	if awake.is_empty():
		return _end_of_round(ready)
	return _join_the_ring(awake) if _huddle.is_on() else _walk_of(awake)


## The same when they stand together: whoever has a place there goes to it and stays.
func _join_the_ring(awake: Array) -> Dictionary:
	var step := _huddle.next(awake)
	if not step.is_empty():
		return walk(int(step[0]["id"]), step[1])
	for f: Dictionary in awake:
		if _huddle.stays(f):
			return _halt(f)
	return _walk_of(awake)


## A leader rests with his men, or alone when none of them needs it: then he gets more back.
func _end_of_round(resting: Array) -> Dictionary:
	for lead: Dictionary in resting.filter(Scout.is_leader):
		if _scout.men_of(lead).any(_can_rest):
			return {"action": "rest_all", "leader_id": int(lead["id"])}
		if _can_rest(lead):
			return {"action": "rest", "unit_id": int(lead["id"])}
	return {"action": "end_turn"}


func _can_rest(f: Dictionary) -> bool:
	return _scout.is_ready(f) and _scout.is_ready(_scout.st.get_owner_leader(f)) and int(f["le"]) < 9


## A leader in danger of his life goes first. On the march whoever is foremost is next; otherwise units go before their
## leaders, first those who can shield one, then the foremost. Who is in the way of others or cannot get past them waits until
## they have moved.
func _walk_of(ready: Array) -> Dictionary:
	var f := _next_to_walk(ready)
	var id := int(f["id"])
	var to := _best_cell(f)
	if to != Scout.cell_of(f):
		_walks += 1
		return walk(id, to)
	if _waiting.get(id, -1) != _walks and not _column.is_in_place(f):
		_waiting[id] = _walks
		return {}
	return _halt(f)


static func walk(id: int, to: Vector2i) -> Dictionary:
	return {"action": "move", "unit_id": id, "x": to.x, "y": to.y}


## Who stays where he is uses the time to rest when he or one of his men is wounded.
func _halt(f: Dictionary) -> Dictionary:
	if not _can_rest(f) and not (Scout.is_leader(f) and _scout.men_of(f).any(_can_rest)):
		return {"action": "suspend", "unit_id": int(f["id"])}
	_resting[int(f["id"])] = true
	return {}


func _next_to_walk(ready: Array) -> Dictionary:
	var first := {}
	var rank := INF
	for f: Dictionary in ready:
		var far := float(_plan.way_of(f)[Scout.idx_of(f)]) / 256.0
		if _has_to_flee(f):
			far -= 6000.0
		elif Scout.is_leader(f):
			far += -1000.0 if _column.goes_first(f, far) else 0.0 if _column.is_marching(f) else 1000.0
		elif _shields.is_relief_near(f):
			far -= 4000.0
		else:
			far -= 1000.0 * _shields.use_of(f)
		if _waiting.has(int(f["id"])):
			far += 5000.0 + 5000.0 * _waiting[int(f["id"])]
		if far < rank:
			rank = far
			first = f
	return first


## Whether a leader may be killed where he stands and can get out of the enemies' reach: he goes before anybody else takes
## the place.
func _has_to_flee(f: Dictionary) -> bool:
	var le := int(f["le"])
	if not Scout.is_leader(f) or _worth.dangers.losses(f, Scout.cell_of(f), le) < LIKELY * le:
		return false
	return _scout.range_of(f).keys().any(func(idx: int) -> bool:
		var cell := DogState.idx_to_xy(idx)
		return not _scout.is_threatened(idx) and _scout.st.in_bounds(cell.x, cell.y) and _scout.st.get_occ(cell.x, cell.y) == 0)


func _best_cell(f: Dictionary) -> Vector2i:
	var walker := _walker_of(f)
	var to := Scout.cell_of(f)
	var best := _on_the_way(walker, Scout.idx_of(f)) + _at_the_end(walker, to, _worth.le_after_rest(f)) + _worth.rest(f)
	has_made_room = _strikes.is_relief_near(f) or not walker.is_leader and _shields.is_relief_near(f)
	if has_made_room:
		best -= STEPS_BACK * walker.step + _shields.guard(f, to, walker.wards)
		walker.wards = []
	for idx: int in _scout.range_of(f):
		var cell := DogState.idx_to_xy(idx)
		if not _scout.st.in_bounds(cell.x, cell.y) or _scout.st.get_occ(cell.x, cell.y) != 0:
			continue
		var score := _on_the_way(walker, idx)
		# Most cells lead nowhere: what else there is to them need not be known.
		if score + walker.most <= best + GAIN:
			continue
		score += _at_the_end(walker, cell, int(f["le"]))
		if score > best + GAIN:
			best = score
			to = cell
	return to


func _walker_of(f: Dictionary) -> Walker:
	var walker := Walker.new()
	walker.figure = f
	walker.is_leader = Scout.is_leader(f)
	walker.way = _plan.way_of(f)
	walker.room = _column.room_before(f)
	walker.step = (_temper.step_leader if walker.is_leader else _temper.step_unit) * (1.0 - LIMP * _worth.weakness(int(f["le"])) * _worth.boldness())
	if _plan.is_escort(f):
		walker.step *= _temper.escort
	elif _plan.is_runner(f):
		walker.step *= 1.0 + URGENCY * (1.0 - _worth.patience())
	if walker.is_leader:
		walker.middle = 0.0 if _plan.goes_ahead(f) else _middle(f, walker.way)
		for man: Dictionary in _scout.men_of(f):
			walker.men.append(man)
			walker.most += _worth.healing(man, Worth.REST_OF_MAN) * _worth.boldness()
	else:
		walker.wards = _shields.wards_of(f)
		walker.most = walker.wards.reduce(func(sum: float, lead: Dictionary) -> float: return sum + _shields.side_of(lead), _worth.healing(f, Worth.REST_OF_MAN))
	return walker


## What a cell is worth as a place on the way to the goal, and for the ground.
func _on_the_way(walker: Walker, idx: int) -> float:
	if _plan.errands.is_barred(idx) or _huddle.reserved().has(idx):
		return -TABOO
	var score := -_far(walker, idx) * walker.step - (LANE if _column.is_in_the_way(walker.figure, idx) else 0.0)
	var at := DogState.idx_to_xy(idx)
	return score + 0.25 * _scout.eng.terrain_mod(walker.figure, at.x, at.y)


## How far it is from a cell to the goal; whoever has to keep away from it is as far from the edge of that room.
static func _far(walker: Walker, idx: int) -> float:
	var far := float(mini(walker.way[idx], 1 << 20)) / 256.0
	return 2.0 * walker.room - far if far < walker.room else far


## What it is worth to stand on a cell at the end of the round, with so many LE, wherever it leads: `walker.most` at best.
func _at_the_end(walker: Walker, at: Vector2i, le: int) -> float:
	var f := walker.figure
	var score := -_worth.danger(f, at, le) - _worth.doom(f, DogState.cell_idx(at.x, at.y))
	if not walker.is_leader:
		return score + _company(f, at) + _shields.guard(f, at, walker.wards)
	var idx := DogState.cell_idx(at.x, at.y)
	var far := _far(walker, idx)
	score += _care(walker, at) - DARK * _steps_in_the_dark(walker, idx) * _worth.boldness()
	return score if _column.goes_first(f, far) or _worth.is_dashing(f) else score - _haste(walker, idx, far)


## What the leader of a man means for a cell: beside him he gets two LE back every round, too far away he lacks orders.
func _company(f: Dictionary, at: Vector2i) -> float:
	var lead := _scout.st.get_owner_leader(f)
	var away := Vector2i(absi(at.x - int(lead["x"])), absi(at.y - int(lead["y"])))
	var score := 0.0
	if int(lead["le"]) <= 0:
		return score
	if away.x + away.y == 1:
		score += _worth.healing(f, Worth.REST_OF_MAN)
	if int(lead["x"]) > 0 and not _column.is_in_command(lead, at):
		score -= (0.0 if _plan.is_held_up(lead) else _temper.out_of_command) + (away.x + away.y) * 0.4
	return score


## How many of the next steps of a leader's way from a cell nobody can see.
func _steps_in_the_dark(walker: Walker, idx: int) -> int:
	var ahead := Ways.path(walker.way, idx).slice(0, VIEW)
	for i in ahead.size():
		var at := DogState.idx_to_xy(ahead[i])
		if _scout.st.is_fogged(at.x, at.y):
			return ahead.size() - i
	return 0


## What a leader does for his wounded men by standing beside them.
func _care(walker: Walker, at: Vector2i) -> float:
	var score := 0.0
	for man: Dictionary in walker.men:
		if absi(at.x - int(man["x"])) + absi(at.y - int(man["y"])) == 1:
			score += _worth.healing(man, Worth.REST_OF_MAN) * _worth.boldness()
	return score


## What it costs a leader to go before his men, unless he is the one to do so, and before the other leaders.
func _haste(walker: Walker, idx: int, far: float) -> float:
	var ahead := 0
	for man: Dictionary in walker.men:
		if int(man["x"]) > 0 and _column.far_after(man, walker.way) > walker.way[idx] + 512:
			ahead += 1
	var alone := maxf(_temper.alone, _temper.together) if _plan.is_runner(walker.figure) else _temper.alone
	if _column.is_champion(walker.figure):
		ahead = 0
	return 1.5 * ahead * (1.0 if not _scout.foes.is_empty() else 0.3) + alone * _worth.endurance() * maxf(0.0, walker.middle - far)


## How far the other leaders are from the goal of this one at the end of the round, on average; 0 without others.
func _middle(f: Dictionary, way: PackedInt32Array) -> float:
	var sum := 0.0
	var count := 0
	for lead: Dictionary in _scout.own():
		if Scout.is_leader(lead) and lead != f and not _plan.groups.stays(lead) and way[Scout.idx_of(lead)] < Ways.FAR:
			sum += _column.far_after(lead, way) / 256.0
			count += 1
	return sum / count if count > 0 else 0.0
