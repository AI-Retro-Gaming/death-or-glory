## Somebody else plays and the player watches (WatchedPlayer.gd): the built-in player (AutoPlayer.gd), a language model
## (ModelPlayer.gd) or a program (ProgramPlayer.gd). It goes at a pace that can be followed: an order is first shown as a player gives it (OrderPreview.gd), then carried
## out through AgentBridge.act(); dialogues and story pages stay open as long as it takes to read them, and a voice that
## reads them ends before the game goes on, however fast it goes. A mission that is lost, or in which a hero has fallen,
## begins again.
extends "res://src/app/AppPart.gd"

const AutoPlayer := preload("res://src/play/AutoPlayer.gd")
const ModelPlayer := preload("res://src/model/ModelPlayer.gd")
const ProgramPlayer := preload("res://src/play/ProgramPlayer.gd")
const WatchedPlayer := preload("res://src/play/WatchedPlayer.gd")
const OrderPreview := preload("res://src/app/OrderPreview.gd")
const OrderWords := preload("res://src/app/OrderWords.gd")
const RetryWords := preload("res://src/app/RetryWords.gd")
const SaveGames := preload("res://src/app/SaveGames.gd")
const Scout := preload("res://src/play/Scout.gd")
const Style := preload("res://src/play/Style.gd")

const SPEEDS := [0.5, 1.0, 2.0, 4.0]
## Seconds at normal speed: how long the figure and its range are shown, then the target, and the pause after an order.
const FIGURE_DUR := 0.8
const TARGET_DUR := 0.9
const AFTER_DUR := 0.35
## How long the others wait before they are carried out.
const BEFORE := {"promote": 3.0, "advance": 1.6, "end_turn": 0.7}
## How long the leader and what he is going to buy or take are shown.
const CHOICE_DUR := 0.9
## Reading: at least so long, and so many letters in a second.
const LOOK_DUR := 1.3
const LETTERS := 24.0
## After a text has been read aloud, seconds at every speed.
const BREATH := 0.7
## A mission that is tried again takes other dice than before.
const DICE_PER_TRY := 7
## After so many tries a mission goes on although a hero has fallen in it: some cannot be spared.
const TRIES_FOR_A_HERO := 12
## So long the player thinks about the next round in every picture, milliseconds; the second when all wait for him.
const THINKING := 4.0
const THINKING_HARD := 8.0
## When he needs longer than so many seconds, the bar says so.
const SILENT := 1.0

## Something about it has changed: info().
signal changed

var preview := OrderPreview.new()
var _words := OrderWords.new()

var _player: WatchedPlayer = null
var _is_paused := false
var _speed := 1
## What the player who plays is doing, what for, and what else there is to know about him, in words.
var _text := ""
var _goal := ""
var _note := ""
## He cannot go on until the person who watches says so.
var _is_stuck := false
var _is_thinking := false
## What follows: [what to do, seconds to wait then].
var _plan: Array = []
var _wait := 0.0
## So long the game has been waiting for an order.
var _thought := 0.0
## The text on screen that is being read.
var _reading := ""
## A voice has read it.
var _is_heard := false
## The mission being played, the tries in it that have failed, and its heroes who have been seen alive, by id.
var _mission := ""
var _tries := 0
var _heroes := {}
## The battle as it was when the watching began, for a game that has come without the start of its mission (a file).
var _beginning := {}


func bind(m: Node, s: Session) -> void:
	super(m, s)
	preview.bind(m, s)
	_words.bind(m, s)


func is_on() -> bool:
	return _player != null


## The program whose orders are shown; null when none plays.
func program() -> ProgramPlayer:
	return _player as ProgramPlayer


## How much faster than normal everything goes.
func speed() -> float:
	return SPEEDS[_speed] if is_on() else 1.0


func info() -> Dictionary:
	return {"on": is_on(), "paused": _is_paused, "speed": speed(), "text": _text, "goal": _goal, "note": _note, "stuck": _is_stuck,
		"talks": is_on() and _player.talks(), "thinks": _is_thinking}


## Whether there is a game to watch: on the title screen there is none before the player begins one.
func is_in_game() -> bool:
	return is_on() and (program() == null or session.flow_state != Session.FLOW_TITLE)


# ----------------------------------------------------------------- switches

## The built-in player goes on with the running game, on the title screen with a new one.
func start() -> void:
	_go_on_with(AutoPlayer.new(eng))


