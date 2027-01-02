## The built-in player (src/play/Commander.gd): what it does where strength alone is not enough.
extends SceneTree

const AutoPlayer := preload("res://src/play/AutoPlayer.gd")
const Column := preload("res://src/play/Column.gd")
const Comers := preload("res://src/play/Comers.gd")
const Commander := preload("res://src/play/Commander.gd")
const Fixture := preload("res://tests/fixture.gd")
const Floods := preload("res://src/play/Floods.gd")
const Foresight := preload("res://src/play/Foresight.gd")
const Goals := preload("res://src/play/Goals.gd")
const Groups := preload("res://src/play/Groups.gd")
const Haven := preload("res://src/play/Haven.gd")
const Huddle := preload("res://src/play/Huddle.gd")
const Odds := preload("res://src/play/Odds.gd")
const Orders := preload("res://src/play/Orders.gd")
const Past := preload("res://src/play/Past.gd")
const Plan := preload("res://src/play/Plan.gd")
const Quartermaster := preload("res://src/play/Quartermaster.gd")
const Rehearsal := preload("res://src/play/Rehearsal.gd")
const Scout := preload("res://src/play/Scout.gd")
const Shields := preload("res://src/play/Shields.gd")
const Style := preload("res://src/play/Style.gd")
const Temper := preload("res://src/play/Temper.gd")
const Ways := preload("res://src/play/Ways.gd")
const Worth := preload("res://src/play/Worth.gd")
const March := preload("res://src/play/March.gd")
const Strikes := preload("res://src/play/Strikes.gd")
const SHORT_SWORD := 2
const WOODEN_SHIELD := 3
const BLOOD_AXE := 4
const FIRE_STAFF := 5
const NIGHT_SWORD := 8
const LIGHTNING_STAFF := 11
const HELL_STAFF := 13
const MANY_EXCHANGES := 40
## The faction of the desert rats, whom the Barani fight, too.
const RATS := 3
const LEVER_1 := Vector2i(34, 38)
const LEVER_2 := Vector2i(23, 26)
## The class of Armitas that leads ninja monks (classes.json), and the one before it that could also lead to dark souls.
const NINJA_MASTER := 13
const HEALER := 10
## The class with which Xhor wins mission 12 and the ones after it; the dark knight would lose the last mission.
const KNIGHT := 26
## In the last mission: how many leaders hide, how long that takes, and a corner some enemies do not find the way to.
const HIDDEN := 5
const MOST_SIDES := 6
const ROUNDS_TO_HIDE := 9
const FLYER := 5
const BEHIND_THE_ROCKS := Vector2i(37, 50)
## Characters: one who sees no danger, and one who sees much. Both keep their order of battle.
const BOLD := {"leader_fear": 0.0, "fear": 0.0, "care": 0.0, "leader_wounds": 0.0, "leader": 0.0, "precious": 0.0, "aftermath": 0.0, "tired": 20.0, "column": 0.0}
const CAREFUL := {"leader_fear": 4.0, "leader_wounds": 60.0, "leader": 400.0, "precious": 800.0, "aftermath": 1.0, "column": 0.0}

var passed := 0
var failed := 0


