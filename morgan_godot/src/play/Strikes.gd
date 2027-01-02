## Finds the best blow and the best spell of a figure by the numbers of the rules (DogRules.attack: what one side's attack
## exceeds the other's defence by is lost).
extends RefCounted

const Plan := preload("res://src/play/Plan.gd")
const Scout := preload("res://src/play/Scout.gd")
const Shields := preload("res://src/play/Shields.gd")
const Temper := preload("res://src/play/Temper.gd")
const Ways := preload("res://src/play/Ways.gd")
const Worth := preload("res://src/play/Worth.gd")

## Kinds of spells.
const HEAL := 0
const DAMAGE := Scout.DAMAGE
const STUN := 2
const HEAL_ALL := 7
## What it is worth to strike somebody who stands in the way and would stay there for ever.
const CLEARING := 5.0
## How likely the last blow has to fell an enemy leader for a cell beside him to be kept for it, and how likely the blows of
## the others may do so before.
const SURE := 0.5
const UNLIKELY := 0.25
## Who takes less than so many LE from him on average leaves that cell alone.
const SCRATCH := 1.0
## The last blow at a wounded enemy leader is kept for somebody for so many rounds in a row; then whoever can fells him.
const CHANCES := 2

var _temper: Temper
var _scout: Scout
var _worth: Worth
var _shields: Shields
var _plan: Plan
## Who had best fell an enemy leader after the blows of the others, by the enemy's id: {"who", "cells"} or {}.
var _finishers := {}
## Whether an enemy leader is likely to fall to all who can strike him in this round, by his id.
var _doomed := {}


func _init(temper: Temper, scout: Scout, worth: Worth, shields: Shields, plan: Plan) -> void:
	_temper = temper
	_scout = scout
	_worth = worth
	_shields = shields
	_plan = plan


## The battle has changed.
func forget() -> void:
	_finishers.clear()
	_doomed.clear()


## The best target a figure can strike from one of the cells: {"score", "target", "from"}, {} when there is none.
func best_fight(f: Dictionary, cells: Dictionary) -> Dictionary:
	var st := _scout.st
	var best := {}
	var near := _foes_near(f)
	if near.is_empty():
		return best
	var instead := _instead(f)
	var obstacle := _plan.obstacle(f)
	for foe: Dictionary in near:
		var kept := _cell_kept_from(f, foe)
		for step in DogData.CARDINAL_DIRS:
			var from: Vector2i = Scout.cell_of(foe) + step
			var idx := DogState.cell_idx(from.x, from.y)
			if idx == kept or not cells.has(idx) or not st.in_bounds(from.x, from.y) or int(st.get_occ(from.x, from.y)) not in [0, int(f["id"])]:
				continue
			if _temper.onward > 0.0 and _worth.is_harmless(foe) and foe != obstacle and _is_wall(foe, from):
				continue
			if _is_left_to_a_pupil(f, foe) and _worth.dangers.strike(f, from, foe).w > UNLIKELY:
				continue
			var score := _score(f, from, foe) - instead + (CLEARING if foe == obstacle else 0.0)
			if best.is_empty() or score > best["score"]:
				best = {"score": score, "target": int(foe["id"]), "from": from}
	return best


## The last cell beside an enemy leader for whoever had best fell him: those who can hardly hurt him do not stand there.
## -1: none.
func _cell_kept_from(f: Dictionary, foe: Dictionary) -> int:
	var cells: Array = _finisher_instead_of(f, foe).get("cells", [])
	return cells[0] if cells.size() == 1 and _worth.dangers.strike(f, DogState.idx_to_xy(cells[0]), foe).y < SCRATCH else -1


## Whether somebody whose leader has nothing left to learn only weakens an enemy leader, because one who has can fell him.
func _is_left_to_a_pupil(f: Dictionary, foe: Dictionary) -> bool:
	return not _worth.can_learn(f) and _worth.can_learn(_scout.st.get_entity(_finisher_instead_of(f, foe).get("who", -1)))


## Whether the last blow at an enemy is somebody else's, who learns more from it. Where it is kept for nobody in particular
## that only makes it worth less.
func _is_kept_from(f: Dictionary, foe: Dictionary) -> bool:
	return not _finisher_instead_of(f, foe).is_empty() if _temper.last_blow > 0.0 else not _has_had_chances(foe)


