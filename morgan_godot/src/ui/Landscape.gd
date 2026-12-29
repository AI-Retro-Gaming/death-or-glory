## The land as it is heard beneath a battle: beds like wind and surf, which go on without end while one take fades into
## the next, and now and then something else from somewhere.
extends Node

const SoundKit := preload("res://src/ui/SoundKit.gd")
## Seconds in which a take fades in and the one before it out.
const FADE := 2.0
const SILENT_DB := -60.0
## Seconds from one of the other sounds to the next, at least and at most, and how loud it is.
const PAUSE := [6.0, 20.0]
const LOUD := [0.45, 1.0]
const BUS := &"land"

var _kit: SoundKit
var _beds := {}  # name -> {"player": AudioStreamPlayer, "rest": seconds until the next take has to begin}
var _others: Array = []
var _pause := 0.0


func _init(kit: SoundKit) -> void:
	_kit = kit


## The names of the beds and of the other sounds; without any it is quiet.
func show_land(beds: Array, others: Array) -> void:
	var wanted := beds.filter(_kit.has)
	for bed: String in _beds.keys():
		if not wanted.has(bed):
			_end(_beds[bed]["player"])
			_beds.erase(bed)
	for bed: String in wanted:
		if not _beds.has(bed):
			_beds[bed] = {"player": null, "rest": 0.0}
	if others.hash() != _others.hash():
		_others = others.filter(_kit.has)
		_pause = randf_range(PAUSE[0], PAUSE[1])


## The names of what is heard now.
func beds() -> Array:
	return _beds.keys()


func _process(dt: float) -> void:
	for bed: String in _beds:
		_beds[bed]["rest"] -= dt
		if _beds[bed]["rest"] <= 0.0:
			_begin(bed)
	if _others.is_empty():
		return
	_pause -= dt
	if _pause <= 0.0:
		_pause = randf_range(PAUSE[0], PAUSE[1])
		_kit.play(_others.pick_random(), 0.0, randf_range(LOUD[0], LOUD[1]), randf_range(-1.0, 1.0), BUS)


func _begin(bed: String) -> void:
	_end(_beds[bed]["player"])
	var player := AudioStreamPlayer.new()
	player.bus = BUS
	add_child(player)
	player.stream = _kit.next_take(bed)
	player.pitch_scale = _kit.pitch(bed)
	player.volume_db = SILENT_DB
	player.play()
	_fade(player, _kit.level_db(bed))
	_beds[bed] = {"player": player, "rest": maxf(FADE, player.stream.get_length() / player.pitch_scale - FADE)}


func _end(player: AudioStreamPlayer) -> void:
	if player != null:
		_fade(player, SILENT_DB).finished.connect(player.queue_free)


## Evenly to the ear's measure of loudness would leave a hole between two takes: the share of the loudness is moved.
func _fade(player: AudioStreamPlayer, db: float) -> Tween:
	var tween := player.create_tween()
	tween.tween_method(func(share: float) -> void: player.volume_db = linear_to_db(maxf(share, 0.001)),
		db_to_linear(player.volume_db), db_to_linear(db), FADE)
	return tween
