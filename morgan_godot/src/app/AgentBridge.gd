## Game actions for the HTTP agent API (AgentAPI.app). Every action takes
## the same path as the player's input: the same flow and input-lock checks,
## battle screens, turn replay, rewards, dialogue and win/loss handling, and
## the same limits: the player commands only the figures of faction 0 and
## sees no figure under the fog.
## "waiting_for" names the input the game waits for; "advance" steps whatever
## is on screen and leaves a recruit or equipment window, "run" advances frame
## by frame until the game waits for input (at once when it already does).
extends "res://src/app/AppPart.gd"

const DogData := preload("res://src/dog/DogData.gd")
const SaveGames := preload("res://src/app/SaveGames.gd")
const WatchMode := preload("res://src/app/WatchMode.gd")

const PLAY_ACTIONS := ["move", "attack", "cast", "rest", "rest_all", "suspend", "set_tactic", "end_turn"]
## Events the journal leaves out: they change nothing a player plans with.
const QUIET_EVENTS := ["music", "sound", "view", "blink", "leave"]
const JOURNAL_SIZE := 500
## A run stops after this many steps even if the game still has something to show.
const RUN_STEPS := 3000

## Events as the player was shown them: [{seq, round, type, ...}], the newest last.
var journal: Array = []
var last_seq := 0
## last_seq when the last action began: a run reports the events from there on.
var _action_seq := 0
## The mission end already in the journal.
var _result_key := ""


## The input the game waits for: "play" (the player's round), "recruit", "equip", "promote", "title", or
## "" while something on screen has to be advanced first.
func waiting_for() -> String:
	if overlays.is_open() and overlays.mode == "promotion":
		return "promote"
	if session.flow_state == Session.FLOW_TITLE and not book.is_open():
		return "title"
	if session.flow_state == Session.FLOW_RECRUIT and story.is_open() and story.mode == "recruit":
		return "recruit"
	if session.flow_state == Session.FLOW_EQUIP and overlays.is_open() and overlays.mode == "equip":
		return "equip"
	if session.flow_state == Session.FLOW_PLAY and not main.is_input_locked() and not story.is_open() \
			and not eng.levels.ended():
		return "play"
	return ""


func status() -> Dictionary:
	return {
		"waiting_for": waiting_for(),
		"flow": session.flow_state,
		"locked": main.is_input_locked(),
		"battle": battle.visible,
		"overlay": overlays.mode if overlays.is_open() else "",
		"window": overlays.info() if overlays.is_open() else {},
		"spell_window": spell_window.info() if spell_window.is_open() else {},
		"story": story.info(),
		"book": book.info(),
		"replaying": main.replay.is_busy(),
		"promotion": eng.pending_promotion(),
		"party_bag": eng.state.party_bag.duplicate(),
		"message": session.message,
		"campaign": session.campaign.id,
		"last_event_seq": last_seq,
	}


