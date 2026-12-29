## Orders as a language model writes them: short lines like "attack 21 105" (ModelRules.gd names them all). The game finds
## the way itself: a line becomes steps, each of which finds out when its turn has come what is to be done.
extends RefCounted

const Scout := preload("res://src/play/Scout.gd")
const Ways := preload("res://src/play/Ways.gd")

## What the numbers of each order are; the last ones after "|" can be left out.
const FORMS := {
	"move": "ID X Y", "attack": "ID ENEMY", "squad": "LEADER X Y", "cast": "LEADER SPELL STRENGTH | X Y", "rest": "LEADER",
	"rest_all": "LEADER", "stay": "ID", "tactic": "LEADER TACTIC", "hire": "LEADER TYPE COUNT", "take": "LEADER SLOT", "class": "NUMBER",
}
## Orders that are an action of AgentBridge.act() as they stand: the action and the names of its numbers.
const PLAIN := {
	"cast": ["cast", "caster_id", "spell_id", "st", "x", "y"], "rest": ["rest", "unit_id"], "rest_all": ["rest_all", "leader_id"],
	"stay": ["suspend", "unit_id"], "tactic": ["set_tactic", "leader_id", "tactic"], "hire": ["recruit", "leader_id", "unit_type_id", "count"],
	"take": ["equip", "leader_id", "slot"],
}

const NOWHERE := Vector2i(-1, -1)

var _eng: DogEngine


func _init(engine: DogEngine) -> void:
	_eng = engine


## The word an order begins with, in small letters, and its numbers: whatever stands between them does not matter.
static func parts_of(line: String) -> Array:
	var word := RegEx.create_from_string("[a-z_]+").search(line.to_lower())
	var numbers := RegEx.create_from_string("-?\\d+").search_all(line).map(func(found: RegExMatch) -> int: return found.get_string().to_int())
	return [word.get_string() if word != null else "", numbers]


## The steps of a line: {"steps": [Callable]} or {"error"}. A step returns an action of AgentBridge.act(), {} when there is
## nothing to be done, or {"error"}.
func steps_of(line: String) -> Dictionary:
	var parts := parts_of(line)
	var word: String = parts[0]
	var numbers: Array = parts[1]
	if not FORMS.has(word):
		return {"error": "unknown order; there are %s" % ", ".join(FORMS.keys())}
	var form: PackedStringArray = str(FORMS[word]).split("|")
	var needed := form[0].split(" ", false).size()
	var most := needed + (form[1].split(" ", false).size() if form.size() > 1 else 0)
	if numbers.size() != needed and numbers.size() != most:
		return {"error": "must be: %s %s" % [word, str(FORMS[word]).replace("| X Y", "[X Y]")]}
	match word:
		"move":
			return {"steps": [_walk.bind(numbers[0], Vector2i(numbers[1], numbers[2]))]}
		"attack":
			return {"steps": [_approach.bind(numbers[0], numbers[1]), _strike.bind(numbers[0], numbers[1])]}
		"squad":
			return _steps_of_squad(numbers[0], Vector2i(numbers[1], numbers[2]))
		"class":
			return {"steps": [_promote.bind(numbers[0])]}
	var action := {"action": PLAIN[word][0]}
	for i in numbers.size():
		action[PLAIN[word][i + 1]] = numbers[i]
	return {"steps": [func() -> Dictionary: return action]}


# ----------------------------------------------------------------- the steps

func _walk(id: int, to: Vector2i) -> Dictionary:
	var f := _eng.state.get_entity(id)
	var lack := _lack_of(f)
	if not lack.is_empty():
		return {"error": lack}
	var way := way_to(f, to)
	var cell := _nearest(f, way, _eng.reachable_cells(id))
	return {"action": "move", "unit_id": id, "x": cell.x, "y": cell.y} if cell != Scout.cell_of(f) else {"error": "cannot get any nearer to %d/%d now" % [to.x, to.y]}


## Goes beside an enemy, where the ground and the leader help most.
func _approach(id: int, foe_id: int) -> Dictionary:
	var f := _eng.state.get_entity(id)
	var foe := _eng.state.get_entity(foe_id)
	if foe.is_empty() or not Scout.is_there(foe) or _eng.state.is_fogged(int(foe["x"]), int(foe["y"])):
		return {"error": "there is no enemy %d in sight" % foe_id}
	if _eng.state.post_move_attack_eid == id or not f.is_empty() and _eng.attackable_targets(id).has(foe_id):
		return {}
	var lack := _lack_of(f)
	if not lack.is_empty():
		return {"error": lack}
	var best := cell_to_strike(f, foe, _eng.reachable_cells(id))
	return {"action": "move", "unit_id": id, "x": best.x, "y": best.y} if best != NOWHERE else {"error": "%d cannot get beside %d in this round" % [id, foe_id]}


