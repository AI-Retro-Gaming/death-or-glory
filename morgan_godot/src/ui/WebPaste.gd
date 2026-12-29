## Pasting in a browser: the engine keeps every key from the page and asks for the clipboard too late, so that the first
## Ctrl+V would paste nothing. Here the page pastes, and the text goes into the field that is being written in. The fields
## of the page itself, those of the 3D view, need no help.
extends Node

const SCRIPT := """(() => {
	let give = null;
	window.morganPaste = { to(callback) { give = callback; } };
	const isPaste = (event) => (event.ctrlKey || event.metaKey) && !event.altKey && event.key.toLowerCase() === 'v';
	// This key is for the browser alone.
	addEventListener('keydown', (event) => { if (isPaste(event)) event.stopImmediatePropagation(); }, true);
	addEventListener('paste', (event) => {
		if (event.target.matches?.('input')) return;
		event.preventDefault();
		if (give) give(event.clipboardData.getData('text'));
	});
})()"""

# What JavaScript calls lives as long as the game keeps it.
var _pasted := JavaScriptBridge.create_callback(func(args: Array) -> void: insert(get_viewport().gui_get_focus_owner() as LineEdit, str(args[0])))


func _ready() -> void:
	JavaScriptBridge.eval(SCRIPT, true)
	JavaScriptBridge.get_interface("morganPaste").to(_pasted)


## Writes a text where the caret is, in the place of what is selected. `field` may be null.
static func insert(field: LineEdit, text: String) -> void:
	if field == null or not field.editable:
		return
	if field.has_selection():
		var from := field.get_selection_from_column()
		field.delete_text(from, field.get_selection_to_column())
		field.deselect()
		field.caret_column = from
	field.insert_text_at_caret(text.strip_escapes().strip_edges())
	field.text_changed.emit(field.text)
