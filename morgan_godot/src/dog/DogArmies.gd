## Armies on the map: leader and unit placement (MOD 15:0x027A, MOD 17, MOD 20:0x079C), enemy slots,
## the computer-player list and its targets.
## Part of DogEngine: reads and changes eng.state through the engine.
extends RefCounted

const DogEntities := preload("res://src/dog/DogEntities.gd")

## Leader placement offsets of MOD 15:0x027A when DS:0x75C8 is set (compact 3x3 block).
const COMPACT_OFFSETS := [
	Vector2i(-1, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1),
	Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0),
]

## Entries of DogState.ai_targets that name no figure.
const TARGET_WAYPOINT := -1
const TARGET_HOLD := -2

## How far from their leader the figures of an own mission with "make_room" look for a cell, in steps.
const ROOM_STEPS := 8

## Cells of the leaders of a mission that begins (Vector2i -> true): with "make_room" no unit takes one.
var kept_cells: Dictionary = {}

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
# Leader records
# -----------------------------------------------------------------------------

## Leader record of a hero from its START.DAT record, with its hero key. Not yet in the state.
func new_hero(hname: String) -> Dictionary:
	var start_leads: Array = data.start_armies.get("leaders", [])
	var hslot: int = int(DogEntities.HERO_SLOTS.get(hname, 0))
	var lead: Dictionary = DogEntities.new_leader_from_dat(start_leads[hslot], hero_id(hname), 0)
	lead["hero_key"] = hname  # stable hero identity; "name" is display text from START.DAT
	return lead


## The leader record of a hero in the state; one who was not there joins, as he was when he last took part. In
## own missions he joins like the heroes of a mission's list: refreshed, unless he is a guest.
func hero_in_state(hname: String, guest: bool = false) -> Dictionary:
	if not state.hero_ids_by_name.has(hname):
		var lead: Dictionary = state.benched_heroes.get(hname, {})
		if lead.is_empty():
			lead = new_hero(hname)
		elif state.level_script != "original" and int(lead["le"]) > 0:
			refresh_hero(lead, guest)
		state.benched_heroes.erase(hname)
		state.entities[int(lead["id"])] = lead
		state.hero_ids_by_name[hname] = int(lead["id"])
	return state.get_entity(int(state.hero_ids_by_name[hname]))


## A hero who took part before begins a mission: rested (LE 9, full MP) unless he is a guest, and without what
## an earlier mission did to him.
func refresh_hero(lead: Dictionary, guest: bool) -> void:
	if not guest:
		lead["le"] = 9
		lead["mp"] = int(lead["max_mp"])
	lead["acted"] = 0
	lead["flags"] = 0
	lead.erase("ai_mode")
	lead.erase("march_first")
	if lead.has("own_tactic"):
		lead["tactic"] = int(lead["own_tactic"])
		lead.erase("own_tactic")


## Side of a hero in an own mission; the list of the party's heroes holds those of the player.
func set_hero_side(lead: Dictionary, side: int, guest: bool = false) -> void:
	var hid: int = int(lead["id"])
	lead["faction"] = side
	if side != 0 or guest:
		state.own_list.erase(hid)
	elif not state.own_list.has(hid):
		state.own_list.append(hid)


## A hero who starts as an ally or enemy of the player is moved by the computer, unless he is to stand still.
func hand_to_computer(spec: Dictionary) -> void:
	var lead: Dictionary = state.get_entity(int(state.hero_ids_by_name.get(str(spec["hero"]), -1)))
	if lead.is_empty() or int(lead["faction"]) == 0 or int(lead["le"]) <= 0:
		return
	state.ai_targets[int(lead["id"])] = resolve_target(str(spec.get("ai_target", "raven")), int(lead["id"]))
	set_behaviour(lead, spec)
	note_enemy(lead)
	if bool(spec.get("active", true)):
		activate(int(lead["id"]))


