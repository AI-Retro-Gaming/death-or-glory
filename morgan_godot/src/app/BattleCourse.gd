## The course of a fight for the battle screen of the 3D view: the fight of the rules (DogBattle) is run to its end, and
## it is written down who is where, who meets whom, what flies at whom, when somebody falls and how many are left. The view
## only has to show it. Times are frames, places the pixels of the original's battle picture.
##
## { frames, left, right: [{ lane, path: [[frame, x]…], meets: [[from, to]…], falls: frame or -1 }…],
##   flights: [{ kind: "arrow" | "spear" | "weapon", left: whether it comes from there, by: lane, lane: at whom, start, end,
##   hits }…], strengths: [[frame, left, right]…] }; lane -1: a leader who fights alone, he stays where he stands.
extends RefCounted

const LEADER := -1
## So long the picture stays when nothing happens any more.
const REST := 30


## Who fights in a lane, as long as he stands.
class Track:
	var fighter: DogBattle.Fighter
	var lane: int
	var path: Array = []
	var meets: Array = []
	var falls := -1
	var _x: int
	var _step := 0
	var _phase: int

	func _init(of_fighter: DogBattle.Fighter, in_lane: int) -> void:
		fighter = of_fighter
		lane = in_lane
		_x = fighter.x
		_phase = fighter.phase
		path.append([0, _x])

	## Notes what frame `now` has changed; true when there was something. Two who are locked push each other to and fro:
	## that is one place.
	func follow(now: int) -> bool:
		if falls >= 0:
			return false
		var was_locked := _phase == DogBattle.LOCKED
		var is_locked := fighter.phase == DogBattle.LOCKED
		if is_locked and not was_locked:
			meets.append([now, now])
		if was_locked:
			meets[-1][1] = now
		if was_locked != is_locked:
			_note(now, fighter.x)
			_step = 0
		elif not is_locked and fighter.x - _x != _step:
			_note(now - 1, _x)
			_step = fighter.x - _x
		var has_changed := is_locked or was_locked or fighter.x != _x
		_x = fighter.x
		_phase = fighter.phase
		if _phase >= DogBattle.FALLING:
			fall(now)
		return has_changed or falls == now

	func fall(now: int) -> void:
		falls = now
		_note(now, _x)

	func _note(frame: int, x: int) -> void:
		if path[-1][0] < frame:
			path.append([frame, x])

	func end(now: int) -> Dictionary:
		if falls < 0:
			_note(now, _x)
		return {"lane": lane, "path": path, "meets": meets, "falls": falls}


var _fight: DogBattle
var _left: Array = []
var _right: Array = []
var _flights: Array = []
var _strengths: Array = []
## What is in the air: a leader's weapon, a spear or "arrow" -> its flight; and the number of its last throw.
var _flying := {}
var _thrown := {}


## `fight` is the one of BattleReport.build.
static func of(fight: Dictionary) -> Dictionary:
	return new(fight)._run()


func _init(fight: Dictionary) -> void:
	var coins: Array = (fight["coins"] as Array).duplicate()
	_fight = DogBattle.new(fight["setup"], func() -> int: return coins.pop_front())
	_left = [] if _fight.left_alone else _tracks(_fight.left)
	_right = [] if _fight.right_alone else _tracks(_fight.right)
	_strengths = [[0, _fight.left_le, _fight.right_le]]


static func _tracks(lanes: Array) -> Array:
	return range(lanes.size()).filter(func(i: int) -> bool: return lanes[i].manned).map(
		func(i: int) -> Track: return Track.new(lanes[i], i))


func _run() -> Dictionary:
	var last := 0
	while not _fight.is_over():
		_fight.step()
		if _follow(_fight.frame):
			last = _fight.frame
	var end := mini(last + REST, _fight.frame)
	for flight: Dictionary in _flying.values():
		flight["end"] = end
	return {"frames": end, "left": _side(_left, 1, DogBattle.LEFT_HOME, end), "right": _side(_right, 2, DogBattle.RIGHT_HOME, end),
		"flights": _flights, "strengths": _strengths}


func _side(tracks: Array, side: int, home: int, end: int) -> Array:
	if not tracks.is_empty():
		return tracks.map(func(track: Track) -> Dictionary: return track.end(end))
	var fallen := _strengths.filter(func(now: Array) -> bool: return now[side] == 0)
	return [{"lane": LEADER, "path": [[0, home]], "meets": [], "falls": -1 if fallen.is_empty() else fallen[0][0]}]


