## Unit rules: movement (MOD 22), combat (MOD 02/20/26), deaths and rewards (MOD 26), spells (MOD 24),
## rest (MOD 25), equipment (MOD 03), recruitment (MOD 04), promotion (MOD 05), round-start effects.
## Part of DogEngine: reads and changes eng.state through the engine.
class_name DogRules
extends RefCounted

const DogEntities := preload("res://src/dog/DogEntities.gd")

## Neighbour order of the post-move attack loops (MOD 22:0x1149 and 0x1265): west, east, north, south.
const ATTACK_SCAN_OFFSETS := [-1, 1, -64, 64]
## Neighbour offsets of the round-start loop (main image, file 0x3E3A).
const ROUND_NEIGHBOUR_OFFSETS := [1, -1, 64, -64]
const DONNER := 3
## The price of a step that cannot be made.
const NO_WAY := 1 << 30
## Spell effect (spells.json "effect_type") of Alle Heilen.
const EFFECT_HEAL_ALL := 7
## Spell target rules (spells.json "target_mode"): the caster's own cell, a leader's cell, an occupied cell;
## every other mode takes any cell.
const TARGET_SELF := 0
const TARGET_LEADER := 2
const TARGET_FIGURE := 3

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


func get_entity_move_type(ent: Dictionary) -> int:
	if str(ent.get("kind", "")) == "lead":
		return int(ent.get("move_type", 0))
	var lead: Dictionary = state.get_owner_leader(ent)
	return int(lead.get("squad", {}).get("move_type", 0))


func get_entity_bw(ent: Dictionary) -> int:
	if str(ent.get("kind", "")) == "lead":
		return int(ent.get("bw", 6))
	var lead: Dictionary = state.get_owner_leader(ent)
	return int(lead.get("squad", {}).get("bw", 6))


# -----------------------------------------------------------------------------
# Movement (MOD 22)
# -----------------------------------------------------------------------------

## Raw tile whose movement cost applies to a cell (MOD 22:0x0120/0x0168). With fog active (DS:0x7EDA)
## a mover whose leader faction is not 0 reads the true tiles (DS:0x1D94 + cell, the engine's map_grid),
## a faction-0 mover the displayed map (DS:0xE690 + cell), where fogged cells hold the fog tile.
func movement_tile(cell_idx: int, mover_faction: int) -> int:
	return state.movement_tile_idx(cell_idx, mover_faction)


## Walks the CMTAB.DAT paths from the mover's cell the way MOD 22:0x020C (reachability) and
## MOD 22:0x0928 (path choice) do: each path starts with budget BW << 8; a step into a cell held by a
## hostile occupant or one the remaining budget cannot pay ends that path; at most BW steps.
## Paths that share their first steps are walked once (DogData CMTAB prefix tree).
## Returns {"cells": {cell_idx: true}, "goal_node": tree node of the first CMTAB path reaching goal_idx}.
func _cmtab_walk(ent: Dictionary, goal_idx: int) -> Dictionary:
	var bw: int = get_entity_bw(ent)
	var dirs := data.cmtab_dir
	var depths := data.cmtab_depth
	var after := data.cmtab_after
	var count: int = dirs.size()
	var costs := {}
	var cells := {}
	var goal_node: int = -1
	# The way to the node: the cell after each step, and what is left of the budget there.
	var at := PackedInt32Array()
	at.resize(DogData.CMTAB_STEPS + 1)
	at[0] = DogState.cell_idx(int(ent["x"]), int(ent["y"]))
	var left := PackedInt32Array()
	left.resize(DogData.CMTAB_STEPS + 1)
	left[0] = bw << 8
	var node: int = 1
	while node < count:
		var depth: int = depths[node]
		var idx: int = at[depth - 1] + int(DogData.CMTAB_STEP[dirs[node]])
		if not costs.has(idx):
			costs[idx] = _step_cost(ent, idx)
		var rest: int = left[depth - 1] - int(costs[idx])
		if rest < 0 or depth > bw:
			node = after[node]
			continue
		cells[idx] = true
		if idx == goal_idx and (goal_node < 0 or _is_path_before(node, goal_node)):
			goal_node = node
		at[depth] = idx
		left[depth] = rest
		node += 1
	return {"cells": cells, "goal_node": goal_node}


## What a figure pays to enter a cell; more than any budget where it cannot.
func _step_cost(ent: Dictionary, idx: int) -> int:
	if idx < 0 or idx >= DogState.GRID_SIZE:
		return NO_WAY
	var occ: int = int(state.occ_grid[idx])
	if occ != 0 and occ != int(ent["id"]) and state.is_hostile(ent, state.get_entity(occ)):
		return NO_WAY
	var faction: int = int(state.get_owner_leader(ent).get("faction", 2))
	return data.tile_move_cost(state.level, movement_tile(idx, faction), get_entity_move_type(ent))


## Whether node a of the tree belongs to an earlier path than node b, or is an earlier step of the same.
func _is_path_before(a: int, b: int) -> bool:
	var first := data.cmtab_first_path
	return first[a] < first[b] or first[a] == first[b] and data.cmtab_depth[a] < data.cmtab_depth[b]


## Cells the CMTAB.DAT paths of a figure reach (MOD 22:0x020C), occupied ones included, as
## {cell index: true}.
func walkable_cells(eid: int) -> Dictionary:
	return walkable_from(state.get_entity(eid))


## The same for a figure that need not stand where it says.
func walkable_from(ent: Dictionary) -> Dictionary:
	return _cmtab_walk(ent, -1)["cells"] if _is_on_map(ent) else {}


func _is_on_map(ent: Dictionary) -> bool:
	return not ent.is_empty() and int(ent.get("le", 0)) > 0 and int(ent.get("x", -1)) >= 0 and int(ent.get("y", -1)) >= 0


## The walkable cells a figure may end its move on: on the map and empty.
func reachable_cells(eid: int) -> Array:
	var out: Array = []
	for k in walkable_cells(eid):
		var xy: Vector2i = DogState.idx_to_xy(int(k))
		if _can_stop_on(xy):
			out.append(xy)
	return out


## The cells lit for a move, as cell indices: the walkable ones and the figure's own.
func move_area(eid: int) -> Array:
	return _area_of(state.get_entity(eid), walkable_cells(eid))


func _area_of(ent: Dictionary, cells: Dictionary) -> Array:
	if not cells.is_empty():
		cells[DogState.cell_idx(int(ent["x"]), int(ent["y"]))] = true
	return cells.keys()


func _can_stop_on(cell: Vector2i) -> bool:
	return state.in_bounds(cell.x, cell.y) and state.get_occ(cell.x, cell.y) == 0


func find_move_path(eid: int, sx: int, sy: int, tx: int, ty: int) -> Array:
	## The walk DOG.EXE animates: the first CMTAB.DAT path (in file order) that reaches the target
	## under the movement rules (MOD 22:0x0928), cut at the target. Cells as [x, y], start included.
	var ent: Dictionary = state.get_entity(eid)
	if ent.is_empty() or sx < 0 or sy < 0:
		return [[tx, ty]]
	var probe: Dictionary = ent.duplicate()
	probe["x"] = sx
	probe["y"] = sy
	var node: int = _cmtab_walk(probe, DogState.cell_idx(tx, ty))["goal_node"]
	return _path_to(node, sx, sy) if node > 0 else [[sx, sy], [tx, ty]]


