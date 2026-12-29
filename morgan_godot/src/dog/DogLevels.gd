## Level scripts: level start (MOD 17 parts that are not data), the turn script of every level
## (MOD 29, with the computer player MOD 30 at its place), the mid-turn checks after a player move
## (MOD 09:0x0E5A), the reactions to a death in battle and the reward of a won mission. Own missions run
## their events at the same places (DogEvents).
## Part of DogEngine: reads and changes eng.state through the engine.
class_name DogLevels
extends RefCounted

const DogEntities := preload("res://src/dog/DogEntities.gd")

## Level 1 ambush (MOD 17:0x0000): leader cell and the cells of its units.
const L1_AMBUSH := [
	[0, Vector2i(22, 23), [Vector2i(22, 21), Vector2i(21, 22), Vector2i(23, 22), Vector2i(20, 23), Vector2i(24, 23), Vector2i(21, 24)]],
	[1, Vector2i(4, 27), [Vector2i(4, 25), Vector2i(3, 26), Vector2i(5, 26), Vector2i(2, 27), Vector2i(6, 27), Vector2i(3, 28)]],
	[2, Vector2i(4, 4), [Vector2i(3, 3), Vector2i(5, 5), Vector2i(5, 3), Vector2i(3, 5), Vector2i(4, 2), Vector2i(4, 6), Vector2i(2, 4), Vector2i(6, 4)]],
]
## Armitas and his trolls (ids 21..26) in level 1 (MOD 29, enemy phase 3).
const L1_ARMITAS_CELL := Vector2i(7, 14)
const L1_TROLL_CELLS := [Vector2i(9, 12), Vector2i(6, 13), Vector2i(5, 14), Vector2i(7, 15), Vector2i(8, 15), Vector2i(5, 16)]
## Battle figure of Armitas' trolls in level 1 (MOD 29:0x0C01).
const L1_ARMITAS_ARCHETYPE := 38
## Level 15 monk forms applied by MOD 29:0x05E4 per respawn counter.
const L15_MONK_FORMS := [
	{"name": "Todesmönch", "portrait_id": 0x91, "portrait": "tmoen", "combat_archetype": 0x2B, "text": 66},
	{"name": "Höllenmönch", "portrait_id": 0x92, "portrait": "hmoen", "combat_archetype": 0x29, "text": 67},
]
## Level 15 respawn table and counter key per slot.
const L15_MONK_TABLES := {1: "0x837E", 2: "0x83E6", 3: "0x8454"}
## The last round of a level of the original; after it the battle is lost.
const LAST_ROUNDS := {14: 45, 15: 60}
## The turn of the computer after the second lever in which the skeleton cave collapses.
const COLLAPSE_PHASE := 17
## So long the earth trembles, seconds.
const QUAKE_DUR := 0.9
const L16_WAVE_TABLES := ["0x84BC", "0x8536", "0x85B0"]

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
# Hero list, player extent (MOD 09:0x0C3A), trigger cells (0:0x1232), level outcome
# -----------------------------------------------------------------------------

## A hero leader of the level list (DS:0xE638) with LE > 0 stands on the cell.
func hero_leader_at(x: int, y: int) -> bool:
	var occ: int = state.get_occ(x, y)
	if occ <= 0 or not state.own_list.has(occ):
		return false
	return int(state.get_entity(occ).get("le", 0)) > 0


## Smallest and largest y of figures whose leader has faction 0 and whose id is below 0x5A.
func player_min_max_y() -> Vector2i:
	var min_y: int = 999
	var max_y: int = -1
	for k in state.entities:
		var e: Dictionary = state.entities[k]
		if int(e.get("id", 0)) >= 0x5A or int(e.get("le", 0)) <= 0 or int(e.get("y", -1)) < 0:
			continue
		var l: Dictionary = state.get_owner_leader(e)
		if not l.is_empty() and int(l.get("faction", 2)) == 0:
			min_y = min(min_y, int(e["y"]))
			max_y = max(max_y, int(e["y"]))
	return Vector2i(min_y, max_y)


func raven_at(cells: Array) -> bool:
	var r: Dictionary = state.get_entity(eng.armies.raven_id())
	if r.is_empty() or int(r["le"]) <= 0:
		return false
	for c_v in cells:
		var c: Array = c_v
		if int(r["x"]) == int(c[0]) and int(r["y"]) == int(c[1]):
			return true
	return false


## Item the party finds when it wins the mission (0: none).
func reward_item() -> int:
	if state.level_script != "original":
		return int(data.levels_by_id[state.main_level].get("reward_item", 0))
	for it in data.items:
		if it.get("reward_mission") == state.campaign_level():
			return int(it["id"])
	return 0


## The mission is won. The party finds the mission's item (MOD 29, DS:0x7DFC) and can equip it before
## the next mission. In the original missions the hand holds one item, own missions collect them in a bag.
## A battle that is decided stays so: the first of win and lose counts.
func win(reason: String) -> void:
	if ended():
		return
	state.level_won = true
	if reward_item() > 0:
		if state.level_script == "original":
			state.party_bag.clear()
		state.party_bag.append(reward_item())
	state.win_reason = reason
	state.log_event("VICTORY: " + reason)