## An enemy leader stands on the map: from now on "all enemy leaders defeated" can be met (own missions).
func note_enemy(lead: Dictionary) -> void:
	if int(lead["faction"]) >= 2 and int(lead["x"]) >= 0:
		state.enemies_seen = true


## Portrait (file in assets/dos/portraits) of the leader with this id, who need not take part in the level:
## DOG.EXE takes it from the leader's record (LEAD +0xA6). "" without such a leader.
func portrait(eid: int) -> String:
	var lead: Dictionary = state.get_entity(eid)
	if lead.is_empty():
		var hero: Variant = DogEntities.HERO_IDS.find_key(eid)
		if hero == null:
			return ""
		lead = data.start_armies["leaders"][int(DogEntities.HERO_SLOTS[hero])]
	return str(lead.get("portrait", ""))


## Gives the leaders of an older save what their records hold today and the save does not: the blows
## of the mission 2 leaders, the berserker.
func complete_old_leaders() -> void:
	if state.level_script != "original":
		return
	for lead in state.entities.values() + state.benched_heroes.values():
		if str(lead["kind"]) != "lead" or lead.has("berserk"):
			continue
		if lead.has("hero_key") and int(lead["portrait_id"]) == 0x79:
			lead["berserk"] = true
		if state.campaign_level() == 2 and lead.has("enemy_slot"):
			var rec: Dictionary = data.enemy_armies["2"]["leaders"][int(lead["enemy_slot"])]
			for key in DogEntities.OPTIONAL_KEYS:
				if rec.has(key):
					lead[key] = rec[key]


## Gives the leaders of a save without portraits those of their records.
func add_portraits() -> void:
	var records: Array = data.enemy_armies.get(str(state.campaign_level()), {}).get("leaders", []).duplicate()
	if state.campaign_level() == 16 and state.stage2 > 0:
		records = data.enl16_waves.get(str(mini(state.stage2, 8)), {}).get("leaders", []) + records
	records += data.start_armies["leaders"] + DogLevels.L15_MONK_FORMS
	for lead in state.entities.values() + state.benched_heroes.values():
		if str(lead["kind"]) == "lead" and not lead.has("portrait"):
			var same: Array = records.filter(func(rec: Dictionary) -> bool:
				return int(rec["portrait_id"]) == int(lead["portrait_id"]) and str(rec["name"]) == str(lead["name"]))
			if same.is_empty():
				same = records.filter(func(rec: Dictionary) -> bool: return str(rec["name"]) == str(lead["name"]))
			lead["portrait"] = str(same[0]["portrait"]) if not same.is_empty() else "rav"


static func hero_id(hname: String) -> int:
	return int(DogEntities.HERO_IDS.get(hname, DogEntities.RAVEN_ID + int(DogEntities.HERO_SLOTS.get(hname, 0))))


## Puts a leader record from EN_L*.DAT (or an ENL16 wave, or an army of an own mission) into enemy slot `slot`
## (off the map). "strength_of" of an own record ties his values to the AP of a hero: {"hero": key, and what is
## added to it for "ap", "vp", "squad_ap", "squad_vp"}.
func set_enemy_leader(slot: int, rec: Dictionary) -> Dictionary:
	var eid: int = DogEntities.ENEMY_SLOT_IDS[slot]
	var el: Dictionary = DogEntities.new_leader_from_dat(rec, eid, 2)
	el["enemy_slot"] = slot
	# Without a number of his own his equipment adds what its pieces are worth.
	var worn: Vector2i = data.equipment_bonus(el["equip_slots"])
	if not rec.has("equip_ap_bonus"):
		el["equip_ap_bonus"] = worn.x
	if not rec.has("equip_vp_bonus"):
		el["equip_vp_bonus"] = worn.y
	var like: Dictionary = rec.get("strength_of", {})
	var hero: Dictionary = state.get_entity(int(state.hero_ids_by_name.get(str(like.get("hero", "")), -1)))
	if not hero.is_empty():
		for key in ["ap", "vp"]:
			if like.has(key):
				el[key] = int(hero["ap"]) + int(like[key])
			if like.has("squad_" + key):
				el["squad"][key] = int(hero["ap"]) + int(like["squad_" + key])
	state.entities[eid] = el
	state.enemy_ids_by_slot[slot] = eid
	return el


