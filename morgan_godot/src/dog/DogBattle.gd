## The battle screen of DOG.EXE (MOD 02:0x2FA0): the fight runs frame by frame over 9 lanes, a lane is
## manned while its number is below the LE, and the LE lost on the screen are the result of the battle.
## The loss budgets are upper limits. Which side wins a lane depends on the kinds of both sides, the
## leaders' BW and, for thrown weapons, on random numbers.
## DogRules runs a fight to its end at once; the battle screen replays it with the same coins, one
## step() per frame, and draws the fighters, weapons and cues kept here. Coordinates are pixels of the
## original's 400x84 battle picture.
## Sides: faction 0/1 stands right, faction >= 2 left; two sides >= 2 put the defender left; a berserk
## attack on an own figure puts the berserker left (MOD 02:0x14CA).
class_name DogBattle
extends RefCounted

## Fighter kinds. SPEAR and BOW are the two ranged squad kinds.
enum Kind { MELEE = 0, LEADER = 1, SPEAR = 2, BOW = 3 }

## Battle mode by left * 4 + right kind (MOD 02:0x6FFA); a pair without an entry fights in mode 0.
const MODES := {4: 1, 1: 2, 5: 3, 2: 4, 6: 5, 12: 6, 14: 7, 13: 8, 7: 9, 3: 10}
## Frames of a mode; every other mode runs 470.
const FRAMES := {0: 200, 4: 300, 6: 200, 7: 300, 10: 200}
const FRAMES_DEFAULT := 470
## Lanes of FIG_STR.DAT: start x, y, step per frame, x when standing.
const LEFT_LANES := [[12, 65, 2, 90], [25, 55, 3, 80], [20, 45, 3, 70], [25, 65, 3, 110], [22, 55, 3, 100], [0, 45, 2, 90], [22, 65, 3, 130], [5, 55, 2, 120], [20, 45, 3, 110]]
const RIGHT_LANES := [[332, 65, 3, 300], [345, 55, 3, 290], [350, 45, 3, 280], [352, 65, 3, 280], [340, 55, 2, 270], [360, 45, 3, 260], [380, 65, 3, 260], [285, 55, 3, 250], [350, 45, 2, 240]]
const LANE_ORDER := [2, 5, 8, 1, 4, 7, 0, 3, 6]  # DS:0x9D04
const PUSH := [1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, -1, 0, -1, 0, 1, 0, 1, 0, -1, 0, -1, 0, 0, 0, 0, 0]  # DS:0x9D16
const FALL_X := [-2, -2, -2, -2, -2, -2, -3, -4, -5, -5, -5, -5, -4, -3, -2, -2, -2, -2, -2, -2, 0, 0, 0]  # DS:0x9D32
const FALL_Y := [-5, -4, -3, -3, -2, -2, -2, -1, 0, 0, 0, 0, 1, 2, 2, 2, 3, 3, 4, 5, 4, 4, 0]  # DS:0x9D33
## A thrown weapon drifts by its target lane every 4th frame; one that missed falls by MISS_Y / 2.
const DRIFT := [1, 0, -1, 1, 0, -1, 1, 0, -1]  # MOD 02:0x2FF3
const MISS_Y := [-8, -8, -8, -8, -8, -4, -2, -1, 1, 2, 4, 8, 8, 8]  # DS:0x9D60
## Share (tenths) of the budget a thrower hits for certain, by its LE.
const SURE_HITS := [1, 6, 7, 7, 8, 8, 9, 9, 10, 10]
const LEFT_HOME := 70
const RIGHT_HOME := 300
const LEADER_Y := 55
const LEADER_THROWS := 9

enum { ADVANCE = 0, LOCKED = 1, BACK = 2, FALLING = 3, GONE = 4 }
enum { READY = 0, FLYING = 1, MISSED = 2 }
## Sounds of a frame: a shot, a clash of weapons, the cry of someone hit.
enum Cue { SHOT, CLASH, CRY }


## One fighter of a lane, or a leader who fights alone.
class Fighter:
	var x: int
	var y: int
	var step: int
	var home: int
	var manned: bool
	var phase: int = ADVANCE
	var fall_frame: int = 0

	func _init(lane: Array, is_manned: bool) -> void:
		x = int(lane[0])
		y = int(lane[1])
		step = int(lane[2])
		home = int(lane[3])
		manned = is_manned

	func fall(dir: int) -> void:
		x += dir * int(FALL_X[fall_frame])
		y += int(FALL_Y[fall_frame])
		fall_frame += 1
		if fall_frame >= FALL_X.size():
			phase = GONE
			step = 0

	func is_lying() -> bool:
		return fall_frame > 0