## The cells of the steps that lead to a node of the CMTAB tree, start included.
func _path_to(node: int, sx: int, sy: int) -> Array:
	var dirs: Array = []
	while node > 0:
		dirs.push_front(data.cmtab_dir[node])
		node = data.cmtab_parent[node]
	var out: Array = [[sx, sy]]
	var idx: int = DogState.cell_idx(sx, sy)
	for d in dirs:
		idx += int(DogData.CMTAB_STEP[int(d)])
		var xy: Vector2i = DogState.idx_to_xy(idx)
		out.append([xy.x, xy.y])
	return out


## Moves a figure to a reachable cell (MOD 22) with the berserk attack and the post-move attack
## highlight. The level's mid-turn checks of a player move are run by DogEngine.move_unit.
func move_unit(eid: int, tx: int, ty: int, allow_acted: bool = false) -> Dictionary:
	var ent: Dictionary = state.get_entity(eid)
	if ent.is_empty() or int(ent.get("le", 0)) <= 0:
		return {"ok": false, "error": "Entity not alive"}
	if not allow_acted and int(ent.get("acted", 0)) != 0:
		return {"ok": false, "error": "Entity already acted"}
	var walk: Dictionary = _cmtab_walk(ent, DogState.cell_idx(tx, ty)) if _is_on_map(ent) else {"goal_node": -1}
	if not _can_stop_on(Vector2i(tx, ty)) or int(walk["goal_node"]) < 0:
		return {"ok": false, "error": "Target (%d,%d) not reachable" % [tx, ty]}

	var old_x: int = int(ent["x"])
	var old_y: int = int(ent["y"])
	var area: Array = _area_of(ent, walk["cells"])
	var path: Array = _path_to(walk["goal_node"], old_x, old_y)
	state.place_entity(ent, tx, ty)
	ent["acted"] = 1
	if eng.recording_replay:
		state.add_event({
			"type": "move",
			"id": eid,
			"eid": eid,
			"name": str(ent.get("name", "")),
			"from": [old_x, old_y],
			"to": [tx, ty],
			"path": path,
			"area": area,
			"faction": int(state.get_owner_leader(ent).get("faction", 2)),
		})
	var result := {"ok": true, "entity_id": eid, "x": tx, "y": ty, "path": path, "berserk": false}

	state.post_move_attack_eid = -1
	if bool(ent.get("berserk", false)):
		# The class makes the berserker (MOD 22:0x10FB: Berettar as Mordbrenner).
		# MOD 22:0x111C-0x11E8: every adjacent occupied cell is a target, whatever its faction;
		# the first one (west, east, north, south) is attacked at once.
		result["berserk"] = true
		var tgt: int = _first_adjacent_target(eid, true)
		if tgt > 0:
			result["auto_attack"] = _attack(eid, tgt, true, true, true)
	elif not allow_acted and int(state.get_owner_leader(ent).get("faction", 2)) == 0:
		# Interactive move (MOD 22:0x1234): adjacent hostiles are highlighted and the next click
		# attacks one of them (MOD 09:0x1BA1).
		if not attackable_targets(eid).is_empty():
			state.post_move_attack_eid = eid
	return result


## First neighbour holding a living target, in the order of MOD 22:0x1149 (west, east, north, south).
## any_faction: every occupant counts (berserk highlight, MOD 26:0x0177); otherwise hostiles only.
func _first_adjacent_target(eid: int, any_faction: bool) -> int:
	var ent: Dictionary = state.get_entity(eid)
	if ent.is_empty() or int(ent.get("x", -1)) < 0:
		return -1
	var idx: int = DogState.cell_idx(int(ent["x"]), int(ent["y"]))
	for off_v in ATTACK_SCAN_OFFSETS:
		var nidx: int = idx + int(off_v)
		if nidx < 0 or nidx >= DogState.GRID_SIZE:
			continue
		var oid: int = int(state.occ_grid[nidx])
		if oid == 0 or oid == eid:
			continue
		var other: Dictionary = state.get_entity(oid)
		if other.is_empty() or int(other.get("le", 0)) <= 0:
			continue
		if any_faction or state.is_hostile(ent, other):
			return oid
	return -1


## Attack after a move without a prompt, as MOD 22:0x1234-0x12EE does for units moved by the
## "Folgen und angreifen" tactic (MOD 23, DS:0x7DF0 = 1): the first adjacent hostile in the order
## west, east, north, south. Returns the attack result, or {} when no hostile is adjacent.
func auto_attack(eid: int) -> Dictionary:
	var tgt: int = _first_adjacent_target(eid, false)
	if tgt <= 0:
		return {}
	return _attack(eid, tgt, true, true)


# -----------------------------------------------------------------------------
# Combat (MOD 02, MOD 20, MOD 21, MOD 26)
# -----------------------------------------------------------------------------

## Terrain value of the displayed map (MOD 20:0x116A): a fogged cell counts as the fog tile.
func terrain_mod(ent: Dictionary, x: int, y: int) -> int:
	return data.tile_combat_bonus(state.level, state.view_tile(x, y), get_entity_move_type(ent))


func command_radius(lead: Dictionary) -> int:
	## MOD 02:0x0FAA: BB for faction 0, otherwise BW + rank - 2; the holder of the Nachtschwert gets
	## +1 (MOD 21:0x0170, the holder named by the last equipment pass).
	var radius: int
	if int(lead.get("faction", 2)) == 0:
		radius = int(lead.get("bb_or_ai", 0))
	else:
		radius = int(lead.get("bw", 0)) + int(lead.get("rank", 0)) - 2
	if radius < 0:
		# MOD 21:0x012F: a negative radius is replaced by the leader's own rule (faction < 2: BB).
		radius = int(lead.get("bb_or_ai", 0)) if int(lead.get("faction", 2)) < 2 else int(lead.get("bw", 0)) + int(lead.get("rank", 0)) - 2
	return radius + radius_bonus(lead)


## MOD 21:0x0180: every range around the holder of the Nachtschwert is 1 wider.
func radius_bonus(lead: Dictionary) -> int:
	return int(state.radius_raised.get(int(lead.get("id", -1)), 0))


## The cells a leader commands, as grid indices (MOD 02:0x0FAA); none for a dead one or one who is not on
## the map.
func command_cells(lead: Dictionary) -> Array:
	if lead.is_empty() or int(lead["le"]) <= 0 or int(lead["x"]) < 0:
		return []
	return state.range_cells(int(lead["x"]), int(lead["y"]), command_radius(lead))


func in_command_radius(lead: Dictionary, x: int, y: int) -> bool:
	return _is_on_map(lead) and state.is_in_range(int(lead["x"]), int(lead["y"]), command_radius(lead), x, y)