func chk(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		printerr("  [FAIL] " + msg)


func _init() -> void:
	_test_first_lever()
	_test_second_lever()
	_test_relief()
	_test_runner()
	_test_late()
	_test_ghoul()
	_test_way_round_ghouls()
	_test_detour()
	_test_dark()
	_test_refusals()
	_test_experience()
	_test_wasted_experience()
	_test_pupil()
	_test_staff()
	_test_exchange()
	_test_outfits()
	_test_modest()
	_test_style()
	_test_promotions_of_a_style()
	_test_purchases()
	_test_wounded()
	_test_magician()
	_test_footing()
	_test_standstill()
	_test_hopeless()
	_test_promotion_out_of_reach()
	_test_promotion_too_early()
	_test_dread()
	_test_gamble()
	_test_refuge()
	_test_together()
	_test_short_time()
	_test_waves()
	_test_waiting()
	_test_leaderless()
	_test_following()
	_test_harmless()
	_test_wall()
	_test_last_blow()
	_test_joint_blow()
	_test_left_to_the_pupil()
	_test_spared_by_a_spell()
	_test_odds()
	_test_no_way_out()
	_test_open_ways()
	_test_memory()
	_test_shields()
	_test_escort()
	_test_flock()
	_test_hunt()
	_test_vanguard()
	_test_ring()
	_test_haven()
	_test_way_out_of_the_haven()
	_test_dazed()
	_test_stay()
	_test_hoard()
	_test_scouts()
	_test_dark_magician()
	_test_cornered()
	_test_stalemate()
	_test_palace()
	_test_both_there()
	_test_flight()
	_test_rising()
	_test_fugitive()
	_test_held_up()
	_test_march()
	_test_champion()
	_test_jam()
	_test_stuck_behind_his_men()
	_test_gangway()
	_test_allies()
	_test_ally_in_a_fight()
	_test_lava()
	_test_foresight()
	_test_dash()
	_test_out_of_time()
	_test_fair_dice()
	_test_patience()
	_test_turn_in_pieces()
	_test_range()
	print("PLAYER SUITE: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


## The first lever only lets the party go on: whoever is beside it pulls it at once, wherever the others are.
func _test_first_lever() -> void:
	var eng := _cave(false)
	eng.state.round_num = 10
	_put(eng, {"Raven": Vector2i(22, 28), "Cerano": Vector2i(21, 28), "Armitas": LEVER_1 + Vector2i(0, 1), "Berettar": Vector2i(23, 27), "Nyana": Vector2i(18, 30)})
	_orders(eng, {}, 0)
	chk(_has_somebody_at(eng, LEVER_1), "cave: the first lever is pulled at once, although the second one still has to wait")


## A man too weak for the enemy before him makes room for somebody stronger behind him, however long the way back through
## the others is.
func _test_relief() -> void:
	chk(_is_relieved({"Raven": Vector2i(21, 28)}, Temper.new()), "the strong one strikes, the weak one before him does not")
	var crowd := {"Cerano": Vector2i(21, 28), "Berettar": Vector2i(21, 29), "Raven": Vector2i(20, 29), "Armitas": Vector2i(19, 29)}
	chk(_is_relieved(crowd, Temper.new({"step_leader": 3.0})), "... also when others stand between them in a narrow passage")


## Whether only Raven, who stands somewhere behind Nyana, strikes the enemy before her. All want to get past him; the others
## have had their turn.
func _is_relieved(others: Dictionary, temper: Temper) -> bool:
	var eng := _cave()
	eng.state.round_num = 20
	var foe := _foe(eng)
	foe.merge({"le": 9, "ap": 16, "vp": 14, "x": 22, "y": 27}, true)
	_put(eng, {"Nyana": Vector2i(22, 28)}.merged(others))
	for name: String in ["Nyana", "Cerano", "Berettar", "Armitas"]:
		_hero(eng, name).merge({"le": 9, "ap": 10, "vp": 14, "acted": 0 if name == "Nyana" else 1}, true)
	_hero(eng, "Raven").merge({"le": 9, "ap": 24, "vp": 24}, true)
	eng.state.fog_mask.fill(0)
	var strikers := _orders(eng, {"lever1": 1}, 0, temper).filter(func(o: Dictionary) -> bool: return str(o["action"]) == "attack")
	return not strikers.is_empty() and strikers.all(func(o: Dictionary) -> bool: return o["attacker_id"] == _hero(eng, "Raven")["id"])


## The second lever of the skeleton cave makes the roof come down some rounds later: it is pulled only when the others
## stand where it opens the way.
func _test_second_lever() -> void:
	var eng := _cave()
	eng.state.round_num = 50
	chk(eng.state.get_tile(LEVER_1.x, LEVER_1.y) == 0x3F, "cave: the first lever is pulled")
	_put(eng, {"Raven": Vector2i(22, 28), "Cerano": Vector2i(21, 28), "Armitas": Vector2i(27, 37), "Berettar": Vector2i(23, 27), "Nyana": Vector2i(18, 30)})
	_orders(eng, {"lever1": 1}, 0)
	chk(not _has_somebody_at(eng, LEVER_2), "cave: nobody pulls the second lever while the others are far from the way out")
	_put(eng, {"Raven": Vector2i(17, 4), "Cerano": Vector2i(16, 4), "Armitas": Vector2i(15, 5), "Nyana": Vector2i(16, 5), "Berettar": Vector2i(22, 27)})
	var tile := eng.state.get_tile(18, 4)
	_play_round(eng)
	chk(_has_somebody_at(eng, LEVER_2) and eng.state.get_tile(18, 4) != tile, "cave: it is pulled as soon as they stand there, and the way is open")
	chk(eng.levels.last_round() == 51 + 16, "cave: from now on the round display counts down to the collapse")


## Who pulls it is missed where the way opens: better somebody with a weak group than the nearest one.
func _test_runner() -> void:
	var eng := _cave()
	_put(eng, {"Raven": Vector2i(17, 4), "Cerano": Vector2i(16, 4), "Armitas": Vector2i(15, 5), "Nyana": Vector2i(16, 5), "Berettar": Vector2i(22, 27)})
	for name: String in ["Raven", "Cerano", "Armitas", "Nyana", "Berettar"]:
		_hero(eng, name).merge({"ap": 15, "vp": 15}, true)
	chk(_runner(eng) == int(_hero(eng, "Berettar")["id"]), "cave: the nearest one goes to the second lever when all are as strong")
	_hero(eng, "Berettar")["ap"] += 20
	chk(_runner(eng) != int(_hero(eng, "Berettar")["id"]), "cave: ... but not when he is the strongest")
	_hero(eng, "Berettar")["ap"] -= 20
	eng.armies.add_units(_hero(eng, "Berettar"), 8)
	chk(_runner(eng) != int(_hero(eng, "Berettar")["id"]), "cave: ... nor when he leads many")


func _runner(eng: DogEngine) -> int:
	var scout := Scout.new(eng)
	scout.goals.recall({"level": 7, "happened": {"lever1": 1}})
	scout.look()
	return Plan.new(Temper.new(), scout).errands.runner(scout.goals.detours()[0])


## When the roof is about to come down everybody lets the one pass who has to get out, however far it still is.
func _test_late() -> void:
	var eng := _cave()
	_put(eng, {"Raven": Vector2i(17, 4), "Cerano": Vector2i(16, 4), "Armitas": Vector2i(15, 5), "Nyana": Vector2i(16, 5), "Berettar": Vector2i(22, 27)})
	eng.state.round_num = 50
	_play_round(eng)
	for f: Dictionary in _foes(eng):
		f["le"] = 0
	var lanes: Array = [2, 10].map(func(phase: int) -> bool:
		eng.state.enemy_phase = phase
		var scout := Scout.new(eng)
		scout.goals.recall({"level": 7, "happened": {"lever1": 1, "lever2": 50}})
		scout.look()
		return not Column.new(Temper.new(), scout, Plan.new(Temper.new(), scout)).lane_before(_hero(eng, "Cerano")).is_empty())
	chk(lanes == [false, true], "cave: the way out is kept free for Raven as soon as time is short")


## Whoever fights a ghoul dies and becomes one: nobody strikes him or stays where he can come, however weak he is.
func _test_ghoul() -> void:
	for is_ghoul: bool in [false, true]:
		var eng := _cave()
		eng.state.round_num = 20
		var foe := _foe(eng)
		foe.merge({"le": 2, "ap": 22, "vp": 5, "mp": 0, "x": 22, "y": 26, "ghoul": is_ghoul}, true)
		_put(eng, {"Raven": Vector2i(22, 28)})
		_hero(eng, "Raven").merge({"le": 9, "ap": 30, "vp": 30}, true)
		eng.state.fog_mask.fill(0)
		var strikes := _orders(eng).any(func(o: Dictionary) -> bool: return o["action"] == "attack")
		chk(strikes != is_ghoul, "a weak enemy is struck%s" % (", but no ghoul" if is_ghoul else ""))
		if is_ghoul:
			var scout := Scout.new(eng)
			for look: Callable in scout.survey():
				look.call()
			chk(not scout.is_threatened(Scout.idx_of(_hero(eng, "Raven"))), "... and Raven goes where the ghoul cannot come")


## In open country the way leads round a ghoul, and straight past anybody else.
func _test_way_round_ghouls() -> void:
	for is_ghoul: bool in [false, true]:
		var eng := DogEngine.new()
		Fixture.start(eng, 2)
		eng.state.fog_mask.fill(0)
		_foe(eng).merge({"x": 31, "y": 30, "bw": 3, "ghoul": is_ghoul}, true)
		_put(eng, {"Raven": Vector2i(31, 45)})
		eng.state.fog_mask.fill(0)
		var scout := Scout.new(eng)
		scout.look()
		var raven := _hero(eng, "Raven")
		var nearest := 99
		for idx: int in Ways.path(scout.way_to(scout.goal["cells"], raven), Scout.idx_of(raven)):
			var at := DogState.idx_to_xy(idx)
			nearest = mini(nearest, absi(at.x - 31) + absi(at.y - 30))
		chk(nearest > 4 if is_ghoul else nearest <= 2, "the way to the north leads %s (%d cells away)" % ["round a ghoul" if is_ghoul else "past an enemy", nearest])


## A player cannot strike whom he does not see: an enemy beside a hero in the dark is left alone.
func _test_dark() -> void:
	var eng := _cave()
	eng.state.round_num = 20
	var foe := _foe(eng)
	foe["le"] = 9
	foe["x"] = 22
	foe["y"] = 27
	_put(eng, {"Raven": Vector2i(22, 28)})
	eng.state.fog_mask[DogState.cell_idx(22, 27)] = 1
	chk(eng.attackable_targets(int(_hero(eng, "Raven")["id"])).has(int(foe["id"])) and not _orders(eng).any(func(o: Dictionary) -> bool: return o["action"] == "attack"),
		"cave: nobody strikes an enemy he does not see")


## Whatever the game refuses, the round comes to an end.
func _test_refusals() -> void:
	var eng := _cave()
	eng.state.round_num = 20
	var player := AutoPlayer.new(eng)
	var asked := 0
	var order := {}
	while str(order.get("action", "")) != "end_turn" and asked < 5000:
		player.think(50.0)
		order = player.next("play")
		asked += 1
		if not order.is_empty():
			player.answered(order, {"ok": false, "error": "refused by the test"})
	chk(str(order.get("action", "")) == "end_turn", "the round ends although every order is refused")


## The last blow goes to somebody who still can be promoted.
func _test_experience() -> void:
	var eng := _cave()
	eng.state.round_num = 20
	var foe := _foe(eng)
	_put(eng, {"Raven": Vector2i(21, 28), "Armitas": Vector2i(22, 29)})
	for name: String in ["Raven", "Armitas"]:
		_hero(eng, name).merge({"ap": 30, "vp": 30, "xp": 0, "xp_threshold": 200 if name == "Raven" else 0}, true)
	foe.merge({"le": 3, "x": 22, "y": 28}, true)
	eng.state.rebuild_occupancy()
	eng.state.fog_mask.fill(0)
	var strikes := _orders(eng).filter(func(o: Dictionary) -> bool: return o["action"] == "attack")
	chk(not strikes.is_empty() and int(strikes[0]["attacker_id"]) == int(_hero(eng, "Raven")["id"]), "the last blow goes to the hero who still can be promoted")


## Whoever has reached the highest rank leaves the last blow to the others, when it brings them on.
func _test_wasted_experience() -> void:
	var eng := _cave()
	var worth := Worth.new(Temper.new(), Scout.new(eng))
	var foe := _foe(eng)
	var raven := _hero(eng, "Raven")
	var armitas := _hero(eng, "Armitas")
	raven.merge({"xp": 0, "xp_threshold": 200}, true)
	armitas.merge({"xp": 500, "xp_threshold": 0}, true)
	chk(worth.lesson(raven, foe, true) > 0.0 and worth.lesson(armitas, foe, true) < 0.0, "experience is worth something to those who still learn, and lost on the others")
	chk(worth.lesson(armitas, foe, false) == 0.0, "... but not when nobody else can strike the last blow")
	raven["xp"] = 200
	for name: String in ["Cerano", "Berettar", "Nyana"]:
		_hero(eng, name)["xp_threshold"] = 0
	chk(worth.lesson(armitas, foe, true) == 0.0, "... when nobody needs it any more it does not matter who gets it")


## The one who has to be promoted first gets the last blow, although it would bring on somebody else, too, and more of the gold.
func _test_pupil() -> void:
	var eng := _cave()
	var foe := _foe(eng)
	var raven := _hero(eng, "Raven")
	var cerano := _hero(eng, "Cerano")
	for hero: Dictionary in [raven, cerano]:
		hero.merge({"le": 9, "xp": 0, "xp_threshold": 200}, true)
	_put(eng, {"Raven": Vector2i(17, 37), "Cerano": Vector2i(18, 37)})
	var usual := Worth.new(Temper.new(), Scout.new(eng))
	var favoured := Worth.new(Temper.new({"pupil": int(cerano["id"])}), Scout.new(eng))
	chk(usual.lesson(raven, foe, true) == usual.lesson(cerano, foe, true), "both heroes can learn from the death of an enemy")
	chk(favoured.lesson(raven, foe, true) < 0.0 and favoured.lesson(cerano, foe, true) > usual.lesson(cerano, foe, true), "... until one of them has to be promoted first")
	chk(favoured.lesson(raven, foe, false) == usual.lesson(raven, foe, false), "... and can strike the last blow")
	cerano["le"] = 0
	chk(favoured.lesson(raven, foe, true) == usual.lesson(raven, foe, true), "... and lives")
	var men: Dictionary = _hired({"pupil": int(cerano["id"])})["men"]
	chk(men["Cerano"] > _hired({})["men"]["Cerano"], "... and more of the gold goes to his men: %s" % men)


## What a staff gives counts for a magician only.
func _test_staff() -> void:
	for magic: int in [28, 0]:
		var eng := _outfitted({"Armitas": [FIRE_STAFF, 0, 0]}, [HELL_STAFF])
		_hero(eng, "Armitas")["max_mp"] = magic
		_exchange_all(eng)
		var wearers := _wearers(eng, HELL_STAFF)
		if magic > 0:
			chk(wearers == ["Armitas"], "the Höllenstab goes to Armitas")
		else:
			chk(wearers.is_empty() and eng.state.party_bag.is_empty(), "... and into a pocket when nobody knows magic: in the bag it would be lost")


## What another leader has more use for changes hands, and what does more harm than good is laid down.
func _test_exchange() -> void:
	for spring: float in [Temper.new().spring, 0.0]:
		var eng := _outfitted({"Armitas": [LIGHTNING_STAFF, 0, 0]}, [])
		_hero(eng, "Armitas")["max_mp"] = 28
		_exchange_all(eng, Temper.new({"spring": spring}))
		if spring > 0.0:
			chk(_wearers(eng, LIGHTNING_STAFF) == ["Armitas"], "exchange: who draws much from the lightning staff keeps it")
		else:
			chk(_wearers(eng, LIGHTNING_STAFF).is_empty(), "... where magic that comes back counts nothing nobody wears it")


## Everybody keeps his own unless somebody else has more use for it, and the weakest of those who have a hand free gets the rest.
func _test_outfits() -> void:
	var eng := _outfitted({"Raven": [SHORT_SWORD, WOODEN_SHIELD, 0], "Berettar": [BLOOD_AXE, 0, 0]}, [NIGHT_SWORD])
	_rank_as_fighters(eng, ["Berettar", "Raven", "Nyana", "Xhor", "Armitas", "Cerano"])
	chk(_exchange_all(eng) == 1 and _wearers(eng, NIGHT_SWORD) == ["Cerano"], "outfits: the night sword goes to %s, the weakest" % [_wearers(eng, NIGHT_SWORD)])
	chk(_wearers(eng, SHORT_SWORD) == ["Raven"] and _wearers(eng, BLOOD_AXE) == ["Berettar"], "... Raven keeps his sword and Berettar his axe")
	for name: String in ["Berettar", "Raven"]:
		_exchange_all(eng, Temper.new({"shielded": _hero(eng, name)["id"]}))
		chk(_wearers(eng, WOODEN_SHIELD) == [name], "... and the shield goes to %s where the mission wants him covered: %s" % [name, _wearers(eng, WOODEN_SHIELD)])
	chk(_wearers(eng, SHORT_SWORD) == ["Raven"] and _wearers(eng, BLOOD_AXE) == ["Berettar"], "... for which nobody gives up his weapon")


## Gives the leaders points of attack and defence, most of them to the first one.
func _rank_as_fighters(eng: DogEngine, names: Array) -> void:
	for i in names.size():
		_hero(eng, names[i]).merge({"ap": 25 - i, "vp": 22, "max_mp": 0}, true)


## Before the last mission: what some leaders wear, the others nothing.
func _outfitted(worn: Dictionary, bag: Array) -> DogEngine:
	var eng := DogEngine.new()
	eng.init_data()
	eng.prepare_level(16, 1, false, 300)
	for id: int in eng.state.recruiters:
		var lead := eng.state.get_entity(id)
		lead["equip_slots"] = (worn.get(str(lead["name"]), [0, 0, 0]) as Array).duplicate()
	eng.state.party_bag = bag.duplicate()
	return eng


## The names of those who have an item in their hands.
func _wearers(eng: DogEngine, item: int) -> Array:
	return eng.state.recruiters.map(eng.state.get_entity).filter(func(lead: Dictionary) -> bool:
		return (lead["equip_slots"] as Array).slice(0, 2).has(item)).map(func(lead: Dictionary) -> String: return str(lead["name"]))


## Exchanges items until everybody wears what is best, and how many exchanges that took.
func _exchange_all(eng: DogEngine, temper := Temper.new()) -> int:
	var quartermaster := Quartermaster.new(eng, temper)
	for i in MANY_EXCHANGES:
		var order := quartermaster.equip()
		if order.is_empty():
			return i
		if not Orders.carry_out(eng, order)["ok"]:
			chk(false, "an exchange the rules refuse: %s" % order)
	chk(false, "the exchanges come to an end")
	return MANY_EXCHANGES


## Whoever meets enemies in a later mission who grow with his rank learns, but leaves the blow to others that would raise him.
func _test_modest() -> void:
	var eng := _cave()
	var foe := _foe(eng)
	var raven := _hero(eng, "Raven")
	var points := int(eng.state.get_owner_leader(foe)["rewards"]["leader_xp"])
	var usual := Worth.new(Temper.new(), Scout.new(eng))
	var modest := Worth.new(Temper.new({"modest": int(raven["id"])}), Scout.new(eng))
	raven.merge({"xp": 0, "xp_threshold": points + 1}, true)
	chk(modest.lesson(raven, foe, true) == usual.lesson(raven, foe, true), "modest: Raven learns like anybody else")
	raven["xp"] = 1
	chk(modest.lesson(raven, foe, true) < 0.0 and usual.lesson(raven, foe, true) > 0.0, "... until the next blow would raise him")
	raven["xp"] = points + 1
	chk(modest.lesson(raven, foe, true) == usual.lesson(raven, foe, true), "... and when he has been raised it does not matter any more")


## Every campaign the built-in player is watched in goes another way, always the same one for the same number.
func _test_style() -> void:
	var eng := _cave()
	var st := eng.state
	var usual := {"last_blow": 1.0, "fear": 1.0}
	var none := Style.new(0)
	chk(none.applied_to(usual, st, 0) == usual and none.words(st).is_empty() and none.favourite(st).is_empty(), "style: without a number he plays as usual")
	var first := {}
	var words := {}
	for number in range(1, 301):
		var style := Style.new(number)
		first[style.favourite(st)["name"]] = int(first.get(style.favourite(st)["name"], 0)) + 1
		words[style.words(st)] = true
	chk(first.size() == 5 and first.values().min() > 30, "style: every hero comes first in some campaigns: %s" % first)
	chk(words.size() > 40, "style: %d different ways in 300 campaigns" % words.size())
	var style := Style.new(7)
	var changed := style.applied_to(usual, st, 0)
	chk(changed == Style.new(7).applied_to(usual, st, 0) and int(changed["pupil"]) == int(style.favourite(st)["id"]), "style: the others leave the last blow to whom he raises")
	chk(not style.applied_to({"last_blow": 0.0}, st, 0).has("pupil"), "... unless it takes everybody's blows to win")
	chk(int(style.applied_to({"pupil": 20}, st, 0)["pupil"]) == 20, "... or the mission needs somebody else's promotion")
	chk(style.applied_to(usual, st, Style.TRIES) == usual, "style: after %d failed tries he plays as usual" % Style.TRIES)
	var favourite := style.favourite(st)
	chk(style.favourite(st, int(favourite["id"])) != favourite, "style: nobody is raised who must not be promoted yet")
	favourite["xp_threshold"] = 0
	chk(style.favourite(st) != favourite, "style: whoever has the highest rank makes room for the next one")
	st.style = 7
	eng.prepare_level(8, 1, true)
	chk(eng.state.style == 7 and eng.save_state()["style"] == 7, "style: it stays the same in the next mission and in a saved game")


## In some campaigns everybody gets a first promotion before somebody gets the second one, and where two classes are nearly
## as good as each other either may come; never one whose men could beat nobody any more.
func _test_promotions_of_a_style() -> void:
	var eng := _cave()
	var armitas := _hero(eng, "Armitas")
	eng.rules.take_class(armitas, eng.data.get_promo_class(HEALER))
	var good := Quartermaster.new(eng).good_ways(int(armitas["id"]))
	chk(good.size() == 1 and int(armitas["next_classes"][good[0]]) == NINJA_MASTER, "promotion: after the healer only the master of the ninja monks is good enough")
	var berettar := _hero(eng, "Berettar")
	var ways := Quartermaster.new(eng).good_ways(int(berettar["id"]))
	chk(ways == [0, 1], "promotion: both ways are open to Berettar")
	var taken := {}
	var stays := 0
	for number in range(1, 101):
		var style := Style.new(number)
		taken[style.way(berettar, ways)] = true
		berettar["rank"] = 1
		if style.favourite(eng.state) == berettar:
			berettar["rank"] = 2
			stays += 1 if style.favourite(eng.state) == berettar else 100
			berettar["rank"] = 1
	chk(taken.size() == 2 and Style.new(0).way(berettar, ways) == -1, "promotion: and he goes either in different campaigns")
	chk(stays % 100 > 0 and stays > 100, "promotion: some raise him on to the highest rank, others go on with the next hero")
	# Xhor joins in the middle of mission 12.
	eng.prepare_level(16, 1, false, 300)
	var xhor := _hero(eng, "Xhor")
	eng.prepare_level(12, 1, false, 300)
	eng.state.entities[int(xhor["id"])] = xhor
	chk(Quartermaster.new(eng).good_ways(int(xhor["id"])).size() == 2, "promotion: both ways are open to Xhor")
	var classes := range(1, 31).map(func(number: int) -> int:
		eng.state.style = number
		var player := AutoPlayer.new(eng)
		player.begin_mission(0)
		return int(xhor["next_classes"][player._way(int(xhor["id"]))]))
	chk(classes.count(KNIGHT) == 30, "... but mission 12 depends on his promotion, and he always goes the best way")


## The gold goes to the men who are worth most for it, whoever leads them: Armitas as a master of the ninja monks has them.
func _test_purchases() -> void:
	var usual := _hired({})
	var best := _hired({"spread": 1.0})
	var shared := _hired({"spread": 0.1})
	chk(best["men"]["Armitas"] == Quartermaster.MOST_MEN, "ninja monks for Armitas are worth most for the gold: %s" % best)
	chk(shared["men"].values().min() >= 2 and shared["men"]["Armitas"] < usual["men"]["Armitas"], "... but everybody gets some when a second man counts much less: %s" % shared)
	for hired: Dictionary in [usual, best, shared]:
		chk(hired["gold"] < 30, "... and nothing is left for which there would be another man: %d" % hired["gold"])
	var saved: int = _hired({"budget": 400})["gold"]
	chk(saved >= 500 and saved < 530, "... unless only so much may be spent: %d" % saved)


## The men of each leader and the gold that is left after the recruiting: 900 for five leaders, Armitas in the highest rank.
func _hired(numbers: Dictionary) -> Dictionary:
	var eng := DogEngine.new()
	eng.init_data()
	eng.set_party({"gold": 900, "heroes": {"Armitas": {"class": NINJA_MASTER}}}, 1)
	eng.prepare_level(8, 1, true)
	while true:
		var order := Quartermaster.new(eng, Temper.new(numbers)).recruit()
		if order.is_empty() or not Orders.carry_out(eng, order)["ok"]:
			break
	var men := {}
	for id: int in eng.state.recruiters:
		var lead := eng.state.get_entity(id)
		if not lead.is_empty():
			men[lead["name"]] = lead["unit_ids"].size()
	return {"men": men, "gold": eng.state.gold}


## Who has few LE left does not fight on: he gets out of reach, and rests where nobody can strike him.
func _test_wounded() -> void:
	chk(_orders_of_raven(9, 5).has("attack"), "a healthy hero strikes the enemy beside him")
	chk(_orders_of_raven(2, 9) == ["move"], "... with two LE he gets away from one who is well")
	chk(_orders_of_raven(4, 0) == ["rest"], "... and where nobody can strike him he rests")
	chk(_orders_of_raven(9, 0, 3) == ["rest_all"], "he waits for a wounded man and lets him rest")


## A magician strikes from afar, and only at leaders: how far is known from the rules.
func _test_magician() -> void:
	var eng := _cave()
	eng.state.round_num = 20
	var foe := _foe(eng)
	foe.merge({"le": 9, "mp": 8, "x": 22, "y": 21}, true)
	_put(eng, {"Raven": Vector2i(22, 28)})
	_hero(eng, "Raven")["le"] = 2
	eng.state.fog_mask.fill(0)
	var scout := Scout.new(eng)
	scout.begin_round()
	for find_out: Callable in scout.survey():
		find_out.call()
	var worth := Worth.new(Temper.new(), scout)
	var raven := _hero(eng, "Raven")
	var reach := eng.ai.spell_radius(foe)
	chk(worth.danger(raven, Vector2i(22, 21 + reach), 2) > 0.0 and worth.danger(raven, Vector2i(22, 22 + reach), 2) == 0.0, "the spell of a magician is a danger to a leader up to %d cells away" % reach)
	var man := raven.duplicate()
	man["kind"] = "unit"
	chk(scout.is_safe(man, Scout.idx_of(raven)) and not scout.is_safe(raven, Scout.idx_of(raven)), "... not to a man")


## Who strikes from a hill strikes harder.
func _test_footing() -> void:
	var eng := _danger()
	var raven := _hero(eng, "Raven")
	var at := Scout.cell_of(raven)
	_foe(eng).merge({"ap": 9, "mp": 0, "y": at.y - 2}, true)
	eng.state.rebuild_occupancy()
	var lost := []
	for bonus: int in [0, 2]:
		var ground: Array = eng.data.tile_table.filter(func(tile: Dictionary) -> bool: return int(tile["foot"]["bonus"]) == bonus and int(tile["foot"]["cost"]) < 1000)
		eng.data.levels_by_id[7]["terrain"] = {"99": eng.data.tile_table.find(ground[0])}
		for side: Vector2i in DogData.CARDINAL_DIRS:
			eng.state.map_grid[DogState.cell_idx(at.x + side.x, at.y + side.y)] = 99
		lost.append(Worth.new(Temper.new(), _surveyed(eng)).dangers.losses(raven, at, 9))
	chk(lost[1] > lost[0] + 1.5, "a blow from better ground costs more: %.1f, not %.1f" % [lost[1], lost[0]])


## A battle in which no enemy falls does not go on for ever because everybody waits for the others.
func _test_standstill() -> void:
	var scout := Scout.new(_cave())
	var worth := Worth.new(Temper.new(), scout)
	chk(worth.endurance() == 1.0, "at first a leader waits for the others")
	scout.past.in_vain = 30
	chk(worth.endurance() < 0.2, "... after thirty rounds of fighting without a fallen enemy hardly any more")
	_test_courage()
	_test_past()


## What counts as a round in which nothing happens: a fight does not once no enemy has fallen for long, and whoever goes back
## and forth does not get on.
func _test_past() -> void:
	var past := Past.new()
	past.begin_round(2, 0.0, 0, [], true)
	var calm := []
	for i in Past.IN_VAIN + 2:
		past.has_fought = true
		past.begin_round(3 + i, 0.0, 0, [], true)
		calm.append(past.calm)
	chk(calm[0] == 0 and calm[-1] > 0, "past: a fight is a fight until no enemy has fallen in %d rounds" % Past.IN_VAIN)
	past.begin_round(40, 0.0, 1, [], true)
	chk(past.standstill == 0 and past.in_vain == 0, "past: ... or until one falls")
	past.begin_round(41, 0.0, 1, [{"id": 9, "x": 8, "y": 8}], false)
	chk(past.standstill == 1 and past.in_vain == 0, "past: far from all enemies nobody fights in vain on a march")
	for i in 4:
		past.begin_round(42 + i, 0.0, 1, [{"id": 9, "x": 8, "y": 8}], false)
	chk(past.idle > 0 and past.in_vain > 0, "past: ... but whoever stands still there waits in vain")
	var idle := func(columns: Array) -> int:
		var walker := Past.new()
		for i: int in columns.size():
			walker.begin_round(3 + i, 0.0, 0, [{"id": 9, "x": columns[i], "y": 8}], false)
		return walker.idle
	chk(idle.call([8, 14, 20, 26, 32]) == 0 and idle.call([8, 14, 8, 14, 8]) == 3, "past: a march gets on, going back and forth does not")
	for ids: Array in [[5], [5, 6]]:
		past.note_the_wounded(ids)
	var twice := past.wounded
	past.note_the_wounded([6])
	chk(twice == {5: 2, 6: 1} and past.wounded == {6: 2}, "past: for how many rounds in a row an enemy leader has been wounded")
	past.recall(Past.FRESH)
	past.seen[[1, "X"]] = Vector2i.ONE
	var other := Past.new()
	other.recall(past.memory())
	other.seen.clear()
	chk(past.seen.size() == 1 and Past.FRESH["seen"].is_empty(), "past: what is remembered is a copy")


## Who must not fall keeps out of danger, but not for ever: when nobody has got on for long he goes on like the others; the
## eager one grows bolder on a march, too.
func _test_courage() -> void:
	var eng := _cave()
	eng.state.fog_mask.fill(0)
	var raven := _hero(eng, "Raven")
	_foe(eng).merge({"le": 9, "x": int(raven["x"]) + 1, "y": int(raven["y"])}, true)
	var danger := func(calm: int, idle: int, eager: float) -> float:
		var scout := Scout.new(eng)
		scout.past.calm = calm
		scout.past.idle = idle
		_look_again(scout)
		return Worth.new(Temper.new({"eager": eager}), scout).danger(raven, Scout.cell_of(raven), 5)
	var usual: float = danger.call(0, 0, 0.0)
	chk(usual > 0.0 and danger.call(30, 30, 0.0) < 0.1 * usual, "who must not fall goes on when nothing happens any more")
	chk(danger.call(30, 0, 0.0) == usual and danger.call(30, 0, 1.0) < 0.1 * usual, "... on a march only the eager one does")


## Lava or water has closed the way to the goal: the player looks out for that, and when nothing happens any more he gives
## the mission up. An endless battle he gives up too, only later.
func _test_hopeless() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 1)
	var before := eng.copy()
	var later := Commander.fresh().merged({"standstill": 20}, true)
	chk(not Foresight.closes_the_way(before, Commander.fresh(), eng, later) and Commander.hopeless(eng, later).is_empty(), "as long as there is a way the mission goes on")
	_wall_in(eng, _hero(eng, "Raven"))
	chk(Foresight.closes_the_way(before, Commander.fresh(), eng, later), "a round that closes the only way to the goal is a loss")
	chk(Commander.hopeless(eng, later) == "no_way" and Commander.hopeless(eng, Commander.fresh()).is_empty(), "... and when nothing happens then the mission is given up")
	for walled: bool in [false, true]:
		var hunt := DogEngine.new()
		Fixture.start(hunt, 6)
		var prey: Dictionary = hunt.state.get_entity(Commander.errands_for(hunt, later)._scout.goal["foes"][0])
		if walled:
			_wall_in(hunt, prey)
		chk((Commander.hopeless(hunt, later) == "no_way") == walled, "... who has to be defeated is %s" % ("out of reach" if walled else "within reach"))
	chk(Commander.hopeless(before, later.merged({"standstill": Commander.ENDLESS}, true)) == "standstill", "100 rounds without a fallen enemy are enough too")


## Mission 4 can hardly be won without Armitas in the second rank: when mission 3 cannot teach him enough any more it is
## better begun again. Who takes over only then goes on, and nobody tries it for ever.
func _test_promotion_out_of_reach() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 3)
	var armitas := _hero(eng, "Armitas")
	armitas["rank"] = 1
	armitas["xp"] = int(armitas["xp_threshold"]) - 20
	var player := AutoPlayer.new(eng)
	player.think(0.0)
	chk(player.given_up().is_empty(), "as long as the enemies who are left can teach Armitas enough the mission goes on")
	for f: Dictionary in eng.state.entities.values():
		if not eng.state.is_allied_to_player(f):
			f["le"] = 0
	chk(player.given_up() == "held_back", "... and when they cannot any more it is begun again")
	var successor := AutoPlayer.new(eng)
	successor.think(0.0)
	chk(successor.given_up().is_empty(), "... but not by somebody who takes over only then")
	armitas["xp"] = armitas["xp_threshold"]
	chk(player.given_up().is_empty(), "... nor when he has just earned his promotion")
	armitas["xp"] = 0
	player._tries = AutoPlayer.TRIES_FOR_A_RANK
	chk(player.given_up().is_empty(), "... nor after so many attempts")