## Writes down what frame `now` has changed; true when there was something.
func _follow(now: int) -> bool:
	var has_moved := false
	for track: Track in _left + _right:
		has_moved = track.follow(now) or has_moved
	_note_strengths(now, _strengths[-1][1] if _fight.mode == 5 else _fight.left_le)
	_follow_arrow(now)
	_follow_weapon(now, _fight.left_weapon, true)
	_follow_weapon(now, _fight.right_weapon, false)
	for spear: DogBattle.Spear in _fight.spears:
		_follow_spear(now, spear)
	return has_moved or not _flying.is_empty() or _strengths[-1][0] == now


func _note_strengths(now: int, left: int) -> void:
	var before: Array = _strengths[-1]
	if before[1] != left or before[2] != _fight.right_le:
		if before[0] == now:
			_strengths.pop_back()
		_strengths.append([now, left, _fight.right_le])


func _follow_arrow(now: int) -> void:
	var is_flying := _fight.arrow_frame > 0
	var is_left := _fight.mode < 9
	if is_flying and not _flying.has("arrow"):
		var archers := _left if is_left else _right
		var shot := _flights.filter(func(flight: Dictionary) -> bool: return flight["kind"] == "arrow").size()
		var is_alone := _fight.right_alone if is_left else _fight.left_alone
		_take_off("arrow", "arrow", is_left, archers[shot % archers.size()].lane, LEADER if is_alone else _fight.arrow_lane, now)
	elif not is_flying and _flying.has("arrow"):
		var has_hit := _has_lost(not is_left, now)
		if has_hit:
			_strike_somebody(_flying["arrow"], _right if is_left else _left, now)
		_land("arrow", now, has_hit)


## Archers also shoot at lanes nobody stands in (any more), and it counts: another one falls then.
func _strike_somebody(flight: Dictionary, others: Array, now: int) -> void:
	if flight["lane"] == LEADER or others.any(func(t: Track) -> bool: return t.lane == flight["lane"] and t.falls == now):
		return
	var standing := others.filter(func(t: Track) -> bool: return t.falls < 0)
	if not standing.is_empty():
		flight["lane"] = standing[-1].lane
		standing[-1].fall(now)


## A weapon that has struck may be thrown again in the same frame.
func _follow_weapon(now: int, weapon: DogBattle.Weapon, is_left: bool) -> void:
	if _flying.has(weapon) and (weapon.phase != DogBattle.FLYING or weapon.throws != _thrown[weapon]):
		_land(weapon, now, weapon.phase != DogBattle.MISSED)
	if weapon.phase == DogBattle.FLYING and weapon.throws != _thrown.get(weapon):
		_thrown[weapon] = weapon.throws
		_take_off(weapon, "weapon", is_left, LEADER, LEADER if _fight.mode == 3 else weapon.lane, now)


func _follow_spear(now: int, spear: DogBattle.Spear) -> void:
	if _flying.has(spear):
		if _fight.left_alone:
			if spear.x <= _fight.left_leader.x or not spear.flying or spear.waves != _thrown[spear]:
				_strike_leader(spear, now)
		elif not spear.flying or spear.waves != _thrown[spear]:
			if spear.struck >= 0:
				_flying[spear]["lane"] = spear.struck
			_land(spear, now, spear.struck >= 0)
	if spear.flying and spear.waves != _thrown.get(spear):
		_thrown[spear] = spear.waves
		_take_off(spear, "spear", false, spear.by, LEADER if _fight.left_alone else spear.by, now)


## Spears wound a leader as soon as they fly; seen it is when they reach him, those in the air share it.
func _strike_leader(spear: DogBattle.Spear, now: int) -> void:
	var lost: int = _strengths[-1][1] - _fight.left_le
	var share := ceili(lost / float(_flying.size()))
	_note_strengths(now, _strengths[-1][1] - share)
	_land(spear, now, share > 0)


func _has_lost(is_left: bool, now: int) -> bool:
	var side := 1 if is_left else 2
	return _strengths[-1][0] == now and _strengths[-1][side] < _strengths[-2][side]


func _take_off(what: Variant, kind: String, is_left: bool, by: int, lane: int, now: int) -> void:
	_flying[what] = {"kind": kind, "left": is_left, "by": by, "lane": lane, "start": now, "end": now, "hits": false}
	_flights.append(_flying[what])


func _land(what: Variant, now: int, hits: bool) -> void:
	_flying[what]["end"] = now
	_flying[what]["hits"] = hits
	_flying.erase(what)
