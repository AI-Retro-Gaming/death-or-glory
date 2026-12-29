## The own campaigns of the game: files <id>.json that come with it (data/campaigns), files the player has loaded
## (user://campaigns, kept as <id>.dogcampaign) and, in the browser, those open in the online Morgan Studio
## (BrowserStore.gd); later ones count first.
extends RefCounted

const Campaign := preload("res://src/app/Campaign.gd")
const CampaignSchema := preload("res://src/app/CampaignSchema.gd")
const CampaignValues := preload("res://src/app/CampaignValues.gd")
const OwnPictures := preload("res://src/ui/OwnPictures.gd")
const OwnAudio := preload("res://src/ui/OwnAudio.gd")
const CampaignCodec := preload("res://src/app/CampaignCodec.gd")
const BrowserStore := preload("res://src/app/BrowserStore.gd")

const DogEntities := preload("res://src/dog/DogEntities.gd")

const SHIPPED := "res://data/campaigns"
const FORMAT := "morgan-campaign"
const VERSION := 1
const MAX_SIZE := 64 << 20
const MAP_BYTES := 64 * 65
## The heroes of the original; the others are added by a campaign.
const ORIGINAL_HEROES := 8
## Entries of the original's terrain table.
const TERRAINS := 391

## Folder of the loaded campaigns; tests point it at a scratch folder.
var dir := "user://campaigns"
## The campaigns of the online editor (id -> bytes of a .dogcampaign); tests put their own here.
var studio: Callable = BrowserStore.campaigns


## What the files held when they were last read: path -> [time, size, campaign or null].
var _read: Dictionary = {}
## The same for the campaigns of the online editor: id -> [bytes, campaign or null].
var _studio_read: Dictionary = {}


## The original campaign and the own ones, by name.
func list() -> Array:
	var own: Array = _own().values()
	own.sort_custom(func(a: Campaign, b: Campaign) -> bool: return a.name(false).naturalnocasecmp_to(b.name(false)) < 0)
	return [Campaign.new()] + own


## The campaign with this id, null if it is not here.
func find(id: String) -> Campaign:
	return Campaign.new() if id == Campaign.ORIGINAL_ID else _own().get(id)


## The own campaigns by their ids.
func _own() -> Dictionary:
	var found := {}
	for folder in [SHIPPED, dir]:
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for file in DirAccess.get_files_at(folder):
			if file.get_extension() in ["json", CampaignCodec.ENDING]:
				var c := _kept(folder.path_join(file))
				if c != null:
					found[c.id] = c
	var given: Dictionary = studio.call()
	for id in given:
		if not _studio_read.has(id) or _studio_read[id][0] != given[id]:
			_studio_read[id] = [given[id], _from_studio(str(id), given[id])]
		var c: Campaign = _studio_read[id][1]
		if c != null:
			found[c.id] = c
	return found


static func _from_studio(id: String, bytes: PackedByteArray) -> Campaign:
	var doc := parse(bytes)
	var err := check(doc)
	if err.is_empty() and str(doc["id"]) != id:
		err = _wrong("id")
	if not err.is_empty():
		push_warning("Morgan Studio, %s: %s" % [id, err])
		return null
	return Campaign.new(doc)


func _kept(path: String) -> Campaign:
	var now := [FileAccess.get_modified_time(path), FileAccess.get_size(path)]
	if not _read.has(path) or _read[path].slice(0, 2) != now:
		_read[path] = now + [read(path)]
	return _read[path][2]


## The campaign of a file, null if it holds none.
static func read(path: String) -> Campaign:
	var doc := parse(FileAccess.get_file_as_bytes(path))
	var err := check(doc)
	if not err.is_empty():
		push_warning("%s: %s" % [path, err])
		return null
	return Campaign.new(doc)


## Keeps the campaign of a file the player has chosen; it takes the place of one with the same id. Returns why it
## cannot be used, or "".
func install(doc: Dictionary) -> String:
	var err := check(doc)
	if not err.is_empty():
		return err
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("%s.%s" % [doc["id"], CampaignCodec.ENDING])
	_read.erase(path)
	var bytes := CampaignCodec.encode(doc)
	var f := FileAccess.open(path, FileAccess.WRITE) if not bytes.is_empty() else null
	if f == null or not f.store_buffer(bytes):
		return _say("sie lässt sich nicht speichern", "it cannot be stored")
	f.close()
	# Kept before as JSON.
	var old := dir.path_join(str(doc["id"]) + ".json")
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(old)
		_read.erase(old)
	return ""


## The content of a campaign file (.dogcampaign or JSON) with its single values in its tables, {} if the bytes are not
## one. Values that cannot be used stay where they are, for the check.
static func parse(bytes: PackedByteArray) -> Dictionary:
	var doc := _content(bytes)
	CampaignValues.apply(doc)
	return doc


static func _content(bytes: PackedByteArray) -> Dictionary:
	if CampaignCodec.is_encoded(bytes):
		var doc := CampaignCodec.decode(bytes)
		return doc if _is_campaign(doc) else {}
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK or not json.data is Dictionary or not _is_campaign(json.data):
		return {}
	return json.data


static func _is_campaign(doc: Dictionary) -> bool:
	return doc.get("format") is String and doc["format"] == FORMAT


