## How long the ground stays open where water or lava is rising: whoever has seen the waves come knows how fast they are.
extends RefCounted

## From this cost on nobody enters a cell on foot.
const CLOSED := 3000


## In how many rounds the floods under way close which cells: cell index -> rounds.
static func closing(eng: DogEngine) -> Dictionary:
	var out := {}
	for id: String in eng.state.flood_cursors:
		var cursor: Dictionary = eng.state.flood_cursors[id]
		var pace := int(cursor["steps"])
		if pace <= 0:
			continue
		var waves := _waves(eng, id, str(cursor.get("unit", "waves")))
		var from := int(cursor["pos"])
		for i in range(from, waves.size()):
			for cell: Vector3i in waves[i]:
				var idx := DogState.cell_idx(cell.x, cell.y)
				if not out.has(idx) and eng.data.tile_move_cost(eng.state.level, cell.z, 0) >= CLOSED:
					out[idx] = (i - from) / pace
	return out


## The waves of a flood, each a list of cells with their new tile (x, y, tile).
static func _waves(eng: DogEngine, id: String, unit: String) -> Array:
	if eng.state.level_script != "original":
		var own: Array = eng.data.levels_by_id[eng.state.level]["floods"][id]["waves"]
		return own.map(func(wave: Array) -> Array: return wave.map(func(c: Array) -> Vector3i: return Vector3i(c[0], c[1], c[2])))
	var flood: Dictionary = eng.data.floods[id]
	if unit == "triplets":
		return (flood["triplets"] as Array).map(func(c: Array) -> Array: return [Vector3i(c[1], c[2], c[0])])
	return (flood["waves"] as Array).map(func(wave: Array) -> Array:
		return wave.map(func(c: Dictionary) -> Vector3i: return Vector3i(c["x"], c["y"], c["tile_id"])))
