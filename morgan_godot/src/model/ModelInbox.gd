## Hands the questions of ModelPlayer.gd to somebody who comes for them, instead of asking a service: the same functions
## as ModelService.gd for the player, question() and answer() for the other side (src/app/AgentPlay.gd).
extends RefCounted

## {"rules", "texts"} as they were asked, {} when nothing is asked.
var _question := {}
var _answer := {}


func ask(rules: String, texts: Array) -> void:
	_question = {"rules": rules, "texts": texts}
	_answer = {}


func is_busy() -> bool:
	return not _question.is_empty()


func take() -> Dictionary:
	var out := _answer
	_answer = {}
	return out


func cancel() -> void:
	_question = {}
	_answer = {}


func question() -> Dictionary:
	return _question


## The text that a model would have answered.
func answer(text: String) -> void:
	_question = {}
	_answer = {"text": text}
