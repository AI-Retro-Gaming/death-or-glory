## What an own campaign adds behind the records of the original: heroes, spells, and equipment that is worth something.
extends SceneTree

const CampaignLibrary := preload("res://src/app/CampaignLibrary.gd")
const DogEntities := preload("res://src/dog/DogEntities.gd")
const SaveCodec := preload("res://src/app/SaveCodec.gd")
const Sprites := preload("res://src/ui/Sprites.gd")
const StoryText := preload("res://src/core/StoryText.gd")
const TEMPLATE := "res://data/templates/original_missions.json"

var passed := 0
var failed := 0
var template: Dictionary


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


func _init() -> void:
	template = JSON.parse_string(FileAccess.get_file_as_string(TEMPLATE))
	var eng := DogEngine.new()
	eng.init_data()
	_test_original(eng)
	_test_hero(eng)
	_test_spell(eng)
	_test_equipment(eng)
	_test_check()
	print("ADDED RECORDS SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


## The first mission of the original with `changes` in its record, and `values` for the campaign.
func _campaign(changes: Dictionary, values: Dictionary) -> Dictionary:
	var m: Dictionary = template["missions"][0].duplicate(true)
	m.merge(changes, true)
	return CampaignLibrary.parse(JSON.stringify({"format": "morgan-campaign", "version": 1, "id": "test", "name": "Die Probe", "missions": [m], "values": values}).to_utf8_buffer())


func _raven(eng: DogEngine, changes: Dictionary) -> Dictionary:
	var rec: Dictionary = eng.data.start_armies["leaders"][0].duplicate(true)
	rec.merge(changes, true)
	return rec


func _test_original(eng: DogEngine) -> void:
	print("-- the original")
	chk(eng.data.hero_keys() == ["Raven", "Cerano", "Armitas", "Berettar", "Nyana", "Xhor", "Tscharkas", "Werthas"], "It has its eight heroes")
	var ids: Array = DogEntities.HERO_IDS.values()
	var used := {}
	for id in ids + DogEntities.ENEMY_SLOT_IDS:
		for k in range(9):
			var one: int = id + k if id != DogEntities.RAVEN_ID or k == 0 else k
			chk(not used.has(one) and one != DogState.MARKER_ID, "Figure %d is one" % one) if used.has(one) or one == DogState.MARKER_ID else null
			used[one] = true
	chk(used.size() == (ids.size() + 8) * 9, "Every hero and unit has a number of its own")


func _test_hero(eng: DogEngine) -> void:
	print("-- a ninth hero")
	var rec := _raven(eng, {"name": "Lyra", "title": "Jägerin", "ap": 21, "portrait": "nya", "portrait_id": 104, "recruit_types": [0, 1], "next_classes": [0, 1]})
	var heroes: Array = template["missions"][0]["own_heroes"].duplicate(true) + [{"hero": "Hero9", "x": 24, "y": 37, "squad_count": 3}]
	var doc := _campaign({"own_heroes": heroes, "must_survive": ["Hero9"], "briefing": {}}, {"start_armies": {"8": rec}})
	chk(CampaignLibrary.check(doc).is_empty(), "The campaign can be played (%s)" % CampaignLibrary.check(doc))
	eng.data.use_campaign(doc)
	chk(eng.data.hero_keys().size() == 9 and eng.data.hero_keys()[8] == "Hero9", "There are nine")
	chk(bool(eng.prepare_level(1)["ok"]), "The mission begins")
	var id: int = eng.state.hero_ids_by_name.get("Hero9", -1)
	var lyra: Dictionary = eng.state.get_entity(id)
	chk(id == 200 and str(lyra["name"]) == "Lyra" and int(lyra["ap"]) == 21 and eng.state.recruiters.has(id), "She takes part and recruits")
	chk(bool(eng.deploy_level(false)["ok"]) and int(lyra["x"]) == 24 and lyra["unit_ids"].size() == 3 and lyra["unit_ids"][0] == 201, "She stands on the map with her units")
	chk(Sprites.figure(lyra, lyra) == {"sheet": "ol", "row": 4} and Sprites.weapon(lyra)["row"] == 0, "Her figure is one of the heroes', her weapon that of Raven")
	chk(StoryText.speaker_id("hero:Hero9") == 200, "She can speak")
	StoryText.campaign = doc
	chk(StoryText.briefing(1, false)["loss"].contains(str(rec["name"])), "The briefing names her: %s" % StoryText.briefing(1, false)["loss"])
	StoryText.campaign = {}
	var saved: Dictionary = eng.state.to_dict()
	var again := DogState.new()
	again.from_dict(JSON.parse_string(JSON.stringify(saved)))
	chk(int(again.get_entity(200)["ap"]) == 21 and int(again.hero_ids_by_name["Hero9"]) == 200, "She is in a save")
	eng.set_party({"gold": 5, "heroes": {"Hero9": {"class": 2, "items": [1, 0, 0]}}}, 1)
	chk(eng.state.benched_heroes.size() == 9 and int(eng.state.benched_heroes["Hero9"]["equip_slots"][0]) == 1, "A test play can give her a class and items")
	eng.data.use_campaign({})
	eng.set_party({}, 1)
	chk(eng.state.benched_heroes.size() == 8, "The original has eight again")


func _test_spell(eng: DogEngine) -> void:
	print("-- a nineteenth spell")
	var spell: Dictionary = eng.data.spells[1].duplicate(true)
	spell["name"] = "Sternenregen"
	var last: Dictionary = spell.duplicate(true)
	var added := {}
	for id in range(18, 28):
		added[str(id)] = last
	added["18"] = spell
	# ST 2 of spell 18, ST 3 of spell 27, and spell 17 of the original.
	var mask := "0x%X" % ((2 << 32) | (3 << 50) | (1 << 31))
	var doc := _campaign({}, {"spells": added, "start_armies": {"0": {"spell_mask_hex": mask, "mp": 40, "max_mp": 40}}})
	chk(CampaignLibrary.check(doc).is_empty(), "The campaign can be played (%s)" % CampaignLibrary.check(doc))
	eng.data.use_campaign(doc)
	eng.start_level(1)
	var raven: Dictionary = eng.state.get_entity(9)
	chk([17, 18, 19, 26, 27].map(func(id: int) -> int: return eng.leader_spell_max_st(raven, id)) == [1, 2, 0, 0, 3], "He knows the 18th, 19th and 28th")
	var again := DogState.new()
	again.from_dict(JSON.parse_string(JSON.stringify(eng.state.to_dict())))
	chk(int(again.get_entity(9)["spell_mask"]) == int(raven["spell_mask"]), "A save keeps them")
	var before := int(raven["mp"])
	var r: Dictionary = eng.cast_spell(9, 18, 1, int(raven["x"]) + 4, int(raven["y"]))
	chk(bool(r["ok"]) and int(raven["mp"]) == before - int(spell["mp_cost"][0]), "He casts it (%s)" % r.get("error", ""))
	eng.data.use_campaign({})


func _test_equipment(eng: DogEngine) -> void:
	print("-- equipment")
	var army: Array = template["missions"][0]["army"].duplicate(true)
	army[0].merge({"equip_slots": [1, 44, 44]}, true)
	army[1].merge({"equip_slots": [1, 44, 0], "equip_ap_bonus": 9}, true)
	for key in ["equip_ap_bonus", "equip_vp_bonus"]:
		army[0].erase(key)
	army[1].erase("equip_vp_bonus")
	var doc := _campaign({"army": army}, {"enemy_equipment_names": {"2": {"vp": 7}, "44": {"name": "Drachenschuppe", "ap": 2, "vp": 5}}})
	chk(CampaignLibrary.check(doc).is_empty(), "The campaign can be played (%s)" % CampaignLibrary.check(doc))
	eng.data.use_campaign(doc)
	eng.start_level(1)
	var first: Dictionary = eng.armies.slot_lead(0)
	var second: Dictionary = eng.armies.slot_lead(1)
	chk([first["equip_ap_bonus"], first["equip_vp_bonus"]] == [3, 5], "What is in his hands adds up")
	chk([second["equip_ap_bonus"], second["equip_vp_bonus"]] == [9, 5], "A number of his own counts more")
	chk(eng.data.equipment_bonus([1, 2, 5]) == Vector2i(1, 7), "One value of an original piece can be another; the storage does not count")
	chk(eng.data.equipment_name(44, 2) == "Drachenschuppe" and eng.data.equipment_name(2, 2) == "Schild", "Names of new and of original pieces")
	eng.data.use_campaign({})


func _test_check() -> void:
	print("-- refused")
	var strangers: Array = template["missions"][0]["own_heroes"] + [{"hero": "Hero9", "x": 4, "y": 4}]
	chk(CampaignLibrary.check(_campaign({"own_heroes": strangers}, {})).contains("Hero9"), "A hero without a record")
	chk(CampaignLibrary.check(_campaign({"events": [{"id": "e", "at": "round", "do": [{"type": "appear", "hero": "Hero10", "x": 4, "y": 4}]}]}, {})).contains("Hero10"), "One an event brings")
	chk(not CampaignLibrary.check(_campaign({"own_heroes": [{"hero": "Hero23", "x": 4, "y": 4}]}, {})).is_empty(), "A hero behind the last one")
