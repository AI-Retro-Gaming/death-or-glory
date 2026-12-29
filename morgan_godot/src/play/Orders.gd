## Carries out orders of the built-in player (actions of AgentBridge.act) on an engine alone, without the game round it.
extends RefCounted


static func carry_out(eng: DogEngine, o: Dictionary) -> Dictionary:
	match str(o["action"]):
		"move":
			return eng.move_unit(int(o["unit_id"]), int(o["x"]), int(o["y"]))
		"attack":
			return eng.attack(int(o["attacker_id"]), int(o["defender_id"]))
		"cast":
			return eng.cast_spell(int(o["caster_id"]), int(o["spell_id"]), int(o["st"]), int(o["x"]), int(o["y"]))
		"rest":
			return eng.rest_leader(int(o["unit_id"]))
		"rest_all":
			return eng.rest_all_units(int(o["leader_id"]))
		"suspend":
			return eng.suspend_unit(int(o["unit_id"]))
		"recruit":
			return eng.recruit_units(int(o["leader_id"]), int(o["unit_type_id"]), int(o["count"]))
		"equip":
			return eng.equip_from_bag(int(o["leader_id"]), int(o["slot"]), int(o["bag_index"]) if not eng.state.party_bag.is_empty() else -1)
	return eng.end_turn()


## Who gets an order.
static func figure_of(o: Dictionary) -> int:
	return int(o.get("unit_id", o.get("attacker_id", o.get("caster_id", o.get("leader_id", 0)))))


## Whoever has earned a promotion gets the class the player chooses.
static func promote(eng: DogEngine, choose: Callable) -> void:
	while not eng.is_in_turn() and not eng.pending_promotion().is_empty():
		var id := int(eng.pending_promotion()["leader_id"])
		if not bool(eng.promote_leader(id, choose.call(id))["ok"]):
			return
