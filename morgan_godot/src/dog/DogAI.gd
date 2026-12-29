## Computer control: end-of-turn squad tactics (MOD 23:0x006C) and the computer player (MOD 30:0x1724).
## Both run inside end_turn and move figures through DogRules.move_unit, which does not run the
## level's checks of a player move (MOD 09:0x0E5A).
## Part of DogEngine: reads and changes eng.state through the engine.
class_name DogAI
extends RefCounted

const DogEntities := preload("res://src/dog/DogEntities.gd")

const DogArmies := preload("res://src/dog/DogArmies.gd")

const HEILEN := 1
## Limits of the two lists of the scan (MOD 20:0x0C45, 0x0B28).
const SCAN_MAX := 80
const SCAN_MAX_LEADERS := 10

## Cell the running leader marches to when its target figure is gone (DS:0x75C0, see _march).
var _fallback_cell := Vector2i.ZERO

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
# Scan (MOD 20:0x094C)
# -----------------------------------------------------------------------------

## Hostile figures ("all") and hostile leaders ("leaders") in the leader's scan range, row-major
## (MOD 20:0x094C).
func get_enemies_in_range(lead: Dictionary, fixed_radius_8: bool = false) -> Dictionary:
	var all_e: Array = []
	var lead_e: Array = []
	if int(lead.get("x", -1)) < 0:
		return {"all": all_e, "leaders": lead_e}
	for idx in state.range_cells(int(lead["x"]), int(lead["y"]), scan_radius(lead, fixed_radius_8)):
		var oid: int = int(state.occ_grid[idx])
		if oid <= 0 or oid >= 180:
			continue
		var other: Dictionary = state.get_entity(oid)
		if other.is_empty() or int(other.get("le", 0)) <= 0:
			continue
		if state.is_hostile(lead, other):
			if all_e.size() < SCAN_MAX:
				all_e.append(other)
			if str(other["kind"]) == "lead" and lead_e.size() < SCAN_MAX_LEADERS:
				lead_e.append(other)
	return {"all": all_e, "leaders": lead_e}


## How far a leader scans: 2 * rank + BW - 1, or 8 with fixed_radius_8 (DS:0x7EE2).
func scan_radius(lead: Dictionary, fixed_radius_8: bool = false) -> int:
	return (8 if fixed_radius_8 else int(lead["rank"]) * 2 + int(lead["bw"]) - 1) + eng.rules.radius_bonus(lead)


func closest_reachable(eid: int, target: Vector2i) -> Vector2i:
	## MOD 09:0x17F0: the reachable cell nearest to the target (squared distance, ties to the later cell).
	var reach: Array = eng.rules.reachable_cells(eid)
	reach.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return DogState.cell_idx(p.x, p.y) < DogState.cell_idx(q.x, q.y))
	var best := Vector2i(-1, -1)
	var best_d2: int = 0x7FFFFFFF
	for c_v in reach:
		var c: Vector2i = c_v
		var dx: int = target.x - c.x
		var dy: int = target.y - c.y
		var d2: int = dx * dx + dy * dy
		if d2 <= best_d2:
			best_d2 = d2
			best = c
	return best


## Member k (0..7) of a leader, or {} when the slot holds no living unit on the map.
func _member(lead: Dictionary, k: int) -> Dictionary:
	var uid: int = DogEntities.unit_id(int(lead["id"]), k)
	if not (lead.get("unit_ids", []) as Array).has(uid):
		return {}
	var u: Dictionary = state.get_entity(uid)
	if u.is_empty() or int(u.get("le", 0)) <= 0 or int(u.get("x", -1)) < 0:
		return {}
	return u


# -----------------------------------------------------------------------------
# Squad tactics (MOD 23:0x006C)
# -----------------------------------------------------------------------------

