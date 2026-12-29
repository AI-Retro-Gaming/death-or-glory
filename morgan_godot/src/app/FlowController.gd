## Campaign flow around the battles, in the order of the original (MOD 17): title, campaign intro; for
## each mission the recruit window (ARK.RLC), the equipment (ASR.RLC), the chapter card, the briefing and
## the battle; after a victory the story and the next level of the campaign's list, at the end the
## ending; after a defeat the title. Sets session.flow_state (the
## FLOW_* states of Session.gd).
extends "res://src/app/AppPart.gd"

const StoryText := preload("res://src/core/StoryText.gd")
const Recordings := preload("res://src/core/Recordings.gd")
const Sprites := preload("res://src/ui/Sprites.gd")
const Campaign := preload("res://src/app/Campaign.gd")
const OwnPictures := preload("res://src/ui/OwnPictures.gd")
const LandSounds := preload("res://src/app/LandSounds.gd")

const MAX_UNITS := 8
## From the choice of the units to the battle; the battlefield is there already.
const BEFORE_BATTLE := [Session.FLOW_RECRUIT, Session.FLOW_EQUIP, Session.FLOW_CHAPTER, Session.FLOW_BRIEFING]

var _player_phase := true


## Switches to another campaign; only where no battle of the old one goes on.
func use_campaign(campaign: Campaign) -> void:
	session.campaign = campaign
	eng.data.use_campaign(campaign.doc)
	StoryText.campaign = campaign.doc
	OwnPictures.use(campaign.doc)
	audio.use(campaign.doc.get("audio", {}))
	Loc.campaign_names = campaign.doc.get("translations", {})
	title.show_campaign(campaign, session.campaigns.list().size() > 1)
	flow_changed()


## The title screen with the campaigns as they are now: in the browser the online editor changes them while the
## game runs. Not while a window is open or the dialogue before a new game goes on.
func refresh_title_campaigns() -> void:
	if session.flow_state != Session.FLOW_TITLE or title.in_dialogue() or overlays.is_open() or book.is_open() or main.about.is_open():
		return
	var list: Array = session.campaigns.list()
	var now: Campaign = null
	for c: Campaign in list:
		if c.id == session.campaign.id:
			now = c
	# The original is made anew for every list; a campaign that is gone stays chosen, as after a battle.
	if now != null and now != session.campaign and not now.is_original():
		use_campaign(now)
	elif title.has_choice() != (list.size() > 1):
		title.show_campaign(session.campaign, list.size() > 1)


## The choice on the title screen: the next campaign of the list.
func choose_next_campaign() -> void:
	var list: Array = session.campaigns.list()
	var ids: Array = list.map(func(c: Campaign) -> String: return c.id)
	title.set_error("")
	use_campaign(list[(ids.find(session.campaign.id) + 1) % list.size()])


## HUD only during play; title only on the title screen; music per state.
func flow_changed() -> void:
	hud.visible = session.flow_state == Session.FLOW_PLAY
	var land := LandSounds.around(eng) if session.flow_state in BEFORE_BATTLE or hud.visible else {}
	audio.expect_land(land)
	audio.show_land(land if hud.visible else {})
	title.visible = session.flow_state == Session.FLOW_TITLE
	main.show_watch()
	main.fit_window()
	if session.flow_state in [Session.FLOW_TITLE, Session.FLOW_INTRO, Session.FLOW_ENDING]:
		var pieces: Dictionary = session.campaign.doc.get("music", {})
		audio.play_track(int(pieces.get("ending" if session.flow_state == Session.FLOW_ENDING else "title", pieces.get("title", 0))))
	elif session.flow_state in BEFORE_BATTLE or hud.visible:
		play_phase_music(true)


## Music of a battle (main image, file 0x3FCC, 0x4392): track 2 in even and 4 in odd levels for the
## player, 1 and 3 while the computer moves. Own missions can have their own pair ("music"), also from an event on.
func play_phase_music(player_phase: bool) -> void:
	_player_phase = player_phase
	var level: int = eng.state.campaign_level()
	var odd: int = session.campaign.number_of(level) % 2
	var pieces: Dictionary = _mission().get("music", {})
	var pair: Array = [pieces.get("player", 2 + 2 * odd), pieces.get("computer", 1 + 2 * odd)]
	if not eng.state.music.is_empty():
		pair = eng.state.music
	audio.play_track(int(pair[0 if player_phase else 1]))
	audio.expect(int(pair[1 if player_phase else 0]))