func lose(reason: String) -> void:
	if ended():
		return
	state.game_over = true
	state.lose_reason = reason
	state.log_event("DEFEAT: " + reason)


func ended() -> bool:
	return state.game_over or state.level_won


## The round after which the battle is lost if it is not won by then; 0 without such a limit.
func last_round() -> int:
	if state.level_script != "original":
		return eng.events.last_round()
	if state.campaign_level() == 7 and state.collapse_active:
		return state.round_num + COLLAPSE_PHASE - 1 - state.enemy_phase
	return int(LAST_ROUNDS.get(state.campaign_level(), 0))


# -----------------------------------------------------------------------------
# Level start (MOD 17 parts that are not data)
# -----------------------------------------------------------------------------

## Flood cursors and the start of the original level scripts. Map 20 started on its own is the L12
## prison sub-map; entered from level 12 it is set up by enter_map.
func setup_level(lv: Dictionary) -> void:
	if state.level_script != "original":
		eng.events.setup_map(lv)
		return
	match state.level:
		5:
			eng.map_effects.init_flood("floodl5a.tab", 3, "waves")
			eng.map_effects.init_flood("floodl5b.tab", 0, "triplets")
		6:
			eng.map_effects.init_flood("floodl6a.tab", 0, "triplets")
			eng.map_effects.init_flood("floodl6b.tab", 0, "triplets")
		10:
			eng.map_effects.init_flood("floodl10.tab", 0, "waves")
		12:
			_scale_level12()
		16:
			# EN5..7 start dead so the first wave of ENL16 arrives in the first turn.
			for sl in [5, 6, 7]:
				var el: Dictionary = eng.armies.slot_lead(sl)
				if not el.is_empty():
					el["le"] = 0
		20:
			_scale_level12()
			state.stage2 = 1
			state.submap_20 = true


## Level 12 enemy values from Raven's AP r: EN0 r+1/r+1; EN1 r-1/r+1, squad r-3/r-6;
## EN2 r-3/r+2, squad r-3/r+2; EN3..7 r-3/r-1, squad r-3/r+1.
func _scale_level12() -> void:
	var raven: Dictionary = state.get_entity(eng.armies.raven_id())
	if raven.is_empty():
		return
	var r: int = int(raven["ap"])
	for slot in range(8):
		var el: Dictionary = eng.armies.slot_lead(slot)
		if el.is_empty():
			continue
		var sq: Dictionary = el["squad"]
		match slot:
			0:
				el["ap"] = r + 1
				el["vp"] = r + 1
			1:
				el["ap"] = r - 1
				el["vp"] = r + 1
				sq["ap"] = r - 3
				sq["vp"] = r - 6
			2:
				el["ap"] = r - 3
				el["vp"] = r + 2
				sq["ap"] = r - 3
				sq["vp"] = r + 2
			_:
				el["ap"] = r - 3
				el["vp"] = r - 1
				sq["ap"] = r - 3
				sq["vp"] = r + 1


# -----------------------------------------------------------------------------
# Turn script: MOD 29 per level, with the computer player (MOD 30) at its place
# -----------------------------------------------------------------------------

func run_turn() -> void:
	if state.level_script != "original":
		await eng.events.run_turn()
		return
	var lvl: int = state.campaign_level()
	var run_ai: bool = run_level_events_pre_ai(lvl)
	if ended():
		return
	if run_ai:
		await eng.ai.run_enemy_ai()
	if ended():
		return
	run_level_events_post_ai(lvl)


