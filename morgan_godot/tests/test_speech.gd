extends SceneTree
## The texts read aloud: which recordings belong to a window, that they follow each other and end with the window, and
## that music and land make room for a voice.

const Fixture := preload("res://tests/fixture.gd")
const SAVES := "user://test_speech"
const StoryText := preload("res://src/core/StoryText.gd")
const Recordings := preload("res://src/core/Recordings.gd")
const Speech := preload("res://src/ui/Speech.gd")
const Volumes := preload("res://src/ui/Volumes.gd")

var passed := 0
var failed := 0


## Stands in for the deck: notes what it is asked for.
class Notes extends Node:
	var log: Array = []
	var done := Callable()

	func start(file: String, done_now: Callable) -> void:
		log.append(file)
		done = done_now

	func stop() -> void:
		log.append("-")

	func set_volume_db(_db: float) -> void:
		pass

	func heard() -> Array:
		var out := log.filter(func(file: String) -> bool: return file != "-")
		log.clear()
		return out


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  ok  ", msg)
	else:
		failed += 1
		print("  FAIL ", msg)


func _init() -> void:
	_test_names()
	await _test_speech()
	_test_room()
	await _test_game()
	print("SPEECH SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


## Every text of the original has its recording, where there are any.
func _test_names() -> void:
	StoryText.campaign = {}
	var names: Array = []
	for i in StoryText.opening(false).size():
		names.append_array(Recordings.opening(i))
	var texts: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/dog_extracted/dos_texts.json"))
	for key: String in texts["stseqs"]:
		for i in StoryText.dialogue(key, false).size():
			names.append_array(Recordings.dialogue(key, i))
	for level in range(1, 17):
		names.append_array(Recordings.chapter_card(level) + Recordings.briefing(level))
		if not StoryText.prologue_pages(level, false).is_empty():
			names.append_array(Recordings.prologue(level))
	for i in StoryText.ending(false).size():
		names.append_array(Recordings.ending(i))
	for key: String in texts["infos"]:
		names.append_array(Recordings.info(key.trim_prefix("info").to_int()))
	for key: String in texts["deaths"]:
		names.append_array(Recordings.last_words(key.trim_prefix("death").to_int()))
	chk(names.size() == 478, "All texts have the names of their recordings (%d)" % names.size())
	if FileAccess.file_exists(Speech.INDEX):
		var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Speech.INDEX))
		for language: String in ["de", "en"]:
			var missing := names.filter(func(sound: String) -> bool: return not index[language].has(sound))
			chk(missing.is_empty(), "Every text is read aloud in %s (missing: %s)" % [language, missing])
	StoryText.campaign = {"opening": "original", "dialogues": {"mine": {}}, "texts": {"3": {"info": "Er."}}}
	chk(Recordings.opening(0) == ["intro_1"] and Recordings.dialogue("mine", 0) == [] and Recordings.dialogue("stseq1", 1) == ["stseq1_2"]
		and Recordings.info(3) == [] and Recordings.info(4) == ["info4"] and Recordings.briefing(1) == [], "An own campaign has those of the texts it takes from the original")
	StoryText.campaign = {}