## Runs one action. Wrong or missing parameters are refused with the reason; nothing falls back to 0.
func act(cmd: Dictionary) -> Dictionary:
	var a := str(cmd.get("action", cmd.get("cmd", "")))
	_action_seq = last_seq
	var err := refusal(cmd)
	if not err.is_empty():
		return _err(err)
	var r: Dictionary
	match a:
		"move":
			r = main.play_input.move(_i(cmd, "unit_id"), _i(cmd, "x"), _i(cmd, "y"))
		"attack":
			r = main.play_input.attack(_i(cmd, "attacker_id"), _i(cmd, "defender_id"))
		"cast":
			r = main.play_input.cast(_i(cmd, "caster_id"), _i(cmd, "spell_id"), _i(cmd, "st"), _i(cmd, "x", -1), _i(cmd, "y", -1))
		"rest":
			r = main.play_input.rest_leader(_leader_param(cmd))
		"rest_all":
			r = main.play_input.rest_all(_i(cmd, "leader_id"))
		"suspend":
			r = main.play_input.suspend(_i(cmd, "unit_id"))
		"set_tactic":
			r = main.play_input.set_tactic(_i(cmd, "leader_id"), _i(cmd, "tactic"))
		"end_turn":
			r = main.replay.end_turn()
		"equip":
			r = main.flow.equip_swap(_i(cmd, "leader_id"), _i(cmd, "slot"), _i(cmd, "bag_index", 0))
		"recruit":
			r = main.flow.do_recruit(_i(cmd, "leader_id"), _i(cmd, "unit_type_id"), _i(cmd, "count"))
		"promote":
			r = main.play_input.promote(_i(cmd, "leader_id"), _i(cmd, "branch"))
		"advance", "advance_dialogue":
			r = advance()
		"new_campaign":
			if cmd.has("campaign"):
				var campaign: RefCounted = session.campaigns.find(str(cmd["campaign"]))
				if campaign == null:
					return _err("Unknown campaign: %s; GET /api/state lists them under \"campaigns\"" % str(cmd["campaign"]))
				main.flow.use_campaign(campaign)
			r = main.flow.new_campaign()
		"start_level":
			if not session.campaign.has_level(_i(cmd, "level")):
				return _err("The campaign \"%s\" has no mission %d" % [session.campaign.id, _i(cmd, "level")])
			if cmd.has("seed"):
				session.game_seed = _i(cmd, "seed")
			r = main.flow.start_mission(_i(cmd, "level"), bool(cmd.get("carry_heroes", false)))
		"save":
			if cmd.has("slot"):
				r = main.saveload.save_slot(_i(cmd, "slot"))
			else:
				r = {"ok": true, "save": SaveGames.build(eng, session.campaign, "API")}
		"load":
			r = _load(cmd)
		"title":
			main.flow.show_title()
			r = {"ok": true}
		"watch":
			r = _watch(cmd)
		_:
			return _err("Unknown action: %s; GET /api/schema lists the actions" % a)
	_watch_result()
	var out := r.duplicate()
	out["events"] = events_since(_action_seq)
	out["app"] = status()
	return out


## Why an action cannot be carried out now, as far as that can be told before; "" when nothing speaks against it.
func refusal(cmd: Dictionary) -> String:
	var a := str(cmd.get("action", cmd.get("cmd", "")))
	var err := _check_params(a, cmd)
	if not err.is_empty() or not a in PLAY_ACTIONS:
		return err
	if session.flow_state != Session.FLOW_PLAY:
		return "not in play (flow=%s); use advance or run" % session.flow_state
	if main.is_input_locked():
		return "input locked (battle, dialogue, overlay or replay on screen); use advance or run"
	return _check_figures(a, cmd)


## The watch mode for a person in front of the screen: the program goes on playing, but slowly and to be seen.
func _watch(cmd: Dictionary) -> Dictionary:
	if cmd.has("speed"):
		main.watch.set_speed(float(cmd["speed"]))
	if not bool(cmd.get("on", true)):
		main.watch.stop()
	elif main.watch.program() == null:
		main.watch.start_program()
	return {"ok": true, "watch": main.watch.info()}


func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg, "app": status()}


# ------------------------------------------------------------- parameters

## Whole-number parameters of each action: [name, required, lowest, highest]; null = no limit.
const PARAMS := {
	"move": [["unit_id", true], ["x", true], ["y", true]],
	"attack": [["attacker_id", true], ["defender_id", true]],
	"cast": [["caster_id", true], ["spell_id", true, 0, DogData.MAX_SPELLS - 1], ["st", true, 1, 3], ["x", false], ["y", false]],
	"rest": [["unit_id", false], ["leader_id", false]],
	"rest_all": [["leader_id", true]],
	"suspend": [["unit_id", true]],
	"set_tactic": [["leader_id", true], ["tactic", true, 0, 2]],
	"equip": [["leader_id", true], ["slot", true, 0, 2], ["bag_index", false, 0, null]],
	"recruit": [["leader_id", true], ["unit_type_id", true, 0, null], ["count", true, -8, 8]],
	"promote": [["leader_id", true], ["branch", true, 0, 1]],
	"start_level": [["level", true, 1, null], ["seed", false]],
	"save": [["slot", false, 0, 19]],
	"load": [["slot", false, 0, 19]],
}


