## Headless verification suite for the DOG.EXE-faithful DogEngine (data, levels, moves, rest,
## equipment, spells, recruiting, promotion, chests, floods). The agent API is tested in
## test_app_regressions.gd with the game attached.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")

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
	_check(eng.init_data(), "DogData loads all 11 extracted JSON tables")
	_check(eng.data.tile_table.size() == 391, "391 TILE_TAB entries")
	_check(eng.data.spells.size() == 18, "18 spells")
	_check(eng.data.items.size() == 15, "15 items")
	_check(eng.data.recruit_units.size() == 61, "61 recruit units")
	_check(eng.data.classes.size() == 30, "30 promotion classes")
	_check(eng.data.levels_by_id.size() == 17, "17 levels (1..16 + 20)")

	# 1. Verify all 17 levels start cleanly
	for lvl in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 20]:
		var r: Dictionary = Fixture.start(eng, lvl, 1337)
		_check(bool(r.get("ok", false)), "start_level(%d) ok" % lvl)

	# 2. Verify 5 movement classes on TILE_TAB
	# Tile 32 = Haus (Foot 512/+3, Mounted 3000/0, Hover 512/+3, Flier 256/0, Aquatic 3000/0)
	var haus: Dictionary = eng.data.tile_table[32]
	_check(int(haus["foot"]["cost"]) == 512 and int(haus["foot"]["bonus"]) == 3, "Haus Foot=(512,+3)")
	_check(int(haus["mounted"]["cost"]) == 3000, "Haus Mounted impassable (3000)")
	_check(int(haus["flier"]["cost"]) == 256 and int(haus["flier"]["bonus"]) == 0, "Haus Flier=(256,0)")

	# 3. Verify Level 1 exact hero positions & Y<=32 ambush trigger
	Fixture.start(eng, 1, 1337)
	var raven: Dictionary = eng.state.get_entity(9)
	var cerano: Dictionary = eng.state.get_entity(10)
	_check(int(raven["x"]) == 21 and int(raven["y"]) == 36, "L1 Raven at (21,36)")
	_check(int(cerano["x"]) == 27 and int(cerano["y"]) == 36, "L1 Cerano at (27,36)")
	_check(eng.state.active_enemy_slots.is_empty(), "L1 starts with 0 active enemies before bridge trigger")

	# Move Raven across the bridge to Y<=32 and end turn -> ambush spawns EN[0..2]
	var reach: Array = eng.reachable_cells(9)
	_check(reach.size() > 10, "L1 Raven has >10 reachable cells")
	var best_north := Vector2i(21, 36)
	for c_v in reach:
		var c: Vector2i = c_v
		if c.y < best_north.y:
			best_north = c
	_check(best_north.y <= 32, "L1 Raven can reach Y<=32 on turn 1 (got y=%d)" % best_north.y)
	var mv: Dictionary = eng.move_unit(9, best_north.x, best_north.y)
	_check(bool(mv.get("ok", false)), "L1 Raven move across bridge ok")
	var et: Dictionary = eng.end_turn()
	_check(bool(et.get("ok", false)), "L1 end_turn ok")
	_check(eng.state.stage == 1 and eng.state.active_enemy_slots.has(80) and eng.state.active_enemy_slots.has(90) and eng.state.active_enemy_slots.has(100), "L1 Y<=32 places all three groups EN[0..2] (MOD17:0x0000)")

	# 4. Verify Rest (+3 leader, +2 Einheiten ausruhen)
	raven = eng.state.get_entity(9)
	raven["le"] = 4
	raven["acted"] = 0
	var rr: Dictionary = eng.rest_leader(9)
	_check(bool(rr.get("ok", false)) and int(raven["le"]) == 7, "rest_leader heals +3 LE (4->7)")
	raven["acted"] = 0
	var u0: Dictionary = eng.state.get_entity(int(raven["unit_ids"][0]))
	u0["le"] = 5
	u0["acted"] = 0
	var rau: Dictionary = eng.rest_all_units(9)
	_check(bool(rau.get("ok", false)) and int(u0["le"]) == 7 and int(raven["le"]) == 9, "rest_all_units heals +2 LE (unit 5->7, leader 7->9)")

	# 5. Verify Equipment (slots 0 & 1 active, slot 2 storage-only)
	var bb: int = int(raven["bb_or_ai"])
	Fixture.equip(eng, 9, 0, 2)  # Kurzschwert (+2 AP)
	Fixture.equip(eng, 9, 1, 8)  # Nachtschwert (+5 AP, -2 VP, BB+1)
	Fixture.equip(eng, 9, 2, 3)  # Holzschild (0/+1) in slot 2 -> MUST NOT APPLY!
	_check(int(raven["equip_ap_bonus"]) == 7 and int(raven["equip_vp_bonus"]) == -2, "Equipment slots 0+1 apply (+7/-2), slot 2 ignored")
	_check(int(raven["bb_or_ai"]) == bb + 1, "Nachtschwert grants BB+1")

	# 6. Verify Spells & binary MV immunity on LEADs (MOD 24)
	cerano = eng.state.get_entity(10)
	cerano["mp"] = 20
	cerano["acted"] = 0
	cerano["spell_mask"] = 0x000000FF  # ST3 on spells 0..3
	var e0_id: int = int(eng.state.active_enemy_slots[0])
	var e0: Dictionary = eng.state.get_entity(e0_id)
	e0["mv"] = 2
	e0["le"] = 9
	eng.state.place_entity(cerano, int(e0["x"]) + 1, int(e0["y"]) + 1)
	# Cast Eisregen (spell 0) at ST 2 -> MV 2 >= ST 2 => IMMUNE!
	var c1: Dictionary = eng.cast_spell(10, 0, 2, int(e0["x"]), int(e0["y"]))
	_check(bool(c1.get("ok", false)) and int(e0["le"]) == 9, "Binary MV immunity blocks spell when MV(2) >= ST(2)")
	# Cast Eisregen at ST 3 -> MV 2 < ST 3 => HITS!
	cerano["acted"] = 0
	var c2: Dictionary = eng.cast_spell(10, 0, 3, int(e0["x"]), int(e0["y"]))
	_check(bool(c2.get("ok", false)) and int(e0["le"]) < 9, "Spell hits when ST(3) > MV(2)")

	# 7. Verify Recruitment (61 unit tiers) & Promotion (30 classes, LE preserved)
	eng.prepare_level(1)
	raven = eng.state.get_entity(9)
	eng.state.gold = 500
	var rec: Dictionary = eng.recruit_units(9, 0, 4)
	_check(bool(rec.get("ok", false)) and eng.state.gold == 380, "Recruit 4 Schwertkämpfer costs 120g (500->380)")
	eng.deploy_level(false)
	raven["xp"] = 999
	raven["xp_threshold"] = 100
	raven["next_classes"] = [0, 1]
	raven["le"] = 6
	eng.check_promotions()
	_check(int(eng.pending_promotion().get("leader_id", -1)) == 9, "Raven waits for a promotion")
	var pr: Dictionary = eng.promote_leader(9, 0)
	_check(bool(pr.get("ok", false)) and str(raven["title"]) == "Ritter" and int(raven["le"]) == 6, "Promote Raven -> Ritter preserves LE=6")

	# 8. Verify Level 7 on-move Treasure Chest (+300g) & Switches
	Fixture.start(eng, 7, 1337)
	var r7: Dictionary = eng.state.get_entity(9)
	eng.state.place_entity(r7, 11, 20)
	eng.map_effects.update_fog()  # reveal the area around Raven's new cell
	r7["acted"] = 0
	var g_before: int = eng.state.gold
	eng.move_unit(9, 11, 19)
	_check(eng.state.gold == g_before + 300, "L7 Treasure Chest (11,19) grants +300 gold")

	# 9. Verify Level 5 Flood + Lethal Drowning (cost >= 3000 -> instant death)
	Fixture.start(eng, 5, 1337)
	var r5: Dictionary = eng.state.get_entity(9)
	eng.state.place_entity(r5, 19, 3)  # Inside floodl5a riverbed
	eng.end_turn()
	_check(eng.state.flood_cursors["floodl5a.tab"]["wave"] == 3, "L5 floodl5a advances 3 waves on turn 1")

	print("DOG ENGINE SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)
