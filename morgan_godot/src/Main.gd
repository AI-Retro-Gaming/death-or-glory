## Game root: builds the UI nodes, owns the DogEngine and the session state
## (src/app/Session.gd), keeps the helpers the parts share (refresh,
## after_action, check_end, ...) and routes UI signals to the app parts in src/app/:
##   FlowController  title, campaign flow, story windows, recruiting, equipment
##   TurnReplay      end of turn; plays the engine's events (turn, dialogues, deaths, rewards)
##   PlayInput       map clicks, keys, action menu, attacks, spells, promotions, tactics, rest
##   SaveLoad        save slots, chapter saves
##   AgentBridge     HTTP agent API (AgentAPI.gd) actions routed through the same paths as the UI
##   Observer        what the player sees and may do, as data
##   ViewLink        the 3D view of a battle
##   Reader          the texts on screen are read aloud
##   WatchMode       somebody else plays (src/play/) and the player watches
extends Node

const Session := preload("res://src/app/Session.gd")
const CampaignLibrary := preload("res://src/app/CampaignLibrary.gd")
const Campaign := preload("res://src/app/Campaign.gd")
const SaveGames := preload("res://src/app/SaveGames.gd")
const AgentAPI := preload("res://src/app/AgentAPI.gd")
const AgentPage := preload("res://src/app/AgentPage.gd")
const AgentObject := preload("res://src/app/AgentObject.gd")
const AgentPlay := preload("res://src/app/AgentPlay.gd")
const AgentAdvice := preload("res://src/app/AgentAdvice.gd")
const BrowserStore := preload("res://src/app/BrowserStore.gd")
const EventTrace := preload("res://src/app/EventTrace.gd")
const GraphicsMode := preload("res://src/ui/GraphicsMode.gd")
const ScreenArea := preload("res://src/ui/ScreenArea.gd")
const FlowControllerScript := preload("res://src/app/FlowController.gd")
const TurnReplayScript := preload("res://src/app/TurnReplay.gd")
const PlayInputScript := preload("res://src/app/PlayInput.gd")
const SaveLoadScript := preload("res://src/app/SaveLoad.gd")
const AgentBridgeScript := preload("res://src/app/AgentBridge.gd")
const ObserverScript := preload("res://src/app/Observer.gd")
const ViewLinkScript := preload("res://src/app/ViewLink.gd")
const WatchModeScript := preload("res://src/app/WatchMode.gd")
const ReaderScript := preload("res://src/app/Reader.gd")
const ModelService := preload("res://src/model/ModelService.gd")
const ModelSettings := preload("res://src/model/ModelSettings.gd")
const ModelChat := preload("res://src/model/Chat.gd")
const ModelMemory := preload("res://src/model/Memory.gd")
const ViewPage := preload("res://src/app/ViewPage.gd")

const AGENT_API_PORT := 7778
## Set to false before the node enters the tree to keep the HTTP agent API closed (tests).
var start_agent_api := true
## Directory for save files; tests point it at a scratch folder.
var save_dir := "user://"

var session := Session.new()
var dog_engine: DogEngine = null
var dog_api: AgentAPI = null
var map_view: MapView = null
var hud: HUD = null
var battle: BattleScene = null
var story: StoryWindows = null
var title: TitleScreen = null
var overlays: DosOverlays = null
var action_menu: DosActionMenu = null
var spell_window: SpellWindow = null
var book: BookWindow = null
var about: AboutWindow = null
var model_window: ModelWindow = null
var chat_window: ChatWindow = null
var watch_bar: WatchBar = null
var audio_buttons: AudioButtons = null
var pause_sign: PauseSign = null
var audio: AudioFX = null
var screen_area: ScreenArea = null