## A leader's thrown weapon. `arm_out`: the thrower still stands in the pose of the throw.
class Weapon:
	var throws: int = 0
	var sure: int = 0
	var phase: int = READY
	var x: int = 0
	var y: int = 0
	var lane: int = 0
	var miss_frame: int = 0
	var arm_out: bool = false

	func throw_at(target_lane: int, from_x: int) -> void:
		lane = target_lane
		x = from_x
		y = LEADER_Y
		phase = FLYING
		arm_out = true
		throws -= 1

	func fly(dx: int, frame: int, drifts: bool) -> void:
		x += dx
		if drifts and frame % 4 == 0:
			y += int(DRIFT[lane])
		y = clampi(y, 30, 60)

	## It will not strike any more. As long as it can, coins are thrown for it, even when nobody can be hurt.
	func is_spent() -> bool:
		return throws <= 0 and phase != FLYING

	func hit() -> void:
		sure -= 1
		phase = READY
		arm_out = false

	func miss() -> void:
		phase = MISSED
		miss_frame = 0
		arm_out = false


## A spear of a volley (MOD 02:0x5CBA).
class Spear:
	var flying: bool = false
	var x: int = 0
	var y: int = 0
	var waves: int = 0
	## Lane of who has thrown it, and of who it has struck, or -1.
	var by: int = 0
	var struck: int = -1


var mode: int = 0
var frame: int = 0
var left_le: int = 0
var right_le: int = 0
var left: Array = []  # Fighter per lane
var right: Array = []
## The leaders where a side fights as a single figure (left_alone, right_alone).
var left_leader := Fighter.new([LEFT_HOME, LEADER_Y, 0, LEFT_HOME], true)
var right_leader := Fighter.new([RIGHT_HOME, LEADER_Y, 0, RIGHT_HOME], true)
var left_alone: bool = false
var right_alone: bool = false
var left_weapon := Weapon.new()
var right_weapon := Weapon.new()
var spears: Array = [Spear.new(), Spear.new(), Spear.new()]
## Arrow or magic of an archer side: 0 = none, else 2..12 after a step; it strikes after 12.
var arrow_frame: int = 0
var arrow_x: int = 0
var arrow_y: int = 0
## The lane it is going to strike.
var arrow_lane: int = 0
## The sounds due in the last step: [Cue, whether the left side makes it].
var cues: Array = []
var _arrows: int = 0
var _left_budget: int = 0
var _right_budget: int = 0
var _bw_left: int = 0
var _bw_right: int = 0
var _push := PackedInt32Array()
var _coin: Callable


static func mode_of(left_kind: int, right_kind: int) -> int:
	return int(MODES.get(left_kind * 4 + right_kind, 0))


## Kind of a squad on the right side by its battle archetype (LEAD +0xEE).
static func right_squad_kind(archetype: int) -> int:
	if archetype in [5, 10, 15]:
		return Kind.BOW
	if archetype == 1 or (archetype >= 27 and archetype <= 32):
		return Kind.SPEAR
	return Kind.MELEE


## Kind of a squad on the left side: archetype 14 shoots, 35 only in defence.
static func left_squad_kind(archetype: int, defending: bool) -> int:
	return Kind.BOW if archetype == 14 or (archetype == 35 and defending) else Kind.MELEE