## Player side: every faction-0 leader on the map, in row-major order of its cell.
func run_player_tactics() -> void:
	for idx in range(DogState.GRID_SIZE):
		var oid: int = int(state.occ_grid[idx])
		if oid <= 0:
			continue
		var l: Dictionary = state.get_entity(oid)
		if l.is_empty() or str(l.get("kind", "")) != "lead" or int(l.get("le", 0)) <= 0:
			continue
		if int(l.get("faction", 2)) != 0:
			continue
		await squad_tactics(l, false)
		if eng.levels.ended():
			return


## For member slots 0..7 (leader tactic > 0, member not acted): a member on its formation cell
## (leader cell + offset k; the leader cell itself with to_leader, DS:0x7EE0) attacks the first
## hostile neighbour with tactic 2; otherwise it moves to the free reachable cell nearest to that
## cell (squared distance below 256, ties to the later cell in row-major order), and with tactic 2
## the move ends in an attack on an adjacent hostile (DS:0x7DF0).
func squad_tactics(lead: Dictionary, to_leader: bool) -> void:
	var tac: int = int(lead.get("tactic", 0))
	if tac <= 0 or int(lead.get("x", -1)) < 0:
		return
	for k in range(8):
		await eng.pause()
		if eng.levels.ended():
			return
		var u: Dictionary = _member(lead, k)
		if u.is_empty() or int(u.get("acted", 0)) != 0:
			continue
		var uid: int = int(u["id"])
		var target := Vector2i(int(lead["x"]), int(lead["y"]))
		if not to_leader:
			target += DogData.FORMATION_OFFSETS[k]
		if int(u["x"]) == target.x and int(u["y"]) == target.y:
			if tac == 2:
				eng.rules.auto_attack(uid)
			continue
		var reach: Array = eng.rules.reachable_cells(uid)
		reach.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return DogState.cell_idx(p.x, p.y) < DogState.cell_idx(q.x, q.y))
		var best := Vector2i(-1, -1)
		var best_d2: int = 256
		for c_v in reach:
			var c: Vector2i = c_v
			var d2: int = (target.x - c.x) * (target.x - c.x) + (target.y - c.y) * (target.y - c.y)
			if d2 <= best_d2:
				best_d2 = d2
				best = c
		if best.x < 0:
			continue
		var mv: Dictionary = eng.rules.move_unit(uid, best.x, best.y, true)
		if bool(mv.get("ok", false)) and tac == 2 and not bool(mv.get("berserk", false)):
			eng.rules.auto_attack(uid)


# -----------------------------------------------------------------------------
# Computer player (MOD 30:0x1724)
# -----------------------------------------------------------------------------

## The leader's first spell (MOD 24:0x1212): first spell id with an ST, as (id, ST), or (-1, 0).
func first_spell(lead: Dictionary) -> Vector2i:
	var mask: int = int(lead.get("spell_mask", 0))
	for sid in range(DogData.MAX_SPELLS):
		var st: int = DogData.spell_max_st(mask, sid)
		if st > 0:
			return Vector2i(sid, st)
	return Vector2i(-1, 0)


func _ai_positions() -> Array:
	var out: Array = state.ai_order.duplicate()
	if state.level_script != "original":
		for eid_v in state.active_enemy_slots:
			if not out.has(eid_v):
				out.append(eid_v)
	return out


func run_enemy_ai() -> void:
	state.enemy_phase += 1
	state.ai_hostile_seen = false
	for lid_v in _ai_positions():
		if eng.levels.ended():
			return
		var lid: int = int(lid_v)
		if not state.active_enemy_slots.has(lid):
			continue
		var lead: Dictionary = state.get_entity(lid)
		if lead.is_empty() or int(lead.get("le", 0)) <= 0 or int(lead.get("x", -1)) < 0:
			continue
		if int(lead.get("faction", 0)) >= 2:
			state.ai_hostile_seen = true
		if marches_first(lead):
			_first_march(lead)
		await run_leader(lead)


