## What the battle screen shows of an attack: both sides (portrait, figure, weapon, values, ground) and
## the fight to replay.
extends RefCounted

const Sprites := preload("res://src/ui/Sprites.gd")


## `att_ent` / `def_ent` are the combatants as they stood before the fight, `res` the result or the
## replay event of the attack.
static func build(eng: DogEngine, att_ent: Dictionary, def_ent: Dictionary, res: Dictionary) -> Dictionary:
	var fight: Dictionary = res["fight"]
	var att: Dictionary = _side(eng, att_ent, int(res["att_base_ap"]), int(res["att_base_vp"]), bool(res["att_in_command"]))
	var def: Dictionary = _side(eng, def_ent, int(res["def_base_ap"]), int(res["def_base_vp"]), bool(res["def_in_command"]))
	return {
		"background": eng.state.battle_background,
		"fight": fight,
		"left": att if fight["att_left"] else def,
		"right": def if fight["att_left"] else att,
	}


static func _side(eng: DogEngine, ent: Dictionary, base_ap: int, base_vp: int, in_command: bool) -> Dictionary:
	var lead: Dictionary = eng.state.get_owner_leader(ent)
	var alone: bool = str(ent["kind"]) == "lead"
	var x: int = int(ent["x"])
	var y: int = int(ent["y"])
	var bonus := Vector2i.ZERO
	if alone:
		bonus = Vector2i(int(ent["equip_ap_bonus"]), int(ent["equip_vp_bonus"]))
	elif in_command:
		bonus = Vector2i(int(lead["a_plus"]), int(lead["v_plus"]))
	return {
		"id": int(ent["id"]),
		"portrait": str(lead["portrait"]) if alone or in_command else "",
		"figure": Sprites.figure(ent, lead),
		"weapon": Sprites.weapon(lead),
		"sounds": (lead if alone else lead["squad"]).get("sounds", {}),
		"base_ap": base_ap,
		"base_vp": base_vp,
		"bonus_ap": bonus.x,
		"bonus_vp": bonus.y,
		"terrain": eng.terrain_mod(ent, x, y),
		"ground": int(eng.data.tile_entry(eng.state.level, eng.state.get_tile(x, y))["ground"]),
	}