func attackable_targets(eid: int) -> Array:
	var ent: Dictionary = state.get_entity(eid)
	if ent.is_empty() or int(ent.get("le", 0)) <= 0:
		return []
	var sx: int = int(ent["x"])
	var sy: int = int(ent["y"])
	var out: Array = []
	for d_v in DogData.CARDINAL_DIRS:
		var d: Vector2i = d_v
		var nx: int = sx + d.x
		var ny: int = sy + d.y
		if not state.in_bounds(nx, ny):
			continue
		var oid: int = state.get_occ(nx, ny)
		if oid == 0:
			continue
		var other: Dictionary = state.get_entity(oid)
		if other.is_empty() or int(other.get("le", 0)) <= 0:
			continue
		if state.is_hostile(ent, other):
			out.append(oid)
	return out


func attack(att_id: int, def_id: int, allow_acted: bool = false) -> Dictionary:
	return _attack(att_id, def_id, allow_acted, false)


## any_target: the target was chosen by an automatic attack (berserk or post-move scan), so the
## hostile/adjacent check of a player-chosen attack is skipped.
func _attack(att_id: int, def_id: int, allow_acted: bool, any_target: bool, berserk: bool = false) -> Dictionary:
	var att: Dictionary = state.get_entity(att_id)
	var def: Dictionary = state.get_entity(def_id)
	if att.is_empty() or def.is_empty():
		return {"ok": false, "error": "Invalid combatant"}
	if int(att["le"]) <= 0 or int(def["le"]) <= 0:
		return {"ok": false, "error": "Combatant dead"}
	var post_move_ok: bool = (state.post_move_attack_eid == att_id)
	if not allow_acted and not post_move_ok and int(att["acted"]) != 0:
		return {"ok": false, "error": "Attacker already acted"}
	if not any_target and not attackable_targets(att_id).has(def_id):
		return {"ok": false, "error": "Target not adjacent/hostile"}
	if post_move_ok:
		state.post_move_attack_eid = -1
	state.last_attacker = att_id
	state.last_defender = def_id

	var att_lead: Dictionary = state.get_owner_leader(att)
	var def_lead: Dictionary = state.get_owner_leader(def)
	var att_in_cmd: bool = str(att["kind"]) == "lead" or in_command_radius(att_lead, int(att["x"]), int(att["y"]))
	var def_in_cmd: bool = str(def["kind"]) == "lead" or in_command_radius(def_lead, int(def["x"]), int(def["y"]))

	var att_tmod: int = terrain_mod(att, int(att["x"]), int(att["y"]))
	var def_tmod: int = terrain_mod(def, int(def["x"]), int(def["y"]))
	var rng_def: int = int(state.rand_int(200) / 100)
	var rng_att: int = int(state.rand_int(200) / 100)

	# MOD 02:0x14CA AP/VP formulas (base and bonus kept apart for the FGT.RLC readout).
	# Status flags (Schild) do not enter the battle values.
	var att_base_ap: int = int(att["ap"]) if str(att["kind"]) == "lead" else int(att_lead["squad"]["ap"])
	var att_base_vp: int = int(att["vp"]) if str(att["kind"]) == "lead" else int(att_lead["squad"]["vp"])
	var def_base_ap: int = int(def["ap"]) if str(def["kind"]) == "lead" else int(def_lead["squad"]["ap"])
	var def_base_vp: int = int(def["vp"]) if str(def["kind"]) == "lead" else int(def_lead["squad"]["vp"])
	var atk_ap: int
	var atk_vp: int
	if str(att["kind"]) == "lead":
		atk_ap = att_tmod + att_base_ap + int(att["equip_ap_bonus"]) + rng_att
		atk_vp = att_base_vp + int(att["equip_vp_bonus"])
	else:
		atk_ap = att_tmod + att_base_ap + (int(att_lead["a_plus"]) if att_in_cmd else 0) + rng_att
		atk_vp = att_base_vp + (int(att_lead["v_plus"]) if att_in_cmd else 0)

	var def_vp: int
	var def_ap: int
	if str(def["kind"]) == "lead":
		def_vp = def_tmod + def_base_vp + int(def["equip_vp_bonus"]) + rng_def
		def_ap = def_base_ap + int(def["equip_ap_bonus"])
	else:
		def_vp = def_tmod + def_base_vp + (int(def_lead["v_plus"]) if def_in_cmd else 0) + rng_def
		def_ap = def_base_ap + (int(def_lead["a_plus"]) if def_in_cmd else 0)

	# MOD 02:0x2275: a positive difference is the loss budget, otherwise random(100) & 1.
	var diff_atk: int = atk_ap - def_vp
	var diff_def: int = def_ap - atk_vp
	var def_dmg_budget: int = diff_atk if diff_atk > 0 else (state.rand_int(100) & 1)
	var att_dmg_budget: int = diff_def if diff_def > 0 else (state.rand_int(100) & 1)

	var att_le_before: int = int(att["le"])
	var def_le_before: int = int(def["le"])
	var att_snap: Dictionary = att.duplicate(true) if eng.recording_replay else {}
	var def_snap: Dictionary = def.duplicate(true) if eng.recording_replay else {}
	var lit: Array = [att_id, def_id] + attackable_targets(att_id)
	lit = lit.map(func(eid: int) -> int: return DogState.cell_idx(int(state.get_entity(eid)["x"]), int(state.get_entity(eid)["y"])))
	var fight: Dictionary = _fight(att, def, att_lead, def_lead, att_dmg_budget, def_dmg_budget, berserk)
	att["le"] = fight["left_le" if fight["att_left"] else "right_le"]
	def["le"] = fight["right_le" if fight["att_left"] else "left_le"]
	att["acted"] = 1
	var att_le: Array = [att_le_before, int(att["le"])]
	var def_le: Array = [def_le_before, int(def["le"])]
	if eng.recording_replay:
		state.add_event({
			"type": "attack",
			"att_id": att_id,
			"def_id": def_id,
			"att_name": str(att.get("name", "Unit")),
			"def_name": str(def.get("name", "Enemy")),
			"att_snap": att_snap,
			"def_snap": def_snap,
			"atk_ap": atk_ap,
			"atk_vp": atk_vp,
			"def_ap": def_ap,
			"def_vp": def_vp,
			"att_base_ap": att_base_ap,
			"att_base_vp": att_base_vp,
			"def_base_ap": def_base_ap,
			"def_base_vp": def_base_vp,
			"att_in_command": att_in_cmd,
			"def_in_command": def_in_cmd,
			"fight": fight,
			"att_le": att_le,
			"def_le": def_le,
			"x": int(def["x"]),
			"y": int(def["y"]),
			"lit": lit,
		})
	# The battle screen ends with the promotion check (MOD 02:0x7ABB), before this battle's XP count.
	eng.check_promotions()

	# Blows of the mission 2 leaders, after the battle (MOD 26:0x16D4): paralysis (0x0F28), then the
	# ghoul kill (0x1048): the opponent of a ghoul leader's side dies outright, unit or leader.
	var ghoul_lead_id: int = -1
	var ghoul_cell: int = -1
	var sides := [[att_lead, def], [def_lead, att]]
	for side in sides:
		if bool(side[0].get("paralyzes", false)):
			side[1]["acted"] = 1
			side[1]["flags"] = 1
	for side in sides:
		if bool(side[0].get("ghoul", false)):
			ghoul_cell = DogState.cell_idx(int(side[1]["x"]), int(side[1]["y"]))
			side[1]["le"] = 0
			ghoul_lead_id = int(side[0]["id"])

	# The target's death comes first for the player's side, the attacker's for the computer and in
	# berserk (MOD 26:0x1532, 0x16FB).
	var target_first: bool = int(att_lead.get("faction", 2)) <= 1 and not berserk
	for eid in ([def_id, att_id] if target_first else [att_id, def_id]):
		# An event of an own mission can have taken a figure off at the other one's death.
		if int(state.get_entity(eid).get("le", 1)) <= 0:
			handle_death(eid)
			eng.levels.on_battle_death(eid)

	if ghoul_lead_id > 0 and ghoul_cell >= 0:
		_ghoul_spawn(ghoul_lead_id, ghoul_cell)

	return {
		"ok": true,
		"attacker_id": att_id,
		"defender_id": def_id,
		"atk_ap": atk_ap, "def_vp": def_vp,
		"def_ap": def_ap, "atk_vp": atk_vp,
		"att_base_ap": att_base_ap, "att_base_vp": att_base_vp,
		"def_base_ap": def_base_ap, "def_base_vp": def_base_vp,
		"att_in_command": att_in_cmd,
		"def_in_command": def_in_cmd,
		"fight": fight,
		"att_le": att_le,
		"def_le": def_le,
	}