static func _check_params(action: String, cmd: Dictionary) -> String:
	for p in PARAMS.get(action, []):
		var key: String = p[0]
		if not cmd.has(key):
			if bool(p[1]):
				return "%s needs \"%s\" (a whole number)" % [action, key]
			continue
		var v: Variant = cmd[key]
		if not (v is int or (v is float and float(v) == floorf(v))):
			return "\"%s\" must be a whole number, not %s" % [key, JSON.stringify(v)]
		if p.size() > 2 and ((p[2] != null and int(v) < int(p[2])) or (p[3] != null and int(v) > int(p[3]))):
			return "\"%s\" must be %s..%s, not %d" % [key, str(p[2]) if p[2] != null else "", str(p[3]) if p[3] != null else "", int(v)]
	if action == "rest" and not cmd.has("unit_id") and not cmd.has("leader_id"):
		return "rest needs \"unit_id\" (the leader)"
	if action == "recruit" and int(cmd["count"]) == 0:
		return "\"count\" must not be 0: positive buys, negative sells"
	if action == "cast" and cmd.has("x") != cmd.has("y"):
		return "cast needs both \"x\" and \"y\", or neither for a spell on the caster"
	if action == "watch" and not cmd.get("on", true) is bool:
		return "\"on\" must be true or false"
	if action == "watch" and cmd.has("speed") and not (cmd["speed"] in WatchMode.SPEEDS):
		return "\"speed\" must be one of %s" % str(WatchMode.SPEEDS)
	if action == "start_level" and cmd.has("carry_heroes") and not cmd["carry_heroes"] is bool:
		return "\"carry_heroes\" must be true or false"
	return ""


static func _i(cmd: Dictionary, key: String, fallback: int = 0) -> int:
	return int(cmd[key]) if cmd.has(key) else fallback


static func _leader_param(cmd: Dictionary) -> int:
	return _i(cmd, "unit_id") if cmd.has("unit_id") else _i(cmd, "leader_id")


## The figure that acts must be the player's (faction 0) and in sight, an attack's target an enemy in sight
## and next to it: what the map lets the player click.
func _check_figures(action: String, cmd: Dictionary) -> String:
	var actor_key := ""
	match action:
		"move", "suspend":
			actor_key = "unit_id"
		"attack":
			actor_key = "attacker_id"
		"cast":
			actor_key = "caster_id"
		"rest":
			return own_figure_error(_leader_param(cmd), "unit_id", true)
		"rest_all", "set_tactic":
			return own_figure_error(_i(cmd, "leader_id"), "leader_id", true)
	if actor_key.is_empty():
		return ""
	var err := own_figure_error(_i(cmd, actor_key), actor_key, action == "cast")
	if not err.is_empty():
		return err
	if action == "cast" and not cmd.has("x") \
			and int(eng.data.get_spell(_i(cmd, "spell_id")).get("target_mode", 1)) != eng.rules.TARGET_SELF:
		return "This spell needs a target: \"x\" and \"y\" (GET /api/legal_actions lists its cells)"
	if action != "attack":
		return ""
	var att_id := _i(cmd, "attacker_id")
	var def_id := _i(cmd, "defender_id")
	var st := eng.state
	var target := st.get_entity(def_id)
	if target.is_empty() or int(target.get("le", 0)) <= 0 or int(target.get("x", -1)) < 0 \
			or st.is_fogged(int(target["x"]), int(target["y"])):
		return "There is no figure %d on the map" % def_id
	if not st.is_hostile(st.get_entity(att_id), target):
		return "Figure %d is not an enemy of figure %d" % [def_id, att_id]
	if not eng.attackable_targets(att_id).has(def_id):
		return "Figure %d cannot reach figure %d: an attack needs one of the four cells straight next to the target" % [att_id, def_id] \
			+ " (GET /api/legal_actions lists the targets)"
	return ""


