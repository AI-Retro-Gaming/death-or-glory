## Plays the recordings of Speech.gd, one at a time.
extends Node

const FILE := "res://assets/modern/speech/%s.ogg"

var _voice := AudioStreamPlayer.new()
var _done := Callable()


func _init() -> void:
	_voice.bus = &"voices"
	_voice.finished.connect(func() -> void: _done.call())
	add_child(_voice)


## Calls `done` when the recording is over or cannot be played.
func start(file: String, done: Callable) -> void:
	_done = done
	_voice.stream = AudioStreamOggVorbis.load_from_file(FILE % file) if FileAccess.file_exists(FILE % file) else null
	if _voice.stream != null:
		_voice.play()
	else:
		done.call()


func stop() -> void:
	_voice.stop()


## The bus of the voices has it already (Volumes.gd).
func set_volume_db(_db: float) -> void:
	pass
