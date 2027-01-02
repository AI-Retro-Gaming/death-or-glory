## What the things that happen in a battle are worth to the player, in points: deaths, wounds, dangers, experience.
extends RefCounted

const Dangers := preload("res://src/play/Dangers.gd")
const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")
const Ways := preload("res://src/play/Ways.gd")

## LE a leader gets back who rests alone, and a man who rests with his group or stands beside his leader.
const REST_OF_LEADER := 3
const REST_OF_MAN := 2
## After so many rounds without a fight somebody has to begin one, even a poor one: what that is worth in every further
## round, and at most.
const LONG_CALM := 8
const URGE := 0.6
const MOST_URGE := 12.0
## After so many rounds in which no enemy has fallen the men strike together, even if it costs them their lives: one blow
## after the other heals.
const LONG_STANDSTILL := 10
## How many times as much an enemy counts who can strike an ally the mission is lost with.
const HUNTER := 2.5
## Whoever fights a ghoul makes the enemies one more: what it costs to be where they can strike, however bold the others
## are, and every step nearer than they can come in some rounds (Scout.gd). They are slow: whoever keeps away is safe.
const TURNED := 100.0
const NEARER := 4.0
## The least that mortal dangers count for a leader whose death is the defeat, however short the time is, unless it is he who
## has to get somewhere: coming too late is a defeat, too. When nothing goes on any more they do not hold him back.
const CAUTION := 0.5
## How patient somebody is at most who has to be at a place when only enemies are near who are not worth a fight.
const NOTHING_TO_WIN := 0.4
## What it costs somebody who has to be at a place in time to stop for a round when he could go on.
const DELAY := 40.0
## How many times as long a way takes as it would without enemies.
const SLOW := 2.0
## How many LE every enemy who can strike an ally costs him in a round, at the least: he has no better place to go to.
const TOLL := 2.0
## How many times as much as a life in a fight one counts that water or lava is sure to take.
const FOR_NOTHING := 10.0
## How many times as much as the death of an enemy leader usually is worth it costs to kill one who comes back at once, with
## a new army: his men can be beaten, he is better left alone.
const RISEN := 3.0
## So many times as much the experience of the leader counts who has to be promoted first, and what it costs the others to
## take it from him.
const FAVOUR := 10.0
const RESERVE := 3.0
## What it costs to be promoted too early (Temper.modest).
const TOO_EARLY := 400.0
## What it costs a leader to strike where he may fall, times the square of how likely that is: a small risk belongs to every
## fight, but no experience is worth the toss of a coin.
const GAMBLE := 1000.0
## How many times as much the life of a leader counts who has to be spared.
const SPARED := 8.0

var dangers: Dangers
var _temper: Temper
var _scout: Scout
## How much own losses count, and those that are certain; below 0 until somebody asks.
var _boldness := -1.0
var _patience := -1.0


func _init(temper: Temper, scout: Scout) -> void:
	_temper = temper
	_scout = scout
	dangers = Dangers.new(scout, temper.cover > 0.0)


## The battle has changed.
func forget() -> void:
	dangers.forget()
	_boldness = -1.0
	_patience = -1.0


## What the death of a figure counts.
func of(f: Dictionary) -> float:
	var hunter := HUNTER if _scout.is_hunter(f) else 1.0
	if not Scout.is_leader(f):
		return _temper.unit * hunter
	if not _scout.st.is_allied_to_player(f):
		return _of_foe_leader(f) * hunter
	return (_temper.precious if _scout.is_precious(f) else _temper.leader) * (SPARED if is_spared(f) else 1.0)


func _of_foe_leader(foe: Dictionary) -> float:
	var men := _temper.following * _temper.unit * _scout.men_of(foe).size() if _temper.following > 0.0 else 0.0
	if _scout.is_wanted(foe):
		return 1.6 * _temper.foe_leader + men
	return -RISEN * _temper.foe_leader if _scout.rises_again(foe) else _temper.foe_leader + men


func is_spared(f: Dictionary) -> bool:
	return int(f["id"]) == int(_temper.spared)


## Whether somebody runs to the place the mission wants him at, and nothing else counts for him.
func is_dashing(f: Dictionary) -> bool:
	return _temper.dash > 0.0 and (_scout.goal.get("who", []) as Array).has(int(f["id"]))


## Whether an enemy does nothing any more because his leader has fallen: he only stands where he is.
func is_harmless(foe: Dictionary) -> bool:
	return not _scout.is_led(foe) and not _scout.st.is_allied_to_player(foe)


## What a loss of `lost` LE costs a figure that has `le` left: wounds heal, as long as somebody leads him, death does not.
func harm(f: Dictionary, le: int, lost: float) -> float:
	return _hurt(f, le, lost) + _peril(f, le, lost)


