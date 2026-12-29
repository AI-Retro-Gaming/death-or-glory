## Pixel-perfect original 1994 DOS bottom HUD strip (MENUE.DAT 320x48 -> 960x144).
## What it says, as in the original:
##   - Crimson red ink (Color(0.55, 0.04, 0.02)) directly on MENUE.DAT parchment, ZERO button boxes covering it!
##   - Hero:  Row1: AP15+2  NM: Raven              BW 6
##            Row2: VP14+0  LA: Wiese      MP 0    LE 9
##   - Squad: Row1: AP12+3  NM: Schwertkämpfer     BW 6
##            Row2: VP10+2  LA: Straße             AN:RA
##   - Empty: Row1: Landart:  Wiese
##   - Clicking the red 'M' wax seal (left) opens the game menu (save, load, main menu).
class_name HUD
extends Control

signal seal_pressed

const STRIP_Y := 576.0 # 192 * 3 (exact DOS map viewport above 320x48 HUD!)
const STRIP_H := 144.0 # 48 * 3

## Text rows in original pixels (MOD 20:0x0000).
const ROW1 := 204.0
const ROW2 := 214.0
const SEAL_RECT := Rect2(0, STRIP_Y, 64, 68)

var _round_no := 1
## The round after which the battle is lost; 0 without a limit.
var _last_round := 0
var _phase := "PLAYER"
var _gold := 300
var _hud_mode := "EMPTY" # "HERO" | "SQUAD" | "EMPTY" | "STATUS"
var _ap_str := ""
var _vp_str := ""
var _nm_str := ""
var _la_str := ""
var _bw_str := ""
var _mp_str := ""
var _mv_str := ""
var _right2_str := ""    # "LE 9" on hero or "AN:RA" on squad
var _status_str := ""
var _status_centred := false
var _msg_text := ""


func _ready() -> void:
	size = Vector2(960, 720)
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Invisible click hotspot on the authentic red 'M' wax seal on the left
	var seal_btn := Button.new()
	seal_btn.position = SEAL_RECT.position
	seal_btn.size = SEAL_RECT.size
	seal_btn.flat = true
	seal_btn.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	seal_btn.focus_mode = Control.FOCUS_NONE
	seal_btn.pressed.connect(func() -> void: seal_pressed.emit())
	add_child(seal_btn)
	queue_redraw()


func _draw() -> void:
	var hud_tex := DosAssets.get_ui("menue_hud")
	if hud_tex != null:
		draw_texture_rect(hud_tex, Rect2(0, STRIP_Y, 960, STRIP_H), false)
	else:
		draw_rect(Rect2(0, STRIP_Y, 960, STRIP_H), Color(0.22, 0.17, 0.08), true)

	if _hud_mode == "STATUS":
		if _status_centred:
			Lettering.centered(self, _status_str, 160, 206, Lettering.RED)
		else:
			Lettering.put(self, _status_str, 20, 212, Lettering.RED)
	elif _hud_mode == "EMPTY":
		if not _la_str.is_empty():
			Lettering.put(self, "%s  %s" % ["Terrain:" if Loc.is_english() else "Landart:", _la_str], 15, ROW1, Lettering.RED)
			if _last_round > 0:
				Lettering.put(self, Loc.round_of(_round_no, _last_round), 15, ROW2, Lettering.RED)
	else:
		Lettering.put(self, _ap_str, 15, ROW1, Lettering.RED)
		Lettering.put(self, _vp_str, 15, ROW2, Lettering.RED)
		Lettering.put(self, Loc.stat("NM") + ": " + _nm_str, 70, ROW1, Lettering.RED)
		Lettering.put(self, Loc.stat("LA") + ": " + _la_str, 70, ROW2, Lettering.RED)
		if _hud_mode == "HERO":
			Lettering.put(self, _mv_str, 220, ROW1, Lettering.RED)
			Lettering.put(self, _mp_str, 220, ROW2, Lettering.RED)
		Lettering.put(self, _bw_str, 270, ROW1, Lettering.RED)
		Lettering.put(self, _right2_str, 270, ROW2, Lettering.RED)