## The guards of mission 12 are the stronger the stronger Raven is: a mission that promotes him before is begun again.
func _test_promotion_too_early() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 8)
	var raven := _hero(eng, "Raven")
	var player := AutoPlayer.new(eng)
	player.think(0.0)
	chk(player.given_up().is_empty(), "as long as Raven keeps his rank the mission goes on")
	raven["xp"] = raven["xp_threshold"]
	chk(player.given_up() == "too_early", "... and when he earns a promotion before mission 12 it is begun again")
	var successor := AutoPlayer.new(eng)
	successor.think(0.0)
	chk(successor.given_up().is_empty(), "... but not when he had it before")


## A bold player cares little for what the enemies do after his blow, but not where a death is the defeat.
func _test_dread() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 4)
	var raven := _hero(eng, "Raven")
	var berettar := _hero(eng, "Berettar")
	var bold := {"leader_fear": 0.1, "aftermath": 0.1}
	var worths := [bold, bold.merged({"dread": 0.7})].map(func(numbers: Dictionary) -> Worth: return Worth.new(Temper.new(numbers), Scout.new(eng)))
	chk(worths[0].aftermath(raven) == 0.1 and worths[1].aftermath(raven) == 0.7, "what comes after his blow counts more for Raven than for a bold player")
	chk(worths[1].aftermath(berettar) == 0.1, "... but not for Berettar, whom the mission can lose")
	var dread := worths.map(func(worth: Worth) -> float: return worth._dread(raven, 9, 8.0))
	chk(dread[1] > 2.0 * dread[0], "... and so does what threatens him where he stops: %s" % [dread])


## No experience is worth the toss of a coin that a leader may fall by, while a small risk belongs to every fight.
func _test_gamble() -> void:
	var eng := _cave()
	var raven := _hero(eng, "Raven")
	var worth := Worth.new(Temper.new(), _surveyed(eng))
	chk(worth._gamble(raven, 0.5) > 200.0, "a fight Raven falls in half of the time costs him much more")
	chk(worth._gamble(raven, 0.02) < 1.0, "... and one that is nearly safe hardly more than its wounds")
	chk(worth._gamble(_foe(eng), 0.5) == 0.0 and worth._gamble(_man_of(eng, raven), 0.5) == 0.0, "... nor does the death of an enemy or of a man count more")


## Closes the ground round a figure.
func _wall_in(eng: DogEngine, f: Dictionary) -> void:
	var st := eng.state
	var walls := Array(st.map_grid).filter(func(tile: int) -> bool: return tile > 0 and eng.data.tile_move_cost(st.level, tile, 0) >= 3000)
	for y in range(-1, 2):
		for x in range(-1, 2):
			if x != 0 or y != 0:
				st.map_grid[DogState.cell_idx(int(f["x"]) + x, int(f["y"]) + y)] = walls[0]


## Nobody can be at the edge of the map before Rangor: they follow him instead of going round the whole country.
func _test_fugitive() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 4)
	var leaders := eng.state.entities.values().filter(func(f: Dictionary) -> bool: return Scout.is_hero(eng.state, f) and int(f["faction"]) == 0)
	var ways := leaders.map(func(f: Dictionary) -> int: return -int(f["y"]))
	for _round in 3:
		_orders(eng)
	for i in leaders.size():
		ways[i] += int(leaders[i]["y"])
	chk(leaders.size() >= 3 and ways.max() < 0 and ways.min() <= -5, "mission 4: all go north after Rangor: %s" % [ways])


## Whoever is on Rangor's way north heads him off; while rats hold him up everybody goes straight to him.
func _test_held_up() -> void:
	for is_held: bool in [false, true]:
		var eng := DogEngine.new()
		Fixture.start(eng, 4)
		eng.state.fog_mask.fill(0)
		_put(eng, {"Raven": Vector2i(40, 12)})
		var rangor := _hero(eng, "Rangor")
		if is_held:
			_hero(eng, "Wüstenratte").merge({"x": int(rangor["x"]) + 2, "y": rangor["y"]}, true)
			eng.state.rebuild_occupancy()
		eng.state.fog_mask.fill(0)
		var scout := Scout.new(eng)
		scout.look()
		var way := Plan.new(Temper.new(), scout).way_of(_hero(eng, "Raven"))
		var aim := way.find(Array(way).min())
		chk((aim == Scout.idx_of(rangor)) == is_held, "mission 4: Raven %s" % ["goes straight to Rangor, whom rats hold up" if is_held else "heads Rangor off"])


## As long as no enemy is near whoever is foremost goes first, also a leader before his men, so that those behind find room.
func _test_march() -> void:
	for case: Array in [["no enemy in sight", 1.0, 0, true], ["an enemy near", 1.0, Column.CONTACT, false], ["an enemy far away", 1.0, Column.CONTACT + 1, true], ["mission 12", 0.0, 0, false]]:
		var eng := _on_the_road()
		var raven := _hero(eng, "Raven")
		var man := eng.state.get_entity(int(raven["unit_ids"][0]))
		var at := Scout.cell_of(raven)
		var temper := Temper.new({"column": case[1]})
		var scout := _surveyed(eng)
		if case[2] > 0:
			scout.foes = [_foe(eng).duplicate()]
			scout.foes[0].merge({"le": 9, "x": at.x + case[2], "y": at.y}, true)
		var column := Column.new(temper, scout, Plan.new(temper, scout))
		chk(column.is_marching(man) == case[3], "%s: the group %s" % [case[0], "marches" if case[3] else "is in order of battle"])
		var far := int(eng.rules.command_radius(raven) + eng.rules.get_entity_bw(raven))
		chk(column.is_in_command(raven, at + Vector2i(far, 0)) == case[3], "... %s" % ("the men go as far as their leader can follow" if case[3] else "the men stay where he commands them"))
		if case[2] == 0:
			var walks := _orders(eng, {}, 0, temper).map(func(order: Dictionary) -> int: return int(order.get("unit_id", -1)))
			chk(walks.slice(0, 2) == ([raven["id"], man["id"]] if case[3] else [man["id"], raven["id"]]), "... %s goes first" % ("Raven, who is the foremost," if case[3] else "his man"))


## Raven on his way to the ship, one of his men right behind him, and nobody else.
func _on_the_road() -> DogEngine:
	var eng := DogEngine.new()
	Fixture.start(eng, 8)
	var raven := _hero(eng, "Raven")
	for f: Dictionary in eng.state.entities.values():
		if f != raven:
			f.merge({"x": -1, "y": -1, "le": 0}, true)
	eng.state.rebuild_occupancy()
	eng.state.fog_mask.fill(0)
	var here := Scout.cell_of(raven)
	var ahead := DogState.idx_to_xy(Ways.path(Plan.new(Temper.new(), _surveyed(eng)).way_of(raven), Scout.idx_of(raven))[0])
	_man_of(eng, raven).merge({"x": here.x, "y": here.y}, true)
	raven.merge({"x": ahead.x, "y": ahead.y}, true)
	eng.state.rebuild_occupancy()
	return eng


## Only a leader who is much stronger than all enemies in sight goes before his men.
func _test_champion() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 7)
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	var armitas := _hero(eng, "Armitas")
	var temper := Temper.new()
	var column := Column.new(temper, scout, Plan.new(temper, scout))
	var strongest := 0
	for foe: Dictionary in scout.foes.filter(scout.is_led):
		strongest = maxi(strongest, scout.power_of_foe(foe).x + scout.power_of_foe(foe).y)
	var has := scout.power(armitas, Scout.cell_of(armitas))
	var lead: int = strongest + Column.LEAD - has.x - has.y
	for more: int in [lead - 1, lead]:
		var hero := armitas.duplicate()
		hero["ap"] = int(armitas["ap"]) + more
		chk(column.is_champion(hero) == (more == lead), "%d points above everybody in sight: Armitas %s before his men" % [Column.LEAD + more - lead, "goes" if more == lead else "does not go"])
		hero["le"] = Column.FIT - 1
		chk(not column.is_champion(hero), "... and not with %d LE" % hero["le"])


