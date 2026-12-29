## Regression tests for the unit rules against DOG.EXE: spell masks, tile table, CMTAB movement,
## equipment MP, round start, status flags, combat values, mission 2 ghouls, spell factions,
## command radius, rand()/random(n), berserk and post-move attacks, recruitment, boss drops.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")
const DogDataScript := preload("res://src/dog/DogData.gd")

var passed: int = 0
var failed: int = 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: " + msg)


func _init() -> void:
	var eng := DogEngine.new()
	_check(eng.init_data(), "data loads")
	_test_data(eng)
	_test_rng(eng)
	_test_cmtab_movement(eng)
	_test_command_radius(eng)
	_test_equipment_mp(eng)
	_test_round_start(eng)
	_test_combat_values(eng)
	_test_fights(eng)
	_test_ghoul(eng)
	_test_spell_factions(eng)
	_test_berserk_and_post_move(eng)
	_test_recruitment(eng)
	_test_boss_drops(eng)
	_test_party_bag(eng)
	_test_event_list(eng)
	_test_promotion_in_turn(eng)
	_test_spell_window_rules(eng)
	print("RULES FIDELITY SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


# --- helpers ------------------------------------------------------------------

## Clears the board of a started level: every entity off the grid, all tiles set to one raw tile.
func _blank_board(eng: DogEngine, raw_tile: int) -> void:
	var st: DogState = eng.state
	st.map_w = 64
	st.map_h = 65
	st.map_grid.fill(raw_tile)
	for k in st.entities.keys():
		st.remove_entity_from_grid(int(k))
	st.occ_grid.fill(0)


## A raw tile that costs 256 for the given move type on the current level.
func _open_tile(eng: DogEngine, mtype: int) -> int:
	for r in range(256):
		if eng.data.tile_move_cost(eng.state.level, r, mtype) == 256:
			return r
	return -1


## Brute-force CMTAB walk, one path at a time (MOD 22:0x020C), for comparison with the engine.
func _reference_reach(eng: DogEngine, eid: int) -> Dictionary:
	var st: DogState = eng.state
	var ent: Dictionary = st.get_entity(eid)
	var bw: int = eng.rules.get_entity_bw(ent)
	var mtype: int = eng.rules.get_entity_move_type(ent)
	var start: int = DogState.cell_idx(int(ent["x"]), int(ent["y"]))
	var out := {}
	for code_v in eng.data.cmtab_paths:
		var code: int = int(code_v)
		var idx: int = start
		var budget: int = bw << 8
		for k in range(bw):
			var d: int = (code >> (2 * k)) & 3
			var nidx: int = idx + [-64, 1, 64, -1][d]
			if nidx < 0 or nidx >= DogState.GRID_SIZE:
				break
			var occ: int = int(st.occ_grid[nidx])
			if occ != 0 and st.is_hostile(ent, st.get_entity(occ)):
				break
			var cost: int = eng.data.tile_move_cost(st.level, int(st.map_grid[nidx]), mtype)
			if budget - cost < 0:
				break
			budget -= cost
			idx = nidx
			out[idx] = true
	return out


# --- tests --------------------------------------------------------------------

func _test_data(eng: DogEngine) -> void:
	_check(eng.data.tile_table.size() == 391, "tile table has 391 entries")
	_check(str(eng.data.tile_table[390]["name"]).begins_with("H") and int(eng.data.tile_table[390]["foot"]["cost"]) == 768, "tile 390 is the Hügel entry (foot 768)")
	_check(int(eng.data.tile_table[388]["foot"]["cost"]) == 3000, "tile 388 (Wand) is impassable")
	var lfc10: Array = eng.data.lfc_tables.get("10", [])
	_check(lfc10.size() > 26 and int(lfc10[26]) == 390, "L10 raw tile 26 maps to tile 390")
	_check(int(eng.data.tile_entry(10, 26)["id"]) == 390, "tile_entry resolves L10 raw 26 to entry 390")
	_check(eng.data.tile_entry(99, 999).is_empty(), "tile index outside the table gives no invented entry")
	_check(eng.data.tile_move_cost(99, 999, 0) == 3000, "tile index outside the table is impassable")
	_check(eng.data.cmtab_paths.size() == 1400, "CMTAB.DAT has 1400 paths")
	# Spell mask: spells 0..13 two bits, 14..17 one bit (bits 28..31)
	_check(DogDataScript.spell_max_st(3 << 26, 13) == 3, "spell 13 uses bits 26..27")
	_check(DogDataScript.spell_max_st(1 << 28, 14) == 1, "spell 14 uses bit 28")
	_check(DogDataScript.spell_max_st(1 << 29, 15) == 1 and DogDataScript.spell_max_st(1 << 29, 14) == 0, "spell 15 uses bit 29 only")
	_check(DogDataScript.spell_max_st(1 << 31, 17) == 1, "spell 17 uses bit 31")
	_check(eng.leader_spell_max_st({"spell_mask": 0xC0000000}, 16) == 1 and eng.leader_spell_max_st({"spell_mask": 0xC0000000}, 17) == 1, "leader_spell_max_st decodes bits 30/31 as spells 16/17")
	var c6: Dictionary = eng.data.classes[6]
	var mask6: int = str(c6["spell_mask_hex"]).hex_to_int()
	var ids6: Array = []
	for sid in range(18):
		if DogDataScript.spell_max_st(mask6, sid) > 0:
			ids6.append(sid)
	_check(ids6.has(17) and not ids6.has(15), "class 6 spell mask grants spell 17 (bit 31), not 15")


func _test_rng(eng: DogEngine) -> void:
	var st := DogState.new()
	st.rng.seed = 1
	var seq: Array = [st.rng.rand(), st.rng.rand(), st.rng.rand(), st.rng.rand()]
	_check(seq == [41, 18467, 6334, 26500], "rand() after srand(1) gives 41, 18467, 6334, 26500 (got %s)" % str(seq))
	st.rng.seed = 7
	var saw_top := false
	var in_range := true
	for i in range(3000):
		var r: int = st.rand_int(2)
		if r == 2:
			saw_top = true
		if r < 0 or r > 2:
			in_range = false
	_check(in_range and saw_top, "random(n) is inclusive: random(2) returns 0..2")
	_check(st.rand_int(0) == 0 and st.rand_int(-5) == 0, "random(n <= 0) is 0")
	# Save/load keeps the sequence
	st.rng.seed = 12345
	st.rand_int(100)
	var saved: Variant = JSON.parse_string(JSON.stringify(st.to_dict()))
	var expect: Array = [st.rand_int(200), st.rand_int(200), st.rand_int(1000)]
	var st2 := DogState.new()
	st2.from_dict(saved)
	var got: Array = [st2.rand_int(200), st2.rand_int(200), st2.rand_int(1000)]
	_check(got == expect, "RNG state survives a JSON save/load (%s vs %s)" % [str(got), str(expect)])


func _test_cmtab_movement(eng: DogEngine) -> void:
	Fixture.start(eng, 1, 1337)
	var tile: int = _open_tile(eng, int(eng.state.get_entity(9)["move_type"]))
	_check(tile >= 0, "found an open tile")
	_blank_board(eng, tile)
	var raven: Dictionary = eng.state.get_entity(9)
	raven["bw"] = 7
	raven["acted"] = 0
	eng.state.place_entity(raven, 30, 20)
	var reach: Array = eng.reachable_cells(9)
	_check(reach.has(Vector2i(30, 13)), "BW 7: seven steps north reachable")
	_check(not reach.has(Vector2i(30, 27)), "BW 7: seven steps south is not a CMTAB.DAT path end (MOD 22:0x020C)")
	_check(reach.size() == 111, "BW 7 open field: 111 CMTAB cells (got %d)" % reach.size())
	raven["bw"] = 8
	reach = eng.reachable_cells(9)
	_check(not reach.has(Vector2i(30, 28)) and not reach.has(Vector2i(29, 27)) and reach.has(Vector2i(30, 12)), "BW 8: (0,+8), (-1,+7) missing, (0,-8) reachable")
	_check(reach.size() == 140, "BW 8 open field: 140 cells besides the start (got %d)" % reach.size())

	# Real map with obstacles and other units: engine == one-path-at-a-time reference
	for lvl in [1, 4, 10]:
		Fixture.start(eng, lvl, 1337)
		for hid_v in eng.state.hero_ids_by_name.values():
			var hid: int = int(hid_v)
			var h: Dictionary = eng.state.get_entity(hid)
			if h.is_empty() or int(h.get("x", -1)) < 0:
				continue
			var ref: Dictionary = _reference_reach(eng, hid)
			var expect := {}
			for k in ref:
				var xy: Vector2i = DogState.idx_to_xy(int(k))
				if eng.state.in_bounds(xy.x, xy.y) and eng.state.get_occ(xy.x, xy.y) == 0:
					expect[xy] = true
			var got := {}
			for c_v in eng.reachable_cells(hid):
				got[c_v] = true
			_check(got.size() == expect.size() and got.keys().all(func(c): return expect.has(c)), "L%d hero %d reach equals the per-path CMTAB walk (%d vs %d)" % [lvl, hid, got.size(), expect.size()])
			# The animated path is a CMTAB prefix that ends at the target
			if not got.is_empty():
				var tgt: Vector2i = got.keys()[got.size() - 1]
				var path: Array = eng.rules.find_move_path(hid, int(h["x"]), int(h["y"]), tgt.x, tgt.y)
				var ok: bool = path.size() >= 2 and path[0] == [int(h["x"]), int(h["y"])] and path[path.size() - 1] == [tgt.x, tgt.y]
				for i in range(1, path.size()):
					var a: Array = path[i - 1]
					var b: Array = path[i]
					if abs(int(a[0]) - int(b[0])) + abs(int(a[1]) - int(b[1])) != 1:
						ok = false
				_check(ok, "L%d hero %d move path is a chain of single steps from start to target" % [lvl, hid])

	# Path choice: the first CMTAB path that reaches the target (MOD 22:0x0928)
	Fixture.start(eng, 1, 1337)
	_blank_board(eng, tile)
	raven = eng.state.get_entity(9)
	raven["bw"] = 6
	eng.state.place_entity(raven, 30, 20)
	var target := Vector2i(32, 21)
	var first_code: int = -1
	for code_v in eng.data.cmtab_paths:
		var code: int = int(code_v)
		var p := Vector2i(30, 20)
		for k in range(8):
			var d: int = (code >> (2 * k)) & 3
			p += [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)][d]
			if p == target:
				first_code = code
				break
		if first_code != -1:
			break
	var path2: Array = eng.rules.find_move_path(9, 30, 20, target.x, target.y)
	var walk := Vector2i(30, 20)
	var matches: bool = first_code != -1
	for i in range(1, path2.size()):
		var d2: int = (first_code >> (2 * (i - 1))) & 3
		walk += [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)][d2]
		if [walk.x, walk.y] != path2[i]:
			matches = false
	_check(matches and walk == target, "move path follows the first CMTAB path reaching the target")


