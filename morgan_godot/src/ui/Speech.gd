## Reads the texts of the game aloud, for the modern look (AudioFX.gd): assets/modern/speech has a recording of each in
## both languages, assets/modern/speech.json how long they are. A deck does the playing: SpeechDeck.gd, in a browser
## WebSpeechDeck.gd.
extends Node

const SpeechDeck := preload("res://src/ui/SpeechDeck.gd")
const WebSpeechDeck := preload("res://src/ui/WebSpeechDeck.gd")

## It begins or ends to speak.
signal changed

const INDEX := "res://assets/modern/speech.json"
## Between two recordings of one window, seconds.
const PAUSE := 0.55
## A recording that has not come to its end so many seconds after it should have (one that does not load) counts as heard.
const LATE := 8.0

var _deck: Node = null
var _seconds := {}  # language -> {name: seconds}
var _left: Array = []  # files that follow
var _is_speaking := false
var _pause := Timer.new()
var _limit := Timer.new()


func _init(deck: Node = null) -> void:
	_deck = deck if deck != null else (WebSpeechDeck.new() if WebSpeechDeck.is_available() else SpeechDeck.new())
	add_child(_deck)
	_pause.one_shot = true
	_pause.timeout.connect(_next)
	add_child(_pause)
	_limit.one_shot = true
	_limit.timeout.connect(_give_up)
	add_child(_limit)
	if FileAccess.file_exists(INDEX):
		_seconds = JSON.parse_string(FileAccess.get_file_as_string(INDEX))


## There is something it can read.
func is_there() -> bool:
	return not _seconds.is_empty()


## Reads these recordings one after the other instead of what it reads now; those that are missing are left out. It
## begins in `wait` seconds.
func say(names: Array, language: String, wait: float = 0.0) -> void:
	var there: Dictionary = _seconds.get(language, {})
	stop()
	_left = names.filter(func(sound: String) -> bool: return there.has(sound)).map(func(sound: String) -> String: return "%s/%s" % [language, sound])
	if wait > 0.0 and not _left.is_empty():
		_tell(true)
		_pause.start(wait)
	else:
		_next()


func stop() -> void:
	_left = []
	_pause.stop()
	_limit.stop()
	_deck.stop()
	_tell(false)


func is_speaking() -> bool:
	return _is_speaking


func set_volume_db(db: float) -> void:
	_deck.set_volume_db(db)


func _next() -> void:
	_tell(not _left.is_empty())
	if not _left.is_empty():
		var file: String = _left.pop_front()
		_limit.start(_seconds[file.get_base_dir()][file.get_file()] + LATE)
		_deck.start(file, _over)


func _give_up() -> void:
	_deck.stop()
	_over()


## A recording has been heard or cannot be played.
func _over() -> void:
	_limit.stop()
	if _left.is_empty():
		_tell(false)
	else:
		_pause.start(PAUSE)


func _tell(is_speaking_now: bool) -> void:
	if _is_speaking != is_speaking_now:
		_is_speaking = is_speaking_now
		changed.emit()
