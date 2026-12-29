## The agent API (AgentAPI.gd) for scripts in the page of the game: window.morgan, made by web/agent.js.
extends Node

const AgentAPI := preload("res://src/app/AgentAPI.gd")
const AgentPlay := preload("res://src/app/AgentPlay.gd")

## What JavaScript calls lives as long as the game keeps it.
static var _receive: JavaScriptObject = null

var _api: AgentAPI
var _page: JavaScriptObject
## Requests that take a while: their number -> what is called once per frame until it gives the answer.
var _jobs := {}


func setup(api: AgentAPI) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_api = api
	_page = JavaScriptBridge.get_interface("morgan")
	if _page == null:
		return
	_receive = JavaScriptBridge.create_callback(func(args: Array) -> void: _take(int(args[0]), str(args[1]), str(args[2]), str(args[3])))
	_page.join(_receive, FileAccess.get_file_as_string(AgentPlay.TOOL_FILE))


func _take(number: int, method: String, target: String, body: String) -> void:
	var answer := _api.handle_local(method, target, body)
	if answer.has("job"):
		_jobs[number] = answer["job"]
	else:
		_send(number, answer)


func _process(_dt: float) -> void:
	for number: int in _jobs.keys():
		var answer: Dictionary = (_jobs[number] as Callable).call()
		if not answer.is_empty():
			_jobs.erase(number)
			_send(number, answer)


func _send(number: int, answer: Dictionary) -> void:
	_page.answer(number, (answer["body"] as PackedByteArray).get_string_from_utf8())