func _test_command_radius(eng: DogEngine) -> void:
	Fixture.start(eng, 1, 1337)
	var raven: Dictionary = eng.state.get_entity(9)
	eng.state.place_entity(raven, 15, 20)
	raven["equip_slots"] = [0, 0, 0]
	Fixture.equipment_pass(eng, 9)
	raven["bb_or_ai"] = 2
	_check(eng.command_radius(raven) == 2, "faction 0 radius = BB")
	_check(eng.in_command_radius(raven, 15, 22) and not eng.in_command_radius(raven, 15, 23), "BB 2: distance 2 in range, 3 not")
	Fixture.equip(eng, 9, 1, 8)
	_check(eng.state.radius_raised == {9: 1} and int(raven["bb_or_ai"]) == 3 and eng.command_radius(raven) == 4, "Nachtschwert: BB + 1 and holder radius + 1 (MOD 21:0x0170)")
	_check(eng.in_command_radius(raven, 17, 22) and not eng.in_command_radius(raven, 18, 22), "Nachtschwert holder: distance 4 in range, 5 not")
	Fixture.equip(eng, 9, 1, 0)
	# No clamp to 1: an enemy leader with BW + rank - 2 = 0 commands only its own cell
	var en: Dictionary = eng.state.get_entity(80)
	en["faction"] = 2
	en["le"] = 9
	en["bw"] = 1
	en["rank"] = 1
	en["equip_slots"] = [0, 0, 0]
	eng.state.place_entity(en, 10, 10)
	_check(eng.command_radius(en) == 0, "enemy radius BW + rank - 2 = 0")
	_check(eng.in_command_radius(en, 10, 10) and not eng.in_command_radius(en, 11, 10), "radius 0: only the leader's cell")
	# Border tests of ShowRange
	raven["bb_or_ai"] = 3
	eng.state.place_entity(raven, 2, 10)
	_check(not eng.in_command_radius(raven, 1, 9), "leader at x=2: no up-left quarter (x-1 > 1 test)")
	_check(not eng.in_command_radius(raven, 1, 11), "leader at x=2: column 1 is outside the down-left quarter (x-i > 1)")
	eng.state.place_entity(raven, 3, 10)
	_check(eng.in_command_radius(raven, 2, 9), "leader at x=3: up-left quarter marked")
	eng.state.place_entity(raven, 10, 3)
	_check(not eng.in_command_radius(raven, 10, 1) and eng.in_command_radius(raven, 10, 2), "rows above y-j > 1 are never marked")
	_test_squad_bonus(eng)


