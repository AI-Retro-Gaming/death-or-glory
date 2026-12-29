## Level setup, level scripts, computer player and fog checked against the values of DOG.EXE
## (MOD 15, 17, 20, 23, 24, 28, 29, 30).
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")

var passed := 0
var failed := 0


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("  [FAIL] ", msg)


func at(eng: DogEngine, eid: int, x: int, y: int) -> bool:
	var e: Dictionary = eng.state.get_entity(eid)
	return not e.is_empty() and int(e["x"]) == x and int(e["y"]) == y and eng.state.get_occ(x, y) == eid


## Figures of the id range [lo, hi) on the grid; every grid entry must match its record.
func grid_count(eng: DogEngine, lo: int, hi: int) -> int:
	var n := 0
	for idx in range(DogState.GRID_SIZE):
		var o := int(eng.state.occ_grid[idx])
		if o >= lo and o < hi:
			var e := eng.state.get_entity(o)
			if not e.is_empty() and DogState.cell_idx(int(e["x"]), int(e["y"])) == idx:
				n += 1
	return n


## Every occupied cell holds a figure that stands there; the map marker has no figure.
func grid_consistent(eng: DogEngine) -> bool:
	for idx in range(DogState.GRID_SIZE):
		var o := int(eng.state.occ_grid[idx])
		if o == 0 or o == DogState.MARKER_ID:
			continue
		var e := eng.state.get_entity(o)
		if e.is_empty() or DogState.cell_idx(int(e["x"]), int(e["y"])) != idx:
			return false
	return true


