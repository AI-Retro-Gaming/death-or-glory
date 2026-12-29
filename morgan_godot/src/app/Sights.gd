## What is worth a look before a battle begins: the leaders of the enemy the player can see, first those who have to fall
## or carry the greatest reward, and the place the mission sends the player to. The 3D view flies past them.
extends RefCounted

const Goals := preload("res://src/play/Goals.gd")

## So many are shown, none so near to another that both are in the same picture, cells.
const MOST := 3
const APART := 7


## [{"cell": [x, y], "name": the leader's name, "is_place"}], the most important first.
static func of(eng: DogEngine) -> Array:
	var goal := Goals.new(eng).now()
	var place := _middle_of(goal.get("cells", []))
	var is_seen := place.x > 0 and not eng.state.is_fogged(place.x, place.y)
	var out: Array = []
	for foe: Dictionary in _leaders(eng, goal.get("foes", [])):
		var name := Loc.leader(str(foe["name"]))
		var is_new: bool = out.all(func(sight: Dictionary) -> bool: return sight["name"] != name)
		if out.size() < (MOST - 1 if is_seen else MOST) and is_new and _is_apart(foe["x"], foe["y"], out):
			out.append({"cell": [int(foe["x"]), int(foe["y"])], "name": name, "is_place": false})
	if is_seen and _is_apart(place.x, place.y, out):
		out.append({"cell": [place.x, place.y], "name": "Your goal" if Loc.is_english() else "Euer Ziel", "is_place": true})
	return out


static func _leaders(eng: DogEngine, wanted: Array) -> Array:
	var st := eng.state
	var seen: Array = st.entities.values().filter(func(e: Dictionary) -> bool:
		return str(e["kind"]) == "lead" and int(e["le"]) > 0 and int(e["x"]) > 0 \
			and not st.is_allied_to_player(e) and not st.is_fogged(int(e["x"]), int(e["y"])))
	var worth := func(e: Dictionary) -> int: return int(e["rewards"]["leader_gold"]) + (100000 if wanted.has(int(e["id"])) and wanted.size() < seen.size() else 0)
	seen.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return worth.call(a) > worth.call(b))
	return seen


static func _is_apart(x: int, y: int, others: Array) -> bool:
	return others.all(func(sight: Dictionary) -> bool: return maxi(absi(int(sight["cell"][0]) - x), absi(int(sight["cell"][1]) - y)) >= APART)


## The cell of a place nearest to its middle.
static func _middle_of(cells: Array) -> Vector2i:
	if cells.is_empty():
		return Vector2i.ZERO
	var sum := Vector2.ZERO
	for cell: Vector2i in cells:
		sum += Vector2(cell)
	var middle := sum / cells.size()
	return cells.reduce(func(best: Vector2i, cell: Vector2i) -> Vector2i: return cell if Vector2(cell).distance_to(middle) < Vector2(best).distance_to(middle) else best)
