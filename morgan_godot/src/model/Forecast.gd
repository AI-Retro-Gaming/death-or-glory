## What a language model would otherwise have to work out in its head, from what it can see: how a fight is likely to end, how
## dangerous a cell is, how far a way is, and sums. The odds are those the built-in player goes by (Dangers.gd).
extends RefCounted

const Dangers := preload("res://src/play/Dangers.gd")
const OrderLines := preload("res://src/model/OrderLines.gd")
const Scout := preload("res://src/play/Scout.gd")
const Ways := preload("res://src/play/Ways.gd")

## What can be asked; the numbers after "|" can be left out.
const FORMS := {"fight": "STRIKER STRUCK | X Y", "danger": "ID X Y", "way": "ID X Y", "calc": "SUM"}
## Below this nobody has to be told that somebody may fall.
const UNLIKELY := 0.05
const LONGEST_SUM := 200
const FUNCTIONS := ["min", "max", "abs", "floor", "ceil", "round", "sqrt", "pow"]

var _eng: DogEngine
var _scout: Scout
var _dangers: Dangers
var _orders: OrderLines


## `scout` has to look round before something is asked in a new position; then forget() is called.
func _init(engine: DogEngine, scout: Scout) -> void:
	_eng = engine
	_scout = scout
	_dangers = Dangers.new(scout, true)
	_orders = OrderLines.new(engine)


func forget() -> void:
	_dangers.forget()


# ------------------------------------------------------------ for the report

## What it would cost to strike an enemy, from the best of the cells somebody can walk to or from where he stands:
## "-1.2/-3.8 kills 40%".
func strike(f: Dictionary, foe: Dictionary, cells: Array) -> String:
	var from := Scout.cell_of(f) if _are_beside(Scout.cell_of(f), foe) else _orders.cell_to_strike(f, foe, cells)
	return _odds(_dangers.strike(f, from, foe))


## What a figure is likely to lose in the turn of the enemies when it stays where it is.
func likely_loss(f: Dictionary) -> String:
	return "%.1f" % minf(_dangers.losses(f, Scout.cell_of(f), int(f["le"])), int(f["le"]))


static func _odds(fight: Vector4) -> String:
	var out := "-%.1f/-%.1f" % [fight.x, fight.y]
	if fight.w >= UNLIKELY:
		out += " kills %d%%" % roundi(fight.w * 100.0)
	return out + (" DIES %d%%" % roundi(fight.z * 100.0) if fight.z >= UNLIKELY else "")


# ---------------------------------------------------------------- questions

## The answer to one line, in one line.
func answer(line: String) -> String:
	return "%s: %s" % [line.left(LONGEST_SUM), _answer(line)]


func _answer(line: String) -> String:
	var parts := OrderLines.parts_of(line)
	var word: String = parts[0]
	var n: Array = parts[1]
	if word == "calc":
		return sum(line.substr(line.to_lower().find("calc") + 4))
	if not FORMS.has(word):
		return "unknown; you can ask %s" % ", ".join(FORMS.keys().map(func(form: String) -> String: return '"%s %s"' % [form, FORMS[form]]))
	if _eng.state.map_w == 0 or _scout.own().is_empty():
		return "only in a battle"
	if n.size() != 3 and word != "fight" or word == "fight" and not n.size() in [2, 4]:
		return 'must be "%s %s"' % [word, FORMS[word]]
	match word:
		"fight":
			return _fight(n[0], n[1], Vector2i(n[2], n[3]) if n.size() == 4 else OrderLines.NOWHERE)
		"danger":
			return _danger(n[0], Vector2i(n[1], n[2]))
	return _way(n[0], Vector2i(n[1], n[2]))


