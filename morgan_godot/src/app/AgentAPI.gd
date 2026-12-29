## Local HTTP JSON API for automated play and inspection (127.0.0.1:<port>).
## Endpoints: GET /api/schema, GET /api/state, GET /api/map, GET /api/events,
## GET /api/legal_actions, POST /api/act, POST /api/play, GET /api/screenshot.png.
##
## Only requests whose Host header names this server (127.0.0.1:<port> or
## localhost:<port>) are answered, POST bodies must be application/json,
## no CORS headers are sent and OPTIONS is refused, so web pages in a browser
## on the same machine cannot drive the game. Requests are size-limited and
## connections time out. Reads (state, map, legal actions) come from
## Observer.gd; every action goes through `app` (the game's AgentBridge), so it takes
## the same path as the player's input.
extends Node

const AgentBridge := preload("res://src/app/AgentBridge.gd")

## A request has come in; the game goes on even without the focus.
signal called

const HOST := "127.0.0.1"
const NO_GAME := {"ok": false, "error": "No game attached"}
const MAX_HEADER_BYTES := 8192
const MAX_BODY_BYTES := 1 << 20
const TIMEOUT_MS := 5000
const MAX_PEERS := 8
const RUN_TIMEOUT_MS := 120000
## In the watch mode a person reads along (WatchMode.gd).
const WATCH_TIMEOUT_MS := 900000

## Actions that show nothing: in the watch mode, too, they are answered at once.
const UNSEEN_ACTIONS := ["watch", "save", "describe_api", "schema", "observe", "state", "legal_actions"]

@export var port: int = 7778

## The game's action path; the engine is read through app.eng.
var app: AgentBridge = null
## Whether a program plays or watches: it has sent a request before.
var in_use := false
var _server := TCPServer.new()
var _peers: Array = []


func setup(p_app: AgentBridge, p_port: int = 7778) -> void:
	app = p_app
	port = p_port
	if _server.is_listening():
		_server.stop()
	var err := _server.listen(port, HOST)
	if err != OK:
		push_warning("AgentAPI: cannot listen on %s:%d (%s)" % [HOST, port, error_string(err)])
	else:
		print("AgentAPI listening on http://%s:%d/api/schema" % [HOST, port])


func is_listening() -> bool:
	return _server.is_listening()


func _exit_tree() -> void:
	for item_v in _peers:
		(item_v["peer"] as StreamPeerTCP).disconnect_from_host()
	_peers.clear()
	_server.stop()


func _process(_dt: float) -> void:
	if not _server.is_listening():
		return
	var now := Time.get_ticks_msec()
	while _server.is_connection_available():
		var np: StreamPeerTCP = _server.take_connection()
		if np == null:
			continue
		if _peers.size() >= MAX_PEERS:
			np.disconnect_from_host()
			continue
		_peers.append({"peer": np, "buf": PackedByteArray(), "t0": now})
	var keep: Array = []
	for item_v in _peers:
		var item: Dictionary = item_v
		var p: StreamPeerTCP = item["peer"]
		p.poll()
		if p.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			continue
		if item.has("job"):
			# A run goes on frame by frame and answers when the game waits for input again.
			var done: Dictionary = (item["job"] as Callable).call()
			var limit := WATCH_TIMEOUT_MS if app.main.watch.is_on() else RUN_TIMEOUT_MS
			if done.is_empty() and now - int(item["t0"]) <= limit:
				keep.append(item)
				continue
			if done.is_empty():
				done = _response(504, {"ok": false, "error": "The run took longer than %d s" % (limit / 1000)})
			_write(p, done)
			p.disconnect_from_host()
			continue
		if now - int(item["t0"]) > TIMEOUT_MS:
			_write(p, _response(408, {"ok": false, "error": "request timeout"}))
			p.disconnect_from_host()
			continue
		var avail := p.get_available_bytes()
		if avail > 0:
			var got: Array = p.get_partial_data(mini(avail, MAX_HEADER_BYTES + MAX_BODY_BYTES))
			if int(got[0]) == OK:
				var buf: PackedByteArray = item["buf"]
				buf.append_array(got[1])
				item["buf"] = buf
		var req := parse_request(item["buf"])
		if bool(req.get("incomplete", false)):
			keep.append(item)
			continue
		var resp: Dictionary
		if req.has("error_code"):
			resp = _response(int(req["error_code"]), {"ok": false, "error": str(req["error"])})
		else:
			in_use = true
			called.emit()
			resp = handle_request(str(req["method"]), str(req["target"]), req["headers"], str(req["body"]))
		if resp.has("job"):
			item["job"] = resp["job"]
			item["t0"] = now
			keep.append(item)
			continue
		_write(p, resp)
		p.disconnect_from_host()
	_peers = keep


