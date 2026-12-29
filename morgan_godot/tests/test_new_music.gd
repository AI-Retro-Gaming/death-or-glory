extends SceneTree
## The new recordings of the music: which piece plays when, on which beat it is left and where it comes in again.

const NewMusic := preload("res://src/ui/NewMusic.gd")
const MusicDeck := preload("res://src/ui/MusicDeck.gd")

var passed := 0
var failed := 0


## Stands in for the deck: notes what it is asked for.
class Notes extends Node:
	var at := -1.0
	var log: Array = []
	var missing: Array = []

	func prepare(file: String, done: Callable) -> void:
		done.call(not missing.has(file))

	func start(file: String, from: float, delay: float, rise: float, _level: float) -> void:
		log.append([int(file.right(1)), snappedf(from, 0.001), snappedf(delay, 0.001), rise])
		at = from

	func stop(_delay: float, _fall: float) -> void:
		at = -1.0

	func position() -> float:
		return at


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  ok  ", msg)
	else:
		failed += 1
		print("  FAIL ", msg)


func _init() -> void:
	_test_pieces()
	await _test_deck()
	await _test_game()
	print("NEW MUSIC SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_pieces() -> void:
	var deck := Notes.new()
	var music := NewMusic.new(deck)
	chk([0, 1, 2, 4, 5].all(music.has) and not music.has(3), "There are five recordings")
	music.play(1)
	chk(deck.log == [[1, 0.0, 0.0, NewMusic.ONSET]], "The first piece starts at once from its beginning")
	deck.at = 10.0
	music.play(2)
	chk(deck.log[-1] == [2, 0.0, 0.5, NewMusic.ONSET], "Another one waits for the next beat (80 a minute)")
	music.play(2)
	chk(deck.log.size() == 2, "The same one goes on")
	deck.at = 7.3
	music.play(1)
	chk(deck.log[-1] == [1, 9.0, 0.2, NewMusic.FADE], "The first one comes back in on the bar line before 10.5 seconds")
	music.stop()
	chk(not music.is_playing() and deck.at < 0.0, "Silence")
	music.play(0)
	deck.at = 50.0
	music.play(4)
	deck.at = 1.0
	music.play(0)
	chk(deck.log[-1][1] == 0.0, "The title always begins anew")
	var gone: Array = []
	music.failed.connect(func(piece: int) -> void: gone.append(piece))
	deck.missing = [NewMusic.FILES % 5]
	music.play(5)
	chk(gone == [5], "A piece that cannot be played is reported")
	music.free()


func _test_deck() -> void:
	var deck := MusicDeck.new()
	root.add_child(deck)
	chk(deck.position() < 0.0, "The deck is silent")
	deck.start(NewMusic.FILES % 2, 4.0, 0.0, 0.05, -14.0)
	await create_timer(0.3).timeout
	chk(deck.position() >= 4.0 and deck.position() < 5.0, "It plays from the given second (%.2f)" % deck.position())
	var voice: AudioStreamPlayer = deck.get_child(0)
	chk(absf(voice.volume_db + 14.0) < 0.1 and (voice.stream as AudioStreamOggVorbis).loop, "as loud as asked for, in a loop")
	deck.stop(0.0, 0.1)
	deck.start(NewMusic.FILES % 1, 0.0, 0.5, 0.05, -14.0)
	deck.stop(0.0, 0.1)
	await create_timer(0.3).timeout
	chk(deck.get_child_count() == 0 and deck.position() < 0.0, "What fades out goes, what has not begun does not begin")
	deck.free()


func _test_game() -> void:
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	root.add_child(m)
	await process_frame
	var audio: Node = m.audio
	audio.use_new_music(false)
	chk(audio._music.playing and not audio._new_music.is_playing(), "The original look has the original's music")
	audio.use_new_music(true)
	chk(not audio._music.playing and audio._new_music.is_playing() and audio.music_playing(), "A modern look has the new recordings")
	audio.play_track(3)
	chk(audio._new_music._wanted == 2, "Piece 3 is piece 2")
	audio.set_music(false)
	chk(not audio.music_playing(), "The music can be switched off")
	audio.set_music(true)
	chk(audio._new_music.is_playing() and not audio._music.playing, "and on again")
	audio._new_music.failed.emit(2)
	chk(audio._music.playing and not audio._new_music.is_playing(), "Without its file the original's music plays")
	m.queue_free()
	await process_frame
