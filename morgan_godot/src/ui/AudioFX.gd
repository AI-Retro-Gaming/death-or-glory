## Original 1994 DOS Audio Engine: plays the converted 0.CMF..5.CMF soundtrack
## and original Sound Blaster 0.VOC..2.VOC effects from res://assets/dos/audio/, or what the campaign has of
## its own (OwnAudio.gd). The modern look has new recordings of the soundtrack (NewMusic.gd) and of the sounds
## (SoundKit.gd); what they lack is heard as in the original. There the texts are read aloud, too (Speech.gd).
class_name AudioFX
extends Node

## Music or sound is on or off now, or louder or quieter.
signal switched

const OwnAudio := preload("res://src/ui/OwnAudio.gd")
const NewMusic := preload("res://src/ui/NewMusic.gd")
const SoundKit := preload("res://src/ui/SoundKit.gd")
const SoundPace := preload("res://src/ui/SoundPace.gd")
const Foley := preload("res://src/ui/Foley.gd")
const Landscape := preload("res://src/ui/Landscape.gd")
const Volumes := preload("res://src/ui/Volumes.gd")
const Speech := preload("res://src/ui/Speech.gd")

const SWITCHES := "audio.cfg"
const MUSIC_DB := -10.0
const OWN_SOUND_DB := -6.0
## Under a voice music and land are so much quieter; so long it takes, seconds.
const ROOM_DB := -8.0
const ROOM_DUR := 0.5
## Music track -> file. 3.CMF has the same content as 2.CMF; the original never plays 5.CMF.
const TRACKS := {0: "music_0", 1: "music_1", 2: "music_2", 3: "music_2", 4: "music_4", 5: "music_5"}
const SAME := {3: 2}
## Effect -> [file, volume]. The battle effects are the ones of MOD 02:0x7982; one of them sounds at a
## time, the latest.
const SFX := {
	"click": ["res://assets/audio/click.wav", -12.0],
	"equip": ["res://assets/audio/click.wav", -12.0],
	"page": ["res://assets/audio/page.wav", -10.0],
	"recruit": ["res://assets/audio/recruit.wav", -8.0],
	"arrow": ["res://assets/dos/audio/voc_0.wav", -4.0],
	"sword": ["res://assets/dos/audio/voc_1.wav", -4.0],
	"death": ["res://assets/dos/audio/voc_2.wav", -4.0],
}
const BATTLE_SFX := ["arrow", "sword", "death"]
## What the original has to be heard on the battlefield (hear).
const ORIGINAL := {"shot": "arrow", "clash": "sword", "cry": "death"}

var _volumes := Volumes.new()
var _own := OwnAudio.new()
var _music: AudioStreamPlayer = null
var _new_music := NewMusic.new()
var _with_new := false
var _kit := SoundKit.new()
var _with_kit := false
var _landscape := Landscape.new(_kit)
## What the land is heard by, {"beds": [name], "others": [name]}: {} outside of battles.
var _land := {}
var _pace := SoundPace.new()
var _speech := Speech.new()
var _with_speech := false
var _room: Tween = null
## Runs while something is heard alone: the music is silent and a voice waits.
var _alone := Timer.new()
var _tracks := {} # track_id (int) -> AudioStreamWAV
var _current_track: int = -1
var music_enabled := true   # off = tracks still switch silently, sound effects keep playing
var sound_enabled := true
var _streams := {}
var _battle_player: AudioStreamPlayer = null
var _pool: Array = []
var _next := 0


func _ready() -> void:
	_music = AudioStreamPlayer.new()
	_music.name = "Music"
	_music.bus = &"music"
	add_child(_music)
	add_child(_new_music)
	add_child(_kit)
	add_child(_landscape)
	add_child(_speech)
	_speech.changed.connect(_make_room)
	_alone.one_shot = true
	_alone.timeout.connect(_play_music)
	add_child(_alone)
	_new_music.failed.connect(func(_piece: int) -> void: use_new_music(false))

	for tid in TRACKS:
		var st := _load_wav_direct("res://assets/dos/audio/%s.wav" % TRACKS[tid])
		if st != null:
			st.loop_mode = AudioStreamWAV.LOOP_FORWARD
			st.loop_begin = 0
			st.loop_end = int(st.get_length() * float(st.mix_rate))
			_tracks[tid] = st
	for sname in SFX:
		var fx := _load_wav_direct(str(SFX[sname][0]))
		if fx != null:
			fx.loop_mode = AudioStreamWAV.LOOP_DISABLED
			_streams[sname] = fx

	_battle_player = _sound_player()
	for i in 4:
		var p := _sound_player()
		_pool.append(p)

	play_track(0)