## Splits raw request bytes into method, target, lower-case headers and body.
## {"incomplete": true} while more bytes are needed; {"error_code", "error"}
## for requests that are too large or malformed.
static func parse_request(raw: PackedByteArray) -> Dictionary:
	var hdr_end := -1
	for i in range(maxi(0, raw.size() - 3)):
		if raw[i] == 13 and raw[i + 1] == 10 and raw[i + 2] == 13 and raw[i + 3] == 10:
			hdr_end = i
			break
	if hdr_end < 0:
		if raw.size() > MAX_HEADER_BYTES:
			return {"error_code": 431, "error": "request header too large"}
		return {"incomplete": true}
	if hdr_end > MAX_HEADER_BYTES:
		return {"error_code": 431, "error": "request header too large"}
	var lines := raw.slice(0, hdr_end).get_string_from_utf8().split("\r\n")
	var first := lines[0].split(" ")
	if first.size() < 2:
		return {"error_code": 400, "error": "bad request line"}
	var headers := {}
	for i in range(1, lines.size()):
		var c := lines[i].find(":")
		if c > 0:
			headers[lines[i].substr(0, c).strip_edges().to_lower()] = lines[i].substr(c + 1).strip_edges()
	if headers.has("transfer-encoding"):
		return {"error_code": 411, "error": "send a Content-Length body"}
	var clen := 0
	if headers.has("content-length"):
		var cl := str(headers["content-length"])
		if not cl.is_valid_int() or cl.to_int() < 0:
			return {"error_code": 400, "error": "bad Content-Length"}
		clen = cl.to_int()
	if clen > MAX_BODY_BYTES:
		return {"error_code": 413, "error": "request body too large (max %d bytes)" % MAX_BODY_BYTES}
	var body_start := hdr_end + 4
	if raw.size() - body_start < clen:
		return {"incomplete": true}
	return {
		"method": first[0],
		"target": first[1],
		"headers": headers,
		"body": raw.slice(body_start, body_start + clen).get_string_from_utf8(),
	}


## True when the Host header names this server.
func host_allowed(headers: Dictionary) -> bool:
	var h := str(headers.get("host", "")).to_lower()
	return h == "%s:%d" % [HOST, port] or h == "localhost:%d" % port


## Answers a request that has not come over the net (AgentPage.gd, AgentObject.gd).
func handle_local(method: String, target: String, body: String, type := "application/json") -> Dictionary:
	in_use = true
	called.emit()
	return handle_request(method, target, {"host": "%s:%d" % [HOST, port], "content-type": type}, body)