## MOD 30:0x1805: in level 4 Nyana first marches toward her target. In own missions any leader can.
func marches_first(lead: Dictionary) -> bool:
	if state.level_script == "original":
		return state.campaign_level() == 4 and str(lead.get("hero_key", "")) == "Nyana"
	return bool(lead.get("march_first", false))


func _first_march(lead: Dictionary) -> void:
	if int(lead.get("acted", 0)) != 0 or _holds(lead):
		return
	_fallback_cell = Vector2i(int(lead["x"]), int(lead["y"]))
	_march(lead)
	lead["acted"] = 1


func _holds(lead: Dictionary) -> bool:
	return int(state.ai_targets.get(int(lead["id"]), -1)) == int(lead["id"])


## March (MOD 23:0x04EC) toward the target figure or the waypoint: the free reachable cell nearest to it
## (ties to the later cell). A target that is not on the map leaves the goal of the last figure search:
## the leader's own cell, so the leader stays, or _fallback_cell after a needless Heilen check. The
## waypoint marker counts as a goal, but the move onto it is refused (MOD 23:0x0709, MOD 22:0x0D70). In own
## missions a leader passes over closed cells and takes the next best one, unless the mission wants that stop
## ("closed_cells_stop").
func _march(lead: Dictionary) -> void:
	var tid: int = int(state.ai_targets.get(int(lead["id"]), DogArmies.TARGET_WAYPOINT))
	var own := Vector2i(int(lead["x"]), int(lead["y"]))
	var goal: Vector2i = state.waypoint if tid == DogArmies.TARGET_WAYPOINT else _fallback_cell
	var t: Dictionary = state.get_entity(tid)
	if not t.is_empty() and int(t["x"]) >= 0:
		goal = Vector2i(int(t["x"]), int(t["y"]))
	if goal == own:
		return
	var stops: bool = state.level_script == "original" or bool(data.levels_by_id[state.level].get("closed_cells_stop", false))
	var best: int = -1
	var best_d2: int = 0x7FFFFFFF
	var cells: Array = eng.rules.walkable_cells(int(lead["id"])).keys()
	cells.sort()
	for idx in cells:
		var xy: Vector2i = DogState.idx_to_xy(idx)
		var occ: int = int(state.occ_grid[idx])
		if not state.in_bounds(xy.x, xy.y) or (occ != 0 and not (stops and occ == DogState.MARKER_ID)):
			continue
		var d2: int = (goal - xy).length_squared()
		if d2 <= best_d2:
			best_d2 = d2
			best = idx
	if best >= 0 and int(state.occ_grid[best]) != DogState.MARKER_ID:
		var step: Vector2i = DogState.idx_to_xy(best)
		eng.rules.move_unit(int(lead["id"]), step.x, step.y, true)


func _squad_rest(lead: Dictionary, min_count: int) -> void:
	var living: int = 0
	var sum_le: int = 0
	for k in range(8):
		var u: Dictionary = _member(lead, k)
		if not u.is_empty():
			living += 1
			sum_le += int(u["le"])
	if living >= min_count and int(sum_le / living) <= 4:
		eng.rules.rest_all_units(int(lead["id"]))


func _leader_rest(lead: Dictionary, limit: int) -> void:
	if int(lead.get("acted", 0)) != 0 or int(lead["le"]) > 6:
		return
	var roll: int = state.rand_int(1000)
	var ok: bool = (roll & 1) == 1 if limit < 0 else roll <= limit
	if ok:
		eng.rules.rest_leader(int(lead["id"]))


## bb_or_ai holds the mode 0..4 of a leader of the computer player, unless an own mission gave him one
## ("ai_mode"; bb_or_ai then stays the command radius he has on the player's side); a higher mode does nothing.
## A hero without one has mode 1 there.
func mode_of(lead: Dictionary) -> int:
	var own_hero: bool = state.level_script != "original" and lead.has("hero_key")
	return int(lead.get("ai_mode", 1 if own_hero else lead["bb_or_ai"]))


