## A player: says what to do next in the player's round, one order after the other, with the knowledge a player has
## (Scout.gd). It takes the fight or spell that is worth most (Strikes.gd, Worth.gd); when none is worth it, the wounded
## withdraw and rest and the others go where the mission wants them (Plan.gd, March.gd).
##
## An order takes up to a fifth of a second of thought: begin() and think() do it in pieces, next() at once. Rehearsal.gd
## lets it play whole rounds.
extends RefCounted

const Column := preload("res://src/play/Column.gd")
const Errands := preload("res://src/play/Errands.gd")
const Goals := preload("res://src/play/Goals.gd")
const Huddle := preload("res://src/play/Huddle.gd")
const March := preload("res://src/play/March.gd")
const Past := preload("res://src/play/Past.gd")
const Plan := preload("res://src/play/Plan.gd")
const Scout := preload("res://src/play/Scout.gd")
const Shields := preload("res://src/play/Shields.gd")
const Strikes := preload("res://src/play/Strikes.gd")
const Temper := preload("res://src/play/Temper.gd")
const Worth := preload("res://src/play/Worth.gd")

## After so many rounds in which no enemy has fallen nothing is going to happen any more; after fewer when there is no way
## to the goal.
const ENDLESS := 100
const ENDLESS_WITHOUT_WAY := 20

var _eng: DogEngine
var _temper: Temper
var _scout: Scout
var _worth: Worth
var _shields: Shields
var _strikes: Strikes
var _plan: Plan
var _column: Column
var _huddle: Huddle
var _march: March
## What is remembered of the rounds before this one.
var _memory := fresh()
## The attack that follows the walk just ordered: [figure, target].
var _follow_up: Array = []
## What is still to be thought about before the order is found, and the best one so far.
var _thoughts: Array = []
var _order := {}
var _best := 0.0
## Who can still do something.
var _ready: Array = []
## Whether no fight has been worth it and they are walking now: then the fights are not thought about again until
## something new comes into sight, somebody makes room for a stronger one or all have walked.
var _is_marching := false
var _have_walked := false


func _init(engine: DogEngine, temper := Temper.new()) -> void:
	_eng = engine
	_temper = temper
	_scout = Scout.new(engine, temper.wait, temper.detour)
	_worth = Worth.new(temper, _scout)
	_plan = Plan.new(temper, _scout)
	_column = Column.new(temper, _scout, _plan)
	_shields = Shields.new(temper, _scout, _worth, _plan)
	_strikes = Strikes.new(temper, _scout, _worth, _shields, _plan)
	_huddle = Huddle.new(temper, _scout, _worth)
	_march = March.new(temper, _scout, _worth, _shields, _strikes, _plan, _column, _huddle)


## What somebody remembers who has seen nothing of a battle yet.
static func fresh() -> Dictionary:
	return {"events": Goals.FRESH}.merged(Past.FRESH)


## What the player remembers after a round; recall() gives it back to another one.
func memory() -> Dictionary:
	return {"events": _scout.goals.memory()}.merged(_scout.past.memory())


## The same in the middle of a round, for somebody who goes on from there: what he remembered when it began, and whether
## there has been a fight in it.
func memory_midway() -> Dictionary:
	return _memory.merged({"events": _scout.goals.memory(), "is_fighting": _scout.past.has_fought}, true)


func recall(memory_of_another: Dictionary) -> void:
	_memory = memory_of_another
	_scout.goals.recall(memory_of_another["events"])
	_scout.past.recall(memory_of_another)


## What stands between the player and his goal for somebody who comes to `engine` with such a memory.
static func errands_for(engine: DogEngine, memory_of_him: Dictionary) -> Errands:
	var commander: RefCounted = new(engine)
	commander.recall(memory_of_him)
	commander._scout.look()
	return commander._plan.errands


## Why the player can only go round in circles from now on: "no_way" to the goal, unless he hides and lets the enemies come,
## or a "standstill"; "" as long as there is hope.
static func hopeless(engine: DogEngine, memory_of_him: Dictionary) -> String:
	var rounds := int(memory_of_him["standstill"])
	if rounds >= ENDLESS_WITHOUT_WAY and not memory_of_him["formation"].has("haven") and errands_for(engine, memory_of_him).is_trapped():
		return "no_way"
	return "standstill" if rounds >= ENDLESS else ""


## Whether somebody lacks a promotion (Temper.pupil_rank) and all the enemies who are left could not teach him enough.
static func is_held_back(engine: DogEngine, temper: Temper) -> bool:
	var st := engine.state
	var pupil := st.get_entity(int(temper.pupil)) if temper.pupil_rank > 0.0 else {}
	if pupil.is_empty() or Worth.rank_of(pupil) >= int(temper.pupil_rank):
		return false
	var points := int(pupil["xp"])
	for foe: Dictionary in st.entities.values() if not st.level_won else []:
		if int(foe["le"]) > 0 and not st.is_allied_to_player(foe):
			points += Worth.points_for(st, foe)
	return points < int(pupil["xp_threshold"])


## The next order as an action of AgentBridge.act(); {"action": "end_turn"} when nobody has anything left to do.
func next() -> Dictionary:
	begin()
	while not think():
		pass
	return order()


