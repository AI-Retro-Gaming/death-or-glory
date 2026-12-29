## An assistant program of the player plays: it calls the game as one of its tools (POST /api/play of AgentAPI.gd,
## tools/mcp_server.py, window.morgan.play() in the browser). A call hands in the answer to a question and is answered with
## the next one. They are the questions a language model gets in the game (ModelPlayer.gd), and a person watches as well.
extends "res://src/app/AppPart.gd"

const ModelInbox := preload("res://src/model/ModelInbox.gd")
const WatchMode := preload("res://src/app/WatchMode.gd")

## The description of the tool, for everybody who offers it: name, title, description, inputSchema.
const TOOL_FILE := "res://data/play_tool.json"
## So long a call waits for the next question, seconds, unless it says otherwise: many programs give up after a minute.
const WAIT := 45.0
const LONGEST_WAIT := 600.0
## What makes a call an answer, and what else it can say.
const ANSWER := ["say", "reply", "ask", "orders", "end", "repeat", "notes", "remember", "forget"]
const WISHES := ["speed", "wait", "rules"]

const HOW := """
HOW YOU ANSWER HERE
You do not write the JSON object: call "play" again with its fields as parameters. You get the next question as soon as the game has come to it. When the game is still showing what has happened, you are told so: call "play" without parameters to wait on. These rules, the description of a mission and your lessons are told once; "rules": true tells them again."""
const NOT_ASKED := "YOUR ANSWER HAS NOT BEEN USED: no question was open."
const BUSY := "NO QUESTION YET: the game is still showing something, a story or what has been ordered and what came of it. Call \"play\" without parameters to wait on."
const PAUSED := "NO QUESTION YET: the person in front of the game has paused it. Call \"play\" without parameters to wait on."
const STUCK := "THE GAME STANDS STILL: \"%s\" Ask the person in front of it; the next call goes on."
const OVER := "YOU DO NOT PLAY ANY MORE: the person in front of the game has taken over, or the game has come to its end. Go on only when the person wants that: the next call takes over again, on the title screen with a new game."

var _inbox: ModelInbox = null
## What the program has certainly read, because it has answered: rules, mission and lessons are not told again.
var _known: Array = []
## The program has been told that the game stands still.
var _has_told_stuck := false


## Why a call cannot be carried out, "" when nothing speaks against it.
static func refusal(request: Dictionary) -> String:
	for key: String in request:
		if not key in ANSWER and not key in WISHES:
			return "Unknown parameter: %s. There are: %s" % [key, ", ".join(ANSWER + WISHES)]
	if request.has("speed") and not request["speed"] in WatchMode.SPEEDS:
		return "\"speed\" must be one of %s" % str(WatchMode.SPEEDS)
	if request.has("wait") and not (request["wait"] is float and request["wait"] >= 0.0 and request["wait"] <= LONGEST_WAIT):
		return "\"wait\" must be a number of seconds up to %d" % int(LONGEST_WAIT)
	if request.has("rules") and not request["rules"] is bool:
		return "\"rules\" must be true or false"
	return ""


## One call. Returns what is called in every frame until it gives the answer: {"ok", "kind", "text"} or {"ok", "error"}.
func begin(request: Dictionary) -> Callable:
	var why := refusal(request)
	if not why.is_empty():
		return func() -> Dictionary: return {"ok": false, "error": why}
	if _inbox != null and not _is_playing():
		return _end
	if request.has("speed"):
		main.watch.set_speed(request["speed"])
	if _inbox == null:
		_inbox = ModelInbox.new()
		_known = []
		main.watch.start_model(_inbox, main.model_service.settings.advice)
	elif _has_told_stuck and main.watch.info()["stuck"]:
		main.watch.pause(false)
	_has_told_stuck = false
	var remark := ""
	if ANSWER.any(func(key: String) -> bool: return request.has(key)):
		remark = "" if _hand_in(request) else NOT_ASKED
	if request.get("rules", false):
		_known = []
	return _next.bind(Time.get_ticks_msec() + int(request.get("wait", WAIT) * 1000.0), remark)


func _is_playing() -> bool:
	return main.watch.is_asking(_inbox)


func _hand_in(answer: Dictionary) -> bool:
	if not _inbox.is_busy():
		return false
	_known = _lasting(_inbox.question())
	_inbox.answer(JSON.stringify(answer))
	return true


func _next(end: int, remark: String) -> Dictionary:
	if not _is_playing():
		return _end()
	var watch: Dictionary = main.watch.info()
	if _inbox.is_busy():
		return _tell("question", remark, _new_parts(_inbox.question()))
	if watch["stuck"]:
		_has_told_stuck = true
		return _tell("stuck", remark, [STUCK % watch["text"]])
	if Time.get_ticks_msec() >= end:
		return _tell("busy", remark, [PAUSED if watch["paused"] else BUSY])
	return {}


func _end() -> Dictionary:
	_inbox = null
	return _tell("over", "", [OVER])


static func _tell(kind: String, remark: String, parts: Array) -> Dictionary:
	return {"ok": true, "kind": kind, "text": "\n\n".join(([] if remark.is_empty() else [remark]) + parts)}


## What stays the same from question to question: the rules, the mission and what has been learned.
static func _lasting(question: Dictionary) -> Array:
	return [question["rules"] + HOW] + question["texts"].slice(0, -1)


func _new_parts(question: Dictionary) -> Array:
	return _lasting(question).filter(func(part: String) -> bool: return not part in _known) + question["texts"].slice(-1)
