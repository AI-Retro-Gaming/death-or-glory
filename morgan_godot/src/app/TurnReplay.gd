## Plays what the engine reports (DogState.events) in the order it happened: after a player's action (a
## move first shows its walk) spells, rests, dialogues, deaths, rewards, chests and promotions; after the end
## of the turn also the walks, fights and spawns of the turn, on the map as the turn began
## (state.turn_start_entities).
## When nothing is left it shows the round banner and the end of the battle.
extends "res://src/app/AppPart.gd"

const BattleReport := preload("res://src/app/BattleReport.gd")
const StoryText := preload("res://src/core/StoryText.gd")
const Recordings := preload("res://src/core/Recordings.gd")
const Sprites := preload("res://src/ui/Sprites.gd")
const LandSounds := preload("res://src/app/LandSounds.gd")
const BANNER_DUR := 1.0
## The original counts time in pictures of its 70 Hz screen.
const PICTURE := 1.0 / 70.0
## Pace of a walk, as measured in DOG.EXE: a step takes three pictures (MOD 22:0x0EC6), the cursor a
## twelfth of a second per cell, the view 4 pixels per picture.
const WALK_STEP := 3 * PICTURE
const CURSOR_STEP := 1.0 / 12.0
const SCROLL_PIXELS := 4.0
## How long the move area is shown before the cursor leaves the figure, and the pause after its walk.
const AREA_DUR := 0.3
const ARRIVED_DUR := 0.45
## How long the cursor stays on the figure that is attacked (MOD 30:0x0AA8).
const AIM_DUR := 40 * PICTURE
## A frame of a spell, of Alle Heilen (R0484:0x0A1A) and of a rest (MOD 25:0x0000), whose pictures appear
## in the order REST_FRAMES in the lower right of the cell.
const SPELL_FRAME := 8 * PICTURE
const HEAL_ALL_FRAME := 4 * PICTURE
const REST_FRAME := 6 * PICTURE
const REST_FRAMES := [0, 1, 2, 3, 4, 3, 2, 1, 0]
const REST_OFFSET := Vector2(14, 14)
const REST_SIZE := Vector2(10, 10)
const SPELL_SIZE := Vector2(15, 16)
## A figure that dies blinks: so often, and so long shown and hidden each time (R0484:0x24F2).
const DEATH_BLINKS := 5
const DEATH_BLINK := 10 * PICTURE
## How long the view rests on a place an event shows.
const VIEW_DUR := 0.6

var queue: Array = []
var timer: Timer = null
## A step runs or a window it opened is on screen: the next event waits.
var _playing := false

## Every event as the player is shown it, for the agent API's event journal.
signal event_played(ev: Dictionary)
var _banner_after := false
## The rest of what moves on the map: [seconds to wait, what happens then] in order.
var _steps: Array = []
var _steps_t := 0.0
var _attack: Dictionary = {}
var _records: Array = []
var _dialogue := ""
var _record_idx := 0
var _last_speaker := -1
## Who has left the map in the turn shown: missing on it, but not dead.
var _left: Dictionary = {}
var _land := LandSounds.new()
var _log_cursor := 0


func create_timers() -> void:
	timer = Timer.new()
	timer.one_shot = true
	timer.timeout.connect(_on_timer)
	main.add_child(timer)


## True while events are shown or wait for a window to close.
func is_busy() -> bool:
	return _playing or not queue.is_empty()


## True from the end of the player's round until the banner of the next one.
func shows_turn() -> bool:
	return _banner_after


## Drops everything that is shown or waits (load, new level, title).
func reset() -> void:
	timer.stop()
	queue.clear()
	_playing = false
	_banner_after = false
	_steps.clear()
	_attack.clear()
	_records.clear()
	_last_speaker = -1
	_log_cursor = eng.state.event_seq
	_land.forget()
	_leave_turn_view()
	map_view.stop_speaker_pan()
	main.view.reset()