## A+/V+ of the leader count for a squad unit only inside his command radius and while he lives.
func _test_squad_bonus(eng: DogEngine) -> void:
	for case in [["next to the leader", 11, 9, true], ["outside the radius", 25, 9, false], ["when the leader is dead", 11, 0, false]]:
		Fixture.start(eng, 1, 1337)
		var st: DogState = eng.state
		var raven: Dictionary = st.get_entity(9)
		var unit: Dictionary = st.get_entity(int((raven["unit_ids"] as Array)[0]))
		eng.armies.activate_enemy_slot(0, 40, 10)
		st.place_entity(raven, 10, 20)
		st.place_entity(unit, int(case[1]), 20)
		st.place_entity(st.get_entity(80), int(case[1]) + 1, 20)
		raven["le"] = int(case[2])
		raven["a_plus"] = 50
		raven["v_plus"] = 30
		var res: Dictionary = eng.attack(int(unit["id"]), 80)
		var squad: Dictionary = raven["squad"]
		var bonus := Vector2i(50, 30) if case[3] else Vector2i.ZERO
		var rest: int = int(res["atk_ap"]) - int(squad["ap"]) - bonus.x - eng.rules.terrain_mod(unit, int(case[1]), 20)
		_check(bool(res["ok"]) and int(res["atk_vp"]) == int(squad["vp"]) + bonus.y and rest >= 0 and rest <= 2 and bool(res["att_in_command"]) == case[3],
			"A squad unit %s fights %s the leader's A+/V+ (AP %d, VP %d)" % [case[0], "with" if case[3] else "without", int(res["atk_ap"]), int(res["atk_vp"])])


## The equipment pass (MOD 03:0x15B8) works once per mission on the current MP, slots 0 and 1 in order.
func _test_equipment_mp(eng: DogEngine) -> void:
	for case in [
		# slots, rank, MP before -> MP after
		[[12, 0, 0], 1, 6, 12, "Magierune doubles the MP"],
		[[12, 0, 7], 1, 6, 12, "slot 2 is storage only"],
		[[7, 0, 0], 2, 0, 0, "Magieschwert adds nothing while MP == 0"],
		[[7, 0, 0], 2, 3, 7, "Magieschwert: MP + 2 x rank"],
		[[12, 10, 0], 1, 3, 2, "slots act in order: Magierune then Magieharpune (3 * 2 - 4 = 2)"],
		[[10, 0, 0], 1, 3, 0, "Magieharpune: MP - 4, not below 0"],
		[[5, 0, 0], 1, 2, 3, "Feuerstab: MP + rank"],
	]:
		Fixture.start(eng, 1)
		var l: Dictionary = eng.state.get_entity(10)
		l["rank"] = case[1]
		l["max_mp"] = 6
		l["mp"] = case[2]
		l["equip_slots"] = case[0]
		Fixture.equipment_pass(eng, 10)
		_check(int(l["mp"]) == case[3], "%s (%d -> %d)" % [case[4], case[2], int(l["mp"])])

	# Feuerstab MV + 1, taken back by the next pass
	Fixture.start(eng, 1)
	var c: Dictionary = eng.state.get_entity(10)
	c["max_mp"] = 6
	var mv: int = int(c["mv"])
	Fixture.equip(eng, 10, 0, 5)
	_check(int(c["mv"]) == mv + 1 and eng.state.mv_raised == {10: 1}, "Feuerstab: MV + 1")
	Fixture.equip(eng, 10, 0, 0)
	_check(int(c["mv"]) == mv and eng.state.mv_raised.is_empty(), "the next pass takes the raise back")
	# A promotion replaces MP and MV by the class values
	Fixture.equip(eng, 10, 0, 5)
	c["xp"] = int(c["xp_threshold"])
	var cls: Dictionary = eng.data.get_promo_class(int(c["next_classes"][0]))
	eng.state.promotion_queue = [10]
	eng.promote_leader(10, 0)
	_check(int(c["mp"]) == int(cls["mp"]) and int(c["mv"]) == int(cls["mv"]), "promotion: the class values replace MP and MV")


