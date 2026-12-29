## Shows an order before it is carried out, the way a player gives it: the figure with what it can do, then the target.
## In all looks; used while somebody else plays (WatchMode.gd).
extends "res://src/app/AppPart.gd"

const FIGURE_OF := {"move": "unit_id", "attack": "attacker_id", "cast": "caster_id", "rest": "unit_id",
	"rest_all": "leader_id", "set_tactic": "leader_id"}


## Whether there is something to show on the map.
func shows(order: Dictionary) -> bool:
	return FIGURE_OF.has(str(order["action"]))


## Whether it is something a leader buys or takes before the battle.
func is_choice(order: Dictionary) -> bool:
	return str(order["action"]) in ["recruit", "equip"]


func has_target(order: Dictionary) -> bool:
	return str(order["action"]) in ["move", "attack"] or (str(order["action"]) == "cast" and order.has("x"))


## The figure an order is for.
func figure_of(order: Dictionary) -> int:
	return int(order.get(FIGURE_OF.get(str(order["action"]), "leader_id"), order.get("leader_id", -1)))


func show_figure(order: Dictionary) -> void:
	var id := figure_of(order)
	var at := _cell(id)
	map_view.reset_input_mode()
	session.dog_selected_eid = id
	session.sel_tile = at
	map_view.glide_to(at)
	match str(order["action"]):
		"move", "attack":
			main.play_input.action_chosen(str(order["action"]), {"entity_id": id})
		"cast":
			main.refresh()
			main.play_input.begin_spell(id, int(order["spell_id"]), int(order["st"]))
		_:
			main.refresh()
	main.view.show_intent({"unit": id})


func show_target(order: Dictionary) -> void:
	var at := _cell(int(order["defender_id"])) if str(order["action"]) == "attack" else Vector2i(int(order["x"]), int(order["y"]))
	map_view.glide_to(at)
	if str(order["action"]) == "cast":
		if not session.pending_spell.has("x"):
			main.play_input.aim_spell(at.x, at.y)
	else:
		session.sel_tile = at
		main.refresh()
	var intent := {"unit": figure_of(order), "action": str(order["action"]), "cell": [at.x, at.y]}
	if order.has("spell_id"):
		intent.merge({"spell": int(order["spell_id"]), "strength": int(order["st"])})
	main.view.show_intent(intent)


## The window turns to the leader, and the cursor goes to what he is going to buy or take.
func show_choice(order: Dictionary) -> void:
	var leader := int(order["leader_id"])
	if str(order["action"]) == "recruit":
		story.choose_recruit(leader, int(order["unit_type_id"]))
	else:
		main.flow.show_equipment(leader)
		overlays.choose_equip(int(order["slot"]), int(order.get("bag_index", 0)))


func _cell(id: int) -> Vector2i:
	var f := eng.state.get_entity(id)
	return Vector2i(int(f["x"]), int(f["y"]))