func _has_had_chances(foe: Dictionary) -> bool:
	return int(_scout.past.wounded.get(int(foe["id"]), 0)) > CHANCES


func _finisher_instead_of(f: Dictionary, foe: Dictionary) -> Dictionary:
	var id := int(foe["id"])
	if not _finishers.has(id):
		_finishers[id] = {} # nothing is kept from those who are compared
		_finishers[id] = _finisher_of(foe)
	return {} if _finishers[id].get("who", -1) == int(f["id"]) else _finishers[id]


## The leader who is most likely to fell an enemy leader in this round after the blows of the others, first whoever has to be
## promoted, then one who can be, and the cells he can strike him from; {} when nobody is likely to, when there have been
## chances enough, or when Temper.last_blow is 0.
func _finisher_of(foe: Dictionary) -> Dictionary:
	if _temper.last_blow <= 0.0 or not Scout.is_leader(foe) or _worth.of(foe) <= 0.0 or _has_had_chances(foe):
		return {}
	var open := _open_cells_beside(foe)
	var best := {}
	var most := 0.0
	for lead: Dictionary in _scout.own().filter(func(f: Dictionary) -> bool: return Scout.is_leader(f) and _scout.is_ready(f)):
		var cells := open.filter(func(idx: int) -> bool: return _scout.range_of(lead).has(idx))
		if cells.is_empty():
			continue
		var weakened := foe.duplicate()
		weakened["le"] = maxi(1, int(foe["le"]) - roundi(_losses_before(lead, foe, open)))
		for idx: int in cells:
			var from := DogState.idx_to_xy(idx)
			var falls := _worth.dangers.strike(lead, from, weakened).w
			var rank := falls + (2.0 if int(lead["id"]) == int(_temper.pupil) else 1.0 if _worth.can_learn(lead) else 0.0)
			if falls >= SURE and rank >= most and _score(lead, from, weakened) > _temper.enough:
				most = rank
				best = {"who": int(lead["id"]), "cells": cells}
	return best


## The cells beside an enemy that are free, or that somebody can still leave.
func _open_cells_beside(foe: Dictionary) -> Array:
	return DogData.CARDINAL_DIRS.map(func(step: Vector2i) -> Vector2i: return Scout.cell_of(foe) + step).filter(func(at: Vector2i) -> bool:
		var there := _scout.st.get_occ(at.x, at.y) if _scout.st.in_bounds(at.x, at.y) else -1
		return there == 0 or there > 0 and _scout.own().any(func(f: Dictionary) -> bool: return int(f["id"]) == there and _scout.is_ready(f))).map(func(at: Vector2i) -> int: return DogState.cell_idx(at.x, at.y))


## How many LE the others take from an enemy who strike him before a leader does, from all of the cells but one.
func _losses_before(lead: Dictionary, foe: Dictionary, open: Array) -> float:
	var losses := []
	for f: Dictionary in _scout.own().filter(func(other: Dictionary) -> bool: return other != lead and _scout.is_ready(other)):
		var most := 0.0
		for idx: int in open:
			var from := DogState.idx_to_xy(idx)
			var fight := _worth.dangers.strike(f, from, foe) if _scout.range_of(f).has(idx) else Vector4()
			if fight.y > most and (fight.w <= UNLIKELY or _worth.can_learn(f)) and _score(f, from, foe) > _temper.enough:
				most = fight.y
		if most > 0.0:
			losses.append(most)
	return _sum_of_most(losses, open.size() - 1)


## The enemies a figure could get at if nothing stood in its way. Nobody fights a ghoul whom the mission does not want
## dead: only spells can do something to him.
func _foes_near(f: Dictionary) -> Array:
	var here := Scout.cell_of(f)
	var reach := int(_scout.eng.rules.get_entity_bw(f)) + 1
	return _scout.foes.filter(func(foe: Dictionary) -> bool:
		var there := Scout.cell_of(foe)
		return int(foe["le"]) > 0 and absi(there.x - here.x) + absi(there.y - here.y) <= reach \
			and (not _scout.turns_the_dead(foe) or _scout.is_wanted(foe)))


