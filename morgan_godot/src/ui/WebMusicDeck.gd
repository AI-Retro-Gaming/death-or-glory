## Plays the loops of NewMusic.gd in a browser, with the functions of MusicDeck.gd: web/music.js decodes and plays the
## files, which lie beside the page and not in the game's package.
extends Node

var _music: JavaScriptObject = JavaScriptBridge.get_interface("morganMusic")
var _waiting := {}  # file -> Callable
# What JavaScript calls lives as long as the game keeps it.
var _loaded := JavaScriptBridge.create_callback(func(args: Array) -> void: _tell(str(args[0]), bool(args[1])))


static func is_available() -> bool:
	return OS.has_feature("web") and JavaScriptBridge.get_interface("morganMusic") != null


func prepare(file: String, done: Callable) -> void:
	var url := _url(file)
	_waiting[url] = done
	_music.prepare(url, _loaded)


func start(file: String, from: float, delay: float, rise: float, level_db: float) -> void:
	_music.start(_url(file), from, delay, rise, db_to_linear(level_db))


func stop(delay: float, fall: float) -> void:
	_music.stop(delay, fall)


func set_volume_db(db: float) -> void:
	_music.volume(db_to_linear(db))


func position() -> float:
	return float(_music.position())


func _tell(url: String, is_ready: bool) -> void:
	if _waiting.has(url):
		var done: Callable = _waiting[url]
		_waiting.erase(url)
		done.call(is_ready)


static func _url(file: String) -> String:
	return "music/%s.ogg" % file.get_file()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_music.rest(true)
	elif what == NOTIFICATION_UNPAUSED:
		_music.rest(false)