## Answers one parsed request: {"code", "type", "body": PackedByteArray, "headers"}, or {"job": Callable} for what
## takes a while: _process calls it once per frame until it returns the answer.
func handle_request(method: String, target: String, headers: Dictionary, body: String) -> Dictionary:
	if not host_allowed(headers):
		return _response(403, {"ok": false, "error": "Host must be %s:%d or localhost:%d" % [HOST, port, port]})
	if method == "OPTIONS":
		return _response(405, {"ok": false, "error": "OPTIONS not supported"}, {"Allow": "GET, POST"})
	var path := target
	var query := {}
	if "?" in target:
		var sp := target.split("?", true, 1)
		path = sp[0]
		for kv in sp[1].split("&"):
			var pair := kv.split("=", true, 1)
			query[pair[0].uri_decode()] = pair[1].uri_decode() if pair.size() > 1 else ""
	if method == "POST" or method == "PUT":
		var ctype := str(headers.get("content-type", "")).to_lower()
		if not ctype.begins_with("application/json"):
			return _response(415, {"ok": false, "error": "Content-Type must be application/json"})
	match [method, path]:
		["GET", "/api/schema"]:
			return _response(200, get_schema())
		["GET", "/api/state"]:
			return _response(200, observe(_flag(query, "ascii")))
		["GET", "/api/map"]:
			return _response(200, map_info())
		["GET", "/api/events"]:
			var since := str(query.get("since", "0"))
			if not since.is_valid_int():
				return _response(400, {"ok": false, "error": "\"since\" must be a whole number (the \"seq\" of the last event seen)"})
			return _response(200, events(since.to_int()))
		["GET", "/api/legal_actions"]:
			var uid := str(query.get("unit_id", ""))
			if not uid.is_valid_int():
				return _response(400, {"ok": false, "error": "legal_actions needs ?unit_id=N, the id of one of the player's figures"})
			return _response(200, legal_actions(uid.to_int()))
		["POST", "/api/act"]:
			var parsed: Variant = _object_in(body)
			if parsed == null:
				return _response(400, {"ok": false, "error": "The body must be a JSON object: {\"action\": NAME, ...}"})
			if app != null and str(parsed.get("action", "")) == "run":
				return _later(_run(parsed))
			if app != null and str(parsed.get("action", "")) == "advise":
				return _later(app.main.agent_advice.begin())
			if app != null and app.main.watch.program() != null and not str(parsed.get("action", "")) in UNSEEN_ACTIONS:
				return _later(_show(parsed))
			return _response(200, dispatch_action(parsed))
		["POST", "/api/play"]:
			var answer: Variant = _object_in(body)
			if answer == null:
				return _response(400, {"ok": false, "error": "The body must be a JSON object, {} to begin: {\"orders\": [TEXT, ...], ...}"})
			return _later(app.main.agent_play.begin(answer)) if app != null else _response(200, NO_GAME)
		["GET", "/api/screenshot.png"]:
			var vp: Viewport = get_viewport() if is_inside_tree() else null
			if vp != null and vp.get_texture() != null and DisplayServer.get_name() != "headless":
				var img := vp.get_texture().get_image()
				if img != null:
					return {"code": 200, "type": "image/png", "body": img.save_png_to_buffer(), "headers": {}}
			return _response(503, {"ok": false, "error": "No picture: the game runs without a window (--headless); GET /api/state?ascii=1 and GET /api/map show the map"})
	if path in ["/api/schema", "/api/state", "/api/map", "/api/events", "/api/legal_actions", "/api/act", "/api/play", "/api/screenshot.png"]:
		return _response(405, {"ok": false, "error": "Method not allowed: " + method + " " + path})
	return _response(404, {"ok": false, "error": "Unknown route: %s %s; GET /api/schema lists the routes" % [method, path]})


## `job` gives {} in every frame until it gives the answer.
func _later(job: Callable) -> Dictionary:
	return {"job": func() -> Dictionary:
		var done: Dictionary = job.call()
		return {} if done.is_empty() else _response(200, done)}


## The game goes on until it waits for input; the answer, or {} until then.
func _run(cmd: Dictionary) -> Callable:
	return app.run_step.bind(app.run_begin(), Callable() if cmd.get("state") is bool and not cmd.get("state") else observe)


## In the watch mode an action is answered when it has been seen and the game waits again: with its own answer and that
## of a run.
func _show(cmd: Dictionary) -> Callable:
	var refusal := app.refusal(cmd)
	if not refusal.is_empty():
		var answer := {"ok": false, "error": refusal, "app": app.status()}
		return func() -> Dictionary: return answer
	var ticket: Dictionary = app.main.watch.program().ask(cmd)
	var runs: Array = []
	return func() -> Dictionary:
		if not ticket.has("answer"):
			return {} if app.main.watch.program() != null else {"ok": false, "error": "The player has ended the watch mode", "app": app.status()}
		var own: Dictionary = ticket["answer"]
		if not bool(own["ok"]):
			return own
		if runs.is_empty():
			runs.append(app.run_begin())
		var done: Dictionary = app.run_step(runs[0], observe if cmd.get("state") is bool and cmd.get("state") else Callable())
		return {} if done.is_empty() else own.merged(done, true)


