## What Morgan Studio's web version hands to the web game: both read the browser's database "morgan-studio"
## (IndexedDB, same address).
##   campaigns  id -> {campaign: bytes of a .dogcampaign, ...}
##   state      "test-play/RUN" -> {campaign: bytes, party: '{"level", "gold", "bag", "heroes", "run"}'}, for index.html?test-play=RUN
## What happens in a test play goes back over the channel "morgan-studio-play" (tell_editor).
## The database answers later: campaigns() has what was read last, follow() tells when that has changed. Elsewhere,
## and when the browser has no database, there is nothing.
extends RefCounted

## morganRead(store, key, tell) reads a store and calls tell(key, bytes, party) for every campaign in it, or only the
## one with that key, at the end tell(null). A database that is not there is not made here: that is the editor's business.
const READ_JS := """window.morganRead = function (store, key, tell) {
	const none = () => tell(null);
	try {
		const open = indexedDB.open('morgan-studio');
		open.onupgradeneeded = () => open.transaction.abort();
		open.onerror = none;
		open.onsuccess = () => {
			const db = open.result;
			const cursor = db.transaction(store).objectStore(store).openCursor(key || null);
			cursor.onerror = () => { db.close(); none(); };
			cursor.onsuccess = () => {
				const at = cursor.result;
				if (!at) { db.close(); none(); return; }
				if (at.value.campaign) tell(at.key, at.value.campaign.slice().buffer, at.value.party || '');
				at.continue();
			};
		};
	} catch (e) {
		none();
	}
};
window.morganFollow = function (changed) {
	try {
		new BroadcastChannel('morgan-studio').onmessage = () => changed();
	} catch (e) {}
	document.addEventListener('visibilitychange', () => { if (!document.hidden) changed(); });
	changed();
};"""

static var _campaigns: Dictionary = {}
## What JavaScript calls lives as long as the game keeps it.
static var _callbacks: Dictionary = {}
static var _calls := 0
static var _to_editor: JavaScriptObject = null


static func available() -> bool:
	return OS.has_feature("web")


## The campaigns of the online editor: id -> bytes of their .dogcampaign.
static func campaigns() -> Dictionary:
	return _campaigns


## Reads the campaigns now and whenever the editor has changed one, and calls `changed` when they are there.
static func follow(changed: Callable) -> void:
	if not available():
		return
	JavaScriptBridge.eval(READ_JS, true)
	var read := func(_args: Array) -> void:
		_read("campaigns", "", func(found: Dictionary) -> void:
			_campaigns = {}
			for id: String in found:
				_campaigns[id] = found[id]["campaign"]
			changed.call())
	JavaScriptBridge.get_interface("window").morganFollow(_kept("follow", read))


## The page was opened for a test play.
static func is_test_play() -> bool:
	return not _run().is_empty()


## The mark of the test play in the address of the page, "" when there is none.
static func _run() -> String:
	return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('test-play') || ''", true)) if available() else ""


## Calls `start` with the test play the editor has handed over: {campaign: bytes, "level"[, "gold", "heroes"]}, {} if
## there is none. Only after follow().
static func read_test_play(start: Callable) -> void:
	var key := "test-play/" + _run()
	_read("state", key, func(found: Dictionary) -> void:
		var play: Dictionary = found.get(key, {})
		var party: Variant = JSON.parse_string(str(play.get("party", "")))
		start.call(party.merged({"campaign": play["campaign"]}) if party is Dictionary else {}))


## Says something to the editor whose test play this is (EventTrace.gd).
static func tell_editor(line: String) -> void:
	if _to_editor == null:
		_to_editor = JavaScriptBridge.create_object("BroadcastChannel", "morgan-studio-play")
	_to_editor.postMessage(line)


## Calls `done` with key -> {campaign, party} of a store, of the one with `key` if it is not "".
static func _read(store: String, key: String, done: Callable) -> void:
	var found := {}
	_calls += 1
	var call := _calls
	var tell := func(args: Array) -> void:
		if args[0] == null:
			(func() -> void: _callbacks.erase(call)).call_deferred()
			done.call(found)
		else:
			found[str(args[0])] = {"campaign": JavaScriptBridge.js_buffer_to_packed_byte_array(args[1]), "party": args[2]}
	JavaScriptBridge.get_interface("window").morganRead(store, key, _kept(call, tell))


static func _kept(name: Variant, callable: Callable) -> JavaScriptObject:
	_callbacks[name] = JavaScriptBridge.create_callback(callable)
	return _callbacks[name]