func _leave_turn_view() -> void:
	if not map_view.replay_entities.is_empty():
		map_view.reset_input_mode()
		map_view.replay_entities = {}
	map_view.replay_tiles = PackedByteArray()
	_left.clear()
	map_view.walking_eid = -1
	map_view.cursor_shown = true
	map_view.hide_picture()
	map_view.show_parting([])
	map_view.hide_figures([])


# ------------------------------------------------------------------- starting

## Takes the engine's new events and plays them; `banner`: the round banner follows.
func play_events(banner: bool = false) -> void:
	_banner_after = _banner_after or banner
	_enqueue(eng.state.take_events())
	_show_log_message()
	if not _playing and not main.is_window_open():
		step()


## Ends the player's turn and plays it.
func end_turn() -> Dictionary:
	if session.flow_state != Session.FLOW_PLAY:
		return {"ok": false, "error": "not in play (%s)" % session.flow_state}
	if main.is_input_locked():
		return {"ok": false, "error": "input locked (dialogue, battle or replay running)"}
	map_view.reset_input_mode()
	session.pending_spell.clear()
	var res := eng.end_turn()
	if bool(res["ok"]):
		_play_turn()
	return res


## The player has chosen a class (PlayInput.promote); a turn that waited for it goes on.
func after_promotion(result: Dictionary) -> void:
	if result.has("turn"):
		_play_turn()
	else:
		_playing = false
		step()


func _play_turn() -> void:
	_playing = false
	_banner_after = true
	if eng.state.level == session.shown_level:
		map_view.replay_entities = eng.state.turn_start_entities.duplicate(true)
	play_events()


## The map switched (L12 -> L20): the walks and fights of the old map cannot be shown any more, nor who came and
## went there.
func _enqueue(events: Array) -> void:
	if eng.state.level != session.shown_level:
		var switched := events.size() - 1
		while switched > 0 and str(events[switched]["type"]) != "submap":
			switched -= 1
		events = events.slice(0, switched).filter(func(ev: Dictionary) -> bool:
			return not str(ev["type"]) in ["leave", "blink", "view", "land"]) + events.slice(maxi(switched, 0))
		events = events.filter(func(ev: Dictionary) -> bool:
			return not DogState.REPLAY_EVENTS.has(str(ev["type"])) and (str(ev["type"]) != "death" or ev.has("name")))
		for ev in events:
			ev.erase("figure")
		_leave_turn_view()
		show_map()
	queue.append_array(events)
	map_view.replay_tiles = _tiles_before(queue)


## The tiles as they were before these events have changed them; empty when none of them does.
func _tiles_before(events: Array) -> PackedByteArray:
	var changes: Array = []
	for ev: Dictionary in events:
		if str(ev["type"]) == "land":
			changes.append_array(ev["tiles"])
	if changes.is_empty():
		return PackedByteArray()
	var out := eng.state.map_grid.duplicate()
	changes.reverse()
	for change: Array in changes:
		out[DogState.cell_idx(int(change[0]), int(change[1]))] = int(change[3])
	return out


## Shows the engine's map with Raven selected; in an own mission without him with the first of its heroes.
func show_map() -> void:
	map_view.reset_input_mode()
	session.pending_spell.clear()
	var ids: Array = [int(eng.state.hero_ids_by_name.get("Raven", -1))]
	if eng.state.level_script != "original":
		ids.append_array(eng.state.own_list)
	var there := ids.filter(func(id: int) -> bool: return int(eng.state.get_entity(id).get("x", -1)) >= 0)
	if not there.is_empty():
		session.dog_selected_eid = int(there[0])
		var hero := eng.state.get_entity(session.dog_selected_eid)
		session.sel_tile = Vector2i(int(hero["x"]), int(hero["y"]))
	else:
		session.dog_selected_eid = -1
		session.sel_tile = Vector2i(int(eng.state.map_w / 2.0), int(eng.state.map_h / 2.0))
	session.shown_level = eng.state.level
	map_view.setup_dog(eng, session.sel_tile)
	if session.flow_state == Session.FLOW_PLAY:
		audio.show_land(LandSounds.around(eng))
	main.view.reset()


