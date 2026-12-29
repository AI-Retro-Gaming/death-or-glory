## Has the text on screen read aloud: the recordings belong to the window that shows it and end with it.
extends "res://src/app/AppPart.gd"

var _read: Array = []


## Every frame (Main._process).
func process() -> void:
	var names := _on_screen()
	if names != _read:
		_read = names
		audio.say(names, "en" if is_english() else "de")


func _on_screen() -> Array:
	if title.visible:
		return title.recordings()
	if overlays.is_open():
		return overlays.recordings()
	return story.recordings()
