## The built-in player: what to do next, for everything the game waits for (AgentBridge.waiting_for): orders in the
## battle (Commander.gd), men, equipment and promotions (Quartermaster.gd). One of several characters gives the orders; who
## it is Foresight.gd tries out. The dice are those of the game, and like everybody else he sees them when they have
## fallen.
extends "res://src/play/WatchedPlayer.gd"

const Commander := preload("res://src/play/Commander.gd")
const Foresight := preload("res://src/play/Foresight.gd")
const Orders := preload("res://src/play/Orders.gd")
const Purpose := preload("res://src/play/Purpose.gd")
const Quartermaster := preload("res://src/play/Quartermaster.gd")
const Rehearsal := preload("res://src/play/Rehearsal.gd")
const Style := preload("res://src/play/Style.gd")
const Temper := preload("res://src/play/Temper.gd")
const Worth := preload("res://src/play/Worth.gd")

## Numbers for Temper.gd: {"missions": {"1": [numbers, …]}, "any": [numbers, …]}, the best first. Where one has lost a
## mission, the next may win it.
const TEMPERS := "res://data/tempers.json"
## When a hero is in danger, copies of the first character are tried out who are so many times as careful, or as bold.
const OTHERS := [
	{"leader_fear": 2.0, "leader_wounds": 2.0},
	{"leader_fear": 3.0, "leader": 3.0, "aftermath": 2.0},
	{"fear": 2.0, "leader_fear": 2.5, "care": 2.0, "enough": 2.0},
	{"leader_fear": 4.0, "leader": 4.0, "precious": 2.0, "aftermath": 3.0, "tired": 0.5, "step_leader": 0.4},
	{"leader_fear": 0.5},
]
## Another one lets the enemies come for so many rounds, or does not when the first one does.
const WAIT := 10.0
## So often a mission is begun again for the sake of a promotion.
const TRIES_FOR_A_RANK := 6
## Nobody gets beyond this rank.
const HIGHEST := 3
## After so many refused orders in a round it ends.
const MOST_REFUSALS := 12

static var _tempers := {}

var _eng: DogEngine
var _purpose: Purpose
var _quartermaster: Quartermaster
var _style: Style
## The characters who may play the mission, the usual one first, and the one who gives the orders now.
var _characters: Array = []
var _tries := 0
## Whether the promotion the next mission needs could be reached when he took over (Temper.pupil_rank), and the rank somebody
## had then who had better not be promoted (Temper.modest).
var _can_be_promoted := false
var _modest_rank := HIGHEST
var _character := {}
var _commander: Commander = null
## What somebody has to know who takes over now.
var _memory := Commander.fresh()
## The mission and round the orders are for.
var _level := -1
var _round := -1
## Tries out who had better give the next order, and whether that has been chosen.
var _foresight: Foresight = null
var _is_chosen := false
## Whether the last order has been carried out, and whether it was a fight or a spell.
var _is_due := false
var _has_fought := false
## Whether the game waits for an order, and how long it has done so in this round, in milliseconds of thought.
var _is_awaited := false
var _waited := 0.0
## The order that takes the place of one the game has refused, and how many it has refused in this round.
var _instead := {}
var _refusals := 0
## Why the mission cannot be won any more, as far as he sees (Commander.hopeless).
var _hopeless := ""


func _init(engine: DogEngine) -> void:
	_eng = engine
	_purpose = Purpose.new(engine)
	begin_mission(0)


## A mission begins, after so many tries that have failed.
func begin_mission(tries: int) -> void:
	var tempers := _tempers_of(_eng.state.campaign_level() if _eng.state.level_script == "original" else -1)
	_style = Style.new(_eng.state.style)
	_characters = range(tempers.size()).map(func(i: int) -> Dictionary:
		return _style.applied_to(tempers[(i + tries) % tempers.size()], _eng.state, tries))
	_tries = tries
	_can_be_promoted = false
	_modest_rank = HIGHEST
	_characters.append(_characters[0].merged({"wait": WAIT if Temper.new(_characters[0]).wait == 0.0 else 0.0}, true))
	_characters.append_array(OTHERS.map(func(changes: Dictionary) -> Dictionary: return Temper.changed(_characters[0], changes)))
	_quartermaster = Quartermaster.new(_eng, Temper.new(_characters[0]))
	_level = -1
	_commander = null
	_foresight = null
	_hopeless = ""


## Why it is better to begin the mission again, "" when it is not.
func given_up() -> String:
	return _hopeless if not _hopeless.is_empty() or _tries >= TRIES_FOR_A_RANK else _regret()


## What makes a later mission nearly impossible although this one can be won: somebody is "held_back" without the promotion
## he needs, or has been promoted "too_early".
func _regret() -> String:
	if _can_be_promoted and Commander.is_held_back(_eng, _usual()):
		return "held_back"
	var modest := _eng.state.get_entity(int(_usual().modest))
	return "too_early" if not modest.is_empty() and Worth.rank_of(modest) > _modest_rank else ""


func _note_the_ranks() -> void:
	_can_be_promoted = not Commander.is_held_back(_eng, _usual())
	var modest := _eng.state.get_entity(int(_usual().modest))
	_modest_rank = Worth.rank_of(modest) if not modest.is_empty() else HIGHEST


## The character who usually plays the mission.
func _usual() -> Temper:
	return Temper.new(_characters[0])


