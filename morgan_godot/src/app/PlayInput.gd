## Player input on the battle map: tile clicks, keys, the BEFEHLE action menu, the player's own attacks
## and spells, the choice of a class, and the leader screens (info, tactics, rest). Every action ends in
## Main.after_action().
extends "res://src/app/AppPart.gd"

const BattleReport := preload("res://src/app/BattleReport.gd")
const StoryText := preload("res://src/core/StoryText.gd")
const Recordings := preload("res://src/core/Recordings.gd")
const Sprites := preload("res://src/ui/Sprites.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const Volumes := preload("res://src/ui/Volumes.gd")

## F1..F8 (main image, file 0x4A68).
const HERO_KEYS := ["Raven", "Cerano", "Armitas", "Berettar", "Nyana", "Xhor", "Tscharkas", "Werthas"]


func _playing() -> bool:
	return session.flow_state == Session.FLOW_PLAY and not eng.state.game_over and not eng.state.level_won


## Whether an order of the player counts now: not while somebody else plays (WatchMode.gd).
func _commands() -> bool:
	return _playing() and not main.is_input_locked() and not main.watch.is_on()


# ------------------------------------------------------------------ map clicks

func tile_left(x: int, y: int) -> void:
	if not _commands():
		return
	var st := eng.state
	var occ: int = main.visible_occ(x, y)
	var pos := Vector2i(x, y)

	if map_view.dog_input_mode == "SPELL":
		aim_spell(x, y)
		return
	map_view.show_range([])

	if map_view.dog_input_mode in ["ATTACK", "MOVE"] and session.dog_selected_eid > 0 and map_view.dog_attackable.has(pos):
		map_view.dog_input_mode = "IDLE"
		attack(session.dog_selected_eid, int(map_view.dog_attackable[pos]))
		return

	# Any other cell ends the attack mode (MOD 26:0x13E4); for the own one ABFRAGEN asks first.
	if map_view.dog_input_mode == "ATTACK":
		if occ == session.dog_selected_eid and session.confirm_enabled:
			action_menu.open_choice("DEATH OR GLORY",
				["Fight", "Don't fight"] if is_english() else ["Kämpfen", "Nicht kämpfen"],
				["keep_attack", "end_attack"])
		else:
			end_attack_mode()
		return

	if map_view.dog_input_mode == "MOVE" and session.dog_selected_eid > 0 and occ == 0 and map_view.dog_reachable.has(pos):
		move(session.dog_selected_eid, x, y)
		return

	if occ > 0:
		var ent := st.get_entity(occ)
		var fac := int(st.get_owner_leader(ent).get("faction", 2))
		session.sel_tile = pos
		map_view.dog_input_mode = "IDLE"
		if fac == 0:
			session.dog_selected_eid = occ
			main.refresh()
			open_action_menu(occ)
		else:
			session.dog_selected_eid = -1
			main.refresh()
			if str(ent.get("kind", "")) == "lead":
				open_info_for(occ)
		return

	map_view.dog_input_mode = "IDLE"
	session.dog_selected_eid = -1
	session.sel_tile = pos
	main.refresh()


func tile_right(x: int, y: int) -> void:
	if main.watch.is_on():
		open_game_menu()
	if not _commands():
		return
	var pos := Vector2i(x, y)
	if map_view.dog_input_mode == "ATTACK":
		end_attack_mode()
	elif map_view.dog_input_mode != "IDLE":
		cancel_mode()
	elif session.dog_selected_eid > 0 and map_view.dog_attackable.has(pos):
		attack(session.dog_selected_eid, int(map_view.dog_attackable[pos]))
	elif map_view.has_range():
		cancel_mode()
	else:
		open_game_menu()


func end_attack_mode() -> void:
	eng.state.post_move_attack_eid = -1
	map_view.dog_input_mode = "IDLE"
	main.refresh()


## Leaves the attack, move or spell mode and the command-radius view.
func cancel_mode() -> void:
	eng.state.post_move_attack_eid = -1
	cancel_input()


## The player has not chosen anything any more; a figure that has walked can still attack.
func cancel_input() -> void:
	session.pending_spell.clear()
	map_view.reset_input_mode()
	main.refresh()


# ----------------------------------------------------------------- actions

## Moves a unit and shows its walk; what the move led to follows in _after_walk().
func move(eid: int, x: int, y: int) -> Dictionary:
	var before: Dictionary = eng.state.entities.duplicate(true)
	var area: Array = eng.move_area(eid)
	var res := eng.move_unit(eid, x, y)
	map_view.reset_input_mode()
	if not bool(res.get("ok", false)):
		session.message = str(res.get("error", "move failed"))
		main.refresh()
		return res
	sfx("click")
	main.replay.play_own_walk(eid, before.duplicate(true), res["path"], area, _after_walk.bind(eid, before, res))
	return res


## Shows the fight when the move triggered one ("auto_attack"), or offers the post-move attack.
func _after_walk(eid: int, before: Dictionary, res: Dictionary) -> void:
	var auto: Dictionary = res.get("auto_attack", {})
	if bool(auto.get("ok", false)):
		_show_battle(_pre_fight(before, int(auto["attacker_id"])), _pre_fight(before, int(auto["defender_id"])), auto)
	elif eng.state.post_move_attack_eid == eid and not eng.levels.ended():
		map_view.dog_input_mode = "ATTACK"
		session.message = "Attack? Select target (right-click = done)" if is_english() else "Angreifen? Ziel wählen (Rechtsklick = Beenden)"
	main.after_action()


## Entity as it stood before the fight, at its current tile when still alive.
func _pre_fight(before: Dictionary, eid: int) -> Dictionary:
	var e: Dictionary = (before.get(eid, {}) as Dictionary).duplicate(true)
	var cur := eng.state.get_entity(eid)
	if not e.is_empty() and not cur.is_empty():
		e["x"] = int(cur.get("x", e.get("x", -1)))
		e["y"] = int(cur.get("y", e.get("y", -1)))
	return e if not e.is_empty() else cur


func attack(att_id: int, def_id: int) -> Dictionary:
	var att_pre := eng.state.get_entity(att_id).duplicate(true)
	var def_pre := eng.state.get_entity(def_id).duplicate(true)
	var res := eng.attack(att_id, def_id)
	map_view.dog_input_mode = "IDLE"
	if not bool(res.get("ok", false)):
		session.message = str(res.get("error", "attack failed"))
		main.refresh()
		return res
	_show_battle(att_pre, def_pre, res)
	main.after_action()
	return res


func _show_battle(att_ent: Dictionary, def_ent: Dictionary, res: Dictionary) -> void:
	if battle.visible:
		battle.skip()
	battle.play(BattleReport.build(eng, att_ent, def_ent, res))


# ------------------------------------------------------------------ spells

## "Zaubern": the spell window with every spell the leader knows.
func open_spells(eid: int) -> void:
	var l := eng.state.get_entity(eid)
	var rows: Array = []
	for sid in range(eng.data.spells.size()):
		var max_st := eng.leader_spell_max_st(l, sid)
		if max_st > 0:
			var sp := eng.data.get_spell(sid)
			rows.append({"spell_id": sid, "name": str(sp["name"]), "max_st": max_st, "mp_cost": sp["mp_cost"]})
	spell_window.open_for(eid, str(l["portrait"]), int(l["mp"]), rows)


## A spell was chosen: the cells within the command radius light up for its centre (MOD 24:0x0210). Alle
## Heilen has its caster as the centre.
func begin_spell(caster_id: int, spell_id: int, st: int) -> void:
	session.dog_selected_eid = caster_id
	session.pending_spell = {"caster_id": caster_id, "spell_id": spell_id, "st": st}
	map_view.dog_input_mode = "SPELL"
	if int(eng.data.get_spell(spell_id)["target_mode"]) == eng.rules.TARGET_SELF:
		var caster := eng.state.get_entity(caster_id)
		_choose_centre(int(caster["x"]), int(caster["y"]))
	else:
		_choose_other_centre()


func _choose_other_centre() -> void:
	session.pending_spell.erase("x")
	map_view.show_range(eng.command_cells(eng.state.get_entity(int(session.pending_spell["caster_id"]))))
	hud.show_centred_line("Select the centre of the magic" if is_english() else "Zentrum der Magie wählen")


## A cell was clicked while a spell is aimed: the first click chooses the centre and lights the cells the
## spell strikes (MOD 24:0x0000), the next one, anywhere, opens the window "Magie" (MOD 06:0x2062). Cells
## the spell cannot have do nothing.
func aim_spell(x: int, y: int) -> void:
	var ps := session.pending_spell
	if ps.has("x"):
		action_menu.open_choice("Magic" if is_english() else "Magie",
			["Cast", "Another centre", "Cancel"] if is_english() else ["Ausführen", "Anderes Zentrum", "Abbrechen"],
			["cast_spell", "other_centre", "cancel_spell"])
	elif eng.rules.spell_target_error(eng.state.get_entity(int(ps["caster_id"])), int(ps["spell_id"]), x, y).is_empty():
		_choose_centre(x, y)


func _choose_centre(x: int, y: int) -> void:
	var ps := session.pending_spell
	ps["x"] = x
	ps["y"] = y
	session.sel_tile = Vector2i(x, y)
	map_view.sel_tile = session.sel_tile
	map_view.show_range(eng.spell_area(int(ps["spell_id"]), int(ps["st"]), x, y))
	hud.show_centred_line("Area of effect" if is_english() else "Wirkungsbereich")


func _cast_pending(x: int, y: int) -> void:
	var ps: Dictionary = session.pending_spell.duplicate()
	cast(int(ps["caster_id"]), int(ps["spell_id"]), int(ps["st"]), x, y)


func cast(caster_id: int, spell_id: int, st: int, x: int, y: int) -> Dictionary:
	var before: Dictionary = eng.state.entities.duplicate(true)
	var res := eng.cast_spell(caster_id, spell_id, st, x, y)
	session.pending_spell.clear()
	map_view.reset_input_mode()
	_show_result(before, res)
	return res


## Shows what a spell or a rest did, on the map as it was `before`, or why it was refused.
func _show_result(before: Dictionary, res: Dictionary) -> void:
	if bool(res["ok"]):
		map_view.replay_entities = before
		main.after_action()
	else:
		session.message = str(res["error"])
		main.refresh()


# --------------------------------------------------------------- promotion

## Opens the window of the waiting promotion. False when none waits.
func open_promotion() -> bool:
	var p := eng.pending_promotion()
	if p.is_empty():
		return false
	var options: Array = []
	for cid in p["classes"]:
		var cls := eng.data.get_promo_class(int(cid))
		options.append({"title": str(cls["title"]), "sprite": {"sheet": "ol", "row": Sprites.leader_row(cls)}})
	overlays.open_promotion(int(p["leader_id"]), str(p["name"]), options)
	return true


func promote(leader_id: int, branch: int) -> Dictionary:
	var res := eng.promote_leader(leader_id, branch)
	if bool(res["ok"]):
		overlays.hide_now()
		main.flow.campaign_sound("promotion")
		main.replay.after_promotion(res)
	return res


# ------------------------------------------------------------ other orders

func suspend(eid: int) -> Dictionary:
	var res := eng.suspend_unit(eid)
	map_view.dog_input_mode = "IDLE"
	main.after_action()
	return res


func set_tactic(lid: int, tac: int) -> Dictionary:
	var t := clampi(tac, 0, 2)
	var res := eng.set_tactic(lid, t)
	var le := eng.state.get_entity(lid)
	session.message = "%s: %s = %s" % [Loc.leader(str(le.get("name", ""))), Loc.ui("tactic"), Loc.tactic_name(t)]
	main.refresh()
	return res


func cycle_tactic() -> void:
	var lid := active_leader_id()
	if lid > 0:
		set_tactic(lid, (int(eng.state.get_entity(lid).get("tactic", 0)) + 1) % 3)


func rest_leader(lid: int) -> Dictionary:
	var before: Dictionary = eng.state.entities.duplicate(true)
	var res := eng.rest_leader(lid)
	_show_result(before, res)
	return res


func rest_all(lid: int) -> Dictionary:
	var before: Dictionary = eng.state.entities.duplicate(true)
	var res := eng.rest_all_units(lid)
	_show_result(before, res)
	return res


## "Runde beenden": with ABFRAGEN on the game asks first (MOD 06:0x22EC).
func request_end_turn() -> void:
	if not _playing() or main.is_input_locked():
		return
	if session.confirm_enabled:
		action_menu.open_choice("NEXT ROUND?" if is_english() else "NÄCHSTE RUNDE?",
			["Yes", "No"] if is_english() else ["Ja", "Nein"], ["end_turn_now", ""])
	else:
		main.replay.end_turn()


# ------------------------------------------------------------------- keys

## The keys that still work while somebody else plays: view, look, map and menus.
const WATCH_KEYS := [KEY_W, KEY_A, KEY_S, KEY_D, KEY_EQUAL, KEY_KP_ADD, KEY_MINUS, KEY_KP_SUBTRACT, KEY_M, KEY_H, KEY_K, KEY_F9, KEY_L,
	KEY_G, KEY_F10, KEY_ESCAPE]


func handle_key(event: InputEvent) -> void:
	var kb := event as InputEventKey
	if kb == null or not kb.pressed:
		return
	if session.flow_state != Session.FLOW_PLAY:
		return
	if main.is_input_locked():
		main.get_viewport().set_input_as_handled()
		return
	if main.watch.is_on() and not kb.keycode in WATCH_KEYS:
		return
	match kb.keycode:
		KEY_UP:
			move_cursor_by(0, -1)
		KEY_DOWN:
			move_cursor_by(0, 1)
		KEY_LEFT:
			move_cursor_by(-1, 0)
		KEY_RIGHT:
			move_cursor_by(1, 0)
		KEY_W:
			map_view.pan_by(Vector2(0, -map_view.pan_step()))
		KEY_S:
			map_view.pan_by(Vector2(0, map_view.pan_step()))
		KEY_A:
			map_view.pan_by(Vector2(-map_view.pan_step(), 0))
		KEY_D:
			map_view.pan_by(Vector2(map_view.pan_step(), 0))
		KEY_ENTER, KEY_KP_ENTER:
			if not kb.echo and session.sel_tile.x >= 0 and session.sel_tile.y >= 0:
				tile_left(session.sel_tile.x, session.sel_tile.y)
		KEY_SPACE, KEY_T:
			if not kb.echo:
				cycle_tactic()
		KEY_E:
			if not kb.echo:
				request_end_turn()
		KEY_EQUAL, KEY_KP_ADD:
			map_view.zoom_center(1.15)
		KEY_MINUS, KEY_KP_SUBTRACT:
			map_view.zoom_center(1.0 / 1.15)
		KEY_C:
			if session.dog_selected_eid > 0:
				var de := eng.state.get_entity(session.dog_selected_eid)
				if not de.is_empty():
					map_view.center_on(Vector2(int(de["x"]) + 0.5, int(de["y"]) + 0.5) * MapView.TILE)
		KEY_M, KEY_H, KEY_K:
			if not kb.echo:
				open_level_map()
		KEY_I, KEY_TAB:
			if not kb.echo and _leader_under_cursor() > 0:
				open_info_for(_leader_under_cursor())
		KEY_B:
			if not kb.echo:
				show_command_radius(main.visible_occ(session.sel_tile.x, session.sel_tile.y))
		KEY_R:
			if not kb.echo:
				var lid := active_leader_id()
				if lid > 0:
					rest_leader(lid)
		KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8:
			if not kb.echo:
				jump_to_leader(HERO_KEYS[kb.keycode - KEY_F1])
		KEY_F9, KEY_L:
			# The save menu waits until a pending move or spell target is chosen or cancelled.
			if not kb.echo and map_view.dog_input_mode in ["IDLE", "ATTACK"]:
				main.saveload.open_save_extras()
		KEY_G:
			if not kb.echo:
				main.toggle_graphics_mode()
		KEY_F10:
			if not kb.echo:
				open_game_menu()
		KEY_ESCAPE:
			if main.watch.is_on():
				open_game_menu()
			elif map_view.dog_input_mode != "IDLE" or map_view.has_range():
				cancel_mode()
			elif not kb.echo:
				# ESC on the idle map ends the player turn, as in the original.
				request_end_turn()


func move_cursor_by(dx: int, dy: int) -> void:
	var st := eng.state
	if session.sel_tile.x < 1 or session.sel_tile.y < 1:
		session.sel_tile = Vector2i(21, 36)
	session.sel_tile = Vector2i(clampi(session.sel_tile.x + dx, 1, st.map_w), clampi(session.sel_tile.y + dy, 1, st.map_h))
	if map_view.dog_input_mode == "IDLE":
		var occ: int = main.visible_occ(session.sel_tile.x, session.sel_tile.y)
		session.dog_selected_eid = occ if occ > 0 else -1
	map_view.sel_tile = session.sel_tile
	map_view.hover_tile = session.sel_tile
	map_view.center_on(Vector2(session.sel_tile.x + 0.5, session.sel_tile.y + 0.5) * MapView.TILE)
	main.refresh()


## F1..F8: the cursor on the hero, if it is on the map.
func jump_to_leader(hero: String) -> void:
	var e := eng.state.get_entity(int(eng.state.hero_ids_by_name.get(hero, -1)))
	if e.is_empty() or int(e["x"]) < 0:
		return
	session.dog_selected_eid = int(e["id"])
	session.sel_tile = Vector2i(int(e["x"]), int(e["y"]))
	map_view.center_on(Vector2(session.sel_tile.x + 0.5, session.sel_tile.y + 0.5) * MapView.TILE)
	main.refresh()


# ------------------------------------------------------------- action menu

## Saving, loading and the way back to the title: the HUD seal, F10 or the right button on the plain map.
func open_game_menu() -> void:
	if not _playing() or main.is_input_locked() or (map_view.dog_input_mode != "IDLE" and not main.watch.is_on()):
		return
	var lines := [["save_game", "Spiel speichern", "Save game"], ["load_game", "Spiel laden", "Load game"]]
	if main.view.is_available():
		lines.append(["graphics", GraphicsMode.label(false), GraphicsMode.label(true)])
	if main.view.is_on_stage():
		lines.append(["fights", GraphicsMode.fights_label(false), GraphicsMode.fights_label(true)])
	lines.append(["volume", "Lautstärke", "Volume"])
	if session.campaign.has_books():
		lines.append(["books", "Bücher", "Books"])
	lines.append(["watch", "Selbst spielen", "Play yourself"] if main.watch.is_on() else ["watch", "Der Computer spielt", "The computer plays"])
	if not main.watch.is_on() and main.model_service.settings.lack().is_empty():
		lines.append(["model", "Sprachmodell spielt", "Your model plays"])
	lines.append_array([["leave", "Hauptmenü", "Main menu"], ["", "Zurück", "Back"]])
	action_menu.open_choice("DEATH or GLORY", lines.map(func(line: Array) -> String: return line[2 if is_english() else 1]),
		lines.map(func(line: Array) -> String: return line[0]))


## How loud each part of what is heard is; an answer turns it a step down, and the question stays.
func open_volumes() -> void:
	var names := ["Music", "Sounds", "Surroundings", "Voices"] if is_english() else ["Musik", "Geräusche", "Umgebung", "Stimmen"]
	var parts := audio.parts()
	var labels := parts.map(func(part: String) -> String:
		var share := roundi(audio.volume(part) * 100.0)
		return "%s: %s" % [names[Volumes.PARTS.find(part)], "%d %%" % share if share > 0 else ("off" if is_english() else "aus")])
	action_menu.open_choice("VOLUME" if is_english() else "LAUTSTÄRKE", labels + ["Back" if is_english() else "Zurück"],
		parts.map(func(part: String) -> String: return "volume " + part) + [""])


func _turn_volume(part: String) -> void:
	audio.turn_volume(part)
	open_volumes()


## Leaving a battle asks first, because only a save keeps it.
func leave_to_title() -> void:
	if not _playing():
		main.flow.show_title()
		return
	action_menu.open_choice("Main menu?" if is_english() else "Hauptmenü?",
		["Save first", "Without saving", "Back"] if is_english() else ["Erst speichern", "Ohne Speichern", "Zurück"],
		["save_and_leave", "leave_now", ""])


func open_action_menu(eid: int) -> void:
	var ent := eng.state.get_entity(eid)
	if ent.is_empty():
		return
	var is_lead := str(ent.get("kind", "")) == "lead"
	var acted := int(ent.get("acted", 0)) != 0
	var can_move := not acted and not eng.reachable_cells(eid).is_empty()
	var can_atk := (not acted or eng.state.post_move_attack_eid == eid) and not eng.attackable_targets(eid).is_empty()
	var knows_spell := false
	for sid in range(eng.data.spells.size()):
		knows_spell = knows_spell or (is_lead and eng.leader_spell_max_st(ent, sid) > 0)
	action_menu.open_for_entity(eid, is_lead, can_move, can_atk, knows_spell and not acted, not acted, int(ent.get("tactic", 0)))


func action_chosen(act: String, payload: Dictionary) -> void:
	var eid := int(payload.get("entity_id", session.dog_selected_eid))
	match act:
		"move":
			session.dog_selected_eid = eid
			map_view.dog_input_mode = "MOVE"
			map_view.show_range(eng.move_area(eid))
			main.refresh()
		"attack":
			session.dog_selected_eid = eid
			map_view.dog_input_mode = "ATTACK"
			main.refresh()
		"suspend":
			suspend(eid)
		"rest":
			rest_leader(eid)
		"rest_all":
			rest_all(eid)
		"set_tactic":
			set_tactic(eid, int(payload.get("tactic", 0)))
		"info":
			open_info_for(eid)
		"lmap":
			open_level_map()
		"save_extras":
			main.saveload.open_save_extras()
		"save_game":
			main.saveload.open_save_list()
		"load_game":
			main.saveload.open_save_extras(1, "LOAD")
		"graphics":
			main.toggle_graphics_mode()
		"fights":
			main.toggle_battle_screen()
			open_game_menu()
		"volume":
			open_volumes()
		"volume music", "volume sounds", "volume land", "volume voices":
			_turn_volume(act.get_slice(" ", 1))
		"watch":
			main.toggle_watch()
		"model":
			main.start_model()
		"books":
			main.flow.open_books()
		"leave":
			leave_to_title()
		"save_and_leave":
			main.saveload.open_save_list(true)
		"leave_now":
			main.flow.show_title()
		"cmd_radius":
			show_command_radius(eid)
		"spells":
			open_spells(eid)
		"cast_spell":
			_cast_pending(int(session.pending_spell["x"]), int(session.pending_spell["y"]))
		"other_centre":
			_choose_other_centre()
		"cancel_spell":
			cancel_mode()
		"end_attack":
			end_attack_mode()
		"end_turn":
			request_end_turn()
		"end_turn_now":
			main.replay.end_turn()


## "Befehlsbereich" of any leader, also of an enemy.
func show_command_radius(eid: int) -> void:
	var l := eng.state.get_entity(eid)
	if str(l.get("kind", "")) == "lead":
		map_view.show_range(eng.command_cells(l))


# --------------------------------------------------------- leader screens

func active_leader_id() -> int:
	var st := eng.state
	if session.dog_selected_eid > 0:
		var e := st.get_entity(session.dog_selected_eid)
		if not e.is_empty():
			var own := st.get_owner_leader(e)
			if not own.is_empty() and int(own.get("faction", 2)) == 0:
				return int(own["id"])
	var lids: Array = main.player_leaders()
	return int(lids[0]) if not lids.is_empty() else -1


## Leader of the figure under the cursor, of any side, or -1.
func _leader_under_cursor() -> int:
	var occ: int = main.visible_occ(session.sel_tile.x, session.sel_tile.y)
	return int(eng.state.get_owner_leader(eng.state.get_entity(occ)).get("id", -1)) if occ > 0 else -1


## Values of the information screen.
func leader_dict(l: Dictionary) -> Dictionary:
	var out := {"gold": eng.state.gold, "soldiers": (l.get("unit_ids", []) as Array).size()}
	for key: String in ["name", "title", "portrait"]:
		out[key] = str(l[key])
	# The 3D view writes numbers into its page as they are, and a saved game can hold anything.
	for key: String in ["faction", "ap", "vp", "equip_ap_bonus", "equip_vp_bonus", "bw", "mp", "max_mp",
			"mv", "a_plus", "v_plus", "le", "xp", "xp_threshold", "rank"]:
		out[key] = int(l[key])
	var items_of: int = 2 if l.has("enemy_slot") else int(l["faction"])
	out["equip_names"] = [eng.data.equipment_name(int(l["equip_slots"][0]), items_of),
		eng.data.equipment_name(int(l["equip_slots"][1]), items_of)]
	return out


## Information on a leader; leaders without a text have no screen (MOD 16:0x00B2).
func open_info_for(eid: int) -> void:
	var l := eng.state.get_entity(eid)
	var id := int(l.get("info_text", -1))
	var text := StoryText.info(id, is_english())
	if not text.is_empty():
		overlays.open_info(leader_dict(l), text, Recordings.info(id))


func open_level_map() -> void:
	if session.flow_state == Session.FLOW_PLAY:
		overlays.open_level_map(eng, map_view.view_tiles())


## The level map closes on the part of the map its frame shows (MOD 06:0x039A).
func leave_level_map(center: Vector2) -> void:
	map_view.center_on(center * MapView.TILE)
	session.sel_tile = Vector2i(center)
	main.refresh()
