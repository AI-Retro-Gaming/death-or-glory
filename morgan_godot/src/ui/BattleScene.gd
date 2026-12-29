## The battle screen: replays a fight of the rules (DogBattle) frame by frame with the pictures, places
## and sounds of the original (layout MOD 02:0x69AA, animation MOD 02:0x2FA0).
## The original shows it in 320x200 pixels on a 4:3 screen, so everything is drawn 1.2 times as high.
class_name BattleScene
extends Control

signal started(report: Dictionary)
signal finished
## A shot, a blow or a cry of the fight is due (AudioFX.hear).
signal heard(cue: Dictionary)

const Sprites := preload("res://src/ui/Sprites.gd")
const PX := Lettering.PX
const TALL := Vector2(1.0, 1.2)
## The original draws one frame per vertical retrace.
const FPS := 70.0
const SPEAR_COLOR := Color8(227, 227, 243)
## Cue -> name in the "sounds" of a side.
const CUES := {DogBattle.Cue.SHOT: "shot", DogBattle.Cue.CLASH: "clash", DogBattle.Cue.CRY: "cry"}
## The fight fills the picture: so far to the side its two parties are heard.
const SIDE := 0.35
## Screen place of the 400x84 picture the fighters move in; the frame covers what sticks out.
const FIELD := Vector2(-40, 80)
const GROUND := Vector2(24, 82)
## Frames after which a walking figure changes its picture, by lane (FIG_STR.DAT).
const LEFT_PACE := [7, 9, 7, 9, 7, 7, 7, 9, 7]
const RIGHT_PACE := [7, 7, 7, 7, 9, 7, 7, 7, 9]
const WEAPON_PACE := 8
const DIGITS := "0123456789-+"

## The 3D view shows the fight; the screen waits for it.
var held := false
## How much faster than normal the fight goes.
var speed := 1.0
var _background: int = 0
var _left: Dictionary = {}  # sides of BattleReport
var _right: Dictionary = {}
var _right_mirrored: bool = false
var _fight: DogBattle = null
var _time: float = 0.0


func _ready() -> void:
	visible = false
	size = Vector2(960, 720)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Starts the screen with a report of BattleReport.build.
func play(report: Dictionary) -> void:
	_background = int(report["background"])
	_left = report["left"]
	_right = report["right"]
	_right_mirrored = bool(report["fight"]["right_mirrored"])
	var coins: Array = (report["fight"]["coins"] as Array).duplicate()
	_fight = DogBattle.new(report["fight"]["setup"], func() -> int: return coins.pop_front())
	_time = 0.0
	visible = true
	queue_redraw()
	started.emit(report)


func _process(delta: float) -> void:
	if not visible or held:
		return
	_time += delta * speed
	while not _fight.is_over() and _fight.frame < _time * FPS:
		_fight.step()
		for cue: Array in _fight.cues:
			heard.emit(_cue(CUES[cue[0]], bool(cue[1])))
	queue_redraw()
	if _fight.is_over():
		skip()


func _cue(what: String, is_left: bool) -> Dictionary:
	var by := _left if is_left else _right
	return {"what": what, "by": Sprites.look(by["figure"]), "of": Sprites.look((_right if is_left else _left)["figure"]),
		"own": str(by["sounds"].get(what, "")), "side": -SIDE if is_left else SIDE, "rate": speed}


## Ends the screen; `finished` is emitted once.
func skip() -> void:
	if not visible:
		return
	visible = false
	finished.emit()


func _gui_input(event: InputEvent) -> void:
	if visible and event is InputEventMouseButton and event.pressed:
		skip()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]:
			skip()
			get_viewport().set_input_as_handled()


# --------------------------------------------------------------------- drawing

func _draw() -> void:
	if not visible:
		return
	draw_rect(Rect2(0, 0, 960, 720), Color.BLACK, true)
	draw_set_transform(Vector2.ZERO, 0.0, TALL)
	_draw_picture(DosAssets.get_battle_bg(_background), GROUND)
	_draw_picture(DosAssets.get_battle_fg(int(_left["ground"])), GROUND)
	_draw_picture(DosAssets.get_battle_fg(int(_right["ground"])), GROUND + Vector2(128, 0), true)
	_draw_fight()
	_draw_picture(DosAssets.get_battle("frame"), Vector2.ZERO)
	_draw_portrait(_left, 16)
	_draw_portrait(_right, 224)
	_draw_digits(str(_fight.left_le), 109, 55)
	_draw_digits(str(_fight.right_le), 180, 55)
	_draw_values(_left, 25, 87, 115)
	_draw_values(_right, 173, 234, 260)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_picture(tex: Texture2D, pos: Vector2, mirrored: bool = false) -> void:
	# An own campaign can name a portrait the game does not have.
	if tex == null:
		return
	var s: Vector2 = tex.get_size() * PX
	draw_texture_rect(tex, Rect2(pos * PX, Vector2(-s.x if mirrored else s.x, s.y)), false)