func _test_round_start(eng: DogEngine) -> void:
	Fixture.start(eng, 1, 1337)
	var st: DogState = eng.state
	var raven: Dictionary = st.get_entity(9)
	var cer: Dictionary = st.get_entity(10)
	# Status flags
	var units: Array = raven["unit_ids"]
	var u0: Dictionary = st.get_entity(int(units[0]))
	var u1: Dictionary = st.get_entity(int(units[1]))
	var u2: Dictionary = st.get_entity(int(units[2]))
	var u3: Dictionary = st.get_entity(int(units[3]))
	u0["flags"] = 3
	u0["acted"] = 1
	u1["flags"] = 3
	u1["acted"] = 0
	u2["flags"] = 2
	u2["acted"] = 0
	u3["flags"] = 0
	u3["acted"] = 1
	cer["flags"] = 0x80
	cer["acted"] = 0
	eng.rules.round_start_effects()
	_check(int(u0["flags"]) == 0 and int(u0["acted"]) == 1, "odd flags -> 0, acted kept (1)")
	_check(int(u1["flags"]) == 0 and int(u1["acted"]) == 0, "odd flags -> 0, acted kept (0)")
	_check(int(u2["flags"]) == 1 and int(u2["acted"]) == 1, "even flags -> flags - 1 and acted 1")
	_check(int(u3["acted"]) == 0, "flags 0 -> acted 0")
	_check(int(cer["flags"]) == 0x7F and int(cer["acted"]) == 1, "Schild 0x80 -> 0x7F and acted 1")
	# Unit next to its own leader regains 2 LE
	var tile: int = _open_tile(eng, 0)
	_blank_board(eng, tile)
	st.place_entity(raven, 20, 20)
	st.place_entity(u0, 21, 20)
	st.place_entity(u1, 23, 20)
	u0["le"] = 5
	u1["le"] = 5
	u0["flags"] = 0
	u1["flags"] = 0
	eng.rules.round_start_effects()
	_check(int(u0["le"]) == 7 and int(u1["le"]) == 5, "unit next to its leader +2 LE, others unchanged")
	# Round-start items for faction-0 leaders
	st.place_entity(cer, 30, 30)
	cer["max_mp"] = 10
	cer["mp"] = 5
	cer["le"] = 9
	cer["flags"] = 0
	cer["equip_slots"] = [11, 13, 0]
	eng.rules.round_start_effects()
	_check(int(cer["mp"]) == 8, "Blitzstab +1 and Höllenstab +2 MP (5 -> 8)")
	cer["mp"] = 10
	eng.rules.round_start_effects()
	_check(int(cer["mp"]) == 10, "round-start MP capped at max MP")
	cer["equip_slots"] = [0, 0, 11]
	cer["mp"] = 5
	eng.rules.round_start_effects()
	_check(int(cer["mp"]) == 5, "slot 2 items have no round-start effect")
	cer["equip_slots"] = [12, 0, 0]
	cer["le"] = 3
	eng.rules.round_start_effects()
	_check(int(cer["le"]) == 2, "Magierune -1 LE per round")
	var en: Dictionary = st.get_entity(80)
	en["faction"] = 2
	en["le"] = 3
	en["flags"] = 0
	en["equip_slots"] = [12, 0, 0]
	st.place_entity(en, 40, 40)
	cer["le"] = 1
	st.must_survive = []
	eng.rules.round_start_effects()
	_check(int(cer["le"]) == 0 and int(cer["x"]) == -1, "Magierune at LE 1 kills and removes the leader")
	_check(int(en["le"]) == 3, "round-start items act on faction-0 leaders only")


func _test_combat_values(eng: DogEngine) -> void:
	Fixture.start(eng, 1, 1337)
	var st: DogState = eng.state
	var tile: int = _open_tile(eng, 0)
	_blank_board(eng, tile)
	var raven: Dictionary = st.get_entity(9)
	var en: Dictionary = st.get_entity(80)
	en["faction"] = 2
	en["le"] = 9
	st.place_entity(raven, 20, 20)
	st.place_entity(en, 21, 20)
	var snap_r: Dictionary = raven.duplicate(true)
	var snap_e: Dictionary = en.duplicate(true)
	st.rng.seed = 99
	raven["acted"] = 0
	var a: Dictionary = eng.attack(9, 80)
	var ap0: int = int(a.get("atk_ap", -1))
	var vp0: int = int(a.get("def_vp", -1))
	var vp1: int = int(a.get("atk_vp", -1))
	# Same fight with Schild flags on both sides gives the same values
	for k in snap_r:
		raven[k] = snap_r[k]
	for k in snap_e:
		en[k] = snap_e[k]
	st.place_entity(raven, 20, 20)
	st.place_entity(en, 21, 20)
	raven["flags"] = 0x83
	en["flags"] = 0x85
	st.rng.seed = 99
	var b: Dictionary = eng.attack(9, 80)
	_check(bool(a.get("ok", false)) and bool(b.get("ok", false)), "attacks ok")
	_check(int(b["atk_ap"]) == ap0 and int(b["def_vp"]) == vp0 and int(b["atk_vp"]) == vp1, "Schild flags do not change battle values (MOD 02:0x14CA)")