## So far away a leader aims his spell at somebody.
func spell_radius(lead: Dictionary) -> int:
	return scan_radius(lead, mode_of(lead) == 3)


## One leader of the computer player.
func run_leader(lead: Dictionary) -> void:
	_fallback_cell = Vector2i(int(lead["x"]), int(lead["y"]))
	var mode: int = mode_of(lead)
	var scan: Dictionary
	match mode:
		0:
			scan = get_enemies_in_range(lead)
			if int(lead.get("mp", 0)) > 0:
				ai_cast_spell(lead, scan)
				scan = get_enemies_in_range(lead)
			_leader_rest(lead, -1)
			if not scan["all"].is_empty():
				await _ai_combat_phase(lead, scan["all"], 0)
				await squad_tactics(lead, false)
			elif int(lead.get("acted", 0)) == 0 and not _holds(lead):
				_march(lead)
				await squad_tactics(lead, true)
		1:
			scan = get_enemies_in_range(lead)
			if int(lead.get("mp", 0)) > 0:
				ai_cast_spell(lead, scan)
				scan = get_enemies_in_range(lead)
			_squad_rest(lead, 4)
			_leader_rest(lead, 750)
			if not scan["all"].is_empty():
				await _ai_combat_phase(lead, scan["all"], 1)
				if int(lead.get("le", 0)) > 0:
					await squad_tactics(lead, true)
			elif int(lead.get("acted", 0)) == 0 and not _holds(lead):
				_march(lead)
				if int(lead.get("le", 0)) > 0:
					await squad_tactics(lead, false)
		3:
			scan = get_enemies_in_range(lead, true)
			_squad_rest(lead, 2)
			_leader_rest(lead, 750)
			if int(lead.get("mp", 0)) > 0:
				ai_cast_spell(lead, scan)
				scan = get_enemies_in_range(lead)
			if not scan["all"].is_empty():
				await _ai_combat_phase(lead, scan["all"], 3)
		2, 4:
			scan = get_enemies_in_range(lead)
			_squad_rest(lead, 2)
			_leader_rest(lead, 870)
			if int(lead.get("mp", 0)) > 0:
				ai_cast_spell(lead, scan)
				scan = get_enemies_in_range(lead)
			if not scan["all"].is_empty():
				await _ai_score_attack(lead, scan["all"], mode)
				await squad_tactics(lead, true)
			elif int(lead.get("acted", 0)) == 0 and not _holds(lead):
				_march(lead)
				await squad_tactics(lead, mode == 4)


## MOD 24:0x12E8: only the leader's first spell, at its highest strength and without a check of the MP.
## Heilen is cast on the leader's own cell when the average LE of the leader and his units is <= 4 or
## his own <= 3; any other spell on the cell of the first hostile leader in the scan. Without a cast the
## leader has not acted.
func ai_cast_spell(lead: Dictionary, scan: Dictionary) -> void:
	if int(lead.get("acted", 0)) != 0:
		return
	var fs: Vector2i = first_spell(lead)
	if fs.x < 0:
		return
	var at: Dictionary = lead
	if fs.x == HEILEN:
		var cnt: int = 1
		var sum_le: int = int(lead["le"])
		var last: Dictionary = lead
		for k in range(8):
			var u: Dictionary = _member(lead, k)
			if not u.is_empty():
				cnt += 1
				sum_le += int(u["le"])
				last = u
		if int(sum_le / cnt) > 4 and int(lead["le"]) > 3:
			_fallback_cell = Vector2i(int(last["x"]), int(last["y"]))
			return
	elif scan["leaders"].is_empty():
		return
	else:
		at = scan["leaders"][0]
	eng.rules.cast(int(lead["id"]), fs.x, fs.y, int(at["x"]), int(at["y"]))


