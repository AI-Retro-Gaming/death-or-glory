## What the player sees and may do, as data: for the HTTP agent API (AgentAPI.gd) and the 3D view (ViewLink.gd).
## Nothing here changes the game.
extends "res://src/app/AppPart.gd"

const AgentBridge := preload("res://src/app/AgentBridge.gd")

## What a spell aims at (spells.json "target_mode").
const TARGET_NAMES := {0: "self", 2: "leader", 3: "figure"}


## What the player sees: the mission, its figures (none under the fog), what is on screen.
func observe(include_ascii: bool = false) -> Dictionary:
	var st: DogState = eng.state
	var player_units: Array = []
	var enemy_units: Array = []
	for k in st.entities:
		var e: Dictionary = st.entities[k]
		if int(e.get("le", 0)) <= 0 or int(e.get("x", -1)) < 0 or st.is_fogged(int(e["x"]), int(e["y"])):
			continue
		var summary := figure(e)
		if int(st.get_owner_leader(e).get("faction", 2)) < 2:
			player_units.append(summary)
		else:
			enemy_units.append(summary)

	var status := "playing"
	if st.campaign_won:
		status = "campaign_won"
	elif st.level_won:
		status = "level_won"
	elif st.game_over:
		status = "game_over"
	elif session.flow_state == Session.FLOW_TITLE:
		status = "title"
	elif session.flow_state != Session.FLOW_PLAY:
		status = "between_missions"

	var out := {
		"ok": true,
		"status": status,
		"level": st.level,
		"width": st.map_w,
		"height": st.map_h,
		"round": st.round_num,
		"last_round": eng.levels.last_round(),
		"enemy_phase": st.enemy_phase,
		"gold": st.gold,
		"win_reason": st.win_reason,
		"lose_reason": st.lose_reason,
		"must_survive": st.must_survive,
		"attack_pending": st.post_move_attack_eid,
		"fog": st.fog_enabled,
		"player_units": player_units,
		"enemy_units": enemy_units,
		"recent_events": st.event_log.slice(max(0, st.event_log.size() - 10)),
		"last_event_seq": main.bridge.last_seq,
		"campaigns": session.campaigns.list().map(func(c: RefCounted) -> String: return c.id),
		"app": main.bridge.status(),
	}
	if include_ascii:
		out["ascii_map"] = _render_ascii()
	return out


## One figure with the values its player reads: a leader with his squad, a unit with its leader.
func figure(e: Dictionary) -> Dictionary:
	var st := eng.state
	var faction := int(st.get_owner_leader(e).get("faction", 2))
	var summary := {
		"id": int(e["id"]),
		"kind": str(e["kind"]),
		"name": str(e["name"]),
		"side": AgentBridge.side_of(faction),
		"x": int(e["x"]),
		"y": int(e["y"]),
		"le": int(e["le"]),
		"max_le": int(e.get("max_le", 9)),
		"acted": int(e["acted"]),
		"move_class": eng.data.move_class_for_type(eng.rules.get_entity_move_type(e)),
	}
	if str(e["kind"]) == "lead":
		var slots: Array = (e.get("equip_slots", [0, 0, 0]) as Array).map(func(v: Variant) -> int: return int(v))
		var sq: Dictionary = e.get("squad", {})
		summary.merge({
			"title": str(e.get("title", "")),
			"ap": int(e["ap"]), "vp": int(e["vp"]), "bw": int(e["bw"]),
			"mp": int(e["mp"]), "max_mp": int(e.get("max_mp", 0)), "mv": int(e["mv"]),
			"rank": int(e["rank"]), "tactic": int(e.get("tactic", 0)),
			"xp": int(e.get("xp", 0)), "xp_threshold": int(e.get("xp_threshold", 0)),
			"command_radius": eng.command_radius(e),
			"equip_slots": slots,
			"equipment": slots.map(func(v: int) -> String: return eng.data.equipment_name(v, faction)),
			"squad": {"name": str(sq.get("name", "")), "ap": int(sq.get("ap", 0)), "vp": int(sq.get("vp", 0)),
				"bw": int(sq.get("bw", 0)), "move_class": eng.data.move_class_for_type(int(sq.get("move_type", 0))),
				"units": (e.get("unit_ids", []) as Array).filter(func(uid: Variant) -> bool:
					var u := st.get_entity(int(uid))
					return int(u.get("le", 0)) > 0 and int(u.get("x", -1)) >= 0).size()},
		})
		if faction >= 2:
			summary["ai_mode"] = int(e.get("ai_mode", e.get("bb_or_ai", 1)))
	else:
		summary["owner_id"] = int(e["owner_id"])
	return summary