## An event has changed the music.
func refresh_phase_music() -> void:
	play_phase_music(_player_phase)


func _mission() -> Dictionary:
	return eng.data.levels_by_id.get(eng.state.campaign_level(), {})


## The sound an own campaign has for a moment: "victory", "defeat", "reward", "treasure", "promotion".
func campaign_sound(moment: String) -> void:
	hear(moment, {"own": str(session.campaign.doc.get("sounds", {}).get(moment, ""))})


## Clears everything that belongs to the running mission's screen state.
func reset_session_ui() -> void:
	main.replay.reset()
	main.watch.forget()
	session.pending_spell.clear()
	map_view.reset_input_mode()
	if battle.visible:
		battle.skip()
	if action_menu.is_open():
		action_menu.close()
	if story.is_open():
		story.close_now()
	if spell_window.is_open():
		spell_window.close()
	book.hide_now()
	main.about.hide_now()
	overlays.hide_now()


func show_title() -> void:
	reset_session_ui()
	session.flow_state = Session.FLOW_TITLE
	main.watch.leave_game()
	title.set_error("")
	title.skip_to_menu()
	# A campaign file loaded during the battle counts from now on.
	var campaign: Campaign = session.campaigns.find(session.campaign.id)
	use_campaign(campaign if campaign != null else session.campaign)


## The books of the campaign to read, with the chapters of the missions reached so far.
func open_books() -> void:
	var reached: Array = session.campaign.level_ids.filter(func(level: int) -> bool:
		return FileAccess.file_exists(session.saves.level_path(session.campaign.id, level)))
	if FileAccess.file_exists(session.saves.won_path(session.campaign.id)):
		reached.append(StoryText.AFTER_THE_END)
	book.open(StoryText.books(is_english()), reached)


## A chapter an event of the mission opens, 1 being the first; false when there is no such chapter.
func open_book_chapter(key: String, chapter: int) -> bool:
	var books := StoryText.books(is_english())
	for i in books.size():
		if books[i]["key"] == key and chapter <= books[i]["chapters"].size():
			book.open_chapter(books, i, chapter - 1)
			return true
	return false


# ------------------------------------------------------------ before a mission

## New game: the first campaign level with the starting gold.
func new_campaign() -> Dictionary:
	var res := _prepare(session.campaign.first_level(), false)
	if not bool(res["ok"]):
		return res
	var intro := StoryText.intro(is_english())
	if intro.is_empty():
		muster()
	else:
		session.flow_state = Session.FLOW_INTRO
		story.open_intro(intro["title"], intro["text"], intro["background"])
		flow_changed()
	return {"ok": true, "level": eng.state.level, "flow": session.flow_state}


## Any level from its recruit window on: with fresh heroes and the starting gold, or with `carry` with
## the heroes and the gold of the running game.
func start_mission(level: int, carry: bool = false) -> Dictionary:
	var res := _prepare(level, carry)
	if not bool(res["ok"]):
		return res
	muster()
	return {"ok": true, "level": eng.state.level, "flow": session.flow_state}


## A mission as if its party came from earlier ones (test play of the editor): {"level", "gold",
## "heroes": {key: {"class", "xp", "items", "dead"}}}.
func start_with_party(party: Dictionary) -> Dictionary:
	eng.set_party(party, session.game_seed)
	return start_mission(int(party["level"]), true)


## After the story of a victory: the next level, with the notice that its chapter is saved (MOD 29:0x0000).
func next_mission() -> void:
	var res := _prepare(session.campaign.next_level(eng.state.campaign_level()), true)
	if not bool(res["ok"]):
		return
	if not bool(res["saved"]):
		muster()
		return
	session.flow_state = Session.FLOW_SAVED
	story.open_saved()
	flow_changed()


## A game that has just been loaded goes on after a word to the player.
func resume_after(notice: String) -> void:
	session.flow_state = Session.FLOW_NOTICE
	story.open_notice(notice)
	flow_changed()


## Prepares the level in the engine and writes the chapter save (MOD 10:0x1A4A
## writes it before the recruit window); "saved" tells whether that worked.
func _prepare(level: int, carry: bool) -> Dictionary:
	reset_session_ui()
	var res := eng.prepare_level(level, session.game_seed, carry, session.campaign.starting_gold)
	if not bool(res["ok"]):
		show_title()
		title.set_error(str(res["error"]))
		return res
	session.won_before = carry
	res["saved"] = main.saveload.write_level_start()
	return res


