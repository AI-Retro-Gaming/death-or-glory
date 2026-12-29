## The files of the 3D view, and its page in the browser: window.morganView, made by morgan_3d/js/boot.js beside the
## game's canvas.
extends RefCounted

## What JavaScript calls lives as long as the game keeps it.
static var _receive: JavaScriptObject = null


## Where the files of the view lie: beside the page, beside the program, or in the repository.
static func address() -> String:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URL('3d/', document.baseURI).href"))
	return ProjectSettings.globalize_path("res://../morgan_3d/") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir() + "/3d/"


## Joins the view of the page: `receive` gets its messages. Returns what sends one to it; not valid without a view.
static func join(receive: Callable) -> Callable:
	if not OS.has_feature("web"):
		return Callable()
	var view := JavaScriptBridge.get_interface("morganView")
	if view == null:
		return Callable()
	_receive = JavaScriptBridge.create_callback(func(args: Array) -> void: receive.call(str(args[0])))
	view.join(_receive)
	return func(text: String) -> void: view.receive(text)