## What a fight costs a figure that loses so many LE on average and falls in so many of them, 0 to 1.
func toll(f: Dictionary, lost: float, falls: float) -> float:
	var le := int(f["le"])
	var dead := falls * harm(f, le, le) + _gamble(f, falls) if falls > 0.0 else 0.0
	return dead + (1.0 - falls) * harm(f, le, (lost - falls * le) / (1.0 - falls)) if falls < 1.0 else dead


func _gamble(f: Dictionary, falls: float) -> float:
	return GAMBLE * falls * falls if Scout.is_leader(f) and _scout.st.is_allied_to_player(f) else 0.0


func _hurt(f: Dictionary, le: int, lost: float) -> float:
	return (_temper.leader_wounds if Scout.is_leader(f) else _temper.wounds) * minf(lost, le) / 9.0


func _peril(f: Dictionary, le: int, lost: float) -> float:
	var share := clampf((lost / le - 0.55) / 0.4, 0.0, 1.0)
	return of(f) * (share if _scout.is_led(f) else maxf(share, minf(lost, le) / 9.0))


## How much a figure with so many LE has to be spared: 0 to 1.
func weakness(le: int) -> float:
	return clampf((7.0 - le) / 5.0, 0.0, 1.0)


## What it is worth to give a figure so many LE back: the fewer it has, the more.
func healing(f: Dictionary, points: int) -> float:
	var le := int(f["le"])
	var wounds := _temper.leader_wounds if Scout.is_leader(f) else _temper.wounds
	return mini(9 - le, points) / 9.0 * (wounds + _temper.care * weakness(le) * of(f))


## What a figure gains when it stays where it is and rests. Men rest at the word of their leader, as long as he has done
## nothing else in the round.
func rest(f: Dictionary) -> float:
	if is_dashing(f):
		return 0.0
	if Scout.is_leader(f):
		return maxf(healing(f, REST_OF_LEADER) * boldness(), healing(f, REST_OF_MAN) * boldness() + rest_of_men(f))
	return healing(f, REST_OF_MAN) * boldness() if _can_rest(f) else 0.0


## How many LE a figure has when it stays and rests.
func le_after_rest(f: Dictionary) -> int:
	return mini(9, int(f["le"]) + (REST_OF_LEADER if Scout.is_leader(f) else REST_OF_MAN if _can_rest(f) else 0))


func _can_rest(man: Dictionary) -> bool:
	return _scout.is_ready(_scout.st.get_owner_leader(man))


## What a leader does for his weak men who have not acted yet when he lets them rest.
func rest_of_men(lead: Dictionary) -> float:
	var sum := 0.0
	for man: Dictionary in _scout.men_of(lead):
		if _scout.is_ready(man):
			sum += weakness(int(man["le"])) * healing(man, REST_OF_MAN) * boldness()
	return sum


## The best a figure can have instead of a fight: a rest where it stands, or a place where less threatens it.
func shelter(f: Dictionary) -> float:
	var le := int(f["le"])
	var best := rest(f) - danger(f, Scout.cell_of(f), le_after_rest(f)) - doom(f, Scout.idx_of(f))
	for idx: int in _scout.range_of(f):
		var cell := DogState.idx_to_xy(idx)
		if not _scout.st.in_bounds(cell.x, cell.y) or _scout.st.get_occ(cell.x, cell.y) != 0:
			continue
		if _scout.is_safe(f, idx):
			return maxf(best, 0.0)
		best = maxf(best, -danger(f, cell, le) - doom(f, idx))
	return best


## What it costs to stop on a cell that water or lava is going to cut off: more the fewer rounds are left to leave it. Who
## has to get somewhere takes what time there is.
func doom(f: Dictionary, idx: int) -> float:
	var left := _scout.rounds_left(f, idx)
	if left >= (1.0 if _scout.is_wanted_there(f) else Scout.LEAVE):
		return 0.0
	return FOR_NOTHING * of(f) * clampf((Scout.LEAVE - left) / (Scout.LEAVE - 1.0), 0.0, 1.0)


## What the enemies are likely to do to a figure on a cell in their round; `gone`: one who will not be there any more.
func danger(f: Dictionary, at: Vector2i, le: int, gone: Dictionary = {}) -> float:
	return _blows(f, at, le, gone) + _shadow(at)