## Goes on from the state as a mission was prepared: recruit window and equipment, or, in a mission
## nobody recruits for (12), its chapter card.
func muster() -> void:
	if eng.state.recruiters.is_empty():
		open_chapter_card()
	else:
		open_recruit()


func open_recruit() -> void:
	session.flow_state = Session.FLOW_RECRUIT
	story.open_recruit(eng.state.gold, recruit_rows())
	flow_changed()


func open_equipment() -> void:
	session.flow_state = Session.FLOW_EQUIP
	show_equipment(int(eng.state.recruiters[0]))
	flow_changed()


func open_chapter_card() -> void:
	var card: Array = StoryText.chapter_card(eng.state.campaign_level(), is_english())
	if card.is_empty():
		open_briefing()
		return
	session.flow_state = Session.FLOW_CHAPTER
	story.open_chapter_card(session.campaign.number_of(eng.state.campaign_level()), card, Recordings.chapter_card(eng.state.campaign_level()))
	flow_changed()


func open_briefing() -> void:
	var level := eng.state.campaign_level()
	session.flow_state = Session.FLOW_BRIEFING
	story.open_briefing(StoryText.briefing(level, is_english()), str(_mission().get("briefing", {}).get("picture", "rab")), Recordings.briefing(level))
	flow_changed()


# -------------------------------------------------------------------- battle

## The battle begins: heroes and enemies on the map, opening dialogues, "Runde 1".
func begin_play() -> void:
	story.close_now()
	if eng.state.mustering:
		eng.deploy_level(session.won_before)
	session.flow_state = Session.FLOW_PLAY
	session.message = ""
	_focus_party()
	flow_changed()
	main.replay.play_events(true)


func _focus_party() -> void:
	main.replay.reset()
	main.replay.show_map()


## Shows a loaded game: the screens before the mission, or the running battle.
func resume() -> void:
	reset_session_ui()
	if eng.state.mustering:
		muster()
		return
	session.flow_state = Session.FLOW_PLAY
	_focus_party()
	flow_changed()
	main.replay.play_events()


## The battle is decided: the story of the mission; after the last one the ending follows.
func on_victory() -> void:
	campaign_sound("victory")
	var pages: Array = StoryText.prologue_pages(eng.state.campaign_level(), is_english())
	if pages.is_empty():
		if _is_last_mission():
			open_ending()
			return
		pages = ["The battle is won. The journey through Morgan continues." if is_english() else "Die Schlacht ist gewonnen! Weiter geht die Reise durch Morgan."]
	session.flow_state = Session.FLOW_PROLOGUE
	story.open_prologue(pages, str(_mission().get("story", {}).get("picture", "skelett")), Recordings.prologue(eng.state.campaign_level()))
	flow_changed()
	_play_after_music("after")


func _is_last_mission() -> bool:
	return session.campaign.next_level(eng.state.campaign_level()) < 0


func open_ending() -> void:
	session.flow_state = Session.FLOW_ENDING
	session.saves.note_won(session.campaign.id)
	var speeches := StoryText.ending(is_english())
	if speeches.is_empty():
		story.open_prologue(["%s\n\n%s" % [session.campaign.name(is_english()), "The campaign is complete!" if is_english() else "Die Kampagne ist vollendet!"]])
	else:
		var ending: Variant = session.campaign.doc.get("ending", "original")
		story.open_ending(speeches, not ending is Dictionary or bool(ending.get("sword", true)), range(speeches.size()).map(Recordings.ending))
	flow_changed()


func on_defeat() -> void:
	campaign_sound("defeat")
	session.flow_state = Session.FLOW_DEFEAT
	var text := str(eng.state.defeat_text.get("en" if is_english() else "de", ""))
	if text.is_empty():
		text = str(eng.state.defeat_text.get("de", ""))
	if text.is_empty():
		text = "The battle is lost." if is_english() else "Die Schlacht ist verloren."
	story.open_defeat(text)
	flow_changed()
	_play_after_music("defeat")


## The piece an own mission has for its story ("after") or its defeat; otherwise the music goes on.
func _play_after_music(moment: String) -> void:
	var pieces: Dictionary = _mission().get("music", {})
	if pieces.has(moment):
		audio.play_track(int(pieces[moment]))


