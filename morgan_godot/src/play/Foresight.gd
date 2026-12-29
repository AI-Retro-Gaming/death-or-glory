## Protects the heroes by trying out what may come. From the position the game is in, characters (Temper.gd) play on for
## some rounds on copies of the battle, several times each and with dice of their own: how those of the game will fall
## nobody knows. Who loses the fewest heroes and missions there gives the next orders, or who wins the mission when that is
## near. The one who plays already stays as long as nothing happens to him.
extends RefCounted

const Commander := preload("res://src/play/Commander.gd")
const Rehearsal := preload("res://src/play/Rehearsal.gd")
const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")

## So much a loss counts in the round that is on, in the next one and so on: the farther away it is, the more can still be
## done about it. A game goes on for so many rounds.
const WEIGHTS := [1.0, 0.7, 0.4]
## A lost mission counts as many fallen heroes.
const DEFEAT := 3.0
## A mission won without a loss makes up for as many.
const VICTORY := 1.0
## Who plays already is trusted after so many games without a loss. Otherwise all others play, too: so many of the best
## until each of them has played so many games.
const ENOUGH := 4
const WARNING := 2
const STAGES := [[99, 1], [5, 2], [3, 4], [2, 8]]
## Of somebody who has played few games it is not known yet how good he is: as if he had lost so much in one more.
const DOUBT := 0.25
## So long the game waits in a round, in milliseconds of thought: as long as nothing has happened, and when somebody has
## fallen or the mission can be won.
const PATIENCE := 2500.0
const PATIENCE_WITH_LOSS := 15000.0


## Somebody who may play, and how his games have gone.
class Prospect:
	var temper: Dictionary
	var games := 0
	var harm := 0.0
	## All orders of his first game, as a number.
	var course := 0

	func _init(who: Dictionary) -> void:
		temper = who

	func risk() -> float:
		return (harm + DOUBT) / (games + 1)


## The position, what the player remembers there and how many heroes had fallen before.
var _start: DogEngine
var _memory: Dictionary
var _fallen: int
## Who may play: the one who plays already, then the others.
var _prospects: Array = []
var _others: Array
var _are_all_called := false
## Whether somebody could be where the mission is won before the games end.
var _is_close: bool
## How often each leader has fallen, by id.
var _victims := {}
## The game that is being played, by whom and for how many rounds already; the dice each game begins with.
var _rehearsal: Rehearsal = null
var _who: Prospect = null
var _rounds := 0
var _seeds: Array = []


## `engine` stands where the next order is due; `tempers`: the one who plays already and all others.
func _init(engine: DogEngine, memory: Dictionary, tempers: Array) -> void:
	_start = engine.copy()
	_memory = memory
	_fallen = Scout.fallen_heroes(_start.state)
	_prospects = [Prospect.new(tempers[0])]
	_others = tempers.slice(1)
	_is_close = Commander.errands_for(_start, memory).is_close(WEIGHTS.size())
	var dice := RandomNumberGenerator.new()
	dice.seed = _mark(_start.state)
	for _i in STAGES[-1][1]:
		_seeds.append(dice.randi())
	_who = _next()


## A number for a position, whatever its dice are: the player must not know them.
static func _mark(st: DogState) -> int:
	return hash([st.level, st.round_num, st.entities.values().map(func(f: Dictionary) -> Array: return [f["x"], f["y"], f["le"]])])


func is_busy() -> bool:
	return _who != null


## Enough is known, or the game has waited for so many milliseconds in this round.
func is_ready(waited: float) -> bool:
	return not is_busy() or waited >= (PATIENCE if _is_content() else PATIENCE_WITH_LOSS)


## Who gives the next orders.
func best() -> Dictionary:
	return (_prospects[0] if _is_content() else _ranked().filter(func(who: Prospect) -> bool: return who.games > 0)[0]).temper


## Thinks one piece further.
func think() -> void:
	if _rehearsal == null:
		var game := _start.copy()
		game.state.rng.seed = _seeds[_who.games]
		_rounds = 0
		_rehearsal = Rehearsal.new(game, Temper.new(_who.temper), _memory)
	elif _rehearsal.play():
		_judge()


