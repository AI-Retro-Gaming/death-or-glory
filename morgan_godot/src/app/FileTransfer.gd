## Takes files out of the game and into it: as a download and a file choice in the browser, through the
## file dialogs of the system elsewhere.
extends RefCounted

## Runs in the page: lets the player choose a file and hands over its content, null if it is too large.
const PICK_JS := """window.dogPickFile = function (done, limit) {
	const input = document.createElement('input');
	input.type = 'file';
	input.style.display = 'none';
	document.body.appendChild(input);
	input.oncancel = () => input.remove();
	input.onchange = function () {
		const file = input.files[0];
		input.remove();
		if (file) {
			(file.size > limit ? Promise.resolve(null) : file.arrayBuffer()).then(done);
		}
	};
	input.click();
};"""

var _picked: JavaScriptObject = null  # the page's way back into the game, kept while it may be called


static func available() -> bool:
	return OS.has_feature("web") or DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)


## Stores `bytes` under a name of the player's choice (in the browser: in the download folder), then calls
## `done(ok)`; nothing is called when the player cancels.
func save(title: String, file_name: String, bytes: PackedByteArray, done: Callable) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(bytes, file_name)
		done.call(true)
		return
	_dialog(title, file_name, DisplayServer.FILE_DIALOG_MODE_SAVE_FILE, func(path: String) -> void:
		var f := FileAccess.open(path, FileAccess.WRITE)
		done.call(f != null and f.store_buffer(bytes)))


## Lets the player choose a file and calls `done(bytes)`, with no bytes if the file cannot be read or is
## larger than `limit`; nothing is called when the player cancels.
func pick(title: String, limit: int, done: Callable) -> void:
	if OS.has_feature("web"):
		_picked = JavaScriptBridge.create_callback(func(args: Array) -> void:
			done.call(PackedByteArray() if args[0] == null else JavaScriptBridge.js_buffer_to_packed_byte_array(args[0])))
		JavaScriptBridge.eval(PICK_JS, true)
		JavaScriptBridge.get_interface("window").dogPickFile(_picked, limit)
		return
	_dialog(title, "", DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, func(path: String) -> void:
		var f := FileAccess.open(path, FileAccess.READ)
		done.call(PackedByteArray() if f == null or f.get_length() > limit else f.get_buffer(f.get_length())))


func _dialog(title: String, file_name: String, mode: DisplayServer.FileDialogMode, done: Callable) -> void:
	DisplayServer.file_dialog_show(title, OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS), file_name, false, mode,
		PackedStringArray(["*.dogsave,*.dogcampaign,*.json"]), func(ok: bool, paths: PackedStringArray, _filter: int) -> void:
			if ok and not paths.is_empty():
				done.call(paths[0]))