## Script part before the computer player. Returns false when the level runs no computer player
## this turn.
func run_level_events_pre_ai(lvl: int) -> bool:
	var mm: Vector2i = player_min_max_y()
	match lvl:
		1:
			return _l1_pre()
		2:
			_l2_pre(mm)
		4:
			# Nyana fights on the enemy side while Rangor (EN0) lives.
			var ny4: Dictionary = state.get_entity(int(state.hero_ids_by_name.get("Nyana", -1)))
			if not ny4.is_empty():
				ny4["faction"] = 1 if eng.armies.slot_dead(0) else 2
		5:
			if eng.armies.slot_dead(0):
				win("Dark Knight defeated")
		6:
			if eng.armies.slot_dead(0):
				win("Governor defeated")
		8:
			if state.round_num == 12:
				eng.armies.activate_enemy_slot(2, 39, 22)
			if state.stage == 0 and mm.x <= 24:
				state.stage = 1
				eng.armies.spawn_slot_from_table(7, "0x7E9E")
				state.queue_stseq("stseq27")
		9:
			if raven_at([[18, 47], [19, 47]]):
				win("Raven captured enemy ship deck")
				return false
			var en6: Dictionary = eng.armies.slot_lead(6)
			if state.waypoint.x != 35 and not en6.is_empty() and int(en6["le"]) > 0 \
					and int(en6["x"]) >= 25 and int(en6["x"]) <= 27 and int(en6["y"]) >= 23 and int(en6["y"]) <= 25:
				state.waypoint.x = 35
			if state.waypoint.x == 35:
				state.waypoint.y = 22
				var bridge := [0x39, 0x3A, 0x38, 0x0D, 0x0E]
				for i in range(5):
					state.set_tile(27 + i, 24, bridge[i])
		14:
			if state.stage != 1 and mm.x < 14:
				state.stage = 1
				eng.armies.spawn_slot_from_table(0, "0x81FE")
				state.queue_stseq("stseq48")
				eng.armies.activate_enemy_slot(4, 45, 32)
				state.queue_stseq("stseq52")
				eng.armies.activate_enemy_slot(5, 23, 32)
				state.queue_stseq("stseq53")
				eng.armies.spawn_slot_from_table(7, "0x827E")
				state.queue_stseq("stseq55")
			if state.enemy_phase == 2:
				eng.armies.spawn_slot_from_table(1, "0x827E")
				state.queue_stseq("stseq49")
				eng.armies.spawn_slot_from_table(2, "0x82BE")
				state.queue_stseq("stseq50")
				eng.armies.spawn_slot_from_table(3, "0x82FE")
				state.queue_stseq("stseq51")
				eng.armies.spawn_slot_from_table(6, "0x833E")
				state.queue_stseq("stseq54")
		15:
			_l15_pre(mm)
	return true


func run_level_events_post_ai(lvl: int) -> void:
	var mm: Vector2i = player_min_max_y()
	match lvl:
		1:
			if state.stage != 0 and not state.ai_hostile_seen:
				state.queue_stseq("stseq3")
				win("All enemy leaders defeated")
		3:
			_l3_post()
		4:
			_l4_post()
		5:
			_l5_post(mm)
		6:
			_l6_post()
		7:
			if raven_at([[36, 20]]):
				win("Raven escaped the skeleton cave")
			elif state.get_tile(18, 3) == 6:
				if state.enemy_phase == 10:
					state.add_event({"type": "quake", "duration": QUAKE_DUR})
					state.log_event("The cave trembles")
				elif state.enemy_phase == COLLAPSE_PHASE:
					lose("Cave collapsed")
		8:
			if raven_at([[25, 20], [25, 19]]):
				win("Raven reached the ship")
		9:
			if not state.ai_hostile_seen:
				win("All enemy leaders defeated")
			elif state.get_occ(35, 2) > 0x63:
				lose("Enemy captured ship wheel")
		10:
			eng.map_effects.step_flood("floodl10.tab")
			eng.map_effects.check_lethal_terrain(0x14)
			if ended():
				return
			if state.round_num == 5:
				state.queue_stseq("stseq31")
			if state.stage2 > 0 and raven_at([[2, 40], [2, 41]]):
				win("Raven reached the boat before the lava")
		11:
			if raven_at([[34, 59]]):
				state.queue_stseq("stseq37")
				win("Raven escaped the dungeon")
		12:
			_l12_post()
		13:
			if state.stage2 == 2 and eng.armies.slot_dead(1):
				win("Durgham defeated")
				return
			if state.stage2 == 1 and mm.y > 28:
				eng.armies.spawn_slot_from_table(5, "0x80FE")
				eng.armies.spawn_slot_from_table(6, "0x813E")
				eng.armies.spawn_slot_from_table(7, "0x817E")
				state.stage2 = 2
				state.enemy_phase = 0
				for sq13 in ["stseq43", "stseq44", "stseq45"]:
					state.queue_stseq(sq13)
			if state.stage2 == 0 and mm.y > 19:
				eng.armies.spawn_slot_from_table(2, "0x803E")
				eng.armies.spawn_slot_from_table(3, "0x807E")
				eng.armies.spawn_slot_from_table(4, "0x80BE")
				state.stage2 = 1
				state.queue_stseq("stseq46")
		14:
			if raven_at([[2, 20], [2, 21]]):
				win("Raven reached end of road")
			elif state.round_num == last_round():
				lose("Round limit (%d) reached" % last_round())
		16:
			_l16_post()


func _l1_pre() -> bool:
	if state.stage == 0:
		var found: bool = false
		for idx in range(0x840):
			var o: int = int(state.occ_grid[idx])
			if o >= 1 and o <= 0xBD:
				found = true
				break
		if found:
			_trigger_l1_bridge_ambush()
		state.ai_hostile_seen = true
		return false
	if state.enemy_phase == 3 and not state.hero_ids_by_name.has("Armitas"):
		_spawn_l1_armitas()
	if state.enemy_phase >= 3 and state.hero_ids_by_name.has("Armitas"):
		var arm: Dictionary = state.get_entity(int(state.hero_ids_by_name["Armitas"]))
		if not arm.is_empty() and int(arm["le"]) > 0 and int(arm["le"]) < 6 and int(arm.get("mp", 0)) > 0:
			var fs: Vector2i = eng.ai.first_spell(arm)
			if fs.x >= 0:
				eng.rules.cast(int(arm["id"]), fs.x, fs.y, int(arm["x"]), int(arm["y"]))
	return true