## A leader has to pull a lever at the end of a passage full of men: after a while they step back, and the other leaders too.
func _test_jam() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 11)
	eng.state.fog_mask.fill(0)
	for f: Dictionary in _foes(eng):
		f["le"] = 0
	_put(eng, {"Raven": Vector2i(12, 6), "Armitas": Vector2i(12, 7)})
	var man: Dictionary = eng.state.entities.values().filter(func(f: Dictionary) -> bool: return f.get("owner_id") == _hero(eng, "Raven")["id"])[0]
	for calm: int in [0, 20]:
		var scout := Scout.new(eng)
		scout.past.calm = calm
		scout.look()
		var plan := Plan.new(Temper.new(), scout)
		var rooms := [_hero(eng, "Raven"), _hero(eng, "Armitas"), man].map(Column.new(Temper.new(), scout, plan).room_before)
		var first: float = plan.way_of(_hero(eng, "Raven"))[Scout.idx_of(_hero(eng, "Raven"))] / 256.0
		if calm == 0:
			chk(rooms[0] == 0.0 and rooms[1] == 0.0, "a lever: at first every leader goes there: %s" % [rooms])
		else:
			chk(rooms[0] == 0.0 and rooms[1] > first + 5.0 and rooms[2] > first + 5.0, "... when nothing goes on the others make room for the foremost: %s" % [rooms])


## Men who fill a passage go ahead, also to where their leader cannot command them, when he cannot take a step behind them.
func _test_stuck_behind_his_men() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 11)
	eng.state.fog_mask.fill(0)
	var raven := _hero(eng, "Raven")
	var armitas := _hero(eng, "Armitas")
	for f: Dictionary in eng.state.entities.values():
		if f != raven and f != armitas:
			f.merge({"le": 0, "x": -1, "y": -1}, true)
	var men := []
	for x in range(18, 25):
		for y: int in [19, 20]:
			if eng.data.tile_move_cost(11, eng.state.get_tile(x, y), 0) < 3000 and men.size() < 16:
				men.append(Vector2i(x, y))
	for i in men.size():
		_man_of(eng, raven if i < 8 else armitas, i % 8).merge({"x": men[i].x, "y": men[i].y}, true)
	_put(eng, {"Raven": Vector2i(25, 19), "Armitas": Vector2i(25, 20)})
	for case: Array in [[0, false], [5, true]]:
		var scout := Scout.new(eng)
		scout.past.calm = case[0]
		scout.look()
		var plan := Plan.new(Temper.new(), scout)
		chk(plan.is_held_up(raven) == case[1], "after %d rounds without a fight Raven is %s behind the men" % [case[0], "stuck" if case[1] else "only waiting"])
	var scout := Scout.new(eng)
	scout.past.calm = 5
	eng.state.get_entity(int(armitas["unit_ids"][0])).merge({"le": 0, "x": -1, "y": -1}, true)
	eng.state.rebuild_occupancy()
	scout.look()
	chk(not Plan.new(Temper.new(), scout).is_held_up(raven), "... and not when there is a free cell")


## Two rounds before the ship Raven has the gangway to himself: nobody fights on it, though enemies can strike there.
func _test_gangway() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 8)
	for f: Dictionary in eng.state.entities.values():
		if f != _hero(eng, "Raven") and f != _hero(eng, "Berettar"):
			f["le"] = 0
			f["x"] = -1
	var foe := _foe(eng)
	foe.merge({"le": 9, "x": 24, "y": 18}, true)
	_put(eng, {"Raven": Vector2i(22, 20), "Berettar": Vector2i(23, 21)})
	var scout := Scout.new(eng)
	for look: Callable in scout.survey():
		look.call()
	var column := Column.new(Temper.new(), scout, Plan.new(Temper.new(), scout))
	var ship := DogState.cell_idx(25, 19)
	chk(scout.is_threatened(ship) and column.is_in_the_way(_hero(eng, "Berettar"), ship) and not column.is_in_the_way(_hero(eng, "Raven"), ship),
		"the way to the ship is Raven's")
	chk(not Commander.new(eng)._free_cells(_hero(eng, "Raven")).is_empty(), "... and he can use it")


## An ally whose death is the defeat fights alone and far away: whoever has to reach the ship hurries.
func _test_allies() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 8)
	var foe := _foe(eng)
	for f: Dictionary in _foes(eng):
		if f != foe:
			f["le"] = 0
	var skarla := _hero(eng, "Skarla")
	var patience: Array = []
	for near: bool in [false, true]:
		if near:
			skarla["le"] = 5
			for man in skarla["unit_ids"]:
				eng.state.get_entity(man)["le"] = 0
			foe.merge({"x": int(skarla["x"]) + 1, "y": int(skarla["y"])}, true)
		var scout := Scout.new(eng)
		for look: Callable in scout.survey():
			look.call()
		patience.append(Worth.new(Temper.new(), scout).patience())
	chk(patience[0] == 1.0 and patience[1] < 0.5, "an ally in need: the time gets short: %s" % [patience])


## The mission wants all enemies dead, and an ally whose death is the defeat fights one of them alone: nobody looks on any
## longer than he has others to fight.
func _test_ally_in_a_fight() -> void:
	var patience: Array = []
	for others: int in [1, 0]:
		var eng := DogEngine.new()
		Fixture.start(eng, 3)
		var rangor := _hero(eng, "Rangor")
		for f: Dictionary in _foes(eng):
			if str(f["name"]) != "Ghorlan":
				f["le"] = 9 if f == rangor and others > 0 else 0
		var keulosso := _hero(eng, "Keulosso")
		keulosso["le"] = 5
		for man in keulosso["unit_ids"]:
			eng.state.get_entity(man)["le"] = 0
		_put(eng, {"Keulosso": Vector2i(31, 20), "Ghorlan": Vector2i(31, 21)})
		eng.state.fog_mask.fill(0)
		var scout := Scout.new(eng)
		for look: Callable in scout.survey():
			look.call()
		patience.append(Worth.new(Temper.new(), scout).patience())
	chk(patience[0] == 1.0 and patience[1] < 0.5, "he is helped as soon as nobody else is left: %s" % [patience])


## Lava rises behind the player: he sees how long his way stays open and is in a hurry.
## Who takes a longer way for it goes round a slow enemy he does not have to fight, but not round one as fast as himself.
func _test_detour() -> void:
	for case: Array in [[0.0, 3, false], [3.0, 3, true], [3.0, 9, false]]:
		var eng := DogEngine.new()
		Fixture.start(eng, 2)
		_foe(eng).merge({"x": 31, "y": 30, "bw": case[1], "ghoul": false}, true)
		_put(eng, {"Raven": Vector2i(31, 45)})
		eng.state.fog_mask.fill(0)
		var scout := Scout.new(eng, 0.0, case[0])
		scout.look()
		var raven := _hero(eng, "Raven")
		var reach: Dictionary = scout._strikes_of(_foe(eng))
		var struck := Array(Ways.path(scout.way_to(scout.goal["cells"], raven), Scout.idx_of(raven))).filter(func(idx: int) -> bool: return reach.has(idx)).size()
		chk((struck == 0) == case[2], "the way leads %s an enemy with %d points of movement for a detour of %d (%d cells he can strike)" % ["round" if case[2] else "past", case[1], case[0], struck])


## On the volcano all go with Raven, who has to get to the bridge, and stay together: there the enemies come.
func _test_together() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 10)
	var scout := Scout.new(eng)
	scout.look()
	var bridge: Array = scout.goal["cells"]
	chk(scout.goals.brings_armies(bridge), "volcano: at the bridge new enemies appear")
	var raven := _hero(eng, "Raven")
	var others: Array = scout.own().filter(func(f: Dictionary) -> bool: return Scout.is_leader(f) and f != raven)
	for together: float in [0.0, 1.0]:
		var plan := Plan.new(Temper.new({"together": together}), scout)
		var way := scout.way_to(bridge, raven)
		var far := way[Scout.idx_of(raven)]
		var nearer := others.filter(func(f: Dictionary) -> bool: return plan.way_of(f)[Scout.idx_of(raven)] < far)
		chk((nearer.size() == others.size()) == (together > 0.0), "volcano: the others go %s" % ("with Raven" if together > 0.0 else "to the bridge on their own"))
	var on := Vector2i(int(raven["x"]), int(raven["y"]))
	var ahead: Vector2i = DogState.idx_to_xy(Ways.path(scout.way_to(bridge, raven), Scout.idx_of(raven))[3])
	for step: Vector2i in [ahead - on, on - ahead]:
		var foe := _foe(eng)
		foe.merge({"x": on.x + step.x, "y": on.y + step.y}, true)
		scout.foes = [foe]
		var plan := Plan.new(Temper.new({"together": 1.0}), scout)
		var turned := others.filter(func(f: Dictionary) -> bool: return plan.way_of(f)[Scout.idx_of(foe)] == 0).map(func(f: Dictionary) -> String: return f["name"])
		var is_behind := step == on - ahead
		chk(turned.is_empty() != is_behind and not turned.has("Nyana"), "volcano: %s turn against an enemy %s Raven" % [turned, "behind" if is_behind else "ahead of"])
	var places := {"Raven": bridge[0] + Vector2i(-3, 1), "Armitas": bridge[0] + Vector2i(-4, 1), "Cerano": bridge[0] + Vector2i(-4, 2), "Berettar": bridge[0] + Vector2i(-5, 1), "Nyana": bridge[0] + Vector2i(-5, 2)}
	for f: Dictionary in eng.state.entities.values():
		if str(f["kind"]) != "lead" and int(eng.state.get_owner_leader(f).get("faction", 2)) == 0:
			f.merge({"le": 0, "x": -1, "y": -1}, true)
	_put(eng, places)
	var rooms: Array = [9, 5].map(func(le: int) -> float:
		_hero(eng, "Nyana")["le"] = le
		scout.look()
		var temper := Temper.new({"together": 1.0})
		return Column.new(temper, scout, Plan.new(temper, scout)).room_before(raven))
	chk(rooms == [0.0, Column.ROOM], "volcano: Raven steps onto the bridge when all are there and well, not before")


## When the time is short wounds hardly count any more, mortal danger still does, and who has to get somewhere hurries and
## takes his chance: too late is a defeat, too.
func _test_short_time() -> void:
	var eng := _cave()
	_put(eng, {"Raven": Vector2i(17, 4), "Cerano": Vector2i(16, 4), "Armitas": Vector2i(15, 5), "Nyana": Vector2i(16, 5), "Berettar": Vector2i(22, 27)})
	eng.state.round_num = 50
	_play_round(eng)
	var raven := _hero(eng, "Raven")
	for f: Dictionary in _foes(eng):
		f["le"] = 0
	_foe(eng).merge({"le": 9, "ap": 18, "equip_ap_bonus": 0, "mp": 0, "x": int(raven["x"]), "y": int(raven["y"]) + 1}, true)
	var nyana := _hero(eng, "Nyana")
	for f: Dictionary in [raven, nyana]:
		f.merge({"vp": 15, "equip_vp_bonus": 0}, true)
	var free := Scout.new(eng).sides(Scout.cell_of(_foe(eng))).filter(func(at: Vector2i) -> bool: return at != Scout.cell_of(raven))
	_put(eng, {"Nyana": free[0]})
	eng.state.fog_mask.fill(0)
	var scout := Scout.new(eng)
	scout.goals.recall({"level": 7, "happened": {"lever1": 1, "lever2": 50}})
	for look: Callable in scout.survey():
		look.call()
	var measured: Array = [false, true].map(func(is_short: bool) -> Array:
		eng.state.collapse_active = is_short
		var temper := Temper.new({"hurry": 500.0})
		var worth := Worth.new(temper, scout)
		var plan := Plan.new(temper, scout)
		var shields := Shields.new(temper, scout, worth, plan)
		plan.way_of(raven)
		var step: float = March.new(temper, scout, worth, shields, Strikes.new(temper, scout, worth, shields, plan), plan, Column.new(temper, scout, plan), Huddle.new(temper, scout, worth))._walker_of(raven).step
		return [worth.danger(nyana, Scout.cell_of(nyana), 9), worth.danger(nyana, Scout.cell_of(nyana), 2), worth.danger(raven, Scout.cell_of(raven), 2), step])
	var calm: Array = measured[0]
	var hasty: Array = measured[1]
	chk(hasty[0] < 0.3 * calm[0] and hasty[1] > 0.4 * calm[1], "short of time: wounds count little (%.1f, before %.1f), mortal danger more (%.1f, before %.1f)" % [hasty[0], calm[0], hasty[1], calm[1]])
	chk(hasty[2] < 0.3 * calm[2] and hasty[3] > 1.5 * calm[3], "... and Raven takes his chance (%.1f, before %.1f) and hurries (%.1f for a step, before %.1f)" % [hasty[2], calm[2], hasty[3], calm[3]])


func _test_lava() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 10)
	chk(Floods.closing(eng).is_empty(), "no lava before the volcano has erupted")
	_put(eng, {"Raven": Vector2i(47, 5)})
	var raven := _hero(eng, "Raven")
	eng.move_unit(int(raven["id"]), 48, 4)
	var closing := Floods.closing(eng)
	chk(closing.size() > 200 and closing.values().min() >= 0 and closing.values().max() > 20, "the lava closes %d cells, the last ones in %d rounds" % [closing.size(), closing.values().max()])
	var scout := Scout.new(eng)
	scout.look()
	chk((scout.goal.get("cells", []) as Array).has(Vector2i(2, 40)) and Worth.new(Temper.new(), scout).patience() < 0.5, "... and Raven has no time to lose")
	var late: Array = [0, 30].map(func(waves: int) -> bool:
		eng.state.flood_cursors["floodl10.tab"]["pos"] = int(eng.state.flood_cursors["floodl10.tab"]["pos"]) + waves
		scout.look()
		return Plan.new(Temper.new(), scout).errands.is_too_late())
	chk(late == [false, true], "... it is too late as soon as the lava closes every way before he can be there")


## Nobody stays where the lava comes next or cuts him off: the rock stays open for ever, only Raven has to leave it.
func _test_refuge() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 10)
	_put(eng, {"Raven": Vector2i(47, 5)})
	var raven := _hero(eng, "Raven")
	eng.move_unit(int(raven["id"]), 48, 4)
	for f: Dictionary in eng.state.entities.values():
		if f != raven and str(f["name"]) != "Nyana":
			f.merge({"le": 0, "x": -1, "y": -1}, true)
	var scout := Scout.new(eng)
	scout.look()
	var nyana := _hero(eng, "Nyana")
	var closing := scout.closing()
	var rock := DogState.cell_idx(30, 4)
	var corridor := DogState.cell_idx(37, 10)
	var shore := DogState.cell_idx(2, 41)
	chk(scout.rounds_left(nyana, rock) == INF and scout.rounds_left(nyana, corridor) == float(closing[corridor]), "lava: the rock stays open, the corridor beside it can be left as long as it is there (%d rounds)" % closing[corridor])
	chk(scout.rounds_left(nyana, shore) < closing[shore] - 5 and scout.rounds_left(raven, shore) > closing[shore] - 1, "... from the shore Nyana has to leave long before the lava is there (%.1f rounds, it comes in %d), Raven has the boat" % [scout.rounds_left(nyana, shore), closing[shore]])
	eng.state.flood_cursors["floodl10.tab"]["pos"] = int(eng.state.flood_cursors["floodl10.tab"]["pos"]) + int(closing[corridor])
	_put(eng, {"Raven": Vector2i(17, 4), "Nyana": Vector2i(37, 10)})
	eng.state.fog_mask.fill(0)
	scout.look()
	scout.begin_round()
	var worth := Worth.new(Temper.new(), scout)
	chk(worth.doom(nyana, rock) == 0.0 and worth.doom(nyana, corridor) > worth.of(nyana) and not scout.is_safe(nyana, corridor), "... whoever stays where it comes next is lost")
	_play_round(eng)
	chk(int(nyana["le"]) > 0, "... Nyana goes before the ground melts (to %s)" % Scout.cell_of(nyana))


