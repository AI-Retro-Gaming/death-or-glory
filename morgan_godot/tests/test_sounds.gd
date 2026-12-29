extends SceneTree
## The sounds of the modern look: what a cue sounds like, how many of them are heard, the land around a battle, and that
## the original stays as it was.

const SoundPace := preload("res://src/ui/SoundPace.gd")
const SoundKit := preload("res://src/ui/SoundKit.gd")
const Foley := preload("res://src/ui/Foley.gd")
const Volumes := preload("res://src/ui/Volumes.gd")
const LandSounds := preload("res://src/app/LandSounds.gd")
const LOOKS := "res://../morgan_3d/data/looks.json"

var passed := 0
var failed := 0


## Stands in for the recordings: notes what is played.
class Notes extends SoundKit:
	var missing: Array = []
	var log: Array = []

	func has(sound: String) -> bool:
		return not missing.has(sound)

	func play(sound: String, _gain_db: float = 0.0, loud: float = 1.0, side: float = 0.0, _bus: StringName = &"sounds") -> bool:
		log.append([sound, loud, side])
		return true

	func heard() -> Array:
		var out := log.map(func(entry: Array) -> String: return entry[0])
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
	_test_table()
	_test_layers()
	_test_pace()
	_test_land()
	_test_keys()
	_test_volumes()
	await _test_game()
	print("SOUNDS SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_table() -> void:
	var table := Foley.table()
	var sounds: Dictionary = table["sounds"]
	var looks: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LOOKS))["looks"]
	chk(looks.keys().all(func(look: String) -> bool: return table["looks"].has(look)), "Every figure has its sounds")
	var steps := ["march", "none"]
	chk(table["looks"].values().all(func(parts: String) -> bool:
		var names := parts.split(" ")
		return names.size() == 4 and sounds.has(names[0]) and sounds.has(names[1]) and sounds.has(names[2]) and (sounds.has(names[3]) or names[3] in steps)),
		"… of weapon, armour, voice and step, and all of them are described")
	chk(table["spells"].size() == 18 and table["spells"].values().all(func(name: String) -> bool: return sounds.has(name)), "… and every spell")
	chk(table["lands"].all(func(rule: Dictionary) -> bool:
		return (rule.get("beds", []) + rule.get("others", [])).all(func(name: String) -> bool: return sounds.has(name))), "… and every land")


func _names(cue: Dictionary, luck: float) -> Array:
	return Foley.layers(cue, func() -> float: return luck).map(func(layer: Array) -> String: return layer[0])


func _test_layers() -> void:
	chk(_names({"what": "clash", "by": "ol0", "of": "ol18"}, 0.9) == ["sword", "plate"], "A blow: the weapon of the one, the armour of the other")
	chk(_names({"what": "clash", "by": "ol18", "of": "ea8"}, 0.1) == ["axe", "chitin", "swing"], "… and sometimes the air")
	chk(_names({"what": "clash", "by": "no such look"}, 0.9) == ["sword", "mail"], "Who is not in the table is a soldier")
	chk(_names({"what": "cry", "by": "ea2"}, 0.9) == ["rasp"] and _names({"what": "cry", "by": "oa3"}, 0.1) == ["man", "horse"], "Everybody has a voice of their own, and riders have horses")
	chk(_names({"what": "step", "by": "ol18", "hard": true}, 0.1) == ["march_hard", "armour"] and _names({"what": "step", "by": "oa3"}, 0.9) == ["hooves"], "Steps on stone, armour, hooves")
	chk(_names({"what": "step", "by": "ol0", "loud": 0.2}, 0.1).is_empty() and _names({"what": "step", "by": "ol13"}, 0.1).is_empty(), "From far away nobody hears feet, and who hovers has no steps")
	chk(_names({"what": "spell", "spell": 3}, 0.9) == ["lightning"] and _names({"what": "spell", "spell": 77}, 0.9) == ["fire_spell"], "Spells")
	chk(_names({"what": "victory"}, 0.9) == ["victory"], "A moment has its own name")


func _heard_blows(seconds: float, rate: float, pace := SoundPace.new()) -> int:
	return range(int(seconds * 20)).filter(func(i: int) -> bool: return pace.allows("clash", rate, i / 20.0)).size()


func _test_pace() -> void:
	var usual := _heard_blows(4.0, 1.0)
	var fast := _heard_blows(4.0, 4.0)
	chk(usual >= 19 and usual <= 23, "Of twenty blows a second five are heard (%d in four seconds)" % usual)
	chk(fast >= 6 and fast <= 9, "… and fewer when the game runs four times as fast (%d)" % fast)
	var long := _heard_blows(16.0, 1.0)
	chk(long < 66, "A long fight becomes quieter (%d in sixteen seconds)" % long)
	var pace := SoundPace.new()
	chk(pace.allows("cry", 1.0, 0.0) and not pace.allows("cry", 1.0, 1.0) and pace.allows("cry", 1.0, 2.1), "No cry on cry")
	chk(pace.allows("step", 1.0, 0.0) and not pace.allows("step", 1.0, 0.2) and pace.allows("victory", 1.0, 0.2), "Not all troops at once; what is rare is always heard")