## Level 1, first figure in rows 0..32: the three bandit groups appear (MOD 17:0x0000).
func _trigger_l1_bridge_ambush() -> void:
	if state.stage != 0:
		return
	state.stage = 1
	for g in L1_AMBUSH:
		var el: Dictionary = eng.armies.slot_lead(int(g[0]))
		if el.is_empty():
			continue
		var c: Vector2i = g[1]
		eng.armies.place_explicit(el, c.x, c.y, g[2])
		eng.armies.record_spawn_army(el)
		eng.armies.activate(int(el["id"]))
	state.queue_stseq("stseq4")
	state.enemy_phase = 0
	state.log_event("L1 ambush: three bandit groups appeared")


## Level 1, enemy phase 3: Armitas (computer-controlled ally, faction 1) and his trolls at the hut;
## EN1 and EN2 turn to him.
func _spawn_l1_armitas() -> void:
	if state.hero_ids_by_name.has("Armitas"):
		return
	var armitas: Dictionary = eng.armies.hero_in_state("Armitas")
	armitas["faction"] = 1
	armitas["combat_archetype"] = L1_ARMITAS_ARCHETYPE
	if not state.must_survive.has("Armitas"):
		state.must_survive.append("Armitas")
	eng.armies.place_explicit(armitas, L1_ARMITAS_CELL.x, L1_ARMITAS_CELL.y, L1_TROLL_CELLS)
	eng.armies.record_spawn_army(armitas)
	state.ai_targets[eng.armies.slot_eid(1)] = 20
	state.ai_targets[eng.armies.slot_eid(2)] = 20
	state.queue_stseq("stseq1")
	state.log_event("L1 Armitas and his trolls appeared at the hut (7,14)")


func _l2_pre(mm: Vector2i) -> void:
	if state.stage == 0 and mm.x < 45:
		state.stage = 1
		eng.armies.activate_enemy_slot(4, 16, 31, true, -1, true)
		state.queue_stseq("stseq70")
	elif state.stage == 1 and mm.x < 40:
		state.stage = 2
		eng.armies.activate_enemy_slot(2, 42, 13)
		eng.armies.activate_enemy_slot(3, 44, 9)
		state.queue_stseq("stseq71")
	elif state.stage == 2 and mm.x < 35:
		state.stage = 3
		eng.armies.activate_enemy_slot(0, 47, 28)
		eng.armies.activate_enemy_slot(1, 47, 29)
		eng.armies.activate_enemy_slot(5, 41, 25)
		eng.armies.activate_enemy_slot(6, 41, 26)
		state.queue_stseq("stseq72")
	if mm.x < 20:
		for eid_v in state.ai_order:
			state.ai_targets[int(eid_v)] = eng.armies.raven_id()
	if raven_at([[33, 2]]):
		win("Raven reached northern exit (33,2)")


func _l3_post() -> void:
	if not state.ai_hostile_seen:
		state.queue_stseq("stseq10")
		win("All enemy leaders defeated")
		return
	if state.round_num == 3:
		eng.armies.activate_enemy_slot(0, 31, 19)
		eng.armies.activate_enemy_slot(2, 31, 24)
		state.queue_stseq("stseq9")
	# Nyana (id 0x28) on a cell below 0x104 escapes with EN1 and its squad (ids 0x5A..0x62).
	var nid: int = int(state.hero_ids_by_name.get("Nyana", -1))
	var ny3: Dictionary = state.get_entity(nid)
	if not ny3.is_empty() and int(ny3.get("x", -1)) >= 0 and DogState.cell_idx(int(ny3["x"]), int(ny3["y"])) < 0x104:
		state.remove_entity_from_grid(nid)
		var en1: Dictionary = eng.armies.slot_lead(1)
		if not en1.is_empty():
			state.remove_entity_from_grid(int(en1["id"]))
			for uid_v in en1.get("unit_ids", []):
				state.remove_entity_from_grid(int(uid_v))
			eng.armies.deactivate(int(en1["id"]))
		eng.armies.deactivate(nid)
		state.log_event("L3 Nyana was carried off to the north")


