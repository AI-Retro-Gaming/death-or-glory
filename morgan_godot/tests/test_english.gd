## English mode: every German name, text and picture with writing has its English version, the texts fit
## their windows and the font has all their letters.
extends SceneTree

const StoryText := preload("res://src/core/StoryText.gd")
const DATA := "res://data/dog_extracted/"
## Names that are the same in both languages.
const PROPER := ["Adler", "Androndor", "Armitas", "Bardolo", "Bargana", "Berettar", "Cerano", "Durgham", "Ghorlan", "Ghoul",
	"Halrog", "Karaoki", "Keulosso", "Krusko", "Lord Zurgud", "Nasarag'Than", "Nurdog", "Nyana", "Pomlorz", "Rangor", "Raven",
	"Schmurg", "Skarla", "Targod", "Tscharkas", "Urbos", "Vargas", "Werthas", "Xhor"]
## Entries of the tile table and the item table that are no names.
const NO_NAMES := ["", "\"", "--------", "FIRST", "STEP", "WEITER"]
const PICTURES := ["screens/ark", "screens/asr", "screens/extrscr", "screens/f1f2", "screens/txt1", "screens/txt2", "screens/txt3",
	"screens/txt4", "screens/txt5", "ui/lmap_frame", "battle/frame"]
## Lines between the top of a text and the lower edge of RAB.RLC's picture.
const REWARD_W := 155.0  # from the text to the edge of the scroll
const PAGE_LINES := 14
const INFO_LINES := 9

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
	Loc.set_mode(Loc.ENGLISH)
	_test_names()
	_test_texts()
	_test_pictures()
	await _test_windows()
	Loc.set_mode(Loc.GERMAN)
	_test_german()
	print("ENGLISH SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _json(file: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(DATA + file))


## Collects the strings under `key` at any depth, by whether their record is a leader's.
func _collect(node: Variant, key: String, leaders: Dictionary, others: Dictionary) -> void:
	if node is Dictionary:
		if node.get(key) is String:
			(leaders if node.has("equip_slots") else others)[node[key]] = true
		for v in node.values():
			_collect(v, key, leaders, others)
	elif node is Array:
		for v in node:
			_collect(v, key, leaders, others)


func _missing(names: Array, shown: Callable) -> Array:
	return names.filter(func(n: String) -> bool: return shown.call(n) == n and not n in PROPER and not n in NO_NAMES)


func _test_names() -> void:
	print("-- names")
	var leaders := {"Todesmönch": true, "Höllenmönch": true}
	var units := {}
	var titles := {}
	for file in ["enemy_armies.json", "enl16_waves.json", "start_armies.json", "recruit_units.json"]:
		_collect(_json(file), "name", leaders, units)
	for file in ["start_armies.json", "classes.json"]:
		_collect(_json(file), "title", titles, titles)
	var same_units := ["Kraanhaks", "Ob-Kraanhaks", "Muur'than", "Narag'Than", "Urgools", "Lap-Links"]
	var none: Array = _missing(leaders.keys(), Loc.leader)
	chk(leaders.size() > 50 and none.is_empty(), "%d leaders have English names %s" % [leaders.size(), str(none)])
	none = _missing(units.keys(), Loc.unit).filter(func(n: String) -> bool: return not n in same_units)
	chk(units.size() > 80 and none.is_empty(), "%d unit types have English names %s" % [units.size(), str(none)])
	none = _missing(titles.keys(), Loc.title)
	chk(titles.size() > 30 and none.is_empty(), "%d titles are English %s" % [titles.size(), str(none)])

	var tiles := {}
	var items := {}
	var spells := {}
	_collect(_json("tile_table.json"), "name", tiles, tiles)
	_collect(_json("items.json"), "name", items, items)
	_collect(_json("spells.json"), "name", spells, spells)
	for n in _json("enemy_equipment_names.json"):
		items[n] = true
	var names: Dictionary = _json("translations_en.json")
	for row in [["terrain", tiles], ["items", items], ["spells", spells]]:
		none = (row[1] as Dictionary).keys().filter(func(n: String) -> bool: return not names[row[0]].has(n) and not n in NO_NAMES)
		chk(not (row[1] as Dictionary).is_empty() and none.is_empty(), "%s: all %d names are translated %s" % [row[0], row[1].size(), str(none)])


## Lines a page takes in its window, 99 if a letter is missing in the font or a word is too wide.
func _lines(page: Array) -> int:
	for line in page:
		for ch in str(line):
			if ch != " " and Lettering.width(ch) == 0.0:
				return 99
	var lines := Lettering.wrap_text("\n".join(page), Lettering.PAGE_W)
	return lines.size() if lines.all(func(l: String) -> bool: return Lettering.width(l) <= Lettering.PAGE_W) else 99


func _test_texts() -> void:
	print("-- texts")
	var german: Dictionary = _json("dos_texts.json")
	var english: Dictionary = _json("dos_texts_en.json")
	for section in ["stseqs", "infos", "deaths"]:
		chk(english[section].keys().size() == german[section].keys().size() and english[section].has_all(german[section].keys()),
			"%s: %d texts in both languages" % [section, german[section].size()])
	chk(english["intro"].size() == german["intro"].size(), "The opening has %d pages in both languages" % german["intro"].size())
	var bad := []
	var pages := 0
	for key in german["stseqs"]:
		var page_list := StoryText.dialogue(key, true)
		if page_list.size() != english["stseqs"][key].size():
			bad.append(key)
		for i in range(page_list.size()):
			pages += 1
			if _lines(page_list[i]["lines"]) > PAGE_LINES or page_list[i]["unit_id"] != german["stseqs"][key][i]["unit_id"] or page_list[i]["lines"] == german["stseqs"][key][i]["lines"] and str(page_list[i]["lines"]).length() > 60:
				bad.append("%s %d" % [key, i])
	for page in StoryText.opening(true):
		if _lines(page["lines"]) > PAGE_LINES:
			bad.append(page["lines"])
	chk(pages > 150 and bad.is_empty(), "%d pages of dialogue are complete and fit %s" % [pages, str(bad)])
	bad = range(german["infos"].size()).filter(func(i: int) -> bool: return _lines(StoryText.info(i, true)) > INFO_LINES)
	chk(bad.is_empty(), "All information texts fit %s" % str(bad))
	bad = range(german["deaths"].size()).filter(func(i: int) -> bool: return _lines(StoryText.last_words(i, true)) > PAGE_LINES)
	chk(bad.is_empty(), "All last words fit %s" % str(bad))
	chk(StoryText.info(-1, true).is_empty() and StoryText.last_words(-1, true).is_empty() and StoryText.dialogue("stseq999", true).is_empty(), "No text for unknown numbers")
	bad = range(1, 17).filter(func(l: int) -> bool:
		var card := StoryText.chapter_card(l, true)
		var b := StoryText.briefing(l, true)
		return card.size() != 2 or card[0] == "" or card[1] != "" or b["taunt"] == "" or b["goal"] == "" or b["loss"] == "" or (l < 16 and StoryText.prologue_pages(l, true).is_empty()))
	chk(bad.is_empty(), "Chapter card, briefing and story of all 16 missions %s" % str(bad))
	bad = range(1, 16).filter(func(l: int) -> bool: return StoryText.prologue_pages(l, true).any(
		func(page: String) -> bool: return Lettering.wrap_text(page, 290).size() > StoryText.PROLOGUE_PAGE_LINES))
	chk(bad.is_empty(), "The stories after a victory fit their pages %s" % str(bad))
	bad = _json("items.json").map(func(it: Dictionary) -> String: return Loc.item(str(it["name"]))).filter(
		func(name: String) -> bool: return Lettering.width("Item: " + name) > REWARD_W)
	chk(bad.is_empty(), "All item names fit the reward window %s" % str(bad))


func _test_pictures() -> void:
	print("-- pictures")
	for name in PICTURES:
		var en := DosAssets.get_tex(name + ".png")
		Loc.set_mode(Loc.GERMAN)
		var de := DosAssets.get_tex(name + ".png")
		Loc.set_mode(Loc.ENGLISH)
		chk(en != null and de != null and en != de and en.get_size() == de.get_size(), "%s has an English version" % name)
	chk(DosAssets.get_screen("rab") != null, "Pictures without writing are shared")


## The windows show the English texts in the running game.
func _test_windows() -> void:
	print("-- windows")
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = "user://test_english_saves/"
	root.add_child(m)
	await process_frame
	m.flow.start_mission(1)
	m.flow.begin_play()
	m.overlays.hide_now()
	m.replay.reset()
	m.replay._play_dialogue("stseq1")
	m.replay._show_record()
	chk(str(m.overlays._page["lines"]).contains("vagabonds"), "Dialogue: %s" % str(m.overlays._page["lines"]))
	m.replay._play_death({"eid": 80, "name": "Unterführer", "portrait": "unter", "death_text": 3})
	m.replay.fast_forward()
	chk(str(m.overlays._page["lines"]) == str(["(Henchman)", "\"We will meet again in hell...\""]), "Last words: %s" % str(m.overlays._page["lines"]))
	m.play_input.open_info_for(9)
	chk(m.overlays.mode == "info" and str(m.overlays._info_lines[0]).begins_with("Prince and only legitimate son"), "Information: %s" % str(m.overlays._info_lines))
	var raven: Dictionary = m.dog_engine.state.get_entity(9)
	m.hud.set_dog_entity(m.dog_engine, raven)
	chk(m.hud._vp_str.begins_with("DP") and m.hud._bw_str.begins_with("MV") and m.hud._right2_str.begins_with("LP"), "Values: %s %s %s" % [m.hud._vp_str, m.hud._bw_str, m.hud._right2_str])
	m.queue_free()
	await process_frame
	var dir := DirAccess.open("user://test_english_saves")
	for f in dir.get_files():
		dir.remove(f)
	DirAccess.remove_absolute("user://test_english_saves")


func _test_german() -> void:
	print("-- German mode is unchanged")
	chk(Loc.leader("Unterführer") == "Unterführer" and Loc.title("Prinz") == "Prinz" and Loc.stat("VP") == "VP", "Names and values stay German")
	chk(StoryText.dialogue("stseq1", false) == _json("dos_texts.json")["stseqs"]["stseq1"], "Dialogues are the original's")
	chk(StoryText.chapter_card(1, false) == ["BRANDED AND EXILED", "AUSGESTOßEN"], "The chapter card keeps both titles")
