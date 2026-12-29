## The state of the game in words and numbers for a language model (ModelRules.gd explains them): the mission and its map,
## who stands where and whom he can strike, what has happened since the last question, and the choices between missions.
## Nothing the player could not see himself.
extends RefCounted

const Forecast := preload("res://src/model/Forecast.gd")
const Goals := preload("res://src/play/Goals.gd")
const Memory := preload("res://src/model/Memory.gd")
const OrderLines := preload("res://src/model/OrderLines.gd")
const Scout := preload("res://src/play/Scout.gd")
const StoryText := preload("res://src/core/StoryText.gd")
const Ways := preload("res://src/play/Ways.gd")

const CLOSED := 3000
## What the items do besides their points.
const ITEM_EFFECTS := {5: "+1 magic resistance, some MP", 7: "MP at the start of the mission", 8: "command radius +1", 9: "MP at the start of the mission",
	10: "-4 MP", 11: "+1 MP each round", 12: "twice the MP at the start, but costs 1 LE each round", 13: "+2 MP each round"}
const SPELL_EFFECTS := {0: "heals", 1: "takes LE", 2: "keeps from acting for some rounds", 4: "lets a figure act again", 5: "no use in a fight",
	6: "takes MP of a leader", 7: "heals everybody on the map"}
const TARGETS := {0: "no target", 1: "any cell", 2: "a leader", 3: "a figure"}

var forecast: Forecast
var _eng: DogEngine
var _scout: Scout


func _init(engine: DogEngine) -> void:
	_eng = engine
	_scout = Scout.new(engine)
	forecast = Forecast.new(engine, _scout)


# --------------------------------------------------------------- the mission

## What stays the same for many rounds: what the mission wants, and the map.
func mission() -> String:
	return "%s\nMAP (%d wide, %d high)\n%s" % [task(), _eng.state.map_w, _eng.state.map_h, _map()]


func task() -> String:
	var st := _eng.state
	var level := st.campaign_level()
	var words := StoryText.briefing(level, Loc.is_english())
	var out := ["MISSION %d: %s" % [level, words["name"]], "Goal: %s" % _flat(words["goal"]), "Lost with: %s" % _flat(words["loss"])]
	if _eng.levels.last_round() > 0:
		out.append("The mission is lost when round %d ends." % _eng.levels.last_round())
	return "\n".join(out)


static func _flat(text: String) -> String:
	return " ".join(text.split("\n", false))


func _map() -> String:
	var st := _eng.state
	var rows := PackedStringArray()
	for y in range(1, st.map_h + 1):
		var row := ""
		for x in range(1, st.map_w + 1):
			row += "?" if st.is_fogged(x, y) else _ground(st.view_tile(x, y))
		rows.append("Y%d %s" % [y, row])
	return "\n".join(rows)


func _ground(tile: int) -> String:
	if _eng.data.tile_move_cost(_eng.state.level, tile, 0) >= CLOSED:
		return "#"
	var bonus := _eng.data.tile_combat_bonus(_eng.state.level, tile, 0)
	return "." if bonus == 0 else "-" if bonus < 0 else str(mini(bonus, 9))


# --------------------------------------------------------------- the position

func position() -> String:
	for step: Callable in _scout.survey():
		step.call()
	forecast.forget()
	var st := _eng.state
	var out := ["ROUND %d%s, gold %d" % [st.round_num, " of %d" % _eng.levels.last_round() if _eng.levels.last_round() > 0 else "", st.gold], _goal()]
	out.append("YOUR FIGURES")
	out.append_array(_groups(_scout.own(), _own_figure))
	var allies := _scout.friends().filter(func(f: Dictionary) -> bool: return not _is_own(f))
	if not allies.is_empty():
		out.append("ALLIES (they move by themselves)")
		out.append_array(_groups(allies, func(f: Dictionary) -> String: return _figure(f) + _threat_to(f)))
	out.append("ENEMIES IN SIGHT" if not _scout.foes.is_empty() else "No enemy is in sight.")
	out.append_array(_groups(_scout.foes, _figure))
	return "\n".join(out)


## What the mission wants at the moment, in ids and cells.
func _goal() -> String:
	var goal := _scout.goal
	var out := []
	if goal.has("foes"):
		out.append("Now: defeat %s." % ", ".join((goal["foes"] as Array).map(_name)))
	elif goal.has("cells"):
		out.append("Now: bring %s to one of the cells %s." % [" or ".join((goal["who"] as Array).filter(func(id: int) -> bool: return Scout.is_leader(_eng.state.get_entity(id))).slice(0, 8).map(_name)),
			_area(goal["cells"])])
	var fugitive := _scout.goals.fugitive()
	if not fugitive.is_empty():
		out.append("Keep %s from getting to %s: that is the defeat." % [_name(fugitive["foe"]), _area(fugitive["cells"])])
	var precious := _eng.state.entities.values().filter(func(f: Dictionary) -> bool: return Scout.is_there(f) and Scout.is_leader(f) and _scout.is_precious(f))
	if not precious.is_empty():
		out.append("Must survive: %s." % ", ".join(precious.map(func(f: Dictionary) -> String: return _name(int(f["id"])))))
	return " ".join(out)