func _draw_portrait(side: Dictionary, x: float) -> void:
	if str(side["portrait"]) != "":
		_draw_picture(DosAssets.get_portrait(str(side["portrait"])), Vector2(x, 9))
		return
	var lines: Array = ["OUT OF", "COMMAND", "RANGE"] if Loc.is_english() else ["AUSSER", "REICH-", "WEITE"]
	for i in range(3):
		Lettering.centered(self, lines[i], x + 32, 14 + 10 * i, Lettering.RED)


func _draw_digits(text: String, x: float, y: float) -> void:
	var tex: Texture2D = DosAssets.get_battle("digits")
	for i in range(text.length()):
		var region := Rect2(DIGITS.find(text[i]) * 14, 0, 14, 15)
		draw_texture_rect_region(tex, Rect2(Vector2(x + 16 * i, y) * PX, region.size * PX), region)


func _draw_values(side: Dictionary, terrain_x: float, base_x: float, bonus_x: float) -> void:
	_draw_digits("%+d" % int(side["terrain"]), terrain_x, 168)
	Lettering.put(self, "%2d" % int(side["base_ap"]), base_x, 167, Lettering.RED)
	Lettering.put(self, "%2d" % int(side["bonus_ap"]), bonus_x, 167, Lettering.RED)
	Lettering.put(self, "%2d" % int(side["base_vp"]), base_x, 176, Lettering.RED)
	Lettering.put(self, "%2d" % int(side["bonus_vp"]), bonus_x, 176, Lettering.RED)


func _draw_fight() -> void:
	for lane_v in DogBattle.LANE_ORDER:
		var lane: int = lane_v
		if not _fight.left_alone:
			_draw_fighter(_fight.left[lane], _left, _fight.frame / int(LEFT_PACE[lane]) % 2)
		if not _fight.right_alone:
			_draw_fighter(_fight.right[lane], _right, _fight.frame / int(RIGHT_PACE[lane]) % 2, _right_mirrored)
	# Arrows and magic show 4 pictures of 2 frames each, then nothing until they strike.
	if _fight.arrow_frame > 0 and _fight.arrow_frame <= 8:
		_draw_weapon(Sprites.MAGIC, (_fight.arrow_frame - 1) / 2, _fight.arrow_x, _fight.arrow_y)
	for spear in _fight.spears:
		if spear.flying:
			draw_rect(Rect2((FIELD + Vector2(spear.x, spear.y)) * PX, Vector2(8, 1) * PX), SPEAR_COLOR, true)
	if _fight.left_alone:
		_draw_fighter(_fight.left_leader, _left, 1 if _fight.left_weapon.arm_out else 0)
		# The pictures of the magic replace those of the leader's weapon (MOD 02:0x3B54), and against
		# spearmen his weapon keeps its first picture (0x60CD).
		_draw_thrown(_fight.left_weapon, Sprites.MAGIC if _fight.mode == 9 else _left["weapon"], _fight.mode != 5)
	if _fight.right_alone:
		_draw_fighter(_fight.right_leader, _right, 1 if _fight.right_weapon.arm_out else 0, _right_mirrored)
		_draw_thrown(_fight.right_weapon, _right["weapon"], true)


func _draw_fighter(f: DogBattle.Fighter, side: Dictionary, picture: int, mirrored: bool = false) -> void:
	if f.x <= 0 or f.x >= 370 or f.y <= 0:
		return
	var pos: Vector2 = (FIELD + Vector2(f.x, f.y)) * PX
	if f.is_lying():
		if f.y < 78:
			Sprites.draw_fallen(self, side["figure"], Rect2(pos, Vector2(16, 7) * PX), mirrored)
	elif f.manned and f.y < 70:
		Sprites.draw(self, side["figure"], Rect2(pos, Vector2(16, 16) * PX), picture, Color.WHITE, mirrored)


func _draw_thrown(w: DogBattle.Weapon, pictures: Dictionary, turning: bool) -> void:
	if w.phase != DogBattle.READY:
		_draw_weapon(pictures, _fight.frame / WEAPON_PACE % 4 if turning else 0, w.x, w.y)


func _draw_weapon(pictures: Dictionary, picture: int, x: int, y: int) -> void:
	if x > 0 and x < 370 and y > 0 and y < 70:
		Sprites.draw_weapon(self, pictures, Rect2((FIELD + Vector2(x, y)) * PX, Vector2(16, 16) * PX), picture)