func _l4_post() -> void:
	var nid: int = int(state.hero_ids_by_name.get("Nyana", -1))
	var ny4: Dictionary = state.get_entity(nid)
	if not ny4.is_empty():
		ny4["faction"] = 1
	var e0: Dictionary = eng.armies.slot_lead(0)
	if not e0.is_empty() and int(e0["le"]) != 9 and int(state.ai_targets.get(eng.armies.slot_eid(4), -2)) == eng.armies.slot_eid(4):
		state.ai_targets[eng.armies.slot_eid(4)] = nid
		state.ai_targets[eng.armies.slot_eid(6)] = eng.armies.raven_id()
	if not e0.is_empty() and int(e0["le"]) > 0 and int(e0["y"]) == 7 and int(e0["x"]) >= 56 and int(e0["x"]) <= 59:
		state.queue_stseq("stseq11")
		lose("Rangor escaped to Oasis Kutar")
		return
	if eng.armies.slot_dead(0) and eng.armies.slot_dead(4) and eng.armies.slot_dead(5) and eng.armies.slot_dead(6) and eng.armies.slot_dead(7):
		state.queue_stseq("stseq13")
		state.queue_stseq("stseq14")
		win("Rangor and 4 Leutnant Baranis defeated")
		return
	if state.round_num == 2:
		eng.armies.activate_enemy_slot(1, 28, 24)
		eng.armies.activate_enemy_slot(2, 26, 11)
		eng.armies.activate_enemy_slot(3, 24, 4)
		state.ai_targets[eng.armies.slot_eid(5)] = nid
		state.ai_targets[eng.armies.slot_eid(7)] = eng.armies.raven_id()
		state.queue_stseq("stseq16")


func _l5_post(mm: Vector2i) -> void:
	eng.map_effects.step_flood("floodl5a.tab")
	eng.map_effects.step_flood("floodl5b.tab")
	if state.round_num == 3 and state.flood_cursors.has("floodl5b.tab"):
		state.flood_cursors["floodl5b.tab"]["steps"] = 8
	if state.round_num == 6:
		eng.armies.spawn_slot_from_table(5, "0x7E0A")
		eng.armies.spawn_slot_from_table(6, "0x7E0A")
		state.queue_stseq("stseq19")
	if mm.x < 22 and state.stage == 0:
		eng.armies.activate_enemy_slot(0, 32, 7)
		eng.armies.activate_enemy_slot(7, 32, 10)
		state.queue_stseq("stseq18")
		state.stage = 1
	eng.map_effects.check_lethal_terrain(4)


func _l6_post() -> void:
	if state.round_num == 4:
		state.queue_stseq("stseq21")
	if state.gate_flag == 0:
		for y6 in range(8, 11):
			var o6: int = state.get_occ(18, y6)
			if o6 >= 1 and o6 <= 0x4F:
				state.gate_flag = 1
				for sl6 in [2, 3, 4, 5]:
					state.ai_targets[eng.armies.slot_eid(sl6)] = eng.armies.slot_eid(0)
					var el6: Dictionary = eng.armies.slot_lead(sl6)
					if not el6.is_empty():
						el6["bb_or_ai"] = 1
						el6["tactic"] = 2
				state.set_tile(18, 13, 0x4A)
				eng.armies.spawn_slot_from_table(6, "0x7E4C", false)
				state.log_event("L6 gate: the guard turns out, EN6 arrives")
				break
	# EN7 (id 0x96) on a cell below 0x300 leaves the map with its squad (ids 0x96..0x9C).
	var en7: Dictionary = eng.armies.slot_lead(7)
	if not en7.is_empty() and int(en7.get("x", -1)) >= 0 and DogState.cell_idx(int(en7["x"]), int(en7["y"])) < 0x300:
		for gid in range(0x96, 0x9D):
			var g: Dictionary = state.get_entity(gid)
			if not g.is_empty() and state.get_occ(int(g.get("x", -1)), int(g.get("y", -1))) == gid:
				state.remove_entity_from_grid(gid)
		eng.armies.deactivate(int(en7["id"]))
		state.log_event("L6 EN7 left the map to the north")
	if state.flood_stage == 5:
		eng.map_effects.check_lethal_terrain(0x34)
	elif state.flood_stage == 0:
		var hit: bool = false
		for c6 in [[22, 6], [22, 7], [22, 8], [22, 9], [23, 6], [23, 7]]:
			var of: int = state.get_occ(int(c6[0]), int(c6[1]))
			if of >= 1 and of <= 0x4F:
				hit = true
				break
		if hit:
			state.flood_stage = 1
			eng.map_effects.step_flood("floodl6a.tab", -2)
			state.log_event("L6 the dam breaks")
	else:
		if state.flood_stage < 10:
			state.flood_stage += 1
		if state.flood_stage == 4:
			state.flood_stage += 1
			eng.map_effects.step_flood("floodl6b.tab", -2)
		eng.map_effects.check_lethal_terrain(0x34)


func _l12_post() -> void:
	if state.stage2 == 0 and raven_at([[11, 2]]):
		state.stage2 = 1
		state.submap_20 = true
		enter_map(20)
		return
	if state.stage2 != 0:
		var r: Dictionary = state.get_entity(eng.armies.raven_id())
		var xh: Dictionary = state.get_entity(int(state.hero_ids_by_name.get("Xhor", -1)))
		if r.is_empty() or xh.is_empty():
			return
		var rc: int = state.get_occ(37, 32)
		var xc: int = state.get_occ(36, 32)
		var ok: bool = (rc == int(r["id"]) and xc == int(xh["id"])) or (rc == int(xh["id"]) and xc == int(r["id"]))
		if ok:
			win("Raven and Xhor escaped prison")


