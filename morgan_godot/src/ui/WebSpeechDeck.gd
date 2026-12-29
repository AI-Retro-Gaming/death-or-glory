## Plays the recordings of Speech.gd in a browser, with the functions of SpeechDeck.gd: web/speech.js plays the files,
## which lie beside the page and not in the game's package.
extends Node

const FILE := "speech/%s.ogg"

var _speech: JavaScriptObject = JavaScriptBridge.get_interface("morganSpeech")
var _done := Callable()
# What JavaScript calls lives as long as the game keeps it.
var _over := JavaScriptBridge.create_callback(func(_args: Array) -> void: _done.call())


static func is_available() -> bool:
	return OS.has_feature("web") and JavaScriptBridge.get_interface("morganSpeech") != null


func start(file: String, done: Callable) -> void:
	_done = done
	_speech.start(FILE % file, _over)


func stop() -> void:
	_speech.stop()


func set_volume_db(db: float) -> void:
	_speech.volume(db_to_linear(db))


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_speech.rest(true)
	elif what == NOTIFICATION_UNPAUSED:
		_speech.rest(false)
