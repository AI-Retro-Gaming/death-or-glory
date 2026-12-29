## What the 3D view flies past before a battle (src/app/Sights.gd), in all missions of the original.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")
const Sights := preload("res://src/app/Sights.gd")
const MISSIONS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 20]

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
	for mission: int in MISSIONS:
		_test_mission(mission)
	print("SIGHTS SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_mission(mission: int) -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, mission)
	var st := eng.state
	var sights := Sights.of(eng)
	var names: Array = sights.map(func(sight: Dictionary) -> String: return str(sight["name"]))
	chk(sights.size() >= 1 and sights.size() <= Sights.MOST, "Mission %d has something to see: %s" % [mission, names])
	chk(sights.all(func(sight: Dictionary) -> bool: return not st.is_fogged(sight["cell"][0], sight["cell"][1])), "... nothing of it under the fog")
	chk(names.all(func(name: String) -> bool: return names.count(name) == 1), "... nobody twice")
	for sight: Dictionary in sights:
		var who := st.get_entity(st.get_occ(sight["cell"][0], sight["cell"][1]))
		chk(sight["is_place"] or (str(who["kind"]) == "lead" and not st.is_allied_to_player(who)), "... %s is a leader of the enemy" % sight["name"])