## The best of the cells somebody can walk to for striking an enemy, NOWHERE when none is beside him.
func cell_to_strike(f: Dictionary, foe: Dictionary, cells: Array) -> Vector2i:
	return cells_beside(cells, foe).reduce(func(a: Vector2i, b: Vector2i) -> Vector2i: return b if a == NOWHERE or _worth_of(f, b) > _worth_of(f, a) else a, NOWHERE)


static func cells_beside(cells: Array, foe: Dictionary) -> Array:
	var at := Scout.cell_of(foe)
	return cells.filter(func(cell: Vector2i) -> bool: return absi(cell.x - at.x) + absi(cell.y - at.y) == 1)


func _worth_of(f: Dictionary, cell: Vector2i) -> int:
	var lead := _eng.state.get_owner_leader(f)
	var help := int(lead["a_plus"]) + int(lead["v_plus"]) if lead != f and _eng.in_command_radius(lead, cell.x, cell.y) else 0
	return help + _eng.terrain_mod(f, cell.x, cell.y)


func _strike(id: int, foe_id: int) -> Dictionary:
	return {"action": "attack", "attacker_id": id, "defender_id": foe_id}


## Everybody who can still walk goes there, the nearest first; the leader comes behind the foremost of his men.
func _steps_of_squad(lead_id: int, to: Vector2i) -> Dictionary:
	var lead := _eng.state.get_entity(lead_id)
	if lead.is_empty() or not Scout.is_leader(lead):
		return {"error": "%d is no leader" % lead_id}
	var ids: Array = (lead["unit_ids"] as Array).filter(func(id: int) -> bool: return _lack_of(_eng.state.get_entity(id)).is_empty())
	var way := way_to(_eng.state.get_entity(ids[0]) if not ids.is_empty() else lead, to)
	ids.sort_custom(func(a: int, b: int) -> bool: return way[Scout.idx_of(_eng.state.get_entity(a))] < way[Scout.idx_of(_eng.state.get_entity(b))])
	var steps := ids.map(func(id: int) -> Callable: return _walk_if_possible.bind(id, to))
	if _lack_of(lead).is_empty():
		steps.append(_walk_behind.bind(lead_id, ids, to))
	return {"steps": steps} if not steps.is_empty() else {"error": "nobody of them can still move in this round"}


func _walk_if_possible(id: int, to: Vector2i) -> Dictionary:
	var order := _walk(id, to)
	return {} if order.has("error") else order


func _walk_behind(lead_id: int, ids: Array, to: Vector2i) -> Dictionary:
	var lead := _eng.state.get_entity(lead_id)
	var way := way_to(lead, to)
	var men := ids.map(_eng.state.get_entity).filter(Scout.is_there)
	var foremost: int = men.reduce(func(least: int, man: Dictionary) -> int: return mini(least, way[Scout.idx_of(man)]), Ways.FAR)
	var cells := _eng.reachable_cells(lead_id)
	if foremost < Ways.FAR:
		cells = cells.filter(func(cell: Vector2i) -> bool: return way[DogState.cell_idx(cell.x, cell.y)] >= foremost)
	var cell := _nearest(lead, way, cells)
	return {"action": "move", "unit_id": lead_id, "x": cell.x, "y": cell.y} if cell != Scout.cell_of(lead) else {}


func _promote(number: int) -> Dictionary:
	return {"action": "promote", "leader_id": int(_eng.pending_promotion().get("leader_id", -1)), "branch": number}


# --------------------------------------------------------------------- ways

## Why a figure cannot walk now, "" when it can.
func _lack_of(f: Dictionary) -> String:
	if f.is_empty() or not Scout.is_there(f) or int(_eng.state.get_owner_leader(f).get("faction", 2)) != 0:
		return "is no figure of yours on the map"
	return "%d has already acted in this round" % int(f["id"]) if int(f["acted"]) != 0 else ""


## How far it is to a cell from everywhere, for a figure (Ways.field); beside it when nobody can enter it.
func way_to(f: Dictionary, to: Vector2i) -> PackedInt32Array:
	var type := _eng.rules.get_entity_move_type(f)
	var bw := _eng.rules.get_entity_bw(f)
	var cell := to.clamp(Vector2i.ONE, Vector2i(_eng.state.map_w, _eng.state.map_h))
	return Ways.field(_eng, Ways.at_or_beside(_eng, [cell], type, bw), type, bw)


## The cell the way is shortest from, that of the figure itself among them.
func _nearest(f: Dictionary, way: PackedInt32Array, cells: Array) -> Vector2i:
	var best := Scout.cell_of(f)
	for cell: Vector2i in cells:
		if way[DogState.cell_idx(cell.x, cell.y)] < way[DogState.cell_idx(best.x, best.y)]:
			best = cell
	return best