## Somebody strikes somebody; `at`: the cell the own one of them stands on.
func _fight(striker: int, struck: int, at: Vector2i) -> String:
	var is_mine := _is_own(striker)
	var own := _eng.state.get_entity(striker if is_mine else struck)
	var foe := _eng.state.get_entity(struck if is_mine else striker)
	if not _is_own(int(own.get("id", 0))) or not _scout.foes.any(func(one: Dictionary) -> bool: return int(one["id"]) == int(foe.get("id", 0))):
		return "needs one of your figures and an enemy in sight"
	if is_mine and at == OrderLines.NOWHERE:
		var beside := _are_beside(Scout.cell_of(own), foe)
		at = Scout.cell_of(own) if beside else _orders.cell_to_strike(own, foe, _eng.reachable_cells(striker))
		if at == OrderLines.NOWHERE:
			return "%d cannot get beside %d in this round; name a cell beside him to know what it would be like from there" % [striker, struck]
	elif at == OrderLines.NOWHERE:
		at = Scout.cell_of(own)
	if not _is_ground(at) or is_mine and not _are_beside(at, foe):
		return "%d/%d is no cell %s" % [at.x, at.y, "beside %d" % struck if is_mine else "for that"]
	var fight := _dangers.strike(own, at, foe) if is_mine else _dangers.blow(foe, own, at)
	return "with %d on %d/%d: %d of %d LE loses %.1f, falls %d%%; %d of %d LE loses %.1f, falls %d%%" % [int(own["id"]), at.x, at.y,
		int(own["id"]), int(own["le"]), fight.x, roundi(fight.z * 100.0), int(foe["id"]), int(foe["le"]), fight.y, roundi(fight.w * 100.0)]


func _danger(id: int, at: Vector2i) -> String:
	if not _is_own(id) or not _is_ground(at):
		return "needs one of your figures and a cell of the map"
	var f := _eng.state.get_entity(id)
	var foes: Array = _scout.threats(DogState.cell_idx(at.x, at.y)).map(func(foe: Dictionary) -> int: return int(foe["id"]))
	if foes.is_empty():
		return "no enemy in sight gets there in his next turn"
	return "%s can strike there in the next turn; with your figures as they stand now it is likely to lose %.1f of %d LE" % [
		", ".join(foes.map(str)), _dangers.losses(f, at, int(f["le"])), int(f["le"])]


func _way(id: int, to: Vector2i) -> String:
	if not _is_own(id) or not _is_ground(to):
		return "needs one of your figures and a cell of the map"
	var f := _eng.state.get_entity(id)
	var bw := _eng.rules.get_entity_bw(f)
	var way := _orders.way_to(f, to)[Scout.idx_of(f)]
	if way >= Ways.FAR:
		return "there is no way"
	return "about %.1f points, %d rounds with %d moves" % [way / 256.0, ceili(way / 256.0 / bw), bw]


func _is_own(id: int) -> bool:
	var f := _eng.state.get_entity(id)
	return not f.is_empty() and Scout.is_there(f) and int(_eng.state.get_owner_leader(f).get("faction", 2)) == 0


func _is_ground(cell: Vector2i) -> bool:
	return cell.x >= 1 and cell.y >= 1 and cell.x <= _eng.state.map_w and cell.y <= _eng.state.map_h


static func _are_beside(cell: Vector2i, foe: Dictionary) -> bool:
	return not OrderLines.cells_beside([cell], foe).is_empty()


# --------------------------------------------------------------------- sums

## Works out a sum: numbers, + - * / ( ), comparisons and FUNCTIONS. Nothing else gets to the engine's own calculator.
static func sum(text: String) -> String:
	text = text.to_lower().strip_edges()
	var words := RegEx.create_from_string("[a-z_]+").search_all(text).map(func(found: RegExMatch) -> String: return found.get_string())
	if text.is_empty() or text.length() > LONGEST_SUM or RegEx.create_from_string("[^0-9a-z+*/().,<>= -]").search(text) != null \
			or not words.all(func(word: String) -> bool: return word in FUNCTIONS):
		return "only numbers, + - * / ( ) < > and %s, up to %d letters" % [", ".join(FUNCTIONS), LONGEST_SUM]
	var expression := Expression.new()
	# Whole numbers would be divided without a rest.
	if expression.parse(RegEx.create_from_string("(?<![\\d.])(\\d+)(?![\\d.])").sub(text, "$1.0", true)) != OK:
		return "this is no sum"
	var value: Variant = expression.execute([], null, false)
	if expression.has_execute_failed() or value == null:
		return "this cannot be worked out"
	return String.num(value, 3) if value is float else str(value)