## What a figure gives up that strikes: the weaker it is, the more a rest or a safe place counts; less than nothing when it
## is in danger wherever it goes. The men of a leader who strikes cannot rest, and who has to be at a place in time gets no
## further.
func _instead(f: Dictionary) -> float:
	var shelter := _worth.shelter(f)
	var own := shelter * (_worth.weakness(int(f["le"])) if shelter > 0.0 else _share_of_danger(f))
	if not Scout.is_leader(f):
		return own
	var rest := _worth.rest_of_men(f)
	return (maxf(own, rest) if rest > 0.0 else own) + _worth.delay(f)


## What a leader gives up who stays where he is for a spell: the weaker he is, the more a rest or a safer place counts.
func _instead_of_a_spell(f: Dictionary) -> float:
	var weakness := _worth.weakness(int(f["le"]))
	return weakness * maxf(0.0, _worth.shelter(f) + _worth.danger(f, Scout.cell_of(f), int(f["le"]))) if weakness > 0.0 else 0.0


## What an attack from a cell is worth: what the enemy loses, less what the fight and the round after it cost, by the odds
## (Odds.gd).
func _score(f: Dictionary, from: Vector2i, foe: Dictionary) -> float:
	var fight := _worth.dangers.strike(f, from, foe)
	var falls := fight.w
	var score := _worth.toll(foe, fight.y, falls) - _worth.toll(f, fight.x, fight.z) * _worth.patience()
	var left := maxi(1, int(f["le"]) - roundi(fight.x))
	var share := _share_of_danger(f)
	if falls > 0.0:
		score += falls * (_worth.lesson(f, foe, _is_kept_from(f, foe)) - share * _worth.danger(f, from, left, foe))
	if falls < 1.0:
		var is_doomed := _is_doomed(foe)
		score -= (1.0 - falls) * share * _worth.danger(f, from, left, foe if is_doomed else {})
		if is_doomed:
			score += (1.0 - falls) * _worth.of(foe) * minf(1.0, fight.y / int(foe["le"]))
	if _worth.is_harmless(foe):
		score -= _temper.onward * _loitering(f, from)
	score += _worth.urge(f) - _worth.doom(f, DogState.cell_idx(from.x, from.y))
	return score if Scout.is_leader(f) else score - _shields.gap(f, from)


## Whether an enemy leader is likely to fall in this round when all who can strike him do so (Temper.joint): as many as there
## are cells beside him, the strongest first.
func _is_doomed(foe: Dictionary) -> bool:
	if _temper.joint <= 0.0 or not Scout.is_leader(foe) or _worth.of(foe) <= 0.0:
		return false
	var id := int(foe["id"])
	if not _doomed.has(id):
		var open := _open_cells_beside(foe)
		var losses := _scout.own().filter(_scout.is_ready).map(func(f: Dictionary) -> float:
			return open.filter(func(idx: int) -> bool: return _scout.range_of(f).has(idx)).reduce(func(most: float, idx: int) -> float:
				return maxf(most, _worth.dangers.strike(f, DogState.idx_to_xy(idx), foe).y), 0.0))
		_doomed[id] = _sum_of_most(losses, open.size()) >= int(foe["le"])
	return _doomed[id]


func _sum_of_most(losses: Array, count: int) -> float:
	losses.sort()
	losses.reverse()
	return losses.slice(0, count).reduce(func(sum: float, loss: float) -> float: return sum + loss, 0.0)


## Whether a harmless enemy keeps others off: they get to him, but not to the cell he would be struck from.
func _is_wall(foe: Dictionary, from: Vector2i) -> bool:
	return _scout.is_threatened(Scout.idx_of(foe)) and not _scout.is_threatened(DogState.cell_idx(from.x, from.y))


## What it costs to stop on a cell for somebody who is harmless: the steps towards the goal that a figure does not make
## meanwhile, and that the men of a leader do not make either.
func _loitering(f: Dictionary, from: Vector2i) -> float:
	var way := _plan.way_of(f)
	var here := way[DogState.cell_idx(from.x, from.y)]
	if here >= Ways.FAR:
		return 0.0
	var nearest := here
	for idx: int in _scout.range_of(f):
		if int(_scout.st.occ_grid[idx]) == 0:
			nearest = mini(nearest, way[idx])
	var step := _temper.step_leader + _temper.step_unit * _scout.men_of(f).size() if Scout.is_leader(f) else _temper.step_unit
	return (here - nearest) / 256.0 * step