## The second map inside a mission; of the original ones only level 12 has one, the prison (MOD 29:0x1FBA).
## The level keeps its state; the grid is cleared, the map is loaded, the heroes of its list stand alone
## and its enemies are placed. In own missions the heroes come as their entries say: side, units, behaviour.
func enter_map(level_id: int) -> void:
	var lv: Dictionary = data.levels_by_id.get(level_id, {})
	if lv.is_empty():
		return
	for k in state.entities:
		state.entities[k]["x"] = -1
		state.entities[k]["y"] = -1
	state.occ_grid.fill(0)
	state.level = level_id
	state.map_w = int(lv["width"])
	state.map_h = int(lv["height"])
	state.map_grid = data.load_level_map_grid(level_id)
	state.fog_enabled = lv.has("fog")
	state.battle_background = int(lv.get("battle_background", state.battle_background))
	state.must_survive = lv.get("must_survive", state.must_survive).duplicate()
	var own: bool = state.level_script != "original"
	if own:
		state.enemies_seen = false
		eng.events.setup_map(lv)
	for h in lv.get("own_heroes", []):
		var he: Dictionary = eng.armies.hero_in_state(str(h["hero"]), bool(h.get("guest", false)))
		if int(he["le"]) <= 0:
			continue
		if own:
			eng.armies.set_hero_side(he, int(h.get("faction", 0)), bool(h.get("guest", false)))
			if h.has("combat_archetype"):
				he["combat_archetype"] = int(h["combat_archetype"])
		if own and h.has("squad_count"):
			eng.armies.place_squad(he, int(h["x"]), int(h["y"]), int(h["squad_count"]), bool(lv.get("compact_heroes", false)))
			eng.armies.record_spawn_army(he)
		else:
			eng.armies.put_leader(he, int(h["x"]), int(h["y"]))
			eng.record_spawn(he)
	state.active_enemy_slots.clear()
	eng.armies.place_initial_enemies(lv)
	for spec_v in lv.get("initial_enemies", []):
		eng.armies.record_spawn_army(eng.armies.slot_lead(int(spec_v["slot"])))
	eng.armies.set_ai_list(lv)
	if own:
		for h in lv.get("own_heroes", []):
			eng.armies.hand_to_computer(h)
		eng.map_effects.close_cells(lv)
		for key in lv.get("start_dialogues", []):
			state.queue_stseq(str(key))
	if state.fog_enabled:
		eng.map_effects.init_fog()
	state.log_event("The battle goes on on map %d" % level_id)
	state.add_event({"type": "submap", "level": level_id})


func _l15_pre(mm: Vector2i) -> void:
	if state.round_num >= last_round():
		lose("Round limit (%d) reached" % last_round())
		return
	if state.stage2 == 0 and mm.y > 28:
		eng.armies.spawn_slot_from_table(1, "0x837E")
		eng.armies.spawn_slot_from_table(2, "0x83E6")
		eng.armies.spawn_slot_from_table(3, "0x8454")
		var e0: Dictionary = eng.armies.slot_lead(0)
		if not e0.is_empty():
			eng.armies.clear_figures(e0)
			state.place_entity(e0, 14, 55)
			eng.armies.record_spawn_army(e0)
			eng.armies.activate(int(e0["id"]))
		state.queue_stseq("stseq58")
		state.stage2 = 1
	if raven_at([[2, 52]]):
		win("Raven reached exit (2,52)")
		return
	for slot in [1, 2, 3]:
		var el: Dictionary = eng.armies.slot_lead(slot)
		var cnt: int = int(state.monk_respawns.get(slot, 0))
		if el.is_empty() or int(el["le"]) != 0 or cnt >= 2:
			continue
		var lid: int = int(el["id"])
		for gid in range(lid, lid + 10):
			var g: Dictionary = state.get_entity(gid)
			if not g.is_empty() and state.get_occ(int(g.get("x", -1)), int(g.get("y", -1))) == gid:
				state.remove_entity_from_grid(gid)
		_monk_form(el, cnt)
		state.monk_respawns[slot] = cnt + 1
		eng.armies.spawn_slot_from_table(slot, L15_MONK_TABLES[slot])
		state.ai_targets[lid] = eng.armies.raven_id()
		state.log_event("L15 EN[%d] rises again as %s" % [slot, str(el["name"])])


