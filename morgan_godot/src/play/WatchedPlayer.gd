## Somebody who plays while a person watches (src/app/WatchMode.gd): the built-in player (AutoPlayer.gd), a program
## (ProgramPlayer.gd) or a language model (src/model/ModelPlayer.gd). What is not said here differently is as for one who
## knows at once what to do.
extends RefCounted


## A mission begins, after so many tries that have failed.
func begin_mission(_tries: int) -> void:
	pass


## Thinks for so many milliseconds, if there is something to find out.
func think(_milliseconds: float) -> void:
	pass


## The next command for AgentBridge.act(), when the game waits for this (AgentBridge.waiting_for); {} while there is none.
## It can bring its own words: "say" what is done, "plan" what for.
func next(_waiting_for: String) -> Dictionary:
	return {}


## The same while the game is paused: he can hear and think, but no command is wanted.
func listen(_waiting_for: String) -> void:
	pass


## The game has carried out a command, or has not.
func answered(_order: Dictionary, _answer: Dictionary) -> void:
	pass


## What an order of the battle to a figure is for (Purpose.gd), {} when nobody knows.
func purpose(_order: Dictionary, _figure: int) -> Dictionary:
	return {}


## Why it is better to begin the mission again (a key of RetryWords.GIVEN_UP), "" when it is not.
func given_up() -> String:
	return ""


## Whether a lost mission begins again by itself, and one in which a hero has fallen.
func tries_again() -> bool:
	return true


func spares_heroes() -> bool:
	return false


## What keeps him from playing on until the person who watches has seen to it, "" when nothing does. go_on(): that has
## happened.
func trouble() -> String:
	return ""


func go_on() -> void:
	pass


## What he does as long as there is no command, and what else there is to know about him, in the language of the game.
func pastime() -> String:
	return "Thinking…" if Loc.is_english() else "Überlegt…"


func note() -> String:
	return ""


## Whether the person who watches can talk to him (src/model/Chat.gd).
func talks() -> bool:
	return false


## Whether he waits for something that takes a while.
func is_thinking() -> bool:
	return false


## Something else is on screen now (a loaded game): what he was about to do is void.
func forget() -> void:
	pass


## He does not play any more.
func leave() -> void:
	pass