## The map as the player sees it, and the terrain of each tile on it.
func map_info() -> Dictionary:
	var st: DogState = eng.state
	var rows: Array = []
	var fogged: Array = []
	var terrain := {}
	for y in range(st.map_h):
		var row: Array = []
		var frow: Array = []
		for x in range(st.map_w):
			var tile := st.view_tile(x, y)
			row.append(tile)
			frow.append(1 if st.is_fogged(x, y) else 0)
			if not terrain.has(str(tile)):
				terrain[str(tile)] = _terrain(tile)
		rows.append(row)
		fogged.append(frow)
	var out := {"ok": true, "level": st.level, "width": st.map_w, "height": st.map_h, "tiles": rows, "terrain": terrain,
		"note": "tiles[y][x]. terrain[tile][move_class]: cost = step cost in 1/256 of a movement point, 3000 or more = no step; bonus = added to the fight values of a figure there"}
	if st.fog_enabled:
		out["fogged"] = fogged
	return out


func _terrain(tile: int) -> Dictionary:
	var te: Dictionary = eng.data.tile_entry(eng.state.level, tile)
	var out := {}
	for cls in ["foot", "mounted", "hover", "flier", "aquatic"]:
		var mc: Dictionary = te.get(cls, {})
		out[cls] = {"cost": int(mc.get("cost", 3000)), "bonus": int(mc.get("bonus", 0))}
	return out


func legal_actions(unit_id: int) -> Dictionary:
	var err: String = main.bridge.own_figure_error(unit_id, "unit_id", false)
	if not err.is_empty():
		return {"ok": false, "error": err}
	var st := eng.state
	var ent: Dictionary = st.get_entity(unit_id)
	var reach_xy: Array = []
	if int(ent["acted"]) == 0:
		for c_v in eng.reachable_cells(unit_id):
			var c: Vector2i = c_v
			reach_xy.append([c.x, c.y])

	var atk_list: Array = []
	if int(ent["acted"]) == 0 or st.post_move_attack_eid == unit_id:
		for tid_v in eng.attackable_targets(unit_id):
			var t: Dictionary = st.get_entity(int(tid_v))
			if st.is_fogged(int(t["x"]), int(t["y"])):
				continue
			atk_list.append({"id": int(t["id"]), "name": str(t["name"]), "x": int(t["x"]), "y": int(t["y"]), "le": int(t["le"])})

	var castable: Array = []
	if str(ent["kind"]) == "lead" and int(ent["acted"]) == 0:
		for sid in range(eng.data.spells.size()):
			var mst: int = eng.leader_spell_max_st(ent, sid)
			if mst <= 0:
				continue
			var sp: Dictionary = eng.data.get_spell(sid)
			var costs: Array = (sp.get("mp_cost", [99, 99, 99]) as Array).map(func(v: Variant) -> int: return int(v))
			if int(ent["mp"]) < int(costs[0]):
				continue
			var mode := int(sp.get("target_mode", 1))
			var spell := {"spell_id": sid, "name": str(sp["name"]), "max_st": mst, "mp_cost": costs,
				"target": TARGET_NAMES.get(mode, "cell"),
				"area_radius": (sp.get("levels", []) as Array).map(func(l: Variant) -> Variant: return int(l["radius"]) if l is Dictionary else null)}
			if mode != eng.rules.TARGET_SELF:
				var cells: Array = []
				for cell in cells_xy(eng.command_cells(ent)):
					if eng.rules.spell_target_error(ent, sid, cell[0], cell[1]).is_empty():
						cells.append(cell)
				spell["target_cells"] = cells
			castable.append(spell)

	var can_rest: bool = str(ent["kind"]) == "lead" and int(ent["acted"]) == 0
	return {
		"ok": true,
		"unit_id": unit_id,
		"acted": int(ent["acted"]),
		"attack_pending": st.post_move_attack_eid == unit_id,
		"reachable_cells": reach_xy,
		"attackable_targets": atk_list,
		"castable_spells": castable,
		"can_rest": can_rest,
		"can_rest_all": can_rest,
		"can_promote": int(eng.pending_promotion().get("leader_id", -1)) == unit_id,
	}


## Cells of the grid (DogState.cell_idx) as [x, y].
static func cells_xy(cells: Array) -> Array:
	return cells.map(func(idx: int) -> Array:
		var cell := DogState.idx_to_xy(idx)
		return [cell.x, cell.y])


func _render_ascii() -> Array:
	var st: DogState = eng.state
	var rows: Array = []
	for y in range(st.map_h):
		var line := ""
		for x in range(st.map_w):
			if st.is_fogged(x, y):
				line += "~"
				continue
			var oid: int = st.figure_at(x, y)
			if oid > 0:
				var e: Dictionary = st.get_entity(oid)
				var lead := str(e["kind"]) == "lead"
				match AgentBridge.side_of(int(st.get_owner_leader(e).get("faction", 2))):
					"own":
						line += "H" if lead else "p"
					"ally":
						line += "A" if lead else "a"
					_:
						line += "E" if lead else "e"
			else:
				var cost: int = eng.data.tile_move_cost(st.level, st.view_tile(x, y), 0)
				line += "#" if cost >= 3000 else "."
		rows.append(line)
	return rows