## Fights on the battle screen (DogBattle). Sides (MOD 02:0x14CA): factions 0 and 1 stand right, the
## others left; two sides of the others put the defender left and mirror the figures on the right; in
## berserk against an own figure the berserker stands left.
## Returns the LE both sides keep and all a replay of the fight needs: its setup and random coins.
func _fight(att: Dictionary, def: Dictionary, att_lead: Dictionary, def_lead: Dictionary, att_budget: int, def_budget: int, berserk: bool) -> Dictionary:
	var att_own: bool = int(att_lead.get("faction", 2)) <= 1
	var def_own: bool = int(def_lead.get("faction", 2)) <= 1
	var att_left: bool = def_own and (not att_own or berserk)
	var both_foreign: bool = not att_own and not def_own
	var att_side := {"kind": _battle_kind(att, att_lead, att_left, false, both_foreign), "le": int(att["le"]), "budget": att_budget, "bw": get_entity_bw(att)}
	var def_side := {"kind": _battle_kind(def, def_lead, not att_left, true, both_foreign), "le": int(def["le"]), "budget": def_budget, "bw": get_entity_bw(def)}
	var setup := {}
	for key in att_side:
		setup["left_" + key] = (att_side if att_left else def_side)[key]
		setup["right_" + key] = (def_side if att_left else att_side)[key]
	var coins: Array = []
	var battle := DogBattle.new(setup, func() -> int:
		coins.append(state.rand_int(100) & 1)
		return coins.back())
	battle.run()
	return {
		"setup": setup,
		"coins": coins,
		"att_left": att_left,
		"right_mirrored": both_foreign,
		"left_le": battle.left_le,
		"right_le": battle.right_le,
	}


func _battle_kind(ent: Dictionary, lead: Dictionary, left: bool, defending: bool, both_foreign: bool) -> int:
	if str(ent["kind"]) == "lead":
		return DogBattle.Kind.LEADER
	var archetype: int = data.fighting_figure(lead)
	if left:
		return DogBattle.left_squad_kind(archetype, defending)
	return DogBattle.Kind.MELEE if both_foreign else DogBattle.right_squad_kind(archetype)


func _ghoul_spawn(lead_id: int, cell: int) -> void:
	## MOD 26:0x12E2: the ghoul leader's first free member slot k (MOD 26:0x1210) becomes a unit
	## with LE 9, acted 1, flags 0 on the victim's cell.
	var gl: Dictionary = state.get_entity(lead_id)
	if gl.is_empty():
		return
	var uids: Array = gl.get("unit_ids", [])
	var new_uid: int = DogEntities.free_unit_id(gl)
	if new_uid < 0:
		return
	var xy: Vector2i = DogState.idx_to_xy(cell)
	if not state.in_bounds(xy.x, xy.y) or state.get_occ(xy.x, xy.y) != 0:
		return
	var gu: Dictionary = DogEntities.new_unit(gl, new_uid)
	gu["acted"] = 1
	state.entities[new_uid] = gu
	state.place_entity(gu, xy.x, xy.y)
	uids.append(new_uid)
	gl["unit_ids"] = uids
	eng.record_spawn(gu)
	state.log_event("Ghoul infection spawned unit %d at (%d,%d)" % [new_uid, xy.x, xy.y])


## Item named for a fallen leader of the enemy slots: his "drop_item", in the original missions items.json
## "boss_drop".
func boss_item(level_id: int, enemy_slot: int) -> int:
	if state.level_script != "original":
		return int(eng.armies.slot_lead(enemy_slot).get("drop_item", 0)) if enemy_slot >= 0 else 0
	for it_v in data.items:
		var it: Dictionary = it_v
		var bd: Variant = it.get("boss_drop", null)
		if bd is Dictionary and int(bd.get("mission", -1)) == level_id and int(bd.get("enemy_slot", -1)) == enemy_slot:
			return int(it.get("id", 0))
	return 0


## A figure dies (MOD 26:0x0C96). When a leader dies the whole must-survive list is checked, also for
## heroes who fell in an earlier mission; a lost mission pays no reward.
func handle_death(dead_id: int) -> void:
	var dead: Dictionary = state.get_entity(dead_id)
	if dead.is_empty():
		return
	var figure: Dictionary = dead.duplicate(true)
	state.remove_entity_from_grid(dead_id)
	if str(dead["kind"]) == "lead":
		state.active_enemy_slots.erase(dead_id)
		state.promotion_queue.erase(dead_id)
		state.add_event({
			"type": "death",
			"eid": dead_id,
			"name": str(dead.get("name", "")),
			"portrait": str(dead["portrait"]),
			"death_text": int(dead.get("death_text", -1)),
			"figure": figure,
		})
		for ms_v in state.must_survive:
			var fallen: Dictionary = must_survive_leader(str(ms_v))
			if not fallen.is_empty() and int(fallen.get("le", 0)) <= 0:
				eng.levels.lose("%s died" % str(fallen["name"]))
				return
	else:
		state.add_event({"type": "death", "eid": dead_id, "figure": figure})
		(state.get_owner_leader(dead).get("unit_ids", []) as Array).erase(dead_id)
	_pay_rewards(dead_id, dead)


## Leader named in the must-survive list: a hero key (on the map or left behind) or "EN[slot]".
## {} when the level has no such leader yet.
func must_survive_leader(key: String) -> Dictionary:
	if key.begins_with("EN["):
		return eng.armies.slot_lead(key.substr(3).to_int())
	if state.hero_ids_by_name.has(key):
		return state.get_entity(int(state.hero_ids_by_name[key]))
	return state.benched_heroes.get(key, {})


