## End-to-end Level 1 MOD17/MOD29 parity + AI-ally Armitas -> Level 2 Hero Joining verification.
extends SceneTree

const Fixture := preload("res://tests/fixture.gd")

var passed := 0
var failed := 0

func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] ", msg)
	else:
		failed += 1
		printerr("  [FAIL] ", msg)

func _init() -> void:
	var eng := DogEngine.new()
	chk(eng.init_data(), "DogData loaded")
	Fixture.start(eng, 1, 1337, false)

	# 1. Turn 1 parity check (MOD17 / MOD29)
	chk(eng.state.stseq_keys().has("stseq2"), "L1 start queues stseq2 (Tscharkas dialogue)")
	eng.state.events.clear()
	var raven := eng.state.get_entity(9)
	var cerano := eng.state.get_entity(10)
	chk(int(raven["x"]) == 21 and int(raven["y"]) == 36, "Raven starts at (21,36)")
	chk(int(cerano["x"]) == 27 and int(cerano["y"]) == 36, "Cerano starts at (27,36)")
	chk(eng.state.active_enemy_slots.is_empty(), "Zero enemies active on Turn 1")
	chk(not eng.state.hero_ids_by_name.has("Armitas"), "Armitas not yet spawned on Turn 1")

	# 2. Cross bridge (y <= 32) -> does NOT fire mid-turn; fires on end_turn() (exact MOD29:0x0B58 pre-AI!)
	var best := Vector2i(21, 36)
	for c in eng.reachable_cells(9):
		if c.y < best.y:
			best = c
	chk(best.y <= 32, "Raven reaches north of bridge (y=%d <= 32)" % best.y)
	eng.move_unit(9, best.x, best.y)
	chk(eng.state.stage == 0, "Bridge crossing does NOT trigger mid-turn (exact MOD29 timing)")
	eng.end_turn()
	chk(eng.state.stage == 1, "End-of-turn after bridge crossing triggers stage=1 (MOD29:0x0B58)")
	chk(eng.state.active_enemy_slots == [80, 90, 100], "All three bandit groups appear on the trigger turn (MOD17:0x0000)")
	chk((eng.state.get_entity(80)["unit_ids"] as Array).size() == 6, "EN[0] spawned with exact 6 bandits (MOD17:0x0000)")
	chk(int(eng.state.get_entity(100).get("x", -1)) == 4 and int(eng.state.get_entity(100).get("y", -1)) == 4, "EN[2] Ghorlan waits at (4,4)")
	chk(eng.state.stseq_keys().has("stseq4"), "stseq4 (bandits ambush dialogue) queued")
	chk(not eng.state.hero_ids_by_name.has("Armitas"), "Armitas does NOT spawn before enemy_phase == 3 (exact MOD29:0x0BDA)")
	eng.state.events.clear()

	# 3. Advance 3 enemy phases while Raven & Cerano's armies march north-west (exact MOD29:0x0BDA) -> Armitas + 6 Trolls + EN[1..2] active!
	eng.set_tactic(9, 2)
	eng.set_tactic(10, 2)
	for _t in range(4):
		if eng.state.hero_ids_by_name.has("Armitas"):
			break
		for pid in [9, 10]:
			var pe := eng.state.get_entity(pid)
			if pe.is_empty() or int(pe.get("acted", 0)) != 0:
				continue
			var bc := eng.ai.closest_reachable(pid, Vector2i(7, 14))
			if bc.x >= 0:
				eng.move_unit(pid, bc.x, bc.y)
		eng.end_turn()
	chk(eng.state.active_enemy_slots.has(90) and eng.state.active_enemy_slots.has(100), "EN[1] & EN[2] Ghorlan active by Armitas arrival")
	chk(eng.state.hero_ids_by_name.has("Armitas"), "Armitas spawned at enemy_phase == 3")
	var armi := eng.state.get_entity(20)
	chk(int(armi["x"]) == 7 and int(armi["y"]) == 14, "Armitas spawned at northern hut (7,14)")
	var trolls_spawned := 0
	for tid in range(21, 27):
		if eng.state.entities.has(tid):
			trolls_spawned += 1
	chk(trolls_spawned == 6 and not eng.state.entities.has(27), "Armitas spawned with exact 6 Trolls (RESIDENT 0x0000:0x0AA4, got %d)" % trolls_spawned)
	chk(int(armi["faction"]) == 1, "Armitas is faction == 1 (computer-controlled ally in L1, MOD17:0x04B6)")
	chk(int(armi["tactic"]) == 2, "Armitas has tactic == 2 (Folgen und angreifen)")
	chk(eng.state.must_survive.has("Armitas"), "Armitas is must-survive in L1 (MOD17:0x06E2)")
	chk(eng.state.stseq_keys().has("stseq1"), "stseq1 (Armitas confrontation dialogue) queued")
	chk(int(eng.state.ai_targets.get(90, -1)) == 20 and int(eng.state.ai_targets.get(100, -1)) == 20, "Bandits EN[1..2] retargeted to Armitas")

	# 4. Finish Level 1 controlling ONLY faction == 0 (Raven + Cerano), letting computer control Armitas + Trolls!
	# Strategy: Raven's army rushes NW to rescue Armitas at (7,14); Cerano's army handles EN[0] at the road, then joins NW!
	eng.set_tactic(9, 2)
	eng.set_tactic(10, 2)
	for _r in range(40):
		if eng.state.level_won or eng.state.game_over:
			break
		var foes: Array = []
		for elid_v in eng.state.active_enemy_slots:
			var el := eng.state.get_entity(int(elid_v))
			if not el.is_empty() and int(el.get("le", 0)) > 0:
				foes.append(el)
		if foes.is_empty():
			eng.end_turn()
			break
		var p_ids: Array = []
		for k in eng.state.entities:
			var e: Dictionary = eng.state.entities[k]
			var own := eng.state.get_owner_leader(e)
			if int(e.get("le", 0)) > 0 and int(e.get("acted", 0)) == 0 and int(own.get("faction", 2)) == 0:
				p_ids.append(int(k))
		for pid in p_ids:
			var e := eng.state.get_entity(pid)
			if e.is_empty() or int(e.get("le", 0)) <= 0 or int(e.get("acted", 0)) != 0:
				continue
			if (pid == 9 or pid == 10) and int(e["le"]) <= 6:
				eng.rest_leader(pid)
				continue
			var own_id := int(eng.state.get_owner_leader(e).get("id", pid))
			var tgts := eng.attackable_targets(pid)
			# Both Raven & Cerano rush NW to rescue Armitas at (7,14) first; engage bandits near the hut!
			var dist_hut := absi(int(e["x"]) - 7) + absi(int(e["y"]) - 14)
			if not tgts.is_empty() and dist_hut <= 12:
				eng.attack(pid, int(tgts[0]))
				continue
			var target_foe: Dictionary = foes[0]
			var best_d := 999999
			for f_v in foes:
				var f: Dictionary = f_v
				var hd := absi(int(f["x"]) - 7) + absi(int(f["y"]) - 14)
				if hd < best_d:
					best_d = hd
					target_foe = f
			var tx := int(target_foe["x"])
			var ty := int(target_foe["y"])
			var bc := eng.ai.closest_reachable(pid, Vector2i(tx, ty))
			if bc.x >= 0:
				eng.move_unit(pid, bc.x, bc.y)
		eng.end_turn()

	chk(eng.state.level_won, "Level 1 won in %d rounds with AI-controlled Armitas (lose=%s)" % [eng.state.round_num, eng.state.lose_reason])
	chk(eng.state.stseq_keys().has("stseq3"), "L1 victory queues stseq3 (Armitas joins party)")

	# 5. Carry over into Level 2 -> Armitas NOW joins player (faction == 0), controllable & equippable + Berettar joins!
	var arm_xp_l1 := int(eng.state.get_entity(20)["xp"])
	chk(arm_xp_l1 == 53, "Armitas earns nothing while the computer leads him: faction 1 (MOD 17:0x04B6, MOD 26:0x08E0)")
	Fixture.start(eng, 2, 1337, true)
	chk(eng.state.hero_ids_by_name.has("Armitas"), "Armitas carried over into Level 2")
	chk(eng.state.hero_ids_by_name.has("Berettar"), "Berettar joined in Level 2")
	var arm_l2 := eng.state.get_entity(20)
	chk(int(arm_l2["faction"]) == 0, "Armitas joins player party in Level 2 (faction == 0)")
	chk(int(arm_l2["x"]) == 27 and int(arm_l2["y"]) == 55, "Armitas placed at L2 start (27,55)")
	chk(int(arm_l2["xp"]) == arm_xp_l1, "Armitas XP (%d) preserved into Level 2" % arm_xp_l1)
	var foe: Dictionary = eng.state.get_entity(80)
	eng.state.last_attacker = 20
	eng.state.last_defender = 80
	foe["le"] = 0
	eng.rules.handle_death(80)
	chk(int(arm_l2["xp"]) == arm_xp_l1 + int(foe["rewards"]["leader_xp"]), "from Level 2 on he earns experience like the others")
	chk(eng.leader_spell_max_st(arm_l2, 1) >= 1, "Armitas knows Heilen in Level 2")
	chk(eng.state.recruiters.has(20), "Armitas recruits and can be equipped in Level 2")
	var beret_l2 := eng.state.get_entity(30)
	chk(int(beret_l2["x"]) == 20 and int(beret_l2["y"]) == 51 and int(beret_l2["faction"]) == 0 and (beret_l2["unit_ids"] as Array).is_empty() and not eng.state.recruiters.has(30), "Berettar joins at (20,51) alone and recruits nobody in Level 2")

	print("MOD17/MOD29 & HERO JOIN VERIFICATION: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)