# -----------------------------------------------------------------------------
# Placement (MOD 15:0x027A, MOD 17, MOD 20:0x079C)
# -----------------------------------------------------------------------------

## Stores a fresh unit of the leader's squad in the state.
func _add_unit_record(lead: Dictionary, uid: int) -> Dictionary:
	var u: Dictionary = DogEntities.new_unit(lead, uid)
	state.entities[uid] = u
	return u


## Adds n fresh units (LE 9) in the leader's free member slots, off the map.
func add_units(lead: Dictionary, n: int) -> void:
	for _i in range(n):
		var uid: int = DogEntities.free_unit_id(lead)
		_add_unit_record(lead, uid)
		lead["unit_ids"].append(uid)


## Takes the leader and every figure of its id range off the grid and drops its unit records, so a
## new placement neither leaves stale grid entries nor revives old units.
func clear_figures(lead: Dictionary) -> void:
	var lid: int = int(lead["id"])
	state.remove_entity_from_grid(lid)
	for k in range(8):
		var uid: int = DogEntities.unit_id(lid, k)
		var u: Dictionary = state.get_entity(uid)
		if not u.is_empty() and int(u.get("owner_id", -1)) == lid:
			state.remove_entity_from_grid(uid)
			state.entities.erase(uid)
	lead["unit_ids"] = []


## Puts a figure on a cell. DOG.EXE writes the grid without checks; a cell held by another living
## figure is left to it here, so no figure is lost from the grid.
func _put(ent: Dictionary, x: int, y: int) -> bool:
	if not state.in_bounds(x, y):
		return false
	var occ: int = state.get_occ(x, y)
	if occ != 0 and occ != int(ent["id"]):
		var other: Dictionary = state.get_entity(occ)
		if not other.is_empty() and int(other.get("le", 0)) > 0:
			state.log_event("Cell (%d,%d) taken, %s not placed" % [x, y, str(ent.get("name", ""))])
			return false
	state.place_entity(ent, x, y)
	return true


## Own missions with "make_room": a figure whose cell is taken, closed to it or cut off from its leader goes to the
## nearest one that is not. Everywhere else it is left out, as in the original.
func _makes_room() -> bool:
	return bool(data.levels_by_id.get(state.level, {}).get("make_room", false))


## The free cells the figure can walk to from `start`, nearest to `wish` first; at most one.
func _room(ent: Dictionary, start: Vector2i, wish: Vector2i, leads: bool) -> Vector2i:
	var move_type := eng.rules.get_entity_move_type(ent)
	var steps := {start: 0}
	var todo: Array[Vector2i] = [start]
	var best := Vector2i(-1, -1)
	var i := 0
	while i < todo.size():
		var c := todo[i]
		i += 1
		var occ: int = state.get_occ(c.x, c.y)
		var open: bool = data.tile_move_cost(state.level, state.get_tile(c.x, c.y), move_type) < 3000
		if open and (occ == 0 or occ == int(ent["id"])) and (leads or not kept_cells.has(c)) \
				and (best.x < 0 or (c - wish).length_squared() < (best - wish).length_squared()):
			best = c
		if int(steps[c]) >= ROOM_STEPS or not open and c != start:
			continue
		for d: Vector2i in DogData.CARDINAL_DIRS:
			var n := c + d
			if state.in_bounds(n.x, n.y) and not steps.has(n):
				steps[n] = int(steps[c]) + 1
				todo.append(n)
	return best


## A unit on its cell; with "make_room" on the nearest free one.
func _put_unit(u: Dictionary, lead: Dictionary, x: int, y: int) -> bool:
	if not _makes_room():
		return _put(u, x, y)
	var c := _room(u, Vector2i(int(lead["x"]), int(lead["y"])), Vector2i(x, y), false)
	return c.x >= 0 and _put(u, c.x, c.y)


