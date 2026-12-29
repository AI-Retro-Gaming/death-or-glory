## A round played through by one character of the player (Temper.gd), on an engine nobody else plays on: the orders it
## gives until the computer has had its turn, and what it remembers then.
extends RefCounted

const Commander := preload("res://src/play/Commander.gd")
const Orders := preload("res://src/play/Orders.gd")
const Quartermaster := preload("res://src/play/Quartermaster.gd")
const Temper := preload("res://src/play/Temper.gd")

## More orders than a round can have.
const MOST_ORDERS := 200

var eng: DogEngine
var orders: Array = []
## Is told each order before it is carried out, with the one that follows a walk ({} without one) and whether the groups wait
## for the enemies.
var witness := Callable()
var _commander: Commander
var _quartermaster: Quartermaster
var _is_over := false


## `memory`: what the player remembers of the rounds before (Commander.memory).
func _init(engine: DogEngine, temper: Temper, memory: Dictionary) -> void:
	eng = engine
	eng.plays_in_pieces = true
	_commander = Commander.new(engine, temper)
	_commander.recall(memory)
	_quartermaster = Quartermaster.new(engine, temper)
	_commander.begin()


## Plays one piece further; true when the round is over.
func play() -> bool:
	if eng.is_in_turn():
		eng.go_on()
		_look_on()
	elif not _is_over and _commander.think():
		_carry_out(_commander.order())
	return _is_over


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and eng != null and eng.is_in_turn():
		eng.give_up_turn()


func memory() -> Dictionary:
	return _commander.memory()


func _carry_out(order: Dictionary) -> void:
	if witness.is_valid():
		witness.call(order, _commander.order_after_walk(), _commander.is_waiting())
	if str(order["action"]) == "end_turn":
		orders.append(order)
		eng.end_turn()
		_look_on()
		return
	if not bool(Orders.carry_out(eng, order)["ok"]):
		order = {"action": "suspend", "unit_id": Orders.figure_of(order)}
		Orders.carry_out(eng, order)
	orders.append(order)
	Orders.promote(eng, _quartermaster.promote)
	_is_over = eng.levels.ended() or orders.size() >= MOST_ORDERS
	if not _is_over:
		_commander.begin()


## The computer has its turn. With every promotion in it it is played anew.
func _look_on() -> void:
	if not eng.is_in_turn():
		Orders.promote(eng, _quartermaster.promote)
		_is_over = not eng.is_in_turn()