static func _area(cells: Array) -> String:
	if cells.size() <= 4:
		return ", ".join(cells.map(func(cell: Vector2i) -> String: return "%d/%d" % [cell.x, cell.y]))
	var box := Rect2i(cells[0], Vector2i.ZERO)
	for cell: Vector2i in cells:
		box = box.expand(cell)
	return "X %d-%d, Y %d-%d" % [box.position.x, box.end.x, box.position.y, box.end.y]


## The figures in groups: a leader, then his men; men without a leader last.
func _groups(figures: Array, tell: Callable) -> Array:
	var out: Array = []
	for lead: Dictionary in figures.filter(Scout.is_leader):
		out.append("%s %s" % [_leader(lead), tell.call(lead)])
		var men := figures.filter(func(f: Dictionary) -> bool: return not Scout.is_leader(f) and int(f["owner_id"]) == int(lead["id"]))
		if not men.is_empty():
			out.append("  men: %s, moves %d" % [Loc.unit(str(men[0]["name"])), _eng.rules.get_entity_bw(men[0])])
			out.append_array(men.map(func(man: Dictionary) -> String: return "  %d %s" % [int(man["id"]), tell.call(man)]))
	var alone := figures.filter(func(f: Dictionary) -> bool: return not Scout.is_leader(f) and not figures.has(_eng.state.get_owner_leader(f)))
	return out + alone.map(func(man: Dictionary) -> String: return "%d %s of %s %s" % [int(man["id"]), Loc.unit(str(man["name"])),
		Loc.leader(str(_eng.state.get_owner_leader(man).get("name", ""))), tell.call(man)])


func _leader(lead: Dictionary) -> String:
	var title := Loc.title(str(lead["title"]))
	var out := "%d %s%s, moves %d" % [int(lead["id"]), Loc.leader(str(lead["name"])), ", " + title if not title.is_empty() else "", _eng.rules.get_entity_bw(lead)]
	if _scout.turns_the_dead(lead):
		out += ", DEADLY"
	if bool(lead.get("paralyzes", false)):
		out += ", PARALYSES: whoever fights his side cannot act in the next round"
	if not _is_own(lead):
		return out + (", magic resistance %d" % int(lead["mv"]) if int(lead["mv"]) > 0 else "")
	out += ", radius %d (A+%d D+%d)" % [_eng.command_radius(lead), int(lead["a_plus"]), int(lead["v_plus"])]
	out += ", experience %d of %d" % [int(lead["xp"]), int(lead["xp_threshold"])] if int(lead["xp_threshold"]) > 0 else ""
	out += ", tactic %d" % int(lead["tactic"]) if int(lead["tactic"]) > 0 else ""
	if bool(lead.get("berserk", false)):
		out += ", BERSERK: after a walk he strikes whoever stands beside him, friends too"
	return out + _spells(lead)


func _spells(lead: Dictionary) -> String:
	if int(lead["max_mp"]) <= 0:
		return ""
	var known: Array = range(_eng.data.spells.size()).filter(func(id: int) -> bool: return _eng.leader_spell_max_st(lead, id) > 0)
	return ", MP %d of %d, spells: %s" % [int(lead["mp"]), int(lead["max_mp"]),
		"; ".join(known.map(func(id: int) -> String: return spell(id, _eng.leader_spell_max_st(lead, id))))]


## A spell with what each strength costs and does from the middle outwards.
func spell(id: int, most: int) -> String:
	var record := _eng.data.get_spell(id)
	var levels: Array = (record["levels"] as Array).slice(0, most)
	var strengths := range(levels.size()).filter(func(i: int) -> bool: return levels[i] != null).map(func(i: int) -> String:
		return "%d = %d MP: %s" % [i + 1, int(record["mp_cost"][i]), "/".join((levels[i]["ring_values"] as Array).map(func(v: Variant) -> String: return str(int(v))))])
	return "%d %s (%s, aims at %s; strength %s)" % [id, Loc.spell(str(record["name"])), SPELL_EFFECTS.get(int(record["effect_type"]), ""),
		TARGETS.get(int(record["target_mode"]), ""), ", ".join(strengths)]


func _figure(f: Dictionary) -> String:
	var at := Scout.cell_of(f)
	var power := _scout.power(f, at)
	var ground := _eng.terrain_mod(f, at.x, at.y)
	return "at %d/%d LE %d A %d D %d%s" % [at.x, at.y, int(f["le"]), power.x, power.y, " ground %+d" % ground if ground != 0 else ""]


