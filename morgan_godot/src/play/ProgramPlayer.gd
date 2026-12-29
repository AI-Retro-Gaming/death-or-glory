## A program plays through the agent API (AgentAPI.gd): its command waits here until the watch mode takes it.
extends "res://src/play/WatchedPlayer.gd"

## The command that has been asked for, and where its answer goes: {"command", "answer"}.
var _ticket := {}


## Returns a ticket: it gets an "answer" when the command has been shown and carried out.
func ask(command: Dictionary) -> Dictionary:
	_ticket = {"command": command}
	return _ticket


## A program decides itself when to begin again.
func tries_again() -> bool:
	return false


## The next command; {} while there is none.
func next(_waiting_for: String) -> Dictionary:
	return {} if _ticket.is_empty() or _ticket.has("answer") else _ticket["command"]


func answered(_order: Dictionary, answer: Dictionary) -> void:
	_ticket["answer"] = answer
