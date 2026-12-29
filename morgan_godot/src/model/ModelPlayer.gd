## A language model plays: it is told the state of the battle (Report.gd) and asked for its orders (OrderLines.gd), usually
## once in a round, and again when an order could not be carried out. Before it decides it can ask what would happen
## (Forecast.gd). In a mission it may ask the built-in player a few times what that would do (Adviser.gd); whether it follows
## is its own choice. What the person who watches says to it (Chat.gd) it is told at once, also while the game is paused, and
## what it has learned it keeps for later games (Memory.gd).
extends "res://src/play/WatchedPlayer.gd"

const Adviser := preload("res://src/model/Adviser.gd")
const Answer := preload("res://src/model/Answer.gd")
const Chat := preload("res://src/model/Chat.gd")
const Memory := preload("res://src/model/Memory.gd")
const ModelRules := preload("res://src/model/ModelRules.gd")
const OrderLines := preload("res://src/model/OrderLines.gd")
const Report := preload("res://src/model/Report.gd")
const Scout := preload("res://src/play/Scout.gd")

## So often it is asked in a round for its orders; besides that it may ask so often itself, and the person may say what they want.
const MOST_QUESTIONS := 5
const MOST_ASKED := 3
## After so many defeats in a mission the person who pays for the answers is asked whether to go on.
const DEFEATS := 3


## What is talked about while the game waits for the same thing: a round, or a window between two missions.
class Talk:
	## What the game waits for, and when.
	var about: Array
	var questions := 0
	## So often the model has only asked something, and what it has asked last (Forecast.gd).
	var times_asked := 0
	var asked: Array = []
	## The question that is on its way, until it has been answered.
	var texts: Array = []
	## The orders that are still to be carried out; the steps of the one that is being carried out.
	var lines: Array = []
	var line := ""
	var steps: Array = []
	## What went wrong since the last question, and the orders that were left when the person said something.
	var refused: Array = []
	var put_aside: Array = []
	## The model has nothing more to say.
	var is_over := false
	## The adviser has been asked, and plays the rest itself.
	var is_advised := false
	var is_handed_over := false

	func _init(moment: Array) -> void:
		about = moment


var _eng: DogEngine
## Asks the model: ask(rules, texts), is_busy(), take(), cancel() as in ModelService.gd and ModelInbox.gd.
var _service: Object
var _chat: Chat
var _memory: Memory
## The events the game has shown since a number: AgentBridge.events_since.
var _events_since: Callable
## The id of the campaign that is played.
var _campaign: Callable
var _most_advice: int
var _report: Report
var _orders: OrderLines
var _adviser: Adviser

## One for each thing the game can wait for: a promotion comes in the middle of a round.
var _talks := {}
var _talk: Talk = null
var _tries := 0
## The mission that was played before, and what became of it, until the model has been asked what it has learned.
var _mission := 0
var _outcome := ""
var _say := ""
var _notes := ""
var _seen_event := 0
var _advice := {}
## The rounds in which the adviser has been asked.
var _advised_rounds: Array = []
## Orders that are given again without a question, for so many rounds, as long as nothing has changed.
var _standing: Array = []
var _repeats := 0
var _situation := []
var _trouble := ""
var _wants_restart := false
var _tokens := 0


func _init(engine: DogEngine, service: Object, chat: Chat, memory: Memory, events_since: Callable, campaign: Callable, most_advice: int) -> void:
	_eng = engine
	_service = service
	_chat = chat
	_memory = memory
	_events_since = events_since
	_campaign = campaign
	_most_advice = most_advice
	_report = Report.new(engine)
	_orders = OrderLines.new(engine)
	_adviser = Adviser.new(engine)
	_news()


func is_asking(service: Object) -> bool:
	return _service == service


