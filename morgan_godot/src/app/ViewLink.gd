## The 3D view of a battle (morgan_3d/): a page of its own that shows the map, the figures and what happens to them,
## and says what the player wants. Rules, turn, contents of the windows, music and sound stay with the game: the view
## gets what the player may see, as JSON messages, and answers when it has shown an event.
##
## In the look "Modern (3D)" the view is on stage during a battle. Everywhere else, and for the windows it has no page
## for, the game's own picture is on screen; never both.
extends "res://src/app/AppPart.gd"

const BattleCourse := preload("res://src/app/BattleCourse.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const Observer := preload("res://src/app/Observer.gd")
const Chat := preload("res://src/model/Chat.gd")
const Sights := preload("res://src/app/Sights.gd")
const Sprites := preload("res://src/ui/Sprites.gd")

## The events the view shows; all others open a window, play a sound or change the music.
const SHOWN := ["spawn", "move", "attack", "rest", "spell", "death", "view", "blink", "leave", "quake", "land"]
## Windows only the game itself has.
const OWN_WINDOWS := ["save_extras", "equip", "lmap"]
## What does not wait for an event to be over.
const ORDERS_AT_ANY_TIME := ["stop_watching", "pause", "speed", "say", "forget", "music", "sound"]
## The kinds of lines in a talk with a language model, for the view.
const SPEAKERS := {Chat.Kind.NEWS: "news", Chat.Kind.HEARD: "heard", Chat.Kind.REPLY: "reply", Chat.Kind.PLAN: "plan"}
const MISSION_STATES := [Session.FLOW_RECRUIT, Session.FLOW_EQUIP, Session.FLOW_CHAPTER, Session.FLOW_BRIEFING, Session.FLOW_PLAY]
## A view that does not answer for so long does not stop the game.
const PATIENCE := 45.0

## Sends a text to the view; not valid without one.
var _send := Callable()
var _loaded := false
var _on_stage := false
var _inbox: Array = []
## Number of the last event the view got, and of the last one it has shown.
var _sent := 0
var _shown := 0
var _waited := 0.0
## What the view knows: the mission of its map and the tiles, the window on screen; `_dirty`: its figures are old.
var _map := ""
var _tiles := PackedByteArray()
var _window := {}
var _watch := {}
var _audio := {}
var _dirty := true
## The view knows the talk with the language model, and what that has learned.
var _has_talk := false
## Whether the view knows that the turn of the computer is shown.
var _is_turn := false
## The view shows the battlefield it was last told of, and the window: what still moved when it opened is at rest.
var _has_arrived := true
var _has_opened := true


## `send` takes the messages to the view; what it says comes back through receive().
func open(send: Callable) -> void:
	if not send.is_valid():
		return
	_send = send
	map_view.changed.connect(func() -> void: _dirty = true)
	battle.started.connect(_show_battle)
	main.model_chat.changed.connect(func() -> void: _has_talk = false)
	main.model_memory.changed.connect(func() -> void: _has_talk = false)


func is_available() -> bool:
	return _send.is_valid()


func is_on_stage() -> bool:
	return _on_stage


## True while the view is showing something the game waits for.
func is_showing() -> bool:
	return _on_stage and _shown < _sent


## True while the player does not see yet what the game has got to: a new battlefield, or a window.
func is_opening() -> bool:
	return _on_stage and not (_has_arrived and _has_opened)


# ------------------------------------------------------------- game -> view

## Every frame (Main._process): the view follows what is on screen.
func process(dt: float) -> void:
	if not is_available():
		return
	while not _inbox.is_empty():
		_handle(_inbox.pop_front())
	var wanted := _loaded and GraphicsMode.is_modern()
	if wanted and session.flow_state in MISSION_STATES:
		_tell_map()
	_set_stage(wanted and session.flow_state == Session.FLOW_PLAY and not book.is_open()
		and not (overlays.is_open() and overlays.mode in OWN_WINDOWS))
	if not _on_stage:
		return
	_tell_watch()
	_tell_talk()
	_tell_audio()
	if is_showing():
		_waited += dt
		if _waited > PATIENCE:
			_event_shown(_sent)
		return
	_tell_window()
	if is_opening():
		_waited += dt
		if _waited > PATIENCE:
			_has_arrived = true
			_has_opened = true
	if _dirty:
		_dirty = false
		_tell_tiles()
		_tell(_state())


## Something other than the turn has changed the map (a new mission, a loaded game): what was shown is void.
func reset() -> void:
	_shown = _sent
	_dirty = true
	if _on_stage:
		_tell({"type": "reset"})


## The view shows an event of the replay (TurnReplay.gd), which waits as long as is_showing().
func show_event(ev: Dictionary) -> void:
	if _on_stage and str(ev["type"]) in SHOWN:
		_tell_turn()
		for change: Array in ev.get("tiles", []):
			_tiles[DogState.cell_idx(int(change[0]), int(change[1]))] = int(change[2])
		_tell_tiles()
		_tell_event(_described(ev))


## Somebody else plays: the figure they have chosen, then its target (OrderPreview.gd).
func show_intent(intent: Dictionary) -> void:
	if _on_stage:
		_tell(intent.merged({"type": "intent"}))


## With the course of the fight the view shows it on its battle screen, without it on the map.
func _show_battle(report: Dictionary) -> void:
	if not _on_stage:
		return
	var ev := {"type": "battle", "report": report}
	if GraphicsMode.has_battle_screen:
		ev["course"] = BattleCourse.of(report["fight"])
	_tell_event(ev)


func _tell(message: Dictionary) -> void:
	_send.call(JSON.stringify(message))


## An event may follow in the same frame in which a window has closed: the view hears of that first.
func _tell_event(ev: Dictionary) -> void:
	_tell_window()
	_sent += 1
	_waited = 0.0
	_tell({"type": "event", "n": _sent, "event": ev})


func _set_stage(on: bool) -> void:
	if on == _on_stage:
		return
	_on_stage = on
	_shown = _sent
	_window = {}
	_has_opened = true
	_watch = {}
	_audio = {}
	_has_talk = false
	_dirty = true
	battle.held = on
	_tell({"type": "stage", "on": on})
	main.draw_or_not()


## The map of a mission goes to the view as soon as the mission is prepared: it is built while the player recruits.
func _tell_map() -> void:
	var st := eng.state
	var map := "%s/%d" % [session.campaign.id, st.level]
	if map == _map:
		return
	_map = map
	_has_arrived = false
	_waited = 0.0
	_tiles = st.map_grid.duplicate()
	var terrain := {}
	for tile in 256:
		var entry := eng.data.tile_entry(st.level, tile)
		if not entry.is_empty():
			terrain[tile] = _terrain(entry)
	_tell({"type": "map", "mission": map, "campaign": session.campaign.name(is_english()),
		"number": session.campaign.number_of(st.campaign_level()), "level": st.level, "set": eng.data.tile_set(st.level), "width": st.map_w, "height": st.map_h,
		"stride": DogState.GRID_W, "tiles": Marshalls.raw_to_base64(_tiles), "terrain": terrain,
		"light": eng.data.levels_by_id[st.level].get("light", {}), "language": "en" if is_english() else "de"})


## What the rules think of a tile: its name, and per move class the cost of a step (1/256 point) and the bonus in a fight.
func _terrain(entry: Dictionary) -> Dictionary:
	var out := {"name": Loc.terrain(str(entry["name"]))}
	for move_class in ["foot", "mounted", "hover", "flier", "aquatic"]:
		out[move_class] = [int(entry[move_class]["cost"]), int(entry[move_class]["bonus"])]
	return out


## Tiles that have changed without an event the view has shown.
func _tell_tiles() -> void:
	var now := map_view.tiles_shown()
	if now == _tiles:
		return
	var changed: Array = []
	for i in now.size():
		if now[i] != _tiles[i]:
			changed.append([i % DogState.GRID_W, floori(i / float(DogState.GRID_W)), now[i]])
	_tiles = now.duplicate()
	_tell({"type": "tiles", "tiles": changed})


## The turn of the computer begins: the view shall know it before it sees the first of it.
func _tell_turn() -> void:
	if main.replay.shows_turn() and not _is_turn:
		_tell(_state())


func _tell_window() -> void:
	var window := {}
	if overlays.is_open():
		window = overlays.info().merged({"kind": overlays.mode})
		if overlays.mode == "dialogue":
			window["at"] = [map_view.sel_tile.x, map_view.sel_tile.y]
			window["guest"] = Sprites.look(map_view.guest())
		elif overlays.mode == "info":
			window["values"] = overlays.leader_shown()
	elif action_menu.is_open():
		window = action_menu.info()
	if window != _window:
		_window = window
		_has_opened = window.is_empty()
		_waited = 0.0
		_tell({"type": "window", "window": window})


func _tell_watch() -> void:
	var watch: Dictionary = main.watch.info()
	if watch != _watch:
		_watch = watch
		_tell(watch.merged({"type": "watch"}))


## What the language model and the player have said to each other, and what it has learned (src/model/).
func _tell_talk() -> void:
	if _has_talk:
		return
	_has_talk = true
	_tell({"type": "talk", "lessons": main.model_memory.lessons,
		"lines": main.model_chat.lines.map(func(line: Dictionary) -> Dictionary: return line.merged({"kind": SPEAKERS[line["kind"]]}, true))})


func _tell_audio() -> void:
	var now := {"music": audio.music_enabled, "sound": audio.sound_enabled}
	if now != _audio:
		_audio = now
		_tell(now.merged({"type": "audio"}))


## The figures as the map shows them: while a turn is played, as far as it has been shown.
func _figures_shown() -> Dictionary:
	return eng.state.entities if map_view.replay_entities.is_empty() else map_view.replay_entities


## The figures the player can see, and what the display needs.
func _state() -> Dictionary:
	var st := eng.state
	_is_turn = main.replay.shows_turn()
	var figures: Array = []
	for e: Dictionary in _figures_shown().values():
		if int(e["le"]) > 0 and int(e["x"]) >= 0 and not st.is_fogged(int(e["x"]), int(e["y"])):
			figures.append(_figure(e))
	var out := {"type": "state", "waiting_for": main.bridge.waiting_for(), "enemy_turn": _is_turn,
		"round": st.round_num, "last_round": eng.levels.last_round(), "gold": st.gold,
		"attack_pending": st.post_move_attack_eid, "message": session.message, "figures": figures}
	if st.fog_enabled:
		out["fog"] = Marshalls.raw_to_base64(st.fog_mask)
	if not _has_arrived and st.round_num == 1:
		out["sights"] = Sights.of(eng)
	return out


## A figure as the agent API describes it, with its names in the language of the player and its picture.
func _figure(e: Dictionary) -> Dictionary:
	var owner := eng.state.get_owner_leader(e)
	var out: Dictionary = main.observer.figure(e)
	var lead := str(e["kind"]) == "lead"
	out["name"] = Loc.leader(str(e["name"])) if lead else Loc.unit(str(e["name"]))
	out["look"] = Sprites.look(Sprites.figure(e, owner))
	out["portrait"] = str(owner.get("portrait", ""))
	out["status"] = _status(int(e.get("flags", 0)))
	if lead:
		out["title"] = Loc.title(str(e["title"]))
		out["bonus"] = [int(e["equip_ap_bonus"]), int(e["equip_vp_bonus"])]
		out["command_bonus"] = [int(e["a_plus"]), int(e["v_plus"])]
	else:
		var squad: Dictionary = owner["squad"]
		out["ap"] = int(squad["ap"])
		out["vp"] = int(squad["vp"])
		out["bw"] = int(squad["bw"])
		out["in_command"] = eng.in_command_radius(owner, int(e["x"]), int(e["y"]))
		out["bonus"] = [int(owner["a_plus"]), int(owner["v_plus"])] if out["in_command"] else [0, 0]
	return out


## What a spell has done to a figure: stunned, shielded or nothing (DogRules._apply_spell).
static func _status(flags: int) -> String:
	return "shielded" if flags >= 0x80 else "stunned" if flags > 0 else ""


## An event with cells as [x, y] and figures as in the state.
func _described(ev: Dictionary) -> Dictionary:
	var out := {}
	var who := _who(ev)
	if not who.is_empty():
		out["who"] = who
	for key: String in ev:
		match key:
			"area", "lit", "cells":
				out[key] = Observer.cells_xy(ev[key])
			"entity", "figure":
				out[key] = _figure(ev[key])
			"figures":
				out[key] = (ev[key] as Array).map(_figure)
			"att_snap", "def_snap", "fight":
				pass
			_:
				out[key] = ev[key]
	if ev.has("spell_id"):
		var spell := eng.data.get_spell(int(ev["spell_id"]))
		out["spell"] = {"name": Loc.spell(str(spell["name"])), "effect": int(spell["effect_type"]), "picture": int(spell["anim_id"]),
			"sound": str(spell.get("sound", ""))}
	return out


## Who walks or fights where the player can see it, as they stand before: the view may not know them yet, because they
## were under the fog until now.
func _who(ev: Dictionary) -> Array:
	var ids: Array = []
	var cells: Array = []
	match str(ev["type"]):
		"move":
			ids = [ev["eid"]]
			cells = ev["path"]
		"attack":
			ids = [ev["att_id"], ev["def_id"]]
			cells = [[ev["x"], ev["y"]]]
	if cells.all(func(cell: Array) -> bool: return eng.state.is_fogged(int(cell[0]), int(cell[1]))):
		return []
	var shown := _figures_shown()
	return ids.filter(func(id: int) -> bool: return shown.has(id)).map(func(id: int) -> Dictionary: return _figure(shown[id]))


# ------------------------------------------------------------- view -> game

## Takes a message of the view. It is handled in the next frame, only the pause at once: a paused game has no frames.
func receive(text: String) -> void:
	var message: Variant = JSON.parse_string(text)
	if not message is Dictionary:
		return
	if message.get("type") == "rest":
		main.rest(bool(message.get("on", false)))
	else:
		_inbox.append(message)


func _handle(message: Dictionary) -> void:
	match str(message.get("type", "")):
		"loaded":
			_loaded = true
		"lost":
			_lose()
		"shown":
			_event_shown(int(message.get("n", 0)))
		"arrived":
			_has_arrived = true
		"opened":
			_has_opened = true
		"ask":
			_answer(message, _choices(int(message.get("unit", -1))))
		"way":
			_answer(message, _way(int(message.get("unit", -1)), int(message.get("x", -1)), int(message.get("y", -1))))
		"act":
			_answer(message, main.bridge.act(message))
		"order":
			_order(message)
		"sound":
			audio.play(str(message.get("name", "")))
		"cue":
			audio.hear(message)


## The view has nothing to show any more. The game shows the battle itself until another one is there, which gets everything
## anew.
func _lose() -> void:
	_loaded = false
	_map = ""
	_set_stage(false)


func _answer(message: Dictionary, answer: Dictionary) -> void:
	_tell({"type": "answer", "id": message.get("id", 0), "ok": bool(answer.get("ok", false)), "answer": answer})


## What a figure can do, with the cells it can pass and, per strength of a spell, what it strikes: [x, y, value] from
## its centre. For a leader of any side the cells it commands.
func _choices(eid: int) -> Dictionary:
	var out: Dictionary = main.observer.legal_actions(eid)
	var e := eng.state.get_entity(eid)
	if str(e.get("kind", "")) == "lead" and not eng.state.is_fogged(int(e["x"]), int(e["y"])):
		out["command"] = Observer.cells_xy(eng.command_cells(e))
	if bool(out["ok"]) and int(out["acted"]) == 0:
		out["area"] = Observer.cells_xy(eng.move_area(eid))
	for spell: Dictionary in out.get("castable_spells", []):
		var values := eng.data.get_spell(int(spell["spell_id"]))
		spell["name"] = Loc.spell(spell["name"])
		spell["effect"] = int(values["effect_type"])
		spell["strikes"] = (values["levels"] as Array).map(_struck)
	return out


func _struck(level: Variant) -> Array:
	if not level is Dictionary:
		return []
	var centre := Vector2i(DogState.GRID_W, DogState.GRID_W) / 2
	var area: Dictionary = eng.rules.spell_area(level, DogState.cell_idx(centre.x, centre.y))
	return area.keys().map(func(idx: int) -> Array:
		var off := DogState.idx_to_xy(idx) - centre
		return [off.x, off.y, int(area[idx])])


## The walk of an own figure to a cell it can reach.
func _way(eid: int, x: int, y: int) -> Dictionary:
	var e := eng.state.get_entity(eid)
	if not main.bridge.own_figure_error(eid, "unit", false).is_empty() or not eng.reachable_cells(eid).has(Vector2i(x, y)):
		return {"ok": false}
	return {"ok": true, "path": eng.rules.find_move_path(eid, int(e["x"]), int(e["y"]), x, y)}


## What the player does with the windows; everything on the map is an action of AgentBridge.act().
func _order(message: Dictionary) -> void:
	if not _on_stage or (is_showing() and not str(message.get("name", "")) in ORDERS_AT_ANY_TIME):
		return
	match str(message.get("name", "")):
		"menu":
			main.play_input.open_game_menu()
		"end_turn":
			main.play_input.request_end_turn()
		"end_attack":
			main.play_input.end_attack_mode()
		"info":
			if not main.is_input_locked():
				main.play_input.open_info_for(int(message.get("unit", -1)))
		"choose":
			action_menu.choose(int(message.get("answer", -1)))
		"advance":
			main.bridge.advance()
		"stop_watching":
			main.watch.stop()
		"pause":
			main.watch.pause(bool(message.get("on", false)))
		"speed":
			main.watch.next_speed()
		"say":
			main.say_to_model(str(message.get("text", "")))
		"forget":
			main.model_memory.forget(int(message.get("number", 0)))
		"music":
			audio.set_music(not audio.music_enabled)
		"sound":
			audio.set_sound(not audio.sound_enabled)


## The view has shown event `n`: what waited for it goes on.
func _event_shown(n: int) -> void:
	_shown = maxi(_shown, mini(n, _sent))
	if is_showing():
		return
	if battle.visible:
		battle.skip()
	else:
		main.replay.skip_steps()
