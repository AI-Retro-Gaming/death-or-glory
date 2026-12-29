## Orders in words, and what they are for (Purpose.gd), for whoever watches somebody else play.
extends "res://src/app/AppPart.gd"

const Scout := preload("res://src/play/Scout.gd")

## From the east on round to the north-east, clockwise.
const WINDS := [["im Osten", "in the east"], ["im Südosten", "in the south-east"], ["im Süden", "in the south"],
	["im Südwesten", "in the south-west"], ["im Westen", "in the west"], ["im Nordwesten", "in the north-west"],
	["im Norden", "in the north"], ["im Nordosten", "in the north-east"]]
## So near something is close by, cells.
const NEAR := 6.0
## More opponents than that are not named.
const MOST_NAMES := 2
## What a figure does, for one (a leader) and for many (the men of a squad), German and English.
const DEEDS := {
	"strike": [["%s zieht heran, um anzugreifen: %s", "%s moves up to attack %s"], ["%s ziehen heran, um anzugreifen: %s", "%s move up to attack %s"]],
	"finish": [["%s greift an: %s, schon geschwächt", "%s attacks %s, already weakened"], ["%s greifen an: %s, schon geschwächt", "%s attack %s, already weakened"]],
	"march": [["%s rückt vor", "%s advances"], ["%s rücken vor", "%s advance"]],
	"retreat": [["%s weicht zurück", "%s falls back"], ["%s weichen zurück", "%s fall back"]],
	"gather": [["%s schließt auf", "%s closes up"], ["%s schließen auf", "%s close up"]],
	"wait": [["%s bezieht Stellung und erwartet den Gegner", "%s takes position and awaits the enemy"], ["%s beziehen Stellung und erwarten den Gegner", "%s take position and await the enemy"]],
	"move": [["%s zieht", "%s moves"], ["%s ziehen", "%s move"]],
	"attack": [["%s greift an: %s", "%s attacks %s"], ["%s greifen an: %s", "%s attack %s"]],
	"rest": [["%s rastet, um Kraft zu schöpfen", "%s rests to recover"], ["%s rasten, um Kraft zu schöpfen", "%s rest to recover"]],
}


## The order in words, "" for one that needs none. `figure`: whom it is given to.
func order(what: Dictionary, figure: int, why: Dictionary) -> String:
	var action := str(what["action"])
	var deed := str(why.get("step", ""))
	if deed.is_empty():
		deed = action
	if DEEDS.has(deed):
		var text := _say(DEEDS[deed][0 if _is_leader(figure) else 1])
		return text % ([_name(figure), _name(int(why.get("foe", what.get("defender_id", -1))))] if text.count("%s") == 2 else [_name(figure)])
	match action:
		"cast":
			return _say(["%s zaubert: %s", "%s casts %s"]) % [_name(figure), Loc.spell(str(eng.data.get_spell(int(what["spell_id"]))["name"]))]
		"rest_all":
			return _say(["%s und seine Leute rasten, um Kraft zu schöpfen", "%s and the squad rest to recover"]) % _name(figure)
		"recruit":
			return _say(["%s wirbt an: %d %s", "%s hires: %d %s"]) % [_name(figure), int(what["count"]), Loc.unit(str(eng.data.get_recruit_unit(int(what["unit_type_id"]))["name"]))]
		"equip":
			var bag: Array = eng.state.party_bag
			var place := int(what.get("bag_index", 0))
			var is_taken := place < bag.size()
			var item: int = int(bag[place]) if is_taken else int(eng.state.get_entity(figure)["equip_slots"][int(what["slot"])])
			return _say(["%s nimmt: %s", "%s takes: %s"] if is_taken else ["%s legt ab: %s", "%s puts down: %s"]) % [_name(figure), Loc.item(str(eng.data.get_item(item)["name"]))]
		"end_turn":
			return _say(["Die Runde ist zu Ende, der Feind ist am Zug", "The round is over, the enemy moves"])
	return ""


## What the group of a figure is after, "" when nothing is known.
func goal(figure: int, why: Dictionary) -> String:
	var aim: Dictionary = why.get("goal", {})
	if aim.has("foe"):
		return _say(["%s den Fluchtweg abschneiden", "cut off the escape of %s"]) % _name(aim["foe"])
	if aim.has("foes"):
		return _victims(aim["foes"])
	if not aim.has("cells"):
		return ""
	var lead := eng.state.get_owner_leader(eng.state.get_entity(figure))
	var place := _where(lead, aim["cells"])
	if not (aim.get("opens", {}) as Dictionary).is_empty():
		return _say(["%s den Weg öffnen", "open the way %s"]) % place
	if (aim["who"] as Array).has(int(lead["id"])):
		return _say(["den Ort %s erreichen", "reach the place %s"]) % place
	return _say(["%s zu dem Ort %s bringen", "take %s to the place %s"]) % [_name(aim["who"][0]), place]


func _victims(foes: Array) -> String:
	if foes.size() > MOST_NAMES:
		return _say(["alle Anführer des Feindes besiegen", "defeat all leaders of the enemy"])
	return _say(["%s besiegen", "defeat %s"]) % _say([" und ", " and "]).join(foes.map(_name))


## Where a place lies for a leader: a quarter of the sky, or close by.
func _where(lead: Dictionary, cells: Array) -> String:
	var middle: Vector2 = cells.reduce(func(sum: Vector2, cell: Vector2i) -> Vector2: return sum + Vector2(cell), Vector2.ZERO) / cells.size()
	var way := middle - Vector2(Scout.cell_of(lead))
	if way.length() < NEAR:
		return _say(["ganz in der Nähe", "close by"])
	return _say(WINDS[posmod(roundi(way.angle() / (TAU / 8)), 8)])


## A leader by name, a man of a squad with his leader's.
func _name(id: int) -> String:
	var f := eng.state.get_entity(id)
	if _is_leader(id):
		return Loc.leader(str(f["name"]))
	return "%s (%s)" % [Loc.unit(str(f.get("name", ""))), Loc.leader(str(eng.state.get_owner_leader(f).get("name", "")))]


func _is_leader(id: int) -> bool:
	return str(eng.state.get_entity(id).get("kind", "")) == "lead"


func _say(texts: Array) -> String:
	return texts[1 if is_english() else 0]