## How much of the danger on the cell of a fight counts: all of it for the weak.
func _share_of_danger(f: Dictionary) -> float:
	return lerpf(_worth.aftermath(f), 1.0, _worth.weakness(int(f["le"])))


## Whether somebody else could do much better against an enemy from the cell a figure stands on: then it makes room, and
## a narrow way is not held by the weakest.
func is_relief_near(f: Dictionary) -> bool:
	var at := Scout.cell_of(f)
	for foe: Dictionary in _scout.foes:
		var there := Scout.cell_of(foe)
		if absi(there.x - at.x) + absi(there.y - at.y) != 1:
			continue
		var least := maxf(_temper.enough, _score(f, at, foe) + _temper.relief)
		for other: Dictionary in _scout.own():
			if other != f and _scout.is_ready(other) and _scout.range_of(other).has(Scout.idx_of(f)) and _score(other, at, foe) >= least:
				return true
	return false


## The best spell of a leader: {"score", "order"}, {} when he has none.
func best_spell(f: Dictionary) -> Dictionary:
	var eng := _scout.eng
	var best := {}
	if int(f["mp"]) <= 0:
		return best
	var instead := _instead_of_a_spell(f)
	var price := _temper.spell_cost * (_temper.hoard if _scout.goals.brings_armies(_scout.goal.get("cells", [])) else 1.0)
	for id in eng.data.spells.size():
		var spell := eng.data.get_spell(id)
		if spell.is_empty() or not int(spell["effect_type"]) in [DAMAGE, HEAL, STUN, HEAL_ALL]:
			continue
		for level in range(1, eng.leader_spell_max_st(f, id) + 1):
			if spell["levels"][level - 1] == null or int(spell["mp_cost"][level - 1]) > int(f["mp"]):
				continue
			for at: Vector2i in _aims(f, spell):
				if not eng.rules.spell_target_error(f, id, at.x, at.y).is_empty():
					continue
				var score := _effect(f, spell, level, at) - int(spell["mp_cost"][level - 1]) * price - instead
				if best.is_empty() or score > best["score"]:
					best = {"score": score, "order": {"action": "cast", "caster_id": int(f["id"]), "spell_id": id, "st": level, "x": at.x, "y": at.y}}
	return best


## Where a spell is worth trying: at the figures it is meant for, in the range of the leader.
func _aims(f: Dictionary, spell: Dictionary) -> Array:
	if int(spell["effect_type"]) == HEAL_ALL:
		return [Scout.cell_of(f)]
	var meant: Array = _scout.foes
	if int(spell["effect_type"]) == HEAL:
		meant = _scout.friends().filter(func(o: Dictionary) -> bool: return int(o["le"]) < 7)
	return meant.filter(func(o: Dictionary) -> bool: return _scout.eng.in_command_radius(f, int(o["x"]), int(o["y"]))).map(Scout.cell_of)


func _effect(caster: Dictionary, spell: Dictionary, level: int, at: Vector2i) -> float:
	var effect := int(spell["effect_type"])
	var numbers: Dictionary = spell["levels"][level - 1]
	var sum := 0.0
	if effect == HEAL_ALL:
		for f: Dictionary in _scout.own():
			sum += _worth.healing(f, int(numbers["ring_values"][0]))
		return sum
	var area: Dictionary = _scout.eng.rules.spell_area(numbers, DogState.cell_idx(at.x, at.y))
	for idx: int in area:
		var f := _scout.st.get_entity(int(_scout.st.occ_grid[idx]))
		if f.is_empty() or int(f["le"]) <= 0 or (Scout.is_leader(f) and int(f["mv"]) >= level):
			continue
		var is_friend := _scout.st.is_allied_to_player(f)
		match effect:
			HEAL:
				sum += _worth.healing(f, int(area[idx])) if is_friend else 0.0
			DAMAGE:
				if int(area[idx]) >= int(f["le"]) and not is_friend and _is_left_to_a_pupil(caster, f):
					continue
				sum += _worth.harm(f, int(f["le"]), float(area[idx])) * (-1.3 if is_friend else 1.0) if int(area[idx]) > 0 else 0.0
			STUN:
				sum += _worth.of(f) * 0.25 * (-1.5 if is_friend else 0.0 if Scout.is_dazed(f) else 1.0)
	return sum