func _show_log_message() -> void:
	var st := eng.state
	if st.event_seq > _log_cursor and not st.event_log.is_empty():
		session.message = str(st.event_log[st.event_log.size() - 1])
	_log_cursor = st.event_seq


# -------------------------------------------------------------------- playing

## Plays the next event.
func step() -> void:
	_playing = true
	while not queue.is_empty():
		var ev: Dictionary = queue.pop_front()
		if str(ev["type"]) == "land":
			map_view.change_tiles(ev["tiles"])
			if main.view.is_on_stage():
				ev["heard"] = _land.news(eng, map_view.tiles_shown())
		_land.news(eng, map_view.tiles_shown()).map(hear)
		main.view.show_event(ev)
		if not _play_event(ev):
			return
	_playing = false
	_finish()


## The step that ran or the window it opened is over.
func _next() -> void:
	_playing = false
	step()


## Shows one event. True when the next one can follow at once.
func _play_event(ev: Dictionary) -> bool:
	event_played.emit(ev)
	# The cells lit for an attack go out when its dead have blinked.
	if str(ev["type"]) != "death" and not map_view.replay_entities.is_empty():
		map_view.reset_input_mode()
	match str(ev["type"]):
		"spawn":
			_left.erase(int(ev["eid"]))
			map_view.replay_entities[int(ev["eid"])] = (ev["entity"] as Dictionary).duplicate(true)
			map_view.refresh()
		"move":
			return _play_move(ev)
		"attack":
			return _play_attack(ev)
		"rest":
			return _play_rest(ev)
		"spell":
			return _play_spell(ev)
		"player_done":
			main.flow.play_phase_music(false)
			action_menu.open_banner("Player's round is over" if is_english() else "Spielerrunde beendet")
			timer.start(BANNER_DUR)
			return false
		"stseq":
			return _play_dialogue(str(ev["key"]))
		"book":
			return not main.flow.open_book_chapter(str(ev["book"]), int(ev["chapter"]))
		"death":
			return _play_death(ev)
		"reward":
			main.flow.campaign_sound("reward")
			overlays.open_reward(str(ev["name"]), int(ev["gold"]), int(ev["xp"]), int(ev["item_id"]))
			return false
		"chest":
			main.flow.campaign_sound("treasure")
			var finder := eng.state.get_owner_leader(eng.state.get_entity(int(ev["by"])))
			overlays.open_reward(str(finder.get("name", "")), int(ev["gold"]), int(ev["xp"]), int(ev["item_id"]))
			return false
		"promotion":
			return not main.play_input.open_promotion()
		"quake":
			hear("quake")
			map_view.start_shake(float(ev["duration"]))
		"sound":
			audio.play(str(ev["name"]))
		"music":
			main.flow.refresh_phase_music()
		"view":
			_add_cursor_way(session.sel_tile, Vector2i(int(ev["x"]), int(ev["y"])), map_view.cam)
			_add_pause(VIEW_DUR)
			_add_step(_next)
			return false
		"blink":
			_add_blinking(map_view.hide_figures.bind([]), map_view.hide_figures.bind(ev["ids"]))
			_add_step(map_view.hide_figures.bind([]))
			_add_step(_next)
			return false
		"leave":
			for figure in ev["figures"]:
				_left[int(figure["id"])] = true
				_update_figure(int(figure["id"]), {"le": 0})
			if bool(ev["blink"]):
				_add_blinking(map_view.show_parting.bind(ev["figures"]), map_view.show_parting.bind([]))
				_add_step(_next)
				return false
	return true


func _on_timer() -> void:
	if not _records.is_empty():
		_show_record()
	else:
		if action_menu.is_banner():
			action_menu.close()
		_next()