## MOD 26:0x0800: gold and XP of the dead figure's leader go to the other side of the last battle or
## lethal spell, if its leader has faction 0. Deaths without a battle are paid too when the dead
## figure was one of these two.
func _pay_rewards(dead_id: int, dead: Dictionary) -> void:
	var winner_id: int = -1
	if dead_id == state.last_defender:
		winner_id = state.last_attacker
	elif dead_id == state.last_attacker:
		winner_id = state.last_defender
	var winner: Dictionary = state.get_owner_leader(state.get_entity(winner_id))
	if winner.is_empty() or int(winner["faction"]) != 0:
		return
	var rw: Dictionary = state.get_owner_leader(dead).get("rewards", {})
	var is_lead: bool = str(dead["kind"]) == "lead"
	var gold: int = int(rw.get("leader_gold" if is_lead else "unit_gold", 0))
	var xp: int = int(rw.get("leader_xp" if is_lead else "unit_xp", 0))
	state.gold += gold
	winner["xp"] = int(winner["xp"]) + xp
	if not is_lead:
		return
	# The item is named only for a boss who was attacked (MOD 26:0x092C against 0x0B1B).
	var item: int = boss_item(state.campaign_level(), int(dead.get("enemy_slot", -1))) if dead_id == state.last_defender else 0
	state.add_event({"type": "reward", "name": str(winner.get("name", "")), "gold": gold, "xp": xp, "item_id": item})
	# In own missions he leaves it at once, unless it is the item of the won mission.
	if item > 0 and state.level_script != "original" and item != eng.levels.reward_item():
		state.party_bag.append(item)


# -----------------------------------------------------------------------------
# Spells (MOD 24)
# -----------------------------------------------------------------------------

func leader_spell_max_st(lead: Dictionary, spell_id: int) -> int:
	return DogData.spell_max_st(int(lead.get("spell_mask", 0)), spell_id)


## Player command. The target must lie in the caster's command radius (MOD 24:0x0210) and fit the
## spell's target rule (MOD 24:0x0000); Alle Heilen needs none.
func cast_spell(caster_id: int, spell_id: int, st: int, tx: int, ty: int) -> Dictionary:
	var caster: Dictionary = state.get_entity(caster_id)
	if caster.is_empty() or str(caster["kind"]) != "lead" or int(caster["le"]) <= 0:
		return {"ok": false, "error": "Invalid caster"}
	if int(caster["acted"]) != 0:
		return {"ok": false, "error": "Caster already acted"}
	var sp: Dictionary = data.get_spell(spell_id)
	if sp.is_empty():
		return {"ok": false, "error": "Unknown spell %d" % spell_id}
	var max_st: int = leader_spell_max_st(caster, spell_id)
	if st < 1 or st > max_st or sp["levels"][st - 1] == null:
		return {"ok": false, "error": "Spell level %d unavailable (max %d)" % [st, max_st]}
	var mp_cost: int = int(sp["mp_cost"][st - 1])
	if int(caster["mp"]) < mp_cost:
		return {"ok": false, "error": "Not enough MP (%d < %d)" % [int(caster["mp"]), mp_cost]}
	var err: String = spell_target_error(caster, spell_id, tx, ty)
	if not err.is_empty():
		return {"ok": false, "error": err}
	var affected: Array = cast(caster_id, spell_id, st, tx, ty)
	return {"ok": true, "spell": str(sp["name"]), "st": st, "mp_left": int(caster["mp"]), "affected": affected}


## Why the player may not aim the spell at the cell, or "".
func spell_target_error(caster: Dictionary, spell_id: int, tx: int, ty: int) -> String:
	var mode: int = int(data.get_spell(spell_id).get("target_mode", 1))
	if mode == TARGET_SELF:
		return ""
	if not state.in_bounds(tx, ty) or not in_command_radius(caster, tx, ty):
		return "Target (%d,%d) out of range" % [tx, ty]
	var occ: int = state.get_occ(tx, ty)
	if mode == TARGET_LEADER and str(state.get_entity(occ).get("kind", "")) != "lead":
		return "The spell needs a leader as its target"
	if mode == TARGET_FIGURE and occ == 0:
		return "The spell needs a figure as its target"
	return ""


## Runs a spell without any check (MOD 24:0x07A0) and returns the figures it touched. The caster pays
## the MP, also below 0 (the computer player needs only MP > 0), and has acted. caster_id -1: a spell
## without a caster (the level 11 traps).
func cast(caster_id: int, spell_id: int, st: int, tx: int, ty: int) -> Array:
	var sp: Dictionary = data.get_spell(spell_id)
	# Own values can leave out a strength that somebody has: the next lower one counts.
	while st > 0 and sp["levels"][st - 1] == null:
		st -= 1
	if st == 0:
		return []
	var ldata: Dictionary = sp["levels"][st - 1]
	var caster: Dictionary = state.get_entity(caster_id)
	var area: Dictionary = spell_area(ldata, DogState.cell_idx(tx, ty))
	if int(sp["effect_type"]) == EFFECT_HEAL_ALL:
		# MOD 24:0x0DD3: every friend on the map
		area.clear()
		for cell in _friends_cells(range(DogState.GRID_SIZE)):
			area[cell] = ldata["ring_values"][0]
	var affected: Array = []
	state.add_event({
		"type": "spell",
		"caster_id": caster_id,
		"name": str(caster.get("name", "")),
		"spell_id": spell_id,
		"st": st,
		"tx": tx,
		"ty": ty,
		"cells": _friends_cells(area.keys()) if bool(sp["anim_only_valid_targets"]) else area.keys(),
		"affected": affected,
	})
	for cell in area:
		var oid: int = int(state.occ_grid[cell])
		if oid > 0:
			_apply_spell(caster_id, oid, int(sp["effect_type"]), st, int(area[cell]), affected)
	if not caster.is_empty():
		caster["mp"] = int(caster["mp"]) - int(sp["mp_cost"][st - 1])
		caster["acted"] = 1
	return affected


## Those of the cells that hold a figure whose leader faction is < 2 (MOD 24:0x0682).
func _friends_cells(cells: Array) -> Array:
	return cells.filter(func(cell: int) -> bool:
		var e: Dictionary = state.get_entity(int(state.occ_grid[cell]))
		return not e.is_empty() and state.is_allied_to_player(e))


## The cells a spell of the level `ldata` strikes, in that order, with its value there (MOD 24:0x0C62):
## center +/- offset[i] for i < max(1, count[radius - 1]) of the DS:0x7C74 table (grid indices; + only
## below 0x1081, - only for offset > 0 and above 0), value ring_values[ring_distance[i]].
func spell_area(ldata: Dictionary, center: int) -> Dictionary:
	var values: Array = ldata["ring_values"]
	var area: Dictionary = {}
	var offsets: Array = data.aoe_tables["tile_offsets"]
	var rings: Array = data.aoe_tables["ring_distances"]
	var counts: Array = data.aoe_tables["half_plane_counts"]
	for i in range(maxi(1, int(counts[int(ldata["radius"]) - 1]))):
		var off: int = int(offsets[i])
		if center + off < DogState.GRID_SIZE:
			area[center + off] = values[mini(int(rings[i]), values.size() - 1)]
		if off > 0 and center - off > 0:
			area[center - off] = values[mini(int(rings[i]), values.size() - 1)]
	return area