## Whether the groups let the enemies come to them now.
func is_waiting() -> bool:
	return _scout.is_waiting()


func is_done() -> bool:
	return _thoughts.is_empty()


## The order think() has found.
func order() -> Dictionary:
	return _order


## The attack a walk is made for that has just been ordered, {} when it is made for its own sake.
func order_after_walk() -> Dictionary:
	return {} if _follow_up.is_empty() else {"action": "attack", "attacker_id": _follow_up[0], "defender_id": _follow_up[1]}


## Thinks one piece further; true when the order is found.
func think() -> bool:
	if not _thoughts.is_empty():
		(_thoughts.pop_front() as Callable).call()
	return _thoughts.is_empty()


## Begins to think about the next order.
func begin() -> void:
	if _scout.begin_round():
		_march.begin_round()
		_huddle.begin_round()
		_follow_up = []
		_is_marching = false
	_best = _temper.enough
	_order = _attack_after_walk()
	if not _order.is_empty():
		_thoughts = []
		return
	_ready = _scout.own().filter(func(f: Dictionary) -> bool: return int(f["acted"]) == 0)
	_thoughts = [_survey]


func _survey() -> void:
	var known := _scout.known()
	_thoughts = _scout.survey()
	_worth.forget()
	_shields.forget()
	_strikes.forget()
	_plan.forget()
	_column.forget()
	_thoughts.append_array(_huddle.survey())
	if _is_marching and _scout.known() == known:
		_thoughts.append(_rest_or_walk)
	else:
		_weigh_strikes()


func _weigh_strikes() -> void:
	_is_marching = false
	_have_walked = false
	_thoughts.append_array(_ready.map(func(f: Dictionary) -> Callable: return _weigh_strike.bind(f)))
	_thoughts.append(_rest_or_walk)


## The attack a walk was made for, or the best of those it has opened; {} when none waits or is worth it.
func _attack_after_walk() -> Dictionary:
	var pair := _follow_up
	_follow_up = []
	var id := _eng.state.post_move_attack_eid
	if id <= 0:
		return {}
	if pair.size() == 2 and id == pair[0] and _eng.attackable_targets(id).has(pair[1]):
		return _attack(id, pair[1])
	var f := _eng.state.get_entity(id)
	var best := _strikes.best_fight(f, {Scout.idx_of(f): true})
	return _attack(id, best["target"]) if not best.is_empty() and best["score"] > 0.0 else {}


## The best spell or fight of a figure becomes the order when it beats that of the others.
func _weigh_strike(f: Dictionary) -> void:
	if _worth.is_dashing(f) or Scout.is_leader(f) and _huddle.has_place(f) and not _huddle.is_in_place(f):
		return
	var spell := _strikes.best_spell(f) if Scout.is_leader(f) else {}
	if not spell.is_empty() and spell["score"] > _best:
		_best = spell["score"]
		_order = spell["order"]
		_follow_up = []
	if _plan.is_feinting():
		return
	var id := int(f["id"])
	var fight := _strikes.best_fight(f, _free_cells(f))
	if fight.is_empty() or fight["score"] <= _best:
		return
	_best = fight["score"]
	var is_there: bool = fight["from"] == Scout.cell_of(f)
	_order = _attack(id, fight["target"]) if is_there else March.walk(id, fight["from"])
	_follow_up = [] if is_there else [id, fight["target"]]


## Where a figure can fight from: not where somebody has to pass who is nearly at his goal, or where somebody hides.
func _free_cells(f: Dictionary) -> Dictionary:
	if _huddle.has_place(f):
		return _huddle.cells_for(f)
	var lane := _column.lane_before(f).merged(_huddle.reserved())
	var cells := _scout.range_of(f)
	if lane.is_empty():
		return cells
	var free := {}
	for idx: int in cells:
		if not lane.has(idx):
			free[idx] = true
	return free


func _attack(id: int, target: int) -> Dictionary:
	_remember_fight(target)
	return {"action": "attack", "attacker_id": id, "defender_id": target}


## Whoever strikes somebody fights; not against a man who has lost his leader: he only stands there.
func _remember_fight(target: int) -> void:
	if _scout.is_led(_eng.state.get_entity(target)):
		_scout.past.has_fought = true


## Whom a blow or a spell is aimed at.
func _target_of(order: Dictionary) -> int:
	return int(order["defender_id"]) if order.has("defender_id") else _eng.state.get_occ(int(order["x"]), int(order["y"]))


func _rest_or_walk() -> void:
	if not _order.is_empty():
		_remember_fight(_target_of(_order) if _follow_up.is_empty() else _follow_up[1])
		return
	_is_marching = true
	_march.let_rest(_ready)
	var walkers := _ready.filter(func(f: Dictionary) -> bool: return not _march.is_resting(f))
	_thoughts = walkers.map(func(f: Dictionary) -> Callable: return _plan.way_of.bind(f))
	_thoughts.append(_walk)


func _walk() -> void:
	_order = _march.next(_ready)
	if _order.is_empty():
		_thoughts = [_walk]
	elif str(_order["action"]) == "move":
		_have_walked = true
		_is_marching = not _march.has_made_room
	elif _have_walked and str(_order["action"]) != "suspend":
		_order = {}
		_weigh_strikes()