## Fights calculated with DOG.EXE's own code (MOD 02): the same start and random numbers, the same losses.
func _test_fights(eng: DogEngine) -> void:
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/reference_fights.json"))
	var fields: Array = ref["fields"]
	var wrong: Array = []
	for row in ref["fights"]:
		var setup := {}
		for i in range(8):
			setup[fields[i]] = int(row[i])
		var rng := DogState.ExeRandom.new()
		rng.state = int(row[8])
		var fight := DogBattle.new(setup, func() -> int:
			var r: int = rng.rand()
			while r > 100:
				r = rng.rand()
			return r & 1)
		fight.run()
		if setup["left_le"] - fight.left_le != int(row[9]) or setup["right_le"] - fight.right_le != int(row[10]):
			wrong.append(row)
	_check(wrong.is_empty(), "%d of %d reference fights differ: %s" % [wrong.size(), (ref["fights"] as Array).size(), str(wrong.slice(0, 2))])

	# An attack reports the fight, and the battle screen's replay of it ends with the same LE
	Fixture.start(eng, 1, 99)
	var raven: Dictionary = eng.state.get_entity(9)
	eng.armies.activate_enemy_slot(0, 10, 10)
	eng.state.place_entity(eng.state.get_entity(80), int(raven["x"]) + 1, int(raven["y"]))
	var res: Dictionary = eng.attack(9, 80)
	var rec: Dictionary = res["fight"]
	var coins: Array = (rec["coins"] as Array).duplicate()
	var replay := DogBattle.new(rec["setup"], func() -> int: return coins.pop_front())
	replay.run()
	_check(coins.is_empty() and replay.left_le == int(rec["left_le"]) and replay.right_le == int(rec["right_le"]), "the replay uses up the coins and keeps the LE")
	_check(not rec["att_left"] and int(raven["le"]) == int(rec["right_le"]) and int(eng.state.get_entity(80)["le"]) == int(rec["left_le"]), "Raven fights on the right, the enemy on the left")


func _test_ghoul(eng: DogEngine) -> void:
	Fixture.start(eng, 2, 1337)
	var st: DogState = eng.state
	var tile: int = _open_tile(eng, 0)
	_blank_board(eng, tile)
	st.must_survive = []
	eng.armies.activate_enemy_slot(0, 20, 20, false)
	var gl: Dictionary = st.get_entity(80)
	gl["ap"] = 0
	gl["vp"] = 40
	gl["equip_ap_bonus"] = 0
	gl["acted"] = 0
	gl["unit_ids"] = []
	var raven: Dictionary = st.get_entity(9)
	var vid: int = int(raven["unit_ids"][0])
	var victim: Dictionary = st.get_entity(vid)
	victim["le"] = 9
	st.place_entity(victim, 21, 20)
	var r: Dictionary = eng.attack(80, vid, true)
	_check(bool(r.get("ok", false)), "ghoul attack ok")
	_check(int(victim["le"]) == 0 and not (raven["unit_ids"] as Array).has(vid), "ghoul leader's opponent dies outright (MOD 26:0x1048)")
	var spawned: int = st.get_occ(21, 20)
	var gu: Dictionary = st.get_entity(spawned)
	_check(spawned == 81 and int(gu.get("owner_id", -1)) == 80 and int(gu.get("le", 0)) == 9 and int(gu.get("acted", 0)) == 1, "ghoul unit (first free slot) rises on the victim's cell (MOD 26:0x12E2)")
	# Leader victim too
	var cer: Dictionary = st.get_entity(10)
	cer["le"] = 9
	st.place_entity(cer, 20, 21)
	gl["acted"] = 0
	eng.attack(80, 10, true)
	_check(int(cer["le"]) == 0 and int(cer["x"]) == -1, "a leader fighting a ghoul leader dies as well")