## Attack helper of modes 0, 1 and 3 (MOD 30:0x0B02). Members 0..7, then the leader, each not
## acted and alive (mode 1: LE >= 5). For every scanned hostile the cell to strike from is chosen
## among its west, east, north and south neighbours that the actor can reach or stands on: mode 0
## the first free one, mode 1 the one with the highest terrain value, mode 3 the last one with
## terrain value >= 2. The hostile with the lowest LE that has such a cell is attacked from it, then
## the scan is repeated with the normal radius. Without one, mode 3 waits; modes 0 and 1 move
## toward the scanned hostile with the lowest LE, and the helper stops when no cell is reachable.
func _ai_combat_phase(lead: Dictionary, enemies: Array, mode: int) -> void:
	for k in range(9):
		await eng.pause()
		if eng.levels.ended():
			return
		var actor: Dictionary = lead if k == 8 else _member(lead, k)
		if actor.is_empty() or int(actor.get("le", 0)) <= 0 or int(actor.get("x", -1)) < 0:
			continue
		if int(actor.get("acted", 0)) != 0:
			continue
		if mode == 1 and int(actor["le"]) < 5:
			continue
		var aid: int = int(actor["id"])
		var reach_set := {}
		for r_v in eng.rules.reachable_cells(aid):
			var r: Vector2i = r_v
			reach_set[DogState.cell_idx(r.x, r.y)] = true
		var own_idx: int = DogState.cell_idx(int(actor["x"]), int(actor["y"]))
		reach_set[own_idx] = true
		var best_id: int = -1
		var best_from := Vector2i(-1, -1)
		var best_le: int = 10
		for e_v in enemies:
			var e: Dictionary = e_v
			if int(e.get("le", 0)) <= 0 or int(e.get("x", -1)) < 0:
				continue
			var from := Vector2i(-1, -1)
			var from_val: int = -0x7FFF
			for d_v in DogData.CARDINAL_DIRS:
				var d: Vector2i = d_v
				var nx: int = int(e["x"]) + d.x
				var ny: int = int(e["y"]) + d.y
				var nidx: int = DogState.cell_idx(nx, ny)
				if not state.in_bounds(nx, ny) or not reach_set.has(nidx):
					continue
				var occ: int = state.get_occ(nx, ny)
				if occ != 0 and occ != aid:
					continue
				var tv: int = eng.rules.terrain_mod(actor, nx, ny)
				if mode == 0:
					from = Vector2i(nx, ny)
					break
				elif mode == 3:
					if tv >= 2:
						from = Vector2i(nx, ny)
				elif tv > from_val:
					from_val = tv
					from = Vector2i(nx, ny)
			if from.x < 0:
				continue
			if int(e["le"]) < best_le:
				best_le = int(e["le"])
				best_id = int(e["id"])
				best_from = from
		if best_id > 0:
			if best_from.x != int(actor["x"]) or best_from.y != int(actor["y"]):
				eng.rules.move_unit(aid, best_from.x, best_from.y, true)
			if int(state.get_entity(aid).get("le", 0)) > 0 and int(state.get_entity(best_id).get("le", 0)) > 0:
				eng.rules.attack(aid, best_id, true)
			if eng.levels.ended():
				return
			if int(lead.get("le", 0)) <= 0 or int(lead.get("x", -1)) < 0:
				return
			enemies = get_enemies_in_range(lead)["all"]
			continue
		if mode == 3:
			actor["acted"] = 1
			continue
		var chase: Dictionary = {}
		var chase_le: int = 10
		for e_v in enemies:
			var e2: Dictionary = e_v
			if int(e2.get("le", 0)) > 0 and int(e2["le"]) < chase_le:
				chase_le = int(e2["le"])
				chase = e2
		if chase.is_empty():
			actor["acted"] = 1
			continue
		var step: Vector2i = closest_reachable(aid, Vector2i(int(chase["x"]), int(chase["y"])))
		if step.x < 0:
			return
		eng.rules.move_unit(aid, step.x, step.y, true)
		actor["acted"] = 1