func _judge() -> void:
	var game := _rehearsal.eng
	var memory := _rehearsal.memory()
	var loss := _loss_in(game, memory)
	_rounds += 1
	if _who.games == 0:
		_who.course = hash([_who.course, _rehearsal.orders])
	if loss == 0.0 and _rounds < WEIGHTS.size() and not game.state.level_won:
		_rehearsal = Rehearsal.new(game, Temper.new(_who.temper), memory)
		return
	_who.harm += loss * WEIGHTS[_rounds - 1] - (VICTORY if game.state.level_won and loss == 0.0 else 0.0)
	_who.games += 1
	_rehearsal = null
	# Whoever plays like another one knows nothing better either.
	if _who.games == 1 and _prospects.any(func(other: Prospect) -> bool: return other != _who and other.games > 0 and other.course == _who.course):
		_prospects.erase(_who)
	_who = _next()


func _loss_in(game: DogEngine, memory: Dictionary) -> float:
	for f: Dictionary in game.state.entities.values():
		if Scout.is_leader(f) and int(f["faction"]) == 0 and int(f["le"]) <= 0 and int(_start.state.get_entity(int(f["id"])).get("le", 0)) > 0:
			_victims[int(f["id"])] = _victims.get(int(f["id"]), 0) + 1
	if game.state.game_over or closes_the_way(_start, _memory, game, memory):
		return DEFEAT
	return maxi(0, Scout.fallen_heroes(game.state) - _fallen)


## Whether the goal is out of reach since, because the ground has changed or because too little time is left.
static func closes_the_way(before: DogEngine, memory_before: Dictionary, after: DogEngine, memory_after: Dictionary) -> bool:
	if after.state.level_won or after.state.map_grid == before.state.map_grid and after.levels.last_round() == 0:
		return false
	var then := Commander.errands_for(before, memory_before)
	var now := Commander.errands_for(after, memory_after)
	return now.is_trapped() and not then.is_trapped() or now.is_too_late() and not then.is_too_late()


# ---------------------------------------------------------------- who plays next

## Whether the one who plays already may go on: nothing has happened to him, or he has won all his games when that can be
## done.
func _is_content() -> bool:
	return _is_as_good_as_can_be(_prospects[0])


func _is_as_good_as_can_be(who: Prospect) -> bool:
	return who.harm <= (-VICTORY * who.games if _is_close else 0.0)


## Who has to play another game, null when enough is known.
func _next() -> Prospect:
	var first: Prospect = _prospects[0]
	if first.games < (WARNING if first.harm > 0.0 else ENOUGH):
		return first
	if _is_content():
		return null
	if not _are_all_called:
		_call_the_others()
	if _prospects.size() == 1:
		return null
	var ranked := _ranked()
	if ranked[0].games >= ENOUGH and _is_as_good_as_can_be(ranked[0]):
		return null
	# Nobody wins and nobody falls: then it is not that near.
	if _is_close and ranked.all(func(who: Prospect) -> bool: return who.games > 0 and who.harm >= 0.0) and _prospects[0].harm == 0.0:
		return null
	for stage: Array in STAGES:
		for who: Prospect in ranked.slice(0, stage[0]):
			if who.games < stage[1]:
				return who
	return null


## The least risk first, and of the same the one who was there first.
func _ranked() -> Array:
	var ranked := _prospects.duplicate()
	ranked.sort_custom(func(a: Prospect, b: Prospect) -> bool:
		return a.risk() < b.risk() if a.risk() != b.risk() else _prospects.find(a) < _prospects.find(b))
	return ranked


## First those who run to the goal when it is near. When something has happened, too, those who keep the leader out of harm
## who falls most often, then the other characters.
func _call_the_others() -> void:
	_are_all_called = true
	var everybody := [_prospects[0].temper] + _others
	if _is_close:
		for temper: Dictionary in everybody.slice(0, 2):
			_prospects.append(Prospect.new(temper.merged({"dash": 1.0}, true)))
	if _prospects[0].harm <= 0.0:
		return
	if not _victims.is_empty():
		var most: int = _victims.keys().reduce(func(a: int, b: int) -> int: return b if _victims[b] > _victims[a] else a)
		for temper: Dictionary in everybody.slice(0, 2):
			_prospects.append(Prospect.new(temper.merged({"spared": most}, true)))
	for temper: Dictionary in _others:
		_prospects.append(Prospect.new(temper))
