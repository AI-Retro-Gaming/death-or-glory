## Own sounds and music of a campaign file: what is played, what the game refuses,
## and that the original comes back.
extends SceneTree

const Campaign := preload("res://src/app/Campaign.gd")
const CampaignLibrary := preload("res://src/app/CampaignLibrary.gd")
const CampaignCodec := preload("res://src/app/CampaignCodec.gd")
const OwnAudio := preload("res://src/ui/OwnAudio.gd")
const SAVE_DIR := "user://test_own_audio/"

var passed := 0
var failed := 0
var _tones: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/tones.json"))


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


func _init() -> void:
	_test_streams()
	_test_check()
	await _test_game()
	print("OWN AUDIO SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


static func _campaign(audio: Dictionary, more: Dictionary = {}) -> Dictionary:
	var map := PackedByteArray()
	map.resize(65 * 64)
	var doc := {"format": "morgan-campaign", "version": 1, "id": "own-audio", "name": "Eigene Klänge", "audio": audio,
		"missions": [{"level": 1, "title": "Eins", "tile_set": 1, "width": 15, "height": 12, "map": Marshalls.raw_to_base64(map), "own_heroes": [{"hero": "Raven", "x": 5, "y": 5}],
			"music": {"player": 9, "computer": 2}}]}
	doc.merge(more, true)
	return doc


func _test_streams() -> void:
	print("-- recordings")
	var own := OwnAudio.new({"sound/bell": {"data": _tones["ogg"], "volume": -3}, "music/9": {"data": _tones["mp3"]}, "music/1": {"data": _tones["wav"]}, "sound/hit": {"data": _tones["wav"]}})
	var bell := own.stream("sound/bell") as AudioStreamOggVorbis
	chk(bell != null and not bell.loop and absf(bell.get_length() - 0.5) < 0.1 and own.volume_db("sound/bell") == -3.0, "Ogg Vorbis: a sound sounds once")
	var piece := own.stream("music/9") as AudioStreamMP3
	chk(piece != null and piece.loop and piece.get_length() > 0.2 and own.volume_db("music/9") == 0.0, "MP3: music goes on without end")
	var wav := own.stream("music/1") as AudioStreamWAV
	chk(wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end == 800 and (own.stream("sound/hit") as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_DISABLED, "WAV as well")
	chk(own.stream("music/2") == null and own.stream("sound/bell") == bell, "What it does not have is missing, the rest is read once")


func _test_check() -> void:
	print("-- refused recordings")
	var tone := {"data": _tones["ogg"], "name": "Glocke", "volume": 6}
	var good := _campaign({"sound/bell": tone, "sound/arrow": tone, "music/0": tone, "music/63": tone}, {"music": {"title": 63, "ending": 9}, "sounds": {"victory": "bell"}})
	chk(CampaignLibrary.check(good).is_empty(), "Usable ones with all they can have (%s)" % CampaignLibrary.check(good))
	for bad in ["music/64", "music/01", "music/a", "sound/", "sound/a b", "noise/1", ""]:
		chk(CampaignLibrary.check(_campaign({bad: tone})).begins_with("Fehler in audio"), "Refused: the id \"%s\"" % bad)
	var cut := Marshalls.raw_to_base64(Marshalls.base64_to_raw(_tones["ogg"]).slice(0, 90))
	for data in ["", "x", cut, Marshalls.utf8_to_base64("RIFF" + "x".repeat(200)), Marshalls.utf8_to_base64("x".repeat(200))]:
		chk(not CampaignLibrary.check(_campaign({"sound/bell": {"data": data}})).is_empty(), "Refused: %d characters that are no recording" % str(data).length())
	chk(not CampaignLibrary.check(_campaign({"sound/bell": {"data": _tones["ogg"], "volume": 90}})).is_empty(), "Refused: too loud")
	var again := CampaignCodec.decode(CampaignCodec.encode(good))
	chk(again["audio"] == good["audio"] and CampaignCodec.encode(good).size() < JSON.stringify(good).length() * 0.8, "The compact file keeps them as their bytes")


func _test_game() -> void:
	print("-- in the game")
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	root.add_child(m)
	await process_frame
	var audio: Node = m.audio
	var original: AudioStream = audio._music.stream
	chk(original is AudioStreamWAV and audio.status()["current_track"] == 0, "The title has piece 0")
	m.flow.use_campaign(Campaign.new(_campaign({"music/0": {"data": _tones["ogg"], "volume": -5}, "music/9": {"data": _tones["mp3"]}, "sound/bell": {"data": _tones["ogg"]}, "sound/arrow": {"data": _tones["wav"], "volume": 2}})))
	chk(audio._music.stream is AudioStreamOggVorbis and audio._music.volume_db == audio.MUSIC_DB - 5.0, "An own piece 0 takes its place at once")
	m.flow.start_mission(1, false)
	m.flow.begin_play()
	await process_frame
	chk(audio._music.stream is AudioStreamMP3 and audio.status()["current_track"] == 9, "The mission plays the added piece")
	m.flow.play_phase_music(false)
	chk(audio._music.stream is AudioStreamWAV and audio._music.volume_db == audio.MUSIC_DB, "and one of the original")
	audio.play("bell")
	chk(audio._pool.any(func(p: AudioStreamPlayer) -> bool: return p.stream is AudioStreamOggVorbis and p.volume_db == audio.OWN_SOUND_DB), "An added sound")
	audio.play("arrow")
	chk((audio._battle_player.stream as AudioStreamWAV).mix_rate == 8000 and audio._battle_player.volume_db == -2.0, "One in the place of the original's, louder than that")
	audio.play("nothing")
	m.flow.use_campaign(Campaign.new())
	m.flow.play_phase_music(true)
	audio.play("arrow")
	chk((audio._battle_player.stream as AudioStreamWAV).mix_rate != 8000 and audio._music.stream is AudioStreamWAV, "They go with the campaign")
	m.queue_free()
	await process_frame