## "" when the figure is one the player commands; `leader`: it must be a leader.
func own_figure_error(eid: int, key: String, leader: bool) -> String:
	var st := eng.state
	var e := st.get_entity(eid)
	if e.is_empty() or int(e.get("le", 0)) <= 0 or int(e.get("x", -1)) < 0 or st.is_fogged(int(e["x"]), int(e["y"])):
		return "\"%s\": there is no figure %d on the map" % [key, eid]
	if int(st.get_owner_leader(e).get("faction", 2)) != 0:
		return "\"%s\": figure %d is not the player's; the player commands the figures with \"side\": \"own\"" % [key, eid]
	if leader and str(e["kind"]) != "lead":
		return "\"%s\": figure %d is not a leader" % [key, eid]
	return ""


# --------------------------------------------------------------- loading

func _load(cmd: Dictionary) -> Dictionary:
	if cmd.has("slot"):
		return main.saveload.load_slot(_i(cmd, "slot"))
	var data: Variant = cmd.get("save", null)
	if data == null and cmd.get("state", null) is Dictionary:
		var st: Dictionary = (cmd["state"] as Dictionary).duplicate(true)
		if cmd.get("party_bag", null) is Array and not st.has("party_bag"):
			st["party_bag"] = cmd["party_bag"]
		data = {"format": SaveGames.FORMAT, "state": st}
	if data == null:
		return {"ok": false, "error": "load needs \"slot\", \"save\" (a saved game) or \"state\""}
	var err := SaveGames.validate(data)
	if not err.is_empty():
		return {"ok": false, "error": err}
	return main.saveload.apply(data)


# --------------------------------------------------------------- stepping

## Steps whatever is on screen, or leaves the recruit or equipment window; returns what the game waits for now.
func advance() -> Dictionary:
	var did := ""
	if battle.visible:
		battle.skip()
		did = "battle"
	elif overlays.is_open():
		if overlays.mode == "promotion":
			return {"ok": true, "idle": true, "did": "", "waiting_for": "promote"}
		if overlays.mode == "dialogue":
			overlays.advance_dialogue()
			did = "dialogue"
		else:
			did = "overlay:" + overlays.mode
			overlays.close()
	elif book.is_open():
		book.forward()
		did = "book"
	elif spell_window.is_open():
		spell_window.close()
		did = "spell_window"
	elif action_menu.is_open():
		var banner := action_menu.is_banner()
		action_menu.close()
		if banner:
			action_menu.banner_dismissed.emit()
		did = "menu"
	elif story.is_open():
		main.flow.advance_story()
		did = "story:" + session.flow_state
	elif main.replay.is_busy():
		main.replay.fast_forward()
		did = "replay"
	_watch_result()
	var waiting := waiting_for()
	return {"ok": true, "idle": not waiting.is_empty(), "did": did, "waiting_for": waiting}


## A run: {steps, since}; run_step() takes one step per frame until it returns the answer. It reports the
## events from the beginning of the last action on, so those its first steps showed are not lost.
func run_begin() -> Dictionary:
	return {"steps": 0, "since": _action_seq}


## One frame of a run: {} while it goes on, else the answer.
func run_step(job: Dictionary, with_state: Callable) -> Dictionary:
	_watch_result()
	var waiting := waiting_for()
	if not waiting.is_empty() or int(job["steps"]) >= RUN_STEPS:
		var out := {"ok": waiting != "", "steps": job["steps"], "waiting_for": waiting,
			"events": events_since(int(job["since"])), "app": status()}
		if waiting.is_empty():
			out["error"] = "The game did not come to rest after %d steps" % RUN_STEPS
		if with_state.is_valid():
			out["state"] = with_state.call()
		return out
	# In the watch mode the screen goes on by itself, at the pace of whoever reads it.
	if main.watch.is_on():
		return {}
	advance()
	job["steps"] = int(job["steps"]) + 1
	return {}


# ---------------------------------------------------------------- journal