func _test_land() -> void:
	var eng := DogEngine.new()
	eng.init_data()
	var around := {}
	for level in [1, 4, 7, 9]:
		eng.start_level(level)
		around[level] = LandSounds.around(eng)
	chk(around[7] == {"beds": ["cave_wind"], "others": ["drops", "cave_echo"]} and "surf" in around[9]["beds"] and "wind" in around[4]["beds"], "Caves drip, the sea washes, the desert is windy")
	chk("breeze" in around[1]["beds"] and "birds" in around[1]["others"], "Woods and meadows have a breeze and birds")
	var sounds := LandSounds.new()
	eng.start_level(1)
	sounds.news(eng, eng.state.map_grid)
	chk(sounds.news(eng, eng.state.map_grid).is_empty(), "Nothing has changed")
	var wet := -1
	var grass := -1
	for tile in range(1, 200):
		var name := str(eng.data.tile_entry(1, tile).get("name", "")) if tile < eng.data.lfc_tables[str(eng.data.tile_set(1))].size() else ""
		wet = tile if name == "Wasser" and wet < 0 else wet
		grass = tile if name == "Wiese" and grass < 0 else grass
	eng.state.set_tile(5, 5, grass)
	sounds.news(eng, eng.state.map_grid)
	eng.state.set_tile(5, 5, wet)
	chk(sounds.news(eng, eng.state.map_grid) == ["flood"], "Where there was grass there is water")
	eng.start_level(4)
	chk(sounds.news(eng, eng.state.map_grid).is_empty(), "Another battlefield is no news")


func _test_keys() -> void:
	var kit := SoundKit.new()
	for sound: String in ["promotion", "victory", "defeat", "treasure"]:
		chk((Foley.table()["sounds"][sound]["keys"] as Array).size() == kit._recordings(sound).size(), "Every take of %s has its key" % sound)
	var keys: Array = Foley.table()["sounds"]["promotion"]["keys"]
	for key: String in ["D", "F", "Cs", ""]:
		kit.key = key
		var take := kit._recordings("promotion").find(kit.next_take("promotion"))
		chk(keys[take] == (key if not key.is_empty() else "D"), "One in the key of the music (%s)" % key)
	kit.free()


## The choice is kept between games, also that of a test.
func _turn_up(audio: Node) -> void:
	while audio.volume("land") < 1.0:
		audio.turn_volume("land")


func _test_volumes() -> void:
	var volumes := Volumes.new()
	var bus := AudioServer.get_bus_index("land")
	chk(AudioServer.get_bus_volume_db(bus) == 0.0 and volumes.share("land") == 1.0, "Everything is at its full volume")
	for _i in 2:
		volumes.turn("land")
	chk(volumes.share("land") == 0.5 and AudioServer.get_bus_volume_db(bus) < -6.0 and volumes.share("sounds") == 1.0, "The land is turned down alone")
	var file := ConfigFile.new()
	volumes.write(file)
	for _i in 2:
		volumes.turn("land")
	chk(volumes.share("land") == 0.0 and AudioServer.get_bus_volume_db(bus) < -60.0, "... to silence")
	volumes.turn("land")
	chk(volumes.share("land") == 1.0, "... and is loud again")
	volumes.read(file)
	chk(volumes.share("land") == 0.5, "The choice is kept")
	volumes.read(ConfigFile.new())


func _test_game() -> void:
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = "user://test_sounds/"
	root.add_child(m)
	await process_frame
	var audio: AudioFX = m.audio
	var kit := Notes.new()
	audio.add_child(kit)
	audio._kit = kit
	audio.set_sound(true)
	audio.use_new_sounds(false)
	audio.hear({"what": "clash", "by": "ol0", "of": "ol18"})
	audio.hear({"what": "victory"})
	chk(kit.heard().is_empty() and audio._battle_player.playing and audio._battle_player.stream == audio._streams["sword"], "The original has its own sounds and no others")
	audio.use_new_sounds(true)
	audio.hear({"what": "clash", "by": "ol0", "of": "ol18", "loud": 0.5, "side": -1.0})
	chk(kit.log[0] == ["sword", 0.5, -1.0] and kit.log[1][0] == "plate", "In the modern look weapon and armour, where they are")
	kit.heard()
	kit.missing = ["laser"]
	audio.play("click")
	audio.hear({"what": "shot", "by": "oa1", "own": "laser"})
	chk(kit.heard() == ["click"], "What a campaign brings itself comes before the recordings")
	kit.missing = ["death", "man"]
	audio._battle_player.stop()
	audio.hear({"what": "cry", "by": "ol0"})
	chk(kit.heard().is_empty() and audio._battle_player.stream == audio._streams["death"], "Where a recording is missing one hears the original")
	audio.set_sound(false)
	audio.hear({"what": "victory"})
	audio.play("click")
	chk(kit.heard().is_empty(), "Without sound nothing is heard")
	audio.set_sound(true)
	audio.use_new_music(true)
	audio.hear({"what": "treasure"})
	chk(audio._new_music.is_playing(), "The music goes on with a treasure")
	audio.hear({"what": "victory"})
	chk(kit.heard() == ["treasure", "victory"] and not audio._new_music.is_playing(), "Victory is heard alone")
	audio.play_track(2)
	chk(not audio._new_music.is_playing(), "... other music waits")
	audio._alone.start(0.05)
	await create_timer(0.2).timeout
	chk(audio._new_music.is_playing(), "... until it is over")
	m.flow.start_mission(1)
	for _i in 600:
		await process_frame
		m.bridge.advance()
		if m.session.flow_state == "play" and not m.is_input_locked():
			break
	_turn_up(audio)
	m.play_input.open_game_menu()
	m.play_input.action_chosen("volume", {})
	var answers: Array = m.action_menu.info()["answers"]
	chk(answers.size() == audio.parts().size() + 1 and "100 %" in answers[2], "The game menu has the volumes (%s)" % str(answers))
	m.action_menu.choose(2)
	chk("75 %" in m.action_menu.info()["answers"][2] and audio.volume("land") == 0.75, "An answer turns one down, and the question stays")
	m.action_menu.choose(answers.size() - 1)
	chk(not m.action_menu.is_open(), "... until the player goes back")
	_turn_up(audio)
	m.queue_free()
	await process_frame