## What Raven does in the cave with so many LE beside an enemy who has so many, and a man of his.
func _orders_of_raven(le: int, le_of_foe: int, le_of_man: int = 0) -> Array:
	var eng := _cave()
	var st := eng.state
	st.round_num = 20
	var raven := _hero(eng, "Raven")
	raven.merge({"le": le, "ap": 16, "vp": 12, "x": 22, "y": 28}, true)
	var foe := _foe(eng)
	if le_of_foe > 0:
		foe.merge({"le": le_of_foe, "ap": 14, "vp": 10, "mp": 0, "x": 22, "y": 27}, true)
	if le_of_man > 0:
		var man: Dictionary = st.entities.values().filter(func(f: Dictionary) -> bool: return str(f["kind"]) != "lead")[0]
		man.merge({"le": le_of_man, "x": 21, "y": 28, "owner_id": int(raven["id"])}, true)
		raven["unit_ids"] = [int(man["id"])]
	st.rebuild_occupancy()
	st.fog_mask.fill(0)
	var id := int(raven["id"])
	return _orders(eng).filter(func(o: Dictionary) -> bool:
		return id in [o.get("unit_id"), o.get("attacker_id"), o.get("caster_id"), o.get("leader_id")]).map(func(o: Dictionary) -> String: return o["action"])


## In the last mission an army takes the place of the one before a round after its three leaders have fallen, eight times.
func _test_waves() -> void:
	var eng := DogEngine.new()
	eng.init_data()
	eng.prepare_level(16, 1, false, 300)
	eng.deploy_level(false)
	eng.state.fog_mask.fill(0)
	var goals := Goals.new(eng)
	goals.now()
	eng.end_turn()
	var first: Array = goals.now().get("foes", [])
	chk(first.size() == 3 and goals.armies_to_come().size() == 21, "waves: the leaders of the first one have to fall, seven are still to come")
	for id: int in first:
		eng.state.get_entity(id)["le"] = 0
	goals.now()
	goals.now()
	chk(goals.armies_to_come().size() == 18, "waves: with the first one beaten only the second one is on its way")
	eng.end_turn()
	chk(goals.now().get("foes", []).size() == 3 and goals.armies_to_come().size() == 18, "waves: the leaders of the second one are next")


## Somebody patient lets the enemies come; in the long run he goes, too.
func _test_waiting() -> void:
	var eng := DogEngine.new()
	eng.init_data()
	eng.prepare_level(16, 1, false, 300)
	eng.deploy_level(false)
	eng.state.fog_mask.fill(0)
	eng.end_turn()
	chk(_goes_to_the_enemy(eng, 0.0, 0) and not _goes_to_the_enemy(eng, 10.0, 0), "waiting: only the impatient one goes to meet the armies he has seen")
	chk(_goes_to_the_enemy(eng, 10.0, 10), "waiting: after ten quiet rounds the patient one goes as well")
	chk(_goes_to_the_enemy(eng, 10.0, 5, false), "waiting: nobody waits for enemies who hold their place")
	chk(_goes_to_the_enemy(eng, 10.0, 0, true, Past.IN_VAIN) and not _goes_to_the_enemy(eng, 6.0, 0, true, Past.IN_VAIN - 1),
		"waiting: ... and so he does when fights go on in which no enemy falls, but not too soon")
	var scout := Scout.new(eng, 10.0)
	scout.look()
	scout.past.lull = 12
	scout.past.standstill = 30
	scout.look()
	chk(scout.past.lull == 12 and scout.past.standstill == 30, "waiting: who has been seen before is nobody new")
	_foe(eng)["name"] = "Another one"
	scout.look()
	chk(scout.past.lull == 0, "waiting: ... but an army is that takes the place of a fallen one")
	chk(scout.past.standstill == 30, "waiting: ... though a new army alone makes nobody timid again: no enemy has fallen")


## Whether the way of Raven's group leads to an enemy leader for somebody who waits for so many rounds, so many quiet ones
## after the enemies have come into sight, who march or stay where they are, and so many without a fallen one.
func _goes_to_the_enemy(eng: DogEngine, wait: float, quiet: int, are_marching := true, in_vain := 0) -> bool:
	var scout := Scout.new(eng, wait)
	scout.look()
	scout.past.lull = quiet
	scout.past.standstill = in_vain
	if are_marching:
		for who: Array in scout.past.seen:
			scout.past.seen[who] += Vector2i(0, -5)
	var way := Plan.new(Temper.new(), scout).way_of(_hero(eng, "Raven"))
	return _foes(eng).any(func(foe: Dictionary) -> bool: return way[Scout.idx_of(foe)] == 0)


## When a leader falls his men stand still: nobody is afraid of them, and one who blocks the way is struck.
func _test_leaderless() -> void:
	var eng := _cave()
	var foe := _foe(eng)
	var man := _man_of(eng, foe)
	var raven := _hero(eng, "Raven")
	_put(eng, {"Raven": Vector2i(17, 37)})
	foe.merge({"le": 9, "x": 2, "y": 2}, true)
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	var way: Array = Array(Ways.path(Plan.new(Temper.new(), scout).way_of(raven), Scout.idx_of(raven))).map(DogState.idx_to_xy)
	var narrow := range(1, way.size()).filter(func(i: int) -> bool: return scout.sides(way[i]).size() == 2 and scout.sides(way[i - 1]).size() == 2)
	var on: Vector2i = way[narrow[0]]
	_put(eng, {"Raven": way[narrow[0] - 1]})
	man.merge({"le": 9, "ap": 20, "vp": 5, "x": on.x, "y": on.y}, true)
	for has_leader: bool in [true, false]:
		foe["le"] = 9 if has_leader else 0
		eng.state.rebuild_occupancy()
		scout = _surveyed(eng)
		chk(scout.is_threatened(Scout.idx_of(raven)) == has_leader, "an enemy beside Raven is %s" % ("a threat" if has_leader else "none once his leader has fallen"))
	var worth := Worth.new(Temper.new(), scout)
	chk(worth.is_harmless(man), "... then he counts as harmless")
	chk(worth.harm(man, 9, 4.0) > 0.4 * worth.of(man), "... wounds of one without a leader stay for good")
	chk(Plan.new(Temper.new(), scout).obstacle(raven) == man, "... and where he closes a passage he is in the way")


## The death of an enemy leader counts the more the more men stand still then, as much as a mission wants.
func _test_following() -> void:
	var eng := _cave()
	var foe := _foe(eng)
	var scout := Scout.new(eng)
	var worth := func(following: float) -> float: return Worth.new(Temper.new({"following": following}), scout).of(foe)
	var alone: float = worth.call(0.0)
	var men := [0, 1].map(func(which: int) -> Dictionary: return _man_of(eng, foe, which))
	chk(is_equal_approx(worth.call(0.5) - alone, Temper.new().unit) and worth.call(0.0) == alone, "following: with two men a leader is worth more by a share of each, as much as a mission wants")
	men[0]["le"] = 0
	chk(is_equal_approx(worth.call(0.5) - alone, 0.5 * Temper.new().unit), "... only of those who live")


## Men whose leader has fallen are left alone where there is something better to do, all the more when they keep others off.
func _test_harmless() -> void:
	var eng := _cave()
	var fallen := _foe(eng)
	var man := _man_of(eng, fallen)
	var raven := _hero(eng, "Raven")
	_put(eng, {"Raven": Vector2i(17, 37)})
	man.merge({"ap": 1, "vp": 1, "x": 17, "y": 38}, true)
	eng.state.fog_mask.fill(0)
	eng.state.rebuild_occupancy()
	var fight := func(onward: float) -> Dictionary:
		var scout := _surveyed(eng)
		var temper := Temper.new({"onward": onward})
		return _strikes(temper, scout, Worth.new(temper, scout)).best_fight(raven, {Scout.idx_of(raven): 0})
	var idle: float = fight.call(1.0)["score"]
	chk(fight.call(0.0)["score"] > idle, "harmless: the steps he does not make meanwhile count as much as a mission wants")
	fallen.merge({"le": 9, "x": 2, "y": 2}, true)
	eng.state.rebuild_occupancy()
	var led: float = fight.call(1.0)["score"]
	chk(idle < 0.0 and led > idle, "... Raven goes on instead of striking a man without a leader (%.1f), rather one whose leader lives (%.1f)" % [idle, led])


## A man without a leader who closes a passage keeps enemies of another side off (his own let each other pass), like the
## desert rats between the heroes and the Barani in mission 4: he is left standing.
func _test_wall() -> void:
	var eng := _cave()
	var fallen := _foe(eng)
	var hunter: Dictionary = _foes(eng)[1]
	var man := _man_of(eng, fallen)
	var raven := _hero(eng, "Raven")
	_put(eng, {"Raven": Vector2i(17, 37)})
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	var way: Array = Array(Ways.path(Plan.new(Temper.new(), scout).way_of(raven), Scout.idx_of(raven))).map(DogState.idx_to_xy)
	var narrow: int = range(3, way.size() - 1).filter(func(i: int) -> bool: return [i - 1, i, i + 1].all(func(k: int) -> bool: return scout.sides(way[k]).size() == 2))[0]
	var gate: Vector2i = way[narrow]
	_put(eng, {"Raven": way[narrow + 1]})
	for f: Dictionary in [fallen, man]:
		f["faction"] = RATS
	man.merge({"ap": 1, "vp": 1, "x": gate.x, "y": gate.y}, true)
	hunter.merge({"le": 9, "ap": 12, "mp": 0, "bw": 3, "x": way[narrow - 2].x, "y": way[narrow - 2].y}, true)
	var found: Array = [9, 0].map(func(le: int) -> bool:
		hunter["le"] = le
		eng.state.rebuild_occupancy()
		var now := _surveyed(eng)
		return not _strikes(Temper.new(), now, Worth.new(Temper.new(), now)).best_fight(raven, {Scout.idx_of(raven): 0}).is_empty())
	chk(found == [false, true], "wall: a harmless man who keeps an enemy off Raven stays where he is, without that enemy he may be struck")


## Whoever can hardly hurt an enemy leader leaves the only cell beside him to the hero who can fell him, as long as he can.
func _test_last_blow() -> void:
	var eng := _cave()
	var foe := _foe(eng)
	var raven := _hero(eng, "Raven")
	_put(eng, {"Raven": Vector2i(17, 37)})
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	var way: Array = Array(Ways.path(Plan.new(Temper.new(), scout).way_of(raven), Scout.idx_of(raven))).map(DogState.idx_to_xy)
	var narrow: int = range(3, way.size() - 1).filter(func(i: int) -> bool: return [i - 1, i].all(func(k: int) -> bool: return scout.sides(way[k]).size() == 2))[0]
	var man := _man_of(eng, raven)
	_put(eng, {"Raven": way[narrow - 2]})
	raven.merge({"ap": 25, "vp": 25}, true)
	man.merge({"ap": 12, "vp": 25, "x": way[narrow - 1].x, "y": way[narrow - 1].y}, true)
	foe.merge({"ap": 12, "vp": 14, "x": way[narrow].x, "y": way[narrow].y}, true)
	var strikes_himself: Array = [[9, 0], [9, 1], [1, 0], [1, 1]].map(func(case: Array) -> bool:
		foe["le"] = case[0]
		raven["acted"] = case[1]
		eng.state.rebuild_occupancy()
		var now := _surveyed(eng)
		return not _strikes(Temper.new(), now, Worth.new(Temper.new(), now)).best_fight(man, {Scout.idx_of(man): 0}).is_empty())
	chk(strikes_himself == [false, true, false, true], "last blow: a weak man leaves the only cell beside an enemy leader to Raven, who fells him, but not when Raven has acted: %s" % [strikes_himself])
	raven["acted"] = 0
	foe["le"] = 9
	var careless := Temper.new({"last_blow": 0.0})
	var clear := _surveyed(eng)
	chk(not _strikes(careless, clear, Worth.new(careless, clear)).best_fight(man, {Scout.idx_of(man): 0}).is_empty(), "... nor in a mission where nobody pays attention to that")
	foe["vp"] = 5
	var strong := _surveyed(eng)
	chk(not _strikes(Temper.new(), strong, Worth.new(Temper.new(), strong)).best_fight(man, {Scout.idx_of(man): 0}).is_empty(), "... nor does a man who can hurt that leader")
	foe["vp"] = 14
	raven.merge({"ap": 12, "acted": 0}, true)
	foe["le"] = 9
	var weak := _surveyed(eng)
	chk(not _strikes(Temper.new(), weak, Worth.new(Temper.new(), weak)).best_fight(man, {Scout.idx_of(man): 0}).is_empty(), "... nor when Raven is too weak for that")


## Two who can fell an enemy leader together strike him, although he would be too strong for each of them.
func _test_joint_blow() -> void:
	var eng := _cave()
	var foe := _foe(eng)
	var raven := _hero(eng, "Raven")
	var berettar := _hero(eng, "Berettar")
	_put(eng, {"Raven": Vector2i(16, 37), "Berettar": Vector2i(18, 37)})
	eng.state.fog_mask.fill(0)
	foe.merge({"le": 7, "ap": 17, "vp": 14, "x": 17, "y": 37}, true)
	for hero: Dictionary in [raven, berettar]:
		hero.merge({"ap": 18, "vp": 15, "le": 9}, true)
	var scores: Array = [[1.0, 0], [0.0, 0], [1.0, 1], [0.0, 1]].map(func(case: Array) -> float:
		berettar["acted"] = case[1]
		eng.state.rebuild_occupancy()
		var temper := Temper.new({"joint": case[0]})
		var now := _surveyed(eng)
		return _strikes(temper, now, Worth.new(temper, now)).best_fight(raven, {Scout.idx_of(raven): 0})["score"])
	chk(scores[0] > Temper.new().enough and scores[1] < 0.0, "joint blow: what nobody dares alone they dare together: %s" % [scores])
	chk(scores[2] == scores[3], "... but not when the other one has acted")


## Whoever has nothing left to learn leaves the last blow to one who has, as long as that one can strike it himself.
func _test_left_to_the_pupil() -> void:
	var eng := _cave()
	var foe := _foe(eng)
	var veteran := _hero(eng, "Armitas")
	var pupil := _hero(eng, "Berettar")
	_put(eng, {"Armitas": Vector2i(16, 37), "Berettar": Vector2i(18, 37)})
	eng.state.fog_mask.fill(0)
	veteran.merge({"ap": 25, "vp": 25, "xp": 0}, true)
	pupil.merge({"ap": 25, "vp": 25, "xp": 0}, true)
	foe.merge({"le": 5, "ap": 12, "vp": 14, "x": 17, "y": 37}, true)
	var strikes_himself: Array = [[0, 0, 0], [1, 0, 0], [0, 200, 0], [0, 0, Strikes.CHANCES], [0, 0, Strikes.CHANCES + 1]].map(func(case: Array) -> bool:
		pupil["acted"] = case[0]
		veteran["xp_threshold"] = case[1]
		eng.state.rebuild_occupancy()
		var scout := _surveyed(eng)
		scout.past.wounded = {int(foe["id"]): case[2]}
		return not _strikes(Temper.new(), scout, Worth.new(Temper.new(), scout)).best_fight(veteran, {Scout.idx_of(veteran): 0}).is_empty())
	chk(strikes_himself == [false, true, true, false, true], "last blow: a hero of the highest rank leaves it to one who still learns, unless that one has acted or has had his chances; nobody else does: %s" % [strikes_himself])