## MOD 29:0x05E4: the fallen monk leader returns in its next form.
func _monk_form(el: Dictionary, counter: int) -> void:
	var f: Dictionary = L15_MONK_FORMS[clampi(counter, 0, 1)]
	el["name"] = str(f["name"])
	el["squad"]["name"] = str(f["name"])
	el["portrait_id"] = int(f["portrait_id"])
	el["portrait"] = str(f["portrait"])
	el["combat_archetype"] = int(f["combat_archetype"])
	el["info_text"] = int(f["text"])
	el["death_text"] = int(f["text"])
	el["squad"]["ap"] = int(el["squad"]["ap"]) + 1
	el["squad"]["vp"] = int(el["squad"]["vp"]) + 1
	el["ap"] = int(el["ap"]) + 1
	el["vp"] = int(el["vp"]) + 1
	el["le"] = 9
	el["flags"] = 0
	el["acted"] = 0
	el["spell_mask"] = 6
	el["mp"] = int(el.get("max_mp", 0))


func _l16_post() -> void:
	if state.round_num == 10:
		state.queue_stseq("stseq60")
	if eng.armies.slot_dead(4):
		state.queue_stseq("stseq63")
		state.campaign_won = true
		win("Dark Emperor defeated - Campaign Victory!")
		return
	var wave_dead: bool = eng.armies.slot_dead(5) and eng.armies.slot_dead(6) and eng.armies.slot_dead(7)
	if wave_dead and state.stage2 < 8:
		state.stage2 += 1
		_clear_ids(130, 160)
		var wdoc: Dictionary = data.enl16_waves.get(str(state.stage2), {})
		var wleads: Array = wdoc.get("leaders", [])
		for k in range(min(3, wleads.size())):
			var sl: int = 5 + k
			var old: Dictionary = state.get_entity(DogEntities.ENEMY_SLOT_IDS[sl])
			if not old.is_empty():
				eng.armies.clear_figures(old)
			eng.armies.set_enemy_leader(sl, wleads[k])
			eng.armies.spawn_slot_from_table(sl, L16_WAVE_TABLES[k])
		state.ai_targets[eng.armies.slot_eid(5)] = eng.armies.raven_id()
		state.ai_targets[eng.armies.slot_eid(6)] = eng.armies.resolve_target("hero:Nyana", eng.armies.slot_eid(6))
		state.ai_targets[eng.armies.slot_eid(7)] = eng.armies.resolve_target("hero:Xhor", eng.armies.slot_eid(7))
		state.log_event("L16 wave %d of 8" % state.stage2)
	elif wave_dead and state.stage2 == 8:
		_clear_ids(130, 160)
		state.stage2 = 9
		for y_g in [33, 34, 35]:
			state.set_tile(25, y_g, 0x24)
			state.set_tile(26, y_g, 0x25)
		for x_g in [32, 33, 34]:
			state.set_tile(x_g, 25, 0x29)
			state.set_tile(x_g, 26, 0x20)
		state.log_event("L16 the palace gates open")
	if eng.armies.slot_dead(0) and eng.armies.slot_dead(1) and eng.armies.slot_dead(2) and eng.armies.slot_dead(3) and state.stage2 == 9:
		state.stage2 = 10
		state.queue_stseq("stseq61")
		state.ai_targets[eng.armies.slot_eid(4)] = eng.armies.raven_id()
		eng.armies.spawn_slot_from_table(4, "0x85B0")
		state.queue_stseq("stseq62")
		state.log_event("L16 the Dark Emperor appears")


## Takes every figure with an id in [lo, hi) off the grid.
func _clear_ids(lo: int, hi: int) -> void:
	for gid in range(lo, hi):
		var g: Dictionary = state.get_entity(gid)
		if not g.is_empty() and int(g.get("x", -1)) >= 0 and state.get_occ(int(g["x"]), int(g["y"])) == gid:
			state.remove_entity_from_grid(gid)


# -----------------------------------------------------------------------------
# Mid-turn checks after a player move (MOD 09:0x0E5A)
# -----------------------------------------------------------------------------

## The checks of the player's move handler (MOD 09:0x0E5A), run by DogEngine.move_unit after a
## player command. Moves of squad tactics and the computer player (inside end_turn) do not run them.
func check_on_move_triggers(_ent: Dictionary, _x: int, _y: int) -> void:
	if state.level_script != "original":
		eng.events.after_move()
		return
	match state.campaign_level():
		7:
			_l7_on_move()
		10:
			if state.stage2 == 0 and (state.get_occ(48, 4) == 9 or state.get_occ(49, 4) == 9):
				state.stage2 = 1
				for sl in [3, 4, 5, 6]:
					eng.armies.spawn_slot_from_table(sl, ["0x7EF8", "0x7F4C", "0x7F90", "0x7FD4"][sl - 3])
				if state.flood_cursors.has("floodl10.tab"):
					state.flood_cursors["floodl10.tab"]["steps"] = 1
					eng.map_effects.step_flood("floodl10.tab")
				state.queue_stseq("stseq32")
				state.queue_stseq("stseq33")
				state.battle_background = 2
				state.log_event("L10 the volcano erupts")
		11:
			_l11_on_move()
		12:
			_l12_on_move()


