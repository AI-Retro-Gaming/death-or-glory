## Own sounds and music of a campaign ("audio" in its file): Ogg Vorbis, MP3 or WAV files under
## "sound/NAME" and "music/NUMBER". AudioFX.gd asks here first, so one with the name or number of an original stands
## in its place.
extends RefCounted

const ID := "^(sound/[A-Za-z0-9_-]{1,40}|music/([0-9]|[1-5][0-9]|6[0-3]))$"

var _audio: Dictionary = {}
var _streams: Dictionary = {}


func _init(audio: Dictionary = {}) -> void:
	_audio = audio


func has(id: String) -> bool:
	return _audio.has(id)


## The recording, repeated without end for music; null when the campaign has none.
func stream(id: String) -> AudioStream:
	if not _audio.has(id):
		return null
	if not _streams.has(id):
		_streams[id] = _read(Marshalls.base64_to_raw(_audio[id]["data"]), id.begins_with("music/"))
	return _streams[id]


## How much louder than the ones of the original it is played.
func volume_db(id: String) -> float:
	return float(_audio.get(id, {}).get("volume", 0))


## The first id ("?" for an empty one) with a wrong name or a damaged recording, "" when all is well.
static func fault(audio: Dictionary) -> String:
	var ids := RegEx.create_from_string(ID)
	for id: String in audio:
		if ids.search(id) == null or _read(Marshalls.base64_to_raw(audio[id]["data"]), false) == null:
			return id if not id.is_empty() else "?"
	return ""


static func _read(bytes: PackedByteArray, repeated: bool) -> AudioStream:
	if bytes.size() < 100:
		return null
	var mark := bytes.slice(0, 4).get_string_from_ascii()
	if mark == "OggS":
		var ogg := AudioStreamOggVorbis.load_from_buffer(bytes) if bytes.slice(29, 35).get_string_from_ascii() == "vorbis" else null
		if ogg == null or ogg.get_length() <= 0.0:
			return null
		ogg.loop = repeated
		return ogg
	if mark == "RIFF":
		var wav := AudioStreamWAV.load_from_buffer(bytes) if bytes.slice(8, 12).get_string_from_ascii() == "WAVE" else null
		if wav == null or wav.get_length() <= 0.0:
			return null
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD if repeated else AudioStreamWAV.LOOP_DISABLED
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
		return wav
	if mark.begins_with("ID3") or (bytes[0] == 0xFF and bytes[1] & 0xE6 == 0xE2):
		var mp3 := AudioStreamMP3.load_from_buffer(bytes)
		if mp3 == null or mp3.get_length() <= 0.0:
			return null
		mp3.loop = repeated
		return mp3
	return null
