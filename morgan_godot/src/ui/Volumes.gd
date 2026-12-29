## How loud music, sounds, the land and voices are: each has an audio bus of its own and is turned in steps.
extends RefCounted

const PARTS := ["music", "sounds", "land", "voices"]
## Step -> dB of the bus. Even steps to the ear, not of the numbers.
const STEPS_DB := [-80.0, -24.0, -12.0, -5.0, 0.0]
const FULL := 4

## What makes room for a voice.
const BACKGROUND := ["music", "land"]

var _steps := {}
## So much quieter is the background now.
var room_db := 0.0:
	set(value):
		room_db = value
		BACKGROUND.map(_apply)


func _init() -> void:
	for part: String in PARTS:
		if AudioServer.get_bus_index(part) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, part)
		put(part, FULL)


func put(part: String, step: int) -> void:
	_steps[part] = clampi(step, 0, FULL)
	_apply(part)


## One step quieter; after silence comes the full volume.
func turn(part: String) -> void:
	put(part, FULL if _steps[part] == 0 else _steps[part] - 1)


func db(part: String) -> float:
	return STEPS_DB[_steps[part]] + (room_db if part in BACKGROUND else 0.0)


func _apply(part: String) -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(part), db(part))


## From 0 to 1, as the player reads it.
func share(part: String) -> float:
	return float(_steps[part]) / FULL


func read(file: ConfigFile) -> void:
	for part: String in PARTS:
		put(part, int(file.get_value("volumes", part, FULL)))


func write(file: ConfigFile) -> void:
	for part: String in PARTS:
		file.set_value("volumes", part, _steps[part])
