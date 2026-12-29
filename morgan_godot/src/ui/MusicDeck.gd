## Plays the loops of NewMusic.gd: one at a time, and while they change the old one under the new one.
extends Node

var _voices: Array[AudioStreamPlayer] = []  # the last one is the piece that plays


## Calls `done` with whether the piece is there.
func prepare(file: String, done: Callable) -> void:
	done.call(ResourceLoader.exists(file + ".ogg"))


## Starts a loop at the second `from`, after `delay` seconds, and lets it rise to `level_db` in `rise` seconds.
func start(file: String, from: float, delay: float, rise: float, level_db: float) -> void:
	var voice := AudioStreamPlayer.new()
	voice.stream = load(file + ".ogg")
	(voice.stream as AudioStreamOggVorbis).loop = true
	voice.volume_linear = 0.0
	voice.bus = &"music"
	add_child(voice)
	_voices.append(voice)
	var tween := voice.create_tween()
	tween.tween_interval(delay)
	tween.tween_callback(voice.play.bind(from))
	tween.tween_property(voice, "volume_linear", db_to_linear(level_db), rise)
	voice.set_meta("tween", tween)


## Lets what plays fade in `fall` seconds, after `delay` seconds; what has not begun yet does not begin.
func stop(delay: float, fall: float) -> void:
	for voice in _voices:
		(voice.get_meta("tween") as Tween).kill()
		if not voice.playing:
			voice.queue_free()
			continue
		var tween := voice.create_tween()
		tween.tween_interval(delay)
		tween.tween_property(voice, "volume_linear", 0.0, fall)
		tween.tween_callback(voice.queue_free)
	_voices.clear()


## The bus of the music has it already (Volumes.gd).
func set_volume_db(_db: float) -> void:
	pass


## The second at which the piece is, -1 when none plays.
func position() -> float:
	var voice: AudioStreamPlayer = null if _voices.is_empty() else _voices[-1]
	return voice.get_playback_position() + AudioServer.get_time_since_last_mix() if voice != null and voice.playing else -1.0