func _sound_player() -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = &"sounds"
	add_child(player)
	return player


func _load_wav_direct(res_path: String) -> AudioStreamWAV:
	if ResourceLoader.exists(res_path):
		var r := load(res_path)
		if r is AudioStreamWAV:
			return r as AudioStreamWAV
	if FileAccess.file_exists(res_path):
		return AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(res_path))
	return null


## Takes the sounds and music of a campaign ("audio"), with {} those of the original. The music that is playing goes
## on when the campaign has none of its own.
func use(audio: Dictionary) -> void:
	var id := "music/%d" % _current_track
	var had := _own.has(id)
	_own = OwnAudio.new(audio)
	if had or _own.has(id):
		_current_track = -1


## The new recordings instead of the original's, where the campaign has no music of its own.
func use_new_music(on: bool) -> void:
	if on != _with_new:
		_with_new = on
		_play_music()


## The new sounds instead of the original's.
func use_new_sounds(on: bool) -> void:
	_with_kit = on
	_kit.stop()
	_hear_land()


## This land will be heard soon.
func expect_land(land: Dictionary) -> void:
	if _with_kit:
		_kit.expect(land.get("beds", []) + land.get("others", []))


## The sounds of the land around a battle (LandSounds.gd), {} for none.
func show_land(land: Dictionary) -> void:
	_land = land
	_hear_land()


func _hear_land() -> void:
	var land := _land if _with_kit and sound_enabled else {}
	_landscape.show_land(land.get("beds", []), land.get("others", []))


## The texts are read aloud.
func use_speech(on: bool) -> void:
	_with_speech = on
	if not on:
		_speech.stop()


## Reads these recordings of a text one after the other, instead of what is being read now.
func say(recordings: Array, language: String) -> void:
	var is_heard := _with_speech and sound_enabled and _volumes.share("voices") > 0.0
	_speech.say(recordings if is_heard else [], language, _alone.time_left)


func is_speaking() -> bool:
	return _speech.is_speaking()


## Music and land step back behind a voice.
func _make_room() -> void:
	if _room != null:
		_room.kill()
	_room = create_tween()
	_room.tween_method(_give_room, _volumes.room_db, ROOM_DB if _speech.is_speaking() else 0.0, ROOM_DUR)


func _give_room(db: float) -> void:
	_volumes.room_db = db
	_new_music.set_volume_db(_volumes.db("music"))


## The track will be needed soon.
func expect(track_id: int) -> void:
	if _with_new:
		_new_music.expect(SAME.get(track_id, track_id))


func play_track(track_id: int) -> void:
	if _music == null or track_id == _current_track:
		return
	var id := "music/%d" % track_id
	var st: AudioStream = _own.stream(id) if _own.has(id) else _tracks.get(track_id, null)
	if st == null:
		return
	_current_track = track_id
	_music.stream = st
	_music.volume_db = MUSIC_DB + _own.volume_db(id)
	_play_music()


## The current track from its beginning; a new recording goes on where it was.
func _play_music() -> void:
	var piece: int = SAME.get(_current_track, _current_track)
	var is_new := _with_new and not _own.has("music/%d" % _current_track) and _new_music.has(piece)
	var is_heard := music_enabled and _alone.is_stopped()
	if is_heard and is_new:
		_new_music.play(piece)
	else:
		_new_music.stop()
	if is_heard and not is_new and _music.stream != null:
		_music.play()
	else:
		_music.stop()


## Something happens on the battlefield or in the campaign: "what" (clash, shot, cry, fallen, step, spell, gate, flood,
## quake, or a moment like victory), the looks of who does it, "by", and to whom, "of"; "own": the sound the campaign has
## for it; "loud", from 0 to 1, and "side", from -1 to 1, as it is heard from where the player looks; "rate" of the game.
func hear(cue: Dictionary) -> void:
	if not sound_enabled:
		return
	var what := str(cue["what"])
	var own := str(cue.get("own", ""))
	if _with_kit:
		if not _pace.allows(what, float(cue.get("rate", 1.0)), Time.get_ticks_msec() / 1000.0):
			return
		if own.is_empty() and _play_layers(cue):
			return
	play(own if not own.is_empty() else str(ORIGINAL.get(what, "")))


