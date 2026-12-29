## The ChatGPT plan of the player as the language model that plays: whether they are signed in, and the way to OpenAI's page.
## The local server of the game (tools/play_server.py) does the signing in, keeps what that brings, and answers the questions
## of ModelService.gd in the common form; here nothing is known but the name of the account.
extends Node

signal changed

const AboutText := preload("res://src/ui/AboutText.gd")

## The settings of ChatGPT in which the player sees and limits what the game uses.
const USAGE := "https://chatgpt.com/settings/usage"
## How to run the game on the player's own computer.
const GUIDE := AboutText.SOURCES + "#play-on-your-chatgpt-plan"
const HOME := "http://127.0.0.1:7780"
const SERVICE := "/plan/v1"
## So often the state is asked for while somebody looks, seconds.
const PAUSE := 2.0
const JSON_HEADER: PackedStringArray = ["Content-Type: application/json"]

## The local server has answered the last time.
var is_there := false
## {"signed_in", "known", "account"}; `known`: somebody has been signed in before.
var state := {}
var is_watched := false:
	set(value):
		is_watched = value
		_pause = 0.0
var _http := HTTPRequest.new()
var _pause := 0.0
var _is_asking := false


func _init() -> void:
	_http.timeout = 10.0
	_http.request_completed.connect(_on_completed)
	add_child(_http)


## The address of the server: in a browser that of the page, "" when the page does not come from this computer. OpenAI
## lets only programs on the player's own computer use the plan.
static func home() -> String:
	if not OS.has_feature("web"):
		return HOME
	var page := str(JavaScriptBridge.eval("location.origin"))
	return page if page.begins_with("http://127.0.0.1:") or page.begins_with("http://localhost:") else ""


func is_signed_in() -> bool:
	return is_there and state.get("signed_in", false)


## Opens OpenAI's page in the browser. `other`: for another account than the last time.
func sign_in(other: bool) -> void:
	OS.shell_open("%s/plan/sign_in?lang=%s%s" % [home(), "en" if Loc.is_english() else "de", "&other=1" if other else ""])


func sign_out() -> void:
	_http.cancel_request()
	_is_asking = _http.request(home() + "/plan/sign_out", JSON_HEADER, HTTPClient.METHOD_POST, "{}") == OK


func _process(delta: float) -> void:
	_pause -= delta
	if is_watched and _pause <= 0.0 and not _is_asking and not home().is_empty():
		_is_asking = _http.request(home() + "/plan/state") == OK


## After a sign-out, whose answer is another one, the state is asked for at once.
func _on_completed(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_is_asking = false
	var doc: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and status == 200 else null
	if doc is Dictionary and doc.has("confirmed"):
		_pause = 0.0
		return
	_pause = PAUSE
	var before := [is_there, state]
	is_there = doc is Dictionary and doc.has("signed_in")
	state = doc if is_there else {}
	if before != [is_there, state]:
		changed.emit()