## `setup` holds for both sides ("left_", "right_") the kind, the le, the loss budget and the bw of the
## leader. `coin` draws random(100) & 1.
func _init(setup: Dictionary, coin: Callable) -> void:
	mode = mode_of(int(setup["left_kind"]), int(setup["right_kind"]))
	left_le = int(setup["left_le"])
	right_le = int(setup["right_le"])
	_left_budget = int(setup["left_budget"])
	_right_budget = int(setup["right_budget"])
	_bw_left = int(setup["left_bw"])
	_bw_right = int(setup["right_bw"])
	_coin = coin
	for i in range(9):
		left.append(Fighter.new(LEFT_LANES[i], i < left_le))
		right.append(Fighter.new(RIGHT_LANES[i], i < right_le))
	_push.resize(9)
	if mode in [6, 7, 8]:
		_stand(left)
		_arrows = left_le
	if mode in [4, 5, 7, 9, 10]:
		_stand(right)
	if mode in [9, 10]:
		_arrows = right_le
	if mode in [1, 3, 5, 9]:
		left_alone = true
		_single(left, LEFT_HOME)
		left_weapon.throws = LEADER_THROWS
		left_weapon.sure = _right_budget * int(SURE_HITS[left_le]) / 10
	if mode in [2, 3, 8]:
		right_alone = true
		_single(right, RIGHT_HOME)
		# Against another leader the right one throws only as often as he has LE (MOD 02:0x4DA6).
		right_weapon.throws = right_le if mode == 3 else LEADER_THROWS
		right_weapon.sure = _left_budget * int(SURE_HITS[right_le]) / 10


## Fights on until nothing changes the losses any more, nor the dice after it.
func run() -> void:
	while not is_over() and not _is_decided():
		step()


func _is_decided() -> bool:
	return _left_budget == 0 and _right_budget == 0 and left_weapon.is_spent() and right_weapon.is_spent()


func is_over() -> bool:
	return frame >= int(FRAMES.get(mode, FRAMES_DEFAULT))


func step() -> void:
	cues.clear()
	if mode != 3:
		for lane_v in LANE_ORDER:
			var lane: int = lane_v
			_move_lane(lane)
			_lane_blow(lane)
			if arrow_frame == 0 and _arrows > 0:
				_shoot_arrow(lane)
	if arrow_frame > 0:
		arrow_frame += 1
		if arrow_frame > 12:
			arrow_frame = 0
			_arrow_arrives(arrow_lane)
	if mode in [4, 5, 7]:
		_spear_frame()
	_throw_frame()
	if right_leader.phase == FALLING:
		right_leader.fall(-1)
	if left_leader.phase == FALLING:
		left_leader.fall(1)
	frame += 1


func _stand(side: Array) -> void:
	for f in side:
		f.x = f.home
		f.step = 0


func _single(side: Array, x: int) -> void:
	for f in side:
		f.manned = false
		f.x = x
		f.step = 0


## Takes 1 LE from the left side; a hit leader cries and is pushed back 20 (the last LE in mode 3 does
## not push), and falls with the last LE.
func _hurt_left(leader: bool) -> void:
	_left_budget -= 1
	left_le -= 1
	if not leader:
		return
	cues.append([Cue.CRY, true])
	if mode != 3 or left_le > 0:
		left_leader.x -= 20
	if left_le == 0:
		left_leader.phase = FALLING


func _hurt_right(leader: bool) -> void:
	_right_budget -= 1
	right_le -= 1
	if not leader:
		return
	cues.append([Cue.CRY, false])
	if mode != 3 or right_le > 0:
		right_leader.x += 20
	if right_le == 0:
		right_leader.phase = FALLING


func _fall(f: Fighter, dir: int) -> void:
	f.fall(dir)
	if f.fall_frame == 2:
		cues.append([Cue.CRY, f == left_leader or left.has(f)])


## Movement, contact and falling of one lane (MOD 02:0x28C4).
func _move_lane(i: int) -> void:
	var a: Fighter = left[i]
	var b: Fighter = right[i]
	if a.phase == ADVANCE:
		a.x += a.step
	if b.phase == ADVANCE:
		b.x -= b.step
	if a.phase == BACK:
		a.x -= a.step
		if a.x <= a.home:
			a.step = 0
	if b.phase == BACK:
		b.x += b.step
		if b.x >= b.home:
			b.step = 0
	if a.phase == LOCKED and b.phase == LOCKED:
		a.x += int(PUSH[_push[i]])
		b.x += int(PUSH[_push[i]])
		_push[i] += 1
	if mode in [0, 4, 6, 7, 10]:
		if a.phase == FALLING:
			_fall(a, 1)
		if b.phase == FALLING:
			_fall(b, -1)
	if mode != 5 and b.x - a.x <= 16 and a.phase == ADVANCE and b.phase == ADVANCE:
		a.phase = LOCKED
		b.phase = LOCKED
	if mode in [2, 8] and a.phase == FALLING:
		_fall(a, 1)
	if mode in [1, 5, 9] and b.phase == FALLING:
		_fall(b, -1)


