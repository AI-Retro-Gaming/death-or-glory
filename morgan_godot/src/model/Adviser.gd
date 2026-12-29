## The built-in player as an adviser of somebody else who plays: what it would do with the rest of the round and why, tried
## out once on a copy of the battle, with dice of its own.
extends RefCounted

const AutoPlayer := preload("res://src/play/AutoPlayer.gd")
const Orders := preload("res://src/play/Orders.gd")
const Purpose := preload("res://src/play/Purpose.gd")
const Rehearsal := preload("res://src/play/Rehearsal.gd")
const Scout := preload("res://src/play/Scout.gd")

## The built-in player itself: it can also take over.
var player: AutoPlayer
var _eng: DogEngine
var _is_asked := false
var _rehearsal: Rehearsal = null
var _purpose: Purpose = null
var _steps: Array = []
var _advice := {}


func _init(engine: DogEngine) -> void:
	_eng = engine
	player = AutoPlayer.new(engine)


func begin_mission(tries: int) -> void:
	player.begin_mission(tries)
	_is_asked = false
	_rehearsal = null
	_advice = {}


## Looks round at the beginning of a round, so that it knows what has happened when it is asked.
func look_on() -> void:
	player.look_on()


## What to do from here on? think() finds out, take() tells.
func ask() -> void:
	player.look_on()
	_is_asked = true
	_rehearsal = null
	_steps = []


func is_busy() -> bool:
	return _is_asked


func think(milliseconds: float) -> void:
	if not _is_asked:
		return
	if _rehearsal == null:
		player.think(milliseconds)
		if not player.next("play").is_empty():
			_begin_rehearsal()
		return
	var end := Time.get_ticks_usec() + milliseconds * 1000.0
	while Time.get_ticks_usec() < end:
		if _rehearsal.play():
			_finish()
			return


## {"steps": [{"order", "step", "foe"}] as Purpose.gd explains them, "lost" and "won": the ids of the figures of both sides
## that have fallen, "leaders": id -> LE of the own leaders afterwards}, once; {} before.
func take() -> Dictionary:
	var out := _advice
	_advice = {}
	return out


func _begin_rehearsal() -> void:
	_rehearsal = player.rehearse(randi())
	_rehearsal.witness = _note
	_purpose = Purpose.new(_rehearsal.eng)


func _note(order: Dictionary, next: Dictionary, is_waiting: bool) -> void:
	if str(order["action"]) != "end_turn":
		_steps.append({"order": order}.merged(_purpose.of(order, Orders.figure_of(order), next, is_waiting)))


func _finish() -> void:
	var after := _rehearsal.eng.state
	_advice = {"steps": _steps, "lost": [], "won": [], "leaders": {}}
	for f: Dictionary in _eng.state.entities.values():
		if not Scout.is_there(f):
			continue
		var then := after.get_entity(int(f["id"]))
		var is_own := int(_eng.state.get_owner_leader(f).get("faction", 2)) == 0
		if int(then.get("le", 0)) <= 0:
			(_advice["lost"] if is_own else _advice["won"]).append(int(f["id"]))
		elif is_own and Scout.is_leader(f):
			_advice["leaders"][int(f["id"])] = int(then["le"])
	_is_asked = false
	_rehearsal = null
	_purpose = null
