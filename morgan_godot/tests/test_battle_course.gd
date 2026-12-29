## The course of a fight (BattleCourse.gd) against the fight of the rules: every pair of kinds with many strengths.
## godot --headless --path morgan_godot --script res://tests/test_battle_course.gd
extends SceneTree

const BattleCourse := preload("res://src/app/BattleCourse.gd")
const GAMES := 40

var passed := 0
var failed := 0


func _init() -> void:
	print("=== the course of a fight ===")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var kinds: Array = DogBattle.Kind.keys()
	for left: int in kinds.size():
		for right: int in kinds.size():
			_test_pair(rng, left, right, ("%s against %s" % [kinds[left], kinds[right]]).to_lower())
	_test_two()
	print("=== %d passed, %d failed ===" % [passed, failed])
	quit(1 if failed > 0 else 0)


func chk(ok: bool, label: String) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("  [%s] %s" % ["PASS" if ok else "FAIL", label])


func _test_pair(rng: RandomNumberGenerator, left: int, right: int, label: String) -> void:
	var faults: Array = []
	for _i in GAMES:
		var strengths := [1 + rng.randi() % 9, 1 + rng.randi() % 9]
		var setup := {"left_kind": left, "right_kind": right, "left_le": strengths[0], "right_le": strengths[1],
			"left_budget": rng.randi() % (strengths[0] + 1), "right_budget": rng.randi() % (strengths[1] + 1),
			"left_bw": 4 + rng.randi() % 8, "right_bw": 4 + rng.randi() % 8}
		var coins := range(200).map(func(_n: int) -> int: return rng.randi() % 2)
		faults.append_array(_faults(setup, coins))
	chk(faults.is_empty(), "%s%s" % [label, "" if faults.is_empty() else ": %d faults, %s" % [faults.size(), faults[0]]])


## What the course of a fight says and the fight does not.
func _faults(setup: Dictionary, coins: Array) -> Array:
	var tosses := coins.duplicate()
	var fight := DogBattle.new(setup, func() -> int: return tosses.pop_front())
	fight.run()
	var course := BattleCourse.of({"setup": setup, "coins": coins})
	var faults: Array = []
	if course["strengths"][-1].slice(1) != [fight.left_le, fight.right_le]:
		faults.append("strengths %s" % str(course["strengths"][-1]))
	if _falls(course["left"]) != (int(fight.left_le == 0) if fight.left_alone else setup["left_le"] - fight.left_le):
		faults.append("the fallen on the left of %s" % str(setup))
	if _falls(course["right"]) != (int(fight.right_le == 0) if fight.right_alone else setup["right_le"] - fight.right_le):
		faults.append("the fallen on the right of %s" % str(setup))
	for flight: Dictionary in course["flights"]:
		if flight["start"] < 1 or flight["end"] <= flight["start"] or flight["end"] > course["frames"]:
			faults.append("flight %s" % str(flight))
	for track: Dictionary in course["left"] + course["right"]:
		var frames: Array = track["path"].map(func(point: Array) -> int: return point[0])
		if range(1, frames.size()).any(func(i: int) -> bool: return frames[i] <= frames[i - 1]):
			faults.append("path %s" % str(track["path"]))
	return faults


func _falls(side: Array) -> int:
	return side.filter(func(track: Dictionary) -> bool: return track["falls"] >= 0).size()


func _test_two() -> void:
	var setup := {"left_kind": 0, "right_kind": 0, "left_le": 3, "right_le": 2, "left_budget": 1, "right_budget": 2, "left_bw": 4, "right_bw": 5}
	var course := BattleCourse.of({"setup": setup, "coins": []})
	chk(course["left"].size() == 3 and course["right"].size() == 2, "Who has not come is not in it")
	chk(course["flights"].is_empty() and course["left"][0]["meets"].size() == 1, "Those who fight hand to hand meet and throw nothing")
	var course_length: int = course["frames"]
	chk(course_length < 500, "It is over soon after the last has fallen (%d)" % course_length)
