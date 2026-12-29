## Base for the parts of the game root (src/Main.gd): typed access to the
## engine, the session state (Session.gd) and the UI nodes, plus `main` for
## the shared helpers (refresh, after_action, ...) and the other parts.
extends RefCounted

const Session := preload("res://src/app/Session.gd")

var main: Node
var session: Session
var eng: DogEngine
var map_view: MapView
var hud: HUD
var battle: BattleScene
var story: StoryWindows
var overlays: DosOverlays
var action_menu: DosActionMenu
var spell_window: SpellWindow
var book: BookWindow
var title: TitleScreen
var audio: AudioFX


func bind(m: Node, s: Session) -> void:
	main = m
	session = s
	eng = m.dog_engine
	map_view = m.map_view
	hud = m.hud
	battle = m.battle
	story = m.story
	overlays = m.overlays
	action_menu = m.action_menu
	spell_window = m.spell_window
	book = m.book
	title = m.title
	audio = m.audio


func is_english() -> bool:
	return Loc.is_english()


## A moment of the game or something in the land is heard, in the modern look and where the campaign has a sound for it.
func hear(what: String, more: Dictionary = {}) -> void:
	audio.hear({"what": what}.merged(more))


func sfx(name: String) -> void:
	audio.play(name)