## Why a campaign cannot be played, or "": its form (CampaignSchema), and what its parts say of each other. Morgan
## Studio names the same and more.
static func check(doc: Dictionary) -> String:
	var found: Variant = _problem(doc)
	# A fault the check itself does not survive is one as well.
	return found[0] if found is Array else _say("die Datei ist beschädigt", "the file is damaged")


static func _problem(doc: Dictionary) -> Variant:
	if not _is_campaign(doc):
		return [_say("keine Kampagnendatei", "not a campaign file")]
	if doc.get("version") is float and int(doc["version"]) > VERSION:
		return [_say("für eine neuere Fassung des Spiels", "made for a newer version of the game")]
	if doc.has("values"):
		var place := CampaignValues.apply(doc.duplicate())
		return [_wrong(place if not place.is_empty() else "values")]
	var fault := CampaignSchema.fault(doc)
	if not fault.is_empty():
		return [_wrong(fault)]
	if doc["id"] == Campaign.ORIGINAL_ID:
		return [_wrong("id")]
	var missions := {}
	for m in doc["missions"]:
		var level := int(m["level"])
		if missions.has(level):
			return [_wrong("level %d" % level)]
		missions[level] = m
	if not missions.values().any(func(m: Dictionary) -> bool: return not m.has("second_map_of")):
		return [_wrong("missions")]
	var picture := OwnPictures.fault(doc.get("pictures", {}))
	if not picture.is_empty():
		return [_picture_problem(picture[0], picture[1], picture[2])]
	var recording := OwnAudio.fault(doc.get("audio", {}))
	if not recording.is_empty():
		return [_wrong("audio / " + recording)]
	for key in doc.get("books", {}):
		for chapter in doc["books"][key]["chapters"]:
			if chapter.has("from") and not chapter["from"] is String and not (missions.has(int(chapter["from"])) and not missions[int(chapter["from"])].has("second_map_of")):
				return [_wrong("books / %s / from" % key)]
	var terrains := maxi(doc.get("tables", {}).get("tile_table", []).size(), TERRAINS)
	for id in doc.get("pictures", {}):
		if int(doc["pictures"][id].get("terrain", 0)) >= terrains:
			return [_wrong("pictures / %s / terrain" % id)]
	var heroes: Array = doc.get("tables", {}).get("start_armies", {}).get("leaders", [])
	# A hero the original does not have needs a record of the campaign's own.
	var unknown := func(key: Variant) -> bool:
		var place := int(DogEntities.HERO_SLOTS.get(key, 0))
		return place >= ORIGINAL_HEROES and (place >= heroes.size() or str(heroes[place].get("name", "")).is_empty())
	var event_ids := {}
	for level in missions:
		var m: Dictionary = missions[level]
		var main := int(m.get("second_map_of", level))
		if not missions.has(main) or missions[main].has("second_map_of"):
			return [_wrong("level %d / second_map_of" % level)]
		var at := "level %d / " % level
		if Marshalls.base64_to_raw(m["map"]).size() != MAP_BYTES:
			return [_wrong(at + "map")]
		for index in m.get("terrain", {}).values():
			if int(index) >= terrains:
				return [_wrong(at + "terrain")]
		for spec in m.get("own_heroes", []):
			if unknown.call(spec["hero"]):
				return [_wrong(at + "own_heroes / " + str(spec["hero"]))]
		for spec in m.get("initial_enemies", []):
			if not _has_place(spec):
				return [_wrong(at + "initial_enemies")]
		for ev in m.get("events", []):
			var here := at + "events / %s" % ev["id"]
			if event_ids.has([main, ev["id"]]):
				return [_wrong(here)]
			event_ids[[main, ev["id"]]] = true
			for a in ev["do"]:
				if a["type"] == "appear" and not ((_has_place(a) and (a.has("hero") or a.has("slot"))) or (bool(a.get("here", false)) and a.has("slot"))):
					return [_wrong(here + " / appear")]
				if a["type"] == "appear" and unknown.call(a.get("hero")):
					return [_wrong(here + " / appear / " + str(a["hero"]))]
				if a["type"] == "map" and (not missions.has(int(a["map"])) or int(missions[int(a["map"])].get("second_map_of", int(a["map"]))) != main):
					return [_wrong(here + " / map")]
				if a["type"] == "book" and doc.get("books", {}).get(a["book"], {}).get("chapters", []).size() < int(a.get("chapter", 1)):
					return [_wrong(here + " / book")]
	return [""]


static func _has_place(spec: Dictionary) -> bool:
	return not spec.get("cells", []).is_empty() or (spec.has("x") and spec.has("y"))


static func _picture_problem(kind: String, id: String, size: Vector2i) -> String:
	match kind:
		"size":
			return _say("das Bild %s muss %d x %d Punkte haben", "the picture %s must have %d x %d pixels") % [id, size.x, size.y]
		"damaged":
			return _say("das Bild %s ist beschädigt", "the picture %s is damaged") % id
		"missing":
			return _say("das Bild %s fehlt", "the picture %s is missing") % id
	return _wrong("pictures / " + id)


## The font has no _.
static func _wrong(place: String) -> String:
	return _say("Fehler in ", "a fault in ") + place.replace("_", " ")


static func _say(german: String, english: String) -> String:
	return english if Loc.is_english() else german