## MOD 24:0x0308 on one occupant. A leader with MV >= ST is immune. Heilen, Zeit and Schild act on
## targets whose leader faction is < 2, whoever casts them; damage and paralysis act on everyone. Alle
## Heilen knows no immunity.
func _apply_spell(caster_id: int, oid: int, etype: int, st: int, val: int, affected: Array) -> void:
	var tgt: Dictionary = state.get_entity(oid)
	if tgt.is_empty() or int(tgt.get("le", 0)) <= 0:
		return
	if str(tgt["kind"]) == "lead" and int(tgt.get("mv", 0)) >= st and etype != EFFECT_HEAL_ALL:
		affected.append({"id": oid, "immune_mv": true})
		return
	var friendly: bool = state.is_allied_to_player(tgt)
	match etype:
		0, EFFECT_HEAL_ALL:
			if friendly:
				tgt["le"] = min(9, int(tgt["le"]) + val)
				affected.append({"id": oid, "le": int(tgt["le"])})
		1: # damage, every faction
			tgt["le"] = max(0, int(tgt["le"]) - val)
			affected.append({"id": oid, "le": int(tgt["le"])})
			if int(tgt["le"]) == 0:
				state.last_attacker = caster_id
				state.last_defender = oid
				handle_death(oid)
		2: # Blenden / Gefrieren / Lähmung, every faction
			tgt["flags"] = val
			tgt["acted"] = 1
			affected.append({"id": oid, "status": val})
		4: # Zeit
			if friendly:
				tgt["acted"] = 0
				affected.append({"id": oid, "acted": 0})
		5: # Schild
			if friendly:
				tgt["flags"] = val + 0x7F
				affected.append({"id": oid, "shield": val + 0x7F})
		6: # Magische Falle: MP drain on leaders
			if str(tgt["kind"]) == "lead":
				tgt["mp"] = max(0, int(tgt["mp"]) - val)
				affected.append({"id": oid, "mp": int(tgt["mp"])})


# -----------------------------------------------------------------------------
# Rest (MOD 25), orders
# -----------------------------------------------------------------------------

func rest_leader(leader_id: int) -> Dictionary:
	var l: Dictionary = state.get_entity(leader_id)
	if l.is_empty() or str(l["kind"]) != "lead" or int(l["le"]) <= 0:
		return {"ok": false, "error": "Invalid leader"}
	if int(l["acted"]) != 0:
		return {"ok": false, "error": "Already acted"}
	l["acted"] = 1
	l["le"] = min(9, int(l["le"]) + 3)
	_add_rest_event(l, [{"id": leader_id, "le": int(l["le"])}])
	return {"ok": true, "entity_id": leader_id, "le": int(l["le"])}


func _add_rest_event(lead: Dictionary, healed: Array) -> void:
	state.add_event({"type": "rest", "eid": int(lead["id"]), "name": str(lead["name"]), "healed": healed})


func rest_all_units(leader_id: int) -> Dictionary:
	## MOD 25:0x0370 ("Einheiten ausruhen"): +2 LE cap 9 for all unacted units & leader.
	var l: Dictionary = state.get_entity(leader_id)
	if l.is_empty() or str(l["kind"]) != "lead" or int(l["le"]) <= 0:
		return {"ok": false, "error": "Invalid leader"}
	var healed: Array = []
	for uid_v in l.get("unit_ids", []):
		var u: Dictionary = state.get_entity(int(uid_v))
		if not u.is_empty() and int(u["le"]) > 0 and int(u["acted"]) == 0 and int(u["le"]) < 9:
			u["acted"] = 1
			u["le"] = min(9, int(u["le"]) + 2)
			healed.append({"id": int(u["id"]), "le": int(u["le"])})
	if int(l["acted"]) == 0:
		l["acted"] = 1
		l["le"] = min(9, int(l["le"]) + 2)
		healed.append({"id": leader_id, "le": int(l["le"])})
	if not healed.is_empty():
		_add_rest_event(l, healed)
	return {"ok": true, "healed": healed}


func suspend_unit(eid: int) -> Dictionary:
	var e: Dictionary = state.get_entity(eid)
	if e.is_empty() or int(e["le"]) <= 0:
		return {"ok": false, "error": "Invalid entity"}
	e["acted"] = 1
	return {"ok": true, "entity_id": eid, "acted": 1}


func set_tactic(leader_id: int, tactic: int) -> Dictionary:
	var l: Dictionary = state.get_entity(leader_id)
	if l.is_empty() or str(l["kind"]) != "lead":
		return {"ok": false, "error": "Invalid leader"}
	if tactic < 0 or tactic > 2:
		return {"ok": false, "error": "Tactic must be 0 (Warten), 1 (Folgen), or 2 (Folgen und angreifen)"}
	l["tactic"] = tactic
	l.erase("own_tactic")
	return {"ok": true, "leader_id": leader_id, "tactic": tactic}


# -----------------------------------------------------------------------------
# Equipment (MOD 03)
# -----------------------------------------------------------------------------

## Items in the two hand slots (0 and 1); slot 2 is storage.
static func _hands(lead: Dictionary) -> Array:
	return (lead["equip_slots"] as Array).slice(0, 2).map(func(item: Variant) -> int: return int(item))


## Effects of an item beside its AP and VP (items.json "special"), {} without any.
func _item_effect(item_id: int) -> Dictionary:
	var special: Variant = data.get_item(item_id).get("special", null)
	return special if special is Dictionary else {}


## Equipment screen (MOD 03:0x1359): the item in the hand (state.party_bag[bag_index]) and the slot
## trade places; bag_index -1 takes the slot's item into the hand. In the original missions the hand
## holds one item, so a second one cannot be taken. Nothing changes on an error. The items work from
## the equipment pass on (equipment_pass).
func equip_from_bag(leader_id: int, slot: int, bag_index: int) -> Dictionary:
	var l: Dictionary = state.get_entity(leader_id)
	if not state.mustering or not can_recruit(leader_id):
		return {"ok": false, "error": "Equipment can only be changed before a mission"}
	if slot < 0 or slot > 2:
		return {"ok": false, "error": "Slot must be 0, 1, or 2"}
	var bag: Array = state.party_bag
	if bag_index < -1 or bag_index >= bag.size():
		return {"ok": false, "error": "No item at index %d" % bag_index}
	if bag_index < 0 and not bag.is_empty() and state.level_script == "original":
		return {"ok": false, "error": "The hand already holds an item"}
	var slots: Array = l["equip_slots"]
	var slot_item: int = int(slots[slot])
	var hand_item: int = int(bag[bag_index]) if bag_index >= 0 else 0
	if slot_item == 0 and hand_item == 0:
		return {"ok": false, "error": "Nothing to swap"}
	slots[slot] = hand_item
	if bag_index < 0:
		bag.append(slot_item)
	elif slot_item > 0:
		bag[bag_index] = slot_item
	else:
		bag.remove_at(bag_index)
	return {"ok": true, "leader_id": leader_id, "equip_slots": slots.duplicate(), "party_bag": bag.duplicate()}