func _test_spell_factions(eng: DogEngine) -> void:
	Fixture.start(eng, 1, 1337)
	var st: DogState = eng.state
	var tile: int = _open_tile(eng, 0)
	_blank_board(eng, tile)
	var caster: Dictionary = st.get_entity(80)
	caster["faction"] = 2
	caster["le"] = 9
	caster["mp"] = 50
	caster["acted"] = 0
	caster["spell_mask"] = (3 << 2) | (3 << 22) | (1 << 30)  # Heilen ST3, Schild ST3, Zeit
	st.place_entity(caster, 10, 10)
	var raven: Dictionary = st.get_entity(9)
	var pu: Dictionary = st.get_entity(int(raven["unit_ids"][0]))
	var en2: Dictionary = st.get_entity(90)
	en2["faction"] = 2
	en2["le"] = 5
	en2["mv"] = 0
	st.place_entity(pu, 20, 20)
	st.place_entity(en2, 21, 20)
	pu["le"] = 4
	eng.rules.cast(80, 1, 1, 20, 20)
	_check(int(pu["le"]) == 7, "enemy-cast Heilen heals the player unit (faction < 2)")
	_check(int(en2["le"]) == 5, "enemy-cast Heilen does not heal a faction-2 target")
	caster["acted"] = 0
	pu["flags"] = 0
	eng.rules.cast(80, 11, 1, 20, 20)
	_check(int(pu["flags"]) == 2 + 0x7F and int(en2.get("flags", 0)) == 0, "Schild marks faction < 2 targets only")
	caster["acted"] = 0
	pu["acted"] = 1
	en2["acted"] = 1
	eng.rules.cast(80, 16, 1, 20, 20)
	_check(int(pu["acted"]) == 0, "Zeit resets acted of a faction < 2 target")
	caster["acted"] = 0
	en2["acted"] = 1
	eng.rules.cast(80, 16, 1, 21, 20)
	_check(int(en2["acted"]) == 1, "Zeit does not act on a faction-2 target")
	# Alle Heilen: every occupant with leader faction < 2, map-wide
	var cer: Dictionary = st.get_entity(10)
	cer["spell_mask"] = 3 << 18
	cer["mp"] = 50
	cer["acted"] = 0
	st.place_entity(cer, 40, 40)
	pu["le"] = 2
	en2["le"] = 2
	eng.cast_spell(10, 9, 3, 40, 40)
	_check(int(pu["le"]) == 5 and int(en2["le"]) == 2, "Alle Heilen heals faction < 2 occupants map-wide, not enemies")


func _test_berserk_and_post_move(eng: DogEngine) -> void:
	Fixture.start(eng, 1, 1337)
	var st: DogState = eng.state
	var tile: int = _open_tile(eng, 0)
	_blank_board(eng, tile)
	var b: Dictionary = st.get_entity(9)
	b["berserk"] = true
	b["acted"] = 0
	b["le"] = 9
	st.must_survive = []
	st.place_entity(b, 45, 48)
	var own: Dictionary = st.get_entity(int(b["unit_ids"][0]))
	own["le"] = 9
	st.place_entity(own, 46, 50)  # east of the destination
	var foe: Dictionary = st.get_entity(80)
	foe["faction"] = 2
	foe["le"] = 9
	st.place_entity(foe, 45, 51)  # south of the destination
	var mv: Dictionary = eng.move_unit(9, 45, 50)
	_check(bool(mv.get("ok", false)) and bool(mv.get("berserk", false)), "the move of a berserker is berserk")
	var aa: Dictionary = mv.get("auto_attack", {})
	_check(int(aa.get("defender_id", -1)) == int(own["id"]), "berserk attacks the first adjacent unit (east before south), even a friendly one")
	_check(not st.berserk_flag, "no global berserk flag")
	_check(eng.data.classes.filter(func(cl: Dictionary) -> bool: return cl["berserk"]).map(func(cl: Dictionary) -> int: return int(cl["portrait_id"])) == [0x79],
		"only the class 0x79 (Berettar as Mordbrenner) makes a berserker")
	# Any other leader: no berserk
	Fixture.start(eng, 1, 1337)
	st = eng.state
	_blank_board(eng, tile)
	var c: Dictionary = st.get_entity(10)
	c["acted"] = 0
	st.place_entity(c, 45, 48)
	var foe2: Dictionary = st.get_entity(80)
	foe2["faction"] = 2
	foe2["le"] = 9
	foe2["vp"] = 40
	st.place_entity(foe2, 44, 50)
	var mv2: Dictionary = eng.move_unit(10, 45, 50)
	_check(bool(mv2.get("ok", false)) and not mv2.has("auto_attack"), "another leader does not berserk")
	# Interactive move next to a hostile: one attack still allowed
	_check(st.post_move_attack_eid == 10 and int(c["acted"]) == 1, "interactive move next to a hostile offers the post-move attack")
	var pa: Dictionary = eng.attack(10, 80)
	_check(bool(pa.get("ok", false)), "post-move attack after the move is accepted")
	_check(not bool(eng.attack(10, 80).get("ok", false)), "only one post-move attack")
	# Tactic auto attack (MOD 22:0x1234) picks west first
	var u: Dictionary = st.get_entity(int(c["unit_ids"][0]))
	st.place_entity(u, 30, 30)
	var e_w: Dictionary = st.get_entity(90)
	e_w["faction"] = 2
	e_w["le"] = 9
	st.place_entity(e_w, 29, 30)
	var e_n: Dictionary = st.get_entity(100)
	e_n["faction"] = 2
	e_n["le"] = 9
	st.place_entity(e_n, 30, 29)
	var auto: Dictionary = eng.rules.auto_attack(int(u["id"]))
	_check(int(auto.get("defender_id", -1)) == 90, "auto attack scans west, east, north, south")