## Everything has been shown.
func _finish() -> void:
	var banner := _banner_after
	_banner_after = false
	_leave_turn_view()
	_land.news(eng, map_view.tiles_shown()).map(hear)
	main.refresh()
	if main.play_input.open_promotion():
		_playing = true
		_banner_after = banner
		return
	main.check_end()
	if not banner or session.flow_state != Session.FLOW_PLAY:
		return
	main.flow.play_phase_music(true)
	hear("round")
	action_menu.open_banner(Loc.round_of(eng.state.round_num, eng.levels.last_round()))


## A window closed, or the player dismissed a banner: what waited for it goes on.
func on_window_closed() -> void:
	if not _records.is_empty():
		_records.clear()
		map_view.stop_speaker_pan()
	if _playing:
		timer.stop()
		_next()
	elif not queue.is_empty() and not main.is_window_open():
		step()


## Skips the current wait: what moves on the map, the pan to a speaker, a pause.
func fast_forward() -> void:
	if not _steps.is_empty():
		skip_steps()
	elif not timer.is_stopped():
		timer.stop()
		_on_timer()
	elif not _playing:
		step()


## What moves on the map is over at once.
func skip_steps() -> void:
	for _i in _steps.size():
		if not _steps.is_empty():
			_next_step()


func _set_cursor(t: Vector2i) -> void:
	session.sel_tile = t
	map_view.sel_tile = t
	map_view.cursor_shown = true
	map_view.refresh()


## Changes a shown figure; one without LE disappears.
func _update_figure(eid: int, values: Dictionary) -> void:
	if not map_view.replay_entities.has(eid):
		return
	map_view.replay_entities[eid].merge(values, true)
	if int(map_view.replay_entities[eid]["le"]) <= 0:
		map_view.replay_entities.erase(eid)
	map_view.refresh()


## What the 3D view shows it also tells as it is heard there (ViewLink.gd).
func _hear_on_map(what: String, more: Dictionary = {}) -> void:
	if not main.view.is_on_stage():
		hear(what, more)


func _look(figure: Dictionary) -> String:
	return Sprites.look(Sprites.figure(figure, eng.state.get_owner_leader(figure)))


func _is_shown(eid: int) -> bool:
	return map_view.replay_entities.has(eid)


# ---------------------------------------------------------------------- steps

func _add_step(what: Callable) -> void:
	_steps.append([0.0, what])


func _add_pause(seconds: float) -> void:
	_steps.append([seconds, func() -> void: pass])


## What moves on the map goes on (called from Main._process); the 3D view takes its own time (ViewLink.gd).
func process(dt: float) -> void:
	if main.view.is_showing():
		return
	_steps_t = 0.0 if _steps.is_empty() else _steps_t + dt
	while not _steps.is_empty() and _steps_t >= float(_steps[0][0]):
		_steps_t -= float(_steps[0][0])
		_next_step()


func _next_step() -> void:
	var what: Callable = _steps.pop_front()[1]
	what.call()


# ----------------------------------------------------------------------- walks

## The player's own move: the figure walks to the cursor over the still lit move area, then `then` goes on.
## `before`: the figures as they stood before the move.
func play_own_walk(eid: int, before: Dictionary, path: Array, area: Array, then: Callable) -> void:
	_set_cursor(_cell(path[-1]))
	# The move switched the map (L12 -> L20): its cells are not on the new one.
	if eng.state.level != session.shown_level:
		then.call()
		return
	_playing = true
	main.view.show_event({"type": "move", "eid": eid, "path": path, "area": area})
	map_view.replay_entities = before
	map_view.replay_tiles = _tiles_before(eng.state.events)
	_show_area(eid, area)
	_add_steps(eid, path)
	_add_step(func() -> void:
		_playing = false
		_leave_turn_view()
		then.call())


