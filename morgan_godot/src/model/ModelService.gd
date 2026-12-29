## Asks a language model over the net (ModelProtocol.gd), one question at a time: ask() or ask_models(), then take() gives
## the answer as soon as it is there. A service that is busy is asked again after a while.
extends Node

const ModelProtocol := preload("res://src/model/ModelProtocol.gd")
const ModelSettings := preload("res://src/model/ModelSettings.gd")

## So long a model may think, seconds.
const PATIENCE := 300.0
## So long it waits before it asks again, seconds, each time; then the answer is the failure.
const PAUSES := [2.0, 8.0, 20.0]
const BIGGEST := 1 << 22
## Why nobody has answered, when asking again is of no use: German, English.
const NOBODY := {
	HTTPRequest.RESULT_TIMEOUT: ["Keine Antwort nach langem Warten.", "No answer after a long wait."],
	HTTPRequest.RESULT_CANT_RESOLVE: ["Die Adresse gibt es nicht.", "There is no such address."],
	HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: ["Keine sichere Verbindung.", "No safe connection."],
	HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED: ["Die Adresse leitet woandershin um.", "The address leads somewhere else."],
}
const NO_CONNECTION := ["Keine Verbindung.", "No connection."]
## A browser keeps the answers of a program from a page the program does not know.
const NOT_FROM_PAGES := ["Keine Verbindung. Läuft das Programm, und erlaubt es Webseiten den Zugriff (CORS, bei Ollama OLLAMA_ORIGINS)?",
	"No connection. Is the program running, and does it let web pages in (CORS, for Ollama OLLAMA_ORIGINS)?"]

var settings: ModelSettings
var _http := HTTPRequest.new()
## The question that is on its way, how it is read, and how often it has been asked.
var _question := {}
var _reads := Callable()
var _tries := 0
## Seconds until it is asked again; below 0 it is not waiting for that.
var _pause := -1.0
var _answer := {}


func _init(p_settings: ModelSettings) -> void:
	settings = p_settings
	# The answer comes in while the game stands still.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_http.timeout = PATIENCE
	# A key goes to the address the player has named and nowhere else.
	_http.max_redirects = 0
	_http.body_size_limit = BIGGEST
	_http.request_completed.connect(_on_completed)
	add_child(_http)


## The rules, then what changes seldom, then what changes always.
func ask(rules: String, texts: Array) -> void:
	_begin(ModelProtocol.question(settings.form(), settings.address, settings.key, settings.model, rules, texts),
		func(status: int, body: String) -> Dictionary: return ModelProtocol.answer(settings.form(), status, body))


func ask_models() -> void:
	_begin(ModelProtocol.models(settings.form(), settings.address, settings.key), ModelProtocol.model_names)


func is_busy() -> bool:
	return not _question.is_empty()


## The answer as ModelProtocol gives it, {} while there is none. It is given once.
func take() -> Dictionary:
	var out := _answer
	_answer = {}
	return out


func cancel() -> void:
	_http.cancel_request()
	_question = {}
	_answer = {}
	_pause = -1.0


func _begin(question: Dictionary, reads: Callable) -> void:
	cancel()
	_question = question
	_reads = reads
	_tries = 0
	_send()


func _send() -> void:
	var err := _http.request(_question["url"], _question["headers"], _question["method"], _question["body"])
	if err != OK:
		_finish({"error": error_string(err)})


func _process(delta: float) -> void:
	if _pause < 0.0:
		return
	_pause -= delta
	if _pause < 0.0:
		_send()


func _on_completed(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var answer: Dictionary = _reads.call(status, body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS \
		else {"error": _why_nobody(result), "is_passing": not NOBODY.has(result) and not _is_near()}
	if answer.get("is_passing", false) and _tries < PAUSES.size():
		_pause = PAUSES[_tries]
		_tries += 1
	else:
		_finish(answer)


func _why_nobody(result: int) -> String:
	var words: Array = NOBODY.get(result, NOT_FROM_PAGES if OS.has_feature("web") and _is_near() else NO_CONNECTION)
	return words[1 if Loc.is_english() else 0]


func _is_near() -> bool:
	return ModelSettings.is_near(ModelSettings.host_of(settings.address))


func _finish(answer: Dictionary) -> void:
	_question = {}
	_answer = answer