func _test_recruitment(eng: DogEngine) -> void:
	_check(not bool(_started_recruiting(eng).get("ok", true)), "no recruiting once the mission runs")
	eng.prepare_level(1)
	var st: DogState = eng.state
	var raven: Dictionary = st.get_entity(9)
	_check((raven["unit_ids"] as Array).is_empty() and st.gold == 300, "a new game: no units, 300 gold")
	var types: Array = raven["recruit_types"]
	var first: int = int(types[0])
	var cost: int = int(eng.data.get_recruit_unit(first)["gold_cost"])
	st.gold = 1000
	var bought: Dictionary = eng.recruit_units(9, first, 6)
	_check(bool(bought.get("ok", false)) and st.gold == 1000 - 6 * cost, "6 units bought")
	eng.recruit_units(9, first, -2)
	_check(st.gold == 1000 - 4 * cost and (raven["unit_ids"] as Array).size() == 4, "selling 2 refunds 2 x cost")
	eng.recruit_units(9, first, 8)
	_check((raven["unit_ids"] as Array).size() == 8 and st.gold == 1000 - 8 * cost, "buying beyond 8 adds and charges only up to the cap")
	var full: Dictionary = eng.recruit_units(9, first, 1)
	_check(not bool(full.get("ok", true)) and st.gold == 1000 - 8 * cost, "full squad: no purchase, no charge")
	# Switch type: whole squad refunded at its own price, for any count
	var other: int = first + 1
	var ocost: int = int(eng.data.get_recruit_unit(other)["gold_cost"])
	st.gold = 1000
	var sw: Dictionary = eng.recruit_units(9, other, 3)
	_check(bool(sw.get("ok", false)) and st.gold == 1000 + 8 * cost - 3 * ocost and (raven["unit_ids"] as Array).size() == 3, "switching type refunds the old squad and buys 3")
	_check(eng.rules.squad_unit_type(raven) == other, "squad type stored")
	eng.deploy_level(false)
	_check(eng.state.get_entity(1).size() > 0 and eng.state.get_entity(3).size() > 0 and eng.state.get_entity(4).is_empty(), "exactly the bought units stand on the map")
	# Units are bought anew for every mission (MOD 15:0x01E6).
	eng.prepare_level(2, 1337, true)
	raven = eng.state.get_entity(9)
	_check((raven["unit_ids"] as Array).is_empty() and eng.state.gold == st.gold, "the next mission begins without units, the gold stays")


func _started_recruiting(eng: DogEngine) -> Dictionary:
	eng.start_level(1)
	return eng.recruit_units(9, int(eng.state.get_entity(9)["recruit_types"][0]), 1)


func _test_boss_drops(eng: DogEngine) -> void:
	_check(eng.rules.boss_item(4, 0) == 7 and eng.rules.boss_item(15, 0) == 13 and eng.rules.boss_item(4, 1) == 0, "boss items come from items.json")
	var it3: Dictionary = eng.data.items[3]
	var saved: Variant = it3.get("boss_drop", null)
	it3["boss_drop"] = {"mission": 3, "enemy_slot": 2}
	_check(eng.rules.boss_item(3, 2) == 3, "boss table follows the data")
	it3["boss_drop"] = saved
	Fixture.start(eng, 4)
	var st: DogState = eng.state
	st.must_survive = []
	var gold: int = st.gold
	var xp: int = int(st.get_entity(9)["xp"])
	var rewards: Dictionary = st.get_entity(80)["rewards"]
	var rw: Dictionary = Fixture.kill(eng, 80)
	_check(int(rw.get("item_id", 0)) == 7 and st.party_bag.is_empty(), "L4 EN[0]: the reward names item 7, the bag stays empty until the mission is won")
	_check(st.gold == gold + int(rewards["leader_gold"]) and int(st.get_entity(9)["xp"]) == xp + int(rewards["leader_xp"]), "the winner's side gets the leader's gold and XP")
	st.events.clear()
	st.last_attacker = -1
	st.last_defender = -1
	st.get_entity(90)["le"] = 0
	eng.rules.handle_death(90)
	_check(st.events.filter(func(ev: Dictionary) -> bool: return str(ev["type"]) == "reward").is_empty(), "a death outside the last battle pays nothing")


## The item in the hand on the equipment screen (MOD 03:0x1359).
func _test_party_bag(eng: DogEngine) -> void:
	eng.prepare_level(1)
	var st: DogState = eng.state
	var raven: Dictionary = st.get_entity(9)
	raven["equip_slots"] = [2, 0, 0]
	st.party_bag = [5]
	var r: Dictionary = eng.equip_from_bag(9, 0, 0)
	_check(bool(r.get("ok", false)) and raven["equip_slots"] == [5, 0, 0] and st.party_bag == [2], "the item in the hand and the slot trade places")
	r = eng.equip_from_bag(9, 1, 0)
	_check(bool(r.get("ok", false)) and raven["equip_slots"] == [5, 2, 0] and st.party_bag.is_empty(), "an empty slot takes the item")
	r = eng.equip_from_bag(9, 0, -1)
	_check(bool(r.get("ok", false)) and raven["equip_slots"] == [0, 2, 0] and st.party_bag == [5], "an empty hand takes the slot's item")
	var slots_before: Array = (raven["equip_slots"] as Array).duplicate()
	var errs: Array = [eng.equip_from_bag(9, 1, -1), eng.equip_from_bag(9, 0, 2), eng.equip_from_bag(9, 3, 0), eng.equip_from_bag(9, -1, 0),
		eng.equip_from_bag(4242, 0, 0), eng.equip_from_bag(1, 0, 0), eng.equip_from_bag(9, 0, -2)]
	_check(errs.all(func(e: Dictionary) -> bool: return not bool(e["ok"]) and not str(e["error"]).is_empty()), "a second item, a bad index, slot or leader are refused")
	_check(raven["equip_slots"] == slots_before and st.party_bag == [5], "a refused swap changes nothing")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(eng.save_state()))
	eng.prepare_level(3)
	_check(eng.state.party_bag.is_empty(), "a new game begins with an empty hand")
	eng.load_state(saved)
	_check(eng.state.mustering and eng.state.party_bag == [5] and typeof(eng.state.party_bag[0]) == TYPE_INT, "a save between missions keeps the item in the hand")
	eng.deploy_level(false)
	_check(eng.state.party_bag.is_empty(), "an item still in the hand is lost as the mission begins")
	_check(not bool(eng.equip_from_bag(9, 1, -1).get("ok", true)), "no equipment changes once the mission runs")
	# Items of a won mission lie in the hand on the next equipment screen.
	eng.start_level(4)
	eng.levels.win("test")
	eng.prepare_level(5, 1337, true)
	_check(eng.state.party_bag == [7], "the item of mission 4 waits on the equipment screen of mission 5 (%s)" % str(eng.state.party_bag))


