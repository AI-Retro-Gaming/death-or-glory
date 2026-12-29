## The agent API (AgentAPI.gd) for the game in a browser: a page cannot listen on a port, so it fetches the requests from
## the server it came from (tools/play_server.py) and brings the answers back there, one at a time. Only when its address
## asks for it: index.html?agent.
extends Node

const AgentAPI := preload("res://src/app/AgentAPI.gd")

## Seconds until the server is asked again after it has not answered.
const RETRY := 1.0

var _api: AgentAPI
var _http := HTTPRequest.new()
var _server := ""
var _request_id := 0
## The request takes a while: called once per frame until it returns the answer (AgentAPI.handle_request).
var _job := Callable()


static func is_wanted() -> bool:
	return OS.has_feature("web") and bool(JavaScriptBridge.eval("new URLSearchParams(location.search).has('agent')"))


func setup(api: AgentAPI) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_api = api
	_api.in_use = true
	add_child(_http)
	_http.request_completed.connect(_on_answered)
	_server = str(JavaScriptBridge.eval("location.origin"))
	_fetch()


func _fetch() -> void:
	_request_id = 0
	_http.request(_server + "/agent/next")


## The server has answered: with the next request, with nothing for now, or it has taken an answer.
func _on_answered(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
		await get_tree().create_timer(RETRY).timeout
	if _request_id > 0 or code != 200:
		_fetch()
		return
	var request: Dictionary = JSON.parse_string(body.get_string_from_utf8())
	_request_id = int(request["id"])
	var answer := _api.handle_local(str(request["method"]), str(request["target"]), str(request["body"]), str(request["type"]))
	if answer.has("job"):
		_job = answer["job"]
	else:
		_send(answer)


func _process(_dt: float) -> void:
	if not _job.is_valid():
		return
	var answer: Dictionary = _job.call()
	if not answer.is_empty():
		_job = Callable()
		_send(answer)


func _send(answer: Dictionary) -> void:
	var address := "%s/agent/answer?id=%d&code=%d" % [_server, _request_id, int(answer["code"])]
	_http.request_raw(address, ["Content-Type: " + str(answer["type"])], HTTPClient.METHOD_POST, answer["body"])