var flow: FlowControllerScript = null
var replay: TurnReplayScript = null
var play_input: PlayInputScript = null
var saveload: SaveLoadScript = null
var bridge: AgentBridgeScript = null
## For the agent API, too: the questions to an assistant program, and the advice of the built-in player.
var agent_play: AgentPlay = null
var agent_advice: AgentAdvice = null
var observer: ObserverScript = null
var view: ViewLinkScript = null
var watch: WatchModeScript = null
## Asks the player's language model, when one plays; what it and the person who watches say to each other, and what it has
## learned.
var model_service: ModelService = null
var model_chat := ModelChat.new()
var model_memory := ModelMemory.new()
var reader: ReaderScript = null
## Only in a test play of the editor.
var trace: EventTrace = null


func _ready() -> void:
	# Integer pixel upscale: render target 960x720 = DOS 480x360 x2; the OS window
	# is 1920x1440 (x4) where the screen allows it. Windowed only. In a browser the page sets the size.
	if DisplayServer.get_name() != "headless" and not OS.has_feature("web"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		var base := Vector2i(960, 720)
		var usable := DisplayServer.screen_get_usable_rect().size
		var s := 2
		while s > 1 and (base.x * s > usable.x or base.y * s > usable.y):
			s -= 1
		if DisplayServer.window_get_size() != base * s:
			DisplayServer.window_set_size(base * s)

	dog_engine = DogEngine.new()
	dog_engine.init_data()

	map_view = _add(MapView.new(), "MapView")
	hud = _add(HUD.new(), "HUD")
	battle = _add(BattleScene.new(), "BattleScene")
	story = _add(StoryWindows.new(), "StoryWindows")
	action_menu = _add(DosActionMenu.new(), "DosActionMenu")
	spell_window = _add(SpellWindow.new(), "SpellWindow")
	title = _add(TitleScreen.new(), "TitleScreen")
	overlays = _add(DosOverlays.new(), "DosOverlays")
	overlays.data = dog_engine.data
	book = _add(BookWindow.new(), "BookWindow")
	about = _add(AboutWindow.new(), "AboutWindow")
	var model_settings := ModelSettings.new()
	model_settings.read(save_dir)
	model_memory.read(save_dir)
	model_window = _add(ModelWindow.new(model_settings), "ModelWindow")
	model_service = _add(ModelService.new(model_settings), "ModelService")
	watch_bar = _add(WatchBar.new(), "WatchBar")
	chat_window = _add(ChatWindow.new(model_chat, model_memory), "ChatWindow")
	audio_buttons = _add(AudioButtons.new(), "AudioButtons")
	audio = _add(AudioFX.new(), "Audio")
	audio.read_switches(save_dir)
	_show_audio()
	pause_sign = _add(PauseSign.new(), "PauseSign")
	screen_area = _add(ScreenArea.new(), "ScreenArea")

	session.campaigns.dir = save_dir.path_join("campaigns")
	session.saves = SaveGames.new()
	session.saves.dir = save_dir
	flow = FlowControllerScript.new()
	replay = TurnReplayScript.new()
	play_input = PlayInputScript.new()
	saveload = SaveLoadScript.new()
	bridge = AgentBridgeScript.new()
	agent_play = AgentPlay.new()
	agent_advice = AgentAdvice.new()
	observer = ObserverScript.new()
	view = ViewLinkScript.new()
	watch = WatchModeScript.new()
	reader = ReaderScript.new()
	for part in [flow, replay, play_input, saveload, bridge, agent_play, agent_advice, observer, view, watch, reader]:
		part.bind(self, session)
	view.open(ViewPage.join(view.receive))
	title.offers_looks = view.is_available()
	GraphicsMode.read(save_dir, view.is_available())
	show_graphics_mode()
	replay.create_timers()
	replay.event_played.connect(bridge.note_event)
	flow.use_campaign(Campaign.new())

	_connect_signals()

	if start_agent_api and (OS.has_feature("web") or _agent_api_allowed()):
		_open_agent_api()

	_watch_campaigns()
	var lvl := user_arg("start-level").to_int()
	var test_play := user_arg("test-play")
	if not test_play.is_empty():
		_start_test_play(test_play)
	elif BrowserStore.is_test_play():
		BrowserStore.read_test_play(_start_web_test_play)
	elif lvl > 0:
		flow.start_mission(lvl)
	else:
		flow.show_title()
		title.replay_intro()


func show_graphics_mode() -> void:
	Loc.is_corrected = GraphicsMode.is_modern()
	GraphicsMode.show(get_window(), [map_view, hud, battle, story, action_menu, spell_window, title, overlays, book, about, model_window, watch_bar, chat_window, audio_buttons, pause_sign])
	fit_window()
	audio.use_new_music(GraphicsMode.is_modern())
	audio.use_new_sounds(GraphicsMode.is_modern())
	audio.use_speech(GraphicsMode.is_modern())


## The title screen of the modern look fills the window at any shape; all other screens keep that of the original.
func fit_window() -> void:
	screen_area.use(GraphicsMode.is_modern() and session.flow_state == Session.FLOW_TITLE)


## The other look of the game; the choice is kept.
func toggle_graphics_mode() -> void:
	GraphicsMode.change(view.is_available())
	GraphicsMode.write(save_dir)
	show_graphics_mode()


## The 3D view shows fights on a battle screen, or on the map.
func toggle_battle_screen() -> void:
	GraphicsMode.has_battle_screen = not GraphicsMode.has_battle_screen
	GraphicsMode.write(save_dir)


## The computer plays on, or the player takes over.
func toggle_watch() -> void:
	if watch.is_on():
		watch.stop()
	else:
		watch.start()


## A language model plays on, as it has been set up in its window.
func start_model() -> void:
	watch.start_model(model_service, model_service.settings.advice)


## The person who watches wants to talk to the language model that plays, or has seen enough of the talk.
func toggle_talk() -> void:
	if watch.info()["talks"]:
		chat_window.toggle()


func say_to_model(text: String) -> void:
	if watch.info()["talks"]:
		model_chat.say(text)


func _show_audio() -> void:
	audio_buttons.show_state(audio.music_enabled, audio.sound_enabled)


func show_watch() -> void:
	watch_bar.show_info(watch.info(), watch.is_in_game(), chat_window.has_news)
	chat_window.show_info(watch.info())
	battle.speed = watch.speed()


## The campaigns of the title screen follow the online editor (BrowserStore.gd) and the files of the game's folder,
## whenever the game's tab or window comes back to the front.
func _watch_campaigns() -> void:
	BrowserStore.follow(func() -> void: flow.refresh_title_campaigns())


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		rest(false)
		if flow != null:
			flow.refresh_title_campaigns()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		# The 3D view takes the focus from the game's canvas and tells itself when the player leaves.
		if view == null or not view.is_on_stage():
			rest(true)


## While another window or browser tab has the focus the game stands still: no turn goes on, no sound plays and nothing
## is drawn but a last picture that says so. While a program plays through the HTTP API (AgentAPI.gd) it goes on.
func rest(on: bool) -> void:
	if on and dog_api != null and dog_api.in_use:
		return
	get_tree().paused = on
	pause_sign.visible = on
	if on and RenderingServer.render_loop_enabled:
		await RenderingServer.frame_post_draw
	draw_or_not()


## Nothing is drawn while the game stands still or the 3D view is on screen.
func draw_or_not() -> void:
	RenderingServer.render_loop_enabled = not get_tree().paused and not (view != null and view.is_on_stage())


## In a browser scripts of the page can use it and, if the address asks for that, programs through the page's server.
func _open_agent_api() -> void:
	dog_api = AgentAPI.new()
	dog_api.app = bridge
	dog_api.process_mode = Node.PROCESS_MODE_ALWAYS
	dog_api.called.connect(func() -> void: rest(false))
	_add(dog_api, "AgentAPI")
	if not OS.has_feature("web"):
		var port := user_arg("agent-port").to_int()
		dog_api.setup(bridge, port if port > 0 else AGENT_API_PORT)
		return
	(_add(AgentObject.new(), "AgentObject") as AgentObject).setup(dog_api)
	if AgentPage.is_wanted():
		(_add(AgentPage.new(), "AgentPage") as AgentPage).setup(dog_api)


func _add(n: Node, n_name: String) -> Node:
	n.name = n_name
	add_child(n)
	return n


## The HTTP agent API runs in debug builds or when started with --agent-api; --agent-port=N moves it off 7778.
func _agent_api_allowed() -> bool:
	if OS.is_debug_build():
		return true
	return OS.get_cmdline_user_args().has("--agent-api") or OS.get_cmdline_args().has("--agent-api")


## Value of the user argument `--NAME=VALUE` (after `--`): start-level=N begins with a mission of the original,
## test-play=FILE as the file says (_start_test_play). "" without it.
static func user_arg(arg: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % arg):
			return a.substr(arg.length() + 3)
	return ""


## Test play from the editor: {"campaign": path of its file, "level"[, "gold", "heroes"]}, see
## FlowController.start_with_party.
func _start_test_play(path: String) -> void:
	var play: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var campaign: Campaign = CampaignLibrary.read(str(play["campaign"])) if play is Dictionary and play.has("campaign") else null
	test_play_with(campaign, play if play is Dictionary else {}, path, EventTrace.to_file(path.get_base_dir().path_join("trace.jsonl")))


## Test play from the online editor (index.html?test-play=RUN): the same, with the bytes of a .dogcampaign as campaign
## (BrowserStore.gd).
func _start_web_test_play(play: Dictionary) -> void:
	var doc := CampaignLibrary.parse(play.get("campaign", PackedByteArray()))
	test_play_with(null if not CampaignLibrary.check(doc).is_empty() else Campaign.new(doc), play, "Morgan Studio", BrowserStore.tell_editor)


## `tell` gets what the events of the missions do, line by line (EventTrace.gd).
func test_play_with(campaign: Campaign, play: Dictionary, source: String, tell := Callable()) -> void:
	if campaign == null or not play.has("level"):
		flow.show_title()
		title.set_error(("Test play: no usable campaign from %s" if Loc.is_english() else "Testspiel: keine brauchbare Kampagne aus %s") % source)
		return
	# The player's own saves stay as they are.
	session.saves.dir = save_dir.path_join("test_play")
	flow.use_campaign(campaign)
	if tell.is_valid():
		trace = EventTrace.new(dog_engine, tell, str(play.get("run", "")))
	flow.start_with_party(play)


func _connect_signals() -> void:
	var windows: Array = [overlays, book, about, model_window]
	for window: Control in windows:
		window.visibility_changed.connect(func() -> void: title.is_covered = windows.any(func(one: Control) -> bool: return one.visible))
	screen_area.changed.connect(func(area: Rect2) -> void:
		for part: Control in [title, about, model_window, audio_buttons]:
			part.set("area", area))
	map_view.tile_left.connect(func(x: int, y: int) -> void: play_input.tile_left(x, y))
	map_view.tile_right.connect(func(x: int, y: int) -> void: play_input.tile_right(x, y))
	hud.seal_pressed.connect(func() -> void: play_input.open_game_menu())
	overlays.equip_swap_requested.connect(func(lid: int, slot: int, bag_idx: int) -> void: flow.equip_swap(lid, slot, bag_idx))
	overlays.equip_hero_switch_requested.connect(func(hid: int) -> void: flow.show_equipment(hid))
	overlays.closed.connect(_on_window_closed)
	book.closed.connect(_on_window_closed)
	about.closed.connect(_on_window_closed)
	model_window.closed.connect(func() -> void:
		model_service.settings.write(save_dir)
		_on_window_closed())
	model_window.memory_requested.connect(func() -> void: chat_window.open(true))
	model_window.play_requested.connect(func() -> void:
		model_service.settings.write(save_dir)
		start_model())
	book.page_turned.connect(func() -> void: audio.play("page"))
	overlays.dialogue_next_requested.connect(func() -> void: replay.advance_dialogue())
	overlays.promote_requested.connect(func(lid: int, branch: int) -> void: play_input.promote(lid, branch))
	overlays.level_map_left.connect(func(center: Vector2) -> void: play_input.leave_level_map(center))
	overlays.save_slot_requested.connect(func(idx: int) -> void: saveload.save_chosen(idx))
	overlays.load_slot_requested.connect(func(idx: int) -> void: saveload.load_slot(idx))
	overlays.save_file_requested.connect(func() -> void: saveload.save_to_file())
	overlays.load_file_requested.connect(func() -> void: saveload.load_from_file())
	overlays.load_chapter_requested.connect(func(lvl: int) -> void: saveload.load_level_start(lvl))
	overlays.music_toggled.connect(func(en: bool) -> void: audio.set_music(en))
	overlays.confirm_toggled.connect(func(en: bool) -> void: session.confirm_enabled = en)
	overlays.quit_to_title_requested.connect(func() -> void: play_input.leave_to_title())
	battle.finished.connect(func() -> void: replay.on_battle_finished())
	battle.heard.connect(func(cue: Dictionary) -> void: audio.hear(cue))
	action_menu.action_chosen.connect(func(act: String, payload: Dictionary) -> void: play_input.action_chosen(act, payload))
	action_menu.banner_dismissed.connect(func() -> void:
		if session.flow_state == Session.FLOW_PLAY:
			refresh()
			replay.on_window_closed())
	action_menu.cancelled.connect(func() -> void: refresh())
	spell_window.spell_chosen.connect(func(caster_id: int, spell_id: int, st: int) -> void: play_input.begin_spell(caster_id, spell_id, st))
	spell_window.cancelled.connect(func() -> void: refresh())
	story.progress.connect(func() -> void: flow.advance_story())
	story.recruit_requested.connect(func(lid: int, unit_type_id: int, n: int) -> void: flow.do_recruit(lid, unit_type_id, n))
	title.new_requested.connect(func() -> void:
		audio.play("click")
		session.game_seed = int(Time.get_unix_time_from_system())
		flow.new_campaign())
	title.next_campaign_requested.connect(func() -> void:
		audio.play("click")
		flow.choose_next_campaign())
	title.graphics_toggled.connect(toggle_graphics_mode)
	title.watch_requested.connect(func() -> void:
		audio.play("click")
		watch.start())
	audio.switched.connect(func() -> void:
		audio.write_switches(save_dir)
		_show_audio())
	audio_buttons.music_pressed.connect(func() -> void: audio.set_music(not audio.music_enabled))
	audio_buttons.sound_pressed.connect(func() -> void: audio.set_sound(not audio.sound_enabled))
	watch.changed.connect(show_watch)
	watch_bar.pause_pressed.connect(func() -> void: watch.pause(not watch.info()["paused"]))
	watch_bar.speed_pressed.connect(func() -> void: watch.next_speed())
	watch_bar.stop_pressed.connect(func() -> void: watch.stop())
	watch_bar.talk_pressed.connect(toggle_talk)
	chat_window.news_changed.connect(show_watch)
	chat_window.said.connect(say_to_model)
	title.books_requested.connect(func() -> void: flow.open_books())
	title.about_requested.connect(func() -> void:
		audio.play("click")
		about.open())
	title.model_requested.connect(func() -> void:
		audio.play("click")
		model_window.open())
	title.open_load_menu_requested.connect(func() -> void:
		audio.play("click")
		saveload.open_save_extras(1, "LOAD"))


func _process(dt: float) -> void:
	view.process(dt)
	replay.process(dt * watch.speed())
	watch.process(dt)
	reader.process()


func _unhandled_input(event: InputEvent) -> void:
	play_input.handle_key(event)


# ------------------------------------------------------------- shared helpers

## Redraws map selection/targets and the bottom HUD from the engine state.
func refresh() -> void:
	var st := dog_engine.state
	map_view.dog_selected_eid = session.dog_selected_eid
	map_view.sel_tile = session.sel_tile
	map_view.dog_reachable.clear()
	map_view.dog_attackable.clear()
	if session.dog_selected_eid > 0 and not st.game_over and not st.level_won:
		var ent := st.get_entity(session.dog_selected_eid)
		if ent.is_empty() or int(ent.get("le", 0)) <= 0:
			session.dog_selected_eid = -1
		else:
			var fac := int(st.get_owner_leader(ent).get("faction", 2))
			var can_post_atk := st.post_move_attack_eid == session.dog_selected_eid
			if fac == 0 and int(ent.get("acted", 0)) == 0:
				for c in dog_engine.reachable_cells(session.dog_selected_eid):
					map_view.dog_reachable[c] = true
			if fac == 0 and (int(ent.get("acted", 0)) == 0 or can_post_atk):
				for tid in dog_engine.attackable_targets(session.dog_selected_eid):
					var te := st.get_entity(int(tid))
					if not te.is_empty():
						map_view.dog_attackable[Vector2i(int(te["x"]), int(te["y"]))] = int(tid)
	hud.set_round_phase_gold(st.round_num, dog_engine.levels.last_round(), "PLAYER", st.gold)
	var cursor_occ := visible_occ(session.sel_tile.x, session.sel_tile.y) if (session.sel_tile.x >= 0 and session.sel_tile.y >= 0) else 0
	if cursor_occ > 0:
		hud.set_dog_selected(dog_engine, cursor_occ)
	elif session.sel_tile.x >= 0 and session.sel_tile.y >= 0:
		hud.set_dog_tile(dog_engine, session.sel_tile.x, session.sel_tile.y)
	elif session.dog_selected_eid > 0:
		hud.set_dog_selected(dog_engine, session.dog_selected_eid)
	hud.message(session.message)
	var leader := st.get_entity(cursor_occ)
	if str(leader.get("kind", "")) == "lead":
		map_view.show_command(dog_engine.command_cells(leader), int(leader["faction"]))
	else:
		map_view.show_command([], 0)
	map_view.refresh()


## Figure on (x, y) as the player sees it: 0 on fogged cells.
func visible_occ(x: int, y: int) -> int:
	var st := dog_engine.state
	return 0 if st.is_fogged(x, y) else st.figure_at(x, y)


## Living faction-0 leaders on the map: the heroes in hero order, then other
## player-controlled leaders (Bardolo on L20) by id.
func player_leaders() -> Array:
	var st := dog_engine.state
	var out: Array = []
	for hname in st.hero_ids_by_name:
		var hid := int(st.hero_ids_by_name[hname])
		if _is_player_leader(st.get_entity(hid)) and not out.has(hid):
			out.append(hid)
	var extra: Array = []
	for k in st.entities:
		var id := int(k)
		if not out.has(id) and _is_player_leader(st.get_entity(id)):
			extra.append(id)
	extra.sort()
	out.append_array(extra)
	return out


func _is_player_leader(e: Dictionary) -> bool:
	return not e.is_empty() and str(e.get("kind", "")) == "lead" and int(e.get("le", 0)) > 0 \
		and int(e.get("faction", 2)) == 0 and int(e.get("x", -1)) >= 0


## True while a window, a banner or the battle screen is open.
func is_window_open() -> bool:
	return battle.visible or overlays.is_open() or action_menu.is_open() or spell_window.is_open() or story.is_open() or book.is_open() or about.is_open() or model_window.is_open()


## True while a window is open or events are still playing.
func is_input_locked() -> bool:
	return is_window_open() or replay.is_busy()


## Runs after every player action: redraws, plays the engine's events, checks win/loss.
func after_action() -> void:
	refresh()
	replay.play_events()


## Goes on to the story or the defeat once the level is decided and nothing is playing.
func check_end() -> void:
	if session.flow_state != Session.FLOW_PLAY or is_input_locked():
		return
	if dog_engine.state.level_won:
		if trace != null:
			trace.won(session.campaign.next_level(dog_engine.state.campaign_level()))
		flow.on_victory()
	elif dog_engine.state.game_over:
		flow.on_defeat()


func _on_window_closed() -> void:
	match session.flow_state:
		Session.FLOW_EQUIP:
			flow.open_chapter_card()
		Session.FLOW_TITLE:
			title.skip_to_menu()
			flow.refresh_title_campaigns()
		Session.FLOW_PLAY:
			refresh()
			replay.on_window_closed()