func _test_event_list(eng: DogEngine) -> void:
	Fixture.start(eng, 1, 1337)
	var st: DogState = eng.state
	_check(st.stseq_keys() == ["stseq2"], "L1 start queues stseq2 as an event")
	eng.move_unit(9, 21, 31)
	var res: Dictionary = eng.end_turn()
	var first: int = int(res.get("first_event", -1))
	_check(first == 1, "end_turn reports where its events start (%d)" % first)
	var turn: Array = st.events.slice(first)
	var types := {}
	for ev in turn:
		types[str(ev["type"])] = true
	_check(types.has("spawn") and types.has("stseq"), "the turn's events hold the round's spawns and dialogue (%s)" % str(types.keys()))
	_check(not st.turn_start_entities.is_empty() and int((st.turn_start_entities[9] as Dictionary)["y"]) == 31, "turn_start_entities is the map as the turn began")
	var saved: Dictionary = st.to_dict()
	var kept_types := {}
	for ev in saved["events"]:
		kept_types[str(ev["type"])] = true
	_check(not kept_types.has("spawn") and not kept_types.has("move") and kept_types.has("stseq"), "a save keeps the dialogue events, not the turn replay")
	var replay: Array = st.take_events(DogState.REPLAY_EVENTS + ["stseq"], first)
	_check(replay.size() == turn.size() and st.stseq_keys() == ["stseq2"], "take_events from the turn's start leaves earlier events in place")
	eng.end_turn()
	eng.end_turn()
	var replay_left := 0
	var res3: Dictionary = eng.end_turn()
	for i in range(int(res3["first_event"])):
		if DogState.REPLAY_EVENTS.has(str(st.events[i]["type"])):
			replay_left += 1
	_check(replay_left == 0, "end_turn drops replay events of earlier turns nobody took")


## Promotions are offered at every round start and after every battle. One after a battle of the computer's
## phase stops the turn, which goes on after the choice.
func _test_promotion_in_turn(eng: DogEngine) -> void:
	Fixture.start(eng, 1, 1337)
	var raven: Dictionary = eng.state.get_entity(9)
	_check((raven["next_classes"] as Array).size() >= 2 and int(raven["rank"]) == 1, "Raven can choose between two classes")
	raven["xp"] = int(raven["xp_threshold"])
	var res: Dictionary = eng.end_turn()
	_check(not res.has("promotion") and eng.state.round_num == 2 and int(eng.pending_promotion()["leader_id"]) == 9, "round start: the turn is over, the choice waits")
	_check(not bool(eng.end_turn()["ok"]) and not bool(eng.move_unit(9, 21, 35)["ok"]), "no command before the choice")
	_check(not bool(eng.promote_leader(9, 2)["ok"]) and not eng.pending_promotion().is_empty(), "there are two branches")
	res = eng.promote_leader(9, 0)
	_check(bool(res["ok"]) and not res.has("turn") and eng.pending_promotion().is_empty(), "the choice ends the waiting")

	Fixture.start(eng, 1, 1337)
	eng.state.stage = 1
	eng.state.place_entity(eng.state.get_entity(9), 21, 30)
	raven = eng.state.get_entity(9)
	for uid in (raven["unit_ids"] as Array).duplicate():
		eng.state.place_entity(eng.state.get_entity(int(uid)), int(uid) + 1, 41)
	eng.armies.activate_enemy_slot(0, 22, 30)
	eng.state.ai_targets[80] = 9
	raven["vp"] = 40
	raven["xp"] = int(raven["xp_threshold"])
	res = eng.end_turn()
	_check(int(res.get("promotion", {}).get("leader_id", -1)) == 9, "battle of the computer's phase: the turn stops for Raven's promotion")
	if not res.has("promotion"):
		return
	_check(int(eng.save_state()["round"]) == 1, "a save made meanwhile holds the state before the turn")
	res = eng.promote_leader(9, 1)
	raven = eng.state.get_entity(9)
	_check(bool(res["ok"]) and res.has("turn") and int(raven["rank"]) == 2 and eng.pending_promotion().is_empty(), "the choice lets the turn go on")
	_check(eng.state.round_num == 2, "the turn has run to its end (round %d)" % eng.state.round_num)


## The cells a spell may be aimed at (MOD 06:0x2062): within the caster's command radius.
func _test_spell_window_rules(eng: DogEngine) -> void:
	Fixture.start(eng, 1, 1337)
	var cerano: Dictionary = eng.state.get_entity(10)
	cerano["spell_mask"] = 3
	cerano["mp"] = 20
	var x: int = int(cerano["x"])
	var y: int = int(cerano["y"])
	var far: Dictionary = eng.cast_spell(10, 0, 1, x - eng.command_radius(cerano) - 1, y)
	_check(not bool(far["ok"]) and int(cerano["mp"]) == 20 and int(cerano["acted"]) == 0, "a cell outside the radius is refused without cost")
	_check(not bool(eng.cast_spell(10, 0, 4, x, y)["ok"]), "no fourth strength")
	var near: Dictionary = eng.cast_spell(10, 0, 1, x - 1, y)
	_check(bool(near["ok"]) and int(cerano["mp"]) == 20 - int(eng.data.get_spell(0)["mp_cost"][0]) and int(cerano["acted"]) == 1, "within the radius the spell is cast and paid")