## The blow after 24 frames of contact.
func _lane_blow(i: int) -> void:
	if _push[i] <= 23:
		return
	var a: Fighter = left[i]
	var b: Fighter = right[i]
	match mode:
		0, 6, 10:
			if a.phase != LOCKED:
				return
			if mode != 10:
				b.phase = BACK
			a.phase = ADVANCE if mode == 6 else BACK
			if mode == 10:
				b.phase = ADVANCE
			if a.manned and b.manned:
				if mode != 6 and _right_budget > 0 and right_le > 0:
					_hurt_right(false)
					b.phase = FALLING
				if mode != 10 and _left_budget > 0:
					_hurt_left(false)
					a.phase = FALLING
				if a.phase == BACK:
					cues.append([Cue.CLASH, true])
		1:
			if b.phase == LOCKED:
				b.phase = BACK
				a.phase = ADVANCE
				if b.manned and _left_budget > 0 and left_le != 0:
					_hurt_left(true)
		2:
			if a.phase == LOCKED:
				a.phase = BACK
				b.phase = ADVANCE
				if a.manned and _right_budget > 0 and right_le != 0:
					_hurt_right(true)
		4:
			if b.phase == LOCKED:
				b.phase = BACK
				a.phase = BACK
				if a.manned and b.manned and _right_budget > 0 and right_le != 0:
					_hurt_right(false)
					b.phase = FALLING


## Shoots the next arrow when the turn comes to `lane` and its target stands. Modes 6 and 7 number the
## target lanes from the far end.
func _shoot_arrow(lane: int) -> void:
	var target: Fighter
	var target_lane: int = lane
	var offset := Vector2i(-10, -10)
	match mode:
		6, 7:
			target = right[8 - lane]
			if not target.manned or target.phase >= FALLING or (mode == 7 and frame <= 15):
				return
			target_lane = 8 - lane
		8:
			target = right[lane]
			offset = Vector2i(-10, 0)
			if target.phase >= FALLING:
				return
		9:
			target = left[lane]
			offset = Vector2i(10, 0)
			if target.phase >= FALLING:
				return
		10:
			target = left[lane]
			offset = Vector2i(10, -10)
			if target.phase >= FALLING or target.phase == LOCKED:
				return
		_:
			return
	_arrows -= 1
	arrow_frame = 1
	arrow_lane = target_lane
	arrow_x = target.x + offset.x
	arrow_y = target.y + offset.y
	cues.append([Cue.SHOT, mode < 9])


func _arrow_arrives(lane: int) -> void:
	match mode:
		6:
			if _right_budget > 0 and right_le > 0:
				_hurt_right(false)
				right[lane].phase = FALLING
				if left[lane].phase == LOCKED:
					left[lane].phase = ADVANCE
		7:
			if _right_budget > 0 and right_le != 0:
				_hurt_right(false)
				right[lane].phase = FALLING
		8:
			if _right_budget > 0 and right_le > 0:
				right[lane].phase = FALLING
				_hurt_right(true)
		9:
			if _left_budget > 0 and left_le > 0:
				left[lane].phase = FALLING
				_hurt_left(true)
		10:
			if _left_budget > 0 and left_le > 0:
				_hurt_left(false)
				left[lane].phase = FALLING
				if right[lane].phase == LOCKED:
					right[lane].phase = ADVANCE


## Spear volleys of the right side from frame 41: three spears, three waves, 8 px per frame. Against a
## leader (mode 5) a flying spear costs 1 LE per frame, without a distance test (MOD 02:0x6229).
func _spear_frame() -> void:
	for v in range(3):
		var spear: Spear = spears[v]
		if not spear.flying:
			continue
		spear.x -= 8
		if spear.x < 30:
			spear.flying = false
		if mode == 5:
			if _left_budget > 0 and left_le != 0:
				_hurt_left(true)
			continue
		for j in range(3):
			var a: Fighter = left[8 - v - 3 * j]
			if spear.x <= a.x and a.manned and _left_budget > 0:
				_hurt_left(false)
				a.phase = FALLING
				a.manned = false
				spear.flying = false
				spear.struck = 8 - v - 3 * j
	if frame <= 40:
		return
	for v in range(3):
		var spear: Spear = spears[v]
		if spear.flying or spear.waves >= 3:
			continue
		var lane: int = 8 - 3 * spear.waves - v
		spear.waves += 1
		if right[lane].manned:
			spear.flying = true
			spear.by = lane
			spear.struck = -1
			spear.x = right[2].x
			spear.y = right[2].y + 10 * v + 10
			cues.append([Cue.SHOT, false])