func set_round_phase_gold(round_no: int, last_round: int, phase: String, gold: int) -> void:
	_round_no = round_no
	_last_round = last_round
	_phase = phase.to_upper()
	_gold = gold
	queue_redraw()


func show_status_line(text: String) -> void:
	_hud_mode = "STATUS"
	_status_str = text
	_status_centred = false
	queue_redraw()


## Prompt in the middle of the status bar (MOD 20:0x05B8).
func show_centred_line(text: String) -> void:
	show_status_line(text)
	_status_centred = true


func message(msg: String) -> void:
	set_message(msg)


func set_message(msg: String) -> void:
	_msg_text = msg
	queue_redraw()


func set_dog_selected(eng: DogEngine, eid: int) -> void:
	set_dog_entity(eng, eng.state.get_entity(eid))


## Values of a figure (MOD 20:0x0000): a leader with the bonus of the equipment, a unit with its magic
## shield and, only while its leader commands its cell, with his A+/V+ (the original adds them anywhere).
## `ent` may be a copy of a figure that has died since; `figures`: all figures as a replay shows them.
func set_dog_entity(eng: DogEngine, ent: Dictionary, figures: Dictionary = {}) -> void:
	if ent.is_empty():
		_hud_mode = "EMPTY"
		_la_str = ""
		queue_redraw()
		return
	var tid := eng.state.view_tile(int(ent["x"]), int(ent["y"]))
	_la_str = Loc.terrain(str(eng.data.tile_entry(eng.state.level, tid).get("name", "Wiese")))
	if str(ent["kind"]) == "lead":
		_hud_mode = "HERO"
		_ap_str = "AP%2d%+d" % [int(ent["ap"]), int(ent["equip_ap_bonus"])]
		_vp_str = Loc.stat("VP") + "%2d%+d" % [int(ent["vp"]), int(ent["equip_vp_bonus"])]
		_nm_str = Loc.leader(str(ent["name"]))
		_bw_str = Loc.stat("BW") + " %d" % int(ent["bw"])
		_mp_str = "MP %d" % int(ent["mp"])
		_mv_str = Loc.stat("MV") + " %d" % int(ent["mv"]) if int(ent["mp"]) > 0 else ""
		_right2_str = Loc.stat("LE") + " %d" % int(ent["le"])
	else:
		var owner: Dictionary = eng.state.entities.get(int(ent["owner_id"]), {})
		var sq: Dictionary = owner.get("squad", {})
		var shown: Dictionary = eng.state.entities if figures.is_empty() else figures
		var commanded := eng.in_command_radius(shown.get(int(ent["owner_id"]), {}), int(ent["x"]), int(ent["y"]))
		var bonus := Vector2i(int(owner["a_plus"]), int(owner["v_plus"])) if commanded else Vector2i.ZERO
		_hud_mode = "SQUAD"
		_ap_str = "AP%2d%+d" % [int(sq.get("ap", 0)), bonus.x]
		_vp_str = Loc.stat("VP") + "%2d%+d" % [int(sq.get("vp", 0)), bonus.y + _shield(ent)]
		_nm_str = Loc.unit(str(ent["name"]))
		_bw_str = Loc.stat("BW") + " %d" % int(sq.get("bw", 0))
		_right2_str = Loc.stat("AN") + ":%s" % str(owner.get("initials", ""))
	queue_redraw()


## Strength of the spell Schild on a unit (status flag 127 + strength, odd).
func _shield(ent: Dictionary) -> int:
	var flag := int(ent["flags"])
	return flag - 127 if flag > 127 and flag % 2 == 1 else 0


func set_dog_tile(eng: DogEngine, tx: int, ty: int) -> void:
	var raw_tid := eng.state.view_tile(tx, ty)
	var te := eng.data.tile_entry(eng.state.level, raw_tid)
	_hud_mode = "EMPTY"
	_la_str = Loc.terrain(str(te.get("name", "Wiese")))
	queue_redraw()
