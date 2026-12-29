## Why somebody gives an order, for those who watch: what the group of the figure is after (Plan.gd) and what the order
## does for it. It looks at the battle itself, so that it can explain the orders of anybody.
extends RefCounted

const Plan := preload("res://src/play/Plan.gd")
const Scout := preload("res://src/play/Scout.gd")
const Temper := preload("res://src/play/Temper.gd")

## A figure with so few LE left is weak.
const WEAK := 3
## A walk leads somewhere when it is so much nearer afterwards, points of movement / 256.
const NEARER := 256

var _scout: Scout
var _plan: Plan
## The state of the battle the plan was made for.
var _seen := ""


func _init(engine: DogEngine) -> void:
	_scout = Scout.new(engine)
	_plan = Plan.new(Temper.new(), _scout)


## {"goal": as from Goals.now(), what the group is after; "step": what the order is, "strike", "finish", "march",
## "retreat", "gather", "wait" or ""; "foe": the id of whom it is about, -1 for nobody}. `next`: the order that follows,
## or {}; `is_waiting`: whether the groups let the enemies come (Scout.is_waiting).
func of(order: Dictionary, figure: int, next: Dictionary, is_waiting := false) -> Dictionary:
	_look()
	var f := _scout.st.get_entity(figure)
	var out := {"goal": _plan.task_of(f), "step": "", "foe": -1}
	match str(order["action"]):
		"attack":
			out["foe"] = int(order["defender_id"])
			if int(_scout.st.get_entity(out["foe"])["le"]) <= WEAK:
				out["step"] = "finish"
		"move":
			if str(next.get("action", "")) == "attack" and int(next["attacker_id"]) == figure:
				out["foe"] = int(next["defender_id"])
				out["step"] = "strike"
			else:
				out["step"] = "wait" if is_waiting else _step_of(f, Vector2i(int(order["x"]), int(order["y"])))
	return out


func _look() -> void:
	_scout.look()
	var now := "%d/%d/%d/%d" % [_scout.st.level, _scout.st.round_num, _scout.foes.size(), _scout.goals.count_of_events()]
	if now != _seen:
		_seen = now
		_plan.forget()


## What a walk is that no attack follows.
func _step_of(f: Dictionary, to: Vector2i) -> String:
	var from := Scout.cell_of(f)
	var way := _plan.way_of(f)
	if way[DogState.cell_idx(to.x, to.y)] < way[Scout.idx_of(f)] - NEARER:
		return "march"
	if _to_foes(to) > _to_foes(from) and _to_foes(from) < 2 * _scout.eng.rules.get_entity_bw(f):
		return "retreat"
	var lead := Scout.cell_of(_scout.st.get_owner_leader(f))
	return "gather" if not Scout.is_leader(f) and _apart(to, lead) < _apart(from, lead) else ""


func _to_foes(cell: Vector2i) -> int:
	return _scout.foes.reduce(func(least: int, foe: Dictionary) -> int: return mini(least, _apart(cell, Scout.cell_of(foe))), 1 << 20)


static func _apart(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)