## The same with a spell that would fell him.
func _test_spared_by_a_spell() -> void:
	var eng := _cave()
	var foe := _foe(eng)
	var pupil := _hero(eng, "Berettar")
	var magician := _hero(eng, "Cerano")
	_put(eng, {"Cerano": Vector2i(16, 37), "Berettar": Vector2i(18, 37)})
	eng.state.fog_mask.fill(0)
	pupil.merge({"ap": 25, "vp": 25, "xp": 0}, true)
	magician["xp_threshold"] = 0
	foe.merge({"le": 2, "ap": 12, "vp": 14, "mv": 0, "x": 17, "y": 37}, true)
	var spell := {"effect_type": Strikes.DAMAGE, "levels": [{"ring_values": [9], "radius": 1}]}
	var effects: Array = [0, 1].map(func(acted: int) -> float:
		pupil["acted"] = acted
		eng.state.rebuild_occupancy()
		var scout := _surveyed(eng)
		return _strikes(Temper.new(), scout, Worth.new(Temper.new(), scout))._effect(magician, spell, 1, Vector2i(17, 37)))
	chk(effects[0] == 0.0 and effects[1] > 0.0, "... nor does a spell take him from that one: %s" % [effects])


## What the attack exceeds the defence by is only the most somebody can lose.
func _test_odds() -> void:
	var eng := _cave()
	var foe := _foe(eng)
	var man := _man_of(eng, foe)
	var raven := _hero(eng, "Raven")
	var own := _man_of(eng, raven)
	var odds := Odds.new(_surveyed(eng))
	var fresh := odds.of(own, 9, man, Vector2i(4, 4), true)
	man["le"] = 1
	var weak := odds.of(own, 9, man, Vector2i(4, 4), true)
	chk(weak.x < 0.5 * fresh.x and weak.w > 0.9, "odds: a man with one LE left can do little harm and falls: %s, before %s" % [weak, fresh])
	chk(odds.of(raven, 9, man, Vector2i(4, 4), true).x <= weak.x, "... least of all to a leader")
	man["le"] = 9
	chk(odds.of(own, 9, man, Vector2i(6, 4), true).y > fresh.y, "... who strikes harder does more")
	chk(odds.of(own, 9, man, Vector2i(12, 0), true).w > 0.95 and odds.of(own, 9, man, Vector2i(12, 0), true).z == 0.0, "... and nobody falls who cannot be hurt")
	chk(odds.of(raven, 9, man, Vector2i(30, 9), true).x < odds.of(own, 9, man, Vector2i(3, 9), true).x, "... a strong leader fells the men before they reach him")
	foe["le"] = 2
	chk(odds.of(raven, 9, foe, Vector2i(-14, 19), true).z == 1.0, "... and a leader who is far stronger kills with his answer, however badly he is wounded")
	chk(odds.of(raven, 9, foe, Vector2i(-14, 5), true).z == 0.0, "... which one a little stronger does not")
	foe["le"] = 1
	var last := odds.of(raven, 9, foe, Vector2i(-14, 19), true)
	chk(last.z > 0.3 and last.z < 0.7 and last.w > 0.3 and last.w < 0.7, "... with his last LE it is a coin who of the two falls: %s" % last)


## A danger nobody can get away from does not count against a fight.
func _test_no_way_out() -> void:
	var scores := []
	for reach: int in [1, 40]:
		var eng := _cave()
		var foe := _foe(eng)
		var raven := _hero(eng, "Raven")
		_put(eng, {"Raven": Vector2i(21, 28)})
		raven.merge({"le": 9, "ap": 20, "vp": 20}, true)
		foe.merge({"le": 9, "ap": 27, "vp": 20, "bw": reach, "mp": 0, "x": 22, "y": 28}, true)
		eng.state.rebuild_occupancy()
		eng.state.fog_mask.fill(0)
		var scout := _surveyed(eng)
		var temper := Temper.new()
		var worth := Worth.new(temper, scout)
		scores.append(_strikes(temper, scout, worth).best_fight(raven, {Scout.idx_of(raven): 0})["score"])
		chk((worth.shelter(raven) < 0.0) == (reach == 40), "no way out: from an enemy with %d points of movement Raven can%s get away" % [reach, "not" if reach == 40 else ""])
	chk(scores[1] > scores[0], "... then a fight is worth more to him: %.1f, not %.1f" % [scores[1], scores[0]])


## A cell in a narrow passage is safe only as long as one of the men stands before it: when he goes the enemy gets through.
func _test_open_ways() -> void:
	var eng := _cave()
	var raven := _hero(eng, "Raven")
	var man := _man_of(eng, raven)
	_put(eng, {"Raven": Vector2i(17, 37)})
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	var way: Array = Array(Ways.path(Plan.new(Temper.new(), scout).way_of(raven), Scout.idx_of(raven))).map(DogState.idx_to_xy)
	var narrow: int = range(2, way.size() - 1).filter(func(i: int) -> bool: return scout.sides(way[i]).size() == 2 and scout.sides(way[i - 1]).size() == 2)[0]
	_foe(eng).merge({"le": 9, "mp": 0, "x": way[narrow + 1].x, "y": way[narrow + 1].y}, true)
	man.merge({"x": way[narrow].x, "y": way[narrow].y}, true)
	_put(eng, {"Raven": way[narrow - 1]})
	eng.state.fog_mask.fill(0)
	scout = _surveyed(eng)
	chk(not scout.is_threatened(Scout.idx_of(raven)), "behind one of his men Raven is safe in a passage")
	man.merge({"x": way[narrow - 2].x, "y": way[narrow - 2].y}, true)
	eng.state.rebuild_occupancy()
	_look_again(scout)
	chk(scout.is_threatened(Scout.idx_of(raven)), "... and no longer when he steps aside in the same round")


## Who goes out of sight is reckoned with where he was last seen, wherever he is, for some rounds or until the player sees
## that he is gone.
func _test_memory() -> void:
	var eng := _cave()
	var raven := _hero(eng, "Raven")
	var foe := _foe(eng)
	var last := Vector2i(22, 26)
	_put(eng, {"Raven": Vector2i(22, 28)})
	foe.merge({"le": 9, "mp": 0, "x": last.x, "y": last.y}, true)
	eng.state.rebuild_occupancy()
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	chk(scout.is_threatened(Scout.idx_of(raven)), "an enemy in sight is a threat")
	foe["le"] = 1
	eng.state.round_num += 1
	scout.begin_round()
	chk(scout.past.wounded == {int(foe["id"]): 1}, "... and remembered when he is wounded")
	foe["le"] = 9
	foe.merge({"x": 2, "y": 2}, true)
	eng.state.rebuild_occupancy()
	eng.state.fog_mask.fill(1)
	eng.state.round_num += 1
	scout.begin_round()
	_look_again(scout)
	chk(scout.foes.is_empty() and scout.is_threatened(Scout.idx_of(raven)), "... and when the fog has swallowed him, too")
	eng.state.fog_mask[last.y * DogState.GRID_W + last.x] = 0
	_look_again(scout)
	chk(not scout.is_threatened(Scout.idx_of(raven)), "... but not where the player sees that he has gone")
	eng.state.fog_mask.fill(1)
	eng.state.round_num += Scout.REMEMBERED
	scout.begin_round()
	_look_again(scout)
	chk(not scout.is_threatened(Scout.idx_of(raven)), "... nor for ever")


## Men stand round a leader who cannot get away, those who hold longest first; nobody bothers about one who can.
func _test_shields() -> void:
	var eng := _cave()
	var raven := _hero(eng, "Raven")
	_put(eng, {"Raven": Vector2i(22, 28)})
	raven["vp"] = 5
	_foe(eng).merge({"le": 9, "ap": 14, "vp": 20, "equip_ap_bonus": 0, "mp": 0, "x": 22, "y": 26}, true)
	var men: Array = [_man_of(eng, raven), _man_of(eng, raven, 1)]
	eng.state.fog_mask.fill(0)
	for case: Array in [[0.0, 1], [2.0, 0], [2.0, 1]]:
		raven["acted"] = case[1]
		var scout := _surveyed(eng)
		var temper := Temper.new({"cover": case[0]})
		var shields := Shields.new(temper, scout, Worth.new(temper, scout), Plan.new(temper, scout))
		chk((shields.wards_of(men[0]) == [raven]) == (case[0] > 0.0 and case[1] == 1), "shields: Raven %s protected with a care of %d" % ["who cannot get away" if case[1] == 1 else "who can get away", case[0]])
	var beside := Vector2i(22, 27)
	var behind := Vector2i(21, 29)
	men[0].merge({"le": 1, "acted": 0, "x": beside.x, "y": beside.y}, true)
	men[1].merge({"le": 9, "acted": 0, "x": behind.x, "y": behind.y}, true)
	eng.state.rebuild_occupancy()
	var scout := _surveyed(eng)
	var temper := Temper.new({"cover": 2.0})
	var shields := Shields.new(temper, scout, Worth.new(temper, scout), Plan.new(temper, scout))
	chk(shields.guard(men[1], beside, [raven]) > shields.guard(men[0], beside, [raven]) and shields.guard(men[1], behind, [raven]) == 0.0, "shields: whoever holds longer protects him better, and only beside him")
	chk(shields.wards_of(men[0]) == [raven] and shields.is_relief_near(men[0]) and not shields.is_relief_near(men[1]), "shields: the weak one leaves his place to the strong one")


## Where an enemy can strike on the way a leader only goes on when his men can close the ring round the cell he stops on.
func _test_escort() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 2)
	eng.state.fog_mask.fill(0)
	var raven := _hero(eng, "Raven")
	var foe := _foe(eng)
	for f: Dictionary in eng.state.entities.values():
		if f != foe:
			f.merge({"le": 9 if f == raven else 0, "x": -1, "y": -1}, true)
	raven["vp"] = 5
	foe.merge({"le": 9, "ap": 30, "vp": 30, "equip_ap_bonus": 0, "mp": 0, "ghoul": false, "x": 31, "y": 39}, true)
	_put(eng, {"Raven": Vector2i(31, 45)})
	for has_men: bool in [false, true]:
		for i in 8 if has_men else 0:
			eng.state.get_entity(int(raven["unit_ids"][i])).merge({"le": 9, "x": 28 + i % 4, "y": 42 + int(i > 3)}, true)
		eng.state.rebuild_occupancy()
		var scout := _surveyed(eng)
		var temper := Temper.new({"cover": 2.0})
		var plan := Plan.new(temper, scout)
		var shields := Shields.new(temper, scout, Worth.new(temper, scout), plan)
		var stand := shields.stand_of(raven)
		var is_threatened := scout.is_threatened(DogState.cell_idx(stand.x, stand.y))
		chk(is_threatened == has_men, "escort: Raven %s where an enemy can strike" % ("goes on with his men" if has_men else "alone does not stop"))
		if has_men:
			chk(shields._ring(raven, stand).size() == scout.sides(stand).size(), "escort: ... and they close every side of %s" % stand)


## Where enemies stand before the goal the others go to the leader with the strongest group instead of there.
func _test_flock() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 7)
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	var leaders: Array = scout.own().filter(Scout.is_leader)
	var first := Plan.new(Temper.new(), scout).groups.strongest()
	for case: Array in [[0.0, 0], [1.0, leaders.size() - 1], [2.0, leaders.filter(func(f: Dictionary) -> bool: return f != first and scout.is_precious(f)).size()]]:
		var plan := Plan.new(Temper.new({"flock": case[0]}), scout)
		var there := leaders.filter(func(f: Dictionary) -> bool: return f != first and plan.way_of(f)[Scout.idx_of(first)] == 0).size()
		chk(there == case[1], "flock %d: %d of the others go to %s" % [case[0], there, first["name"]])


## The strongest group goes after the enemies in sight while the others stay where they are, as long as nobody can strike
## those whose death is the defeat.
func _test_hunt() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 7)
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	var leaders: Array = scout.own().filter(Scout.is_leader)
	var plan := Plan.new(Temper.new({"hunt": 1.0}), scout)
	var first := plan.groups.strongest()
	var way := plan.way_of(first)
	chk(scout.foes.any(func(foe: Dictionary) -> bool: return way[Scout.idx_of(foe)] == 0), "hunt: %s goes after the enemies" % first["name"])
	chk(leaders.all(func(f: Dictionary) -> bool: return f == first or plan.way_of(f)[Scout.idx_of(f)] == 0), "... and the others stay")
	var raven := _hero(eng, "Raven")
	_foe(eng).merge({"x": int(raven["x"]) + 1, "y": raven["y"]}, true)
	eng.state.rebuild_occupancy()
	scout = _surveyed(eng)
	plan = Plan.new(Temper.new({"hunt": 1.0}), scout)
	chk(scout.is_threatened(Scout.idx_of(raven)) and plan._hunter_now().is_empty(), "... but not when Raven can be struck")


## The strongest group goes ahead of the leaders whose death is the defeat; they follow as long as they cannot see a clear way,
## and do not grow bold when nothing goes on. Its leader does not wait for them.
## Where a step over a line brings three armies, the leaders stand together before it with the men round them, and one man
## alone goes across.
func _test_ring() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 13)
	var line := 20
	var memory := Commander.fresh()
	var across: Array = []
	while across.is_empty() and eng.state.round_num < 25:
		var player := Commander.new(eng, Temper.new({"together": 1.0, "wait": 10.0, "huddle": 1.0, "brace": 10.0}))
		player.recall(memory)
		var order := player.next()
		while str(order["action"]) != "end_turn" and across.is_empty():
			Orders.carry_out(eng, order)
			across = _own(eng).filter(func(f: Dictionary) -> bool: return int(f["y"]) >= line)
			order = player.next()
		if across.is_empty():
			eng.end_turn()
			memory = player.memory()
	chk(across.size() == 1 and not Scout.is_leader(across[0]), "ring: one man alone goes where new enemies come from")
	var leaders := _own(eng).filter(Scout.is_leader).map(Scout.cell_of)
	var men := _own(eng).filter(func(f: Dictionary) -> bool: return not Scout.is_leader(f)).map(Scout.cell_of)
	chk(leaders.all(func(at: Vector2i) -> bool: return leaders.all(func(other: Vector2i) -> bool: return maxi(absi(at.x - other.x), absi(at.y - other.y)) <= 2)),
		"ring: ... when all leaders stand together: %s" % [leaders])
	var gaps := 0
	for at: Vector2i in leaders:
		for step: Vector2i in DogData.CARDINAL_DIRS:
			gaps += int(not leaders.has(at + step) and not men.has(at + step))
	chk(gaps == 0, "ring: ... and the men round them: %d gaps" % gaps)