func _own_figure(f: Dictionary) -> String:
	var out := _figure(f)
	if int(f["acted"]) != 0 and _eng.state.post_move_attack_eid != int(f["id"]):
		out += ", has acted"
	else:
		var targets := _targets_of(f)
		out += ", can strike %s" % ", ".join(targets) if not targets.is_empty() else ""
	return out + _threat_to(f)


func _threat_to(f: Dictionary) -> String:
	var threats := _scout.threats(Scout.idx_of(f)).size()
	return ", in reach of %d enemies: likely -%s" % [threats, forecast.likely_loss(f)] if threats > 0 else ""


## The enemies a figure can strike in this round, and what that is likely to cost both.
func _targets_of(f: Dictionary) -> Array:
	var id := int(f["id"])
	var beside: Array = _eng.attackable_targets(id)
	var cells: Array = _eng.reachable_cells(id) if int(f["acted"]) == 0 and not _scout.foes.is_empty() else []
	return _scout.foes.filter(func(foe: Dictionary) -> bool: return beside.has(int(foe["id"])) or not OrderLines.cells_beside(cells, foe).is_empty()) \
		.map(func(foe: Dictionary) -> String: return "%d %s" % [int(foe["id"]), forecast.strike(f, foe, cells)])


func _is_own(f: Dictionary) -> bool:
	return int(_eng.state.get_owner_leader(f).get("faction", 2)) == 0


func _name(id: int) -> String:
	return who(_eng, id)


## Somebody with his id: "Raven (9)".
static func who(eng: DogEngine, id: int) -> String:
	var f := eng.state.get_entity(id)
	return _named(str(f.get("name", "")), id)


## The same with a name from the journal: whoever is meant may be gone. It is that of a leader or of a kind of men.
static func _named(name: String, id: int) -> String:
	return "%s (%d)" % [Loc.unit(Loc.leader(name)), id]


# --------------------------------------------------------- what has happened

## The events of the journal (AgentBridge.note_event) that a player remembers, "" without one.
func events(journal: Array) -> String:
	var lines := journal.map(_event).filter(func(line: String) -> bool: return not line.is_empty())
	return "SINCE THE LAST QUESTION\n" + "\n".join(lines) if not lines.is_empty() else ""


func _event(e: Dictionary) -> String:
	match str(e["type"]):
		"attack":
			return "%s struck %s: LE %d to %d, LE %d to %d" % [_named(e["attacker"], e["attacker_id"]), _named(e["defender"], e["defender_id"]),
				e["attacker_le"][0], e["attacker_le"][1], e["defender_le"][0], e["defender_le"][1]]
		"death":
			return "%s died" % _named(e["name"], e["id"])
		"spawn":
			return "%s appeared at %d/%d (%s)" % [_named(e["name"], e["id"]), e["x"], e["y"], e["side"]]
		"reward", "chest":
			return "Found: %d gold, %d experience%s" % [e["gold"], e["xp"], ", " + Loc.item(e["item"]) if not str(e["item"]).is_empty() else ""]
		"mission_won":
			return "THE MISSION WAS WON in round %d" % e["round"]
		"mission_lost":
			return "THE MISSION WAS LOST in round %d: %s" % [e["round"], e["reason"]]
		"dialogue":
			return "Somebody says: " + " ".join(StoryText.dialogue(str(e["key"]), Loc.is_english()).map(func(page: Dictionary) -> String: return " ".join(page["lines"])))
	return ""


## What the adviser would do (Adviser.take).
func advice(found: Dictionary) -> String:
	var steps := (found["steps"] as Array).map(func(step: Dictionary) -> String:
		return "- %s%s" % [_line_of(step["order"]), " (%s)" % step["step"] if not str(step["step"]).is_empty() else ""])
	var names := func(ids: Array) -> String: return ", ".join(ids.map(_name)) if not ids.is_empty() else "nobody"
	return "THE ADVISER would play the rest of this round like this:\n%s\nIt has tried that out once, the turn of the enemies included, with other dice than those that will fall: of yours died %s, of the enemies %s; LE of your leaders afterwards: %s.\nGive the order \"follow\" to let it play the round, give single orders of it yourself, or do something else." % [
		"\n".join(steps), names.call(found["lost"]), names.call(found["won"]),
		", ".join((found["leaders"] as Dictionary).keys().map(func(id: int) -> String: return "%s %d" % [_name(id), found["leaders"][id]]))]