## The JSON object of a body, null when it is none.
static func _object_in(body: String) -> Variant:
	var json := JSON.new()
	return json.data if json.parse(body) == OK and json.data is Dictionary else null


static func _flag(query: Dictionary, key: String) -> bool:
	return str(query.get(key, "0")) in ["1", "true"]


func _response(code: int, obj: Dictionary, extra_headers: Dictionary = {}) -> Dictionary:
	return {"code": code, "type": "application/json; charset=utf-8", "body": JSON.stringify(obj).to_utf8_buffer(), "headers": extra_headers}


func _write(p: StreamPeerTCP, resp: Dictionary) -> void:
	p.put_data(serialize_response(resp))


## Status line, headers and body of a response as sent on the wire.
static func serialize_response(resp: Dictionary) -> PackedByteArray:
	var payload: PackedByteArray = resp["body"]
	var code := int(resp["code"])
	var hdr := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n" % [
		code, _reason(code), str(resp["type"]), payload.size()]
	var extra: Dictionary = resp.get("headers", {})
	for k in extra:
		hdr += "%s: %s\r\n" % [k, extra[k]]
	var out := (hdr + "\r\n").to_utf8_buffer()
	out.append_array(payload)
	return out


static func _reason(code: int) -> String:
	match code:
		200: return "OK"
		400: return "Bad Request"
		403: return "Forbidden"
		404: return "Not Found"
		405: return "Method Not Allowed"
		408: return "Request Timeout"
		411: return "Length Required"
		413: return "Payload Too Large"
		415: return "Unsupported Media Type"
		431: return "Request Header Fields Too Large"
		503: return "Service Unavailable"
	return "Error"


# =============================================================================
# Agent interface (HTTP or direct GDScript calls)
# =============================================================================