func begin_mission(tries: int) -> void:
	forget()
	_tries = tries
	if tries > 0:
		_outcome = _question_after("The last attempt at this mission has failed.", _eng.state.campaign_level())
	elif _mission > 0 and _mission != _eng.state.campaign_level():
		_outcome = _question_after("Mission %d is over." % _mission, _mission)
	elif _mission == 0:
		_notes = _memory.notes_for(_campaign.call(), _eng.state.campaign_level(), _eng.state.round_num)
	_mission = _eng.state.campaign_level()
	_say = ""
	_advised_rounds = []
	_wants_restart = false
	_adviser.begin_mission(tries)
	if tries > 0 and tries % DEFEATS == 0:
		_trouble = _pick("Schon %d Versuche in dieser Mission. Weiter?" % tries, "%d attempts in this mission already. Go on?" % tries)


func forget() -> void:
	_service.cancel()
	_talks = {}
	_talk = null
	_repeats = 0


func leave() -> void:
	_service.cancel()


func given_up() -> String:
	return "wish" if _wants_restart else ""


func trouble() -> String:
	return _trouble


func go_on() -> void:
	_trouble = ""


func pastime() -> String:
	return _pick("Der Berater überlegt…", "The adviser is thinking…") if _adviser.is_busy() else _pick("Das Sprachmodell überlegt…", "The language model is thinking…")


func talks() -> bool:
	return true


func is_thinking() -> bool:
	return _service.is_busy()


func note() -> String:
	var out := _pick("Rat %d von %d", "Advice %d of %d") % [_advised_rounds.size(), _most_advice]
	if not _advised_rounds.is_empty():
		out += " (%s %s)" % [_pick("Runde", "round"), ", ".join(_advised_rounds)]
	return out if _tokens == 0 else "%s · %s Tokens" % [out, String.num_uint64(_tokens) if _tokens < 10000 else "%dk" % (_tokens / 1000)]


func purpose(order: Dictionary, figure: int) -> Dictionary:
	return _adviser.player.purpose(order, figure)


# --------------------------------------------------------------- what comes next

func think(milliseconds: float) -> void:
	if _adviser.is_busy():
		_adviser.think(milliseconds)
	elif _talk != null and _talk.is_handed_over:
		_adviser.player.think(milliseconds)


func next(waiting_for: String) -> Dictionary:
	_turn_to(waiting_for)
	if _converse():
		return {}
	if _talk.is_handed_over:
		return _adviser.player.next(waiting_for)
	var order := _next_order()
	if not order.is_empty():
		return order if _say.is_empty() else order.merged({"plan": _say})
	if _service.is_busy() or _adviser.is_busy() or _wants_restart:
		return {}
	if _talk.texts.is_empty() and (_talk.is_over and _talk.refused.is_empty() or _talk.questions >= MOST_QUESTIONS):
		return _last_order(waiting_for)
	_ask()
	return {}


## While the game is paused the person can still talk to it; what it orders waits until the game goes on.
func listen(waiting_for: String) -> void:
	if not waiting_for.is_empty() and _trouble.is_empty():
		_turn_to(waiting_for)
		_converse()


## Hears an answer that has come, or asks what the model says to the person who has spoken. Whether there was something to do.
func _converse() -> bool:
	if _service.is_busy() or _adviser.is_busy():
		return false
	var answer: Dictionary = _service.take()
	if not answer.is_empty():
		_hear(answer)
		return true
	if not _chat.has_news() or _wants_restart:
		return false
	_put_aside()
	_ask()
	return true


func answered(order: Dictionary, answer: Dictionary) -> void:
	if _talk.is_handed_over:
		_adviser.player.answered(order, answer)
	elif not bool(answer["ok"]):
		_refuse(str(answer.get("error", "")))


## What is talked about now. A round begins with the orders of the last one, if the model wants that.
func _turn_to(waiting_for: String) -> void:
	var moment := [waiting_for, _eng.state.level, _eng.state.round_num if waiting_for == "play" else 0, _eng.pending_promotion().get("leader_id", 0)]
	_talk = _talks.get(waiting_for)
	if _talk != null and _talk.about == moment:
		return
	_talk = Talk.new(moment)
	_talks[waiting_for] = _talk
	match waiting_for:
		"recruit":
			_talk.is_over = not _can_buy()
		"equip":
			_talk.is_over = _eng.state.party_bag.is_empty()
		"play":
			_adviser.look_on()
			var now := _situation_now()
			if _repeats > 0 and now == _situation:
				_repeats -= 1
				_talk.lines = _standing.duplicate()
				_talk.is_over = true
			_situation = now


