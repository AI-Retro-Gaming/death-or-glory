## The German texts and names of the original without their mistakes (data/dog_extracted/german_corrected.json), which the
## modern look shows and the voices speak.
extends SceneTree

const DIR := "res://data/dog_extracted/"
const StoryText := preload("res://src/core/StoryText.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const Speech := preload("res://src/ui/Speech.gd")

var passed := 0
var failed := 0


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


func _init() -> void:
	var corrected := _json("german_corrected.json")
	_test_texts(corrected["texts"])
	_test_names(corrected["names"])
	Loc.is_corrected = false
	GraphicsMode.look = GraphicsMode.Look.ORIGINAL
	print("CORRECTED GERMAN SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _json(file: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(DIR + file))


## Everything the game shows of the texts of the original, by the names of the recordings.
func _shown(english: bool) -> Dictionary:
	var texts := _json("dos_texts.json")
	var out := {}
	var pages := {"intro": StoryText.opening(english)}
	for key: String in texts["stseqs"]:
		pages[key] = StoryText.dialogue(key, english)
	for key: String in pages:
		for i: int in pages[key].size():
			out["%s_%d" % [key, i + 1]] = pages[key][i]["lines"]
	for key: String in texts["infos"]:
		out[key] = StoryText.info(key.trim_prefix("info").to_int(), english)
	for key: String in texts["deaths"]:
		out[key] = StoryText.last_words(key.trim_prefix("death").to_int(), english)
	for level in range(1, 17):
		var briefing := StoryText.briefing(level, english)
		for part: String in ["taunt", "goal", "loss"]:
			out["%s%d" % [part, level]] = briefing[part]
		out["chapter%d" % level] = StoryText.chapter_card(level, english)[1]
		out["prolog%d" % level] = StoryText.prologue_pages(level, english)
	return out


func _test_texts(texts: Dictionary) -> void:
	print("-- texts")
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Speech.INDEX))
	chk(texts.keys().all(func(id: String) -> bool: return index["de"].has(id)), "Each of the %d texts has a recording" % texts.size())
	Loc.is_corrected = false
	var original := _shown(false)
	var english := _shown(true)
	Loc.is_corrected = true
	var now := _shown(false)
	var changed := now.keys().filter(func(id: String) -> bool: return now[id] != original[id])
	changed.sort()
	var expected := texts.keys()
	expected.sort()
	chk(changed == expected, "The game shows just these differently (%d)" % changed.size())
	chk(_shown(true) == english, "The English ones stay")
	chk(now["taunt11"].contains("Schicksal ") and original["taunt11"].contains("Schicksaal "), "A challenge, now and in 1994")
	chk(now.keys().filter(func(id: String) -> bool: return id.begins_with("prolog")).all(func(id: String) -> bool:
		return now[id].size() == original[id].size() and range(now[id].size()).all(func(i: int) -> bool: return now[id][i].count("\n") == original[id][i].count("\n"))),
		"The stories keep their pages and lines")
	var too_long: Array = []
	for id: String in texts:
		if texts[id] is Array and not id.begins_with("prolog"):
			GraphicsMode.look = GraphicsMode.Look.ORIGINAL
			var room := Lettering.wrap_text(Lettering.page(original[id]), Lettering.PAGE_W).size()
			GraphicsMode.look = GraphicsMode.Look.MODERN
			if Lettering.wrap_text(Lettering.page(texts[id]), Lettering.PAGE_W).size() > room:
				too_long.append(id)
		elif texts[id] is Array and (texts[id] as Array).any(func(line: String) -> bool: return Lettering.width(line) > 290):
			too_long.append(id)
	chk(too_long.is_empty(), "They have room (not: %s)" % [too_long])


func _test_names(names: Dictionary) -> void:
	print("-- names")
	var known := _json("translations_en.json")
	for section: String in names:
		chk(names[section].keys().all(func(name: String) -> bool: return known[section].has(name)), "Names the game has: " + section)
	Loc.is_corrected = true
	chk([Loc.terrain("F<sser"), Loc.unit("Gouhle"), Loc.leader("Nluurg"), Loc.item("Goldenes Schild"), Loc.spell("Alle Heilen"), Loc.unit("Adler")]
		== ["Fässer", "Ghoule", "N'Luurgh", "Goldener Schild", "Alle heilen", "Adler"], "The modern look shows them corrected")
	Loc.set_mode(Loc.ENGLISH)
	chk(Loc.leader("Nluurg") == "N'Luurgh" and Loc.terrain("F<sser") == "Barrels", "The English ones are the translation's")
	Loc.set_mode(Loc.GERMAN)
	Loc.is_corrected = false
	chk(Loc.terrain("F<sser") == "F<sser" and Loc.leader("Stadthalter") == "Stadthalter", "The original look keeps those of 1994")