func get_schema() -> Dictionary:
	return {
		"api_version": "4.1",
		"game": "Death or Glory - Das Erbe von Morgan",
		"rules": [
			"Requests need Host 127.0.0.1:<port> or localhost:<port> (port 7778, or --agent-port=N); POST bodies need Content-Type application/json.",
			"A malformed request gets an HTTP error (400, 404, 405, 415, ...). An action the game refuses gets 200 with {\"ok\": false, \"error\": why}.",
			"Every action answer carries \"app\": the screen; app.waiting_for names the input the game waits for: play (the player's round), recruit, equip, promote, title, or \"\" while something on screen has to be advanced.",
			"The usual loop: act while waiting_for is play; end_turn; run; repeat. run also stops at recruit and equip (act there, then advance and run) and at promote and title.",
			"Every action answer lists the events it caused under \"events\".",
			"The state shows what the player sees: no figure under the fog (missions 7 and 11).",
		],
		"endpoints": {
			"GET /api/schema": "This description.",
			"GET /api/state?ascii=0|1": "Mission, round, gold, status, figures (\"figures\" below), campaigns, last_event_seq; ascii=1 adds a text map.",
			"GET /api/map": "Tiles of the map as the player sees them (the fog tile on fogged cells) and the terrain of each tile: step cost and fight bonus per move class.",
			"GET /api/events?since=SEQ": "What the player was shown since event SEQ: moves, fights, deaths, arrivals, dialogues, rewards, the computer's turns, and mission_won / mission_lost / campaign_won with the reason; the last 500.",
			"GET /api/legal_actions?unit_id=N": "For one of the player's figures: reachable cells, attack targets, spells with their target cells, rest.",
			"POST /api/act": "Runs one action. Body: {\"action\": NAME, ...parameters}; \"state\": true adds the state to the answer.",
			"POST /api/play": "The other way to play, for language models, while a person watches: whole rounds in lines of text. Body: {} at first, then the answer to the last question, {\"orders\": [TEXT, ...], \"end\", \"say\", \"reply\", \"ask\", \"notes\", \"repeat\", \"remember\", \"forget\"} as the rules in the first answer describe them; \"speed\" as in watch, \"rules\": true tells the rules again, \"wait\": so many seconds at most (45). The answer: \"text\" with the rules, the state of the battle and the next question; \"kind\": question, busy (the game is still showing something: call again with {}), stuck (the person has to say whether to go on) or over (the person plays again). It needs no other call; tools/mcp_server.py offers it to assistants as a tool.",
			"GET /api/screenshot.png": "PNG of the game window; 503 when the game runs without a window (--headless).",
		},
		"actions": {
			"run": {"state": "bool (optional, default true): the state comes with the answer", "note": "advances frame by frame until the game waits for input (at once when it already does). The answer lists the events since the last action began"},
			"advance": {"note": "one step: skips the battle screen, the dialogue line, a window, a story page or the turn replay; at the recruit or equipment window it means done. idle = the game waits for input"},
			"new_campaign": {"campaign": "text (optional): an id of \"campaigns\" in the state", "note": "then run: chapter, story and recruit window follow"},
			"start_level": {"level": "whole number: a mission of the campaign", "seed": "whole number (optional)", "carry_heroes": "bool (optional)", "note": "starts at the mission's recruit window (or its chapter card)"},
			"recruit": {"leader_id": "a leader of story.leaders", "unit_type_id": "one of his options", "count": "-8..8, not 0", "note": "recruit window only. Buying more of his squad's type adds to it, another type replaces the whole squad and pays it back first; negative counts sell. 8 units at most"},
			"equip": {"leader_id": "a hero of window.heroes", "slot": "0..2 (0 and 1 are worn, 2 is carried)", "bag_index": "whole number (optional, default 0): the item of window.hand", "note": "equipment window only: swaps the slot with the item in the hand; an empty hand takes the slot's item"},
			"move": {"unit_id": "one of the player's figures", "x": "whole number", "y": "whole number", "note": "to a cell of legal_actions.reachable_cells; a figure next to an enemy may attack afterwards (state.attack_pending)"},
			"attack": {"attacker_id": "whole number", "defender_id": "whole number", "note": "the target must stand on one of the four cells straight next to the attacker; after its own move a figure attacks only this way"},
			"cast": {"caster_id": "a leader", "spell_id": "0..17, in own campaigns up to 27", "st": "strength 1..3", "x": "whole number", "y": "whole number", "note": "x and y only for spells with a target: legal_actions lists the spells and their cells"},
			"rest": {"unit_id": "a leader who has not acted", "note": "the leader rests: +3 LE (at most 9), and he has acted"},
			"rest_all": {"leader_id": "a leader who has not acted", "note": "his units that have not acted rest; the leader has acted"},
			"suspend": {"unit_id": "whole number", "note": "the figure does nothing this round"},
			"set_tactic": {"leader_id": "whole number", "tactic": "0 wait, 1 follow, 2 follow and attack: what his units do at the end of the player's round when they have not acted"},
			"promote": {"leader_id": "the leader of app.promotion", "branch": "0 or 1: the class of window.classes"},
			"advise": {"note": "asks the built-in player, a few times in a mission (3 unless the player has set it differently): \"orders\": what it would do with the rest of this round, each as an action for POST /api/act with \"why\"; \"lost\" and \"won\": the figures of both sides that died when it tried that out once, enemy turn included, with other dice than those that will fall; \"leaders_le\": the life of the leaders after it; \"advice_left\". Nothing happens in the game"},
			"end_turn": {"note": "ends the player's round; then run. Victory and defeat are judged at the end of a round, as in the original"},
			"save": {"slot": "0..19 (optional; without it the save is returned)"},
			"load": {"save": "a saved game as save returns it", "slot": "0..19 (instead of save)"},
			"title": {"note": "back to the title screen"},
			"watch": {"on": "bool (optional, default true)", "speed": "0.5, 1, 2 or 4 (optional)", "note": "for a person who watches: every further action is first shown (the figure, its range, the target), then carried out, and dialogues and story pages stay open until they have been read. An action is answered when the game waits again, with the answer of a run in it; run and advance are not needed. With \"say\" (text) an action carries a line for the bar at the top. on = false: back to answers at once"},
		},
		"figures": {
			"side": "own (the player commands it), ally (the computer moves it on the player's side), enemy",
			"kind": "lead (a leader) or unit (a soldier of a leader's squad, owner_id = the leader)",
			"le / max_le": "life; a figure at 0 is dead",
			"acted": "1 = has acted this round, 0 = can still act",
			"ap / vp": "attack and defence values (a unit fights with its squad's values)",
			"bw": "movement range",
			"mp / max_mp": "magic points",
			"mv": "magic resistance: a spell of a strength up to mv does not touch the leader",
			"rank, xp, xp_threshold": "rank of the leader's class; promotion at xp_threshold",
			"command_radius": "cells around the leader: units inside fight with their full values, spells reach this far",
			"move_class": "foot, mounted, hover, flier or aquatic: the column of the terrain table that applies",
			"equipment": "the three slots by name (0 and 1 worn, 2 carried)",
			"squad": "the leader's units: name, ap, vp, bw, move_class, units on the map",
			"ai_mode": "enemies only: 0 reckless, 1 careful, 2 weighing, 3 guard, 4 weighing but attacks only with an advantage",
		},
		"answers": {
			"move": "path: the cells walked; berserk: true when the figure (a berserker class) then attacked on its own; auto_attack: that fight",
			"attack": "att_le and def_le: [LE before, LE after] of attacker and defender; fight and setup: the numbers the battle screen shows",
			"cast": "spell, st, mp_left; affected: the figures it touched as {id, le after it}, or {id, immune_mv: true} for a leader it could not touch",
			"end_turn": "round, level_won, game_over, win_reason, lose_reason of the round that began; promotion when a leader has to choose first",
			"every action": "events: what the action caused, as in GET /api/events; app: the screen",
		},
		"ascii_map": "One string per row y, one character per column x: H/p own leader/unit, A/a ally, E/e enemy, ~ fog, # no step for a figure on foot, . open ground",
	}