## A move of the computer or of a squad that follows: the cursor goes to the figure, its move area lights
## up, the cursor goes to the target and the figure follows (MOD 23:0x006C, 0x04EC).
func _play_move(ev: Dictionary) -> bool:
	var eid := int(ev["eid"])
	if not _is_shown(eid):
		return true
	var path: Array = ev["path"]
	var from := _cell(path[0])
	var to := _cell(path[-1])
	_put_figure(eid, from)
	var cam := _add_cursor_way(session.sel_tile, from, map_view.cam)
	_add_step(func() -> void:
		hud.set_dog_entity(eng, map_view.replay_entities[eid], map_view.replay_entities)
		_show_area(eid, ev["area"]))
	_add_pause(AREA_DUR)
	_add_cursor_way(from, to, cam)
	_add_pause(CURSOR_STEP)
	_add_steps(eid, path)
	_add_step(func() -> void:
		_update_figure(eid, {"acted": 1})
		hud.set_dog_entity(eng, map_view.replay_entities[eid], map_view.replay_entities))
	_add_pause(ARRIVED_DUR)
	_add_step(_next)
	return false


static func _cell(xy: Array) -> Vector2i:
	return Vector2i(int(xy[0]), int(xy[1]))


func _show_area(eid: int, area: Array) -> void:
	map_view.walking_eid = eid
	map_view.dog_reachable.clear()
	map_view.dog_input_mode = "MOVE"
	map_view.show_range(area)


## The figure jumps from cell to cell; then the move area goes out.
func _add_steps(eid: int, path: Array) -> void:
	_add_step(func() -> void:
		if _is_shown(eid):
			_hear_on_map("step", {"by": _look(map_view.replay_entities[eid])}))
	for cell in path.slice(1):
		_add_step(_put_figure.bind(eid, _cell(cell)))
		_add_pause(WALK_STEP)
	_add_step(map_view.reset_input_mode)


func _put_figure(eid: int, cell: Vector2i) -> void:
	_update_figure(eid, {"x": cell.x, "y": cell.y})


## The cursor goes cell by cell, first diagonally (MOD 13:0x0062); to a cell out of sight the view scrolls
## instead (MOD 13:0x04A4). `cam`: where the view is when this begins; returns where it is afterwards.
func _add_cursor_way(from: Vector2i, to: Vector2i, cam: Vector2) -> Vector2:
	var goal := map_view.cam_showing(to, cam)
	if goal != cam:
		var pixels := SCROLL_PIXELS * map_view.zoom
		while cam != goal:
			cam = Vector2(move_toward(cam.x, goal.x, pixels), move_toward(cam.y, goal.y, pixels))
			_steps.append([PICTURE, map_view.set_cam.bind(cam)])
		_add_step(_set_cursor.bind(to))
		return goal
	if map_view.cam_showing(from, cam) != cam:
		from = to
		_add_step(_set_cursor.bind(to))
	while from != to:
		from += (to - from).sign()
		_steps.append([CURSOR_STEP, _set_cursor.bind(from)])
	return cam


# --------------------------------------------------------------------- battles

## The cursor goes to the attacker, the cells it can strike light up, the cursor goes to the target; the
## battle follows (MOD 30:0x09B2-0x0ABE).
func _play_attack(ev: Dictionary) -> bool:
	_attack = ev
	var eid := int(ev["att_id"])
	var target := Vector2i(int(ev["x"]), int(ev["y"]))
	var from := session.sel_tile
	var cam := map_view.cam
	if _is_shown(eid):
		var attacker: Dictionary = map_view.replay_entities[eid]
		var at := Vector2i(int(attacker["x"]), int(attacker["y"]))
		cam = _add_cursor_way(from, at, cam)
		from = at
		_add_step(hud.set_dog_entity.bind(eng, attacker, map_view.replay_entities))
	_add_step(func() -> void:
		map_view.dog_attackable.clear()
		map_view.dog_input_mode = "ATTACK"
		map_view.show_range(ev["lit"]))
	_add_cursor_way(from, target, cam)
	_add_pause(AIM_DUR)
	_add_step(func() -> void: battle.play(BattleReport.build(eng, ev["att_snap"], ev["def_snap"], ev)))
	return false