## A language model does, asked through `service` (ModelService.gd, ModelInbox.gd); so often in a mission it may ask for
## advice.
func start_model(service: Object, most_advice: int) -> void:
	_go_on_with(ModelPlayer.new(eng, service, main.model_chat, main.model_memory, bridge().events_since,
		func() -> String: return session.campaign.id, most_advice))


## Whether it plays that is asked through this service.
func is_asking(service: Object) -> bool:
	return _player is ModelPlayer and (_player as ModelPlayer).is_asking(service)


func _go_on_with(who: WatchedPlayer) -> void:
	_begin(who)
	if session.flow_state == Session.FLOW_TITLE:
		title.begin_new_game()


## A program plays from now on.
func start_program() -> void:
	_begin(ProgramPlayer.new())


func _begin(who: WatchedPlayer) -> void:
	if session.flow_state == Session.FLOW_PLAY and not main.is_input_locked():
		main.play_input.cancel_input()
	if is_on():
		_player.leave()
	_player = who
	_is_paused = false
	_is_stuck = false
	_is_thinking = false
	_note = who.note()
	_mission = ""
	_text = ""
	_goal = ""
	forget()
	changed.emit()


## The player takes over.
func stop() -> void:
	if not is_on():
		return
	_player.leave()
	_player = null
	forget()
	if session.flow_state == Session.FLOW_PLAY and not main.is_input_locked():
		main.play_input.cancel_input()
	changed.emit()


## The game has gone back to the title screen. The built-in player has nothing more to play; a program can begin again.
func leave_game() -> void:
	if program() == null:
		stop()
	else:
		changed.emit()


func pause(on: bool) -> void:
	_is_paused = on
	if _is_stuck and not on:
		_is_stuck = false
		_player.go_on()
	changed.emit()


func set_speed(factor: float) -> void:
	_speed = maxi(0, SPEEDS.find(factor))
	changed.emit()


func next_speed() -> void:
	set_speed(SPEEDS[(_speed + 1) % SPEEDS.size()])


## Something else is on screen now (a loaded game, the title): what was planned is void.
func forget() -> void:
	_plan.clear()
	_wait = 0.0
	_reading = ""
	if is_on():
		_player.forget()


# ------------------------------------------------------------------- playing

## Every frame (Main._process).
func process(dt: float) -> void:
	if not is_on() or main.view.is_showing() or main.view.is_opening():
		return
	var waiting: String = bridge().waiting_for()
	if _is_paused:
		_player.listen(waiting)
	elif session.flow_state == Session.FLOW_PLAY:
		_player.think(THINKING_HARD if waiting == "play" else THINKING)
	if not _is_stuck and not _player.trouble().is_empty():
		_is_stuck = true
		_say(_player.trouble())
		pause(true)
	if _is_paused:
		_say(_text, _goal)
		return
	_wait -= dt * speed()
	if _wait > 0.0:
		return
	if not _plan.is_empty():
		# A menu the player has opened comes first.
		if waiting.is_empty():
			return
		var step: Array = _plan.pop_front()
		_wait = step[1]
		(step[0] as Callable).call()
		return
	if title.visible and title.in_dialogue() or waiting.is_empty():
		_read()
	else:
		_greet_mission()
		if waiting == "play" and _is_worth_another_try():
			_try_again()
			return
		var order: Dictionary = _player.next(waiting)
		_thought = 0.0 if not order.is_empty() else _thought + dt
		if not order.is_empty():
			_present(order)
		elif _thought > SILENT and program() == null:
			_say(_player.pastime(), _goal)


func bridge() -> RefCounted:
	return main.bridge


func _greet_mission() -> void:
	var mission := "%s/%d" % [session.campaign.id, eng.state.campaign_level()]
	if mission != _mission:
		_mission = mission
		_tries = 0
		_heroes = {}
		_beginning = {} if main.saveload.has_level_start(eng.state.campaign_level()) else SaveGames.build(eng, session.campaign, "")
		if _player is AutoPlayer and eng.state.style == 0:
			eng.state.style = Style.draw()
		_player.begin_mission(0)


## Whether the mission is better begun again: a hero has fallen, or the player gives up.
func _is_worth_another_try() -> bool:
	return not _fallen_heroes().is_empty() or not _player.given_up().is_empty()


