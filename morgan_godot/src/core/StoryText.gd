## The texts of the story in both languages: the opening dialogue, chapter cards, briefings, dialogues,
## information on the leaders, last words, the story told after a victory and the ending. The German
## ones are those of the original (dos_texts.json), in lines of its length, in the modern look without its
## mistakes (Loc.german); the English lines
## (dos_texts_en.json) are whole paragraphs which the windows wrap. story_texts.json holds the texts from
## DOG.EXE and the English story. An own campaign brings its own texts, German and,
## under the same name with "_en", English; without an English one the German one is shown. It can also use
## the dialogues, information and last words of the original, and it can bring books to read.
extends RefCounted

const DogEntities := preload("res://src/dog/DogEntities.gd")

const DIR := "res://data/dog_extracted/"
## Lines of a German prologue on one page.
const PROLOGUE_PAGE_LINES := 16
## `from` of a chapter that can be read once the campaign has been won ("end" in the file).
const AFTER_THE_END := -1

static var _files: Dictionary = {}
## The own campaign being played (the content of its file), {} for the original one.
static var campaign: Dictionary = {}


static func _load(file: String) -> Dictionary:
	if not _files.has(file):
		_files[file] = JSON.parse_string(FileAccess.get_file_as_string(DIR + file))
	return _files[file]


static func _german(section: String, key: String) -> Array:
	return Loc.german(key, _load("dos_texts.json")[section].get(key, []))


static func _english(section: String) -> Variant:
	return _load("dos_texts_en.json")[section]


## English speech [speaker, text] as the lines of a page.
static func _speech(speech: Array) -> Array:
	var said := "\"%s\"" % speech[1]
	return [said] if str(speech[0]).is_empty() else ["(%s)" % speech[0], said]


## The pages {portrait, lines[, unit_id]} of the German records `name`, with the English speeches if given.
static func _pages(name: String, records: Array, speeches: Array) -> Array:
	var out: Array = records.duplicate(true)
	for i in out.size():
		out[i]["lines"] = _speech(speeches[i]) if i < speeches.size() else Loc.german("%s_%d" % [name, i + 1], out[i]["lines"])
	return out


## A text of an own campaign in the language shown.
static func _own(from: Dictionary, key: String, english: bool) -> String:
	var text := str(from.get(key + "_en", "")) if english else ""
	return str(from.get(key, "")) if text.is_empty() else text


## A mission of the own campaign, {} for one of the original.
static func _mission(level: int) -> Dictionary:
	for m in campaign.get("missions", []):
		if int(m["level"]) == level:
			return m
	return {}


## Pages of an own dialogue: {"speaker": "hero:KEY", "slot:N" or none, "name", "text"[, "portrait"]}. A portrait
## named there goes before the speaker's own ("own_portrait").
static func _own_pages(pages: Array, english: bool) -> Array:
	return pages.map(func(p: Dictionary) -> Dictionary:
		var page := {"unit_id": speaker_id(str(p.get("speaker", ""))), "portrait": str(p.get("portrait", "")),
			"lines": _speech([_own(p, "name", english), _own(p, "text", english)])}
		if not str(p.get("portrait", "")).is_empty():
			page["own_portrait"] = p["portrait"]
		return page)


## Portrait of a speaker before the first mission: of the hero, or of the leader in that mission's slot.
static func _speaker_portrait(speaker: String) -> String:
	var leaders: Array = []
	var place := -1
	if speaker.begins_with("slot:"):
		var first: Array = campaign["missions"].filter(func(m: Dictionary) -> bool: return not m.has("second_map_of"))
		leaders = first[0].get("army", [])
		place = speaker.substr(5).to_int()
	elif speaker.begins_with("hero:"):
		leaders = campaign.get("tables", {}).get("start_armies", _load("start_armies.json"))["leaders"]
		place = int(DogEntities.HERO_SLOTS[speaker.substr(5)])
	return str(leaders[place].get("portrait", "")) if place >= 0 and place < leaders.size() and leaders[place] != null else ""


## The text before the first mission of an own campaign: {title, text, background}, {} without one.
static func intro(english: bool) -> Dictionary:
	var own: Dictionary = campaign.get("intro", {})
	var text := _own(own, "text", english)
	if text.is_empty():
		return {}
	var title := [_own(own, "title", english), _own(own, "subtitle", english)].filter(func(s: String) -> bool: return not s.is_empty())
	return {"title": " - ".join(title), "text": text, "background": str(own.get("background", "isle_map"))}


## The figure of a speaker, -1 for one who takes no part.
static func speaker_id(speaker: String) -> int:
	if speaker.begins_with("slot:"):
		return int(DogEntities.ENEMY_SLOT_IDS[clampi(speaker.substr(5).to_int(), 0, 7)])
	return int(DogEntities.HERO_IDS.get(speaker.trim_prefix("hero:"), -1))