## False when there is no recording for the first and most important one.
func _play_layers(cue: Dictionary) -> bool:
	var layers := Foley.layers(cue, randf)
	if layers.is_empty():
		return true
	if not _kit.has(str(layers[0][0])):
		return false
	for layer: Array in layers:
		_play_new(str(layer[0]), float(layer[1]), float(cue.get("loud", 1.0)), float(cue.get("side", 0.0)))
	return true


func _play_new(sname: String, gain_db: float = 0.0, loud: float = 1.0, side: float = 0.0) -> void:
	_kit.key = _new_music.key()
	if _kit.alone(sname) > 0.0:
		_alone.start(_kit.alone(sname))
		_play_music()
	_kit.play(sname, gain_db, loud, side)


func play(sname: String) -> void:
	if not sound_enabled:
		return
	var id := "sound/" + sname
	if _with_kit and not _own.has(id) and _kit.has(sname):
		_play_new(sname)
		return
	var st: AudioStream = _own.stream(id) if _own.has(id) else _streams.get(sname)
	if st == null or _pool.is_empty():
		return
	var p := _battle_player
	if not BATTLE_SFX.has(sname):
		p = _pool[_next % _pool.size()]
		_next += 1
	p.stream = st
	p.volume_db = (float(SFX[sname][1]) if SFX.has(sname) else OWN_SOUND_DB) + _own.volume_db(id)
	p.play()


func set_music(on: bool) -> void:
	if music_enabled != on:
		music_enabled = on
		_play_music()
		switched.emit()


func set_sound(on: bool) -> void:
	if sound_enabled == on:
		return
	sound_enabled = on
	if not on:
		for player: AudioStreamPlayer in _pool + [_battle_player]:
			player.stop()
		_kit.stop()
		_speech.stop()
	_hear_land()
	switched.emit()


## The parts (Volumes.PARTS) there are with these looks.
func parts() -> Array:
	return Volumes.PARTS.filter(func(part: String) -> bool:
		return part in ["music", "sounds"] or part == "land" and _with_kit or part == "voices" and _with_speech and _speech.is_there())


## How loud a part is, from 0 to 1.
func volume(part: String) -> float:
	return _volumes.share(part)


## A part becomes one step quieter; after silence comes the full volume.
func turn_volume(part: String) -> void:
	_volumes.turn(part)
	_pass_volumes()
	switched.emit()


## What a browser plays is not on the buses.
func _pass_volumes() -> void:
	_new_music.set_volume_db(_volumes.db("music"))
	_speech.set_volume_db(_volumes.db("voices"))


## The choice of the player is kept between games.
func read_switches(dir: String) -> void:
	var file := ConfigFile.new()
	file.load(dir.path_join(SWITCHES))
	set_music(bool(file.get_value("audio", "music", true)))
	set_sound(bool(file.get_value("audio", "sound", true)))
	_volumes.read(file)
	_pass_volumes()


func write_switches(dir: String) -> void:
	var file := ConfigFile.new()
	file.set_value("audio", "music", music_enabled)
	file.set_value("audio", "sound", sound_enabled)
	_volumes.write(file)
	file.save(dir.path_join(SWITCHES))


func music_playing() -> bool:
	return _music.playing or _new_music.is_playing()


func set_music_volume_db(v: float) -> void:
	if _music != null:
		_music.volume_db = clampf(v, -60.0, 0.0)


func status() -> Dictionary:
	var out := {
		"music_playing": music_playing(),
		"music_enabled": music_enabled,
		"current_track": _current_track,
		"tracks_loaded": _tracks.size(),
		"music_volume_db": roundf(_music.volume_db * 10.0) / 10.0 if _music != null else 0.0,
		"sfx_loaded": _streams.size(),
	}
	if _music != null and _music.stream is AudioStreamWAV:
		var mus := _music.stream as AudioStreamWAV
		out["music_length_s"] = roundf(mus.get_length() * 100.0) / 100.0
		out["music_loop_end"] = int(mus.loop_end)
	return out