## The leader on his cell, or the nearest free one; false when there is none.
func put_leader(lead: Dictionary, x: int, y: int) -> bool:
	if _makes_room():
		var own := _room(lead, Vector2i(x, y), Vector2i(x, y), true)
		return own.x >= 0 and _put(lead, own.x, own.y)
	if _put(lead, x, y):
		return true
	var alt: Array = free_cells_near(x, y, 1, int(lead.get("move_type", 0)))
	if alt.is_empty():
		return false
	var c: Vector2i = alt[0]
	state.place_entity(lead, c.x, c.y)
	return true


## MOD 15:0x027A: the leader on its cell, member k on cell + offset k for every filled member slot.
func place_squad(lead: Dictionary, x: int, y: int, count: int, compact: bool = false) -> void:
	clear_figures(lead)
	if not put_leader(lead, x, y):
		return
	var lx: int = int(lead["x"])
	var ly: int = int(lead["y"])
	var offs: Array = COMPACT_OFFSETS if compact else DogData.FORMATION_OFFSETS
	var placed: Array = []
	for k in range(clampi(count, 0, 8)):
		var off: Vector2i = offs[k]
		var uid: int = DogEntities.unit_id(int(lead["id"]), k)
		var u: Dictionary = _add_unit_record(lead, uid)
		if _put_unit(u, lead, lx + off.x, ly + off.y):
			placed.append(uid)
		else:
			state.entities.erase(uid)
	lead["unit_ids"] = placed


## Leader and units on given cells (grid writes of MOD 17).
func place_explicit(lead: Dictionary, x: int, y: int, cells: Array) -> void:
	clear_figures(lead)
	if not put_leader(lead, x, y):
		return
	var placed: Array = []
	for k in range(min(cells.size(), 8)):
		var c: Variant = cells[k]
		var cx: int = int(c[0]) if c is Array else int(c.x)
		var cy: int = int(c[1]) if c is Array else int(c.y)
		var uid: int = DogEntities.unit_id(int(lead["id"]), k)
		var u: Dictionary = _add_unit_record(lead, uid)
		if _put_unit(u, lead, cx, cy):
			placed.append(uid)
		else:
			state.entities.erase(uid)
	lead["unit_ids"] = placed


## MOD 20:0x079C: the leader goes to the first free cell of the table, member k (k < 8, slot filled)
## to the following free cells. Returns false when no cell is free.
func spawn_from_table(lead: Dictionary, table_key: String, count: int) -> bool:
	return place_in_area(lead, _spawn_table(table_key), count)


## With "make_room" cells closed to the leader are passed over, and when every cell is taken he comes as near as he can.
func place_in_area(lead: Dictionary, cells: Array, count: int) -> bool:
	clear_figures(lead)
	if _makes_room():
		cells = _cells_with_room(lead, cells)
	var i: int = 0
	while i < cells.size():
		var c: Array = cells[i]
		if state.get_occ(int(c[0]), int(c[1])) == 0:
			break
		i += 1
	if i >= cells.size():
		state.log_event("No free spawn cell for %s" % str(lead.get("name", "")))
		return false
	state.place_entity(lead, int(cells[i][0]), int(cells[i][1]))
	var placed: Array = []
	var k: int = 0
	i += 1
	while k < clampi(count, 0, 8) and i < cells.size():
		var c2: Array = cells[i]
		i += 1
		if state.get_occ(int(c2[0]), int(c2[1])) != 0:
			continue
		var uid: int = DogEntities.unit_id(int(lead["id"]), k)
		var u: Dictionary = _add_unit_record(lead, uid)
		state.place_entity(u, int(c2[0]), int(c2[1]))
		placed.append(uid)
		k += 1
	while _makes_room() and k < clampi(count, 0, 8):
		var late: Dictionary = _add_unit_record(lead, DogEntities.unit_id(int(lead["id"]), k))
		if not _put_unit(late, lead, int(lead["x"]), int(lead["y"])):
			state.entities.erase(int(late["id"]))
			break
		placed.append(int(late["id"]))
		k += 1
	lead["unit_ids"] = placed
	return true