func _init() -> void:
	var eng := DogEngine.new()
	chk(eng.init_data(), "data loaded")
	for lid in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 20]:
		var lv: Dictionary = eng.data.levels_by_id[lid]
		chk(str(lv.get("script", "")) == "original", "L%d has the original script" % lid)

	# --- Level 1: start, ambush on the first figure in rows 0..32 (MOD 17:0x0000), Armitas at phase 3
	Fixture.start(eng, 1, 1337)
	var st := eng.state
	chk(st.active_enemy_slots.is_empty(), "L1 no enemy on the map at start")
	chk(at(eng, 9, 21, 36) and at(eng, 1, 20, 35) and at(eng, 8, 23, 36), "L1 Raven and units 1, 8 on formation cells")
	chk(st.own_list == [9, 10], "L1 hero list Raven, Cerano")
	eng.state.place_entity(st.get_entity(9), 21, 32)
	eng.end_turn()
	st = eng.state
	chk(st.stage == 1 and st.active_enemy_slots.size() == 3, "L1 trigger places all three groups")
	chk(at(eng, 80, 22, 23) and at(eng, 81, 22, 21) and at(eng, 86, 21, 24), "L1 EN0 and its 6 units on the MOD 17 cells")
	chk(at(eng, 90, 4, 27) and at(eng, 96, 3, 28) and grid_count(eng, 91, 99) == 6, "L1 EN1 with 6 units")
	chk(at(eng, 100, 4, 4) and at(eng, 108, 6, 4) and grid_count(eng, 101, 109) == 8, "L1 EN2 with 8 units")
	chk(st.enemy_phase == 0 and st.stseq_keys().has("stseq4"), "L1 trigger: phase 0, stseq4")
	chk(int(st.ai_targets[80]) == 9 and int(st.ai_targets[90]) == -1 and int(st.ai_targets[100]) == 100, "L1 targets: EN0 Raven, EN1 waypoint, EN2 holds")
	chk(st.ai_order == [80, 90, 100], "L1 list positions EN0..EN2")
	for i in range(3):
		eng.end_turn()
	chk(eng.state.enemy_phase == 3 and not eng.state.hero_ids_by_name.has("Armitas"), "L1 phase 3 after three more turns, no Armitas yet")
	chk(at(eng, 100, 4, 4), "L1 EN2 holds its cell")
	eng.end_turn()
	st = eng.state
	chk(st.hero_ids_by_name.has("Armitas") and int(st.get_entity(20)["faction"]) == 1, "L1 Armitas (faction 1) appears at phase 3")
	chk(int(st.ai_targets[90]) == 20 and int(st.ai_targets[100]) == 20, "L1 EN1 and EN2 turn to Armitas")

	# --- Squad sizes from the DAT member slots, placement kinds
	Fixture.start(eng, 3, 1337)
	chk(grid_count(eng, 91, 99) == 8 and grid_count(eng, 121, 129) == 5 and grid_count(eng, 151, 159) == 0, "L3 EN1 8, EN4 5 units (DAT slots)")
	chk(eng.state.ai_order == [80, 40, 90, 100, 120, 130, 140], "L3 list: EN0, Nyana, EN1, EN2, EN4..6")
	chk(int(eng.state.get_entity(40)["faction"]) == 2 and eng.state.active_enemy_slots.has(40), "L3 Nyana is computer-run (faction 2)")
	chk(int(eng.state.ai_targets[40]) == -1 and int(eng.state.ai_targets[90]) == 40, "L3 Nyana goes to the waypoint, EN1 follows her")
	# Nyana on a cell below 0x104 leaves with EN1 and its squad
	eng.state.place_entity(eng.state.get_entity(40), 3, 4)
	eng.state.ai_hostile_seen = true
	eng.levels.run_level_events_post_ai(3)
	chk(int(eng.state.get_entity(40)["x"]) == -1 and grid_count(eng, 90, 99) == 0, "L3 escape takes Nyana and EN1's whole squad off the map")
	chk(not eng.state.active_enemy_slots.has(90) and not eng.state.active_enemy_slots.has(40), "L3 escape ends their computer turns")
	chk(grid_consistent(eng), "L3 grid consistent after the escape")

	Fixture.start(eng, 7, 1337)
	chk(at(eng, 80, 14, 16) and at(eng, 81, 13, 15) and at(eng, 85, 14, 15) and at(eng, 88, 15, 16), "L7 compact 3x3 placement (DS:0x75C8)")
	Fixture.start(eng, 6, 1337)
	chk(at(eng, 110, 8, 21) and at(eng, 111, 14, 20) and at(eng, 114, 8, 22) and grid_count(eng, 111, 119) == 4, "L6 EN3 units on the MOD 17 cells")
	chk(not eng.state.active_enemy_slots.has(140), "L6 EN6 not on the list")
	Fixture.start(eng, 13, 1337)
	chk(at(eng, 90, 30, 42), "L13 EN1 on the first cell of table 0x81BE")

	# --- Level 12 values from Raven's AP
	Fixture.start(eng, 12, 1337)
	var r: int = int(eng.state.get_entity(9)["ap"])
	var e1: Dictionary = eng.state.get_entity(90)
	var e0: Dictionary = eng.state.get_entity(80)
	var e5: Dictionary = eng.state.get_entity(130)
	chk(int(e0["ap"]) == r + 1 and int(e0["vp"]) == r + 1, "L12 EN0 AP/VP r+1")
	chk(int(e1["ap"]) == r - 1 and int(e1["vp"]) == r + 1 and int(e1["squad"]["ap"]) == r - 3 and int(e1["squad"]["vp"]) == r - 6, "L12 EN1 values and squad")
	chk(int(e5["ap"]) == r - 3 and int(e5["vp"]) == r - 1 and int(e5["squad"]["vp"]) == r + 1, "L12 EN5 values and squad")
	chk(at(eng, 80, 4, 18) and grid_count(eng, 81, 89) == 0 and not eng.state.active_enemy_slots.has(80), "L12 Bardolo alone, player-controlled")

	# --- L12 -> prison sub-map in place
	eng.state.round_num = 7
	var rng_before: int = eng.state.rng.state
	eng.state.get_entity(9)["le"] = 5
	eng.state.place_entity(eng.state.get_entity(9), 11, 2)
	eng.levels.run_level_events_post_ai(12)
	st = eng.state
	chk(st.level == 20 and st.submap_20 and st.campaign_level() == 12 and st.stage2 == 1, "sub-map: level 20, campaign level 12")
	chk(st.round_num == 7 and st.rng.state == rng_before and int(st.get_entity(9)["le"]) == 5, "sub-map keeps round, RNG and LE")
	chk(at(eng, 9, 16, 33) and grid_count(eng, 1, 9) == 0, "sub-map Raven alone at (16,33)")
	chk(at(eng, 50, 26, 14) and int(st.get_entity(50)["faction"]) == 0 and grid_count(eng, 51, 59) == 0, "sub-map Xhor alone, faction 0")
	chk(at(eng, 80, 18, 33) and at(eng, 90, 36, 7) and grid_count(eng, 91, 99) == 6, "sub-map Bardolo and EN1 with 6 units")
	chk(st.active_enemy_slots == [90, 100, 110, 120, 130], "sub-map list EN1..EN5")
	chk(int(st.get_entity(90)["ap"]) == r - 1, "sub-map keeps the L12 values")
	chk(grid_consistent(eng), "sub-map grid consistent")
	eng.state.place_entity(eng.state.get_entity(9), 37, 32)
	eng.state.place_entity(eng.state.get_entity(50), 36, 32)
	eng.levels.run_level_events_post_ai(12)
	chk(eng.state.level_won, "sub-map: Raven and Xhor at the gate win")

	# --- Carry-over (MOD 15:0x0000)
	eng.start_level(1)
	chk(grid_count(eng, 1, 9) == 0 and (eng.state.get_entity(10)["unit_ids"] as Array).is_empty(), "a mission without recruiting: heroes without units")
	Fixture.start(eng, 1, 1337, false, 450)
	chk(eng.state.gold == 450, "starting_gold")
	eng.state.get_entity(9)["le"] = 4
	eng.state.get_entity(9)["acted"] = 1
	eng.state.get_entity(9)["tactic"] = 2
	eng.state.get_entity(10)["le"] = 0
	Fixture.start(eng, 2, 1337, true)
	var rv: Dictionary = eng.state.get_entity(9)
	chk(int(rv["le"]) == 9 and int(rv["acted"]) == 0 and int(rv["tactic"]) == 2, "carry: LE 9, acted 0, tactic kept")
	chk(eng.state.gold == 450, "carry keeps gold")
	chk(eng.state.get_entity(10).is_empty() and eng.state.benched_heroes.has("Cerano"), "carry: dead Cerano stays off the map")
	Fixture.start(eng, 3, 1337, true)
	chk(eng.state.benched_heroes.has("Cerano") and int(eng.state.benched_heroes["Cerano"]["le"]) == 0, "carry: benched hero kept for later levels")

	# --- Floods (MOD 28)
	Fixture.start(eng, 5, 1337)
	var fl5b: Dictionary = eng.state.flood_cursors["floodl5b.tab"]
	eng.state.round_num = 3
	eng.levels.run_level_events_post_ai(5)
	chk(int(fl5b["pos"]) == 0 and int(eng.state.flood_cursors["floodl5b.tab"]["steps"]) == 8, "L5 floodl5b starts after round 3")
	eng.state.round_num = 4
	eng.levels.run_level_events_post_ai(5)
	chk(int(eng.state.flood_cursors["floodl5b.tab"]["pos"]) == 8, "L5 floodl5b 8 records per turn")
	Fixture.start(eng, 6, 1337)
	eng.state.place_entity(eng.state.get_entity(9), 22, 7)
	eng.levels.run_level_events_post_ai(6)
	chk(eng.state.flood_stage == 1 and bool(eng.state.flood_cursors["floodl6a.tab"]["done"]), "L6 dam: whole floodl6a at once")
	Fixture.start(eng, 10, 1337)
	eng.state.place_entity(eng.state.get_entity(9), 48, 4)
	eng.levels.check_on_move_triggers(eng.state.get_entity(9), 48, 4)
	chk(int(eng.state.flood_cursors["floodl10.tab"]["pos"]) == 1, "L10 first lava wave at once")
	chk(eng.state.active_enemy_slots.has(110) and eng.state.active_enemy_slots.has(140), "L10 EN3..EN6 spawned")

	# --- Fog (MOD 20:0x0ED8)
	Fixture.start(eng, 7, 1337)
	st = eng.state
	var raven7: Dictionary = st.get_entity(9)
	chk(st.fog_enabled and st.fog_tile == st.get_tile(2, 2), "L7 fog tile from (2,2)")
	chk(not st.is_fogged(int(raven7["x"]), int(raven7["y"])), "L7 Raven's cell visible")
	var far := Vector2i(-1, -1)
	for idx in range(DogState.GRID_SIZE):
		if st.fog_mask[idx] != 0:
			far = DogState.idx_to_xy(idx)
			break
	chk(far.x >= 0, "L7 fogged cells exist")
	var fidx: int = DogState.cell_idx(far.x, far.y)
	chk(st.movement_tile_idx(fidx, 0) == st.fog_tile and st.movement_tile_idx(fidx, 2) == int(st.map_grid[fidx]), "fog: faction 0 pays the fog tile, others the true tile")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(st.to_dict()))
	var st2 := DogState.new()
	st2.from_dict(saved)
	chk(st2.fog_mask == st.fog_mask and st2.ai_order == st.ai_order and st2.level_script == "original" and st2.own_list == st.own_list, "state round trip keeps fog, list and script")

	# --- Computer player
	Fixture.start(eng, 4, 1337)
	chk(eng.state.ai_order[1] == 40 and eng.state.active_enemy_slots.has(40), "L4 Nyana in list position 1")
	chk(eng.ai.first_spell(eng.state.get_entity(80)) == Vector2i(3, 2), "first spell of mask 0x80: spell 3 ST 2")
	# Heilen without need casts nothing
	Fixture.start(eng, 8, 1337)
	var hl: Dictionary = eng.state.get_entity(150)
	hl["spell_mask"] = 0x4
	hl["mp"] = 10
	hl["acted"] = 0
	eng.ai.ai_cast_spell(hl, {"all": [], "leaders": []})
	chk(int(hl["acted"]) == 0 and int(hl["mp"]) == 10, "Heilen without need: no cast")
	# Mode 3 never marches
	Fixture.start(eng, 6, 1337)
	var m3: Dictionary = eng.state.get_entity(110)
	var m3pos := Vector2i(int(m3["x"]), int(m3["y"]))
	eng.state.ai_targets[110] = 9
	eng.ai.run_leader(m3)
	chk(Vector2i(int(m3["x"]), int(m3["y"])) == m3pos, "mode 3 leader without hostiles stays")
	# Re-activation leaves no stale grid entries
	Fixture.start(eng, 2, 1337)
	eng.armies.activate_enemy_slot(4, 16, 31)
	eng.armies.activate_enemy_slot(4, 20, 20)
	chk(grid_count(eng, 120, 130) == 1 + (eng.state.get_entity(120)["unit_ids"] as Array).size() and grid_consistent(eng), "re-activation: no stale figures")

	# --- Level 16 waves with fresh records
	Fixture.start(eng, 16, 1337)
	eng.levels.run_level_events_post_ai(16)
	chk(eng.state.stage2 == 1 and int(eng.state.get_entity(130)["le"]) == 9 and grid_count(eng, 131, 139) == int(eng.data.enl16_waves["1"]["leaders"][0]["squad_count"]), "L16 wave 1 with its DAT squad")
	chk(at(eng, 130, 5, 10), "L16 wave leader on table 0x84BC")
	chk(grid_consistent(eng), "L16 grid consistent")

	# --- Player tactics (MOD 23:0x006C): a unit away from its formation cell moves back
	Fixture.start(eng, 1, 1337)
	var rvn: Dictionary = eng.state.get_entity(9)
	rvn["tactic"] = 1
	eng.state.place_entity(eng.state.get_entity(1), 22, 39)
	eng.ai.run_player_tactics()
	var u1: Dictionary = eng.state.get_entity(1)
	var d0 := Vector2i(22, 39) - Vector2i(20, 35)
	var d1 := Vector2i(int(u1["x"]), int(u1["y"])) - Vector2i(20, 35)
	chk(d1.length_squared() < d0.length_squared(), "tactics: unit moves toward its formation cell")

	# --- Level 15: a fallen monk leader returns twice (MOD 29:0x05E4)
	Fixture.start(eng, 15, 1337)
	eng.state.place_entity(eng.state.get_entity(9), int(eng.state.get_entity(9)["x"]), 30)
	eng.levels.run_level_events_pre_ai(15)
	chk(eng.state.stage2 == 1 and at(eng, 90, 20, 49) and at(eng, 80, 14, 55), "L15 EN1 from table 0x837E, EN0 alone at (14,55)")
	var m1: Dictionary = eng.state.get_entity(90)
	var ap0: int = int(m1["ap"])
	m1["le"] = 0
	Fixture.kill(eng, 90)
	eng.levels.run_level_events_pre_ai(15)
	m1 = eng.state.get_entity(90)
	chk(str(m1["name"]) == "Todesmönch" and int(m1["ap"]) == ap0 + 1 and int(m1["le"]) == 9 and int(m1["spell_mask"]) == 6 and eng.state.active_enemy_slots.has(90), "L15 EN1 returns as Todesmönch")
	m1["le"] = 0
	Fixture.kill(eng, 90)
	eng.levels.run_level_events_pre_ai(15)
	chk(str(eng.state.get_entity(90)["name"]) == "Höllenmönch" and int(eng.state.get_entity(90)["portrait_id"]) == 0x92, "L15 EN1 returns as Höllenmönch")
	eng.state.get_entity(90)["le"] = 0
	Fixture.kill(eng, 90)
	eng.levels.run_level_events_pre_ai(15)
	chk(int(eng.state.get_entity(90)["le"]) == 0, "L15 no third return")
	chk(grid_consistent(eng), "L15 grid consistent")

	# --- The second group of level 14 comes in computer phase 2; the count goes on from level 13
	Fixture.start(eng, 13, 1337)
	eng.state.enemy_phase = 0
	eng.levels.win("test")
	Fixture.start(eng, 14, 1337, true)
	var phase14: int = eng.state.enemy_phase
	while eng.state.enemy_phase < 2 and not eng.levels.ended():
		eng.end_turn()
	chk(not eng.state.active_enemy_slots.has(90) and phase14 < 2, "L14 no second group before phase 2 (began at %d)" % phase14)
	eng.levels.run_level_events_pre_ai(14)
	chk([90, 100, 110, 140].all(func(id: int) -> bool: return int(eng.state.get_entity(id)["x"]) > 0), "L14 EN1, EN2, EN3, EN6 at phase 2")
	Fixture.start(eng, 13, 1337)
	eng.state.enemy_phase = 5
	eng.levels.win("test")
	Fixture.start(eng, 14, 1337, true)
	chk(eng.state.enemy_phase >= 5, "L14 takes over the count of level 13 (%d): then the group never comes" % eng.state.enemy_phase)

	# --- A hero on the must-survive list who fell in an earlier mission: the next death loses the battle
	Fixture.start(eng, 1, 1337)
	eng.state.get_entity(10)["le"] = 0
	eng.levels.win("test")
	Fixture.start(eng, 2, 1337, true)
	eng.state.must_survive = ["Raven", "Cerano"]
	chk(not eng.state.game_over, "the mission begins")
	eng.armies.activate_enemy_slot(0, 10, 10)
	Fixture.kill(eng, 80)
	chk(eng.state.game_over and eng.state.lose_reason == "Cerano died", "the next death on the map ends it (%s)" % eng.state.lose_reason)

	# --- Every level runs turns with a consistent grid
	for lid in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 20]:
		Fixture.start(eng, lid, 1337)
		for _t in range(6):
			if eng.state.level_won or eng.state.game_over:
				break
			eng.end_turn()
		chk(grid_consistent(eng), "L%d six turns, grid consistent" % lid)

	print("LEVELS FIDELITY SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)