## The person has said something: the model may want something else now.
func _put_aside() -> void:
	_talk.put_aside = ([_talk.line] if not _talk.steps.is_empty() else []) + _talk.lines
	if _talk.is_handed_over:
		_talk.put_aside.append("follow")
	_talk.lines = []
	_talk.steps = []
	_talk.is_handed_over = false
	_talk.is_over = false
	_repeats = 0


## What must not change while orders are repeated: who is in sight, how the own figures are, and what has happened.
func _situation_now() -> Array:
	var foes := []
	var life := 0
	for f: Dictionary in _eng.state.entities.values():
		if Scout.is_there(f) and _eng.state.is_allied_to_player(f):
			life += int(f["le"])
		elif Scout.is_there(f) and not _eng.state.is_fogged(int(f["x"]), int(f["y"])):
			foes.append(int(f["id"]))
	return [foes, life]


func _can_buy() -> bool:
	return _eng.state.recruiters.map(_eng.state.get_entity).any(func(lead: Dictionary) -> bool:
		return lead["unit_ids"].size() < 8 and _report.kinds_for(lead).any(func(type: int) -> bool: return int(_eng.data.get_recruit_unit(type)["gold_cost"]) <= _eng.state.gold))


## Ends a round or leaves a window.
func _last_order(waiting_for: String) -> Dictionary:
	match waiting_for:
		"play":
			return {"action": "end_turn"}
		"promote":
			return _adviser.player.next(waiting_for)
	return {"action": "advance"}


# ------------------------------------------------------------- the orders

func _next_order() -> Dictionary:
	while not _talk.steps.is_empty() or not _talk.lines.is_empty():
		if _talk.steps.is_empty():
			_begin_line(_talk.lines.pop_front())
			continue
		var order: Dictionary = (_talk.steps.pop_front() as Callable).call()
		if order.has("error"):
			_refuse(order["error"])
		elif not order.is_empty():
			return order
	return {}


func _begin_line(line: String) -> void:
	_talk.line = line
	match OrderLines.parts_of(line)[0]:
		"advice":
			_seek_advice()
		"follow":
			if _talk.is_advised:
				_talk.is_handed_over = true
				_talk.lines = []
				_adviser.player.look_on()
			else:
				_refuse("only in a round in which you have asked for advice")
		"restart":
			if _has_lost_a_hero():
				_wants_restart = true
				_talk.lines = []
			else:
				_refuse("only when a hero has died in this mission")
		_:
			var found := _orders.steps_of(line)
			if found.has("error"):
				_refuse(found["error"])
			else:
				_talk.steps = found["steps"]


func _refuse(why: String) -> void:
	_talk.refused.append("%s: %s" % [_talk.line, why])
	_talk.steps = []
	_repeats = 0


func _seek_advice() -> void:
	if _advised_rounds.size() >= _most_advice:
		_refuse("you have no advice left in this mission")
	elif _talk.about[0] != "play":
		_refuse("only in a battle")
	else:
		_advised_rounds.append(_eng.state.round_num)
		_talk.is_advised = true
		# What was ordered after it was ordered without knowing it.
		_talk.lines = []
		_talk.is_over = false
		_adviser.ask()


## Whether one of the heroes who came to the battle has died in it.
func _has_lost_a_hero() -> bool:
	return _eng.state.recruiters.any(func(id: int) -> bool: return int(_eng.state.get_entity(id).get("le", 0)) <= 0)


# ----------------------------------------------------------- question and answer

## A question that has not been answered is asked again as it was.
func _ask() -> void:
	if _talk.texts.is_empty():
		_talk.texts = _question()
	_service.ask(ModelRules.text(), _talk.texts)


