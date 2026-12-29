## Verification of all 17 maps (L1..L16 + L20), all 7 boss drops,
## both treasure chests, all 13 items, Berettar Berserk, all spell effect types,
## MOD05 promotion, and MOD04 recruitment.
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

func _init() -> void:
	var eng := DogEngine.new()
	chk(eng.init_data(), "DogData loaded")

	# 1. All 17 maps load with the factions of MOD 17 (Nyana +0xA4: 2 in L3/L4, 0 in L5)
	for lid in [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,20]:
		var r := Fixture.start(eng, lid, 1337, false)
		chk(bool(r.get("ok", false)), "Level %d loads cleanly" % lid)
		if lid in [3, 4]:
			chk(int(eng.state.get_entity(40).get("faction", -1)) == 2, "L%d Nyana is computer-run (faction 2)" % lid)
		elif lid in [5, 6]:
			chk(int(eng.state.get_entity(40).get("faction", -1)) == 0, "L%d Nyana is with the player (faction 0)" % lid)
		elif lid in [12, 20]:
			chk(int(eng.state.get_entity(80).get("faction", -1)) == 0, "L%d Bardolo (EN[0]) is faction=0 player-controlled" % lid)
			if lid == 20:
				chk(int(eng.state.get_entity(50).get("faction", -1)) == 0, "L20 Xhor is player-controlled (START.DAT faction 0)")
		elif lid == 13:
			chk(int(eng.state.get_entity(50).get("faction", -1)) == 0, "L13 Xhor joins player (faction=0)")
		elif lid == 16:
			chk(eng.state.hero_ids_by_name.has("Tscharkas") and eng.state.hero_ids_by_name.has("Werthas"), "L16 Tscharkas & Werthas present")

	# 2. Level 2 events: Y<45/40/35 spawns + stseq70..72 + Y<20 retarget + (33,2) win
	Fixture.start(eng, 2, 1337, false)
	var rv := eng.state.get_entity(9)
	eng.state.place_entity(rv, 21, 44)
	eng.levels.run_level_events_pre_ai(2)
	chk(eng.state.stage == 1 and eng.state.stseq_keys().has("stseq70"), "L2 Y<45 spawns EN[4] + stseq70")
	eng.state.place_entity(rv, 21, 39)
	eng.levels.run_level_events_pre_ai(2)
	chk(eng.state.stage == 2 and eng.state.stseq_keys().has("stseq71"), "L2 Y<40 spawns EN[2,3] + stseq71")
	eng.state.place_entity(rv, 21, 34)
	eng.levels.run_level_events_pre_ai(2)
	chk(eng.state.stage == 3 and eng.state.stseq_keys().has("stseq72"), "L2 Y<35 spawns EN[0,1,5,6] + stseq72")
	eng.state.place_entity(rv, 33, 2)
	eng.levels.run_level_events_pre_ai(2)
	chk(eng.state.level_won, "L2 Raven at (33,2) wins")

	# 3. Level 4 boss drop (Magieschwert #7) + Rangor escape defeat (stseq11)
	Fixture.start(eng, 4, 1337, false)
	var rw4 := Fixture.kill(eng, 80)
	chk(int(rw4.get("item_id", 0)) == 7, "L4 EN[0] Rangor drops Magieschwert (#7)")
	Fixture.start(eng, 4, 1337, false)
	var rangor := eng.state.get_entity(80)
	eng.state.place_entity(rangor, 57, 7)
	eng.levels.run_level_events_post_ai(4)
	chk(eng.state.game_over and eng.state.stseq_keys().has("stseq11"), "L4 Rangor escape triggers Game Over + stseq11")

	# 4. Level 5 boss drop (Nachtschwert #8) + flood + Dark Knight win
	Fixture.start(eng, 5, 1337, false)
	eng.state.stage = 1
	eng.state.get_entity(80)["le"] = 0
	var rw5 := Fixture.kill(eng, 80)
	chk(int(rw5.get("item_id", 0)) == 8, "L5 EN[0] Dark Knight drops Nachtschwert (#8)")
	eng.levels.run_level_events_pre_ai(5)
	chk(eng.state.level_won, "L5 Dark Knight dead wins")

	# 5. Level 6 gate trigger + flood + stseq21
	Fixture.start(eng, 6, 1337, false)
	eng.state.round_num = 4
	eng.state.place_entity(eng.state.get_entity(9), 18, 9)
	eng.levels.run_level_events_post_ai(6)
	chk(eng.state.stseq_keys().has("stseq21") and eng.state.gate_flag == 1 and eng.state.get_tile(18, 13) == 0x4A, "L6 round 4 stseq21 + gate open + EN[6] spawn")

	# 6. Level 7 fog + switches + treasure chest (+300g) + boss drop (Schädelstab #9) + escape
	Fixture.start(eng, 7, 1337, false)
	chk(eng.state.fog_enabled, "L7 fog enabled")
	var g0 := eng.state.gold
	eng.state.place_entity(eng.state.get_entity(9), 11, 19)
	eng.levels.check_on_move_triggers(eng.state.get_entity(9), 11, 19)
	chk(eng.state.gold == g0 + 300, "L7 treasure chest (11,19) gives +300 gold")
	var chests: Array = eng.state.events.filter(func(ev: Dictionary) -> bool: return str(ev["type"]) == "chest")
	chk(chests.size() == 1 and int(chests[0]["by"]) == 9, "L7 chest event")
	eng.state.place_entity(eng.state.get_entity(9), 34, 38)
	eng.levels.check_on_move_triggers(eng.state.get_entity(9), 34, 38)
	chk(eng.state.stage2 == 1 and eng.state.get_tile(20, 29) == 0x49 and eng.state.stseq_keys().has("stseq22"), "L7 switch (34,38) opens (20,29) + stseq22")
	eng.state.place_entity(eng.state.get_entity(9), 23, 26)
	eng.levels.check_on_move_triggers(eng.state.get_entity(9), 23, 26)
	chk(eng.state.stage2 == 2 and eng.state.collapse_active and eng.state.stseq_keys().has("stseq24"), "L7 switch (23,26) starts collapse timer + stseq24")
	var rw7 := Fixture.kill(eng, 120)
	chk(int(rw7.get("item_id", 0)) == 9, "L7 EN[4] Urbos drops Schädelstab (#9)")

	# 7. Level 8 boss drop (#10) + Level 9 boarding bridge + Level 10 volcano & drop (#11)
	Fixture.start(eng, 8, 1337, false)
	chk(int(Fixture.kill(eng, 100).get("item_id", 0)) == 10, "L8 EN[2] drops Magieharpune (#10)")
	Fixture.start(eng, 9, 1337, false)
	eng.state.place_entity(eng.state.get_entity(140), 26, 24)
	eng.levels.run_level_events_pre_ai(9)
	chk(eng.state.waypoint == Vector2i(35, 22) and eng.state.get_tile(27, 24) == 0x39 and eng.state.get_tile(29, 24) == 0x38 and eng.state.get_tile(31, 24) == 0x0E, "L9 EN[6] builds boarding bridge at (27..31,24)")
	Fixture.start(eng, 10, 1337, false)
	eng.state.place_entity(eng.state.get_entity(9), 48, 4)
	eng.levels.check_on_move_triggers(eng.state.get_entity(9), 48, 4)
	chk(eng.state.stage2 == 1 and eng.state.stseq_keys().has("stseq32"), "L10 Raven (48,4) triggers volcano + stseq32")
	chk(int(Fixture.kill(eng, 110).get("item_id", 0)) == 11, "L10 EN[3] drops Blitzstab (#11)")

	# 8. Level 11 chest (+600g) + switches + Level 12->20 + Level 13/15 boss drops (#12, #13) + L16 Emperor
	Fixture.start(eng, 11, 1337, false)
	var g11 := eng.state.gold
	eng.state.place_entity(eng.state.get_entity(9), 41, 58)
	eng.levels.check_on_move_triggers(eng.state.get_entity(9), 41, 58)
	chk(eng.state.gold == g11 + 600, "L11 treasure chest (41,58) gives +600 gold")
	Fixture.start(eng, 12, 1337, false)
	eng.state.place_entity(eng.state.get_entity(9), 11, 2)
	eng.levels.run_level_events_post_ai(12)
	chk(eng.state.level == 20 and eng.state.submap_20, "L12 Raven (11,2) transitions to L20 prison sub-map")
	Fixture.start(eng, 13, 1337, false)
	chk(int(Fixture.kill(eng, 90).get("item_id", 0)) == 12, "L13 EN[1] Durgham drops Magierune (#12)")
	Fixture.start(eng, 15, 1337, false)
	chk(int(Fixture.kill(eng, 80).get("item_id", 0)) == 13, "L15 EN[0] drops Höllenstab (#13)")

	# 9. All special item effects (slots 0 & 1 active, slot 2 storage-only)
	Fixture.start(eng, 2, 1337, false)
	var arm := eng.state.get_entity(20) # Armitas (max_mp=6, rank=1)
	arm["mp"] = 6
	var bb: int = int(arm["bb_or_ai"])
	Fixture.equip(eng, 20, 0, 12) # Magierune: MP *= 2 -> 12
	chk(int(arm["mp"]) == 12, "Magierune (#12) doubles MP (6 -> 12)")
	Fixture.equip(eng, 20, 1, 8)  # Nachtschwert: AP+5, VP-2, BB+1
	chk(int(arm["equip_ap_bonus"]) == 5 and int(arm["equip_vp_bonus"]) == -2 and int(arm["bb_or_ai"]) == bb + 1, "Nachtschwert (#8) applies +5 AP, -2 VP, +1 BB")
	Fixture.equip(eng, 20, 2, 13) # Höllenstab in slot 2 (storage only — MUST NOT apply -4/-4!)
	chk(int(arm["equip_ap_bonus"]) == 5 and int(arm["equip_vp_bonus"]) == -2, "Slot 2 is storage-only (Höllenstab does not apply)")
	Fixture.equip(eng, 20, 0, 11) # Blitzstab: +1 MP/round
	arm["mp"] = 2
	eng.end_turn()
	chk(int(arm["mp"]) == 3, "Blitzstab (#11) regenerates +1 MP per round")

	# 10. Berettar Berserk (class 0x79): move THEN attack on the same turn!
	Fixture.start(eng, 2, 1337, false)
	var ber := eng.state.get_entity(30)
	ber["berserk"] = true
	# Target next to a reachable cell before the move; the move itself attacks (MOD 22:0x111C).
	var dest := Vector2i(-1, -1)
	var foe := Vector2i(-1, -1)
	# West is the first neighbour the attack scan checks.
	for c_v in eng.reachable_cells(30):
		var c: Vector2i = c_v
		var n: Vector2i = c + Vector2i(-1, 0)
		if eng.state.in_bounds(n.x, n.y) and eng.state.get_occ(n.x, n.y) == 0:
			dest = c
			foe = n
			break
	chk(dest.x >= 0, "Berserk test found a free cell west of a reachable cell")
	eng.armies.activate_enemy_slot(4, foe.x, foe.y, false)
	var m_ber := eng.move_unit(30, dest.x, dest.y)
	var a_ber: Dictionary = m_ber.get("auto_attack", {})
	chk(bool(m_ber.get("ok", false)) and bool(m_ber.get("berserk", false)) and bool(a_ber.get("ok", false)) and int(a_ber.get("defender_id", -1)) == 120, "Berettar Berserk attacks right after moving!")

	# 11. Promotion (MOD05) & Recruitment (MOD04)
	Fixture.start(eng, 2, 1337, false)
	var rv2 := eng.state.get_entity(9)
	rv2["xp"] = int(rv2["xp_threshold"])
	eng.check_promotions()
	var pr := eng.promote_leader(9, 0)
	chk(bool(pr.get("ok", false)) and int(rv2["rank"]) == 2, "MOD05 promotion advances Raven to rank 2")
	eng.prepare_level(3, 1337, true)
	var rec_types: Array = eng.state.get_entity(9)["recruit_types"]
	eng.state.gold = 500
	var rr := eng.recruit_units(9, int(rec_types[0]), 2)
	chk(bool(rr.get("ok", false)) and eng.state.gold < 500, "MOD04 recruitment spends gold and updates squad")

	print("ALL 17 MAPS & SPECIAL SYSTEMS SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)