static func _line_of(order: Dictionary) -> String:
	match str(order["action"]):
		"move":
			return "move %d %d %d" % [order["unit_id"], order["x"], order["y"]]
		"attack":
			return "attack %d %d" % [order["attacker_id"], order["defender_id"]]
		"cast":
			return "cast %d %d %d %d %d" % [order["caster_id"], order["spell_id"], order["st"], order["x"], order["y"]]
		"rest_all":
			return "rest_all %d" % order["leader_id"]
	return "%s %d" % ["stay" if str(order["action"]) == "suspend" else str(order["action"]), order["unit_id"]]


## The answers to what has been asked (Forecast.gd).
func answers(asked: Array) -> String:
	return "WHAT YOU HAVE ASKED\n" + "\n".join(asked.map(forecast.answer))


## What the model has learned (Memory.gd) and what holds here.
func lessons(memory: Memory, campaign: String) -> String:
	var tell := func(of: Array) -> String: return "\n".join(of.map(func(one: Dictionary) -> String: return "[%d] %s" % [one["number"], one["text"]])) if not of.is_empty() else "nothing yet"
	var mission := _eng.state.campaign_level()
	return "WHAT YOU REMEMBER FOR EVERY MISSION\n%s\nWHAT YOU REMEMBER FOR MISSION %d\n%s" % [tell.call(memory.lessons_for("", 0)), mission, tell.call(memory.lessons_for(campaign, mission))]


# ------------------------------------------------------ between the missions

## The leaders who can hire, and whom.
func market() -> String:
	var st := _eng.state
	var out := ["HIRE MEN for this mission. Gold: %d. Each leader leads up to 8 men of one kind; every mission begins without men." % st.gold]
	for lead: Dictionary in st.recruiters.map(st.get_entity):
		out.append("%s A %d D %d has %d men" % [_leader(lead), int(lead["ap"]), int(lead["vp"]), lead["unit_ids"].size()])
		for type: int in kinds_for(lead):
			var kind := _eng.data.get_recruit_unit(type)
			out.append("  type %d %s: %d gold each, A %d D %d moves %d" % [type, Loc.unit(str(kind["name"])), int(kind["gold_cost"]), int(kind["ap"]), int(kind["vp"]), int(kind["bw"])])
	return "\n".join(out)


func kinds_for(lead: Dictionary) -> Array:
	return (lead["recruit_types"] as Array).map(func(type: Variant) -> int: return int(type)) \
		.filter(func(type: int) -> bool: return not _eng.data.get_recruit_unit(type).is_empty())


## Who carries what, and what lies in the hand.
func equipment() -> String:
	var st := _eng.state
	var hand: Array = st.party_bag.map(func(id: Variant) -> String: return _item(int(id)))
	var out := ["EQUIPMENT for this mission. In the hand: %s. What is still in the hand afterwards is lost. An order \"take LEADER SLOT\" with an empty hand takes the item out of the slot into the hand." % (", ".join(hand) if not hand.is_empty() else "nothing")]
	for lead: Dictionary in st.recruiters.map(st.get_entity):
		var slots: Array = lead["equip_slots"]
		out.append("%s A %d D %d: %s" % [_leader(lead), int(lead["ap"]), int(lead["vp"]),
			", ".join(range(slots.size()).map(func(i: int) -> String: return "slot %d %s" % [i, _item(int(slots[i]))]))])
	return "\n".join(out)


func _item(id: int) -> String:
	if id <= 0:
		return "nothing"
	var item := _eng.data.get_item(id)
	return "%s (A %+d D %+d%s)" % [Loc.item(str(item["name"])), int(item["ap_bonus"]), int(item["vp_bonus"]), ", " + ITEM_EFFECTS[id] if ITEM_EFFECTS.has(id) else ""]


## The two classes somebody can take who is promoted.
func promotion() -> String:
	var choice := _eng.pending_promotion()
	var out := ["PROMOTION of %s: choose with \"class N\"." % _name(choice["leader_id"])]
	for i: int in choice["classes"].size():
		var c := _eng.data.get_promo_class(int(choice["classes"][i]))
		var as_leader := {"spell_mask": str(c["spell_mask_hex"]).hex_to_int(), "mp": int(c["mp"]), "max_mp": int(c["max_mp"])}
		var men := (c["recruit_types"] as Array).map(func(type: Dictionary) -> String: return Loc.unit(str(_eng.data.get_recruit_unit(int(type["unit_id"])).get("name", ""))))
		out.append("class %d: %s, A %d D %d, moves %d, radius %d (A+%d D+%d), magic resistance %d%s, leads %s%s" % [i, Loc.title(str(c["title"])), int(c["ap"]), int(c["vp"]),
			int(c["bw"]), int(c["bb"]), int(c["a_plus"]), int(c["v_plus"]), int(c["mv"]), _spells(as_leader), ", ".join(men), ", BERSERK" if bool(c["berserk"]) else ""])
	return "\n".join(out)