## The dialogue before a new game (INT.DAT); own campaigns have their own, this one or none ([]).
static func opening(english: bool) -> Array:
	if not campaign.is_empty() and str(campaign.get("opening", "")) != "original":
		if not campaign.get("opening") is Array:
			return []
		var own := _own_pages(campaign["opening"], english)
		for i in own.size():
			if not own[i].has("own_portrait"):
				own[i]["portrait"] = _speaker_portrait(str(campaign["opening"][i].get("speaker", "")))
		return own
	var pages := _pages("intro", _load("dos_texts.json")["intro"], _english("intro") if english else [])
	if english:
		for page in pages:
			page["lines"].append("(Continue)")
	return pages


## The pages of a dialogue "stseq<n>" (STSEQ<n>.DAT); unit_id is the speaker's.
static func dialogue(key: String, english: bool) -> Array:
	if campaign.get("dialogues", {}).has(key):
		return _own_pages(campaign["dialogues"][key]["pages"], english)
	return _pages(key, _german("stseqs", key), _english("stseqs").get(key, []) if english else [])


## Lines about a leader (INFO<n>.DAT), [] when there are none.
static func info(id: int, english: bool) -> Array:
	var own: Dictionary = campaign.get("texts", {}).get(str(id), {})
	if not own.is_empty():
		return [_own(own, "info", english)] if own.has("info") else []
	var key := "info%d" % id
	var lines := _german("infos", key)
	return [_english("infos")[key]] if english and not lines.is_empty() else lines


## Last words of a leader (DEATH<n>.DAT), [] when there are none.
static func last_words(id: int, english: bool) -> Array:
	var own: Dictionary = campaign.get("texts", {}).get(str(id), {})
	if not own.is_empty():
		return _speech([_own(own, "name", english), _own(own, "last_words", english)]) if own.has("last_words") else []
	var key := "death%d" % id
	var lines := _german("deaths", key)
	return _speech(_english("deaths")[key]) if english and not lines.is_empty() else lines


## {"portrait", "card", "de": {name, taunt, goal, loss}, "en": {..., prologue}} of an original level, or {}.
static func _level(level: int) -> Dictionary:
	return _load("story_texts.json")["levels"].get(str(level), {})


## The chapter card [title, line below] (MOD 01:0x0580): the original has an English title over the German
## one. An own mission shows its title, or its "card" in the German game. [] for a level without a card.
static func chapter_card(level: int, english: bool) -> Array:
	if not campaign.is_empty():
		var m := _mission(level)
		if m.has("card") and not english:
			return m["card"]
		return [_own(m, "title", english), ""] if m.has("title") else []
	var lv := _level(level)
	if lv.is_empty():
		return []
	return [str(lv["en"]["name"]), ""] if english else [lv["card"][0], Loc.german("chapter%d" % level, lv["card"][1])]


## Briefing of a mission: {name, portrait, taunt, goal, loss}.
static func briefing(level: int, english: bool) -> Dictionary:
	if not campaign.is_empty():
		return _own_briefing(_mission(level), english)
	var lv: Dictionary = _level(level)
	var t: Dictionary = lv.get("en" if english else "de", {})
	var out := {"name": str(t.get("name", "")), "portrait": str(lv.get("portrait", ""))}
	for part: String in ["taunt", "goal", "loss"]:
		var text := str(t.get(part, ""))
		out[part] = text if english else Loc.german("%s%d" % [part, level], text)
	return out


## Briefing of an own mission. What its author left out comes from the mission: the portrait of the first enemy
## leader and the heroes who must survive.
static func _own_briefing(m: Dictionary, english: bool) -> Dictionary:
	var b: Dictionary = m.get("briefing", {})
	var enemies: Array = m.get("army", []).filter(func(rec: Variant) -> bool: return rec != null)
	var out := {
		"name": _own(m, "title", english),
		"portrait": str(b.get("portrait", enemies[0].get("portrait", "ghorl") if not enemies.is_empty() else "ghorl")),
		"taunt": _own(b, "taunt", english),
		"goal": _own(b, "goal", english),
		"loss": _own(b, "defeat", english),
	}
	if out["taunt"].is_empty():
		out["taunt"] = "Face us if you dare!" if english else "Stellt Euch dem Kampf!"
	if out["goal"].is_empty():
		out["goal"] = "Fulfil the mission and\ndefeat the enemy" if english else "Erfüllt das Missionsziel\nund bezwingt die Feinde"
	if out["loss"].is_empty():
		var heroes: Array = m.get("must_survive", []).map(_survivor.bind(m, english)).filter(func(s: String) -> bool: return not s.begins_with("EN["))
		out["loss"] = loss_line(heroes, english) if not heroes.is_empty() else "The mission fails" if english else "Der Auftrag scheitert"
	return out