## The player leaves the equipment screen (MOD 03:0x19D8): the raises of the last pass are taken back
## and the pass runs over the hero list. The list has no end mark, so entries of a longer list of an
## earlier mission stay behind the new ones and their heroes are passed a second time (not in own missions).
func equipment_pass(heroes: Array) -> void:
	state.equip_list = heroes + (state.equip_list.slice(heroes.size()) if state.level_script == "original" else [])
	for hid in state.bb_raised:
		_raise(hid, "bb_or_ai", -int(state.bb_raised[hid]))
	for hid in state.mv_raised:
		_raise(hid, "mv", -int(state.mv_raised[hid]))
	state.bb_raised = {}
	state.radius_raised = {}
	state.mv_raised = {}
	for hid in state.equip_list:
		_equip_leader(_hero_record(int(hid)))


func _hero_record(hid: int) -> Dictionary:
	if state.entities.has(hid):
		return state.entities[hid]
	for l in state.benched_heroes.values():
		if int(l["id"]) == hid:
			return l
	return {}


func _raise(hid: int, key: String, by: int) -> void:
	var l: Dictionary = _hero_record(hid)
	if not l.is_empty():
		l[key] = int(l[key]) + by


## MOD 03:0x15B8 for one leader, slots 0 and 1 in order: AP/VP bonus from the item table and the item's
## effects (items.json "special"): mp_per_rank (with mv_bonus for leaders with a max MP: Feuerstab; else with
## MP left: Magieschwert, Schädelstab), bb_bonus and command_radius_bonus (Nachtschwert: BB and the reach of
## every range around him), mp_delta (Magieharpune), mp_mult (Magierune).
func _equip_leader(l: Dictionary) -> void:
	if l.is_empty():
		return
	l["equip_ap_bonus"] = 0
	l["equip_vp_bonus"] = 0
	var rank_mod: int = int(l["rank"]) & 3
	var mv_bonus: int = 0
	var bb_bonus: int = 0
	var radius_bonus: int = 0
	for item in _hands(l):
		var it: Dictionary = data.get_item(item)
		var effect: Dictionary = _item_effect(item)
		var mp: int = int(l["mp"])
		var mv: int = int(effect.get("mv_bonus", 0)) if int(l["max_mp"]) != 0 else 0
		if mp != 0 or mv != 0:
			l["mp"] = maxi(0, mp * int(effect.get("mp_mult", 1)) + int(effect.get("mp_per_rank", 0)) * rank_mod + int(effect.get("mp_delta", 0)))
		mv_bonus += mv
		bb_bonus += int(effect.get("bb_bonus", 0))
		radius_bonus += int(effect.get("command_radius_bonus", 0))
		l["equip_ap_bonus"] = int(l["equip_ap_bonus"]) + int(it.get("ap_bonus", 0))
		l["equip_vp_bonus"] = int(l["equip_vp_bonus"]) + int(it.get("vp_bonus", 0))
	if mv_bonus != 0:
		l["mv"] = int(l["mv"]) + mv_bonus
		state.mv_raised[int(l["id"])] = mv_bonus
	if bb_bonus != 0:
		l["bb_or_ai"] = int(l["bb_or_ai"]) + bb_bonus
		state.bb_raised[int(l["id"])] = bb_bonus
	if radius_bonus != 0:
		state.radius_raised[int(l["id"])] = radius_bonus


# -----------------------------------------------------------------------------
# Recruitment (MOD 04), promotion (MOD 05)
# -----------------------------------------------------------------------------

## A hero of the level's list who takes part in the recruiting and equipment screens.
func can_recruit(hero_id: int) -> bool:
	return state.recruiters.has(hero_id)


## Recruit table entry of a leader's current squad: the stored unit_type_id, otherwise the first
## entry with the squad's name, looked up in the leader's own recruit types first. -1 when unknown.
func squad_unit_type(l: Dictionary) -> int:
	var sq: Dictionary = l.get("squad", {})
	if sq.has("unit_type_id"):
		return int(sq["unit_type_id"])
	var sq_name: String = str(sq.get("name", ""))
	for rt_v in l.get("recruit_types", []):
		if str(data.get_recruit_unit(int(rt_v)).get("name", "")) == sq_name:
			return int(rt_v)
	for ru_v in data.recruit_units:
		var ru: Dictionary = ru_v
		if str(ru.get("name", "")) == sq_name:
			return int(ru.get("id", -1))
	return -1


func _remove_units(l: Dictionary, n: int) -> void:
	var uids: Array = l["unit_ids"]
	for _i in range(n):
		state.entities.erase(int(uids.pop_back()))


func recruit_units(leader_id: int, unit_type_id: int, count: int) -> Dictionary:
	## Buying and selling squad units (MOD 04:0x146C): one unit type per leader, at most 8 units,
	## gold - cost per unit bought, gold + cost per unit returned. Units beyond the cap of 8 are
	## neither added nor charged. Switching to another type returns the whole current squad at its
	## own type's price first. count < 0 returns units of the current type.
	## The squad moves the way of its type: riders ride, falcons and dragons fly (DOG.EXE writes foot
	## movement for every squad, MOD 04:0x0354).
	var l: Dictionary = state.get_entity(leader_id)
	if not state.mustering or not can_recruit(leader_id):
		return {"ok": false, "error": "Units can only be recruited before a mission"}
	var ru: Dictionary = data.get_recruit_unit(unit_type_id)
	if ru.is_empty():
		return {"ok": false, "error": "Unknown recruit unit_type_id %d" % unit_type_id}
	var cur_uids: Array = l["unit_ids"]
	var cur_type: int = squad_unit_type(l)
	var unit_cost: int = int(ru["gold_cost"])
	var same_type: bool = cur_uids.is_empty() or cur_type == unit_type_id
	if count < 0:
		if not same_type:
			return {"ok": false, "error": "Squad is not of unit type %d" % unit_type_id}
		var sell_n: int = mini(-count, cur_uids.size())
		if sell_n <= 0:
			return {"ok": false, "error": "No units to sell"}
		state.gold += unit_cost * sell_n
		_remove_units(l, sell_n)
		return {"ok": true, "leader_id": leader_id, "unit_name": str(ru["name"]), "count": (l["unit_ids"] as Array).size(), "gold_left": state.gold}
	if count < 1 or count > 8:
		return {"ok": false, "error": "Count must be 1..8"}
	var refund: int = 0
	var old_cnt: int = cur_uids.size()
	if not same_type:
		var old_ru: Dictionary = data.get_recruit_unit(cur_type)
		refund = int(old_ru.get("gold_cost", 0)) * old_cnt
		old_cnt = 0
	var add_n: int = mini(count, 8 - old_cnt)
	if add_n <= 0:
		return {"ok": false, "error": "Squad already at max (8)"}
	var total_cost: int = unit_cost * add_n
	if state.gold + refund < total_cost:
		return {"ok": false, "error": "Not enough gold (%d < %d)" % [state.gold + refund, total_cost]}
	state.gold += refund - total_cost
	if not same_type:
		_remove_units(l, cur_uids.size())
	set_squad_type(l, unit_type_id)
	eng.armies.add_units(l, add_n)
	for u_v in l["unit_ids"]:
		var u: Dictionary = state.get_entity(int(u_v))
		if not u.is_empty():
			u["name"] = str(ru["name"])
	return {"ok": true, "leader_id": leader_id, "unit_name": str(ru["name"]), "count": (l["unit_ids"] as Array).size(), "gold_left": state.gold, "added": add_n, "refund": refund}


