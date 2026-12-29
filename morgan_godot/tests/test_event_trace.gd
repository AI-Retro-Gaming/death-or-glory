## What a test play tells the editor (src/app/EventTrace.gd): the conditions of the events part by part, the actions, and
## the party that goes on to the next mission.
extends SceneTree

const EventTrace := preload("res://src/app/EventTrace.gd")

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
	var template: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/templates/original_missions.json"))
	var eng := DogEngine.new()
	eng.init_data()
	var m: Dictionary = template["missions"][0].duplicate(true)
	m["events"] = [
		{"id": "gift", "at": "move", "if": {"all": [{"type": "round", "n": 1}, {"not": {"type": "le", "who": "hero:Raven", "below": 5}}]},
			"do": [{"type": "treasure", "gold": 5}, {"type": "treasure", "item_id": 6}]},
		{"id": "late", "at": "move", "if": {"type": "round", "n": 3}, "do": [{"type": "win"}]}]
	m["victory"] = []
	m["defeat"] = []
	var doc := {"format": "morgan-campaign", "version": 1, "id": "test", "name": "Test", "starting_gold": 100, "missions": [m]}
	eng.data.use_campaign(JSON.parse_string(JSON.stringify(doc)))
	eng.set_party({"gold": 40, "bag": [2], "heroes": {"Raven": {"class": 3, "xp": 12, "items": [1, 0, 0]}}}, 7)
	eng.start_level(int(m["level"]), 7, true)
	var heard: Array = []
	var trace := EventTrace.new(eng, func(line: String) -> void: heard.append(JSON.parse_string(line)), "r1")
	eng.state.round_num = 1

	eng.events.check("move")
	chk(heard.size() == 4, "An event that is met, its two actions and one that is not met: %d lines" % heard.size())
	var parts: Dictionary = heard[0].get("parts", {})
	chk(heard[0]["id"] == "gift" and heard[0]["met"] and parts == {"if": true, "if/all/0": true, "if/all/1": true, "if/all/1/not": false},
		"Every part of the condition by its path: %s" % parts)
	chk(int(heard[1]["acted"]) == 0 and int(heard[2]["action"]) == 1, "The actions in their order")
	chk(heard[3]["id"] == "late" and not heard[3]["met"], "The one that is not met")
	eng.events.check("move")
	chk(heard.size() == 4, "Nothing new is not told again")
	eng.state.round_num = 2
	eng.events.check("move")
	eng.events.check("move")
	chk(heard.size() == 5 and heard[4]["again"] == "events" and int(heard[4]["index"]) == 1 and int(heard[4]["round"]) == 2, "In another round it says once that it is the same")
	chk(heard.all(func(line: Dictionary) -> bool: return line["run"] == "r1"), "Every line says which test play it belongs to")
	eng.state.round_num = 3
	eng.events.check("move")
	chk(heard[5]["id"] == "late" and heard[5]["met"] and eng.state.level_won, "It is told once it is met")

	trace.won(2)
	var party: Dictionary = heard[-1]["party"]
	chk(int(party["gold"]) == 45 and party["bag"].map(func(i: float) -> int: return int(i)).has(6), "Gold and the bag of the party: %s" % [party["bag"]])
	var raven: Dictionary = party["heroes"]["Raven"]
	chk(int(raven["class"]) == 3 and int(raven["xp"]) >= 12 and int(raven["items"][0]) == 1, "Class, points and items of a hero: %s" % raven)
	eng.set_party(party, 7)
	chk(int(eng.state.gold) == 45 and eng.state.party_bag.size() >= 2 and int(eng.state.benched_heroes["Raven"]["xp"]) == int(raven["xp"]), "The next mission takes that party")
	print("EVENT TRACE SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)