## What it costs to be near those who turn the dead into their own.
func _shadow(at: Vector2i) -> float:
	var cost := 0.0
	for foe: Dictionary in _scout.foes:
		if int(foe["le"]) <= 0 or not _scout.turns_the_dead(foe):
			continue
		var far := absi(at.x - int(foe["x"])) + absi(at.y - int(foe["y"]))
		cost = maxf(cost, NEARER * (Scout.ROUNDS_AWAY * _scout.eng.rules.get_entity_bw(foe) + 1 - far))
		if _scout.threats(DogState.cell_idx(at.x, at.y)).has(foe):
			return TURNED + cost
	return cost


func _blows(f: Dictionary, at: Vector2i, le: int, gone: Dictionary) -> float:
	return _dread(f, le, dangers.losses(f, at, le, gone) if not is_dashing(f) else 0.0)


## What would threaten a leader on a cell if friends stood only on these cells beside it: cell -> figure.
func threat(lead: Dictionary, at: Vector2i, beside: Dictionary) -> float:
	return _dread(lead, int(lead["le"]), dangers.losses_among(lead, at, beside))


## How much the danger on the cell of a fight counts for a figure that is well.
func aftermath(f: Dictionary) -> float:
	return maxf(_temper.aftermath, _dread_for(f))


func _dread_for(f: Dictionary) -> float:
	return _temper.dread if _scout.is_precious(f) else 0.0


## What it costs a figure to expect the loss of so many LE.
func _dread(f: Dictionary, le: int, sum: float) -> float:
	if sum == 0.0:
		return 0.0
	if is_spared(f):
		return harm(f, le, sum)
	var fear := maxf(_temper.leader_fear, _dread_for(f)) if Scout.is_leader(f) else _temper.fear
	if _scout.is_precious(f) and _temper.vanguard > 0.0 and not _scout.guides().is_empty():
		return harm(f, le, sum) * patience() * lerpf(fear, 1.0, weakness(le))
	var is_needed_here := _scout.is_precious(f) and not (_scout.goal.get("who", []) as Array).has(int(f["id"]))
	var caution := minf(maxf(patience(), CAUTION), _composure()) if is_needed_here else boldness()
	return (_hurt(f, le, sum) * boldness() + _peril(f, le, sum) * caution) * lerpf(fear, 1.0, weakness(le))


## The rank of a leader, also when he has just earned it and has not been asked yet which way to go.
static func rank_of(lead: Dictionary) -> int:
	var goal := int(lead["xp_threshold"])
	return int(lead["rank"]) + (1 if goal > 0 and int(lead["xp"]) >= goal else 0)


## The points of experience for the death of an enemy.
static func points_for(st: DogState, foe: Dictionary) -> int:
	return int(st.get_owner_leader(foe)["rewards"]["leader_xp" if Scout.is_leader(foe) else "unit_xp"])


## What the leader of a figure learns from the death of an enemy. In the highest rank he learns nothing any more: he takes
## it from those who do. Everybody leaves it to the one who has to be promoted first (Temper.pupil). That counts only when
## the last blow is kept for somebody: an enemy whom nobody else can fell is better dead.
func lesson(f: Dictionary, foe: Dictionary, is_kept: bool) -> float:
	var points := points_for(_scout.st, foe)
	var lead := _scout.st.get_owner_leader(f)
	if int(lead["id"]) == int(_temper.modest) and int(lead["xp"]) < int(lead["xp_threshold"]) and int(lead["xp"]) + points >= int(lead["xp_threshold"]):
		return -TOO_EARLY
	var learned := _share(lead, points)
	var pupil := _scout.st.get_entity(int(_temper.pupil)) if _temper.pupil >= 0.0 else {}
	if not pupil.is_empty() and Scout.is_there(pupil):
		return _temper.learn * (FAVOUR * learned if lead == pupil else learned - (RESERVE * _share(pupil, points) if is_kept else 0.0))
	if learned > 0.0 or not is_kept:
		return _temper.learn * learned
	var missed := 0.0
	for other: Dictionary in _scout.own().filter(Scout.is_leader):
		missed = maxf(missed, _share(other, points))
	return -_temper.waste * _temper.learn * missed


## Whether the leader of a figure can still be promoted.
func can_learn(f: Dictionary) -> bool:
	return not f.is_empty() and int(_scout.st.get_owner_leader(f)["xp_threshold"]) > 0


## How much of a promotion some points of experience are to a leader.
func _share(lead: Dictionary, points: int) -> float:
	var goal := int(lead["xp_threshold"])
	return 0.0 if goal <= 0 else clampi(goal - int(lead["xp"]), 0, points) / float(goal)


## How much it still counts to wait for others and for a better chance: less the longer no enemy has fallen, and the
## shorter the time.
func endurance() -> float:
	return minf(patience(), _calmness())