static func _tempers_of(mission: int) -> Array:
	if _tempers.is_empty():
		_tempers = JSON.parse_string(FileAccess.get_file_as_string(TEMPERS))
	return _tempers["missions"].get(str(mission), _tempers["any"])


func spares_heroes() -> bool:
	return true


## Somebody else gives orders, too: looks round, so that nothing that happens is missed, and thinks anew from where the
## battle stands when asked.
func look_on() -> void:
	_look_up()
	if _commander != null:
		_commander.begin()
		_commander.think()
		_is_due = true
		_has_fought = true


## The rest of the round as it would be played, on a copy with such dice, when the next order is known.
func rehearse(dice: int) -> Rehearsal:
	var game := _eng.copy()
	game.state.rng.seed = dice
	return Rehearsal.new(game, Temper.new(_character), _memory)


## Thinks for so many milliseconds, if there is something to find out: while the player who watches sees an order carried
## out, the next one is being thought about.
func think(milliseconds: float) -> void:
	_look_up()
	if _foresight == null:
		return
	var begin := Time.get_ticks_usec()
	while not _is_decided() and Time.get_ticks_usec() - begin < milliseconds * 1000.0:
		_think_further()
	if _is_awaited:
		_waited += (Time.get_ticks_usec() - begin) / 1000.0


## The next command for AgentBridge.act(); {} while it is still thinking.
func next(waiting_for: String) -> Dictionary:
	_look_up()
	match waiting_for:
		"recruit":
			return _or_done(_quartermaster.recruit())
		"equip":
			return _or_done(_quartermaster.equip())
		"promote":
			var id := int(_eng.pending_promotion()["leader_id"])
			return {"action": "promote", "leader_id": id, "branch": _way(id)}
		"play":
			return _next_order()
	return {}


## What an order of the battle to a figure is for (Purpose.gd).
func purpose(order: Dictionary, figure: int) -> Dictionary:
	if _commander == null:
		return _purpose.of(order, figure, {})
	return _purpose.of(order, figure, _commander.order_after_walk(), _commander.is_waiting())


## The game has carried out an order, or has not.
func answered(order: Dictionary, answer: Dictionary) -> void:
	_is_due = true
	_has_fought = bool(answer["ok"]) and str(order["action"]) in ["attack", "cast"]
	if bool(answer["ok"]) or not str(order["action"]) in ["move", "attack", "cast", "rest", "rest_all"]:
		return
	push_warning("Refused: %s: %s" % [order, answer.get("error", "")])
	_refusals += 1
	# Who cannot do it does nothing in this round, and the others think again.
	_instead = {"action": "end_turn"} if _refusals > MOST_REFUSALS else {"action": "suspend", "unit_id": Orders.figure_of(order)}


## Which way a leader goes with his promotion. When the mission depends on it, it is the one he wins with most often.
func _way(id: int) -> int:
	var usual := _usual()
	var is_needed := usual.pupil_rank > 0.0 and int(usual.pupil) == id
	var way := -1 if is_needed else _style.way(_eng.state.get_entity(id), _quartermaster.good_ways(id))
	return way if way >= 0 else _quartermaster.promote(id)


## In which way he plays this campaign.
func note() -> String:
	return _style.words(_eng.state, int(_usual().modest))


# ------------------------------------------------------------------- the battle

## Looks whether another order is due. When a round begins or a fight is over, everything can be different: then it is
## tried out again who had better go on.
func _look_up() -> void:
	var st := _eng.state
	if not _eng.pending_promotion().is_empty():
		return
	if st.mustering:
		_foresight = null
		_commander = null
		return
	var is_new := st.level != _level or st.round_num != _round
	if is_new:
		_begin_round()
	elif _is_due:
		_memory = _commander.memory_midway()
	else:
		return
	if is_new or _has_fought:
		_foresight = Foresight.new(_eng, _memory, [_character] + _characters.filter(func(c: Dictionary) -> bool: return c != _character))
		_is_chosen = false
	else:
		_commander.begin()
	_is_due = false
	_has_fought = false


func _begin_round() -> void:
	if _level != _eng.state.level:
		_note_the_ranks()
	_level = _eng.state.level
	_round = _eng.state.round_num
	_refusals = 0
	_waited = 0.0
	_instead = {}
	_memory = Commander.fresh() if _commander == null else _commander.memory()
	_hopeless = Commander.hopeless(_eng, _memory)
	_command(_characters[0])


## This character gives the orders from now on.
func _command(character: Dictionary) -> void:
	_character = character
	_commander = Commander.new(_eng, Temper.new(_character))
	_commander.recall(_memory)
	_quartermaster = Quartermaster.new(_eng, Temper.new(_character))


## Whether the next order is known.
func _is_decided() -> bool:
	return _is_chosen and _commander.is_done()


func _think_further() -> void:
	if _is_chosen:
		_commander.think()
	elif _foresight.is_busy():
		_foresight.think()
	else:
		_choose()


func _choose() -> void:
	_is_chosen = true
	if _foresight.best() != _character:
		_command(_foresight.best())
	_commander.begin()


func _next_order() -> Dictionary:
	if not _instead.is_empty():
		var order := _instead
		_instead = {}
		return order
	if not _is_chosen and _foresight.is_ready(_waited):
		_choose()
	_is_awaited = not _is_decided()
	return {} if _is_awaited else _commander.order()


static func _or_done(order: Dictionary) -> Dictionary:
	return order if not order.is_empty() else {"action": "advance"}