## The state, the map and the choices of a figure come from Observer.gd.
func observe(include_ascii: bool = false) -> Dictionary:
	return app.main.observer.observe(include_ascii) if app != null else NO_GAME


func map_info() -> Dictionary:
	return app.main.observer.map_info() if app != null else NO_GAME


func legal_actions(unit_id: int) -> Dictionary:
	return app.main.observer.legal_actions(unit_id) if app != null else NO_GAME


func events(since: int) -> Dictionary:
	if app == null:
		return NO_GAME
	return {"ok": true, "events": app.events_since(since), "last_seq": app.last_seq}


## One POST /api/act body: the read-only queries are answered here, every
## other action runs through the game (AgentBridge.act).
func dispatch_action(cmd: Dictionary) -> Dictionary:
	if app == null:
		return NO_GAME
	var act: String = str(cmd.get("action", cmd.get("cmd", "")))
	match act:
		"describe_api", "schema":
			return get_schema()
		"observe", "state":
			return observe(bool(cmd.get("ascii", false)))
		"legal_actions":
			var uid: Variant = cmd.get("unit_id", null)
			if not (uid is int or (uid is float and float(uid) == floorf(uid))):
				return {"ok": false, "error": "legal_actions needs \"unit_id\" (a whole number)"}
			return legal_actions(int(uid))
		"run", "advise":
			return {"ok": false, "error": "%s answers over HTTP only: POST /api/act {\"action\": \"%s\"}" % [act, act]}
	var out: Dictionary = app.act(cmd)
	if cmd.get("state") is bool and cmd.get("state"):
		out["state"] = observe()
	return out