func _cells_with_room(lead: Dictionary, cells: Array) -> Array:
	var move_type := eng.rules.get_entity_move_type(lead)
	var open := cells.filter(func(c: Array) -> bool:
		return data.tile_move_cost(state.level, state.get_tile(int(c[0]), int(c[1])), move_type) < 3000)
	if open.any(func(c: Array) -> bool: return state.get_occ(int(c[0]), int(c[1])) == 0):
		return open
	for c: Array in cells:
		var near := _room(lead, Vector2i(int(c[0]), int(c[1])), Vector2i(int(c[0]), int(c[1])), true)
		if near.x >= 0:
			return [[near.x, near.y]]
	return []


## Spawn tables belong to the level script, so they are read from the campaign level.
func _spawn_table(key: String) -> Array:
	var lv: Dictionary = data.levels_by_id.get(state.campaign_level(), {})
	return lv.get("spawn_tables", {}).get(key, [])


## Free cells the move type can enter, in square rings of radius 1..7 around (cx, cy).
func free_cells_near(cx: int, cy: int, count: int, move_type: int) -> Array:
	var out: Array = []
	for rad in range(1, 8):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if abs(dx) != rad and abs(dy) != rad:
					continue
				var nx: int = cx + dx
				var ny: int = cy + dy
				if not state.in_bounds(nx, ny):
					continue
				if state.get_occ(nx, ny) != 0:
					continue
				if data.tile_move_cost(state.level, state.get_tile(nx, ny), move_type) >= 3000:
					continue
				out.append(Vector2i(nx, ny))
				if out.size() >= count:
					return out
	return out


# -----------------------------------------------------------------------------
# Enemy slots and the computer-player list
# -----------------------------------------------------------------------------

func slot_eid(slot: int) -> int:
	return int(state.enemy_ids_by_slot.get(slot, DogEntities.ENEMY_SLOT_IDS[clampi(slot, 0, 7)]))


func slot_lead(slot: int) -> Dictionary:
	return state.get_entity(slot_eid(slot))


## The enemy slot's leader is missing or dead.
func slot_dead(slot: int) -> bool:
	var el: Dictionary = slot_lead(slot)
	return el.is_empty() or int(el.get("le", 0)) <= 0


func raven_id() -> int:
	return int(state.hero_ids_by_name.get("Raven", DogEntities.RAVEN_ID))


## Target of the computer-player list: "raven", "self", "waypoint", "slot:N", "hero:KEY" or "hold" (the
## leader stays and his squad gathers on him).
func resolve_target(spec: String, own_eid: int) -> int:
	if spec == "self" or spec.is_empty():
		return own_eid
	if spec == "waypoint":
		return TARGET_WAYPOINT
	if spec == "hold":
		return TARGET_HOLD
	if spec.begins_with("slot:"):
		return slot_eid(spec.substr(5).to_int())
	if spec.begins_with("hero:"):
		var key: String = spec.substr(5)
		return int(state.hero_ids_by_name.get(key, DogEntities.HERO_IDS.get(key, raven_id())))
	return raven_id()


## Records the appearance of a leader and its units for the turn replay.
func record_spawn_army(lead: Dictionary) -> void:
	eng.record_spawn(lead)
	for uid_v in lead.get("unit_ids", []):
		var u: Dictionary = state.get_entity(int(uid_v))
		if not u.is_empty():
			eng.record_spawn(u)


func activate(eid: int) -> void:
	if not state.active_enemy_slots.has(eid):
		state.active_enemy_slots.append(eid)


func deactivate(eid: int) -> void:
	state.active_enemy_slots.erase(eid)


func any_active_enemy_alive() -> bool:
	for lid_v in state.active_enemy_slots:
		var l: Dictionary = state.get_entity(int(lid_v))
		if not l.is_empty() and int(l["le"]) > 0 and int(l["faction"]) >= 2:
			return true
	return false