## The names of the heroes who were alive in this mission and are not any more, as long as they are worth another try.
func _fallen_heroes() -> Array:
	var fallen := []
	if not _player.spares_heroes() or _tries >= TRIES_FOR_A_HERO:
		return fallen
	for f: Dictionary in eng.state.entities.values():
		if Scout.is_hero(eng.state, f):
			if int(f["le"]) > 0:
				_heroes[int(f["id"])] = true
			elif _heroes.has(int(f["id"])):
				fallen.append(str(f["name"]))
	return fallen


func _present(order: Dictionary) -> void:
	var figure := preview.figure_of(order)
	var why: Dictionary = _player.purpose(order, figure) if preview.shows(order) else {}
	if str(order["action"]) != "suspend":
		_say(str(order.get("say", _words.order(order, figure, why))), str(order.get("plan", _words.goal(figure, why))))
	if preview.shows(order):
		if eng.state.post_move_attack_eid != figure:
			_plan.append([preview.show_figure.bind(order), FIGURE_DUR])
		if preview.has_target(order):
			_plan.append([preview.show_target.bind(order), TARGET_DUR])
	elif preview.is_choice(order):
		_plan.append([preview.show_choice.bind(order), CHOICE_DUR])
	else:
		_wait = BEFORE.get(str(order["action"]), 0.0)
	_plan.append([_carry_out.bind(order), AFTER_DUR])


func _carry_out(order: Dictionary) -> void:
	map_view.reset_input_mode()
	var answer: Dictionary = bridge().act(order)
	if is_on():
		_player.answered(order, answer)


func _say(text: String, goal := "") -> void:
	if text != _text or goal != _goal or _player.note() != _note or _player.is_thinking() != _is_thinking:
		_text = text
		_goal = goal
		_note = _player.note()
		_is_thinking = _player.is_thinking()
		changed.emit()


# ------------------------------------------------------------------- reading

## Something is on screen that has to be read or watched before the game goes on.
func _read() -> void:
	var text := _shown_text()
	if text.is_empty():
		return
	if text != _reading:
		_reading = text
		_is_heard = false
		_wait = LOOK_DUR + text.length() / LETTERS
		return
	if audio.is_speaking():
		_is_heard = true
		return
	if _is_heard:
		_is_heard = false
		_wait = BREATH * speed()
		return
	_reading = ""
	if session.flow_state == Session.FLOW_DEFEAT and _player.tries_again() \
			or session.flow_state == Session.FLOW_PROLOGUE and _is_worth_another_try():
		_try_again()
	elif title.visible and title.in_dialogue():
		title.advance()
	else:
		bridge().advance()


## The text of the open window; "" for what ends by itself and for windows the player has opened.
func _shown_text() -> String:
	if title.visible and title.in_dialogue():
		return title.dialogue_text()
	if battle.visible:
		return ""
	if overlays.is_open():
		var window := overlays.info()
		match overlays.mode:
			"dialogue", "death":
				return " ".join(window["lines"])
			"reward":
				return "%s: %d %d %s" % [window.get("name", ""), int(window.get("gold", 0)), int(window.get("xp", 0)), window["item"]]
		return ""
	if book.is_open():
		var page := book.info()
		return str(page.get("text", page.get("book", "")))
	if action_menu.is_open():
		return str(action_menu.info().get("text", ""))
	if story.is_open():
		var page := story.info()
		return " ".join([page["mode"], page["page"], page.get("header", ""), page.get("text", ""), page.get("card", ""), page.get("briefing", "")])
	return ""


func _go_back_to_the_beginning() -> bool:
	var back: Dictionary = main.saveload.load_level_start(eng.state.campaign_level()) if _beginning.is_empty() else main.saveload.apply(_beginning)
	return bool(back["ok"])


## The mission begins again as it was prepared, with other dice and another temper, after a page that says why.
func _try_again() -> void:
	var tries := _tries + 1
	var why := RetryWords.page(eng.state, _fallen_heroes(), _player.given_up(), tries + 1)
	var style: int = eng.state.style
	if not _go_back_to_the_beginning():
		stop()
		return
	eng.state.style = style
	_tries = tries
	_heroes = {}
	for i in _tries * DICE_PER_TRY:
		eng.state.rand_int(100)
	_player.begin_mission(_tries)
	main.flow.resume_after(why)
	_say(why.get_slice("\n", 0))