## The name an own campaign gives a hero or the leader in an enemy slot; of the original ones the key is the name.
static func _survivor(who: Variant, m: Dictionary, english: bool) -> String:
	var slot := str(who).trim_prefix("EN[").to_int() if str(who).begins_with("EN[") or str(who).is_valid_int() else -1
	var rec: Variant = null
	if slot >= 0:
		var army: Array = m.get("army", [])
		rec = army[slot] if slot < army.size() else null
	else:
		var table: Dictionary = campaign.get("tables", {}).get("start_armies", {})
		var heroes: Variant = table.get("leaders", table)
		var place := int(DogEntities.HERO_SLOTS.get(str(who), -1))
		if heroes is Array:
			rec = heroes[place] if place >= 0 and place < heroes.size() else null
		else:
			rec = heroes.get(str(place))
	var own_name := str(rec.get("name", "")) if rec is Dictionary else ""
	return str(who) if own_name.is_empty() else Loc.leader(own_name) if english else own_name


## "Death of Raven or Armitas" / "Tod von Raven oder Armitas".
static func loss_line(must_survive: Array, english: bool) -> String:
	var names: Array = []
	for v in must_survive:
		var s := str(v)
		if not s.begins_with("EN[") and not s.is_valid_int():
			names.append(s)
	if names.is_empty():
		names = ["Raven"]
	var joined := str(names[names.size() - 1])
	if names.size() > 1:
		joined = ", ".join(names.slice(0, names.size() - 1)) + (" or " if english else " oder ") + joined
	return ("Death of " if english else "Tod von ") + joined


## Pages of the story after winning `level` (PROLOG<level>.DAT, MOD 16:0x0E74); [] when there is none.
static func prologue_pages(level: int, english: bool) -> Array:
	if not campaign.is_empty():
		var story: Dictionary = _mission(level).get("story", {})
		var pages: Array = story.get("pages", []).duplicate()
		var translated: Array = story.get("pages_en", []) if english else []
		for i in translated.size():
			if i >= pages.size():
				pages.append(translated[i])
			elif not str(translated[i]).is_empty():
				pages[i] = translated[i]
		return pages
	if english:
		return _level(level).get("en", {}).get("prologue", [])
	var lines := _german("prologs", "prolog%d" % level)
	var pages: Array = []
	for i in range(0, lines.size(), PROLOGUE_PAGE_LINES):
		pages.append("\n".join(lines.slice(i, i + PROLOGUE_PAGE_LINES)))
	return pages


## The books of an own campaign: [{key, title, author, cover, chapters: [{title, from, parts: [{text} | {picture,
## caption}]}]}]; `from` is the mission from which on the chapter can be read, 0 without one, AFTER_THE_END when
## the campaign has to be won first.
static func books(english: bool) -> Array:
	var out: Array = []
	for key: String in campaign.get("books", {}):
		var book: Dictionary = campaign["books"][key]
		out.append({"key": key, "title": _own(book, "title", english), "author": str(book.get("author", "")), "cover": str(book.get("cover", "")),
			"chapters": book["chapters"].map(func(c: Dictionary) -> Dictionary: return _chapter(c, english))})
	return out


static func _chapter(chapter: Dictionary, english: bool) -> Dictionary:
	var parts: Array = []
	for part: Dictionary in chapter["parts"]:
		if not str(part.get("picture", "")).is_empty():
			parts.append({"picture": str(part["picture"]), "caption": _own(part, "caption", english)})
		if not _own(part, "text", english).strip_edges().is_empty():
			parts.append({"text": _own(part, "text", english)})
	return {"title": _own(chapter, "title", english), "from": AFTER_THE_END if chapter.get("from") is String else int(chapter.get("from", 0)), "parts": parts}


## The speeches of the ending (MOD 01:0x43CE): [{portrait, text}]. Own campaigns have their own
## ("ending": {"pages"}), those of the original or none ([]).
static func ending(english: bool) -> Array:
	var out: Array = []
	if not campaign.is_empty() and str(campaign.get("ending", "")) != "original":
		for page in (campaign["ending"].get("pages", []) if campaign.get("ending") is Dictionary else []):
			out.append({"portrait": str(page.get("portrait", "")), "text": _own(page, "text", english)})
		return out
	for rec in _load("story_texts.json")["ending"]:
		out.append({"portrait": str(rec["portrait"]), "text": str(rec["en" if english else "de"])})
	return out
