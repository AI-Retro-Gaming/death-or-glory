## How far it is from every cell of the map to a goal for a figure of a kind of movement, over several rounds: in 1/256
## points of movement, as the terrain table counts them.
extends RefCounted

const FAR := 1 << 30
## What it costs more to come past a figure that stands in the way.
const FOE := 700
const FRIEND := 60
const STEPS: Array[int] = [1, -1, DogState.GRID_W, -DogState.GRID_W]

## The map that has been measured, and what its cells cost: [kind of movement, its points, opened cells] -> costs.
static var _land: Array = []
static var _grounds := {}
## How far somebody gets in one round: [cell, kind of movement, its points] -> cells.
static var _reaches := {}


## The distances of all cells of the grid (DogState.cell_idx) from the `goals`; FAR where no way leads. A closed cell
## counts as the tile `opened` has for it; `tolls` says by how much more some cells cost: cell index -> cost. No way leads
## over a cell that is farther away than its limit: cell index -> distance; none is nearer than its floor.
static func field(eng: DogEngine, goals: Array, move_type: int, bw: int, opened: Dictionary = {}, tolls: Dictionary = {},
		limits: Dictionary = {}, floors: Dictionary = {}) -> PackedInt32Array:
	var cost := _costs(eng, move_type, bw, opened)
	for idx: int in tolls:
		if cost[idx] < FAR:
			cost[idx] += tolls[idx]
	var out := PackedInt32Array()
	out.resize(DogState.GRID_SIZE)
	out.fill(FAR)
	# Cells wait in buckets by their distance, 64 to a bucket: nearly in order without sorting.
	var waiting: Array = [[]]
	for goal: Vector2i in goals:
		var idx := DogState.cell_idx(goal.x, goal.y)
		out[idx] = floors.get(idx, 0)
		_put(waiting, out[idx] >> 6, idx)
	var at := 0
	while at < waiting.size():
		var bucket: Array = waiting[at]
		var i := 0
		while i < bucket.size():
			var idx: int = bucket[i]
			i += 1
			var here := out[idx]
			if here >> 6 != at or cost[idx] >= FAR:
				continue
			# The way leads towards the goal: the step out of a neighbour costs what the cell it enters costs.
			var next := here + maxi(cost[idx], 1)
			for step: int in STEPS:
				var other := idx + step
				# Round the map lies a border nobody can enter.
				if out[other] > next and cost[other] < FAR and (limits.is_empty() or next <= limits.get(other, FAR)):
					var far: int = next if floors.is_empty() else maxi(next, floors.get(other, 0))
					if out[other] > far:
						out[other] = far
						_put(waiting, far >> 6, other)
		at += 1
	return out


static func _put(waiting: Array, bucket: int, idx: int) -> void:
	while waiting.size() <= bucket:
		waiting.append([])
	waiting[bucket].append(idx)


## The cells from `from` to the goal of the field, the nearest way.
static func path(way: PackedInt32Array, from: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var at := from
	while way[at] > 0 and way[at] < FAR and out.size() < DogState.GRID_SIZE:
		var best := at
		for step: int in DogData.CMTAB_STEP:
			if at + step >= 0 and at + step < DogState.GRID_SIZE and way[at + step] < way[best]:
				best = at + step
		if best == at:
			break
		at = best
		out.append(at)
	return out


## Where a figure of a kind of movement can get to whoever stands on some cells: there, or beside it when it cannot enter
## the ground.
static func at_or_beside(eng: DogEngine, cells: Array, move_type: int, bw: int) -> Array:
	var cost := _ground(eng, move_type, bw, {})
	var out := []
	for cell: Vector2i in cells:
		var idx := DogState.cell_idx(cell.x, cell.y)
		if cost[idx] < FAR:
			out.append(cell)
			continue
		for step: int in DogData.CMTAB_STEP:
			if cost[idx + step] < FAR:
				out.append(DogState.idx_to_xy(idx + step))
	return out


## The cells a figure of a kind of movement can enter at all.
static func ground(eng: DogEngine, move_type: int, bw: int) -> Array:
	var cost := _ground(eng, move_type, bw, {})
	return range(cost.size()).filter(func(idx: int) -> bool: return cost[idx] < FAR)


## The cells a figure of a kind of movement can get to in one round from a cell, when nobody is in its way.
static func reach(eng: DogEngine, from: int, move_type: int, bw: int) -> Array:
	var cost := _ground(eng, move_type, bw, {})
	var key := [from, move_type, bw]
	if not _reaches.has(key):
		var far := {from: 0}
		var waiting := [from]
		while not waiting.is_empty():
			var idx: int = waiting.pop_front()
			for step: int in STEPS:
				var other := idx + step
				var next: int = far[idx] + cost[other] if cost[other] < FAR else FAR
				if next <= bw << 8 and next < far.get(other, FAR):
					far[other] = next
					waiting.append(other)
		_reaches[key] = far.keys()
	return _reaches[key]


## What it costs to enter each cell. The ways are known in the dark too; who stands there is not.
static func _costs(eng: DogEngine, move_type: int, bw: int, opened: Dictionary) -> PackedInt32Array:
	var st := eng.state
	var out := _ground(eng, move_type, bw, opened).duplicate()
	for f: Dictionary in st.entities.values():
		var x := int(f["x"])
		var y := int(f["y"])
		if x <= 0 or y <= 0 or not st.in_bounds(x, y):
			continue
		var idx := DogState.cell_idx(x, y)
		if out[idx] < FAR and int(st.occ_grid[idx]) == int(f["id"]) and not st.is_fogged(x, y):
			out[idx] += FRIEND if st.is_allied_to_player(f) else FOE
	var marker := st.occ_grid.find(DogState.MARKER_ID)
	while marker >= 0:
		if out[marker] < FAR and not st.is_fogged(marker % DogState.GRID_W, marker / DogState.GRID_W):
			out[marker] += FOE
		marker = st.occ_grid.find(DogState.MARKER_ID, marker + 1)
	return out


## The same without the figures: kept as long as the map is the same.
static func _ground(eng: DogEngine, move_type: int, bw: int, opened: Dictionary) -> PackedInt32Array:
	var st := eng.state
	var land := [st.level, st.map_w, st.map_h, hash(st.map_grid)]
	if land != _land:
		_land = land
		_grounds = {}
		_reaches = {}
	var key := [move_type, bw, opened]
	if not _grounds.has(key):
		_grounds[key] = _measure(eng, move_type, bw, opened)
	return _grounds[key]


static func _measure(eng: DogEngine, move_type: int, bw: int, opened: Dictionary) -> PackedInt32Array:
	var st := eng.state
	var out := PackedInt32Array()
	out.resize(DogState.GRID_SIZE)
	out.fill(FAR)
	for y in range(1, st.map_h + 1):
		for x in range(1, st.map_w + 1):
			var idx := DogState.cell_idx(x, y)
			var cost := eng.data.tile_move_cost(st.level, int(st.map_grid[idx]), move_type)
			if cost > bw << 8 and opened.has(idx):
				cost = eng.data.tile_move_cost(st.level, opened[idx], move_type)
			if cost <= bw << 8:
				out[idx] = cost
	return out