func set_squad_type(l: Dictionary, unit_type_id: int) -> void:
	var ru: Dictionary = data.get_recruit_unit(unit_type_id)
	if ru.is_empty():
		return
	l["squad"] = {
		"name": str(ru["name"]),
		"ap": int(ru["ap"]),
		"vp": int(ru["vp"]),
		"bw": int(ru["bw"]),
		"move_type": int(ru["move_combat_type"]),
		"unit_type_id": unit_type_id,
	}
	if ru.has("sounds"):
		l["squad"]["sounds"] = ru["sounds"]
	l["combat_archetype"] = int(ru["sprite_id"])


## MOD 05:0x0B3C, 0x0A6C: a living player leader of rank 1 or 2 whose XP reached its threshold (> 0)
## and whose class lists a next class.
func can_promote(l: Dictionary) -> bool:
	if l.is_empty() or str(l.get("kind", "")) != "lead" or int(l.get("faction", 2)) != 0 or int(l.get("le", 0)) <= 0:
		return false
	var xp_req: int = int(l.get("xp_threshold", 0))
	return xp_req > 0 and int(l.get("xp", 0)) >= xp_req and int(l.get("rank", 1)) <= 2 \
		and not promotion_classes(l).is_empty()


## Leaders who are promoted now, in the grid order of MOD 05:0x0B3C.
func promotable_leaders() -> Array:
	var out: Array = []
	for idx in range(DogState.GRID_SIZE):
		var oid: int = int(state.occ_grid[idx])
		if oid > 0 and can_promote(state.get_entity(oid)):
			out.append(oid)
	return out


## The classes a leader can choose from: the window offers two branches (MOD 05:0x0212).
func promotion_classes(l: Dictionary) -> Array:
	return (l.get("next_classes", []) as Array).filter(func(id: Variant) -> bool: return int(id) < data.classes.size()).slice(0, 2)


## MOD 05:0x06AA: the values of the chosen class replace the leader's. XP, LE, the equipment bonus and
## the squad stay; the raise of a held Feuerstab or Nachtschwert is lost until the next equipment pass.
func promote_leader(leader_id: int, branch_idx: int) -> Dictionary:
	var l: Dictionary = state.get_entity(leader_id)
	var nexts: Array = promotion_classes(l)
	if not can_promote(l) or branch_idx < 0 or branch_idx >= nexts.size():
		return {"ok": false, "error": "Leader not eligible for promotion branch %d" % branch_idx}
	take_class(l, data.get_promo_class(int(nexts[branch_idx])))
	return {"ok": true, "leader_id": leader_id, "new_title": str(l["title"]), "rank": int(l["rank"])}


## The leader becomes what the class says.
func take_class(l: Dictionary, cls: Dictionary) -> void:
	l["bb_or_ai"] = int(cls["bb"])
	l["mv"] = int(cls["mv"])
	l["title"] = str(cls["title"])
	l["move_type"] = int(cls["move_type"])
	l["ap"] = int(cls["ap"])
	l["vp"] = int(cls["vp"])
	l["bw"] = int(cls["bw"])
	l["rank"] = int(cls["rank"])
	l["a_plus"] = int(cls["a_plus"])
	l["v_plus"] = int(cls["v_plus"])
	l["mp"] = int(cls["mp"])
	l["max_mp"] = int(cls["max_mp"])
	l["spell_mask"] = str(cls["spell_mask_hex"]).hex_to_int()
	l["xp_threshold"] = int(cls["xp_threshold"])
	l["portrait_id"] = int(cls["portrait_id"])
	if cls.has("portrait"):
		l["portrait"] = str(cls["portrait"])
	l["berserk"] = bool(cls.get("berserk", false))
	var rec_ids: Array = []
	for r_v in cls.get("recruit_types", []):
		rec_ids.append(int(r_v["unit_id"]))
	l["recruit_types"] = rec_ids
	l["next_classes"] = cls.get("next_classes", []).duplicate()


# -----------------------------------------------------------------------------
# Round start (main image, file 0x4090)
# -----------------------------------------------------------------------------

func round_start_effects() -> void:
	## For every occupied cell in grid order:
	## - status flags: odd -> 0 (acted unchanged); even and > 0 -> flags - 1 and acted = 1;
	##   0 -> acted = 0;
	## - a unit next to its own leader gains 2 LE (cap 9);
	## - a faction-0 leader with an item in his hands that acts every round (round_mp, round_le of items.json
	##   "special": Blitzstab + 1 MP, Höllenstab + 2 MP, Magierune - 1 LE) gets that; MP is then capped at max
	##   MP; LE 0 kills the leader.
	for idx in range(DogState.GRID_SIZE):
		var oid: int = int(state.occ_grid[idx])
		if oid <= 0:
			continue
		var e: Dictionary = state.get_entity(oid)
		if e.is_empty() or int(e.get("le", 0)) <= 0:
			continue
		var fl: int = int(e.get("flags", 0))
		if fl > 0:
			if (fl & 1) != 0:
				e["flags"] = 0
			else:
				e["flags"] = fl - 1
				e["acted"] = 1
		else:
			e["acted"] = 0
		if str(e.get("kind", "")) != "lead":
			for off_v in ROUND_NEIGHBOUR_OFFSETS:
				var nidx: int = idx + int(off_v)
				if nidx < 0 or nidx >= DogState.GRID_SIZE:
					continue
				var nid: int = int(state.occ_grid[nidx])
				if nid > 0 and nid == int(e.get("owner_id", -1)):
					e["le"] = min(9, int(e["le"]) + 2)
			continue
		if int(e.get("faction", 2)) != 0:
			continue
		# What a leader of the enemy slots holds is for the display only (DS:0x862A), also on the player's side.
		var hands: Array = [0, 0] if e.has("enemy_slot") else _hands(e)
		for k in range(2):
			if k == 0 or hands[0] != hands[1]:
				var effect: Dictionary = _item_effect(hands[k])
				e["mp"] = int(e["mp"]) + int(effect.get("round_mp", 0))
				e["le"] = mini(9, int(e["le"]) + int(effect.get("round_le", 0)))
		if int(e.get("mp", 0)) > int(e.get("max_mp", 0)):
			e["mp"] = int(e.get("max_mp", 0))
		if int(e["le"]) <= 0:
			e["le"] = 0
			state.log_event("%s dies from a held item" % str(e.get("name", "")))
			handle_death(oid)
			if eng.levels.ended():
				return
