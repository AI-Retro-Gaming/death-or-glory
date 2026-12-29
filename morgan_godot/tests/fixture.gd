## Set-up shared by the test suites.
extends RefCounted

const BattleReport := preload("res://src/app/BattleReport.gd")


## Starts a level whose recruiting heroes all lead eight units of their first squad type.
static func start(eng: DogEngine, level: int, rng_seed: int = 1337, carry: bool = false, gold: int = 300) -> Dictionary:
	var r: Dictionary = eng.prepare_level(level, rng_seed, carry, gold)
	if not bool(r["ok"]):
		return r
	give_squads(eng)
	return eng.deploy_level(carry)


static func give_squads(eng: DogEngine) -> void:
	for hid in eng.state.recruiters:
		var lead: Dictionary = eng.state.get_entity(int(hid))
		eng.armies.add_units(lead, 8 - (lead["unit_ids"] as Array).size())


## Starts a level in the game itself (src/Main.gd), with full squads and without its story windows.
static func start_app(main: Node, level: int, carry: bool = false) -> void:
	main.flow.start_mission(level, carry)
	give_squads(main.dog_engine)
	main.flow.begin_play()


## Puts an item into a leader's slot and runs the equipment pass.
static func equip(eng: DogEngine, hid: int, slot: int, item_id: int) -> void:
	eng.state.get_entity(hid)["equip_slots"][slot] = item_id
	equipment_pass(eng, hid)


## The equipment pass for one hero alone: the list keeps the entries of a longer earlier pass otherwise.
static func equipment_pass(eng: DogEngine, hid: int) -> void:
	eng.state.equip_list.clear()
	eng.rules.equipment_pass([hid])


## `winner` (a hero) kills `victim` in an attack. Returns the reward event, {} without one.
static func kill(eng: DogEngine, victim: int, winner: int = 9) -> Dictionary:
	eng.state.last_attacker = winner
	eng.state.last_defender = victim
	eng.state.get_entity(victim)["le"] = 0
	var seen: int = eng.state.events.size()
	eng.rules.handle_death(victim)
	for ev in eng.state.events.slice(seen):
		if str(ev["type"]) == "reward":
			return ev
	return {}


## Steps the game's windows and replays until `until` is true; false after `max_steps`.
static func advance_until(main: Node, until: Callable, max_steps: int = 600) -> bool:
	for _i in max_steps:
		if until.call():
			return true
		main.bridge.advance()
		await main.get_tree().process_frame
	return until.call()


## What the battle screen shows of a fight between Raven and the first enemy leader of level 1.
static func battle_report() -> Dictionary:
	var eng := DogEngine.new()
	eng.init_data()
	start(eng, 1)
	var raven: Dictionary = eng.state.get_entity(9)
	eng.armies.activate_enemy_slot(0, int(raven["x"]), int(raven["y"]) - 4)
	var foe: Dictionary = eng.state.get_entity(80)
	eng.state.place_entity(foe, int(raven["x"]) + 1, int(raven["y"]))
	var att: Dictionary = raven.duplicate(true)
	var def: Dictionary = foe.duplicate(true)
	return BattleReport.build(eng, att, def, eng.attack(9, 80))