## The battle screen closed, of a replayed fight or of the player's own.
func on_battle_finished() -> void:
	if not _attack.is_empty():
		_update_figure(int(_attack["att_id"]), {"le": int(_attack["att_le"][1]), "acted": 1})
		_update_figure(int(_attack["def_id"]), {"le": int(_attack["def_le"][1])})
		_attack = {}
		_next()
	elif not _playing:
		step()


## A figure blinks before it is gone; a leader then says its last words.
func _play_death(ev: Dictionary) -> bool:
	_update_figure(int(ev["eid"]), {"le": 0})
	if ev.has("figure"):
		_hear_on_map("fallen")
		map_view.cursor_shown = false
		_add_blinking(map_view.show_parting.bind([ev["figure"]]), map_view.show_parting.bind([]))
	_add_step(func() -> void:
		var id := int(ev.get("death_text", -1))
		var lines := StoryText.last_words(id, is_english())
		if lines.is_empty():
			_next()
		else:
			overlays.open_death(str(ev["portrait"]), lines, Recordings.last_words(id)))
	return false


func _add_blinking(shown: Callable, hidden: Callable) -> void:
	for _i in DEATH_BLINKS:
		_add_step(shown)
		_add_pause(DEATH_BLINK)
		_add_step(hidden)
		_add_pause(DEATH_BLINK)


# ------------------------------------------------------------- spells and rests

## The cursor goes to the target, the pictures of the spell appear on its cells, then it takes effect
## (MOD 24:0x07A0). Donner shakes the screen; a spell of an own campaign can have a sound.
func _play_spell(ev: Dictionary) -> bool:
	var spell := eng.data.get_spell(int(ev["spell_id"]))
	var name := str(ev["name"])
	_add_cursor_way(session.sel_tile, Vector2i(int(ev["tx"]), int(ev["ty"])), map_view.cam)
	if not name.is_empty():
		var line := "%s casts: %s" % [Loc.leader(name), Loc.spell(str(spell["name"]))] if is_english() else "%s zaubert: %s" % [name, spell["name"]]
		_add_step(hud.show_status_line.bind(line))
	_add_step(_hear_on_map.bind("spell", {"spell": int(ev["spell_id"]), "own": str(spell.get("sound", ""))}))
	var cells: Array = (ev["cells"] as Array).map(func(idx: int) -> Vector2i: return DogState.idx_to_xy(idx))
	var corner := Vector2(0, int(spell["anim_id"]) * SPELL_SIZE.y)
	_add_pictures("spells", spell["frames"], corner, SPELL_SIZE, Vector2.ZERO, cells,
		HEAL_ALL_FRAME if int(spell["effect_type"]) == DogRules.EFFECT_HEAL_ALL else SPELL_FRAME, bool(spell["shakes_screen"]))
	_add_step(func() -> void:
		for hit in ev["affected"]:
			var values := {}
			if int(hit.get("le", 0)) > 0:
				values["le"] = int(hit["le"])
			if hit.has("acted") or hit.has("status"):
				values["acted"] = int(hit.get("acted", 1))
			_update_figure(int(hit["id"]), values)
		_update_figure(int(ev["caster_id"]), {"acted": 1})
		_next())
	return false


## A leader rests, alone or with its squad (MOD 25:0x02B8, 0x0370). Rests the squad alone, only the badges
## change.
func _play_rest(ev: Dictionary) -> bool:
	var leader := int(ev["eid"])
	var rests := false
	for healed in ev["healed"]:
		_update_figure(int(healed["id"]), {"le": int(healed["le"]), "acted": 1})
		rests = rests or int(healed["id"]) == leader
	if not rests or not _is_shown(leader):
		return true
	var cell := Vector2i(int(map_view.replay_entities[leader]["x"]), int(map_view.replay_entities[leader]["y"]))
	_add_cursor_way(session.sel_tile, cell, map_view.cam)
	_add_step(hud.show_status_line.bind("%s rests" % Loc.leader(str(ev["name"])) if is_english() else "%s ruht sich aus" % ev["name"]))
	_add_pictures("restanim", REST_FRAMES, Vector2.ZERO, REST_SIZE, REST_OFFSET, [cell], REST_FRAME)
	_add_step(_next)
	return false