## What lasts comes first: the mission, then what the model remembers, then everything else in one text.
func _question() -> Array:
	var what: String = _talk.about[0]
	var texts: Array = ["YOUR NOTES\n" + (_notes if not _notes.is_empty() else "none yet")]
	var news := _report.events(_news())
	if not news.is_empty():
		texts.append(news)
	match what:
		"recruit":
			texts.append(_report.market())
		"equip":
			texts.append(_report.equipment())
		"promote":
			texts.append(_report.promotion())
		_:
			texts.append(_report.position())
	if not _talk.refused.is_empty():
		texts.append("NOT CARRIED OUT\n" + "\n".join(_talk.refused))
		_talk.refused = []
	if not _talk.asked.is_empty():
		texts.append(_report.answers(_talk.asked))
		_talk.asked = []
	var advice := _adviser.take()
	if not advice.is_empty():
		texts.append(_report.advice(advice))
	var said := _chat.tell()
	if not said.is_empty():
		texts.append(said)
	else:
		_talk.questions += 1
	if not _talk.put_aside.is_empty():
		texts.append("PUT ASIDE BECAUSE OF THAT, give these orders again if they still hold:\n" + "\n".join(_talk.put_aside))
		_talk.put_aside = []
	texts.append(_request(what))
	return [_report.mission() if what == "play" else _report.task(), _report.lessons(_memory, _campaign.call()), "\n\n".join(texts)]


## The events since the last question.
func _news() -> Array:
	var news: Array = _events_since.call(_seen_event)
	if not news.is_empty():
		_seen_event = int(news[-1]["seq"])
	return news


func _request(what: String) -> String:
	var out := "Attempt %d at this mission. " % (_tries + 1)
	if not _outcome.is_empty():
		out += _outcome
		_outcome = ""
	if what == "play":
		out += "After this one you are asked at most %d times more in this round. Advice left: %d. " % [MOST_QUESTIONS - _talk.questions, _most_advice - _advised_rounds.size()]
	if what == "play" and _has_lost_a_hero():
		out += "A hero has died: with \"restart\" the mission begins again. "
	return out + "Your answer:"


static func _question_after(what: String, mission: int) -> String:
	return "%s Is there something you will want to know another time? Then \"remember\" it now, with \"mission\": %d if it holds for that mission only. " % [what, mission]


func _hear(answer: Dictionary) -> void:
	_tokens += int(answer.get("read", 0)) + int(answer.get("written", 0))
	if answer.has("error"):
		_trouble = answer["error"]
		return
	_talk.texts = []
	var said := Answer.read(answer["text"])
	if said.has("error"):
		_talk.line = "answer"
		_refuse(said["error"])
		return
	_say = said["say"]
	if not str(said["reply"]).is_empty():
		_chat.reply(said["reply"])
	if not _say.is_empty():
		_chat.plan(_say, _when())
	_keep(said)
	_talk.lines = said["orders"]
	_talk.is_over = said["end"] and said["ask"].is_empty()
	_talk.asked = said["ask"]
	if not _talk.asked.is_empty() and _talk.lines.is_empty() and _talk.times_asked < MOST_ASKED:
		_talk.times_asked += 1
		_talk.questions -= 1
	_repeats = said["repeat"]
	_standing = _talk.lines.duplicate()


## What the model wants to know again: in this battle, or for good.
func _keep(said: Dictionary) -> void:
	var mission := _eng.state.campaign_level()
	if not str(said["notes"]).is_empty():
		_notes = said["notes"]
		_memory.keep_notes(_notes, _campaign.call(), mission, _eng.state.round_num)
	for number: int in said["forget"]:
		if not _memory.forget(number):
			_talk.refused.append("forget %d: there is no such number" % number)
	for lesson: Dictionary in said["remember"]:
		var why := _memory.learn(lesson["text"], _campaign.call(), lesson["mission"])
		if not why.is_empty():
			_talk.refused.append("remember \"%s\": %s" % [str(lesson["text"]).left(40), why])


func _when() -> String:
	var mission := _eng.state.campaign_level()
	return _pick("Mission %d, Runde %d", "Mission %d, round %d") % [mission, _eng.state.round_num] if _talk.about[0] == "play" else "Mission %d" % mission


static func _pick(german: String, english: String) -> String:
	return english if Loc.is_english() else german