## Places an enemy slot with its DAT squad (MOD 15:0x027A) and puts it on the computer-player list.
## squad_count < 0 uses the DAT member slots; with_squad false places the leader alone.
func activate_enemy_slot(slot: int, x: int, y: int, with_squad: bool = true, squad_count: int = -1, compact: bool = false) -> void:
	var el: Dictionary = slot_lead(slot)
	if el.is_empty():
		return
	var cnt: int = 0
	if with_squad:
		cnt = int(el.get("dat_squad_count", 8)) if squad_count < 0 else squad_count
	place_squad(el, x, y, cnt, compact)
	record_spawn_army(el)
	activate(int(el["id"]))
	if not state.ai_targets.has(int(el["id"])):
		state.ai_targets[int(el["id"])] = raven_id()


func spawn_slot_from_table(slot: int, table_key: String, do_activate: bool = true) -> void:
	var el: Dictionary = slot_lead(slot)
	if el.is_empty():
		return
	if spawn_from_table(el, table_key, int(el.get("dat_squad_count", 8))):
		record_spawn_army(el)
		if do_activate:
			activate(int(el["id"]))


## Puts a leader and his squad on the map as a placement says: on the free cells of an area ("cells", in
## their order; "table" names one of the original), unit by unit ("units"), close around him ("compact") or in
## the formation. "squad_count": units, all of his army without it; of "units" the first ones.
func place(lead: Dictionary, spec: Dictionary) -> void:
	var count: int = int(spec.get("squad_count", lead["dat_squad_count"]))
	if spec.has("table"):
		spawn_from_table(lead, str(spec["table"]), count)
	elif spec.has("cells"):
		place_in_area(lead, spec["cells"], count)
	elif spec.has("units"):
		place_explicit(lead, int(spec["x"]), int(spec["y"]), spec["units"].slice(0, count) if spec.has("squad_count") else spec["units"])
	else:
		place_squad(lead, int(spec["x"]), int(spec["y"]), count, bool(spec.get("compact", false)))
	note_enemy(lead)


## Places the first leaders of a map (initial_enemies); who fell on the mission's other map does not return.
func place_initial_enemies(lv: Dictionary) -> void:
	for spec in lv.get("initial_enemies", []):
		var el: Dictionary = slot_lead(int(spec["slot"]))
		if el.is_empty() or int(el["le"]) <= 0:
			continue
		place(el, spec)
		set_behaviour(el, spec)
		if bool(spec.get("active", true)) and int(el["x"]) >= 0 and int(el["faction"]) != 0:
			activate(int(el["id"]))


## What a leader does when the computer moves him: mode ("ai_mode"), squad tactic ("tactic"), whether he
## marches first ("march_first"). A hero gets the tactic of his player back in the next mission ("own_tactic").
func set_behaviour(lead: Dictionary, spec: Dictionary) -> void:
	if lead.has("hero_key") and spec.has("tactic") and not lead.has("own_tactic"):
		lead["own_tactic"] = int(lead["tactic"])
	for key in ["ai_mode", "tactic"]:
		if spec.has(key):
			lead[key] = int(spec[key])
	if spec.has("march_first"):
		lead["march_first"] = bool(spec["march_first"])


## Builds the computer-player list (positions) and its targets from levels.json.
func set_ai_list(lv: Dictionary) -> void:
	var targets: Array = lv.get("enemy_targets", [])
	state.ai_order.clear()
	if lv.has("ai_order"):
		for spec_v in lv["ai_order"]:
			state.ai_order.append(resolve_target(str(spec_v), -1))
	else:
		var n: int = targets.size() if (state.level_script == "original" and not targets.is_empty()) else 8
		for slot in range(n):
			state.ai_order.append(slot_eid(slot))
	for slot in range(8):
		var eid: int = slot_eid(slot)
		var spec: String = str(targets[slot]) if slot < targets.size() else "raven"
		state.ai_targets[eid] = resolve_target(spec, eid)
