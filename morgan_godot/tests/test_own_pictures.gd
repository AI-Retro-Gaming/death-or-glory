## Own pictures and single values of a campaign file: what the game draws and calculates with
## them, what it refuses, and that the original comes back.
extends SceneTree

const Campaign := preload("res://src/app/Campaign.gd")
const CampaignLibrary := preload("res://src/app/CampaignLibrary.gd")
const CampaignCodec := preload("res://src/app/CampaignCodec.gd")
const OwnPictures := preload("res://src/ui/OwnPictures.gd")
const MapView := preload("res://src/ui/MapView.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const SAVE_DIR := "user://test_own_pictures/"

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
	_test_sheets()
	_test_modern()
	_test_shipped()
	_test_rules()
	_test_pictures_check()
	_test_values()
	_test_values_check()
	await _test_game()
	print("OWN PICTURES SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


static func _png(size: Vector2i, color: Color) -> String:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return Marshalls.raw_to_base64(image.save_png_to_buffer())


static func _picture(id: String, color: Color, changes: Dictionary = {}) -> Dictionary:
	return {"pixel": _png(OwnPictures.size_of(id), color)}.merged(changes)


static func _campaign(changes: Dictionary = {}, mission: Dictionary = {}) -> Dictionary:
	var map := PackedByteArray()
	map.resize(64 * 65)
	var m := {"level": 1, "title": "Karte", "width": 24, "height": 20, "map": Marshalls.raw_to_base64(map), "tile_set": 5,
		"own_heroes": [{"hero": "Raven", "x": 3, "y": 3}], "must_survive": ["Raven"]}
	m.merge(mission, true)
	var doc := {"format": "morgan-campaign", "version": 1, "id": "pictures", "name": "Bilder", "missions": [m]}
	doc.merge(changes, true)
	return JSON.parse_string(JSON.stringify(doc))


static func _pixel(tex: Texture2D, x: int, y: int) -> Color:
	return tex.get_image().get_pixel(x, y)


# ------------------------------------------------------------------ pictures

func _test_sheets() -> void:
	print("-- the sheets with own pictures")
	var before: Array = [DosAssets.get_sprite_sheet("ea_sprites"), DosAssets.get_portrait("rav"), DosAssets.get_ui("items_icons"), DosAssets.get_tiles(5)]
	OwnPictures.use(_campaign({"pictures": {
		"tile/5/3": _picture("tile/5/3", Color.RED), "tile/5/250": _picture("tile/5/250", Color.BLUE),
		"figure/ea/2": _picture("figure/ea/2", Color.RED), "figure/ea/60": _picture("figure/ea/60", Color.BLUE, {"like": 5}),
		"figure/ea/61": _picture("figure/ea/61", Color.GREEN), "figure/el/80": _picture("figure/el/80", Color.GREEN),
		"figure/oa/55": _picture("figure/oa/55", Color.GREEN, {"like": 250}), "fallen/ea/3": _picture("fallen/ea/3", Color.RED),
		"portrait/rav": _picture("portrait/rav", Color.RED), "portrait/neu-1": _picture("portrait/neu-1", Color.BLUE),
		"item/20": _picture("item/20", Color.RED), "spell/15": _picture("spell/15", Color.RED), "screen/asr": _picture("screen/asr", Color.RED),
		"battle/9": _picture("battle/9", Color.RED), "ground/61": _picture("ground/61", Color.RED),
		"portrait/tmoen": {"modern": _png(Vector2i(256, 252), Color.RED)},
	}}))
	var tiles: Texture2D = DosAssets.get_tiles(5)
	chk(_pixel(tiles, 75, 5) == Color.RED and _pixel(tiles, 5, 605) == Color.BLUE and tiles.get_size() == Vector2(240, 624) \
		and _pixel(tiles, 5, 5) == _pixel(before[3], 5, 5), "Tiles: one replaced, one new, the others as before")
	chk(OwnPictures.tile_place(5, 250) == 250 and OwnPictures.tile_place(5, 103) == 3 and OwnPictures.tile_place(1, 250) == 50 and DosAssets.get_tiles(4) != tiles,
		"An own tile has its place; without one the picture of the last two digits counts, own or not")
	var units := DosAssets.get_sprite_sheet("ea_sprites")
	chk(_pixel(units, 31, 47) == Color.RED and _pixel(units, 0, 960) == Color.BLUE and units.get_size() == Vector2(32, 992) \
		and _pixel(units, 5, 12) == _pixel(before[0], 5, 12), "Figures: one replaced, two new")
	var fallen := DosAssets.get_sprite_sheet("ea_fallen").get_image()
	chk(fallen.get_region(Rect2i(0, 420, 16, 7)).get_data() == fallen.get_region(Rect2i(0, 35, 16, 7)).get_data() \
		and fallen.get_pixel(3, 23) == Color.RED and fallen.get_height() == 434 and fallen.get_pixel(5, 430).a == 0.0,
		"On the ground they lie like the original they follow, like their own picture, or are not shown")
	chk(DosAssets.get_sprite_sheet("el_sprites").get_size() == Vector2(96, 1296) and _pixel(DosAssets.get_sprite_sheet("el_sprites"), 95, 1295) == Color.GREEN,
		"A leader comes with his weapon")
	chk(_pixel(DosAssets.get_portrait("rav"), 1, 1) == Color.RED and _pixel(DosAssets.get_portrait("neu-1"), 1, 1) == Color.BLUE \
		and DosAssets.get_portrait("tmoen").get_size() == Vector2(64, 63) and DosAssets.get_portrait("nobody") == null, "Portraits; the modern form alone changes nothing in the original look")
	chk(DosAssets.get_ui("items_icons").get_size() == Vector2(320, 16) and _pixel(DosAssets.get_ui("items_icons"), 310, 8) == Color.RED \
		and DosAssets.get_ui("spells").get_size() == Vector2(105, 256), "Icons and spells")
	chk(_pixel(DosAssets.get_battle_bg(9), 1, 1) == Color.RED and DosAssets.get_battle_bg(8) == DosAssets.get_battle_bg(4) \
		and _pixel(DosAssets.get_battle_fg(61), 1, 1) == Color.RED and DosAssets.get_battle_fg(200) == DosAssets.get_battle_fg(60),
		"Battles; the last picture of the original stands in for one that is not there")
	Loc.set_mode(Loc.ENGLISH)
	var english := _pixel(DosAssets.get_screen("asr"), 9, 9)
	Loc.set_mode(Loc.GERMAN)
	chk(english == Color.RED and _pixel(DosAssets.get_screen("asr"), 9, 9) == Color.RED, "A screen counts in both languages")
	OwnPictures.use(_campaign({"pictures": {"screen/asr": _picture("screen/asr", Color.RED), "screen/asr_en": _picture("screen/asr", Color.BLUE),
		"window/menu_scroll": _picture("window/menu_scroll", Color.GREEN), "window/lmap_frame_en": _picture("window/lmap_frame_en", Color.BLUE),
		"window/battle_frame": _picture("window/battle_frame", Color.RED), "window/battle_digits_en": _picture("window/battle_digits_en", Color.BLUE)}}))
	var german := [_pixel(DosAssets.get_screen("asr"), 9, 9), _pixel(DosAssets.get_ui("menu_scroll"), 99, 9), _pixel(DosAssets.get_ui("lmap_frame"), 1, 1)]
	Loc.set_mode(Loc.ENGLISH)
	var in_english := [_pixel(DosAssets.get_screen("asr"), 9, 9), _pixel(DosAssets.get_ui("menu_scroll"), 99, 9), _pixel(DosAssets.get_ui("lmap_frame"), 1, 1)]
	Loc.set_mode(Loc.GERMAN)
	Loc.set_mode(Loc.ENGLISH)
	var digits := _pixel(DosAssets.get_battle("digits"), 1, 1)
	Loc.set_mode(Loc.GERMAN)
	chk(_pixel(DosAssets.get_battle("frame"), 1, 1) == Color.RED and _pixel(DosAssets.get_battle("digits"), 1, 1) != Color.BLUE and digits == Color.BLUE,
		"The frame and the digits of the battle screen")
	chk(german.slice(0, 2) == [Color.RED, Color.GREEN] and german[2] != Color.BLUE and in_english == [Color.BLUE, Color.GREEN, Color.BLUE],
		"Parts of the windows, and pictures of the English mode")
	OwnPictures.use(_campaign({"pictures": {"portrait/rav": _picture("portrait/rav", Color.GREEN)}}))
	chk(_pixel(DosAssets.get_portrait("rav"), 1, 1) == Color.GREEN and DosAssets.get_sprite_sheet("ea_sprites") == before[0], "Another campaign has only its own")
	OwnPictures.use({})
	chk([DosAssets.get_sprite_sheet("ea_sprites"), DosAssets.get_portrait("rav"), DosAssets.get_ui("items_icons"), DosAssets.get_tiles(5)] == before,
		"The original has its pictures again")


func _test_modern() -> void:
	print("-- the modern look")
	var original := DosAssets.get_portrait("rav")
	var fine := func(id: String, color: Color) -> Dictionary: return {"modern": _png(OwnPictures.size_of(id) * 4, color)}
	OwnPictures.use(_campaign({"pictures": {
		"tile/5/3": _picture("tile/5/3", Color.RED).merged(fine.call("tile/5/3", Color.BLUE)), "tile/5/250": fine.call("tile/5/250", Color.BLUE),
		"figure/el/7": fine.call("figure/el/7", Color.GREEN), "item/20": fine.call("item/20", Color.GREEN), "spell/2": fine.call("spell/2", Color.GREEN),
		"portrait/rav": fine.call("portrait/rav", Color.GREEN), "ground/61": fine.call("ground/61", Color.GREEN), "battle/2": fine.call("battle/2", Color.GREEN)}}))
	chk(OwnPictures.fine("tiles/mappic5.png", Rect2(72, 0, 24, 24)).is_empty() and DosAssets.get_portrait("rav") == original and OwnPictures.tile_place(5, 250) == 50,
		"The original look does not show it")
	GraphicsMode.look = GraphicsMode.Look.MODERN
	var tile := OwnPictures.fine("tiles/mappic5.png", Rect2(72, 0, 24, 24))
	chk(tile[1] == Rect2(0, 0, 24, 24) and tile[0].get_size() == Vector2(24, 24) and tile[0].get_image().get_size() == Vector2i(96, 96) and _pixel(tile[0], 95, 95) == Color.BLUE,
		"A tile, four times as fine in the same size")
	chk(OwnPictures.tile_place(5, 250) == 250 and not OwnPictures.fine("tiles/mappic5.png", Rect2(0, 600, 24, 24)).is_empty() \
		and OwnPictures.fine("tiles/mappic5.png", Rect2(24, 600, 24, 24)).is_empty() and OwnPictures.fine("tiles/mappic4.png", Rect2(72, 0, 24, 24)).is_empty(), "A new tile; the others have none")
	chk(OwnPictures.fine("dos/sprites/el_sprites.png", Rect2(80, 112, 16, 16))[1] == Rect2(80, 0, 16, 16) and OwnPictures.fine("dos/sprites/el_sprites.png", Rect2(80, 96, 16, 16)).is_empty(),
		"The last picture of a leader's weapon")
	chk(not OwnPictures.fine("dos/ui/items_icons.png", Rect2(304, 0, 16, 16)).is_empty() and OwnPictures.fine("dos/ui/spells.png", Rect2(90, 32, 15, 16))[1] == Rect2(90, 0, 15, 16), "An icon, a spell")
	chk(DosAssets.get_portrait("rav").get_size() == Vector2(64, 63) and DosAssets.get_portrait("rav").get_image().get_size() == Vector2i(256, 252) \
		and _pixel(DosAssets.get_battle_fg(61), 1, 1) == Color.GREEN and _pixel(DosAssets.get_battle_bg(2), 1, 1) == Color.GREEN,
		"Whole pictures")
	GraphicsMode.look = GraphicsMode.Look.ORIGINAL
	chk(DosAssets.get_portrait("rav") == original, "Back in the original look")
	OwnPictures.use({})


func _test_shipped() -> void:
	print("-- the finer pictures of the original")
	var original := DosAssets.get_portrait("rav")
	GraphicsMode.look = GraphicsMode.Look.MODERN
	var fine := DosAssets.get_portrait("rav")
	chk(original.get_image().get_size() == Vector2i(64, 63) and fine.get_size() == Vector2(64, 63) and fine.get_image().get_size() == Vector2i(256, 252),
		"A portrait in both looks: the same size, four times as fine")
	OwnPictures.use(_campaign({"pictures": {"portrait/rav": _picture("portrait/rav", Color.GREEN)}}))
	chk(_pixel(DosAssets.get_portrait("rav"), 1, 1) == Color.GREEN, "What a campaign puts in its place comes first")
	var leader := "dos/sprites/el_sprites.png"
	var both: Array = OwnPictures.fine(leader, Rect2(16, 16, 16, 16))
	chk(both.size() == 2 and both[0].get_size() == Vector2(32, 16) and both[1] == Rect2(16, 0, 16, 16), "The second picture of a leader")
	chk(OwnPictures.fine(leader, Rect2(32, 16, 16, 16)).is_empty(), "His thrown weapon stays the one of the original")
	OwnPictures.use(_campaign({"pictures": {"figure/el/1": _picture("figure/el/1", Color.GREEN, {"like": 1})}}))
	chk(OwnPictures.fine(leader, Rect2(16, 16, 16, 16)).is_empty(), "Another figure in his place does not turn into him")
	GraphicsMode.look = GraphicsMode.Look.ORIGINAL
	OwnPictures.use({})
	chk(DosAssets.get_portrait("rav") == original, "The original look keeps its pixels")


func _test_rules() -> void:
	print("-- what pictures say of the rules")
	var eng := DogEngine.new()
	eng.init_data()
	var usual: Dictionary = eng.data.tile_table[int(eng.data.lfc_tables["5"][3])]
	eng.data.use_campaign(_campaign({"pictures": {"tile/5/3": _picture("tile/5/3", Color.RED, {"terrain": 7}), "tile/5/150": _picture("tile/5/150", Color.RED, {"terrain": 9}),
		"figure/ea/60": _picture("figure/ea/60", Color.RED, {"like": 5}), "figure/oa/60": _picture("figure/oa/60", Color.RED, {"like": 14}),
		"figure/ea/61": _picture("figure/ea/61", Color.RED)}}, {"terrain": {"150": 11}}))
	chk(eng.data.tile_entry(1, 3) == eng.data.tile_table[7] and eng.data.tile_entry(1, 150) == eng.data.tile_table[11], "Terrain: that of the picture, before it that of the mission")
	var kinds := [[80, 60, false], [80, 61, false], [9, 60, true], [80, 5, false]].map(func(c: Array) -> int:
		return eng.rules._battle_kind({"kind": "unit"}, {"id": c[0], "combat_archetype": c[1]}, c[2], false, false))
	chk(kinds == [DogBattle.Kind.BOW, DogBattle.Kind.MELEE, DogBattle.Kind.BOW, DogBattle.Kind.BOW], "Way of fighting: that of the figure a new one follows (%s)" % str(kinds))
	eng.data.use_campaign(_campaign())
	chk(eng.data.tile_entry(1, 3) == usual and eng.data.fighting_figure({"id": 80, "combat_archetype": 60}) == 60, "Another campaign has nothing of it")
	eng.data.use_campaign({})


func _blue(size: Vector2i) -> Image:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLUE)
	return image


func _test_pictures_check() -> void:
	print("-- refused pictures")
	var id := "tile/5/3"
	chk(CampaignLibrary.check(_campaign({"pictures": {id: {"pixel": _png(Vector2i(24, 24), Color.RED), "modern": _png(Vector2i(96, 96), Color.RED), "name": "Gras", "terrain": 390,
		"layers": {"pixel": [{"name": "Boden", "png": _png(Vector2i(24, 24), Color.RED), "hidden": true, "opacity": 128}]}}}})).is_empty(), "A usable picture with all it can have")
	for bad_id in ["tile/0/3", "tile/21/3", "tile/5/256", "tile/5/03", "tile/5", "figure/xx/3", "figure/el/256", "portrait/../a", "portrait/Rav", "item/0", "spell/100", "battle/100",
			"ground/256", "screen/", "window/nothing", "window/items_icons", "other/1", ""]:
		var err := CampaignLibrary.check(_campaign({"pictures": {bad_id: {"pixel": _png(Vector2i(24, 24), Color.RED)}}}))
		chk(err.begins_with("Fehler in pictures"), "Refused: the id \"%s\" (%s)" % [bad_id, err])
	for lossy in [false, true]:
		for alpha in [1.0, 0.5]:
			var image := Image.create_empty(96, 96, false, Image.FORMAT_RGBA8)
			image.fill(Color(1, 0, 0, alpha))
			var webp := Marshalls.raw_to_base64(image.save_webp_to_buffer(lossy, 0.8))
			chk(CampaignLibrary.check(_campaign({"pictures": {id: {"modern": webp}}})).is_empty() \
				and CampaignLibrary.check(_campaign({"pictures": {id: {"pixel": webp}}})).contains(id) \
				and CampaignLibrary.check(_campaign({"pictures": {"item/3": {"modern": webp}}})).contains("64 x 64"), "WebP for the modern look, lossy %s, alpha %s" % [lossy, alpha])
	OwnPictures.use(_campaign({"pictures": {"portrait/rav": {"modern": Marshalls.raw_to_base64(_blue(Vector2i(256, 252)).save_webp_to_buffer(true, 0.8))}}}))
	GraphicsMode.look = GraphicsMode.Look.MODERN
	chk(_pixel(DosAssets.get_portrait("rav"), 5, 5).b > 0.9, "It is shown")
	GraphicsMode.look = GraphicsMode.Look.ORIGINAL
	OwnPictures.use({})
	var whole := Marshalls.base64_to_raw(_png(Vector2i(24, 24), Color.RED))
	for bad in [[{"pixel": _png(Vector2i(24, 23), Color.RED)}, "24 x 24"], [{"modern": _png(Vector2i(24, 24), Color.RED)}, "96 x 96"],
			[{"pixel": Marshalls.raw_to_base64(whole.slice(0, 40))}, "beschädigt"], [{"pixel": "AAAA"}, "beschädigt"], [{"name": "Gras"}, "fehlt"],
			[{"pixel": _png(Vector2i(24, 24), Color.RED), "terrain": 391}, "terrain"], [{"pixel": 3}, "pixel"], [{"pixel": "AAAA", "like": 256}, "like"]]:
		var err := CampaignLibrary.check(_campaign({"pictures": {id: bad[0]}}))
		chk(err.contains(bad[1]), "Refused: %s" % err)
	chk(not CampaignLibrary.check(_campaign({"pictures": []})).is_empty(), "Refused: pictures that are a list")


# -------------------------------------------------------------------- values

static func _read(doc: Dictionary) -> Dictionary:
	return CampaignLibrary.parse(JSON.stringify(doc).to_utf8_buffer())


func _test_values() -> void:
	print("-- single values")
	var eng := DogEngine.new()
	eng.init_data()
	var data := eng.data
	var item: Dictionary = data.items[3].duplicate(true)
	var unit: Dictionary = data.recruit_units[0].duplicate(true)
	var doc := _read(_campaign({"values": {
		"items": {"15": {"name": "Neuer Ring", "ap_bonus": 1}, "3": {"ap_bonus": 55}, "16": {"name": "Noch einer"}, "4": {"special": null}},
		"spells": {"0": {"mp_cost": [9, 9, 9]}}, "start_armies": {"0": {"squad": {"ap": 77}}}, "enemy_equipment_names": {"4": "Probe"},
		"recruit_units": {"61": unit.merged({"name": "Neue"}, true)}, "tile_table": {"2": {"foot": {"cost": 999}}}, "classes": {"1": {"rank": 2}}}}))
	chk(CampaignLibrary.check(doc).is_empty() and not doc.has("values"), "Read into the tables (%s)" % CampaignLibrary.check(doc))
	var foot: Dictionary = data.tile_table[2]["foot"]
	data.use_campaign(doc)
	chk(int(data.items[3]["ap_bonus"]) == 55 and str(data.items[3]["name"]) == str(item["name"]) and data.items.size() == 17 and str(data.items[16]["name"]) == "Noch einer" \
		and data.items[4]["special"] == null, "Items: one field, two new ones, one without its magic")
	chk(int(data.spells[0]["mp_cost"][2]) == 9 and data.spells.size() == 18 and not data.aoe_tables.is_empty() and str(data.enemy_equipment_names[4]) == "Probe" \
		and data.recruit_units.size() == 62 and int(data.classes[1]["rank"]) == 2, "Spells, names, units and classes")
	var squad: Dictionary = data.start_armies["leaders"][0]["squad"]
	chk(int(squad["ap"]) == 77 and squad.has("vp") and int(data.tile_table[2]["foot"]["cost"]) == 999 and data.tile_table[2]["foot"]["bonus"] == foot["bonus"],
		"Fields inside of fields; what stands beside them stays")
	data.use_campaign({})
	chk(data.items[3] == item and data.items.size() == 15 and data.tile_table[2]["foot"] == foot, "The original has its own again")
	var own: Array = data.items.duplicate(true)
	own[3]["ap_bonus"] = 20
	own[3]["vp_bonus"] = 21
	doc = _read(_campaign({"tables": {"items": own}, "values": {"items": {"3": {"ap_bonus": 30}}}}))
	chk(int(doc["tables"]["items"][3]["ap_bonus"]) == 30 and int(doc["tables"]["items"][3]["vp_bonus"]) == 21, "They stand above the tables of the file")
	doc = _campaign({"values": {"items": {"3": {"ap_bonus": 30}}}})
	doc = CampaignLibrary.parse(CampaignCodec.encode(doc))
	chk(CampaignLibrary.check(doc).is_empty() and int(doc["tables"]["items"][3]["ap_bonus"]) == 30, "The same from the compact form")


func _test_values_check() -> void:
	print("-- refused values")
	for bad in [[[], "values"], [{"levels": {}}, "values / levels"], [{"items": []}, "values / items"], [{"items": {"17": {"name": "x"}}}, "values / items / 17"],
			[{"items": {"x": {}}}, "values / items / x"], [{"items": {"-1": {}}}, "values / items / -1"], [{"items": {"03": {}}}, "values / items / 03"],
			[{"items": {"15": {"ap_bonus": 1}}}, "tables / items 16 / name"], [{"items": {"3": 5}}, "tables / items 4"], [{"items": {"3": {"ap_bonus": "x"}}}, "tables / items 4 / ap bonus"],
			[{"classes": {"1": {"rank": null}}}, "tables / classes 2 / rank"], [{"spells": {"18": {"name": "x"}}}, "tables / spells / spells 19 / mp cost"]]:
		var err := CampaignLibrary.check(_read(_campaign({"values": bad[0]})))
		chk(err == "Fehler in " + bad[1], "Refused: %s" % err)
	chk(CampaignLibrary.check(_read(_campaign({"tables": 5, "values": {"items": {}}}))) == "Fehler in tables", "Refused: tables that are a number")


# ---------------------------------------------------------------------- the game

func _test_game() -> void:
	print("-- in the game")
	var m: Node = load("res://src/Main.tscn").instantiate()
	m.start_agent_api = false
	m.save_dir = SAVE_DIR
	root.add_child(m)
	await process_frame
	m.flow.use_campaign(Campaign.new(_campaign({"pictures": {"tile/5/0": _picture("tile/5/0", Color.RED), "screen/titelbox": _picture("screen/titelbox", Color.BLUE)}},
		{"tile_set": 5, "battle_background": 77})))
	m.flow.start_mission(1, false)
	m.flow.begin_play()
	await process_frame
	var st: DogState = m.dog_engine.state
	chk(_pixel(DosAssets.get_tiles(m.dog_engine.data.tile_set(st.level)), 0, 0) == Color.RED and _pixel(DosAssets.get_screen("titelbox"), 0, 0) == Color.BLUE, "The campaign brings its pictures")
	m.flow.use_campaign(Campaign.new())
	chk(_pixel(DosAssets.get_tiles(5), 0, 0) != Color.RED and _pixel(DosAssets.get_screen("titelbox"), 0, 0) != Color.BLUE, "They go with it")
	m.queue_free()
	await process_frame