## Takes an event the replay shows into the journal, short, and only what the fog lets the player see.
func note_event(ev: Dictionary) -> void:
	var type := str(ev.get("type", ""))
	if type in QUIET_EVENTS:
		return
	var st := eng.state
	var e := {"type": type, "round": st.round_num}
	match type:
		"move":
			var from: Array = ev.get("from", [-1, -1])
			var to: Array = ev.get("to", [-1, -1])
			if st.is_fogged(int(from[0]), int(from[1])) and st.is_fogged(int(to[0]), int(to[1])):
				return
			e.merge({"id": int(ev.get("eid", -1)), "name": str(ev.get("name", "")), "side": side_of(int(ev.get("faction", 2))),
				"from": [int(from[0]), int(from[1])], "to": [int(to[0]), int(to[1])]})
		"attack":
			if st.is_fogged(int(ev.get("x", -1)), int(ev.get("y", -1))):
				return
			e.merge({"attacker_id": int(ev["att_id"]), "attacker": str(ev.get("att_name", "")),
				"defender_id": int(ev["def_id"]), "defender": str(ev.get("def_name", "")),
				"attacker_le": _ints(ev.get("att_le", [])), "defender_le": _ints(ev.get("def_le", [])),
				"x": int(ev.get("x", -1)), "y": int(ev.get("y", -1))})
		"spawn":
			var ent: Dictionary = ev.get("entity", {})
			if st.is_fogged(int(ent.get("x", -1)), int(ent.get("y", -1))):
				return
			e.merge({"id": int(ev.get("eid", -1)), "name": str(ent.get("name", "")), "kind": str(ent.get("kind", "")),
				"side": side_of(int(st.get_owner_leader(ent).get("faction", 2))), "x": int(ent.get("x", -1)), "y": int(ent.get("y", -1))})
		"death":
			var fig: Dictionary = ev.get("figure", {})
			e.merge({"id": int(ev.get("eid", -1)), "name": str(ev.get("name", fig.get("name", "")))})
		"stseq":
			e["type"] = "dialogue"
			e["key"] = str(ev.get("key", ""))
		"reward", "chest":
			var item_id := int(ev.get("item_id", 0))
			e.merge({"gold": int(ev.get("gold", 0)), "xp": int(ev.get("xp", 0)), "item_id": item_id,
				"item": str(eng.data.get_item(item_id).get("name", "")) if item_id > 0 else ""})
			if ev.has("name"):
				e["finder"] = str(ev["name"])
			if ev.has("by"):
				e["by"] = int(ev["by"])
		"player_done":
			e["type"] = "computer_turn"
		_:
			for k in ev:
				var v: Variant = ev[k]
				if k != "type" and (v is int or v is float or v is String or v is bool):
					e[k] = int(v) if v is float else v
	_add_entry(e)


## A won or lost mission goes into the journal once, with its reason: the game moves on to the next
## screen by itself.
func _watch_result() -> void:
	var st := eng.state
	if not (st.level_won or st.game_over or st.campaign_won):
		return
	var key := "%s/%d/%d/%s" % [session.campaign.id, st.level, st.round_num, str(st.level_won)]
	if key == _result_key:
		return
	_result_key = key
	var won := st.level_won or st.campaign_won
	_add_entry({"type": "campaign_won" if st.campaign_won else ("mission_won" if won else "mission_lost"),
		"round": st.round_num, "level": st.level, "reason": st.win_reason if won else st.lose_reason})


func _add_entry(e: Dictionary) -> void:
	last_seq += 1
	e["seq"] = last_seq
	journal.append(e)
	if journal.size() > JOURNAL_SIZE:
		journal.pop_front()


func events_since(seq: int) -> Array:
	return journal.filter(func(e: Dictionary) -> bool: return int(e["seq"]) > seq)


## "own" (faction 0, the player commands it), "ally" (faction 1, the computer moves it on the player's side) or "enemy".
static func side_of(faction: int) -> String:
	return "own" if faction == 0 else ("ally" if faction == 1 else "enemy")


static func _ints(a: Variant) -> Array:
	return (a as Array).map(func(v: Variant) -> int: return int(v)) if a is Array else []
