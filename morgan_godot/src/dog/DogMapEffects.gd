## Map effects: floods (MOD 28), lethal terrain (resident 0x0000:0x0854) and fog of war (MOD 20:0x0ED8).
## Part of DogEngine: reads and changes eng.state through the engine.
extends RefCounted

var _eng_ref: WeakRef
var eng: DogEngine:
	get:
		return _eng_ref.get_ref()
var state: DogState:
	get:
		return eng.state
var data: DogData:
	get:
		return eng.data


func _init(engine: DogEngine) -> void:
	_eng_ref = weakref(engine)


# -----------------------------------------------------------------------------
# Floods (MOD 28) and lethal terrain
# -----------------------------------------------------------------------------

func init_flood(fname: String, steps: int, unit: String) -> void:
	state.flood_cursors[fname] = {"pos": 0, "wave": 0, "steps": steps, "unit": unit, "done": false}


## Applies the next `steps` waves (wave unit) or records (triplet unit) of a flood file; records
## write their tile when it is 1..127. steps_override >= 0 replaces the cursor's rate for this call,
## -2 applies the whole file.
func step_flood(fname: String, steps_override: int = -1) -> void:
	var cur: Dictionary = state.flood_cursors.get(fname, {})
	var fdoc: Dictionary = data.floods.get(fname, {})
	if cur.is_empty() or fdoc.is_empty() or bool(cur.get("done", false)):
		return
	var unit: String = str(cur.get("unit", "waves"))
	var pos: int = int(cur.get("pos", cur.get("wave", 0)))
	var items: Array = fdoc.get("triplets", []) if unit == "triplets" else fdoc.get("waves", [])
	var steps: int = int(cur.get("steps", 0)) if steps_override == -1 else steps_override
	if steps == -2:
		steps = items.size()
	if steps <= 0:
		return
	for _s in range(steps):
		if pos >= items.size():
			break
		if unit == "triplets":
			var t: Array = items[pos]
			var tid: int = int(t[0])
			if tid > 0 and tid < 128:
				state.set_tile(int(t[1]), int(t[2]), tid)
		else:
			for c_v in items[pos]:
				var c: Dictionary = c_v
				state.set_tile(int(c["x"]), int(c["y"]), int(c["tile_id"]))
		pos += 1
	cur["pos"] = pos
	cur["wave"] = pos
	if pos >= items.size():
		cur["done"] = true
	state.flood_cursors[fname] = cur


## Own missions: the waves of the mission's flood `id` that are due, `count` of them (-1: all that are left).
func advance_flood(id: String, count: int) -> void:
	var waves: Array = data.levels_by_id[state.level].get("floods", {}).get(id, {}).get("waves", [])
	var cur: Dictionary = state.flood_cursors[id]
	var last: int = waves.size() if count < 0 else mini(waves.size(), int(cur["pos"]) + count)
	for k in range(int(cur["pos"]), last):
		for c in waves[k]:
			state.set_tile(int(c[0]), int(c[1]), int(c[2]))
	cur["pos"] = last


## Every figure on a cell of tile_id that its move type cannot enter dies.
func check_lethal_terrain(tile_id: int) -> void:
	for y in range(state.map_h):
		for x in range(state.map_w):
			if state.get_tile(x, y) != tile_id:
				continue
			var eid: int = state.get_occ(x, y)
			if eid == 0:
				continue
			var ent: Dictionary = state.get_entity(eid)
			if ent.is_empty() or int(ent["le"]) <= 0:
				continue
			if data.tile_move_cost(state.level, tile_id, eng.rules.get_entity_move_type(ent)) >= 3000:
				ent["le"] = 0
				state.log_event("%s perished on lethal terrain (%d,%d)" % [str(ent["name"]), x, y])
				eng.rules.handle_death(eid)
				if eng.levels.ended():
					return


# -----------------------------------------------------------------------------
# Fog of war (MOD 20:0x0ED8)
# -----------------------------------------------------------------------------

## Cells that can be crossed but not stopped on.
func close_cells(lv: Dictionary) -> void:
	for cell in lv.get("closed_cells", []):
		if state.get_occ(int(cell[0]), int(cell[1])) == 0:
			state.set_occ(int(cell[0]), int(cell[1]), DogState.MARKER_ID)


func init_fog() -> void:
	state.fog_mask.fill(0)
	state.fog_tile = int(data.levels_by_id[state.level].get("fog", {}).get("tile", state.get_tile(2, 2)))
	update_fog()


## Every cell whose displayed tile is neither the tile of (1,1) nor of (2,1) is fogged (own missions can name
## the fog tile and the two tiles without fog: "fog" {"tile", "open"}); then cells
## around the listed hero leaders (their command radius) and around every unit of a faction-0 leader
## (the squad's BW) show the true tiles again.
func update_fog() -> void:
	if not state.fog_enabled:
		return
	var open: Array = data.levels_by_id[state.level].get("fog", {}).get("open", [state.get_tile(1, 1), state.get_tile(2, 1)])
	var t11: int = int(open[0])
	var t21: int = int(open[1])
	var fog_open: bool = state.fog_tile != t11 and state.fog_tile != t21
	for idx in range(DogState.GRID_SIZE):
		if state.fog_mask[idx] != 0:
			state.fog_mask[idx] = 1 if fog_open else 0
		else:
			var t: int = int(state.map_grid[idx])
			state.fog_mask[idx] = 1 if (t != t11 and t != t21) else 0
	for hid_v in state.own_list:
		var h: Dictionary = state.get_entity(int(hid_v))
		if h.is_empty() or int(h.get("le", 0)) <= 0 or int(h.get("x", -1)) < 0:
			continue
		for idx2 in state.range_cells(int(h["x"]), int(h["y"]), eng.rules.command_radius(h)):
			state.fog_mask[int(idx2)] = 0
	for k in state.entities:
		var u: Dictionary = state.entities[k]
		if str(u.get("kind", "")) != "unit" or int(u.get("le", 0)) <= 0 or int(u.get("x", -1)) < 0:
			continue
		var owner: Dictionary = state.get_owner_leader(u)
		if owner.is_empty() or int(owner.get("faction", 2)) != 0:
			continue
		for idx3 in state.range_cells(int(u["x"]), int(u["y"]), int(owner.get("squad", {}).get("bw", 0))):
			state.fog_mask[int(idx3)] = 0