## The weakest leaders hide where few men can close the place against everybody, and where the enemies find them.
func _test_haven() -> void:
	var eng := _besieged()
	var scout := _surveyed(eng)
	var leaders := Haven.weakest(scout, HIDDEN)
	var comers := Comers.new(scout, leaders[0])
	var haven := Haven.new(scout, leaders, comers)
	for piece: Callable in haven.search([]):
		piece.call()
	var sides := haven.sides_of(haven.cells)
	chk(haven.cells.size() == HIDDEN and sides.size() <= MOST_SIDES, "haven: a place for %d with %d open sides: %s" % [HIDDEN, sides.size(), haven.cells])
	chk(haven.cells.all(func(cell: Vector2i) -> bool: return DogData.CARDINAL_DIRS.all(func(step: Vector2i) -> bool:
		return haven.cells.has(cell + step) or sides.has(cell + step) or not eng.state.in_bounds(cell.x + step.x, cell.y + step.y) \
			or eng.data.tile_move_cost(16, eng.state.view_tile(cell.x + step.x, cell.y + step.y), FLYER) >= 3000)), "haven: ... and none that only flyers can get to")
	chk(comers.stuck_before(haven.cells[0]) == 0 and comers.stuck_before(BEHIND_THE_ROCKS) > 0, "haven: all enemy leaders find the way there, but not into the corner behind the rocks")
	var player := Commander.new(eng, Temper.new({"wait": 18.0, "haven": HIDDEN}))
	for i in ROUNDS_TO_HIDE:
		var memory := player.memory()
		player = Commander.new(eng, Temper.new({"wait": 18.0, "haven": HIDDEN}))
		player.recall(memory)
		var order := player.next()
		while str(order["action"]) != "end_turn":
			Orders.carry_out(eng, order)
			order = player.next()
		eng.end_turn()
	var place: Array = player.memory()["formation"]["haven"]
	var inside := place.map(func(cell: Vector2i) -> Dictionary: return eng.state.get_entity(eng.state.get_occ(cell.x, cell.y)))
	chk(inside.all(Scout.is_leader), "haven: after %d rounds they are inside" % ROUNDS_TO_HIDE)
	chk(haven.sides_of(place).all(func(cell: Vector2i) -> bool: return eng.state.is_allied_to_player(eng.state.get_entity(eng.state.get_occ(cell.x, cell.y)))),
		"haven: ... and men stand on all sides")


## While strong enemies come all stay in the place; when only a few are left those go to them whom no blow kills.
func _test_way_out_of_the_haven() -> void:
	var eng := _besieged()
	var strong := _hero(eng, "Xhor")
	strong["vp"] = 40
	var cells := _own(eng).filter(Scout.is_leader).map(Scout.cell_of)
	var stay := func() -> Array:
		var scout := _surveyed(eng)
		scout.past.lull = 0
		scout.past.formation = {"haven": cells}
		var huddle := Huddle.new(Temper.new({"haven": cells.size()}), scout, Worth.new(Temper.new(), scout))
		for piece: Callable in huddle.survey():
			piece.call()
		return _own(eng).filter(Scout.is_leader).filter(huddle.has_place)
	chk(stay.call().size() == cells.size(), "haven: all leaders stay while the armies come")
	var foes := _foes(eng).filter(func(foe: Dictionary) -> bool: return int(foe["y"]) < 20)
	for foe: Dictionary in foes.slice(1):
		foe["le"] = 0
	var left: Array = stay.call()
	chk(left.size() < cells.size() and not left.has(strong) and left.has(_hero(eng, "Raven")), "haven: when one enemy is left the strong one goes to him, Raven does not")


## The last mission when the first armies have come.
func _besieged() -> DogEngine:
	var eng := DogEngine.new()
	Fixture.start(eng, 16)
	eng.state.fog_mask.fill(0)
	eng.end_turn()
	return eng


## Whoever is blind or frozen strikes nobody in this round.
func _test_dazed() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 10)
	var foe := _foe(eng)
	for other: Dictionary in _foes(eng):
		if other != foe:
			other["le"] = 0
	var raven := _hero(eng, "Raven")
	foe.merge({"x": int(raven["x"]) + 2, "y": raven["y"]}, true)
	eng.state.fog_mask.fill(0)
	var dangers: Array = [0, 2].map(func(acted: int) -> bool:
		foe["acted"] = acted
		return _surveyed(eng).is_threatened(Scout.idx_of(raven)))
	chk(dangers == [true, false], "dazed: an enemy two steps away is a danger, but not while a spell holds him")


## Only Raven has to get to the volcano: Nyana, whose death is the defeat, stays where she is, or everybody but the group
## with the best men.
func _test_stay() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 10)
	_hero(eng, "Armitas")["a_plus"] += 10
	var scout := _surveyed(eng)
	var who_stays := func(stay: float) -> Array:
		var groups := Groups.new(Temper.new({"stay": stay}), scout)
		return scout.own().filter(Scout.is_leader).filter(groups.stays).map(func(f: Dictionary) -> String: return str(f["name"]))
	chk(who_stays.call(0.0).is_empty() and who_stays.call(1.0) == ["Nyana"], "stay: nobody, or only the one who must not fall")
	chk(who_stays.call(2.0) == ["Cerano", "Berettar", "Nyana"], "stay: ... or all but Raven and the best men: %s" % [who_stays.call(2.0)])
	var nyana := _hero(eng, "Nyana")
	var way := Plan.new(Temper.new({"stay": 1.0}), scout).way_of(nyana)
	chk(way[Scout.idx_of(nyana)] == 0, "stay: whoever stays is where she wants to be")


## Whoever knows that the volcano brings new armies keeps the magic for them.
func _test_hoard() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 10)
	var armitas := _hero(eng, "Armitas")
	_put(eng, {"Raven": Vector2i(int(armitas["x"]) + 1, int(armitas["y"]))})
	_hero(eng, "Raven")["le"] = 2
	eng.state.fog_mask.fill(0)
	var score := func(hoard: float) -> float:
		var scout := _surveyed(eng)
		var temper := Temper.new({"hoard": hoard})
		var worth := Worth.new(temper, scout)
		return _strikes(temper, scout, worth).best_spell(armitas).get("score", -INF)
	chk(score.call(1.0) > 0.0 and score.call(20.0) < score.call(1.0), "hoard: before the volcano a spell is worth less: %.1f, not %.1f" % [score.call(20.0), score.call(1.0)])


func _own(eng: DogEngine) -> Array:
	return eng.state.entities.values().filter(func(f: Dictionary) -> bool:
		return Scout.is_there(f) and int(eng.state.get_owner_leader(f).get("faction", 2)) == 0)


func _test_vanguard() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 11)
	var scout := _surveyed(eng)
	var raven := _hero(eng, "Raven")
	var berettar := _hero(eng, "Berettar")
	var temper := Temper.new({"vanguard": 5.0})
	var plan := Plan.new(temper, scout)
	chk(plan.groups.vanguard() == berettar and Plan.new(Temper.new(), scout).groups.vanguard().is_empty(), "vanguard: the group of Berettar goes ahead, by default none")
	var steps := plan.way_of(raven)[Scout.idx_of(berettar)] / 256.0
	var column := Column.new(temper, scout, plan)
	chk(column.room_before(raven) == steps + 5.0 and column.room_before(berettar) == 0.0, "vanguard: Raven stays five steps behind")
	chk(plan.goes_ahead(berettar) and not plan.goes_ahead(raven), "vanguard: ... and Berettar does not wait for him")
	scout.past.idle = Column.JAM + 1
	chk(Column.new(temper, scout, plan).room_before(raven) < steps, "vanguard: ... until nobody has got on for some rounds")
	scout.past.idle = 0
	eng.state.fog_mask.fill(0)
	for id: int in _hero(eng, "Cerano")["unit_ids"]:
		eng.state.get_entity(id).merge({"le": 0, "x": -1, "y": -1}, true)
	eng.state.rebuild_occupancy()
	scout = _surveyed(eng)
	var cerano := _hero(eng, "Cerano")
	chk(Plan.new(temper, scout)._is_left_alone(cerano) and not Plan.new(temper, scout)._is_left_alone(raven), "vanguard: Cerano, alone and far away, waits for the others")
	scout.foes = []
	chk(Plan.new(temper, scout).way_of(cerano)[Scout.idx_of(cerano)] == 0, "vanguard: ... where he is")
	_foe(eng).merge({"le": 9, "x": int(raven["x"]) + 1, "y": int(raven["y"])}, true)
	eng.state.rebuild_occupancy()
	eng.state.fog_mask.fill(0)
	var danger := func(vanguard: float, idle: int) -> float:
		var other := _surveyed(eng)
		other.past.idle = idle
		return Worth.new(Temper.new({"vanguard": vanguard}), other).danger(raven, Scout.cell_of(raven), 9)
	chk(danger.call(0.0, 30) < 0.1 * danger.call(0.0, 0) and danger.call(5.0, 30) == danger.call(5.0, 0), "vanguard: whoever has one takes no chances when nothing goes on")


## Where nobody can see the way before him a leader does not like to stop.
func _test_scouts() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 11)
	var armitas := _hero(eng, "Armitas")
	var unseen := func(fog: int) -> int:
		eng.state.fog_mask.fill(fog)
		var scout := _surveyed(eng)
		var temper := Temper.new()
		var plan := Plan.new(temper, scout)
		var worth := Worth.new(temper, scout)
		var shields := Shields.new(temper, scout, worth, plan)
		var march := March.new(temper, scout, worth, shields, Strikes.new(temper, scout, worth, shields, plan), plan, Column.new(temper, scout, plan), Huddle.new(temper, scout, worth))
		var walker := march._walker_of(armitas)
		return march._steps_in_the_dark(walker, Array(Ways.path(walker.way, Scout.idx_of(armitas)))[20])
	chk(unseen.call(1) == March.VIEW and unseen.call(0) == 0, "in the dark Armitas does not see the next %d steps of his way, in the light all of them" % March.VIEW)


## A leader is hit though nobody is in sight who can have done it: a magician stands in the dark, and the player reckons with
## him from then on.
func _test_dark_magician() -> void:
	var eng := _cave()
	var raven := _hero(eng, "Raven")
	_put(eng, {"Raven": Vector2i(22, 28)})
	var magicians := _foes(eng).filter(func(foe: Dictionary) -> bool: return Scout.new(eng)._spell_of(foe).x >= 0)
	var foe: Dictionary = magicians[0]
	foe.merge({"le": 9, "x": 22, "y": 18}, true)
	eng.state.rebuild_occupancy()
	eng.state.fog_mask.fill(1)
	for y in range(26, 31):
		for x in range(20, 25):
			eng.state.fog_mask[y * DogState.GRID_W + x] = 0
	for is_hit: bool in [false, true]:
		var scout := Scout.new(eng)
		scout.begin_round()
		scout.look()
		eng.state.round_num += 1
		raven["le"] = 6 if is_hit else 9
		scout.begin_round()
		chk(scout.past.sightings.has(int(foe["id"])) == is_hit, "Raven %s: %s" % ["has been hit" if is_hit else "is well", "somebody stands in the dark" if is_hit else "nobody thinks of a magician"])
		if is_hit:
			var place: Vector2i = scout.past.sightings[int(foe["id"])][1]
			chk(eng.state.is_fogged(place.x, place.y) and place != Scout.cell_of(foe), "... where exactly the player does not know")


## Cerano stands in a chamber with enemies and no way out: without men he keeps as far from them as he can.
func _test_cornered() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 11)
	eng.state.fog_mask.fill(0)
	var cerano := _hero(eng, "Cerano")
	for id: int in cerano["unit_ids"]:
		eng.state.get_entity(id).merge({"le": 0, "x": -1, "y": -1}, true)
	eng.state.rebuild_occupancy()
	var scout := _surveyed(eng)
	var to_him := scout.way_to([Scout.cell_of(cerano)], cerano)
	var near := scout.foes_near(cerano).filter(func(foe: Dictionary) -> bool: return to_him[Scout.idx_of(foe)] < Ways.FAR)
	var plan := Plan.new(Temper.new(), scout)
	chk(not near.is_empty() and plan._is_cornered(cerano), "Cerano is shut in with enemies")
	var to_them := scout.way_to(near.map(Scout.cell_of), cerano)
	var last := Array(Ways.path(plan.way_of(cerano), Scout.idx_of(cerano))).back() as int
	chk(to_them[last] > to_them[Scout.idx_of(cerano)], "... and goes to the far end")
	scout.goal = {"who": [int(cerano["id"])], "cells": [Scout.cell_of(near[0])]}
	chk(not Plan.new(Temper.new(), scout)._is_cornered(cerano), "... but whoever finds a way to the goal is not shut in")


## When a fight leads to nothing the groups step back now and then instead of striking.
func _test_stalemate() -> void:
	var eng := _cave()
	var raven := _hero(eng, "Raven")
	_put(eng, {"Raven": Vector2i(22, 28)})
	_foe(eng).merge({"le": 9, "ap": 1, "vp": 5, "mp": 0, "x": 22, "y": 26}, true)
	eng.state.rebuild_occupancy()
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	for case: Array in [[Plan.STALEMATE - 1, false], [Plan.STALEMATE, true], [Plan.STALEMATE + Plan.FEINT, false]]:
		scout.past.calm = 0
		scout.past.standstill = case[0]
		var plan := Plan.new(Temper.new(), scout)
		chk(plan.is_feinting() == case[1], "after %d rounds in vain the groups %s" % [case[0], "step back" if case[1] else "fight"])
		if case[1]:
			var to_foe := scout.way_to([Scout.cell_of(_foe(eng))], raven)
			var last := Array(Ways.path(plan.way_of(raven), Scout.idx_of(raven))).back() as int
			chk(to_foe[last] > to_foe[Scout.idx_of(raven)], "... away from the enemy")


## The knights in the palace stand on ground Xhor cannot enter: he goes to beside them. When nothing goes on, a leader
## without men gets out of the way of the strongest group.
func _test_palace() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 16)
	eng.state.fog_mask.fill(0)
	_put(eng, {"Xhor": Vector2i(30, 25), "Raven": Vector2i(28, 25)})
	var raven := _hero(eng, "Raven")
	var xhor := _hero(eng, "Xhor")
	xhor["move_type"] = 1
	for f: Dictionary in eng.state.entities.values():
		if eng.state.is_allied_to_player(f) and f != raven and eng.state.get_owner_leader(f) != xhor:
			f.merge({"le": 0, "x": -1, "y": -1}, true)
	eng.state.rebuild_occupancy()
	var scout := _surveyed(eng)
	var knights := scout.foes.filter(func(foe: Dictionary) -> bool: return foe["x"] in [25, 26] and foe["y"] in [25, 26])
	var cells := knights.map(Scout.cell_of)
	chk(knights.size() == 4 and scout.cells_at(knights, raven) == cells, "palace: Raven could go where the knights stand")
	var beside := scout.cells_at(knights, xhor)
	chk(not beside.is_empty() and not beside.any(cells.has), "... Xhor only beside them")
	chk(scout.way_to(beside, xhor)[Scout.idx_of(xhor)] < Ways.FAR, "... and he finds a way")
	scout.goal = {"foes": knights.map(func(foe: Dictionary) -> int: return int(foe["id"]))}
	for case: Array in [[Column.JAM, false], [Column.JAM + 1, true]]:
		scout.past.calm = case[0]
		var plan := Plan.new(Temper.new(), scout)
		var column := Column.new(Temper.new(), scout, plan)
		var goes_behind := column.room_before(raven) > plan.way_of(raven)[Scout.idx_of(raven)] / 256.0
		chk(goes_behind == case[1] and column.room_before(xhor) == 0.0, "after %d quiet rounds Raven %s" % [case[0], "lets the others pass" if case[1] else "stays"])


## When two have to be at a place and one of them is there already, the other one goes on, also after many quiet rounds.
func _test_both_there() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 12)
	var places := [Vector2i(36, 32), Vector2i(37, 32)]
	_put(eng, {"Raven": places[1], "Bardolo": Vector2i(39, 26)})
	eng.state.fog_mask.fill(0)
	var scout := _surveyed(eng)
	var both := [_hero(eng, "Raven"), _hero(eng, "Bardolo")]
	scout.goal = {"who": both.map(func(f: Dictionary) -> int: return int(f["id"])), "cells": places}
	scout.past.calm = 2 * Column.JAM
	var column := Column.new(Temper.new(), scout, Plan.new(Temper.new(), scout))
	chk(both.all(func(f: Dictionary) -> bool: return column.room_before(f) == 0.0), "Bardolo joins Raven at the place meant for both")


