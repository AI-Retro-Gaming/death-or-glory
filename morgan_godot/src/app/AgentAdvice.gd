## The built-in player as the adviser of a program that gives single orders ({"action": "advise"} of AgentAPI.gd): a few
## times in a mission, as often as a language model may ask it in the game (ModelSettings.gd).
extends "res://src/app/AppPart.gd"

const Adviser := preload("res://src/model/Adviser.gd")

## So long it thinks in every picture, milliseconds.
const THINKING := 8.0

var _adviser: Adviser = null
var _mission := ""
## The rounds of this mission in which it has been asked.
var _rounds: Array = []


## Returns what is called in every frame until it gives the answer.
func begin() -> Callable:
	if main.bridge.waiting_for() != "play":
		return _refuse.bind("advise is for the player's round (waiting_for is \"play\")")
	_turn_to_mission()
	if _rounds.size() >= _most():
		return _refuse.bind("No advice left in this mission")
	if _adviser.is_busy():
		return _refuse.bind("The adviser is still thinking about the last request")
	_rounds.append(eng.state.round_num)
	_adviser.ask()
	return _think.bind(main.bridge.last_seq)


func _most() -> int:
	return main.model_service.settings.advice


## Another mission, or this one again from its beginning: it can be asked as often as before.
func _turn_to_mission() -> void:
	var mission := "%s/%d" % [session.campaign.id, eng.state.level]
	if mission != _mission or not _rounds.is_empty() and eng.state.round_num < _rounds.back():
		_mission = mission
		_rounds = []
		_adviser = Adviser.new(eng)


func _think(last_event: int) -> Dictionary:
	if main.bridge.waiting_for() != "play" or main.bridge.last_seq != last_event:
		_adviser = Adviser.new(eng)
		return _refuse("The battle has gone on while the adviser was thinking")
	_adviser.think(THINKING)
	var advice := _adviser.take()
	if advice.is_empty():
		return {}
	return {"ok": true, "orders": advice["steps"].map(_order), "lost": advice["lost"], "won": advice["won"], "leaders_le": advice["leaders"],
		"advice_left": _most() - _rounds.size(), "app": main.bridge.status()}


## An order as POST /api/act takes it, and what it is for.
static func _order(step: Dictionary) -> Dictionary:
	return step["order"].merged({"why": step["step"]})


func _refuse(why: String) -> Dictionary:
	return {"ok": false, "error": why, "app": main.bridge.status()}