## The frames of an animation, side by side in the picture from `corner` on, shown one after another.
## The cells stay empty for the time of one more frame before the next step (R0484:0x0F90).
func _add_pictures(picture: String, frames: Array, corner: Vector2, frame_size: Vector2, offset: Vector2, cells: Array,
		seconds: float, shakes: bool = false) -> void:
	_add_step(func() -> void: map_view.cursor_shown = false)
	if shakes:
		_add_step(map_view.start_shake.bind(seconds * (frames.size() + 1)))
	for frame in frames:
		var region := Rect2(corner + Vector2(int(frame) * frame_size.x, 0), frame_size)
		_add_step(map_view.show_picture.bind(picture, region, offset, cells))
		_add_pause(seconds)
	_add_step(map_view.hide_picture)
	_add_pause(seconds)


# ------------------------------------------------------------ dialogue (stseq)

func _play_dialogue(key: String) -> bool:
	_dialogue = key
	_records = StoryText.dialogue(key, is_english())
	_record_idx = -1
	_last_speaker = -1
	return not _next_record()


## Pans to the speaker of the next page; pages of dead speakers are left out (MOD 07:0x00FE). False when
## the sequence is over.
func _next_record() -> bool:
	_record_idx += 1
	while _record_idx < _records.size() and _is_dead(int(_records[_record_idx].get("unit_id", -1))):
		_record_idx += 1
	if _record_idx >= _records.size():
		_records = []
		map_view.stop_speaker_pan()
		return false
	var uid := int(_records[_record_idx].get("unit_id", -1))
	# The mission can place speakers who have no figure in the battle ("speakers"), like Tscharkas in mission 1.
	var guest: Dictionary = eng.data.levels_by_id[eng.state.level].get("speakers", {}).get(str(uid), {})
	var tile := _speaker_tile(uid)
	if tile.x >= 0:
		guest = {}
	elif not guest.is_empty():
		tile = Vector2i(int(guest["x"]), int(guest["y"]))
	var is_elsewhere := tile.x >= 0 and uid != _last_speaker
	_last_speaker = uid
	if is_elsewhere:
		map_view.start_speaker_pan(tile, 0.55, guest)
	# The 3D view finds its own way to the speaker.
	if is_elsewhere and not main.view.is_on_stage():
		timer.start(0.62)
	else:
		_show_record()
	return true


func _show_record() -> void:
	var page: Dictionary = _records[_record_idx]
	# The original reads the name of a portrait here but takes the speaker's own (MOD 07:0x01BA).
	var portrait := str(page.get("own_portrait", eng.armies.portrait(int(page["unit_id"]))))
	overlays.open_dialogue(page.merged({"portrait": portrait}, true) if not portrait.is_empty() else page, Recordings.dialogue(_dialogue, _record_idx))


## The player has read a page.
func advance_dialogue() -> void:
	if not _next_record():
		_next()


func _is_dead(eid: int) -> bool:
	if _left.has(eid):
		return false
	if not map_view.replay_entities.is_empty() and eng.state.turn_start_entities.has(eid):
		return int(map_view.replay_entities.get(eid, {"le": 0})["le"]) <= 0
	if eng.state.entities.has(eid):
		return int(eng.state.get_entity(eid)["le"]) <= 0
	for l in eng.state.benched_heroes.values():
		if int(l["id"]) == eid:
			return int(l["le"]) <= 0
	return false


func _speaker_tile(eid: int) -> Vector2i:
	var e: Dictionary = map_view.replay_entities.get(eid, {}) if not map_view.replay_entities.is_empty() else eng.state.get_entity(eid)
	return Vector2i(int(e.get("x", -1)), int(e.get("y", -1)))