## Men walk before their leaders, but not when one of them may be killed where he stands: somebody could take the place he
## can flee to. An enemy nobody can get to does not drive anybody away.
func _test_flight() -> void:
	for case: Array in [[14, true], [1, false]]:
		var eng := _danger()
		var raven := _hero(eng, "Raven")
		_foe(eng).merge({"ap": case[0], "vp": 30, "mp": 0, "y": 27}, true)
		_man_of(eng, raven).merge({"x": 21, "y": 28}, true)
		eng.state.rebuild_occupancy()
		var walks := _orders(eng).filter(func(o: Dictionary) -> bool: return o["action"] == "move")
		chk((not walks.is_empty() and int(walks[0]["unit_id"]) == int(raven["id"])) == case[1],
			"before an enemy with %d points of attack %s" % [case[0], "Raven goes first" if case[1] else "the men go first"])
	var eng := _cave()
	var foe := _foe(eng)
	foe.merge({"le": 9, "x": 22, "y": 24}, true)
	eng.state.rebuild_occupancy()
	_wall_in(eng, foe)
	eng.state.map_grid[Scout.idx_of(foe)] = eng.state.map_grid[Scout.idx_of(foe) + 1]
	var scout := _surveyed(eng)
	var way := Plan.new(Temper.new(), scout)._way_from([foe], _hero(eng, "Raven"))
	chk(way.size() == DogState.GRID_SIZE, "... and a walled-in enemy is no reason to flee")


## The monks of the maze come back with new men when their leader falls: he is spared. For good he is worth it.
func _test_rising() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 15)
	var goals := Goals.new(eng)
	goals.now()
	var monk := eng.armies.slot_lead(1)
	var scout := Scout.new(eng)
	chk(goals.rises_again(monk) and not goals.rises_again(eng.armies.slot_lead(0)), "rising: a monk comes back, the lord of the maze does not")
	chk(Worth.new(Temper.new(), scout).of(monk) < 0.0, "... so it costs something to kill him")
	var nyana := _hero(eng, "Nyana")
	for id: int in monk["unit_ids"]:
		eng.state.get_entity(id).merge({"le": 0, "x": -1, "y": -1}, true)
	for f: Dictionary in _foes(eng):
		f.merge({"x": int(nyana["x"]) + 3, "y": int(nyana["y"]) + 2} if f == monk else {"le": 0, "x": -1, "y": -1}, true)
	eng.state.rebuild_occupancy()
	eng.state.fog_mask.fill(0)
	scout.look()
	var way := Plan.new(Temper.new(), scout).way_of(nyana)
	var to_monk := scout.way_to([Scout.cell_of(monk)], nyana)
	var last := Array(Ways.path(way, Scout.idx_of(nyana))).back() as int
	chk(to_monk[last] > to_monk[Scout.idx_of(nyana)], "... and Nyana, who is not needed at the goal, keeps away from him")
	chk(Worth.new(Temper.new(), scout).patience() <= Worth.NOTHING_TO_WIN, "... while Raven, who is, does not wait any longer")
	eng.state.round_num = 5
	scout.goals.recall({"level": 15, "happened": {"monk1_1": 1, "monk1_2": 2}})
	scout.look()
	chk(Worth.new(Temper.new(), scout).of(monk) > 0.0, "... until he falls for the last time")


## What may come is tried out before an order is given: somebody else gives it when a hero would fall.
func _test_foresight() -> void:
	print("--- Looking ahead")
	var eng := _danger()
	var rash := Rehearsal.new(eng.copy(), Temper.new(BOLD), Commander.fresh())
	for _i in 3:
		while not rash.play():
			pass
		rash = Rehearsal.new(rash.eng, Temper.new(BOLD), rash.memory())
	chk(int(_hero(rash.eng, "Raven")["le"]) <= 0, "whoever sees no danger loses the hero")
	var raven := float(_hero(eng, "Raven")["id"])
	chk(_tried_out(eng, [BOLD, CAREFUL]).best().get("spared") == raven, "... but tries it out before he gives an order, and somebody gives it who keeps the hero out of harm")
	chk(_tried_out(_cave(), [CAREFUL, BOLD]).best() == CAREFUL, "without a danger the one who plays goes on")


## The ship is near and enemies stand beside the way: whoever is careful stays out of their reach and waits for
## more of them. The player sees that the mission can be won now, and Raven runs.
func _test_dash() -> void:
	var eng := DogEngine.new()
	Fixture.start(eng, 8)
	var raven := _hero(eng, "Raven")
	var foes := _foes(eng)
	for f: Dictionary in eng.state.entities.values():
		if f != raven and int(f["le"]) > 0 and int(f.get("faction", 2)) != 1:
			f.merge({"le": 0, "x": -1, "y": -1}, true)
	foes[0].merge({"le": 9, "ap": 22, "vp": 40, "x": 22, "y": 22}, true)
	_put(eng, {"Raven": Vector2i(17, 20)})
	eng.state.fog_mask.fill(0)
	var coward := CAREFUL.merged({"leader_fear": 9.0}, true)
	var ahead := _tried_out(eng, [coward])
	chk(ahead._is_close and ahead.best().get("dash", 0.0) == 1.0, "when the ship is near Raven runs for it: %s" % [ahead.best()])
	var game := eng.copy()
	for _i in Foresight.WEIGHTS.size():
		if not game.levels.ended():
			_play(game, ahead.best())
	chk(game.state.level_won, "... and the mission is won before the third round is over")
	_put(eng, {"Raven": Vector2i(12, 46)})
	chk(not Foresight.new(eng, Commander.fresh(), [coward])._is_close, "far away from it nobody thinks of that")


func _play(eng: DogEngine, character: Dictionary) -> void:
	var game := Rehearsal.new(eng, Temper.new(character), Commander.fresh())
	while not game.play():
		pass


## Whoever wastes the last rounds before the roof comes down has lost, long before it does.
func _test_out_of_time() -> void:
	var before := _cave()
	before.state.round_num = 50
	_put(before, {"Raven": Vector2i(17, 4), "Cerano": Vector2i(16, 4), "Armitas": Vector2i(15, 5), "Nyana": Vector2i(16, 5), "Berettar": Vector2i(22, 27)})
	_play_round(before)
	var memory := Commander.fresh().merged({"events": {"level": 7, "happened": {"lever1": 1, "lever2": 50}}}, true)
	var after := before.copy()
	var lost: Array = [6, 15].map(func(phase: int) -> bool:
		after.state.enemy_phase = phase
		return Foresight.closes_the_way(before, memory, after, memory))
	chk(lost == [false, true], "cave: who cannot get out in time any more has lost: %s" % [lost])


## The dice are the same for everybody: the player sees them when they have fallen, not before, and leaves them alone.
func _test_fair_dice() -> void:
	print("--- Fair dice")
	for mission: int in [2, 7]:
		var eng := DogEngine.new()
		Fixture.start(eng, mission)
		var other := eng.copy()
		other.state.rng.seed = 4711
		var dice: int = eng.state.rng.state
		var orders := _orders_to_the_first_roll(eng)
		chk(eng.state.rng.state == dice and orders.size() > 1, "mission %d: %d orders are thought out without a roll of the game's dice" % [mission, orders.size()])
		chk(orders == _orders_to_the_first_roll(other), "... and they are the same whatever the dice are going to show")
	var ahead := Foresight.new(_danger(), Commander.fresh(), [BOLD, CAREFUL])
	chk(ahead._seeds.size() == 8 and ahead._seeds.all(func(s: int) -> bool: return ahead._seeds.count(s) == 1), "each game that is tried out has other dice")


## The orders of a player up to the one with which dice fall, which is not carried out.
func _orders_to_the_first_roll(eng: DogEngine) -> Array:
	var player := AutoPlayer.new(eng)
	player._characters = player._characters.slice(0, 2)
	var orders: Array = []
	while orders.is_empty() or not str(orders[-1]["action"]) in ["attack", "cast", "end_turn"]:
		if not orders.is_empty():
			player.answered(orders[-1], Orders.carry_out(eng, orders[-1]))
		orders.append(_order_of(player))
	return orders


func _order_of(player: AutoPlayer) -> Dictionary:
	var order := {}
	while order.is_empty():
		while player._foresight == null or player._foresight.is_busy():
			player.think(1000.0)
		order = player.next("play")
		if order.is_empty():
			player.think(1000.0)
	return order


## So long the game waits for an order.
func _test_patience() -> void:
	var ahead := Foresight.new(_cave(), Commander.fresh(), [CAREFUL])
	chk(not ahead.is_ready(0.0) and ahead.is_ready(Foresight.PATIENCE), "as long as nobody falls the game waits for a moment")
	ahead = Foresight.new(_danger(), Commander.fresh(), [BOLD, CAREFUL])
	while ahead._is_content():
		ahead.think()
	chk(not ahead.is_ready(Foresight.PATIENCE), "when a hero may fall it waits longer for a way round it")
	chk(ahead.is_ready(Foresight.PATIENCE_WITH_LOSS) and not ahead.best().is_empty(), "... but not for ever")


func _tried_out(eng: DogEngine, characters: Array) -> Foresight:
	var ahead := Foresight.new(eng, Commander.fresh(), characters)
	while ahead.is_busy():
		ahead.think()
	return ahead


## Raven has three LE, and near him stands an enemy who would kill him.
func _danger() -> DogEngine:
	var eng := _cave()
	eng.state.round_num = 20
	_foe(eng).merge({"le": 9, "ap": 30, "vp": 20, "x": 22, "y": 24}, true)
	_hero(eng, "Raven").merge({"le": 3, "ap": 14, "vp": 8, "x": 22, "y": 28}, true)
	eng.state.rebuild_occupancy()
	eng.state.fog_mask.fill(0)
	return eng


## The computer's turn, one enemy leader at a time, is the same turn.
func _test_turn_in_pieces() -> void:
	print("--- The computer's turn in pieces")
	var eng := DogEngine.new()
	Fixture.start(eng, 8)
	var is_same := true
	var pieces := 0
	var promoted: Array = []
	var choose := func(id: int) -> int:
		promoted.append(id)
		return 0
	for i in 12:
		if i == 3:
			_hero(eng, "Raven")["xp"] = int(_hero(eng, "Raven")["xp_threshold"])
		var other := eng.copy()
		eng.end_turn()
		Orders.promote(eng, choose)
		other.plays_in_pieces = true
		other.end_turn()
		while other.is_in_turn():
			other.go_on()
			pieces += 1
			Orders.promote(other, choose)
		is_same = is_same and _position(eng.state) == _position(other.state)
	chk(is_same and pieces > 24 and not promoted.is_empty(), "twelve turns in %d pieces, one with a promotion, end like those at once" % pieces)
	var count := Performance.get_monitor(Performance.OBJECT_COUNT)
	for _i in 5:
		var other := eng.copy()
		other.plays_in_pieces = true
		other.end_turn()
		other.give_up_turn()
	chk(Performance.get_monitor(Performance.OBJECT_COUNT) == count, "a turn that is given up leaves nothing behind")


func _position(st: DogState) -> Array:
	return [st.round_num, st.rng.state, st.entities.values().map(func(f: Dictionary) -> Array: return [f["id"], f["x"], f["y"], f["le"]])]


func _test_range() -> void:
	var st := DogState.new()
	st.map_w = 34
	st.map_h = 27
	var is_same := true
	for radius in 10:
		for at: Vector2i in [Vector2i(1, 1), Vector2i(2, 14), Vector2i(20, 17), Vector2i(34, 27)]:
			var cells := st.range_cells(at.x, at.y, radius)
			for y in st.map_h + 1:
				for x in st.map_w + 1:
					is_same = is_same and cells.has(DogState.cell_idx(x, y)) == st.is_in_range(at.x, at.y, radius, x, y)
	chk(is_same, "whether a cell is in range agrees with the list of the cells in range")


## The skeleton cave, usually after the first lever: the five leaders alone.
func _cave(is_lever_pulled := true) -> DogEngine:
	var eng := DogEngine.new()
	eng.init_data()
	eng.prepare_level(7, 1, false, 300)
	eng.deploy_level(false)
	for f: Dictionary in eng.state.entities.values():
		if str(f["kind"]) != "lead" or int(f["faction"]) != 0:
			f["x"] = -1
			f["y"] = -1
			f["le"] = 0
	if is_lever_pulled:
		_put(eng, {"Armitas": LEVER_1 + Vector2i(0, 1)})
		eng.move_unit(int(_hero(eng, "Armitas")["id"]), LEVER_1.x, LEVER_1.y)
	return eng


## One of a leader's men, with nobody else in the cave: he has not been placed yet.
func _man_of(eng: DogEngine, lead: Dictionary, which := 0) -> Dictionary:
	eng.armies.add_units(lead, maxi(0, which + 1 - (lead["unit_ids"] as Array).size()))
	var man := eng.state.get_entity(int(lead["unit_ids"][which]))
	man.merge({"le": 9, "x": 0, "y": 0}, true)
	return man


## What the player knows when he has looked at everything.
func _surveyed(eng: DogEngine) -> Scout:
	var scout := Scout.new(eng)
	scout.look()
	_look_again(scout)
	return scout


func _strikes(temper: Temper, scout: Scout, worth: Worth) -> Strikes:
	var plan := Plan.new(temper, scout)
	return Strikes.new(temper, scout, worth, Shields.new(temper, scout, worth, plan), plan)


func _look_again(scout: Scout) -> void:
	for look: Callable in scout.survey():
		look.call()


func _foe(eng: DogEngine) -> Dictionary:
	return _foes(eng)[0]


func _foes(eng: DogEngine) -> Array:
	return eng.state.entities.values().filter(func(f: Dictionary) -> bool: return str(f["kind"]) == "lead" and int(f["faction"]) == 2)


func _hero(eng: DogEngine, name: String) -> Dictionary:
	return eng.state.entities.values().filter(func(f: Dictionary) -> bool: return str(f["name"]) == name)[0]


func _put(eng: DogEngine, places: Dictionary) -> void:
	for name: String in places:
		var f := _hero(eng, name)
		f["x"] = places[name].x
		f["y"] = places[name].y
	eng.state.rebuild_occupancy()
	eng.map_effects.update_fog()


func _has_somebody_at(eng: DogEngine, at: Vector2i) -> bool:
	return eng.state.figure_at(at.x, at.y) != 0


func _play_round(eng: DogEngine) -> void:
	_orders(eng)


## Plays a round to its end: the orders given.
func _orders(eng: DogEngine, happened := {"lever1": 1}, calm := 10, temper := Temper.new()) -> Array:
	var out: Array = []
	var player := Commander.new(eng, temper)
	player.recall(Commander.fresh().merged({"events": {"level": 7, "happened": happened}, "calm": calm}, true))
	for _i in 60:
		var order := player.next()
		out.append(order)
		match str(order["action"]):
			"move":
				eng.move_unit(order["unit_id"], order["x"], order["y"])
			"attack":
				eng.suspend_unit(order["attacker_id"])
			"end_turn":
				eng.end_turn()
				return out
			_:
				eng.suspend_unit(int(order.get("unit_id", order.get("leader_id", 0))))
	return out