## The longer nothing has happened or no enemy has fallen, and the shorter the time, the less it counts what the enemies
## may do: in the end somebody goes on, whatever waits there.
func boldness() -> float:
	if _boldness < 0.0:
		_boldness = minf(patience(), _composure())
	return _boldness


## How calmly everybody waits as long as there is time, by the rounds in which enemies were near and none has fallen.
func _calmness() -> float:
	return clampf(1.0 - 0.05 * maxi(0, _scout.past.in_vain - LONG_STANDSTILL), 0.15, 1.0)


## The same, also by the rounds without a fight: all of them, or those in which nobody has got on (Temper.eager).
func _composure() -> float:
	var rounds := _scout.past.calm if _temper.eager > 0.0 else _scout.past.idle
	return minf(_calmness(), clampf(1.0 - 0.08 * maxi(0, rounds - 2), 0.03, 1.0))


## What a fight is worth beside what it brings: the first one after a long calm, and all of the men when nothing goes on.
func urge(f: Dictionary) -> float:
	var rounds := 0 if _scout.past.has_fought else _scout.past.calm - LONG_CALM
	if not Scout.is_leader(f):
		rounds = maxi(rounds, _scout.past.standstill - LONG_STANDSTILL)
	return clampf(URGE * rounds, 0.0, MOST_URGE)


## The shorter the time, the less even certain losses count, and the less there is to win by waiting.
func patience() -> float:
	if _patience < 0.0:
		var is_pestered := (_scout.goal.get("who", []) as Array).any(func(id: int) -> bool: return not _scout.pests_near(_scout.st.get_entity(id)).is_empty())
		_patience = clampf(_rounds_to_spare() / _temper.hurry, 0.15, NOTHING_TO_WIN if is_pestered else 1.0)
	return _patience


## What it costs a figure to stand still and fight that has to be at a place in time, as long as it could go on.
func delay(f: Dictionary) -> float:
	if patience() >= 1.0 or not (_scout.goal.get("who", []) as Array).has(int(f["id"])):
		return 0.0
	var way := _scout.way_to(_scout.goal["cells"], f)
	var here := way[Scout.idx_of(f)]
	var nearest := here
	for idx: int in _scout.range_of(f):
		if int(_scout.st.occ_grid[idx]) == 0:
			nearest = mini(nearest, way[idx])
	return DELAY * (1.0 - patience()) * (here - nearest) / 256.0 / _scout.eng.rules.get_entity_bw(f)


## How many rounds are left beyond those the way to the goal takes: until the last round of the battle, until allies fall
## whose death is the defeat, and until a flood closes the way. Where the goal is to defeat the enemies only the allies
## count, as soon as nobody is left but one enemy leader who fights them.
func _rounds_to_spare() -> float:
	if not _scout.goal.has("who"):
		return _rounds_of_allies() if _is_last_at_allies() else INF
	var last := float(_scout.eng.levels.last_round() + 1 - _scout.st.round_num) if _scout.eng.levels.last_round() > 0 else INF
	last = minf(last, _rounds_of_allies())
	var closing := _scout.closing()
	var least := INF
	for id: int in _scout.goal["who"] if last < INF or not closing.is_empty() else []:
		var f := _scout.st.get_entity(id)
		var way := _scout.way_to(_scout.goal["cells"], f)
		var pace := 256.0 * _scout.eng.rules.get_entity_bw(f) / SLOW
		var here := way[Scout.idx_of(f)]
		least = minf(least, last - here / pace)
		for idx in Ways.path(way, Scout.idx_of(f)) if not closing.is_empty() else PackedInt32Array():
			least = minf(least, closing.get(idx, INF) - (here - way[idx]) / pace)
	return maxf(0.0, least)


## Whether the last enemy leader and all of his men can strike an ally the mission is lost with: nobody else has to be feared.
func _is_last_at_allies() -> bool:
	return _scout.foes.filter(Scout.is_leader).size() == 1 \
			and _scout.foes.all(func(foe: Dictionary) -> bool: return _scout.is_hunter(foe) or is_harmless(foe))


## How many rounds the allies hold out whose death is the defeat and whom nobody can call back: the LE of the weakest group
## against what its leader is likely to lose in a round.
func _rounds_of_allies() -> float:
	var least := INF
	for f: Dictionary in _scout.friends():
		if int(f.get("faction", 0)) != 1 or not _scout.is_precious(f):
			continue
		var lost := maxf(dangers.losses(f, Scout.cell_of(f), int(f["le"])), TOLL * _scout.threats(Scout.idx_of(f)).size())
		var there := int(f["le"])
		for man: Dictionary in _scout.men_of(f):
			there += int(man["le"])
		if lost > 0.0:
			least = minf(least, there / lost)
	return least
