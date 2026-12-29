## The recordings of the modern look: assets/modern/sound has several takes of each sound as NAME_1.ogg, NAME_2.ogg …;
## "sounds" in data/sounds.json says how loud each is, which are those of another at a different pitch, in which key the
## takes are that have one, and how long the music is silent for it.
extends Node

const Foley := preload("res://src/ui/Foley.gd")
const FILES := "res://assets/modern/sound/%s_%d.ogg"
const VOICES := 10
## No take sounds twice the same: so much higher or lower, louder or quieter it may be.
const PITCH := 0.03
const GAIN_DB := 1.5
## What is at the edge of the picture is not only in one ear.
const WIDTH := 0.8

## The key of the music that plays, "" for none.
var key := ""

var _takes := {}  # name of the files -> [AudioStream]
var _left := {}   # name of the files -> takes that have not been heard since all were mixed anew
var _last := {}   # name of the files -> the take that was heard last
var _players: Array[AudioStreamPlayer2D] = []
var _to_unpack: Array[AudioStream] = []


func _ready() -> void:
	for i in VOICES:
		var player := AudioStreamPlayer2D.new()
		player.max_distance = 100000.0
		player.attenuation = 0.001
		add_child(player)
		_players.append(player)


## A browser needs a sound unpacked as a whole, which takes a tenth of a second for the long ones and would be seen when
## it is first heard: one in each frame.
func _process(_dt: float) -> void:
	if not _to_unpack.is_empty():
		AudioServer.register_stream_as_sample(_to_unpack.pop_back())


## These sounds will be heard soon.
func expect(sounds: Array) -> void:
	if not OS.has_feature("web"):
		return
	for sound: String in sounds:
		for take: AudioStream in _recordings(_files(sound)):
			if not AudioServer.is_stream_registered_as_sample(take) and not _to_unpack.has(take):
				_to_unpack.append(take)


## Whether there is a recording for the name.
func has(sound: String) -> bool:
	return not _recordings(_files(sound)).is_empty()


## `loud`: 0 to 1; `side`: from -1, left, to 1; `bus`: see Volumes.gd. False when there is no recording or everything is
## busy.
func play(sound: String, gain_db: float = 0.0, loud: float = 1.0, side: float = 0.0, bus: StringName = &"sounds") -> bool:
	var player := _free_player()
	if player == null or loud <= 0.0 or not has(sound):
		return false
	var screen := get_viewport().get_visible_rect().size
	player.stream = next_take(sound)
	player.pitch_scale = pitch(sound) * randf_range(1.0 - PITCH, 1.0 + PITCH)
	player.volume_db = level_db(sound) + gain_db + linear_to_db(loud) + randf_range(-GAIN_DB, GAIN_DB)
	player.global_position = screen * 0.5 + Vector2(clampf(side, -1.0, 1.0) * WIDTH * screen.x * 0.5, 0.0)
	player.bus = bus
	player.play()
	return true


func stop() -> void:
	for player in _players:
		player.stop()


func level_db(sound: String) -> float:
	return float(_entry(sound).get("db", 0.0))


func pitch(sound: String) -> float:
	return float(_entry(sound).get("pitch", 1.0))


## Seconds for which it is heard alone, without music, 0 for most.
func alone(sound: String) -> float:
	return float(_entry(sound).get("alone", 0.0))


## A recording for the name: all takes in a mixed order, then again. None comes back at once. Of takes with a key one
## that fits the music.
func next_take(sound: String) -> AudioStream:
	var files := _files(sound)
	var takes := _recordings(files)
	var keys: Array = _entry(sound).get("keys", [])
	if not keys.is_empty():
		var fits := range(takes.size()).filter(func(i: int) -> bool: return keys[i] == (key if key in keys else keys[0]))
		return takes[fits.pick_random()]
	if takes.is_empty():
		return null
	var left: Array = _left.get_or_add(files, [])
	if left.is_empty():
		left.append_array(range(takes.size()))
		left.shuffle()
		if left.back() == _last.get(files):
			left.reverse()
	_last[files] = left.pop_back()
	return takes[_last[files]]


func _entry(sound: String) -> Dictionary:
	return Foley.table()["sounds"].get(sound, {})


func _files(sound: String) -> String:
	return str(_entry(sound).get("files", sound))


func _free_player() -> AudioStreamPlayer2D:
	for player in _players:
		if not player.playing:
			return player
	return null


func _recordings(files: String) -> Array:
	if not _takes.has(files):
		var takes: Array = []
		while ResourceLoader.exists(FILES % [files, takes.size() + 1]):
			takes.append(load(FILES % [files, takes.size() + 1]))
		_takes[files] = takes
	return _takes[files]
