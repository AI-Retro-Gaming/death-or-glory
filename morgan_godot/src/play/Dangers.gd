## How many LE the enemies are likely to take from somebody in their round: who can strike him where he stands, how hard, and
## how many of them get past the friends beside him. What that is worth says Worth.gd.
extends RefCounted

const Odds := preload("res://src/play/Odds.gd")
const Scout := preload("res://src/play/Scout.gd")

## How surely somebody holds a cell who would fall there at the first blow.
const WEAK_HOLD := 0.3
## So many blows are as good as none.
const MANY := 9

var _scout: Scout
var _odds: Odds
## Whether the men stand in for their leaders (Shields.gd): then nobody relies on friends who fall at the first blow.
var _are_shielded: bool
## How surely somebody holds a cell: (id, cell index) -> 0 to 1.
var _holds := {}
## What the ground beside a cell adds to a blow: (kind of movement, cell) -> points of attack.
var _footings := {}


func _init(scout: Scout, are_shielded: bool) -> void:
	_scout = scout
	_odds = Odds.new(scout)
	_are_shielded = are_shielded


## The battle has changed.
func forget() -> void:
	_odds.forget()
	_holds.clear()
	_footings.clear()


## What a figure that has so many LE is likely to lose on a cell as its friends stand now; `gone`: an enemy who will not be
## there any more.
func losses(f: Dictionary, at: Vector2i, le: int, gone: Dictionary = {}) -> float:
	var beside := _scout.friends_beside(f, at) if _are_shielded and Scout.is_leader(f) else {}
	var foes := _assailants(at, beside.keys()).filter(func(foe: Dictionary) -> bool: return foe != gone)
	return _sum(f, at, le, foes, _strikes(foes.size(), _scout.open_sides(f, at), beside))


## The same if friends stood only on these cells beside it: cell -> figure.
func losses_among(f: Dictionary, at: Vector2i, beside: Dictionary) -> float:
	var foes := _assailants(at, beside.keys() + _scout.friends_beside(f, at).keys())
	return _sum(f, at, int(f["le"]), foes, _strikes(foes.size(), _scout.sides(at).size() - beside.size(), beside))


## How surely somebody holds a cell, 0 to 1: whoever falls at the first blow leaves a gap for the second.
func hold(man: Dictionary, at: Vector2i) -> float:
	var key := Vector2i(int(man["id"]), DogState.cell_idx(at.x, at.y))
	if not _holds.has(key):
		_holds[key] = lerpf(1.0, WEAK_HOLD, clampf(2.0 * _hardest_blow(man, at) / int(man["le"]) - 1.0, 0.0, 1.0))
	return _holds[key]


## What a fight between an own figure and an enemy costs, see Odds.of(); the touch of a ghoul's people kills.
func fight(f: Dictionary, le: int, foe: Dictionary, blows: Vector2i, is_mine: bool) -> Vector4:
	var out := _odds.of(f, le, foe, blows, is_mine)
	return Vector4(le, out.y, 1.0, out.w) if _scout.turns_the_dead(foe) else out


## What it costs both when an own figure strikes an enemy from a cell, as fight().
func strike(f: Dictionary, from: Vector2i, foe: Dictionary) -> Vector4:
	var eng := _scout.eng
	var there := Scout.cell_of(foe)
	var power := _scout.power(f, from)
	var foe_power := _scout.power_of_foe(foe)
	var more := power.x + eng.terrain_mod(f, from.x, from.y) - foe_power.y - eng.terrain_mod(foe, there.x, there.y)
	return fight(f, int(f["le"]), foe, Vector2i(more, foe_power.x - power.y), true)


## The same when an enemy strikes an own figure on a cell, from the best ground beside it.
func blow(foe: Dictionary, f: Dictionary, at: Vector2i) -> Vector4:
	var power := _scout.power(f, at)
	return _blow(foe, f, int(f["le"]), at, power.x, power.y + _scout.eng.terrain_mod(f, at.x, at.y))


## `attack` and `guard`: attack and defence of the figure that is struck, the ground under it included in the defence.
func _blow(foe: Dictionary, f: Dictionary, le: int, at: Vector2i, attack: int, guard: int) -> Vector4:
	var foe_power := _scout.power_of_foe(foe)
	return fight(f, le, foe, Vector2i(attack - foe_power.y, foe_power.x + _footing(foe, at) - guard), false)


## The enemies who can strike somebody on a cell, or could as soon as one of those beside it has fallen.
func _assailants(at: Vector2i, beside: Array) -> Array:
	if beside.is_empty():
		return _scout.threats(DogState.cell_idx(at.x, at.y))
	var all := {}
	for cell: Vector2i in [at] + beside:
		for foe: Dictionary in _scout.threats(DogState.cell_idx(cell.x, cell.y)):
			all[int(foe["id"])] = foe
	return all.values()


## How many of so many enemies get at somebody with so many open sides: for each of the others some have to strike down one
## of the friends who close the other sides.
func _strikes(foes: int, open: int, beside: Dictionary) -> int:
	if beside.is_empty() or foes <= open:
		return open
	var least := MANY
	for cell: Vector2i in beside:
		var lost := _hardest_blow(beside[cell], cell)
		least = mini(least, MANY if lost == 0.0 else ceili(int(beside[cell]["le"]) / lost))
	return open + floori((foes - open) / (least + 1.0))


func _hardest_blow(man: Dictionary, at: Vector2i) -> float:
	return _sum(man, at, int(man["le"]), _scout.threats(DogState.cell_idx(at.x, at.y)), 1)


## How many LE so many blows of some enemies cost a figure on a cell that has `le`, the hardest first, and their spells.
func _sum(f: Dictionary, at: Vector2i, le: int, foes: Array, count: int) -> float:
	var sum := _scout.magic(f, DogState.cell_idx(at.x, at.y))
	if foes.is_empty():
		return sum
	var power := _scout.power(f, at)
	var guard := power.y + _scout.eng.terrain_mod(f, at.x, at.y)
	var blows := foes.map(func(foe: Dictionary) -> float: return _blow(foe, f, le, at, power.x, guard).x)
	blows.sort()
	blows.reverse()
	return blows.slice(0, count).reduce(func(all: float, hit: float) -> float: return all + hit, sum)


## How much the best ground beside a cell adds to the blow of an enemy who strikes from there.
func _footing(foe: Dictionary, at: Vector2i) -> int:
	var eng := _scout.eng
	var type := eng.rules.get_entity_move_type(foe)
	var key := Vector3i(type, at.x, at.y)
	if not _footings.has(key):
		var best := -MANY
		for cell: Vector2i in _scout.sides(at):
			if eng.data.tile_move_cost(eng.state.level, eng.state.view_tile(cell.x, cell.y), type) < 3000:
				best = maxi(best, eng.terrain_mod(foe, cell.x, cell.y))
		_footings[key] = best if best > -MANY else 0
	return _footings[key]
