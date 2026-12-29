## The new recordings of the music, for the modern look (AudioFX.gd): assets/modern/music has each piece as one gapless
## loop, with its tempo and bar lines beside it. A piece is left on its next beat and fades into the other; it comes back
## in on the bar line before the place where it was left. A deck does the playing: MusicDeck.gd, in a browser
## WebMusicDeck.gd.
extends Node

const MusicDeck := preload("res://src/ui/MusicDeck.gd")
const WebMusicDeck := preload("res://src/ui/WebMusicDeck.gd")

## The piece cannot be played here.
signal failed(piece: int)

const FILES := "res://assets/modern/music/music_%d"
## It always begins anew.
const TITLE := 0
const FADE := 1.5
## A piece that starts from its beginning is there at once.
const ONSET := 0.02
## As loud as the recordings of the original beside the effects.
const LEVEL_DB := -14.0

var _deck: Node = null
var _pieces := {}  # number -> {"beat": seconds, "bars": [seconds], "keys": [of each bar]}
var _left := {}    # number -> seconds, where the piece was left
var _wanted := -1
var _playing := -1


func _init(deck: Node = null) -> void:
	_deck = deck if deck != null else (WebMusicDeck.new() if WebMusicDeck.is_available() else MusicDeck.new())
	add_child(_deck)


func has(piece: int) -> bool:
	return not _piece(piece).is_empty()


func play(piece: int) -> void:
	_wanted = piece
	if piece != _playing:
		_deck.prepare(FILES % piece, _change.bind(piece))


## The piece will be needed soon.
func expect(piece: int) -> void:
	if has(piece):
		_deck.prepare(FILES % piece, func(_is_ready: bool) -> void: pass)


func stop() -> void:
	_leave(0.0)
	_wanted = -1
	_playing = -1


## The player has turned the music up or down.
func set_volume_db(db: float) -> void:
	_deck.set_volume_db(db)


## The key that fits the bar that is heard now, "" when none plays.
func key() -> String:
	var at: float = _deck.position()
	if _playing < 0 or at < 0.0:
		return ""
	var about := _piece(_playing)
	return about["keys"][maxi((about["bars"] as Array).bsearch(at, false) - 1, 0)]


func is_playing() -> bool:
	return _wanted >= 0


func _change(is_ready: bool, piece: int) -> void:
	if not is_ready:
		failed.emit(piece)
	elif piece == _wanted and piece != _playing:
		var delay := _until_beat()
		_leave(delay)
		var from := _bar_before(piece, 0.0 if piece == TITLE else float(_left.get(piece, 0.0)))
		_deck.start(FILES % piece, from, delay, FADE if from > 0.0 else ONSET, LEVEL_DB)
		_playing = piece


func _leave(delay: float) -> void:
	var at: float = _deck.position()
	if _playing >= 0 and at >= 0.0:
		_left[_playing] = at + delay
	_deck.stop(delay, FADE)


func _until_beat() -> float:
	var at: float = _deck.position()
	if _playing < 0 or at < 0.0:
		return 0.0
	var beat: float = _piece(_playing)["beat"]
	return beat - fposmod(at, beat)


func _bar_before(piece: int, at: float) -> float:
	var bars: Array = _piece(piece)["bars"]
	return bars[maxi(bars.bsearch(at, false) - 1, 0)]


func _piece(piece: int) -> Dictionary:
	if not _pieces.has(piece):
		var text := FileAccess.get_file_as_string(FILES % piece + ".json") if FileAccess.file_exists(FILES % piece + ".json") else "{}"
		var about: Dictionary = JSON.parse_string(text)
		_pieces[piece] = {} if about.is_empty() else {
			"beat": 60.0 / float(about["tempo_bpm"]),
			"keys": about["bar_keys"],
			"bars": (about["bar_samples"] as Array).map(func(at: float) -> float: return at / float(about["sample_rate"]))}
	return _pieces[piece]