## Attack helper of modes 2 and 4 (MOD 30:0x0000): members first, then the leader; the hostile with
## the lowest score 4 * (defender terrain - attacker terrain) + actor LE is attacked; mode 4 skips
## scores >= 11 and does not chase, mode 2 otherwise moves toward the hostile on the lowest terrain value.
func _ai_score_attack(lead: Dictionary, enemies: Array, mode: int) -> void:
	var actors: Array = []
	for k in range(8):
		var u: Dictionary = _member(lead, k)
		if not u.is_empty():
			actors.append(int(u["id"]))
	actors.append(int(lead["id"]))
	for aid_v in actors:
		await eng.pause()
		if eng.levels.ended():
			return
		var aid: int = int(aid_v)
		var actor: Dictionary = state.get_entity(aid)
		if actor.is_empty() or int(actor.get("le", 0)) <= 0 or int(actor.get("acted", 0)) != 0 or int(actor.get("x", -1)) < 0:
			continue
		if int(actor["le"]) < 5:
			continue
		var reach_set := {}
		for r_v in eng.rules.reachable_cells(aid):
			var r: Vector2i = r_v
			reach_set[DogState.cell_idx(r.x, r.y)] = true
		reach_set[DogState.cell_idx(int(actor["x"]), int(actor["y"]))] = true
		var best_id: int = -1
		var best_from := Vector2i(-1, -1)
		var best_score: int = 999999
		for e_v in enemies:
			var e: Dictionary = e_v
			if int(e.get("le", 0)) <= 0 or int(e.get("x", -1)) < 0:
				continue
			var ex: int = int(e["x"])
			var ey: int = int(e["y"])
			var from := Vector2i(-1, -1)
			var atk_b: int = -999
			for d_v in DogData.CARDINAL_DIRS:
				var d: Vector2i = d_v
				var nx: int = ex + d.x
				var ny: int = ey + d.y
				if not state.in_bounds(nx, ny) or not reach_set.has(DogState.cell_idx(nx, ny)):
					continue
				var occ: int = state.get_occ(nx, ny)
				if occ != 0 and occ != aid:
					continue
				var tb: int = eng.rules.terrain_mod(actor, nx, ny)
				if tb > atk_b:
					atk_b = tb
					from = Vector2i(nx, ny)
			if from.x < 0:
				continue
			var score: int = 4 * (eng.rules.terrain_mod(e, ex, ey) - atk_b) + int(actor["le"])
			if mode == 4 and score >= 11:
				continue
			if score < best_score:
				best_score = score
				best_id = int(e["id"])
				best_from = from
		if best_id > 0:
			if best_from.x != int(actor["x"]) or best_from.y != int(actor["y"]):
				eng.rules.move_unit(aid, best_from.x, best_from.y, true)
			if int(state.get_entity(aid).get("le", 0)) > 0 and int(state.get_entity(best_id).get("le", 0)) > 0:
				eng.rules.attack(aid, best_id, true)
			if int(lead.get("le", 0)) <= 0 or int(lead.get("x", -1)) < 0:
				return
			enemies = get_enemies_in_range(lead)["all"]
		elif mode == 2 and not enemies.is_empty():
			# The hostile on the worst ground for it (MOD 30:0x0611); its LE does not count.
			var chase_e: Dictionary = enemies[0]
			for e_v in enemies:
				if _ground(e_v) < _ground(chase_e):
					chase_e = e_v
			var step: Vector2i = closest_reachable(aid, Vector2i(int(chase_e["x"]), int(chase_e["y"])))
			if step.x < 0:
				# A boxed-in figure ends the attack of the whole squad (MOD 30:0x07EF).
				return
			eng.rules.move_unit(aid, step.x, step.y, true)
			actor["acted"] = 1
		else:
			actor["acted"] = 1


## Terrain value of a figure on its own cell.
func _ground(ent: Dictionary) -> int:
	return eng.rules.terrain_mod(ent, int(ent["x"]), int(ent["y"]))