## One frame of both leaders' weapons: the right weapon first, then the step back to the home
## position, then new throws from there.
func _throw_frame() -> void:
	_fall_missed(right_weapon, -1, left_weapon)
	_fall_missed(left_weapon, 1, right_weapon)
	if right_weapon.phase == FLYING:
		right_weapon.fly(-_bw_right, frame, mode != 3)
		var target_x: int = left_leader.x if mode == 3 else left[right_weapon.lane].x
		if right_weapon.x <= target_x:
			if _weapon_hits(right_weapon) and _left_budget != 0:
				right_weapon.hit()
				_weapon_wounds_left(right_weapon.lane)
			else:
				_weapon_misses(right_weapon, target_x)
	if left_weapon.phase == FLYING:
		left_weapon.fly(_bw_left + 4, frame, mode != 3)
		var target_x: int = right_leader.x if mode == 3 else right[left_weapon.lane].x
		if left_weapon.x >= target_x:
			if _weapon_hits(left_weapon) and _right_budget != 0:
				left_weapon.hit()
				_weapon_wounds_right(left_weapon.lane)
			else:
				_weapon_misses(left_weapon, target_x)
	if right_leader.x > RIGHT_HOME:
		right_leader.x -= 1
	if left_leader.x < LEFT_HOME:
		left_leader.x += 1
	if right_weapon.throws > 0 and right_le > 0 and right_leader.x == RIGHT_HOME and right_weapon.phase == READY and left_le > 0:
		var lane_l: int = _nearest_left()
		if lane_l >= 0:
			right_weapon.throw_at(lane_l, RIGHT_HOME - 10)
	if left_weapon.throws > 0 and left_le > 0 and left_leader.x == LEFT_HOME and left_weapon.phase == READY and right_le > 0:
		var lane_r: int = _nearest_right()
		if lane_r >= 0:
			left_weapon.throw_at(lane_r, LEFT_HOME + 10)


## A weapon that missed falls for 14 frames (MOD 02:0x282A). Between two leaders the end of the fall
## lowers the arm of the other one (MOD 02:0x5079).
func _fall_missed(w: Weapon, dx: int, other: Weapon) -> void:
	if w.phase != MISSED:
		return
	w.y += int(MISS_Y[w.miss_frame]) / 2
	w.x += dx
	w.miss_frame += 1
	if w.miss_frame >= MISS_Y.size():
		w.phase = READY
		if mode == 3:
			other.arm_out = false


func _weapon_misses(w: Weapon, target_x: int) -> void:
	w.miss()
	if mode == 3:
		w.x = target_x
	cues.append([Cue.CLASH, w == left_weapon])


## A throw hits for certain once no more throws are left than sure hits; otherwise a coin decides.
func _weapon_hits(w: Weapon) -> bool:
	return int(_coin.call()) != 0 if w.throws > w.sure else true


func _weapon_wounds_left(lane: int) -> void:
	if mode == 3:
		_hurt_left(true)
		return
	left[lane].phase = FALLING
	left[lane].manned = false
	_hurt_left(false)


func _weapon_wounds_right(lane: int) -> void:
	if mode == 3:
		_hurt_right(true)
		return
	right[lane].phase = FALLING
	right[lane].manned = false
	_hurt_right(false)


## The attacker of the left side that is closest to the leader and neither locked nor falling;
## the first lane wins a tie.
func _nearest_left() -> int:
	if mode == 3:
		return 0
	var best: int = -1
	for i in range(9):
		var f: Fighter = left[i]
		if f.manned and f.phase in [ADVANCE, BACK] and f.x > 0 and (best < 0 or f.x > left[best].x):
			best = i
	return best


func _nearest_right() -> int:
	if mode == 3:
		return 0
	var best: int = -1
	for i in range(9):
		var f: Fighter = right[i]
		if f.manned and f.phase in [ADVANCE, BACK] and f.x < 400 and (best < 0 or f.x < right[best].x):
			best = i
	return best