# --------------------------------------------------------------- story windows

func advance_story() -> Dictionary:
	if not story.is_open():
		return {"ok": false, "error": "no story window open"}
	var r := story.advance()
	if bool(r["done"]):
		_story_finished()
	r["flow"] = session.flow_state
	sfx("page")
	return r


func _story_finished() -> void:
	match session.flow_state:
		Session.FLOW_INTRO:
			muster()
		Session.FLOW_RECRUIT:
			open_equipment()
		Session.FLOW_CHAPTER:
			open_briefing()
		Session.FLOW_BRIEFING:
			begin_play()
		Session.FLOW_PROLOGUE:
			if _is_last_mission():
				open_ending()
			else:
				next_mission()
		Session.FLOW_SAVED:
			muster()
		Session.FLOW_NOTICE:
			resume()
		Session.FLOW_DEFEAT, Session.FLOW_ENDING:
			show_title()


# ------------------------------------------------------ recruiting and equipment

## Recruit window rows: one per hero who recruits, with the unit types of the hero's class.
func recruit_rows() -> Array:
	var out: Array = []
	for hid_v in eng.state.recruiters:
		var l := eng.state.get_entity(int(hid_v))
		var opts: Array = []
		for rt_v in l.get("recruit_types", []):
			var ru := eng.data.get_recruit_unit(int(rt_v))
			if not ru.is_empty():
				opts.append({"type": int(rt_v), "name": str(ru["name"]), "ap": int(ru["ap"]), "vp": int(ru["vp"]),
					"bw": int(ru["bw"]), "cost": int(ru["gold_cost"]), "sprite": {"sheet": "oa", "row": int(ru["sprite_id"])}})
		var count: int = (l["unit_ids"] as Array).size()
		out.append({"id": int(hid_v), "name": str(l["name"]), "sprite": Sprites.figure(l, l),
			"soldiers": count, "max_soldiers": MAX_UNITS,
			"type": eng.rules.squad_unit_type(l) if count > 0 else -1, "options": opts})
	return out


func do_recruit(hid: int, unit_type_id: int, count: int) -> Dictionary:
	if session.flow_state != Session.FLOW_RECRUIT:
		return {"ok": false, "error": "no recruit window open (between missions only)"}
	# The window offers each hero only his own unit types.
	var row: Array = recruit_rows().filter(func(r: Dictionary) -> bool: return int(r["id"]) == hid)
	if row.is_empty():
		return {"ok": false, "error": "Leader %d does not recruit here; the recruit window lists the leaders who do" % hid}
	var selling_own := count < 0 and int(row[0]["type"]) == unit_type_id
	if not selling_own and not (row[0]["options"] as Array).any(func(o: Dictionary) -> bool: return int(o["type"]) == unit_type_id):
		return {"ok": false, "error": "%s cannot recruit unit type %d; his types: %s" % [row[0]["name"], unit_type_id,
			", ".join((row[0]["options"] as Array).map(func(o: Dictionary) -> String: return "%d %s" % [o["type"], o["name"]]))]}
	var res := eng.recruit_units(hid, unit_type_id, count)
	if not bool(res.get("ok", false)):
		return res
	sfx("recruit")
	story.refresh_recruit(eng.state.gold, recruit_rows())
	return res


## Equipment screen with hero `hid` selected.
func show_equipment(hid: int) -> void:
	var heroes: Array = []
	for h in eng.state.recruiters:
		var l := eng.state.get_entity(int(h))
		heroes.append({"id": int(h), "name": str(l["name"]), "title": str(l["title"]),
			"sprite": Sprites.figure(l, l), "equip_slots": l["equip_slots"]})
	overlays.open_equip(hid, heroes, eng.state.party_bag)


## Equipment screen swap: the slot (0..2) trades with the item in the hand at `bag_idx`; with an empty
## hand its item goes into the hand.
func equip_swap(hid: int, slot: int, bag_idx: int) -> Dictionary:
	if session.flow_state != Session.FLOW_EQUIP:
		return {"ok": false, "error": "no equipment screen open (between missions only)"}
	var r := eng.equip_from_bag(hid, slot, bag_idx if bag_idx < eng.state.party_bag.size() else -1)
	if bool(r["ok"]):
		sfx("equip")
		show_equipment(hid)
	return r