func _l7_on_move() -> void:
	if state.stage2 == 0 and hero_leader_at(34, 38):
		state.stage2 += 1
		state.set_tile(34, 38, 0x3F)
		state.set_tile(20, 29, 0x49)
		state.queue_stseq("stseq22")
	if state.stage2 == 1 and hero_leader_at(23, 26):
		state.stage2 += 1
		state.set_tile(23, 26, 0x3F)
		state.set_tile(18, 3, 6)
		state.set_tile(18, 4, 0x10)
		state.set_tile(19, 4, 0x10)
		state.set_tile(17, 4, 0x0B)
		state.set_tile(18, 5, 0x25)
		state.collapse_active = true
		eng.armies.activate_enemy_slot(3, 33, 15, true, -1, true)
		eng.armies.activate_enemy_slot(4, 30, 18, true, -1, true)
		state.enemy_phase = 0
		state.queue_stseq("stseq24")
	if hero_leader_at(11, 19) and state.get_tile(11, 19) != 0x3F:
		state.set_tile(11, 19, 0x3F)
		open_chest(11, 19, 300, 0)


func _l11_on_move() -> void:
	if hero_leader_at(6, 10) and state.get_tile(6, 10) != 0x53:
		state.set_tile(6, 10, 0x53)
		state.set_tile(36, 17, 0x5D)
	if hero_leader_at(31, 23) and state.stage2 == 0:
		state.stage2 += 2
		state.set_tile(31, 23, 0x49)
		state.set_tile(22, 35, 0x5D)
		state.set_tile(23, 35, 0x5D)
		state.ai_targets[eng.armies.slot_eid(0)] = eng.armies.raven_id()
		eng.armies.activate(eng.armies.slot_eid(0))
		state.queue_stseq("stseq36")
	if hero_leader_at(25, 31) and state.stage2 == 2:
		state.stage2 += 1
		state.set_tile(25, 31, 0x3F)
		state.set_tile(34, 59, 0x5D)
	if hero_leader_at(41, 58) and state.get_tile(41, 58) != 0x53:
		state.set_tile(41, 58, 0x53)
		open_chest(41, 58, 600, 0)
	for trap in [[8, 4], [38, 47]]:
		var tx: int = int(trap[0])
		var ty: int = int(trap[1])
		if hero_leader_at(tx, ty) and state.get_tile(tx, ty) != 0x3F:
			state.set_tile(tx, ty, 0x3F)
			# MOD 09:0x08A4: Donner at strength 3 around the cell, without a caster.
			eng.rules.cast(-1, DogRules.DONNER, 3, tx, ty)
			state.log_event("L11 trap at (%d,%d)" % [tx, ty])


func _l12_on_move() -> void:
	var bard: int = eng.armies.slot_eid(0)
	if not state.submap_20:
		if state.get_occ(7, 23) == bard and state.get_tile(6, 23) != 0x24:
			state.ai_targets[eng.armies.slot_eid(6)] = eng.armies.raven_id()
			state.set_tile(6, 22, 0x1A)
			state.set_tile(6, 23, 0x24)
		if state.get_occ(5, 18) == bard and state.get_tile(6, 17) != 0x1A:
			state.set_tile(6, 17, 0x1A)
			state.set_tile(6, 18, 0x24)
	elif (state.get_occ(26, 20) == bard or state.get_occ(27, 20) == bard) and state.get_tile(26, 19) != 0x17:
		state.set_tile(26, 19, 0x17)
		state.set_tile(27, 19, 0x18)
		state.queue_stseq("stseq39")
		var xid: int = int(state.hero_ids_by_name.get("Xhor", -1))
		state.ai_targets[eng.armies.slot_eid(3)] = xid
		state.ai_targets[eng.armies.slot_eid(4)] = bard
		state.ai_targets[eng.armies.slot_eid(5)] = xid
		state.ai_targets[eng.armies.slot_eid(2)] = eng.armies.raven_id()
		state.ai_targets[eng.armies.slot_eid(1)] = eng.armies.raven_id()


## Chest contents: gold and the item to the party, a "chest" event for the UI.
func open_chest(x: int, y: int, gold: int, item_id: int, xp: int = 0) -> void:
	state.gold = maxi(0, state.gold + gold)
	if item_id > 0:
		state.party_bag.append(item_id)
	state.add_event({"type": "chest", "x": x, "y": y, "gold": gold, "xp": xp, "item_id": item_id, "by": state.get_occ(x, y)})
	state.log_event("Chest at (%d,%d): +%d gold" % [x, y, gold])


## Called for every figure that dies in a battle (MOD 26:0x1398): when Rangor falls in level 4, Nyana
## (list position 1) follows Raven.
func on_battle_death(dead_id: int) -> void:
	if state.level_script != "original":
		if str(state.get_entity(dead_id).get("kind", "")) == "lead":
			eng.events.check("fall")
	elif state.campaign_level() == 4 and dead_id == eng.armies.slot_eid(0):
		state.ai_targets[int(state.hero_ids_by_name.get("Nyana", -1))] = eng.armies.raven_id()