func _test_speech() -> void:
	var deck := Notes.new()
	var speech := Speech.new(deck)
	root.add_child(speech)
	await process_frame
	speech._seconds = {"de": {"taunt1": 2.0, "goal1": 2.0}, "en": {}}
	var changes: Array = []
	speech.changed.connect(func() -> void: changes.append(speech.is_speaking()))
	speech.say(["taunt1", "goal1", "loss1"], "de")
	chk(deck.heard() == ["de/taunt1"] and speech.is_speaking(), "The first recording is heard")
	deck.done.call()
	chk(deck.heard() == [] and speech.is_speaking(), "After it a pause")
	await create_timer(Speech.PAUSE + 0.1).timeout
	chk(deck.heard() == ["de/goal1"], "... then the second one")
	deck.done.call()
	chk(not speech.is_speaking() and changes == [true, false], "The one that is missing is left out")
	speech.say(["taunt1", "goal1"], "de")
	deck.done.call()
	speech.stop()
	await create_timer(Speech.PAUSE + 0.1).timeout
	chk(deck.heard() == ["de/taunt1"] and not speech.is_speaking(), "Stopped, nothing follows")
	speech.say(["taunt1"], "de", 0.1)
	chk(deck.heard() == [] and speech.is_speaking(), "It can wait for something else")
	await create_timer(0.25).timeout
	chk(deck.heard() == ["de/taunt1"], "... and then begins")
	speech.say(["taunt1"], "en")
	chk(deck.heard() == [] and not speech.is_speaking(), "A language without recordings is silent")
	speech.say(["taunt1", "goal1"], "de")
	Engine.time_scale = 20.0
	await create_timer(1.5).timeout
	chk(deck.heard() == ["de/taunt1"] and speech.is_speaking(), "One that takes a little longer is waited for")
	await create_timer(Speech.LATE + 2.0).timeout
	Engine.time_scale = 1.0
	chk(deck.heard() == ["de/goal1"], "One that never ends holds nobody up")
	speech.queue_free()


func _test_room() -> void:
	var volumes := Volumes.new()
	volumes.put("land", 2)
	volumes.room_db = -8.0
	chk(volumes.db("music") == -8.0 and volumes.db("land") == -20.0 and volumes.db("voices") == 0.0 and volumes.db("sounds") == 0.0, "Music and land step back behind a voice")
	chk(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("music")) == -8.0, "... on their buses")
	volumes.room_db = 0.0
	chk(volumes.share("land") == 0.5 and volumes.db("land") == -12.0, "... and come back as the player has set them")


func _test_game() -> void:
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVES
	root.add_child(m)
	await process_frame
	Loc.set_mode(Loc.GERMAN)
	var deck := Notes.new()
	var speech: Node = m.audio._speech
	speech._deck.queue_free()
	speech._deck = deck
	speech.add_child(deck)
	var all := {}
	for sound: String in ["intro_1", "intro_2", "chapter1", "taunt1", "goal1", "loss1", "prolog1", "info1"]:
		all[sound] = 1.0
	speech._seconds = {"de": all, "en": all}
	m.audio.use_speech(false)
	m.title.begin_new_game()
	await process_frame
	chk(deck.heard() == [], "The original look is silent")
	chk(not m.audio.parts().has("voices"), "... and has no voices to turn down")
	m.title.skip_to_menu()
	await process_frame
	m.audio.use_speech(true)
	m.title.begin_new_game()
	await process_frame
	await process_frame
	chk(deck.heard() == ["de/intro_1"], "The opening is read aloud")
	chk(m.audio.parts().has("voices"), "The voices can be turned down")
	m.title.advance()
	await process_frame
	chk(deck.heard() == ["de/intro_2"], "The next page has the next one")
	m.flow.start_mission(1)
	Fixture.give_squads(m.dog_engine)
	await process_frame
	chk(deck.heard() == [] and not m.audio.is_speaking(), "With the window the voice ends")
	m.flow.open_chapter_card()
	await process_frame
	m.flow.open_briefing()
	await process_frame
	chk(deck.heard() == ["de/chapter1", "de/taunt1"] and m.audio.is_speaking(), "Chapter card and briefing")
	m.audio.set_sound(false)
	chk(not m.audio.is_speaking(), "The sound button silences it, too")
	m.audio.set_sound(true)
	m.story.open_prologue(["Eins", "Zwei"], "skelett", ["prolog1"])
	await process_frame
	m.story.advance()
	await process_frame
	chk(deck.heard() == ["de/prolog1"] and m.audio.is_speaking(), "A story is read on from page to page")
	m.queue_free()
	await process_frame
