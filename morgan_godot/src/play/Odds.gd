## What a fight is likely to cost both sides. What the attack exceeds the defence by is only the most somebody can lose: a
## group that has lost many strikes less often, and a leader or archers fell men before they reach them. data/fights.bin
## has the outcome of every kind of fight on average, as somebody knows it who has seen many of them;
## here the dice are added that the attacker and the defender throw.
extends RefCounted

const Scout := preload("res://src/play/Scout.gd")

const FIGHTS := "res://data/fights.bin"
## The most LE somebody has, and the kinds of fights (DogBattle.MODES).
const MOST := 9
const KINDS := 11
## So much more than the defence of the other the attack of somebody with 1 LE needs to hit him with every throw; the healthier
## he is, the less. Beyond that nothing changes.
const BLOWS := 15
## Bytes of an entry, and what they are divided by: the loss of the left and of the right side, how likely each of them falls.
const ENTRY := 4
const UNITS := Vector4(25.0, 25.0, 255.0, 255.0)

static var _fights := PackedByteArray()
## The averages worked out so far.
static var _known := {}

var _scout: Scout
## The leaders and the fighting figures of the groups, by id.
var _leaders := {}
var _figures := {}


func _init(scout: Scout) -> void:
	_scout = scout
	if _fights.is_empty():
		_fights = FileAccess.get_file_as_bytes(FIGHTS).decompress(KINDS * MOST * MOST * (BLOWS + 1) * (BLOWS + 1) * ENTRY, FileAccess.COMPRESSION_ZSTD)


## The battle has changed: other groups may have taken the place of fallen ones.
func forget() -> void:
	_leaders.clear()
	_figures.clear()


## A fight between an own figure with `le` LE and an enemy; `blows`: what the attack of the own one and that of the enemy exceed
## the defence of the other by; `is_mine`: whether the own one attacks. What the own one and the enemy lose on average, and how
## likely the own one and the enemy fall.
func of(own: Dictionary, le: int, foe: Dictionary, blows: Vector2i, is_mine: bool) -> Vector4:
	var right: int = DogBattle.Kind.LEADER if Scout.is_leader(own) else DogBattle.right_squad_kind(_figure_of(own))
	var left: int = DogBattle.Kind.LEADER if Scout.is_leader(foe) else DogBattle.left_squad_kind(_figure_of(foe), is_mine)
	var mode := DogBattle.mode_of(left, right)
	blows = blows.clampi(-1, BLOWS + 1)
	var key := ((((mode * 10 + int(foe["le"])) * 10 + le) * 20 + blows.x) * 20 + blows.y) * 2 + int(is_mine)
	if not _known.has(key):
		_known[key] = _average(mode, int(foe["le"]), le, _losses(blows.x, is_mine), _losses(blows.y, not is_mine))
	return _known[key]


func _figure_of(man: Dictionary) -> int:
	var lead := int(man["owner_id"])
	if not _figures.has(lead):
		_figures[lead] = _scout.eng.data.fighting_figure(_scout.st.get_owner_leader(man))
	return _figures[lead]


## The most a side can lose, and how likely each number is: the attacker throws a die of 0 or 1 for his attack and the other
## one for his defence, and where nothing gets through a coin decides between 0 and 1.
static func _losses(more: int, with_dice: bool) -> Dictionary:
	var out := {}
	var dice: Array = [-1, 0, 0, 1] if with_dice else [0]
	for die: int in dice:
		for lost: int in [more + die] if more + die > 0 else [0, 1]:
			out[mini(lost, BLOWS)] = out.get(mini(lost, BLOWS), 0.0) + (1.0 if more + die > 0 else 0.5) / dice.size()
	return out


static func _average(mode: int, left_le: int, right_le: int, of_left: Dictionary, of_right: Dictionary) -> Vector4:
	var sum := Vector4.ZERO
	for left: int in of_left:
		for right: int in of_right:
			sum += _entry(mode, left_le, right_le, left, right) * float(of_left[left] * of_right[right])
	return Vector4(sum.y, sum.x, sum.w, sum.z)


static func _entry(mode: int, left_le: int, right_le: int, left: int, right: int) -> Vector4:
	var at := (((mode * MOST + left_le - 1) * MOST + right_le - 1) * (BLOWS + 1) + left) * (BLOWS + 1) + right
	var bytes := _fights.slice(at * ENTRY, (at + 1) * ENTRY)
	return Vector4(bytes[0], bytes[1], bytes[2], bytes[3]) / UNITS
