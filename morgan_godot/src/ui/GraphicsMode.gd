## The two looks of the game. "Original" draws the pixels of the original and scales the finished picture up. "Modern (3D)"
## shows a battle in the 3D view (ViewLink.gd), either whole or with a battle screen for the fights; everything else is drawn
## at the resolution of the window, with finer pictures (OwnPictures.gd) and smooth outlines (smooth.gdshader).
## The choices are kept between games.
extends RefCounted

enum Look { ORIGINAL, MODERN }

const SMOOTH := preload("res://src/ui/smooth.gdshader")
const FILE := "display.cfg"
const NAMES := ["Original", "Modern (3D)"]

static var look := Look.ORIGINAL
## Whether the 3D view has a battle screen.
static var has_battle_screen := false
static var _smooth: ShaderMaterial = null


static func is_modern() -> bool:
	return look == Look.MODERN


static func label(english: bool) -> String:
	return "%s: %s" % ["Graphics" if english else "Grafik", NAMES[look]]


## The other look; the modern one only where there is a 3D view.
static func change(with_3d: bool) -> void:
	look = Look.MODERN if with_3d and look == Look.ORIGINAL else Look.ORIGINAL


## How fights are seen in the 3D view.
static func fights_label(english: bool) -> String:
	if english:
		return "Fights: %s" % ("battle screen" if has_battle_screen else "on the map")
	return "Kämpfe: %s" % ("Kampfbild" if has_battle_screen else "auf der Karte")


## Shows the look on the parts of the window.
static func show(window: Window, parts: Array) -> void:
	if _smooth == null:
		_smooth = ShaderMaterial.new()
		_smooth.shader = SMOOTH
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS if is_modern() else Window.CONTENT_SCALE_MODE_VIEWPORT
	for part: CanvasItem in parts:
		part.material = _smooth if is_modern() else null
		part.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if is_modern() else CanvasItem.TEXTURE_FILTER_NEAREST
		part.queue_redraw()


## `with_3d`: whether there is a 3D view. Files of earlier versions name a modern look in two dimensions as well.
static func read(dir: String, with_3d: bool) -> void:
	var file := ConfigFile.new()
	file.load(dir.path_join(FILE))
	var name := str(file.get_value("display", "look", NAMES[Look.ORIGINAL]))
	look = Look.MODERN if with_3d and name != NAMES[Look.ORIGINAL] else Look.ORIGINAL
	has_battle_screen = file.get_value("display", "battle_screen", false) == true


static func write(dir: String) -> void:
	var file := ConfigFile.new()
	file.set_value("display", "look", NAMES[look])
	file.set_value("display", "battle_screen", has_battle_screen)
	file.save(dir.path_join(FILE))
